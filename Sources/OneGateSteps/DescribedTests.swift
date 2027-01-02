import Foundation

/// What an `xcodebuild-test` runs: a scheme's tests, built as they are run.
package struct DescribedXcodebuildTest: Equatable, Sendable {
  package let project: String
  package let scheme: String
  let destination: String
  /// Where it builds, from the root.
  let derivedData: String
  var onlyTesting: [String] = []
  var skipTesting: [String] = []
  /// Of the tests it runs those alone whose names hold this, as a run by hand asks.
  package var filter: String?

  func words(_ action: [String], destination: String) -> [String] {
    [
      "xcodebuild", "-project", project, "-scheme", scheme, "-destination", destination,
      "-derivedDataPath", derivedData,
    ] + action
  }

  /// The words that run the tests built before, each bounded in its time, as a "run"'s words are asked to be
  /// (testWithNoTimeouts). The build and the listing run no test.
  func wordsOfTheRun(resultBundle: String, choice: [String], destination: String) -> [String] {
    words(
      [
        "test-without-building", "-test-timeouts-enabled", "YES", "-resultBundlePath", resultBundle,
      ] + choice, destination: destination)
  }

  var chosen: [String] {
    onlyTesting.map { "-only-testing:\($0)" } + skipTesting.map { "-skip-testing:\($0)" }
  }

  /// The words that choose its tests among those built, `listed` being the ones a run has: the names its entry gives, and
  /// where a filter leaves some of those out, each test left by the name xcodebuild lists it by, which -only-testing takes.
  func choice(among listed: Set<String>) throws(Refused) -> [String] {
    let picked = listed.filter(holds)
    if picked.count == listed.filter(unfiltered.holds).count { return chosen }
    let words = picked.sorted().map { "-only-testing:\($0)" }
    // macOS takes 1 MiB in all the words and the environment
    guard words.reduce(0, { $0 + $1.utf8.count }) < 500_000 else {
      throw Refused(
        "\(picked.count) tests have names that hold \"\(filter ?? "")\", too many to name to xcodebuild: give a longer text, "
          + "or leave \(filterOfARunByHand) out")
    }
    return words
  }

  private var unfiltered: Self {
    var all = self
    all.filter = nil
    return all
  }

  /// Why a run of the tests a filter picks is refused before any of them runs, nil where it is not or there is no filter:
  /// it picks none, or one that the scheme or its test plan switched off, which the run would pass over. `entry` is the
  /// step's name.
  func refusalOfTheFilter(among listed: XcodeTestsListed, of entry: String) -> String? {
    guard let filter else { return nil }
    let off = listed.off.filter(holds).sorted()
    if !off.isEmpty {
      return
        "\(off.joined(separator: " "))\nthe names of the tests above hold \"\(filter)\", and the scheme \(scheme) or its test "
        + "plan leaves them out, so this run would not run them: switch them on there, or give a text that they do not hold"
    }
    if listed.on.contains(where: holds) { return nil }
    let all = listed.on.filter(unfiltered.holds).sorted()
    let shown = all.prefix(20).joined(separator: ", ")
    return
      "no test of \(entry) has a name that holds \"\(filter)\", of the \(all.count) that xcodebuild built for it: give a "
      + "part of one of \(shown)\(all.count > 20 ? " (and \(all.count - 20) more)" : "")"
  }

  /// `test` as xcodebuild lists it, `AppTests/Suite/name()`: each name given is a target's, a suite's or a test's.
  func holds(_ test: String) -> Bool {
    (onlyTesting.isEmpty || onlyTesting.contains { isInside(test, folder: $0) })
      && !skipTesting.contains { isInside(test, folder: $0) }
      && (filter.map(test.contains) ?? true)
  }

  /// Another choice of the same build's tests.
  func isOfTheSameTests(as other: Self) -> Bool {
    project == other.project && scheme == other.scheme && destination == other.destination
  }

  /// The tests of `names` that no entry holds, `others` being every entry's.
  func heldByNone(_ names: Set<String>, others: [DescribedXcodebuildTest]) -> [String] {
    let same = others.filter(isOfTheSameTests)
    return names.filter { test in !same.contains { $0.holds(test) } }.sorted()
  }
}

/// What a scheme's build holds, as `-enumerate-tests` writes it.
struct XcodeTestsListed {
  var on: Set<String> = []
  /// Those its test plan switched off.
  var off: Set<String> = []
  /// The classes that hold no test, as one that others inherit from, which the list names among the tests.
  var empty: Set<String> = []
}

/// xcodebuild ends with 0 where it could read no test, and says so in `errors` alone.
func xcodeTestsListed(_ json: Data) throws -> XcodeTestsListed {
  struct Listed: Decodable {
    struct Test: Decodable { let identifier: String }
    struct Plan: Decodable {
      let enabledTests: [Test]
      let disabledTests: [Test]
    }
    let errors: [String]
    let values: [Plan]
  }
  let listed = try JSONDecoder().decode(Listed.self, from: json)
  guard listed.errors.isEmpty else {
    throw Refused(
      "xcodebuild could not list the tests it built: \(listed.errors.joined(separator: "\n")): mend what it says; where a "
        + "test bundle is missing, the scheme's test action names a target its build action does not build; where a runner "
        + "hung before it established a connection, the app did not start, so look on the machine's screen for a question "
        + "of macOS's that waits for an answer, and run it again"
    )
  }
  // a test's name ends in its parameters, a class's in none
  func isATest(_ name: String) -> Bool { name.hasSuffix(")") }
  let on = listed.values.flatMap(\.enabledTests).map(\.identifier)
  let off = listed.values.flatMap(\.disabledTests).map(\.identifier)
  // a target it did not read stands by its name alone, its tests with it
  let unread = (on + off).filter { !$0.contains("/") }
  guard unread.isEmpty else {
    throw Refused(
      "xcodebuild lists no test of \(unread.joined(separator: " ")): the target holds none, so write one or take it out of the "
        + "scheme's test action, or its bundle was not built, as the lines above then say")
  }
  return XcodeTestsListed(
    on: Set(on.filter(isATest)), off: Set(off.filter(isATest)),
    empty: Set((on + off).filter { !isATest($0) }))
}

/// Why a run of what was built before is refused whose words held build settings, nil where they held none: the words
/// here hold none, so what `under` starts added them. xcodebuild says them at the head of its output, a line each.
func refusalOfBuildSettings(givenToTheRunOf output: String) -> String? {
  let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
  guard let head = lines.firstIndex(of: "Build settings from command line:") else { return nil }
  let settings = lines[(head + 1)...].prefix {
    $0.contains(/^\s+[A-Za-z_]\w*(?:\[[^\]]+\])* =\s/)
  }
  guard !settings.isEmpty else { return nil }
  let given = settings.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ", ")
  return
    "\"under\" gave the run the build settings \(given), and the run builds nothing: the app and its tests were built "
    + "before, without them. Write a value that is known before in the project's settings; a value found at the run, as "
    + "the address of a server \"under\" started, goes to the tests in the environment of xcodebuild, as "
    + "TEST_RUNNER_<NAME>, which a test reads as <NAME>"
}

/// `end`, telling also of the build settings the run was given, which it may have hung for.
func tellingBuildSettings(_ end: @escaping EndOfOneThatHangs) -> EndOfOneThatHangs {
  { program, output in
    let (text, seen, stop) = try end(program, output)
    let settings = refusalOfBuildSettings(givenToTheRunOf: text)
    return (text, [seen, settings ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"), stop)
  }
}

/// `refused` of a listing, with what it lacked that the run has.
func listingRefused(_ refused: Refused, under: [String]) -> Refused {
  if under.isEmpty { return refused }
  return Refused(
    "\(refused)\nxcodebuild starts the app to list its tests, and starts it then without \"under\" "
      + "(\(under.joined(separator: " "))), which is put before the run alone: where the app stopped as it was given no "
      + "address, have it start without one, and the test that needs it say what is missing",
    end: refused.end)
}

/// A test whose plan runs it again when it fails, as it does not hold each time.
private let failedAndPassed = "failed a try and passed another"

/// How a test ends that fails no run, from the best to the worst.
let endsOfNoFailure = ["Passed", "Expected Failure", "Skipped"]

/// The worse of two ends of one test, as of its runs on several devices: a failure whatever the other is.
private func worse(of one: String, _ other: String) -> String {
  let ends = endsOfNoFailure + [failedAndPassed]
  func rank(_ end: String) -> Int { ends.firstIndex(of: end) ?? ends.count }
  return rank(other) > rank(one) ? other : one
}

/// What a result bundle says of its tests, each by its name as xcodebuild lists it.
struct XcodeTestsRan {
  static let noReason = "OneGate read no reason in the run's record"

  /// How each ended.
  var ends: [String: String] = [:]
  /// Why each that was skipped was, where the record says it.
  var reasons: [String: String] = [:]
  /// The seconds of each suite's tests, by the suite's name as a test's begins with it, a test in none under its target's.
  /// Empty where the record gives no test's time.
  var suites: [String: Double] = [:]
  /// What failed each that failed, a text for each failure of it.
  var failures: [String: [String]] = [:]
  /// What the record says failed outside every test.
  var failuresOfNoTest: [String] = []
  /// Of each test that recorded one, in the record's order.
  var warnings: [WarningsInTheRecord] = []

  /// The bundles that ran, as a test's name begins with its own.
  var bundles: Set<String> { Set(ends.keys.map { String($0.prefix { $0 != "/" }) }) }

  var skipped: [SkippedTest] {
    ends.filter { $0.value == "Skipped" }.keys.sorted().map {
      SkippedTest(name: $0, reason: reasons[$0])
    }
  }
}

/// What stands before the last slash of a test's name; its parameters, which come after a (, may hold one.
private func suite(of test: String) -> String {
  test.prefix { $0 != "(" }.split(separator: "/").dropLast().joined(separator: "/")
}

/// `json` is what `xcresulttool get test-results summary` prints. xcodebuild sets the time as it begins the run, once it
/// has had its turn at the Mac's screen.
func whenXcodesTestsBegan(_ json: Data) throws -> Date {
  struct Summary: Decodable { let startTime: Double }
  return Date(
    timeIntervalSince1970: try JSONDecoder().decode(Summary.self, from: json).startTime)
}

/// A node of the tree that `xcresulttool get test-results` prints of a run's tests, and of one test.
struct XcodeTestNode: Decodable {
  package let name: String
  let nodeType: String
  let nodeIdentifier: String?
  /// `test://…`, which names the test among those of every bundle, where `nodeIdentifier` does not.
  let nodeIdentifierURL: String?
  let result: String?
  let durationInSeconds: Double?
  let sourceLocation: Place?
  let children: [XcodeTestNode]?

  struct Place: Decodable {
    // neither is asked for: a run is not to be refused for the place of a warning
    let filePath: String?
    /// 0 where the test gave no place.
    let lineNumber: Int?
  }

  /// A test a plan tries again is "Passed" by its last try, and one a configuration skips may be "Skipped" though it
  /// failed in another: each try is a node beneath it.
  var failedATry: Bool {
    (children ?? []).contains {
      ($0.nodeType != "Failure Message" && $0.result == "Failed") || $0.failedATry
    }
  }

  /// The text of each failure in it, and of what failed in it with none, one that says so.
  var failures: [String] {
    if nodeType == "Failure Message" { return result == "Skipped" ? [] : [name] }
    let texts = (children ?? []).flatMap(\.failures)
    return texts.isEmpty && result == "Failed" ? [failedWithNoText] : texts
  }

  var failedWithNoText: String {
    "the \(nodeType) \(name)\(failedWithNoTextOfWhy)"
  }

  /// How a test ended, by the worst of its tries: the record gives it the result of one of them.
  var end: String {
    guard let result, result != "Failed", failedATry else { return result ?? "unknown" }
    return result == "Passed" ? failedAndPassed : "Failed"
  }

  /// Whether it tells of a failure, a test's own or one of no test.
  var hasFailed: Bool {
    switch nodeType {
    case "Failure Message": result != "Skipped"
    case "Test Case": !endsOfNoFailure.contains(end)
    default: result == "Failed" || (children ?? []).contains(where: \.hasFailed)
    }
  }

  /// A message beneath a test that was skipped, beneath its run on a device where it ran on several: a node of its own
  /// type since Xcode 27, a failure's before. XCTest's begins with "Test skipped - ", Swift Testing's with
  /// "Test skipped: ".
  var reasonOfTheSkip: String? {
    if nodeType == "Skip Message" || (nodeType == "Failure Message" && result == "Skipped") {
      let said = name.firstMatch(of: /Test skipped(?: - |: |$)/)
      return said.map { String(name[$0.range.upperBound...]) } ?? name
    }
    return (children ?? []).lazy.compactMap(\.reasonOfTheSkip).first
  }
}

/// `json` is what `xcresulttool get test-results tests` prints.
func xcodeTestsRan(_ json: Data) throws -> XcodeTestsRan {
  struct Results: Decodable { let testNodes: [XcodeTestNode] }
  var ran = XcodeTestsRan()
  func walk(_ node: XcodeTestNode, in bundle: String?) {
    let bundle = node.nodeType.hasSuffix("test bundle") ? node.name : bundle
    if node.nodeType == "Test Case", let bundle, let name = node.nodeIdentifier {
      let end = node.end
      ran.ends["\(bundle)/\(name)"] = worse(of: ran.ends["\(bundle)/\(name)"] ?? end, end)
      if let seconds = node.durationInSeconds {
        ran.suites[suite(of: "\(bundle)/\(name)"), default: 0] += seconds
      }
      if end == "Skipped", let reason = node.reasonOfTheSkip {
        ran.reasons["\(bundle)/\(name)"] = reason
      }
      ran.failures["\(bundle)/\(name)", default: []] += node.failures
      ran.keepWarnings(of: node, named: "\(bundle)/\(name)")
      return
    }
    if node.nodeType == XcodeTestNode.warning {
      ran.keepWarnings(of: node, named: bundle ?? "no test")
    } else if node.nodeType == "Failure Message" {
      ran.failuresOfNoTest += node.failures
    } else if node.result == "Failed", !(node.children ?? []).contains(where: \.hasFailed) {
      // a suite or a bundle is "Failed" for what failed in it, and by itself where nothing did
      ran.failuresOfNoTest.append(node.failedWithNoText)
    }
    for child in node.children ?? [] { walk(child, in: bundle) }
  }
  for node in try JSONDecoder().decode(Results.self, from: json).testNodes {
    walk(node, in: nil)
  }
  return ran
}

extension DescribedXcodebuildTest {
  /// Why the tests chosen of a build are refused before any of them runs, nil where they are not: a name that names no
  /// test, and a test of the scheme that no entry runs. `others` are every entry's, this one's among them.
  func refusalOfTheChoice(listed: Set<String>, others: [DescribedXcodebuildTest]) -> String? {
    var refusals: [String] = []
    for name in onlyTesting + skipTesting
    where !listed.contains(where: { isInside($0, folder: name) }) {
      let names = Set(
        listed.flatMap { test in test.indices.filter { test[$0] == "/" }.map { String(test[..<$0]) }
        })
      refusals.append(
        "\(name) names no test that the scheme \(scheme) builds for \(destination): write one of "
          + names.sorted().joined(separator: ", "))
    }
    let left = heldByNone(listed, others: others)
    if !left.isEmpty {
      refusals.append(
        "\(left.joined(separator: " "))\nno \"\(DescriptionKey.xcodebuildTest.rawValue)\" of \(descriptionFile) runs the tests above "
          + "of the scheme \(scheme) for \(destination): name them in a step")
    }
    return refusals.isEmpty ? nil : refusals.joined(separator: "\n")
  }

  /// Why a run that xcodebuild passed is refused, nil where it is not: a test that was to run and did not, one that ran
  /// and was not listed, one that did not pass, and a run where none passed.
  func refusal(listed: Set<String>, ran: XcodeTestsRan) -> String? {
    var refusals: [String] = []
    let missing = listed.filter { holds($0) && ran.ends[$0] == nil }.sorted()
    if !missing.isEmpty {
      refusals.append(
        "\(missing.joined(separator: " "))\nxcodebuild built the tests above and ran none of them: look at what its output "
          + "says of them"
          + (filter == nil
            ? "" : ", and at whether the scheme \(scheme) or its test plan leaves them out"))
    }
    let notListed = ran.ends.keys.filter { !listed.contains($0) }.sorted()
    if !notListed.isEmpty {
      refusals.append(
        "\(notListed.joined(separator: " "))\nxcodebuild ran the tests above and lists none of them, so whether "
          + "every test ran cannot be told: OneGate \(oneGateVersion) misreads one of the two, which nothing in this repository "
          + "mends; send these names to OneGate's own repository"
      )
    }
    let failed = ran.failed
    if !failed.isEmpty {
      refusals.append(
        failed.map { "\($0): \(ran.ends[$0] ?? "")" }.joined(separator: "\n")
          + "\nthe tests above did not pass: mend each")
    }
    // of a run that ran nothing, the tests missing say all there is to say
    if failed.isEmpty, !ran.ends.isEmpty, !ran.ends.values.contains("Passed") {
      let skipped = ran.skipped
      refusals.append(
        skipped.isEmpty
          ? "no test passed, each of the \(ran.ends.count) failed as it says it does: add one that passes, or mend what they "
            + "expect to fail"
          : "no test passed, \(skipped.count) were skipped: "
            + "\(namedWithReasons(skipped, noReason: XcodeTestsRan.noReason)): mend what they were skipped for"
      )
    }
    return refusals.isEmpty ? nil : refusals.joined(separator: "\n")
  }
}

/// What a `gradle-test` runs: a test task, whose reports are held against the tests `sources` declare.
package struct DescribedGradleTest: Equatable, Sendable {
  let project: String
  let task: String
  let sources: [String]

  func files(among files: [String]) -> [String] {
    files.filter { file in
      (file.hasSuffix(".kt") || file.hasSuffix(".java"))
        && sources.contains { isInside(file, folder: $0) }
    }
  }

  /// The task runs though nothing Gradle knows of changed, as a test may read a file it is not told of.
  var words: [String] { gradle([task, "--rerun", "--console=plain"]) }

  /// Where the task writes its JUnit reports, from the root: in the folder of the module its name begins with.
  var reports: String {
    let names = task.split(separator: ":").map(String.init)
    let module = names.dropLast().map { "\($0)/" }.joined()
    return inPackage(project, "\(module)build/test-results/\(names.last ?? "")")
  }
}

/// The oldest node whose summary of a run tells how many tests of each file ran.
let nodeOfTheTests = 26

/// What a `node-test` runs: the files of node's tests among some folders.
package struct DescribedNodeTest: Equatable, Sendable {
  static let endings = ["ts", "mts", "cts", "js", "mjs", "cjs"].map { ".test.\($0)" }

  let among: [String]
  var except: [String] = []

  func files(among files: [String]) -> [String] {
    files.filter { file in
      Self.endings.contains(where: file.hasSuffix) && among.contains { isInside(file, folder: $0) }
        && !except.contains { isInside(file, folder: $0) }
    }.sorted()
  }
}

/// What node's runner says of a run by `nodeReporter`, a line of JSON for each event, as its TAP gives a file that ended
/// early, or holds no test, as a test that passed.
struct NodeTestsRan {
  private struct Event: Decodable {
    /// Of a file that ran to its end, with the tests it holds.
    let file: String?
    let tests: Int?
    /// Of the whole run.
    let passed: Int?
    let skipped: String?
    /// Of the test skipped, where it gives one.
    let reason: String?
    let failedTodo: String?
  }

  /// How many tests each file that ran to its end holds.
  private(set) var files: [String: Int] = [:]
  private(set) var skipped: [SkippedTest] = []
  /// The tests that failed and are marked "todo", which node lets pass.
  private(set) var todo: [String] = []
  /// Nil where the run did not come to its end.
  private(set) var passed: Int?

  var tests: Int { files.values.reduce(0, +) }

  init(_ events: String) throws {
    for line in events.split(separator: "\n") {
      let event = try JSONDecoder().decode(Event.self, from: Data(line.utf8))
      if let file = event.file { files[Self.place(file), default: 0] += event.tests ?? 0 }
      if let passed = event.passed { self.passed = passed }
      if let name = event.skipped { skipped.append(SkippedTest(name: name, reason: event.reason)) }
      if let name = event.failedTodo { todo.append(name) }
    }
  }

  /// node names a file by where its links lead.
  private static func place(_ file: String) -> String {
    URL(fileURLWithPath: file).resolvingSymlinksInPath().path
  }

  /// `given` are the files node was to run, by their whole paths.
  func refusal(end: End, given: [String]) -> String? {
    if end != .exited(0) {
      return
        "node's tests ended with \(end.whatHappenedInAStep(mend: "mend each that failed above"))"
    }
    guard let passed else {
      return
        "node gave no summary of its run, which tells how many tests of each file ran: run it by a node of version \(nodeOfTheTests) or "
        + "newer"
    }
    var refusals: [String] = []
    let early = given.filter { files[Self.place($0)] == nil }
    if !early.isEmpty {
      refusals.append(
        "\(early.joined(separator: " "))\neach file above holds no test or ended before its tests did (process.exit), which node "
          + "counts as passed: write a test in it or delete it, and let its tests end by themselves"
      )
    }
    let empty = given.filter { files[Self.place($0)] == 0 }
    if !empty.isEmpty {
      refusals.append(
        "\(empty.joined(separator: " "))\nno test is in the files above, whose describes hold none: write one, or delete the "
          + "file")
    }
    if !todo.isEmpty {
      refusals.append(
        "\(todo.joined(separator: "\n"))\nthe tests above failed, and node lets each pass as it is marked \"todo\": mend what it "
          + "tests, or delete the test")
    }
    if refusals.isEmpty, passed == 0 {
      refusals.append(
        skipped.isEmpty
          ? "node passed no test, of \(tests), and skipped none: it counts one marked \"todo\" as no test passed, so take the "
            + "mark off each that passes"
          : "node passed no test, of \(tests) with \(skipped.count) skipped: "
            + "\(namedWithReasons(skipped, noReason: noReasonGiven)): mend what they were skipped for"
      )
    }
    return refusals.isEmpty ? nil : refusals.joined(separator: "\n")
  }
}

/// A reporter of node's, for `NodeTestsRan`.
let nodeReporter = """
  export default async function* (source) {
    for await (const { type, data } of source) {
      let said;
      if (type === 'test:summary') {
        said = data.file ? { file: data.file, tests: data.counts.tests } : { passed: data.counts.passed };
      } else if (type === 'test:pass' && data.skip !== undefined) {
        // a skip that gives no reason is the value true, and a reason is whatever the test gave: a number, an Error
        said = { skipped: data.name, reason: data.skip === true ? undefined : String(data.skip) };
      } else if (type === 'test:fail' && data.todo !== undefined) said = { failedTodo: data.name };
      if (said) yield JSON.stringify(said) + '\\n';
    }
  }

  """

/// node reads each path it is given as a pattern, in which a folder named `[id]` is one letter of two. By scalars, as a `[`
/// with a combining mark after it is one Character, which is no `[`.
func asNodePattern(_ path: String) -> String {
  path.unicodeScalars.reduce(into: "") {
    $0 += "[*?{(".unicodeScalars.contains($1) ? "[\($1)]" : String($1)
  }
}
