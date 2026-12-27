import Foundation

/// How long a review goes on pushing what it has to write while other pushes come first: many writers take their turns, of
/// some seconds each, for minutes.
let boundOfAReviewsPushes: Duration = .seconds(10 * 60)

/// The same of `one-gate review close`, which a session waits for, and runs again.
let boundOfAClosingsPushes: Duration = .seconds(2 * 60)

/// The clock by which a change that lost to another push is tried again, which a test gives its own.
struct ClockOfPushes: Sendable {
  var now: @Sendable () -> ContinuousClock.Instant = { .now }
  /// Waits before the next try, a while of random length, so that two that lost do not march together.
  var pause: @Sendable () throws -> Void = { try pauseBeforeTheNextTry() }

  /// The one of a change that is to be over at `end`, by which its pause is over too.
  static func endingAt(_ end: ContinuousClock.Instant) -> ClockOfPushes {
    ClockOfPushes(pause: { try pauseBeforeTheNextTry(until: end) })
  }
}

private func pauseBeforeTheNextTry(until end: ContinuousClock.Instant? = nil) throws {
  let over = ContinuousClock.now + .milliseconds(Int.random(in: 200...2000))
  while ContinuousClock.now < min(over, end ?? over) {
    try refuseIfInterrupted()
    usleep(50_000)
  }
  try refuseIfInterrupted()
}

/// The tries of one change that other pushes come before.
struct TriesOfAPush {
  private let bound: Duration
  private let clock: ClockOfPushes
  private let began: ContinuousClock.Instant
  private var said: ContinuousClock.Instant?
  /// How many of them another push came before.
  private(set) var lost = 0

  init(atMost bound: Duration, by clock: ClockOfPushes) {
    (self.bound, self.clock, began) = (bound, clock, clock.now())
  }

  /// The whole seconds since the first began.
  var took: Int64 { (clock.now() - began).components.seconds }

  /// Another push came first: waits and answers true while the bound lasts. The first such try is said by `line`, and after
  /// it one a minute.
  mutating func goesOnAfterALoss(saying line: String, say: (Line) -> Void) throws -> Bool {
    lost += 1
    let now = clock.now()
    guard now - began < bound else { return false }
    if said.map({ now - $0 >= .seconds(60) }) ?? true {
      said = now
      say(
        .passed("\(line) (try \(lost + 1), \(took)s of \(bound.components.seconds)s at the most)"))
    }
    try clock.pause()
    return true
  }

  /// Says how it ended where a try was lost before: `what` is on origin.
  func saysThatItIsPushed(_ what: String, say: (Line) -> Void) {
    guard lost > 0 else { return }
    say(.passed("one-gate review: \(what) is pushed at try \(lost + 1), after \(took)s"))
  }
}
