import Foundation

// What Swift Testing writes for programs, its event stream, one record of JSON on a line. A test's words may be missing from
// what `swift test` prints, as SwiftPM 6.4.3 gives the process of the tests a pipe, reads it 4096 bytes at a time and passes
// a piece on only where it is whole UTF-8 (`TestRunner.test(at:outputHandler:)`): one that ends within a character is
// dropped, and with it all up to the next piece that begins and ends between two, which is often some whole messages and no
// torn line: ordinary runs of 2020 small tests that passed lost up to hundreds of their lines. And Swift Testing passes over an error of its own writes, as EAGAIN is on that pipe while it is full, once a
// child that a test started has set O_NONBLOCK on it. The stream goes from the tests' process to a file, flushed at each
// record, and through neither.

/// The lowest version that says whether an issue fails its test. It is none of the experimental ones, whose records hold a
/// case's arguments too, so those are not told.
let versionOfTheEventStream = "6.3"

func wordsOfTheEventStream(to path: String) -> [String] {
  ["--event-stream-output-path", path, "--event-stream-version", versionOfTheEventStream]
}

/// What the event stream of a run says of its tests. The stream grows with the run, so it is read a line at a time; what is
/// held of it grows with the list of the run's tests alone, and is bounded else.
struct EventStreamOfARun {
  static let mostIssues = 1000
  static let mostBytesOfTheirWords = 4 << 20
  static let mostBytesOfARecord = 1 << 20
  static let mostNotListed = 20

  /// The issues that failed a test, each with the test as `swift test list` names it, and its place before its words.
  private(set) var issues: [(test: String, text: String)] = []
  private(set) var issuesLeftOut = 0
  /// Whether an issue failed a test, or a test or the run is said to have failed.
  private(set) var saysATestFailed = false
  /// How often a test of each name began, and ended without being skipped, as two files of a target may hold one name.
  private(set) var started: [String: Int] = [:]
  private(set) var ended: [String: Int] = [:]
  /// With each that cancelled itself, of a name no more than the list has.
  private(set) var skipped: [SkippedTest] = []
  /// How many of `skipped` of each name were left out, and so never began, as one that cancelled itself did.
  private var leftOut: [String: Int] = [:]
  /// The tests that ended or were skipped and that the list of the run's tests does not hold, the first of them.
  private(set) var notListed: [String] = []
  /// The names that are shown of the listed tests that have one of their own.
  private(set) var shown: [String: String] = [:]

  /// Why no test can be told by it, nil where it was read from its beginning.
  private(set) var notRead: String?
  /// Whether each process of tests that began a run wrote its end too.
  private(set) var isCut = false

  /// Why no count is taken from it, nil where it is whole.
  var amiss: String? { notRead ?? (isCut ? "ends before the run did" : nil) }

  init(file path: String, listed: [ListedSwiftTest]) {
    guard FileManager.default.fileExists(atPath: path) else {
      // SwiftPM joins the streams of several test products once the last of them has ended
      notRead = "is not there, as of a run that was ended before swift test wrote it"
      return
    }
    let names = listed.reduce(into: [String: Int]()) { $0[$1.name, default: 0] += 1 }
    var skips: [String: Int] = [:]
    var (begun, over, bytesOfWords, unread) = (0, 0, 0, 0)
    var isLastUnread = false
    do {
      var bytes = try BytesRead(file: path, printedBy: ["swift", "test"])
      while let line = try LineOfTheStream(from: &bytes, keeping: Self.mostBytesOfARecord) {
        isLastUnread = false
        // of the records of a long run most are of the cases of its tests' arguments, of any length, and nothing of one is read
        let kinds = Self.kindsNamed(in: line.beginning)
        if line.isOneWholeRecord, !kinds.isEmpty, kinds.isSubset(of: Self.kindsNotRead) { continue }
        guard !kinds.isDisjoint(with: Self.kindsRead),
          let event = try? JSONDecoder().decode(EventRecord.self, from: line.beginning).payload
        else {
          (unread, isLastUnread) = (unread + 1, true)
          continue
        }
        switch event.kind {
        case "function":
          if names[event.test] != nil { shown[event.test] = event.displayName }
        case "runStarted": begun += 1
        case "runEnded":
          over += 1
          saysATestFailed = saysATestFailed || event.isAFailure
        case "issueRecorded" where event.issue?.isFailure != false:
          saysATestFailed = true
          let text = event.text
          let bytes = bytesOfWords + text.utf8.count
          if issues.count < Self.mostIssues, bytes <= Self.mostBytesOfTheirWords {
            bytesOfWords = bytes
            issues.append((event.test, text))
          } else {
            issuesLeftOut += 1
          }
        case "testStarted" where event.isOfAFunction:
          if names[event.test] != nil { started[event.test, default: 0] += 1 }
        case "testEnded" where event.isOfAFunction, "testSkipped" where event.isOfAFunction:
          saysATestFailed = saysATestFailed || event.isAFailure
          guard let times = names[event.test] else {
            if notListed.count < Self.mostNotListed { notListed.append(event.test) }
            continue
          }
          if event.isASkip {
            // however often the stream says it
            guard skips[event.test, default: 0] < times else { continue }
            skips[event.test, default: 0] += 1
            if event.kind == "testSkipped" { leftOut[event.test, default: 0] += 1 }
            var reason = event.reasonOfTheSkip(shownAs: shown[event.test])
            if let its = reason {
              if bytesOfWords + its.utf8.count <= Self.mostBytesOfTheirWords {
                bytesOfWords += its.utf8.count
              } else {
                reason = "left out here, as what is held of the run's words is bounded"
              }
            }
            skipped.append(SkippedTest(name: event.test, reason: reason))
          } else {
            ended[event.test, default: 0] += 1
          }
        default: break
        }
      }
    } catch {
      notRead = "cannot be read: \(error)"
      return
    }
    // a process that is killed within a record leaves the beginning of one
    if isLastUnread { unread -= 1 }
    isCut = begun == 0 || over < begun || isLastUnread
    if unread > 0 {
      notRead =
        "has \(unread) records that are longer than is read, or are not whole, of an event's form and of a kind that is known"
    }
  }

  /// Of the payloads that `init` reads something of, a test function's own among them.
  private static let kindsRead: Set<String> = [
    "function", "runStarted", "runEnded", "issueRecorded", "testStarted", "testEnded",
    "testSkipped",
  ]
  /// Of the other payloads that Swift Testing of Swift 6.4.3 writes, of which nothing is read: a record of one is passed over
  /// where it is whole. One of a kind that is in neither set may say what is not known here.
  private static let kindsNotRead: Set<String> = [
    "suite", "testCaseStarted", "testCaseEnded", "testCaseCancelled", "testCancelled",
    "valueAttached",
  ]
  /// Of the records themselves, each of which has a payload with a kind of its own.
  private static let kindsOfRecords: Set<String> = ["event", "test"]
  private static let beginningOfAKind = Data(#""kind":""#.utf8)
  /// How a record begins, how one of either form begins after its first byte, where a process ended within one and another's
  /// follows it on the same line, and how one of the version read ends.
  static let beginningOfARecord = Data(#"{"kind":""#.utf8)
  static let beginningsOfRecords = [#"{"kind":"event","#, #"{"kind":"test","#].map {
    Data($0.utf8)
  }
  static let endOfARecord = Data(#"},"version":"\#(versionOfTheEventStream).0"}"#.utf8)

  /// Whether `line`, of which all is held, is one whole record: it begins as a record does and ends as one does, and no other
  /// begins within it, as one does where a process ended within a record and another's follows on the same line. The beginning of
  /// one too long to be held, of which the end is not held, is not.
  static func isOneWholeRecord(_ line: Data) -> Bool {
    !holdsABeginning(line.dropFirst()) && line.starts(with: beginningOfARecord)
      && endHeld(of: line) == endOfARecord
  }

  /// As many of the last bytes as a record's end has.
  static func endHeld(of bytes: Data) -> Data { Data(bytes.suffix(endOfARecord.count)) }

  /// Whether a record begins within `bytes`, which are past the start of a line.
  static func holdsABeginning(_ bytes: Data.SubSequence) -> Bool {
    beginningsOfRecords.contains { bytes.range(of: $0) != nil }
  }

  /// The kinds of the payloads that begin in `line`, which may be the beginning of a record alone: Swift Testing writes the
  /// kind before the messages, whose length nothing bounds. It is more than one where a process ended within a record and
  /// another's follows on the same line. The words of a message are none, as each quote in a string of JSON is escaped.
  /// One longer than every kind that is known, or cut before its end, is answered as the empty one, which is none of them.
  static func kindsNamed(in line: Data) -> Set<String> {
    let longest = kindsRead.union(kindsNotRead).union(kindsOfRecords).map(\.utf8.count).max() ?? 0
    var kinds: Set<String> = []
    var bytes = line[...]
    while let key = bytes.range(of: beginningOfAKind) {
      bytes = bytes[key.upperBound...]
      let end = bytes.prefix(longest + 1).firstIndex(of: UInt8(ascii: "\""))
      kinds.insert(end.map { String(decoding: bytes[..<$0], as: UTF8.self) } ?? "")
    }
    return kinds.subtracting(kindsOfRecords)
  }

  /// The names of `listed` whose tests are fewer in `counted`, each as often as it lacks one.
  private func lacking(_ counted: [String: Int], of listed: [ListedSwiftTest]) -> [String] {
    var left = counted
    return listed.map(\.name).filter { name in
      guard let times = left[name], times > 0 else { return true }
      left[name] = times - 1
      return false
    }
  }

  /// Whether `name`, as a line that is printed of a test has it, is that of `test`: its own name in quotes, or the last parts
  /// of the function's, whole ones, as `data()` is no `a()`.
  func isPrinted(_ test: String, as name: String) -> Bool {
    test == name || test.hasSuffix(".\(name)") || test.hasSuffix("/\(name)")
      || shown[test].map { "\"\($0)\"" } == name
  }

  func notRun(of listed: [ListedSwiftTest]) -> [String] {
    var counted = ended
    for test in skipped { counted[test.name, default: 0] += 1 }
    return lacking(counted, of: listed)
  }

  func startedAndNotEnded(of listed: [ListedSwiftTest]) -> [String] {
    var over = ended
    // of those skipped, the ones that cancelled themselves began
    for test in skipped { over[test.name, default: 0] += 1 }
    for (name, times) in leftOut { over[name, default: 0] -= times }
    var begun: [ListedSwiftTest] = []
    var left = started
    for test in listed {
      guard let times = left[test.name], times > 0 else { continue }
      left[test.name] = times - 1
      begun.append(test)
    }
    return lacking(over, of: begun)
  }

  func notStarted(of listed: [ListedSwiftTest]) -> [String] {
    // one that was left out never began, and is told as skipped and not as not started
    lacking(started.merging(leftOut, uniquingKeysWith: +), of: listed)
  }
}

/// A line of the stream, of which the beginning is held, however long it is.
private struct LineOfTheStream {
  let beginning: Data
  /// Whether it begins as a record does and ends as one does, and no other begins within it, as one does where a process
  /// ended within a record and another's follows on the same line (`EventStreamOfARun.isOneWholeRecord`).
  let isOneWholeRecord: Bool

  /// Nil once all of `bytes` is taken.
  init?(from bytes: inout BytesRead, keeping most: Int) throws {
    let newline = UInt8(ascii: "\n")
    guard let first = try bytes.piece(endedBy: newline, ofAtMost: most) else { return nil }
    beginning = Data(first.bytes)
    var (isOver, another) = (
      first.isTheLast, EventStreamOfARun.holdsABeginning(beginning.dropFirst())
    )
    var end = EventStreamOfARun.endHeld(of: beginning)
    while !isOver, let next = try bytes.piece(endedBy: newline) {
      // one may begin in what is held of the piece before
      let held = end + next.bytes
      another = another || EventStreamOfARun.holdsABeginning(held[...])
      (isOver, end) = (next.isTheLast, EventStreamOfARun.endHeld(of: held))
    }
    isOneWholeRecord =
      !another && beginning.starts(with: EventStreamOfARun.beginningOfARecord)
      && end == EventStreamOfARun.endOfARecord
  }
}

/// The keys read here alone, as Documentation/ABI/JSON.md of Swift Testing names them, of an event and of a test.
struct EventRecord: Decodable {
  struct Payload: Decodable {
    let kind: String
    /// When the event happened, by the clock of Swift Testing (`Test.Clock`), which is Swift's suspending clock.
    let instant: Instant?
    let issue: Issue?
    let messages: [Message]?
    let testID: String?
    let id: String?
    let displayName: String?

    /// Seconds since the epoch of the suspending clock, as `absolute` of the stream's `instant`.
    struct Instant: Decodable {
      let absolute: Double

      var onTheSuspendingClock: SuspendingClock.Instant {
        SuspendingClock().systemEpoch + .seconds(absolute)
      }
    }

    /// `KiteTests.Kites/flies()` of `KiteTests.Kites/flies()/Kites.swift:8:4`; an issue may be of no test, as one of a task
    /// that Swift Testing did not start.
    var test: String { (testID ?? id ?? "«unknown»").replacing(placeInAnID, with: "") }

    /// A suite's has no place in it.
    var isOfAFunction: Bool { testID?.firstMatch(of: placeInAnID) != nil }

    var isAFailure: Bool { messages?.first?.symbol == "fail" }
    /// By the mark of its end, as a test that cancelled itself after an issue is one that failed.
    var isASkip: Bool { kind == "testSkipped" || messages?.first?.symbol == "skip" }

    var text: String {
      let place = issue?.sourceLocation.map { "\($0.file):\($0.line):\($0.column)" }
      let words = (messages ?? []).map(\.text).joined(separator: "\n")
      return [place, words].compactMap(\.self).joined(separator: ": ")
    }

    /// `why` of `Test off() skipped: "why"` and of `Test off() was cancelled after 0.001 seconds: "why"`, as it was written,
    /// its quotes and line ends in it. What stands before it is told by the test's name, which may hold the same signs.
    func reasonOfTheSkip(shownAs displayName: String?) -> String? {
      let words = messages?.first?.text ?? ""
      let name = displayName.map { "Test \"\($0)\"" }
      let rest =
        name.flatMap { words.hasPrefix($0) ? words.dropFirst($0.count) : nil } ?? words[...]
      guard let quote = rest.range(of: ": \""), rest.hasSuffix("\"") else { return nil }
      return String(rest[quote.upperBound...].dropLast())
    }
  }
  struct Issue: Decodable {
    let isFailure: Bool?
    let sourceLocation: Place?
  }
  struct Place: Decodable {
    let fileID: String
    let line: Int
    let column: Int

    var file: Substring { fileID.split(separator: "/").last ?? "" }
  }
  struct Message: Decodable {
    let symbol: String?
    let text: String
  }

  let payload: Payload
}

/// How the ID of a test function ends.
var placeInAnID: Regex<Substring> { /\/[^\/]+\.swift:[0-9]+:[0-9]+$/ }

/// Refuses a run that was to run `listed`, by the one source that its tests are counted from: its event stream where that is
/// whole, and else what `swift test` printed (`refuseSwiftTestsOtherThan`), of which SwiftPM may have dropped a piece. A failure
/// that either of the two tells of refuses it whichever that source is. Answers the tests it skipped, and what is said of the
/// source where it is the second.
func skippedOfSwiftTestsThatPassed(
  _ listed: [ListedSwiftTest], end: End, output: String, events: EventStreamOfARun, step: String
) throws -> (tests: [SkippedTest], source: String) {
  let notPrinted = { saidOfFailuresNotPrinted(in: output, events: events, step: step) }
  let counts = Dictionary(grouping: listed, by: \.target).mapValues(\.count)
  let failedByTheOutput = testsPrintedAsFailed(output, of: listed, shown: events.shown)
  let failedWithNoError =
    end == .exited(0) && (events.saysATestFailed || !failedByTheOutput.isEmpty)
  // what the tests of a run that was ended did is told by a stream that is cut too, as each record is written at once
  if !failedWithNoError, events.notRead != nil || events.isCut && end == .exited(0) {
    try refuseSwiftTestsOtherThan(
      counts, end: end, output: output, listed: listed, notPrinted: notPrinted)
    return (
      swiftTestsSkipped(output),
      ", counted by what swift test printed, as the run's event stream \(events.amiss ?? "")"
    )
  }
  let notRun = events.notRun(of: listed)
  let said: String
  if end != .exited(0) || failedWithNoError {
    said =
      saidOfASwiftTest(
        endedWith: end,
        but: end != .exited(0)
          ? ""
          : events.saysATestFailed
            ? " and a test failed"
            : ", and its output says what its event stream\(events.amiss.map { ", which \($0)," } ?? "") does not know, "
              + "\(namedInPart(failedByTheOutput))",
        aTestFailed: events.saysATestFailed || !failedByTheOutput.isEmpty, counts: counts)
      + (end == .exited(0)
        ? ""
        : saidOf("the tests started and not ended", events.startedAndNotEnded(of: listed))
          + saidOf(
            "the tests listed that the run's event stream does not show started",
            events.notStarted(of: listed), butAll: listed.count))
  } else if !notRun.isEmpty || !events.notListed.isEmpty {
    said =
      "swift test ended with 0, and by its event stream it did not run what swift test list lists: build the tests again "
      + "(swift build --build-tests) when they changed after they were listed, or the run was another build's"
      + saidOf("the tests listed that did not run", notRun)
      + saidOf("the tests that ran and are not listed, the first of them", events.notListed)
  } else {
    return (events.skipped, "")
  }
  let lines = [why(output), notPrinted()].filter { !$0.isEmpty }.joined(separator: "\n")
  throw Refused(failure(output, why: lines, said: said), end: end == .exited(0) ? nil : end)
}

/// A line of its own of the names, the first of them, empty where there is none, and where they are `all`, as of a run that began nothing.
private func saidOf(_ what: String, _ names: [String], butAll all: Int = .max) -> String {
  names.isEmpty || names.count == all
    ? "" : "\n\(what): \(namedInPart(names))"
}

private func namedInPart(_ names: [String]) -> String {
  let left = names.count - notStartedNamed
  return names.prefix(notStartedNamed).joined(separator: ", ")
    + (left > 0 ? " and \(left) more" : "")
}

/// What the output says that failed: a run, by its last line, and each of `listed` by its own. A line of a test that is not
/// listed is one that a test printed, as one that runs another package's tests.
private func testsPrintedAsFailed(
  _ output: String, of listed: [ListedSwiftTest], shown: [String: String]
) -> [String] {
  var failed = swiftTestRuns(in: output).contains { !$0.passed } ? ["a run that failed"] : []
  // the last part of a name is what a line shows, but of one that has a name of its own
  let names = Set(listed.compactMap { $0.name.split(separator: "/").last.map(String.init) })
  let functions = Set(listed.map { String($0.name.dropFirst($0.target.count + 1)) })
  let own = Set(shown.values.map { "\"\($0)\"" })
  for line in linesOfTests(in: output) where line.contains(" failed after ") {
    guard beginsWithAMark(line), let sign = line.first, "✘\u{100884}".contains(sign),
      case .ended(let name, _)? = testLine(line),
      names.contains(name) || functions.contains(name) || own.contains(name)
    else { continue }
    failed.append(name)
  }
  return failed
}

/// What a refused run's output lacks of why its tests failed: the words its event stream holds, and where that is not whole,
/// each test that failed with an issue of which neither has them. `step` is its part and its name.
func saidOfFailuresNotPrinted(
  in output: String, events stream: EventStreamOfARun, step: String
) -> String {
  var said: [String] = []
  let told = issuesNotPrinted(stream.issues, in: output)
  if !told.isEmpty {
    said.append(
      "the tests below failed for what the run's event stream says, as swift test did not print all of these words:\n"
        + why(told.map(\.line).joined(separator: "\n"), of: "lines of the event stream"))
  }
  let leftOut = stream.issuesLeftOut
  guard
    let amiss = stream.amiss
      ?? (leftOut > 0 ? "has \(leftOut) issues more than are held of one" : nil)
  else { return said.joined(separator: "\n") }
  for test in testsWithIssuesNotPrinted(output) {
    // those told above are words that swift test did not print and that are not lacking
    let held = told.count { stream.isPrinted($0.test, as: test.name) }
    let lacking = test.issues - test.printed - held
    guard lacking > 0 else { continue }
    let alone =
      test.name.hasPrefix("\"")
      ? "\(filterOfARunByHand) and a part of its function's name, which stands below this one in its file"
      : "\(filterOfARunByHand) \(quotedForTheShell(test.name))"
    let ofTheStream =
      held == 0 ? "" : " and the lines of the event stream above hold those of \(held) more"
    let what =
      test.printed + held == 0
      ? "swift test printed the words of 0: why it failed is not known"
      : "the words of \(lacking) of them are lacking: swift test printed those of \(test.printed)\(ofTheStream)"
    said.append(
      "the test \(test.name) failed with \(test.issues) \(test.issues == 1 ? "issue" : "issues"), and \(what)"
        + "\(test.printed + held == 0 ? ", as" : ", and") the run's event stream \(amiss): run it alone, by "
        + "one-gate test --step \(quotedForTheShell(step)) \(alone)")
  }
  return said.joined(separator: "\n")
}

/// The tests whose last line counts more issues that fail a test than were printed of it, in the order they ended. Those of
/// one name in two targets are counted as one.
func testsWithIssuesNotPrinted(
  _ output: String
) -> [(name: String, issues: Int, printed: Int)] {
  var names: [String] = []
  var issues: [String: Int] = [:]
  var printed: [String: Int] = [:]
  for line in linesOfTests(in: output) {
    if line.contains(" recorded an issue") {
      if let its = line.firstMatch(
        of: /[✘\u{100884}]\ +Test\ (".*?"|[^"].*?)\ recorded\ an\ issue(?=\ at\ |\ with\ |:)/)
      {
        printed[String(its.1), default: 0] += 1
      }
    } else if line.contains(" failed after "),
      let its = line.firstMatch(
        of:
          /[✘\u{100884}]\ +Test\ (.*[)"])(?:\ with\ [0-9]+\ test\ cases?)?\ failed\ after\ [0-9.]+\ seconds\ with\ ([0-9]+)\ issues?(?:\ \(including\ (.*)\))?\.$/
      ), let all = Int(its.2)
    {
      let name = String(its.1)
      let ofNoFailure = (its.3 ?? "").split(separator: " ").compactMap { Int($0) }.reduce(0, +)
      if issues[name] == nil { names.append(name) }
      issues[name, default: 0] += all - ofNoFailure
    }
  }
  return names.map { ($0, issues[$0] ?? 0, printed[$0] ?? 0) }.filter { $0.1 > $0.2 }
}
