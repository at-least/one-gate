import Foundation

/// What `swift package` answers to `words` of the package in `folder`, asked in a build folder of this call's own: in the
/// package's own it would wait for the lock of a build or a test that runs there. It is for a question that needs nothing
/// a build made or fetched, as `describe` and `dump-package` do not.
package func answerOfSwiftPackage(_ words: [String], in folder: String) throws -> String {
  try inFolder { scratch in
    try answer(["swift", "package", "--scratch-path", scratch] + words, in: folder)
  }
}

/// `options` are the build's, the build system's among them: the list reads what that build made. `seconds` bound each
/// of the two programs it runs.
package func swiftTests(
  package: String, options: [String] = [], stoppingAfter bound: Duration = programTimeBound
)
  throws -> [String: Int]
{
  // asked in the package's build folder, as the list after it needs that folder and waits for a build there itself
  let targets = try swiftTestTargets(
    description: try answer(
      ["swift", "package", "describe", "--type", "json"], in: package, stoppingAfter: bound))
  guard !targets.isEmpty else {
    throw Refused(
      "the package in \(package) has no test target: add one (.testTarget) to its Package.swift")
  }
  let counts = swiftTestsByTarget(
    list: try answer(
      ["swift", "test", "list", "--skip-build"] + options, in: package, stoppingAfter: bound))
  let empty = targets.filter { counts[$0.c99name] == nil }
  guard empty.isEmpty else {
    let named = empty.map { "\($0.name) (\($0.path))" }.joined(separator: ", ")
    throw Refused(
      "the test targets of \(package) that hold no test, \(named): write a test in each, or delete the target from "
        + "Package.swift; or build the tests again (swift build --build-tests) when they were written after the last build"
    )
  }
  return counts
}

private struct SwiftTarget: Decodable {
  package let name: String
  let c99name: String
  package let path: String
  let type: String
}

private func swiftTestTargets(description: String) throws -> [SwiftTarget] {
  struct Package: Decodable {
    let targets: [SwiftTarget]
  }
  return try JSONDecoder().decode(Package.self, from: Data(description.utf8)).targets.filter {
    $0.type == "test"
  }
}

func swiftTestsByTarget(list: String) -> [String: Int] {
  var counts: [String: Int] = [:]
  for test in listedSwiftTests(in: list) { counts[test.target, default: 0] += 1 }
  return counts
}

func listedSwiftTests(in list: String) -> [ListedSwiftTest] {
  var tests: [ListedSwiftTest] = []
  // a test's name may hold spaces, as a raw identifier: what the build prints is told by the line's shape
  for listed in list.split(separator: "\n") {
    // two tests of one name are each listed with their file after them: Target.name()/File.swift:261:2
    let line =
      listed.range(of: #"\)/[^/]+\.swift:[0-9]+:[0-9]+$"#, options: .regularExpression).map {
        listed[..<listed.index(after: $0.lowerBound)]
      } ?? listed
    let target = line.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
    guard !target.isEmpty, line.dropFirst(target.count).first == ".", line.hasSuffix(")") else {
      continue
    }
    // Target.Suite/Inner/name(), and Target.name() for a function of the file's own, whose raw name may hold a /
    let rest = line.dropFirst(target.count + 1)
    // a raw name of a suite is listed in its backticks, as `a suite`
    let raw = rest.first == "`" ? rest.dropFirst().firstIndex(of: "`") : nil
    let suite = raw.map { rest[...$0] } ?? rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
    let isInASuite = !suite.isEmpty && rest.dropFirst(suite.count).first == "/"
    tests.append(
      ListedSwiftTest(
        target: String(target), suite: isInASuite ? String(suite) : nil, name: String(line)))
  }
  return tests
}

/// The tests of XCTest in the list: Target.Class/testName, with no parentheses.
func xcTests(in list: String) -> [String] {
  list.split(separator: "\n").filter { $0.wholeMatch(of: /\w+\.\w+\/\w+/) != nil }.map(String.init)
}

/// A test target that ran no test would exit 0 too, and one run cannot stand for two targets of one count. The default
/// build system runs each target in a run of its own, the native one every target in one.
package func swiftTestsPassed(_ output: String, counts: [Int]) -> Bool {
  RunTimer.current?.tests(in: output)
  let runs = swiftTestRuns(in: output).map(\.tests)
  return !counts.isEmpty && swiftTestRuns(in: output).allSatisfy { $0.passed && $0.tests > 0 }
    && (runs.sorted() == counts.sorted() || runs == [counts.reduce(0, +)])
}

/// `listed` are the tests the run was to run, as `swift test list` lists them, of which those that never started are
/// named beside those that started and did not end. `notPrinted` says what failed tests of which the output has no word, and
/// is asked of a run that is refused alone.
package func refuseSwiftTestsOtherThan(
  _ counts: [String: Int], end: End, output: String, listed: [ListedSwiftTest],
  notPrinted: () -> String = { "" }
) throws {
  RunTimer.current?.tests(in: output)
  if end == .exited(0), swiftTestsPassed(output, counts: Array(counts.values)) { return }
  let runs = swiftTestRuns(in: output)
  let said: String
  let aRunFailed = runs.contains { !$0.passed }
  if end != .exited(0) || aRunFailed {
    said = saidOfASwiftTest(
      endedWith: end, but: end == .exited(0) ? " and a run failed" : "", aTestFailed: aRunFailed,
      counts: counts)
  } else {
    var unmatched = runs.map(\.tests)
    var missed: [String] = []
    for (target, tests) in counts.sorted(by: { $0.key < $1.key }) {
      if let run = unmatched.firstIndex(of: tests) {
        unmatched.remove(at: run)
      } else {
        missed.append("\(target) \(tests)")
      }
    }
    let extra = unmatched.map(String.init).joined(separator: ", ")
    said =
      missed.isEmpty
      ? "runs of \(extra) tests match no test target counted: run the targets counted alone (swift test --filter)"
      : "no passed run held the tests of \(missed.joined(separator: ", ")), each target's in a run of its own or "
        + "every target's, \(counts.values.reduce(0, +)), in one: build the tests again (swift build --build-tests) "
        + "when they changed after they were counted, or the run was another build's"
  }
  // the last lines of hundreds run side by side seldom hold the start of the one that hung or crashed the run
  let named =
    end == .exited(0)
    ? "" : saidOfTestsNotEnded(output) + saidOfTestsNotStarted(output, listed: listed, end: end)
  let lines = [why(output), notPrinted()].filter { !$0.isEmpty }.joined(separator: "\n")
  throw Refused(
    failure(output, why: lines, said: said + named), end: end == .exited(0) ? nil : end)
}

/// How a refused `swift test` ended, `but` behind an end that is well, and what is to be mended. In a run that was stopped
/// that is what `aTestFailed` knows to have failed, and else no test.
func saidOfASwiftTest(
  endedWith end: End, but: String, aTestFailed: Bool, counts: [String: Int]
) -> String {
  let wanted = counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
    .joined(separator: ", ")
  let whole = "as each test target's tests were to run and pass, \(wanted)"
  if case .stoppedByThisProcess = end {
    return
      "swift test ended with \(end.whatHappenedInAStep(mend: nil, ifStopped: aTestFailed ? ["mend what failed"] : [])), \(whole)"
  }
  return "swift test ended with \(end.whatHappened)\(but): mend what failed, \(whole)"
}

/// Empty where each that started ended.
func saidOfTestsNotEnded(_ output: String) -> String {
  let unended = testsStartedAndNotEnded(output)
  return unended.isEmpty
    ? "" : "\nthe tests started and not ended: \(unended.joined(separator: ", "))"
}

/// Swift Testing's and XCTest's, in the order they started; a name started twice, as two targets may hold it, is
/// ended twice.
func testsStartedAndNotEnded(_ output: String) -> [String] {
  var started: [String] = []
  var ended: [String: Int] = [:]
  for line in output.split(separator: "\n") {
    switch testLine(line) {
    case .started(let name): started.append(name)
    case .ended(let name, _), .skipped(let name, _): ended[name, default: 0] += 1
    case .warned, nil: continue
    }
  }
  return started.filter { name in
    guard let times = ended[name], times > 0 else { return true }
    ended[name] = times - 1
    return false
  }
}

/// How many tests that never started are named; the list of all is swift test list's.
let notStartedNamed = 40

/// Empty where every test listed started, and where none did, as of a build that failed. A run ended from outside loses
/// what it had not written yet: the test that hung may have no line at all.
func saidOfTestsNotStarted(_ output: String, listed: [ListedSwiftTest], end: End) -> String {
  var started: [String: Int] = [:]
  for line in output.split(separator: "\n") {
    if case .started(let name)? = testLine(line) { started[name, default: 0] += 1 }
  }
  let displayed = started.filter { $0.key.hasPrefix("\"") }.values.reduce(0, +)
  // a run says a test's own name, the end of the one listed: Target.Suite/name() and Target.name()
  let left = listed.filter { test in
    for at in test.name.indices where test.name[at] == "/" || test.name[at] == "." {
      let name = String(test.name[test.name.index(after: at)...])
      if let times = started[name], times > 0 {
        started[name] = times - 1
        return false
      }
    }
    return true
  }
  if left.isEmpty || left.count == listed.count { return "" }
  let names = left.prefix(notStartedNamed).map(\.name).joined(separator: ", ")
  let more = left.count > notStartedNamed ? " and \(left.count - notStartedNamed) more" : ""
  let byDisplayName =
    displayed == 0
    ? ""
    : " (\(displayed) that started show a display name, which the list does not hold, so are among these)"
  let said =
    "\nthe tests listed that the output does not show started, \(left.count)\(byDisplayName): \(names)\(more)"
  // one past its bound was given the time to write all it held
  if case .stoppedByThisProcess = end { return said }
  return said
    + ". A test writes its lines to a file in blocks, so the last of them are lost when the run is ended: the one that "
    + "ended it may be among these"
}

/// Each test a run of Swift Testing's skipped, and each that cancelled itself. One of XCTest's is in no such run, as a package
/// that has any is refused before.
func swiftTestsSkipped(_ output: String) -> [SkippedTest] {
  let lines = linesOfTests(in: output)
  return lines.enumerated().compactMap { at, line in
    guard case .skipped(let name, let quoted)? = testLine(line) else { return nil }
    return SkippedTest(
      name: name, reason: quoted.map { reasonOfSwiftTesting($0, before: lines[(at + 1)...]) })
  }
}

/// Said after the first line of a reason, or of a warning, where the lines after it may be more of it.
private let mayGoOn = " … (its first line: it may go on in the lines printed after it)"

/// How the line of an issue ends that a test recorded by words of its own, which stand on the lines after it.
private let byWordsOfItsOwn = ": Issue recorded"

/// Each warning a run's tests and suites recorded, its lines as they were printed but for their marks and indents: the test
/// with its arguments, the place, and the words. Swift Testing writes a warning at once: its line, a line that begins with
/// `↳` for each comment, and the further lines of a comment indented by two spaces, by which the last of them is told, but
/// where the test printed a line so indented next.
func swiftTestsWarnings(_ output: String) -> [String] {
  let lines = linesOfTests(in: output)
  var warnings: [String] = []
  var at = 0
  while at < lines.count {
    guard case .warned(let name, let said)? = testLine(lines[at]) else {
      at += 1
      continue
    }
    at += 1
    var head = "\(name)\(said)"
    if !head.hasSuffix(byWordsOfItsOwn) {
      // an argument, or the description of an error, may hold line ends, and what stands there is not indented
      let bound = min(lines.count, at + issueLinesKept)
      let next = lines[at..<bound].firstIndex(where: beginsWithAMark) ?? bound
      let more = lines[at..<next]
      if let last = more.firstIndex(where: { $0.hasSuffix(byWordsOfItsOwn) }) {
        head += "\n" + lines[at...last].joined(separator: "\n")
        at = last + 1
      } else if next < lines.count, comment(of: lines[next]) != nil {
        head += more.map { "\n\($0)" }.joined()
        at = next
      } else if !more.isEmpty {
        head += mayGoOn
      }
    }
    var words: [Substring] = []
    while at < lines.count, let first = comment(of: lines[at]) {
      words.append(first)
      at += 1
      while at < lines.count, lines[at].hasPrefix("  ") {
        words.append(lines[at].drop { $0 == " " })
        at += 1
      }
    }
    // its line says no more than that it was recorded, where words follow
    if words.contains(where: { !$0.isEmpty }), head.hasSuffix(byWordsOfItsOwn) {
      head.removeLast(byWordsOfItsOwn.count - 1)
    }
    warnings.append(([head[...]] + words).joined(separator: "\n"))
  }
  return warnings
}

/// What follows the mark of a line that tells more of the issue before it, nil of any other line.
private func comment(of line: Substring) -> Substring? {
  guard let mark = line.first, marksOfMoreOfAnIssue.contains(mark) else { return nil }
  return line.dropFirst().drop { $0 == " " }
}

/// `quoted` is what follows the opening quote on the test's line, and `rest` the lines after it. Swift Testing writes the
/// quotes and the line ends of a reason as they are, so it is taken to end at the first line that ends with a quote and
/// leaves none open, before the next line of Swift Testing's own.
private func reasonOfSwiftTesting(_ quoted: Substring, before rest: ArraySlice<Substring>) -> String
{
  func ends(_ reason: String) -> Bool {
    reason.hasSuffix("\"") && !reason.count(where: { $0 == "\"" }).isMultiple(of: 2)
  }
  var reason = String(quoted)
  if ends(reason) { return String(reason.dropLast()) }
  for line in rest.prefix(while: { $0.prefixMatch(of: /[^\w\s"]\ +(?:Test|Suite)\ /) == nil }) {
    reason += "\n\(line)"
    if ends(reason) { return String(reason.dropLast()) }
  }
  // one that holds a quote alone (5" wide) ends its line all the same
  return quoted.hasSuffix("\"") ? String(quoted.dropLast()) : "\(quoted)\(mayGoOn)"
}

enum TestLine {
  case started(String)
  case ended(String, seconds: Double)
  /// `quoted` is what follows the opening quote of the reason Swift Testing gives on this line, nil where it gives none.
  case skipped(String, quoted: Substring?)
  /// A test, or a suite with that word before its name, that recorded a warning, `said` being the rest of the line.
  case warned(String, said: Substring)
}

/// The test a line starts or ends, told by how the line ends after the name, as a display name may hold anything:
/// `✔ Test name() passed after 0.011 seconds.` of Swift Testing, `Test Case '-[Suite name]' passed (0.011 seconds).` of
/// XCTest.
func testLine(_ line: Substring) -> TestLine? {
  if let mark = line.range(of: "Test Case '"),
    let close = line.range(of: "' ", options: .backwards),
    mark.upperBound < close.lowerBound
  {
    let name = String(line[mark.upperBound..<close.lowerBound])
    let rest = line[close.upperBound...]
    if rest.hasPrefix("started") { return .started(name) }
    if rest.hasPrefix("skipped") { return .skipped(name, quoted: nil) }
    guard let end = rest.prefixMatch(of: /(?:passed|failed)\ \(([0-9]+\.[0-9]+)\ seconds\)/),
      let seconds = Double(end.1)
    else { return nil }
    return .ended(name, seconds: seconds)
  }
  if line.contains(" recorded a warning"), let warned = lineOfAWarning(line) { return warned }
  // after the sign each of Swift Testing's lines begins with, which is none of ASCII's as that of another program's list
  // is, though a program wrote before it with no newline; a suite's name may hold the word
  guard line.contains(" Test "), let mark = line.firstMatch(of: /[^\w\s[:ascii:]]\ +Test\ /),
    !line[..<mark.range.lowerBound].contains(" Suite \"")
  else { return nil }
  let rest = line[mark.range.upperBound...]
  // one argument's case of a test: its start has a line, its end none, and the test's own end stands for it
  if rest.hasPrefix("case passing ") { return nil }
  // before the others, as the first line of a reason may end as a start's or an end's line does. A display name may hold
  // the words of a skip too: the first after the end of a name are the line's own. A test that cancelled itself is one
  // left out too, and its line may count the warnings and known issues it had
  if let end = rest.wholeMatch(
    of:
      /(".*?"|[^"].*?\))\ (?:skipped|was\ cancelled\ after\ [0-9]+\.[0-9]+\ seconds(?:\ with\ [^:"]+)?)(?:\.|:\ "(.*))/
  ), let name = testName(end.1) {
    return .skipped(name, quoted: end.2)
  }
  if rest.hasSuffix(" started.") {
    return testName(rest.dropLast(" started.".count)).map { .started($0) }
  }
  // the last such words, as a name may hold them too
  if let end = rest.wholeMatch(
    of: /(.*)\ (?:passed|failed)\ after\ ([0-9]+\.[0-9]+)\ seconds(?:\ with\ .*)?\./),
    let seconds = Double(end.2)
  {
    return testName(end.1).map { .ended($0, seconds: seconds) }
  }
  return nil
}

/// `⚠︎ Test name(n:) recorded a warning with 1 argument n → 2 at File.swift:9:59: Issue recorded`. Nil of a line that
/// quotes such a one: a further line of an issue's words, which is indented, or a line by whose mark, the first on it, it
/// tells of something else, as of another issue, of an argument's case or of a skip.
private func lineOfAWarning(_ line: Substring) -> TestLine? {
  guard let mark = line.firstMatch(of: /([^\w\s[:ascii:]])\ +(Test|Suite)\ /),
    mark.1.first.map(marksOfAWarning.contains) == true
  else { return nil }
  let before = line[..<mark.range.lowerBound]
  guard before.isEmpty || !before.allSatisfy(\.isWhitespace) && !beginsWithAMark(before),
    let said = line[mark.range.upperBound...].prefixMatch(
      of: /(".*?"|[^"].*?)\ recorded\ a\ warning(?=\ at\ |\ with\ |:)/)
  else { return nil }
  let rest = line[said.range.upperBound...]
  return .warned(mark.2 == "Suite" ? "Suite \(said.1)" : String(said.1), said: rest)
}

/// Nil for what is no test's name, as of a line of the whole run or of an issue, whose text may quote another test's
/// end: a name ends in its parameters or its display name's quote. One of arguments ends as `f(a:) with 3 test cases`.
private func testName(_ written: Substring) -> String? {
  var name = written
  name.replace(/\ with \d+ test cases?$/, with: "")
  guard name.hasSuffix(")") || name.hasSuffix("\""),
    !name.contains(") recorded a"), !name.contains("\" recorded a")
  else { return nil }
  return String(name)
}

/// Each line that says of a run how many tests it had, with a mark or, as one that a test's program printed, with none.
/// `warnings` are those the run counts in its last line, as `with 2 warnings` or `with 3 issues (including 2 warnings)`.
func swiftTestRuns(in output: String) -> [(tests: Int, passed: Bool, warnings: Int)] {
  linesOfRunsMended(linesOfTests(in: output)).compactMap { line in
    guard let run = line.firstMatch(of: /Test\ run\ with\ ([0-9]+)\ tests?/),
      let tests = Int(run.1)
    else { return nil }
    let warnings = line[run.range.upperBound...].firstMatch(of: /\b([0-9]+) warnings?\b/)
    return (tests, line.contains(" passed"), warnings.flatMap { Int($0.1) } ?? 0)
  }
}

/// The lines, each run's last line made whole where lines of errors were written in its middle: a program writes its
/// output to a file in blocks, and what it writes to its errors at once falls between two, as SwiftPM's warning of a
/// deprecated flag once did. The rest of the line then starts a line of its own after them, with no sign of Swift
/// Testing's, which are none of ASCII's and start each line of its own; it is joined to the start of the cut line
/// before it where the two make a run's last line whole.
func linesOfRunsMended(_ lines: [Substring]) -> [Substring] {
  let wholeRun =
    /[^\w\s] +Test run with [0-9]+ tests?(?: in [0-9]+ suites?)? (?:passed|failed) after [0-9]+\.[0-9]+ seconds(?: with [0-9]+ (?:known )?(?:issue|warning)s?(?: and [0-9]+ known issues?| \(including [^()]*\))?)?\./
  // as SF Symbols have one space more before the words
  let heads = [" Test run with ", "  Test run with "]
  let longest = heads.map(\.count).max() ?? 0
  var mended = lines
  for (at, rest) in lines.enumerated() {
    guard let first = rest.first, first.isASCII, rest.hasSuffix("."),
      rest.firstMatch(of: wholeRun) == nil
    else { continue }
    // the lines of errors between are few
    for start in stride(from: at - 1, through: max(0, at - 8), by: -1) {
      let cut = lines[start]
      guard let sign = cut.first, !sign.isASCII else { continue }
      // a line of a test, as most are, is cut no further in than the run's own words
      let isARun = heads.contains(where: cut.dropFirst().hasPrefix)
      let found = (1...(isARun ? cut.count : min(cut.count, longest))).reversed().lazy
        .map { cut.prefix($0) }
        .filter { cut in isARun || heads.contains { $0.hasPrefix(cut.dropFirst()) } }
        .map { $0 + rest }
        .first { $0.wholeMatch(of: wholeRun) != nil }
      if let found {
        mended[start] = Substring(found)
        mended[at] = ""
        break
      }
    }
  }
  return mended
}
