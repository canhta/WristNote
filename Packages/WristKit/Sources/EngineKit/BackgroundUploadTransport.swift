import Foundation
import NoteKit
import Synchronization
import os

/// The HTTP layer for calls that must outlive the app being suspended: each
/// request's body is written to a file and uploaded from it through a
/// background URLSession, which carries on in another process while the app
/// is suspended and wakes the app when the reply is in.
///
/// A reply that arrives after the app was quit has no caller left to take
/// it; the Note it was for is queued again at the next launch.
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
  public init(configuration: URLSessionConfiguration, uploads: URL) throws {
    try StoragePolicy.createProtectedDirectory(at: uploads)
    self.uploads = uploads
    delegate = UploadDelegate(uploads: uploads)
    session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
  }

  /// The transport the iPhone app uses: one background session, which must
  /// exist only once in the app.
  public static func background(uploads: URL) throws -> BackgroundUploadTransport {
    let configuration = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
    configuration.sessionSendsLaunchEvents = true
    configuration.isDiscretionary = false
    return try BackgroundUploadTransport(configuration: configuration, uploads: uploads)
  }

  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let fileName = UUID().uuidString
    let file = uploads.appending(path: fileName)
    try (request.httpBody ?? Data()).write(to: file)
    var request = request
    request.httpBody = nil
    return try await withCheckedThrowingContinuation { continuation in
      let task = session.uploadTask(with: request, fromFile: file)
      task.taskDescription = fileName
      delegate.wait(for: task.taskIdentifier, continuation)
      task.resume()
    }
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

/// Gathers each upload's reply and hands it to the caller waiting for it.
private final class UploadDelegate: NSObject, URLSessionDataDelegate, Sendable {
  private struct State {
    var waiting: [Int: Reply] = [:]
    var eventWaiters: [CheckedContinuation<Void, Never>] = []
    var eventsFinished = false
  }

  private struct Reply {
    let continuation: CheckedContinuation<(Data, HTTPURLResponse), any Error>
    var data = Data()
  }

  private let uploads: URL
  private let state = Mutex(State())
  private static let logger = Logger(category: "BackgroundUploadTransport")

  init(uploads: URL) {
    self.uploads = uploads
  }

  func wait(
    for task: Int, _ continuation: CheckedContinuation<(Data, HTTPURLResponse), any Error>
  ) {
    state.withLock { $0.waiting[task] = Reply(continuation: continuation) }
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    state.withLock { $0.waiting[dataTask.taskIdentifier]?.data.append(data) }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
  ) {
    removeBody(of: task)
    guard let reply = state.withLock({ $0.waiting.removeValue(forKey: task.taskIdentifier) })
    else {
      Self.logger.info("Upload \(task.taskIdentifier) finished with no caller waiting")
      return
    }
    if let error {
      reply.continuation.resume(throwing: error)
    } else if let response = task.response as? HTTPURLResponse {
      reply.continuation.resume(returning: (reply.data, response))
    } else {
      reply.continuation.resume(throwing: URLError(.badServerResponse))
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

  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    try await (isActive() ? whileActive : otherwise).send(request)
  }
}
