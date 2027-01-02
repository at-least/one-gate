import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

// MARK: xcodebuild-test

private let probe = DescribedXcodebuildTest(
  project: "app/App.xcodeproj", scheme: "App", destination: "platform=macOS",
  derivedData: "app/.build/xcode")

private func chosen(only: [String] = [], skip: [String] = []) -> DescribedXcodebuildTest {
  var tests = probe
  (tests.onlyTesting, tests.skipTesting) = (only, skip)
  return tests
}

/// Without the flag a test that waits for ever is run for as long as the step is.
@Test func theRunOfASchemesTestsBoundsEachTestInItsTime() {
  let words = probe.wordsOfTheRun(
    resultBundle: "r.xcresult", choice: ["-only-testing:T/a()"], destination: "platform=macOS")
  #expect(
    words == [
      "xcodebuild", "-project", "app/App.xcodeproj", "-scheme", "App", "-destination",
      "platform=macOS", "-derivedDataPath", "app/.build/xcode", "test-without-building",
      "-test-timeouts-enabled", "YES", "-resultBundlePath", "r.xcresult", "-only-testing:T/a()",
    ])
  #expect(testWithNoTimeouts(words) == nil)
}

/// xcodebuild names a test the same in its list and in its result, by which a run is held against the list: a function
/// of a file, one in a suite within a suite, one whose name holds a slash, and one with arguments, which ran three times.
@Test func xcodebuildsListAndItsResultNameATestTheSame() throws {
  let listed = try xcodeTestsListed(
    Data(
      #"""
      {"errors": [], "values": [{"testPlan": "App", "disabledTests": [{"identifier": "AppTests/Old/off()"}], "enabledTests": [
        {"identifier": "AppTests/free()"}, {"identifier": "AppTests/Outer/Inner/two()"},
        {"identifier": "AppTests/`a name/with words`()"}, {"identifier": "AppTests/three(n:)"},
        {"identifier": "AppTests/Old/testSkipped()"},
        {"identifier": "AppTests/Base"}]}]}
      """#.utf8))
  let ran = try xcodeTestsRan(
    Data(
      #"""
      {"testNodes": [{"name": "App", "nodeType": "Test Plan", "children": [
        {"name": "AppTests", "nodeType": "Unit test bundle", "children": [
          {"name": "free()", "nodeIdentifier": "free()", "nodeType": "Test Case", "result": "Passed"},
          {"name": "three(n:)", "nodeIdentifier": "three(n:)", "nodeType": "Test Case", "result": "Passed", "children": [
            {"name": "1", "nodeType": "Arguments", "result": "Passed"}]},
          {"name": "a name/with words", "nodeIdentifier": "`a name/with words`()", "nodeType": "Test Case", "result": "Passed"},
          {"name": "Old", "nodeType": "Test Suite", "children": [
            {"name": "testSkipped()", "nodeIdentifier": "Old/testSkipped()", "nodeType": "Test Case", "result": "Skipped"}]},
          {"name": "Outer", "nodeType": "Test Suite", "children": [{"name": "Inner", "nodeType": "Test Suite", "children": [
            {"name": "two()", "nodeIdentifier": "Outer/Inner/two()", "nodeType": "Test Case", "result": "Passed"}]}]}]}]}]}
      """#.utf8))
  #expect(Set(ran.ends.keys) == listed.on)
  #expect(ran.ends["AppTests/Old/testSkipped()"] == "Skipped")
  #expect(listed.off == ["AppTests/Old/off()"])
  // a class others inherit from, which the list names though it holds no test
  #expect(listed.empty == ["AppTests/Base"])
  #expect(probe.refusalOfTheChoice(listed: listed.on, others: [probe]) == nil)
  #expect(probe.refusal(listed: listed.on, ran: ran) == nil)
}

/// The record has the reason beneath the test, in a node of a type of its own since Xcode 27 and in a failure's before;
/// beneath the run on a device where there were several.
@Test func theReasonsOfSkippedTestsAreReadFromXcodesRecord() throws {
  let ran = try xcodeTestsRan(
    Data(
      #"""
      {"testNodes": [{"name": "T", "nodeType": "Unit test bundle", "children": [
        {"name": "a()", "nodeIdentifier": "a()", "nodeType": "Test Case", "result": "Skipped", "children": [
          {"name": "Test skipped - no \"server\"", "nodeType": "Skip Message"}]},
        {"name": "b()", "nodeIdentifier": "b()", "nodeType": "Test Case", "result": "Skipped", "children": [
          {"name": "T.swift:3: Test skipped: later", "nodeType": "Failure Message", "result": "Skipped"}]},
        {"name": "c()", "nodeIdentifier": "c()", "nodeType": "Test Case", "result": "Skipped", "children": [
          {"name": "A phone", "nodeType": "Device", "result": "Skipped", "children": [
            {"name": "Test skipped: later", "nodeType": "Skip Message"}]}]},
        {"name": "d()", "nodeIdentifier": "d()", "nodeType": "Test Case", "result": "Skipped"}]}]}
      """#.utf8))
  let names =
    "T/a() (the reason given: no \"server\"); T/b(), T/c() (the reason given: later); "
    + "T/d() (OneGate read no reason in the run's record)"
  #expect(
    saidSkipped(ran.skipped, noReason: XcodeTestsRan.noReason) == ", 4 of them skipped: \(names)")
  #expect(
    probe.refusal(listed: Set(ran.ends.keys), ran: ran)
      == "no test passed, 4 were skipped: \(names): mend what they were skipped for")
}

@Test func theTimeOfEachSuiteIsReadFromXcodesRecord() throws {
  let ran = try xcodeTestsRan(
    Data(
      #"""
      {"testNodes": [{"name": "T", "nodeType": "Unit test bundle", "children": [
        {"name": "A", "nodeType": "Test Suite", "durationInSeconds": 9, "children": [
          {"name": "a()", "nodeIdentifier": "A/a()", "nodeType": "Test Case", "result": "Passed", "durationInSeconds": 1.5},
          {"name": "b(of:)", "nodeIdentifier": "A/b(of:)", "nodeType": "Test Case", "result": "Failed", "durationInSeconds": 2,
           "children": [{"name": "1/2", "nodeType": "Arguments", "result": "Failed", "durationInSeconds": 2}]}]},
        {"name": "c()", "nodeIdentifier": "c()", "nodeType": "Test Case", "result": "Passed", "durationInSeconds": 0.25},
        {"name": "d()", "nodeIdentifier": "B/d()", "nodeType": "Test Case", "result": "Passed"}]}]}
      """#.utf8))
  #expect(ran.suites == ["T/A": 3.5, "T": 0.25])
}

/// What `under` adds to the words of the run reaches no build, as the app was built before: tests that then fail far from
/// there name no cause.
@Test func aBuildSettingGivenToTheRunThatBuildsNothingIsRefusedWithWhereItGoes() {
  let output = """
    Command line invocation:
        /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild -scheme App test-without-building API_URL=http://127.0.0.1:81 A[sdk=macosx*]=b

    Build settings from command line:
        A[sdk=macosx*] = b
        API_URL = http://127.0.0.1:81

    Test Suite 'All tests' started
        NOT_ONE = 1
    """
  #expect(
    refusalOfBuildSettings(givenToTheRunOf: output)
      == "\"under\" gave the run the build settings A[sdk=macosx*] = b, API_URL = http://127.0.0.1:81, and the run builds nothing: "
      + "the app and its tests were built before, without them. Write a value that is known before in the project's settings; "
      + "a value found at the run, as the address of a server \"under\" started, goes to the tests in the environment of "
      + "xcodebuild, as TEST_RUNNER_<NAME>, which a test reads as <NAME>")
  #expect(
    refusalOfBuildSettings(givenToTheRunOf: "Test Suite 'All tests' started\n    A = 1") == nil)
}

/// The tests may wait for the value for good, so the run ends as one that hangs before its output is judged. No time goes by
/// until the value is printed.
@Test func aRunThatFellSilentTellsTheBuildSettingItWasGiven() throws {
  let refused = try inFolder { folder in
    #expect(throws: Refused.self) {
      try attemptInOneLog(
        [
          "sh", "-c",
          "printf 'Build settings from command line:\\n    API_URL = a\\n\\n'; touch printed; exec sleep 900",
        ],
        in: folder, environment: [:], stoppingAfter: .seconds(secondsUntilATestGivesUp),
        orSilentFor: 1,
        fix: "mend it",
        asItHangs: tellingBuildSettings { program, output in
          let stop = try program.stop()
          return (try trimmedText(of: output), "", stop)
        }, clock: clockThatStands(untilThereIs: "\(folder)/printed"))
    }
  }
  #expect(
    refused?.description.contains("\"under\" gave the run the build settings API_URL = a") == true,
    "\(refused?.description ?? "not refused")")
}

/// The app is started for the list without `under`, so one that stops where it is told no address ends the gate there.
@Test func aListingThatFailsNamesWhatUnderDidNotGiveIt() {
  let refused = Refused("xcodebuild ended with exit status 65")
  #expect(listingRefused(refused, under: []).description == refused.description)
  #expect(
    listingRefused(refused, under: ["scripts/with-server.sh"]).description
      == "xcodebuild ended with exit status 65\nxcodebuild starts the app to list its tests, and starts it then without "
      + "\"under\" (scripts/with-server.sh), which is put before the run alone: where the app stopped as it was given no "
      + "address, have it start without one, and the test that needs it say what is missing")
}

/// It ends with 0 though the app did not build, and names the target alone.
@Test func aListXcodebuildCouldNotMakeIsRefused() {
  #expect {
    _ = try xcodeTestsListed(
      Data(
        #"{"errors": ["no such file"], "values": [{"disabledTests": [], "enabledTests": [{"identifier": "AppTests"}]}]}"#
          .utf8))
  } throws: {
    "\($0)".hasPrefix(
      "xcodebuild could not list the tests it built: no such file: mend what it says")
  }
  // and where it says nothing of why
  #expect {
    _ = try xcodeTestsListed(
      Data(
        #"{"errors": [], "values": [{"disabledTests": [], "enabledTests": [{"identifier": "AppTests"}]}]}"#
          .utf8))
  } throws: {
    "\($0)".hasPrefix("xcodebuild lists no test of AppTests: the target holds none")
  }
}

@Test(arguments: [
  (
    chosen(), ["T/a()": "Passed"],
    "T/b() U/c()\nxcodebuild built the tests above and ran none of them"
  ),
  (
    chosen(only: ["T"]), ["T/a()": "Passed", "T/b()": "Failed"],
    "T/b(): Failed\nthe tests above did not pass"
  ),
  (
    chosen(only: ["T"]), ["T/a()": "Skipped", "T/b()": "Skipped"],
    "no test passed, 2 were skipped"
  ),
  (
    chosen(only: ["T"]), ["T/a()": "Expected Failure", "T/b()": "Expected Failure"],
    "no test passed, each of the 2 failed as it says it does: add one that passes"
  ),
  (
    chosen(only: ["T"]), ["T/a()": "Passed", "T/b()": "Passed", "T/new()": "Passed"],
    "T/new()\nxcodebuild ran the tests above and lists none of them"
  ),
])
func aRunOfXcodebuildThatDidNotHoldItsTestsIsRefused(
  tests: DescribedXcodebuildTest, ran: [String: String], why: String
) {
  let refusal = tests.refusal(listed: ["T/a()", "T/b()", "U/c()"], ran: XcodeTestsRan(ends: ran))
  #expect(refusal?.contains(why) == true, "\(refusal ?? "passed")")
}

@Test func aRunOfXcodebuildThatRanNothingIsToldOfTheTestsMissingAlone() {
  let refusal = chosen(only: ["T"]).refusal(listed: ["T/a()", "U/c()"], ran: XcodeTestsRan())
  #expect(
    refusal
      == "T/a()\nxcodebuild built the tests above and ran none of them: look at what its output says of them"
  )
}

/// A name of no test is refused from the build's list, before any test runs.
@Test func aNameOfNoTestIsRefusedBeforeTheRun() {
  let tests = chosen(only: ["T", "V"])
  let refusal = tests.refusalOfTheChoice(
    listed: ["T/a()", "T/b()", "U/c()"], others: [tests, probe])
  #expect(
    refusal?.contains("V names no test that the scheme App builds") == true,
    "\(refusal ?? "passed")")
  #expect(
    chosen(only: ["T"]).refusalOfTheChoice(
      listed: ["T/a()", "U/c()"], others: [chosen(only: ["T"]), probe]) == nil)
}

/// A plan may run a failed test again, and gives it the result of its last try.
@Test func aTestThatPassedOnASecondTryIsRefused() throws {
  let ran = try xcodeTestsRan(
    Data(
      #"""
      {"testNodes": [{"name": "T", "nodeType": "UI test bundle", "children": [
        {"name": "a()", "nodeIdentifier": "a()", "nodeType": "Test Case", "result": "Passed", "children": [
          {"name": "First Run", "nodeType": "Repetition", "result": "Failed", "children": [
            {"name": "a.swift:1: not yet", "nodeType": "Failure Message", "result": "Failed"}]},
          {"name": "Retry 1", "nodeType": "Repetition", "result": "Passed"}]},
        {"name": "b()", "nodeIdentifier": "b()", "nodeType": "Test Case", "result": "Expected Failure", "children": [
          {"name": "a.swift:2: known", "nodeType": "Failure Message", "result": "Failed"}]}]}]}
      """#.utf8))
  #expect(ran.ends == ["T/a()": "failed a try and passed another", "T/b()": "Expected Failure"])
  let refusal = probe.refusal(listed: ["T/a()", "T/b()"], ran: ran)
  #expect(
    refusal?.hasPrefix("T/a(): failed a try and passed another\nthe tests above did not pass")
      == true)
  #expect(
    chosen(only: ["T"]).heldByNone(["T/a()", "U/off()"], others: [chosen(only: ["T"])]) == [
      "U/off()"
    ])
}

/// A record gives a test one result of several runs of it, or has a node for each: a failure is told whatever else it came
/// to, and one that failed for a try alone before one that was skipped.
@Test func aTestEndsByTheWorstOfItsRuns() throws {
  func node(_ name: String, _ result: String, _ runs: [String] = []) -> String {
    let children = runs.map {
      #"{"name": "\#($0)", "nodeType": "Test Plan Configuration", "result": "\#($0)"}"#
    }.joined(separator: ", ")
    return
      #"{"name": "\#(name)", "nodeIdentifier": "\#(name)", "nodeType": "Test Case", "result": "\#(result)", "children": [\#(children)]}"#
  }
  let nodes = [
    node("a()", "Skipped", ["Failed", "Skipped"]), node("b()", "Expected Failure", ["Failed"]),
    node("c()", "Skipped", ["Passed", "Skipped"]),
    node("d()", "Skipped"), node("d()", "Failed"), node("d()", "Passed"),
    node("e()", "Passed", ["Failed", "Passed"]), node("e()", "Skipped"),
    node("f()", "Skipped"), node("f()", "Expected Failure"),
  ].joined(separator: ", ")
  let ran = try xcodeTestsRan(
    Data(
      #"{"testNodes": [{"name": "T", "nodeType": "Unit test bundle", "result": "Failed", "children": [\#(nodes)]}]}"#
        .utf8))
  #expect(
    ran.ends == [
      "T/a()": "Failed", "T/b()": "Failed", "T/c()": "Skipped", "T/d()": "Failed",
      "T/e()": "failed a try and passed another", "T/f()": "Skipped",
    ])
  #expect(ran.failed == ["T/a()", "T/b()", "T/d()", "T/e()"])
  #expect(ran.failuresOfNoTest.isEmpty, "\(ran.failuresOfNoTest)")
}

/// The nodes of the tests and all beneath them are as Xcode 27.2 wrote them of what XCTExpectFailure and withKnownIssue let
/// fail, but for their times and addresses, the first of a run that had its tests twice: nothing there is "Failed".
@Test func aTestThatFailsAsItSaysItDoesPassesByXcodesRecordOfIt() throws {
  let ran = try xcodeTestsRan(
    Data(
      #"""
      {"testNodes": [{"name": "Heron", "nodeType": "Test Plan", "result": "Passed", "children": [
        {"name": "HeronTests", "nodeType": "Unit test bundle", "result": "Passed", "children": [
          {"name": "known()", "nodeType": "Test Case", "nodeIdentifier": "known()", "result": "Expected Failure", "children": [
            {"name": "Repetition 1", "nodeType": "Repetition", "nodeIdentifier": "1", "result": "Expected Failure", "children": [
              {"name": "known in Testing", "nodeType": "Expected Failure"}]},
            {"name": "Repetition 2", "nodeType": "Repetition", "nodeIdentifier": "2", "result": "Expected Failure", "children": [
              {"name": "known in Testing", "nodeType": "Expected Failure"}]}]},
          {"name": "knownOfOne(n:)", "nodeType": "Test Case", "nodeIdentifier": "knownOfOne(n:)", "result": "Passed", "children": [
            {"name": "1", "nodeType": "Arguments", "result": "Expected Failure", "children": [
              {"name": "known of one", "nodeType": "Expected Failure"}]},
            {"name": "2", "nodeType": "Arguments", "result": "Passed"}]},
          {"name": "Old", "nodeType": "Test Suite", "result": "Expected Failure", "children": [
            {"name": "testExpected()", "nodeType": "Test Case", "nodeIdentifier": "Old/testExpected()", "result": "Expected Failure", "children": [
              {"name": "known in XCTest", "nodeType": "Expected Failure"}]}]}]}]}]}
      """#.utf8))
  #expect(
    ran.ends == [
      "HeronTests/known()": "Expected Failure", "HeronTests/knownOfOne(n:)": "Passed",
      "HeronTests/Old/testExpected()": "Expected Failure",
    ])
  #expect(ran.failed.isEmpty)
  #expect(ran.failuresOfNoTest.isEmpty)
  #expect(probe.refusal(listed: Set(ran.ends.keys), ran: ran) == nil)
}

/// What holds a failure is "Failed" too, and is no failure of its own then; one that a test expects is none.
@Test func aSuiteThatFailedWithNothingInItThatDidIsAFailureOfNoTest() throws {
  func ran(_ inTheSuite: String) throws -> [String] {
    try xcodeTestsRan(
      Data(
        #"""
        {"testNodes": [{"name": "Plan", "nodeType": "Test Plan", "result": "Failed", "children": [
          {"name": "T", "nodeType": "Unit test bundle", "result": "Failed", "children": [
            {"name": "S", "nodeType": "Test Suite", "result": "Failed", "children": [\#(inTheSuite)]}]}]}]}
        """#.utf8)
    ).failuresOfNoTest
  }
  func test(_ result: String) -> String {
    #"{"name": "a()", "nodeIdentifier": "a()", "nodeType": "Test Case", "result": "\#(result)", "children": [{"name": "known", "nodeType": "Failure Message", "result": "Failed"}]}"#
  }
  let ofItself = ["the Test Suite S failed, and the run's record says nothing of why"]
  #expect(try ran("") == ofItself)
  #expect(try ran(test("Expected Failure")) == ofItself)
  #expect(try ran(test("Failed")).isEmpty)
  #expect(
    try ran(#"{"name": "no port", "nodeType": "Failure Message", "result": "Failed"}"#) == [
      "no port"
    ])
}

/// A new class of a test target is in the list at once, and in no step until one names it: refused before any test runs.
@Test func aTestOfTheSchemeThatNoEntryRunsIsRefused() {
  let (one, other) = (chosen(only: ["T/One"]), chosen(skip: ["T"]))
  let listed: Set = ["T/One/a()", "U/b()"]
  #expect(one.refusalOfTheChoice(listed: listed, others: [one, other]) == nil)
  let refusal = one.refusalOfTheChoice(listed: listed.union(["T/Two/c()"]), others: [one, other])
  #expect(
    refusal?.hasPrefix("T/Two/c()\nno \"xcodebuild-test\" of one-gate.json runs the tests above")
      == true)
  #expect(!one.holds("T/OneMore/a()"))
}

/// A run by hand names each test its text picks by the name xcodebuild lists it by, within what the step runs.
@Test func theTestsAFilterPicksAreNamedToXcodebuildFromItsList() throws {
  let listed: Set = [
    "T/One/lands()", "T/One/flies()", "T/`a name/with words`()", "T/three(n:)", "U/lands()",
  ]
  func words(_ filter: String?, only: [String] = [], skip: [String] = []) throws -> [String] {
    var tests = chosen(only: only, skip: skip)
    tests.filter = filter
    return try tests.choice(among: listed)
  }
  #expect(try words("lands") == ["-only-testing:T/One/lands()", "-only-testing:U/lands()"])
  #expect(try words("lands", only: ["T"]) == ["-only-testing:T/One/lands()"])
  #expect(try words("lands", skip: ["T/One"]) == ["-only-testing:U/lands()"])
  #expect(try words("a name") == ["-only-testing:T/`a name/with words`()"])
  #expect(try words("(n:)") == ["-only-testing:T/three(n:)"])
  // where it leaves none out, and with no filter, the step's own names
  #expect(try words("(", only: ["T"]) == ["-only-testing:T"])
  #expect(try words(nil, skip: ["U"]) == ["-skip-testing:U"])
  var tests = probe
  tests.filter = "a"
  let many = Set(
    (0..<20_000).map { "T/a\($0)" + String(repeating: "x", count: 20) + "()" } + ["T/b()"])
  let refused = #expect(throws: Refused.self) { try tests.choice(among: many) }
  #expect(
    refused?.description
      == "20000 tests have names that hold \"a\", too many to name to xcodebuild: give a longer text, or leave --filter out"
  )
}

@Test func aFilterThatPicksNoTestOrOneSwitchedOffIsRefusedBeforeTheRun() {
  func refusal(_ filter: String?, only: [String] = []) -> String? {
    var tests = chosen(only: only)
    tests.filter = filter
    return tests.refusalOfTheFilter(
      among: XcodeTestsListed(on: ["T/a()", "T/b()", "U/c()"], off: ["T/old()", "U/older()"]),
      of: "p/tests")
  }
  #expect(refusal(nil) == nil)
  #expect(refusal("a()") == nil)
  #expect(
    refusal("z")
      == "no test of p/tests has a name that holds \"z\", of the 3 that xcodebuild built for it: give a part of one of "
      + "T/a(), T/b(), U/c()")
  #expect(
    refusal("c", only: ["T"])
      == "no test of p/tests has a name that holds \"c\", of the 2 that xcodebuild built for it: give a part of one of "
      + "T/a(), T/b()")
  #expect(
    refusal("old", only: ["T"])
      == "T/old()\nthe names of the tests above hold \"old\", and the scheme App or its test plan leaves them out, so this "
      + "run would not run them: switch them on there, or give a text that they do not hold")
}

/// The others of the build are none of its business, and one it chose and xcodebuild passed over is.
@Test func aRunOfTheTestsAFilterPicksIsHeldToThoseAlone() {
  var tests = probe
  tests.filter = "a"
  let listed: Set = ["T/a()", "T/ab()", "U/c()"]
  #expect(
    tests.refusal(
      listed: listed, ran: XcodeTestsRan(ends: ["T/a()": "Passed", "T/ab()": "Passed"]))
      == nil)
  #expect(
    tests.refusal(listed: listed, ran: XcodeTestsRan(ends: ["T/a()": "Passed"]))
      == "T/ab()\nxcodebuild built the tests above and ran none of them: look at what its output says of them, and at "
      + "whether the scheme App or its test plan leaves them out")
}

// MARK: gradle-test, node-test

@Test func aGradleTasksReportsStandInItsModulesFolder() {
  func reports(_ project: String, _ task: String) -> String {
    DescribedGradleTest(project: project, task: task, sources: []).reports
  }
  #expect(
    reports("android", ":app:testDebugUnitTest")
      == "android/app/build/test-results/testDebugUnitTest")
  #expect(reports("sdk", "test") == "sdk/build/test-results/test")
  #expect(reports(".", ":a:b:test") == "a/b/build/test-results/test")
  let words = DescribedGradleTest(project: "sdk", task: "test", sources: []).words
  #expect(words.suffix(3) == ["test", "--rerun", "--console=plain"])
}

@Test func nodesFilesAreThoseNamedAsTestsAmongTheFolders() {
  let tests = DescribedNodeTest(among: ["web"], except: ["web/safari"])
  #expect(
    tests.files(among: [
      "web/b.test.ts", "web/a.test.mjs", "web/a.ts", "web/safari/c.test.ts", "other/d.test.ts",
    ]) == ["web/a.test.mjs", "web/b.test.ts"])
}

private func nodesRefusal(_ events: String, end: End = .exited(0)) throws -> String? {
  try NodeTestsRan(events).refusal(end: end, given: ["/r/a.test.ts", "/r/b.test.ts"])
}

@Test func nodesRunIsHeldToEachFileItWasGiven() throws {
  let both = """
    {"file": "/r/a.test.ts", "tests": 2}
    {"file": "/r/b.test.ts", "tests": 1}
    {"skipped": "away", "reason": "no \\"server\\""}
    {"skipped": "bare"}

    """
  let end = "{\"passed\": 2}\n"
  #expect(try nodesRefusal(both + end) == nil)
  let names = "away (the reason given: no \"server\"); bare (no reason was given)"
  #expect(
    saidSkipped(try NodeTestsRan(both).skipped, noReason: noReasonGiven)
      == ", 2 of them skipped: \(names)")
  #expect(
    try nodesRefusal(both + end, end: .exited(1))?.hasPrefix(
      "node's tests ended with exit status 1")
      == true)
  let stopped = try #require(try nodesRefusal(both, end: .pastItsBound(of: 1)))
  #expect(stopped.hasSuffix(", or give it longer (\"stops-after\")"), "\(stopped)")
  #expect(!stopped.contains("mend each that failed"), "\(stopped)")
  #expect(try nodesRefusal(both)?.hasPrefix("node gave no summary of its run") == true)
  #expect(
    try nodesRefusal(both + "{\"passed\": 0}\n")?.hasPrefix(
      "node passed no test, of 3 with 2 skipped: \(names): mend what they were skipped for")
      == true)
  // as of a file whose every test is marked "todo" and passes
  let noneSkipped = both.split(separator: "\n").prefix(2).joined(separator: "\n")
  #expect(
    try nodesRefusal(noneSkipped + "\n{\"passed\": 0}\n")?.hasPrefix(
      "node passed no test, of 3, and skipped none: it counts one marked \"todo\"") == true)
  #expect(
    try nodesRefusal("{\"file\": \"/r/a.test.ts\", \"tests\": 2}\n" + end)?.hasPrefix(
      "/r/b.test.ts\neach file above holds no test or ended before") == true)
  #expect(
    try nodesRefusal(both.replacing("\"tests\": 1", with: "\"tests\": 0") + end)?.hasPrefix(
      "/r/b.test.ts\nno test is in the files above") == true)
  #expect(
    try nodesRefusal(both + "{\"failedTodo\": \"later\"}\n" + end)?.hasPrefix(
      "later\nthe tests above failed, and node lets each pass") == true)
}

// MARK: gradle-detekt

/// Gradle goes on past the plant's own failure, and what else failed then is no finding of detekt's.
@Test func aTaskThatDetektDidNotFailIsToldFromOneThatItDid() {
  let output = """
    > Task :a:detekt FAILED
    /r/a/DetektPlant.kt:4:5 The method println is forbidden. [ForbiddenMethodCall]
    > Task :b:detekt FAILED
    > Task :c:compileKotlin FAILED

    * What went wrong:
    Execution failed for task ':a:detekt' (registered by plugin 'dev.detekt').
    > Analysis failed with 2 issues.

    Execution failed for task ':b:detekt'.
    > Could not resolve all files for configuration ':b:detekt'.

    Execution failed for task ':c:compileKotlin'.
    > Compilation error. See log for more details
    """
  #expect(tasksFailedButByFindings(output) == [":b:detekt", ":c:compileKotlin"])
}

// MARK: the bounds

private let waiting = "waiting for another project's macOS UI tests to finish"

/// The Mac's screen is one, and how long another project's tests hold it is no time of these: five seconds by the clock,
/// one for each look at the program since it printed `line`, are past both of its bounds.
@Test func theWaitForAnotherProjectsTestsCountsTowardNoBound() throws {
  func run(_ line: String) throws -> End {
    try inFolder { folder in
      let start = ContinuousClock.now
      let looks = Mutex(0)
      return try attemptInOneLog(
        [
          "sh", "-c",
          "echo \"\(line)\"; touch printed; until [ -e goes-on ]; do sleep 0.05; done; echo ran",
        ], in: folder, environment: [:], stoppingAfter: .seconds(2), orSilentFor: 3, fix: "f",
        asItHangs: nil,
        clock: {
          guard FileManager.default.fileExists(atPath: "\(folder)/printed") else { return start }
          let passed = looks.withLock {
            $0 = min($0 + 1, 5)
            return $0
          }
          if passed == 5 {
            _ = FileManager.default.createFile(atPath: "\(folder)/goes-on", contents: nil)
          }
          return start + .seconds(passed)
        }
      ).end
    }
  }
  let time = TimeOfAStep { .now }
  let ends = try TimeOfAStep.$current.withValue(time) { try run(waiting) }
  #expect(ends == .exited(0))
  #expect(time.waits.map(\.what) == ["the machine's screen"])
  #expect(try run("building") == .pastItsBound(of: 2))
}

// MARK: the reader

private let files = [
  "sdk/gradlew", "sdk/build.gradle", "sdk/src/main/a/A.kt", "sdk/src/test/ATest.kt",
  "web/a.test.ts", "web/b.ts", "app/project.yml", "gradlew", "settings.gradle.kts",
  "gradle/libs.toml",
]

private let detekt = #"""
  {"source-sets": [["sdk/src/main", "sdk/src/test"]], 
   "jvm-target": {"version": "17", "file": "sdk/build.gradle", "holds": "JvmTarget.JVM_17"},
   "jars": [{"url": "https://example.org/a.jar", "sha256": "00", "file": "sdk/build.gradle", "holds": "a:a:1"}],
   "android-platform": {"name": "android-37.0", "file": "sdk/build.gradle", "holds": "compileSdk = 37"},
   "plant": {"kotlin-package": "a", "folder": "sdk/src/main/a"}}
  """#

private func read(_ entry: String, systems: String = #"["linux", "macOS"]"#) throws
  -> DescribedEntry
{
  let described = try description(
    reading: Data(
      "{\"systems\": \(systems), \"parts\": [{\"part\": \"p\", \"steps\": [{\"step\": \"s\", \(entry)}]}]}"
        .utf8),
    files: files)
  return try #require(described.parts.first?.steps.first)
}

@Test func eachKindIsReadAsItIsWritten() throws {
  #expect(
    try read(
      #""only-on": "macOS", "simulator": "iPhone 17", "always-runs": true, "xcodebuild-test": {"project": "app/App.xcodeproj", "scheme": "App", "destination": "id={udid}", "derived-data": "app/.build/xcode", "only-testing": ["T"], "skip-testing": ["T/a"]}"#
    ).kind
      == .xcodebuildTest(
        DescribedXcodebuildTest(
          project: "app/App.xcodeproj", scheme: "App", destination: "id={udid}",
          derivedData: "app/.build/xcode", onlyTesting: ["T"], skipTesting: ["T/a"])))
  #expect(
    try read(
      #""reads": ["sdk"], "gradle-test": {"project": "sdk", "task": "test", "sources": ["sdk/src/test"]}"#
    ).kind
      == .gradleTest(DescribedGradleTest(project: "sdk", task: "test", sources: ["sdk/src/test"])))
  #expect(
    try read(#""reads": ["web"], "node-test": {"among": ["web"]}"#).kind
      == .nodeTest(DescribedNodeTest(among: ["web"])))
  let plant = DescribedPlant(package: "a", folder: "sdk/src/main/a")
  #expect(
    try read(
      #""reads": ["sdk"], "gradle-detekt": {"project": "sdk", "task": "detekt", "plant": {"kotlin-package": "a", "folder": "sdk/src/main/a"}}"#
    ).kind == .gradleDetekt(DescribedGradleDetekt(project: "sdk", task: "detekt", plant: plant)))
  #expect(
    try read("\"reads\": [\"sdk\"], \"detekt\": \(detekt)").kind
      == .detekt(
        DescribedDetekt(
          sourceSets: [["sdk/src/main", "sdk/src/test"]],
          jars: [
            DescribedJar(
              url: "https://example.org/a.jar", sha256: "00",
              chosenBy: DescribedChoice(file: "sdk/build.gradle", holds: "a:a:1", line: 3))
          ],
          androidPlatform: DescribedAndroidPlatform(
            name: "android-37.0",
            chosenBy: DescribedChoice(file: "sdk/build.gradle", holds: "compileSdk = 37", line: 4)),
          jvmTarget: DescribedJvmTarget(
            version: "17",
            chosenBy: DescribedChoice(
              file: "sdk/build.gradle", holds: "JvmTarget.JVM_17", line: 2)),
          plant: plant, setOfThePlant: 0)))
}

@Test(arguments: [
  (
    #""always-runs": true, "xcodebuild-test": {"project": "a.xcodeproj", "scheme": "A", "destination": "platform=macOS", "derived-data": "d"}"#,
    "runs xcodebuild, which a Mac alone has, and runs on linux too: add \"only-on\": \"macOS\""
  ),
  (
    #""only-on": "macOS", "always-runs": true, "xcodebuild-test": {"project": "a.xcodeproj", "scheme": "A", "destination": "id={udid}", "derived-data": "d"}"#,
    "holds {udid} and has no simulator made for it"
  ),
  (
    #""only-on": "macOS", "always-runs": true, "xcodebuild-test": {"scheme": "A", "destination": "platform=macOS", "derived-data": "/d"}"#,
    "has no \"project\": add \"project\": "
  ),
  (
    #""reads": ["sdk/src/main"], "gradle-test": {"project": "sdk", "task": "test", "sources": ["sdk/src/test"]}"#,
    "reads \"sdk\", \"sdk/src/test\", which its \"reads\" do not hold"
  ),
  (
    #""reads": ["sdk"], "gradle-test": {"project": ".", "task": ":sdk:test", "sources": ["sdk/src/test"]}"#,
    "reads \"gradle/libs.toml\", \"gradlew\", \"settings.gradle.kts\", which its \"reads\" do not hold"
  ),
  (
    #""reads": ["sdk/src"], "gradle-detekt": {"project": "sdk", "task": "detekt", "plant": {"kotlin-package": "a", "folder": "sdk/src/main/a"}}"#,
    "reads \"sdk\", which its \"reads\" do not hold"
  ),
  (
    #""only-on": "macOS", "reads": ["web"], "xcodebuild-test": {"project": "app/App.xcodeproj", "scheme": "A", "destination": "platform=macOS", "derived-data": "d"}"#,
    "reads \"app/project.yml\", which its \"reads\" do not hold"
  ),
  (
    #""reads": ["web"], "node-test": {"among": ["web/a.test.ts", "web/b.ts"]}"#,
    "names \"web/b.ts\" in \"among\", which hold no file of node's tests"
  ),
  (
    "\"reads\": [\"sdk\"], \"detekt\": \(detekt.replacing("\"sdk/src/test\"]]", with: "\"sdk/build.gradle\"]]"))",
    "reads \"sdk/build.gradle\", which hold no Kotlin file"
  ),
  (
    "\"reads\": [\"sdk\"], \"detekt\": \(detekt.replacing("\"sdk/src/test\"]]", with: "\"sdk/src\"]]"))",
    "names \"sdk/src/main\" in a set that holds \"sdk/src\" too, so detekt would read it twice: take \"sdk/src/main\" out"
  ),
  (
    #""reads": ["sdk"], "gradle-test": {"project": "web", "task": "test", "sources": ["web"]}"#,
    "the repository has no web/gradlew"
  ),
  (
    #""reads": ["web"], "node-test": {"among": ["web/b.ts"]}"#,
    "names \"web/b.ts\" in \"among\", which hold no file of node's tests"
  ),
  (
    #""reads": ["web"], "simulator": "iPhone 17", "node-test": {"among": ["web"]}"#,
    "has \"simulator\", which goes with \"run\", \"swift-test\", \"xcodebuild-test\" alone: delete it"
  ),
  (
    "\"reads\": [\"sdk/src\"], \"detekt\": \(detekt)",
    "reads \"sdk/build.gradle\", which its \"reads\" do not hold"
  ),
  (
    "\"reads\": [\"sdk\"], \"detekt\": \(detekt.replacing("[[\"sdk/src/main\", \"sdk/src/test\"]]", with: "[[\"sdk/src/test\"]]"))",
    "plants in \"sdk/src/main/a\", which stands in none of its \"source-sets\""
  ),
  (
    "\"reads\": [\"sdk\"], \"detekt\": \(detekt.replacing("[[\"sdk/src/main\", \"sdk/src/test\"]]", with: "[\"sdk/src/main\"]"))",
    "and takes a list of lists, none empty: write it as \"source-sets\": [["
  ),
  (
    "\"reads\": [\"sdk\"], \"detekt\": \(detekt.replacing("JvmTarget.JVM_17", with: "JvmTarget.JVM_21"))",
    "has \"version\" 17 and \"holds\" \"JvmTarget.JVM_21\", which does not name 17"
  ),
  (
    "\"reads\": [\"sdk\"], \"detekt\": \(detekt.replacing("{\"version\": \"17\", \"file\": \"sdk/build.gradle\", \"holds\": \"JvmTarget.JVM_17\"}", with: "\"17\""))",
    "write an object, \"jvm-target\": { \"version\": \"17\", \"file\": "
  ),
])
func aKindThatCannotHoldIsRefusedWithWhatToWrite(entry: String, why: String) {
  let refused = #expect(throws: Refused.self) { _ = try read(entry) }
  #expect(refused?.description.contains(why) == true, "\(refused?.description ?? "read")")
}

@Test func aVersionTheBuildMovedFromIsRefusedByTheTextThatChoseIt() throws {
  try inFolder { folder in
    try "implementation 'a:a:2'\n".write(
      toFile: "\(folder)/build.gradle", atomically: true, encoding: .utf8)
    let choice = DescribedChoice(file: "build.gradle", holds: "a:a:1", line: 7)
    #expect {
      try choice.refuseAnother(than: "a-1.jar", fix: "give the new one", in: folder)
    } throws: {
      "\($0)"
        == "build.gradle holds no a:a:1, by which a-1.jar was chosen at one-gate.json:7; build.gradle:1 has "
        + "implementation 'a:a:2': give the new one"
    }
    let now = DescribedChoice(file: "build.gradle", holds: "a:a:2", line: 7)
    try now.refuseAnother(than: "a", fix: "b", in: folder)
    for grown in ["a:a:20", "a:a:2.1", "a:a:2-beta"] {
      try "implementation '\(grown)'\n".write(
        toFile: "\(folder)/build.gradle", atomically: true, encoding: .utf8)
      #expect(throws: Refused.self, "\(grown)") {
        try now.refuseAnother(than: "a", fix: "b", in: folder)
      }
    }
    try "a:a:2".write(toFile: "\(folder)/build.gradle", atomically: true, encoding: .utf8)
    try now.refuseAnother(than: "a", fix: "b", in: folder)
  }
}

/// As Android's build files write it, a call on the version.
@Test func aCallOnTheVersionIsOfThatVersion() throws {
  try inFolder { folder in
    let choice = DescribedChoice(file: "build.gradle", holds: "VERSION_1", line: 7)
    for (text, holds) in [
      ("jvmTarget = VERSION_1.toString()", true), ("jvmTarget = VERSION_1_8.toString()", false),
      ("jvmTarget = VERSION_1.8", false), ("jvmTarget = VERSION_17", false),
    ] {
      try text.write(toFile: "\(folder)/build.gradle", atomically: true, encoding: .utf8)
      let refused = Result {
        try choice.refuseAnother(than: "a", fix: "b", in: folder, isCode: true)
      }
      #expect(((try? refused.get()) != nil) == holds, "\(text)")
    }
  }
}

@Test(arguments: [
  ("17", "jvmToolchain(17)", true), ("1.8", "JvmTarget.JVM_1_8", true),
  ("1.8", "jvmTarget = \"1.8\"", true), ("17", "JvmTarget.JVM_170", false),
  ("8", "JvmTarget.JVM_18", false), ("17", "jvmTarget", false),
])
func aJvmTargetIsNamedByTheTextThatChoosesIt(version: String, holds: String, isNamed: Bool) {
  let choice = DescribedChoice(file: "build.gradle", holds: holds, line: 1)
  #expect(DescribedJvmTarget(version: version, chosenBy: choice).isNamedByItsChoice == isNamed)
}

/// A `[` with a combining mark after it is one Character, and node reads it as the beginning of a class all the same.
@Test func eachMarkOfAPatternInATestsPathStandsForItself() {
  #expect(asNodePattern("a/[id]/b.test.ts") == "a/[[]id]/b.test.ts")
  let marked = asNodePattern("a/[\u{301}id]/b.test.ts")
  #expect(Array(marked.unicodeScalars) == Array("a/[[]\u{301}id]/b.test.ts".unicodeScalars))
}
