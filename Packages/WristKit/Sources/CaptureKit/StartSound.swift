/// The short audible signal that tells people nearby a Recording is starting
/// (App Review 2.5.14). It plays before capture begins, so it is not in the
/// Recording, and must come back within a couple of seconds, or throw.
public protocol StartSound: Sendable {
  func play() async throws
}
