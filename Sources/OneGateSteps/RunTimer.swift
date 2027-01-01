package import Foundation
import Synchronization

/// How long one run of every step took: what a later run is compared with, and what says which step or test to make
/// faster first. It names no machine but by its kind, as a note of it is public where the repository is.
package struct RunTimes: Codable, Equatable {
  package struct Step: Codable, Equatable {
    package let name: String
    /// Of its work, what it waited for its turn left out, but where `countsItsWaits`.
    package let seconds: Int64
    package let passed: Bool
    /// What it waited for its turn, none where it waited for nothing; nil in the times that a OneGate before these kept.
    package let waits: [Wait]?
    /// Nil for a step whose record tells of no suite.
    package let suites: SlowestSuites?
    /// Nil for a step that is no test's, for one that failed before its runner counted them, and in the times that a OneGate
    /// before these kept.
    package let tests: Tests?

    package init(
      name: String, seconds: Int64, passed: Bool, waits: [Wait] = [],
      suites: SlowestSuites = SlowestSuites(), tests: Tests? = nil
    ) {
      self.name = name
      self.seconds = seconds
      self.passed = passed
      self.waits = waits
      self.suites = suites.slowest.isEmpty ? nil : suites
      self.tests = tests
    }

    /// Whether `seconds` hold what it waited for its turn too, if it did, as a OneGate kept them that told no wait apart.
    package var countsItsWaits: Bool { waits == nil }
  }
  package struct Wait: Codable, Equatable, Sendable {
    /// As the lines of the wait name it.
    package let what: String
    package let seconds: Int64
  }
  package struct Test: Codable, Equatable, Sendable {
    package let name: String
    package let seconds: Double
  }
  /// How many tests a step ran, as its runner counted them once they ended: the skipped are among the ran, as each
  /// runner's own line says.
  package struct Tests: Codable, Equatable, Sendable {
    package let ran: Int
    package let skipped: Int
  }

  package let began: Date
  /// HEAD, nil when the files were not all as it has them.
  package let commit: String?
  /// `Linux, Swift 6.4.3`.
  package let on: String
  /// `GitHub's, 4 cores`: the times of one kind say nothing of another's.
  package let machine: String
  package let passed: Bool
  package var seconds: Int64
  package var steps: [Step]
  package let slowestTests: [Test]
}

/// What the names of the times that are no part's begin with.
package let ofTheGateItself = "gate/"

/// How many of a run's tests its times name, and how many of the suites of each step.
private let slowestKept = 20

/// The suites of a step that took longest, each with the seconds of its tests, the slowest first.
package struct SlowestSuites: Codable, Equatable, Sendable {
  package private(set) var slowest: [RunTimes.Test] = []
  /// How many more there were.
  package private(set) var leftOut = 0

  package init() {}

  package init(of seconds: [String: Double]) {
    slowest = theSlowest(of: seconds)
    leftOut = seconds.count - slowest.count
  }
}

private func theSlowest(of seconds: [String: Double]) -> [RunTimes.Test] {
  seconds.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(slowestKept)
    .map { RunTimes.Test(name: $0.key, seconds: $0.value) }
}

/// Takes the times of the run that is under way on this thread; none is, but in a run of every step.
package final class RunTimer: Sendable {
  @TaskLocal package static var current: RunTimer?

  private struct Taken {
    var steps: [RunTimes.Step] = []
    var tests: [String: Double] = [:]
  }

  private let began = Date()
  private let clock = ContinuousClock.now
  // one-owner: synchronous-caller: checks side by side add to it in the blocks of Threads, which the system calls and which can await nothing
  private let taken = Mutex(Taken())

  package init() {}

  /// Of what is no part's, and waits for no turn.
  package func step(_ name: String, since began: ContinuousClock.Instant, passed: Bool) {
    add(RunTimes.Step(name: name, seconds: seconds(since: began), passed: passed))
  }

  func step(_ name: String, took time: TimeOfAStep, passed: Bool) {
    add(
      RunTimes.Step(
        name: name, seconds: time.worked, passed: passed, waits: time.waits, suites: time.suites,
        tests: time.tests))
  }

  private func add(_ step: RunTimes.Step) { taken.withLock { $0.steps.append(step) } }

  /// The tests that swift test or xcodebuild says ended in `output`, each with its own seconds.
  func tests(in output: String) {
    for line in output.split(separator: "\n") {
      guard let (name, time) = testTime(line) else { continue }
      taken.withLock { $0.tests[name] = max($0.tests[name] ?? 0, time) }
    }
  }

  /// Nil when no step ran, as where every one had passed for these files already: such a run has no times.
  package func times(commit: String?, on toolchain: String, passed: Bool) -> RunTimes? {
    let taken = taken.withLock { $0 }
    if taken.steps.allSatisfy({ $0.name.hasPrefix(ofTheGateItself) }) { return nil }
    return RunTimes(
      began: began, commit: commit, on: toolchain,
      machine:
        "\(isOnGitHub ? "GitHub's" : "own"), \(ProcessInfo.processInfo.processorCount) cores",
      passed: passed, seconds: seconds(since: clock), steps: taken.steps,
      slowestTests: theSlowest(of: taken.tests))
  }
}

/// The name and the seconds of the test a line ends; nil of one that was skipped, which took none,
/// and of one that cancelled itself, whose time is of no whole test.
func testTime(_ line: Substring) -> (name: String, seconds: Double)? {
  guard line.contains(" seconds"), case .ended(let name, let seconds) = testLine(line) else {
    return nil
  }
  return (name, seconds)
}
