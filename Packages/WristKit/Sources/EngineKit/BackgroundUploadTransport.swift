import CryptoKit
import Foundation
import NoteKit
import Synchronization
import os

/// The HTTP layer for calls that must outlive the app being suspended: each
/// request's body is written to a file and uploaded from it through a
/// background URLSession, which carries on in another process while the app
/// is suspended and wakes the app when the reply is in.
///
/// A reply that arrives with no caller waiting, such as after the app was
/// quit mid-upload, is kept under its Note and its request's key
/// (`KeptReplies`). The Note is queued again at the next launch, and when its
/// Engine run sends the same request, the kept reply answers it, or the
/// upload still in flight does, so the Wearer's key is not billed twice. A
/// request that differs in any byte is sent afresh.
public final class BackgroundUploadTransport: HTTPTransport {
  /// The background session the app handles with
  /// `.backgroundTask(.urlSession(_:))`.
  public static let sessionIdentifier = "com.canhta.wristnote.uploads"
  private let session: URLSession
  private let delegate: UploadDelegate
  private let uploads: URL

  /// - Parameters:
  ///   - configuration: The session configuration; the app passes
  ///     `.background(withIdentifier: sessionIdentifier)`.
  ///   - uploads: Where request bodies wait until they are sent.
  ///   - replies: Where replies that arrived with no caller waiting are kept.
  public init(
    configuration: URLSessionConfiguration, uploads: URL, replies: KeptReplies
  ) throws {
    try StoragePolicy.createProtectedDirectory(at: uploads)
    self.uploads = uploads
    delegate = UploadDelegate(uploads: uploads, replies: replies)
    session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
  }

  /// The transport the iPhone app uses: one background session, which must
  /// exist only once in the app.
  public static func background(
    uploads: URL, replies: KeptReplies
  ) throws -> BackgroundUploadTransport {
    let configuration = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
    configuration.sessionSendsLaunchEvents = true
    configuration.isDiscretionary = false
    return try BackgroundUploadTransport(
      configuration: configuration, uploads: uploads, replies: replies)
  }

  public func send(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    let key = UploadKey(request)
    // Uploads a quit app left running are listed once the session is made
    // again; the same request joins them.
    let inFlight = await session.allTasks.filter {
      $0.state == .running || $0.state == .suspended
    }
    let caller = UUID()
    let (data, status) = try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        switch delegate.claim(
          key, of: noteID, caller: caller, continuation, inFlight: inFlight)
        {
        case .answered, .joined:
          break
        case .send:
          start(request, key: key, of: noteID, caller: caller, continuation)
        }
      }
    } onCancel: {
      delegate.leave(caller)
    }
    guard
      let url = request.url,
      let response = HTTPURLResponse(
        url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
    else { throw URLError(.badServerResponse) }
    return (data, response)
  }

  private func start(
    _ request: URLRequest, key: UploadKey, of noteID: UUID, caller: UUID,
    _ continuation: CheckedContinuation<(Data, Int), any Error>
  ) {
    let fileName = UploadKey.fileName(key, of: noteID)
    let file = uploads.appending(path: fileName)
    do {
      try (request.httpBody ?? Data()).write(to: file)
    } catch {
      continuation.resume(throwing: error)
      return
    }
    var request = request
    request.httpBody = nil
    let task = session.uploadTask(with: request, fromFile: file)
    task.taskDescription = fileName
    delegate.started(task.taskIdentifier, key: key, of: noteID, caller: caller, continuation)
    task.resume()
  }

  /// Returns once the session has delivered every event the system woke the
  /// app for, so the background task that woke it can end.
  public func eventsDelivered() async {
    await delegate.eventsDelivered()
  }

  /// The session delivered every pending background event.
  func sessionFinishedEvents() {
    delegate.sessionFinishedEvents()
  }
}

/// What a request is, for matching a kept reply or an upload in flight to
/// the same request sent again: a digest of its method, URL and body, with
/// the multipart boundary, which is drawn afresh for every request, left out.
struct UploadKey: Hashable, Sendable {
  let rawValue: String

  init(_ request: URLRequest) {
    var body = request.httpBody ?? Data()
    if let contentType = request.value(forHTTPHeaderField: "Content-Type"),
      let range = contentType.range(of: "boundary=")
    {
      let boundary = contentType[range.upperBound...]
        .prefix { $0 != ";" }
        .trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
      if !boundary.isEmpty {
        body = Data(body.replacing(Data(boundary.utf8), with: Data("boundary".utf8)))
      }
    }
    var hash = SHA256()
    hash.update(data: Data((request.httpMethod ?? "GET").utf8))
    hash.update(data: Data([0]))
    hash.update(data: Data((request.url?.absoluteString ?? "").utf8))
    hash.update(data: Data([0]))
    hash.update(data: body)
    rawValue = hash.finalize().map { String(format: "%02x", $0) }.joined()
  }

  /// The name of a body file, and the description of its upload task, so
  /// the upload's Note and key are known even after a relaunch:
  /// `<noteID>.<key>.<unique>`.
  static func fileName(_ key: UploadKey, of noteID: UUID) -> String {
    "\(noteID.uuidString).\(key.rawValue).\(UUID().uuidString)"
  }

  /// The Note and key a body file name holds.
  static func parse(fileName: String) -> (noteID: UUID, key: UploadKey)? {
    let parts = fileName.split(separator: ".")
    guard parts.count == 3, let noteID = UUID(uuidString: String(parts[0])), parts[1].count == 64
    else { return nil }
    return (noteID, UploadKey(rawValue: String(parts[1])))
  }

  private init(rawValue: String) {
    self.rawValue = rawValue
  }
}

/// Gathers each upload's reply and hands it to the callers waiting for it,
/// or keeps it when none is.
private final class UploadDelegate: NSObject, URLSessionDataDelegate, Sendable {
  typealias Continuation = CheckedContinuation<(Data, Int), any Error>

  enum Claim {
    /// A kept reply answered the caller.
    case answered
    /// The caller waits on an upload already in flight.
    case joined
    /// Nothing matches: the caller sends the request.
    case send
  }

  private struct Upload {
    let key: UploadKey
    let noteID: UUID
    var data = Data()
    var callers: [UUID: Continuation] = [:]
  }

  private struct State {
    var uploads: [Int: Upload] = [:]
    var finished: Set<Int> = []
    var cancelled: Set<UUID> = []
    var eventWaiters: [CheckedContinuation<Void, Never>] = []
    var eventsFinished = false
  }

  private let uploads: URL
  private let replies: KeptReplies
  private let state = Mutex(State())
  private static let logger = Logger(category: "BackgroundUploadTransport")

  init(uploads: URL, replies: KeptReplies) {
    self.uploads = uploads
    self.replies = replies
  }

  /// Answers `caller` from a kept reply, or adds it to an upload of the same
  /// request in flight; otherwise the caller must send the request.
  func claim(
    _ key: UploadKey, of noteID: UUID, caller: UUID, _ continuation: Continuation,
    inFlight: [URLSessionTask]
  ) -> Claim {
    state.withLock { state in
      if state.cancelled.remove(caller) != nil {
        continuation.resume(throwing: CancellationError())
        return .answered
      }
      if let data = replies.take(key, of: noteID) {
        Self.logger.info("Answered an upload from a kept reply")
        continuation.resume(returning: (data, 200))
        return .answered
      }
      if let task = state.uploads.first(where: {
        $0.value.key == key && $0.value.noteID == noteID
      })?.key {
        state.uploads[task]?.callers[caller] = continuation
        return .joined
      }
      if let task = inFlight.first(where: {
        let upload = $0.taskDescription.flatMap(UploadKey.parse(fileName:))
        return upload?.key == key && upload?.noteID == noteID
          && !state.finished.contains($0.taskIdentifier)
      }) {
        state.uploads[task.taskIdentifier] = Upload(
          key: key, noteID: noteID, callers: [caller: continuation])
        return .joined
      }
      return .send
    }
  }

  func started(
    _ task: Int, key: UploadKey, of noteID: UUID, caller: UUID, _ continuation: Continuation
  ) {
    let cancelled = state.withLock { state in
      guard state.cancelled.remove(caller) == nil else { return true }
      state.uploads[task, default: Upload(key: key, noteID: noteID)].callers[caller] =
        continuation
      return false
    }
    if cancelled { continuation.resume(throwing: CancellationError()) }
  }

  /// The caller no longer waits; its upload carries on, and its reply is
  /// kept if no other caller takes it.
  func leave(_ caller: UUID) {
    let continuation = state.withLock { state -> Continuation? in
      for (task, upload) in state.uploads {
        if let continuation = upload.callers[caller] {
          state.uploads[task]?.callers[caller] = nil
          return continuation
        }
      }
      state.cancelled.insert(caller)
      return nil
    }
    continuation?.resume(throwing: CancellationError())
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard let upload = dataTask.taskDescription.flatMap(UploadKey.parse(fileName:)) else {
      return
    }
    state.withLock {
      $0.uploads[
        dataTask.taskIdentifier, default: Upload(key: upload.key, noteID: upload.noteID)
      ].data.append(data)
    }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
  ) {
    removeBody(of: task)
    let status = (task.response as? HTTPURLResponse)?.statusCode
    let upload = state.withLock { state -> Upload? in
      state.finished.insert(task.taskIdentifier)
      guard let upload = state.uploads.removeValue(forKey: task.taskIdentifier) else {
        return nil
      }
      if upload.callers.isEmpty, error == nil, let status, (200..<300).contains(status) {
        keep(upload)
      }
      return upload
    }
    guard let upload, !upload.callers.isEmpty else { return }
    for continuation in upload.callers.values {
      if let error {
        continuation.resume(throwing: error)
      } else if let status {
        continuation.resume(returning: (upload.data, status))
      } else {
        continuation.resume(throwing: URLError(.badServerResponse))
      }
    }
  }

  /// Keeps a reply nobody is waiting for, under the lock so a caller of the
  /// same request finds either the upload or the kept reply.
  private func keep(_ upload: Upload) {
    do {
      try replies.keep(upload.data, for: upload.key, of: upload.noteID)
      Self.logger.info("Kept a reply that arrived with no caller waiting")
    } catch {
      Self.logger.error("Could not keep a reply: \(error)")
    }
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    sessionFinishedEvents()
  }

  func sessionFinishedEvents() {
    let waiters = state.withLock { state in
      defer { state.eventWaiters = [] }
      state.eventsFinished = state.eventWaiters.isEmpty
      return state.eventWaiters
    }
    for waiter in waiters { waiter.resume() }
  }

  func eventsDelivered() async {
    await withCheckedContinuation { continuation in
      let finished = state.withLock { state in
        if state.eventsFinished {
          state.eventsFinished = false
          return true
        }
        state.eventWaiters.append(continuation)
        return false
      }
      if finished { continuation.resume() }
    }
  }

  /// The body file is named by the task's description, so it is found even
  /// for an upload started before a relaunch.
  private func removeBody(of task: URLSessionTask) {
    guard let name = task.taskDescription else { return }
    let file = uploads.appending(path: name)
    do {
      try FileManager.default.removeItem(at: file)
    } catch CocoaError.fileNoSuchFile {
      return
    } catch {
      Self.logger.error("Could not remove upload body \(name, privacy: .public)")
    }
  }
}

/// Sends a request through the background-capable transport while the app is
/// on screen, so it survives the app being suspended, and through the
/// ordinary one otherwise: the system starts a background session's
/// transfers from a backgrounded app only at its discretion, which could hold
/// a Note for hours, while the ordinary one runs at once in whatever time the
/// app was woken for.
public struct AppStateTransport: HTTPTransport {
  private let whileActive: any HTTPTransport
  private let otherwise: any HTTPTransport
  private let isActive: @Sendable () async -> Bool

  public init(
    whileActive: any HTTPTransport,
    otherwise: any HTTPTransport,
    isActive: @escaping @Sendable () async -> Bool
  ) {
    self.whileActive = whileActive
    self.otherwise = otherwise
    self.isActive = isActive
  }

  public func send(
    _ request: URLRequest, for noteID: UUID
  ) async throws -> (Data, HTTPURLResponse) {
    try await (isActive() ? whileActive : otherwise).send(request, for: noteID)
  }
}
