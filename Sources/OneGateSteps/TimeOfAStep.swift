import Synchronization

/// The time of one check or step under way, its work told from what it waited for its turn at something the machine has one
/// of: a simulator, the screen, another lock of OneGate's. What a program of the step waits for by itself is not seen here,
/// and counts as its work.
final class TimeOfAStep: Sendable {
  /// That of the check or step under way on this thread.
  @TaskLocal static var current: TimeOfAStep?

  private struct Taken {
    /// In the order they began.
    var waits: [(what: String, time: Duration)] = []
    var suites = SlowestSuites()
    var tests: RunTimes.Tests?
    var ended: ContinuousClock.Instant?
  }

  let clock: ClockOfBounds
  private let began: ContinuousClock.Instant
  // one-owner: synchronous-caller: the step's work is a synchronous closure, which may wait on another thread than the one that began it
  private let taken = Mutex(Taken())

  init(by clock: @escaping ClockOfBounds) {
    self.clock = clock
    began = clock()
  }

  func waited(_ time: Duration, for what: String) {
    taken.withLock { taken in
      if let at = taken.waits.firstIndex(where: { $0.what == what }) {
        taken.waits[at].time += time
      } else {
        taken.waits.append((what, time))
      }
    }
  }

  /// Its time goes no further: of checks side by side each is told once all have ended.
  func end() {
    let now = clock()
    taken.withLock { $0.ended = now }
  }

  func ran(_ suites: SlowestSuites) { taken.withLock { $0.suites = suites } }

  /// How many tests it ran, as its runner counted them once they ended; told where the runner says its count too.
  func ran(tests: Int, skipped: Int) {
    taken.withLock { $0.tests = RunTimes.Tests(ran: tests, skipped: skipped) }
  }

  /// Whole seconds, those that took none left out.
  var waits: [RunTimes.Wait] {
    taken.withLock { $0.waits }.compactMap { what, time in
      time.components.seconds > 0
        ? RunTimes.Wait(what: what, seconds: time.components.seconds) : nil
    }
  }

  var suites: SlowestSuites { taken.withLock { $0.suites } }

  /// Nil where its runner counted none, as it failed before they ended.
  var tests: RunTimes.Tests? { taken.withLock { $0.tests } }

  /// The seconds of its work so far.
  var worked: Int64 { workedSoFar.components.seconds }

  private var workedSoFar: Duration {
    let taken = taken.withLock { $0 }
    return (taken.ended ?? clock()) - began - taken.waits.reduce(Duration.zero) { $0 + $1.time }
  }

  /// `work`'s answer, and the seconds it took but for what it waited.
  func timed<Made>(_ work: () throws -> Made) rethrows -> (made: Made, seconds: Int64) {
    let before = workedSoFar
    let made = try work()
    return (made, (workedSoFar - before).components.seconds)
  }

  /// As a line tells it: `340s, after a wait of 2669s for this Mac's turn for an iOS simulator`.
  var said: String { "\(worked)s\(saidOfWaits(waits))" }
}

/// What stands after the seconds of a step's work, nothing where it waited for nothing.
package func saidOfWaits(_ waits: [RunTimes.Wait]) -> String {
  if waits.isEmpty { return "" }
  return ", after a wait of "
    + waits.map { "\($0.seconds)s for \($0.what)" }.joined(separator: " and ")
}
