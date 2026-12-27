import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

/// A record as Swift Testing of Swift 6.4.3 writes it by version 6.3, but for its instant and its place's paths.
private func issue(
  _ test: String, at line: Int, _ messages: [String], isFailure: Bool = true
) throws -> String {
  let words = try messages.map { "{\"symbol\":\"details\",\"text\":\(try inJSON($0))}" }
    .joined(separator: ",")
  return """
    {"kind":"event","payload":{"issue":{"isFailure":\(isFailure),"isKnown":false,"severity":"error","sourceLocation":\
    {"column":4,"fileID":"KiteTests/Kites.swift","line":\(line)}},"kind":"issueRecorded","messages":[\(words)],\
    "testID":"KiteTests.Kites\\/\(test)\\/Kites.swift:3:4"},"version":"6.3.0"}
    """
}

private func inJSON(_ text: String) throws -> String {
  String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
}

private let begun =
  #"{"kind":"event","payload":{"kind":"runStarted","messages":[]},"version":"6.3.0"}"#
private let ended =
  #"{"kind":"event","payload":{"kind":"runEnded","messages":[]},"version":"6.3.0"}"#

/// What a refusal says of a run that printed `output` and whose event stream has these lines, nil where it has no file.
private func said(
  _ output: String, _ events: [String]?, of listed: [ListedSwiftTest] = []
) throws -> String {
  try inFolder { folder in
    if let events { try write(["events": events.map { "\($0)\n" }.joined()], in: folder) }
    let stream = EventStreamOfARun(file: "\(folder)/events", listed: listed)
    return saidOfFailuresNotPrinted(in: output, events: stream, step: "server/unit")
  }
}

private let lost = """
  ✘ Test flies() recorded an issue at Kites.swift:5:4: Expectation failed: a == 1
  ↳ a → 2
  ✘ Test flies() failed after 0.001 seconds with 1 issue.
  ✘ Test cases(system:status:) with 14 test cases failed after 2670.271 seconds with 1 issue.
  ✘ Test run with 2 tests in 1 suite failed after 2670.300 seconds with 2 issues.
  """

@Test func anIssueThatWasNotPrintedIsToldByTheEventStream() throws {
  let events = [
    begun, try issue("flies()", at: 5, ["Expectation failed: a == 1", "a → 2"]),
    try issue(
      "cases(system:status:)", at: 9, ["Caught error: the kite\nis no bird", "status → 3"]),
    ended,
  ]
  #expect(
    try said(lost, events) == """
      the tests below failed for what the run's event stream says, as swift test did not print all of these words:
      ✘ Test KiteTests.Kites/cases(system:status:) recorded an issue: Kites.swift:9:4: Caught error: the kite
      is no bird
      status → 3
      """)
}

/// Each was printed, though the words of the two are the same but for their place, and one stands under an argument.
@Test func anIssueThatWasPrintedIsNotToldAgain() throws {
  let events = [
    begun, try issue("a()", at: 5, ["Issue recorded", "the kite"]),
    try issue("b(n:)", at: 9, ["Issue recorded", "the kite"]),
    try issue("c()", at: 11, ["Issue recorded", "of no failure"], isFailure: false), ended,
  ]
  let first = "✘ Test a() recorded an issue at Kites.swift:5:4: Issue recorded\n↳ the kite\n"
  let second =
    "✘ Test b(n:) recorded an issue with 1 argument n → 2 at Kites.swift:9:4: Issue recorded\n↳ the kite\n"
  #expect(try said(first + second, events) == "")
  // of two with the same words the one whose place was not printed is told alone
  let told = try said(first, events)
  #expect(told.contains("KiteTests.Kites/b(n:) recorded an issue"), "\(told)")
  #expect(!told.contains("Kites/a()"), "\(told)")
}

@Test func aFailureThatNeitherHasTheWordsOfIsSaidWithTheCommandThatRunsItAlone() throws {
  let command = "one-gate test --step 'server/unit' --filter 'cases(system:status:)'"
  let none = try said(lost, nil)
  #expect(
    none
      == "the test cases(system:status:) failed with 1 issue, and swift test printed the words of 0: why it failed is not "
      + "known, as the run's event stream is not there, as of a run that was ended before swift test wrote it: run it "
      + "alone, by \(command)")
  // killed within a record
  let cut = try said(
    lost, [begun, String(try issue("cases(system:status:)", at: 9, ["a"]).prefix(90))])
  #expect(
    cut.contains("event stream ends before the run did: run it alone, by \(command)"), "\(cut)")
  // one that holds the words of the test says no more of it, though it ends early
  let held = try said(lost, [begun, try issue("cases(system:status:)", at: 9, ["the kite"])])
  #expect(held.hasSuffix("recorded an issue: Kites.swift:9:4: the kite"), "\(held)")
}

/// A warning and a known issue fail no test, and a display name is none that a filter finds.
@Test func theIssuesCountedAreThoseThatFailATest() {
  let tests = testsWithIssuesNotPrinted(
    """
    ✘ Test a() recorded an issue at A.swift:1:1: Issue recorded
    ✘ Test a() failed after 0.1 seconds with 3 issues (including 1 warning and 1 known issue).
    ✘ Test "the kite (small)" failed after 0.1 seconds with 2 issues (including 1 warning).
    ✘ Suite Kites failed after 0.1 seconds with 5 issues.
    ✔ Test b() passed after 0.1 seconds with 1 known issue.
    """)
  #expect(tests.map(\.name) == ["\"the kite (small)\""])
  #expect(tests.map(\.issues) == [1])
}

/// What `read` makes of a stream of these lines, the last of them ended too, but where `cut` takes signs off it.
private func inAStream<Made>(
  _ events: [String], cut: Int = 0, of listed: [ListedSwiftTest],
  _ read: (EventStreamOfARun) throws -> Made
) throws -> Made {
  try inFolder { folder in
    let text = events.map { "\($0)\n" }.joined()
    try write(["events": String(text.dropLast(cut))], in: folder)
    return try read(EventStreamOfARun(file: "\(folder)/events", listed: listed))
  }
}

/// The stream is far longer than what is held of it, in its issues, in their words and in one record.
@Test func whatIsHeldOfAnEventStreamIsBounded() throws {
  func read(_ events: [String]) throws -> EventStreamOfARun {
    try inAStream(events, of: []) { $0 }
  }
  let small = try issue("a()", at: 5, ["a"])
  let many = try read([begun] + Array(repeating: small, count: 5000) + [ended])
  #expect(many.issues.count == EventStreamOfARun.mostIssues)
  #expect(many.issuesLeftOut == 4000)
  #expect(many.amiss == nil)
  let large = try issue("a()", at: 5, [String(repeating: "a", count: 500_000)])
  let long = try read([begun] + Array(repeating: large, count: 20) + [ended])
  #expect(
    long.issues.reduce(0) { $0 + $1.text.utf8.count } <= EventStreamOfARun.mostBytesOfTheirWords)
  #expect(long.issues.count == 8)
  let longer = try issue("a()", at: 5, [String(repeating: "a", count: 5_000_000)])
  let one = try read([begun, longer, small, ended])
  #expect(one.issues.count == 1)
  #expect(one.amiss?.hasPrefix("has 1 records that are longer") == true, "\(one)")
  // tests that the list does not hold, however many there are
  let others = try read(
    [begun] + (0..<5000).map { event("testEnded", "t\($0)()", "Test t() passed.") } + [ended])
  #expect(others.notListed.count == EventStreamOfARun.mostNotListed)
}

/// The records of a test's cases hold its arguments, and nothing of them is read: what an argument quotes is not either.
@Test(arguments: [0, 3_800_000])
func aCaseWhoseArgumentQuotesARecordLeavesTheEventStreamWhole(signs: Int) throws {
  let quoted = [
    try issue("b()", at: 5, ["the kite"]), record(of: "b()", shownAs: "the kite"), begun,
    "displayName",
  ].joined(separator: "\n")
  let words = try inJSON(
    "Test case passing 1 argument text → \"\(quoted)\(String(repeating: "a", count: signs))\"")
  let ofACase = """
    {"kind":"event","payload":{"kind":"testCaseStarted","messages":[{"symbol":"default","text":\(words)}],\
    "testID":"KiteTests.a()\\/Kites.swift:3:4"},"version":"6.3.0"}
    """
  try inAStream([begun, ofACase] + ofTwoTargets.dropFirst(), of: three) { stream in
    #expect(stream.amiss == nil)
    #expect(stream.issues.isEmpty)
    #expect(!stream.saysATestFailed)
    #expect(stream.shown == [:])
    #expect(stream.notRun(of: three) == [])
  }
}

/// What it says is not known then, so no count is taken from the stream.
@Test func aRecordLongerThanIsHeldIsUnreadWhereItsKindIsReadOrIsNotSaid() throws {
  let long = String(repeating: "a", count: 3_800_000)
  for record in [
    try issue("a()", at: 5, [long]), event("testEnded", "a()", long),
    #"{"kind":"event","payload":{"messages":[{"text":"\#(long)"}],"kind":"testCaseStarted"}}"#,
  ] {
    try inAStream(ofTwoTargets + [begun, record, ended], of: three) {
      #expect($0.amiss?.hasPrefix("has 1 records that are longer") == true, "\(record.prefix(120))")
    }
  }
}

/// The end of a process within a case's record, and the next one's beginning on the same line.
@Test func aRecordThatFollowsATornOneOnItsLineIsNotPassedOver() throws {
  let torn = String(event("testCaseStarted", "a()", "Test case").prefix(70))
  try inAStream([begun, torn + begun, ended], of: three) {
    #expect($0.amiss?.hasPrefix("has 1 records") == true, "\($0)")
  }
}

/// The stream is then not taken for whole: a record is passed over only where it is whole and of a kind that is known.
@Test func aLineThatIsNoWholeRecordOfAKnownKindIsUnread() throws {
  let ofACase = event("testCaseStarted", "a()", "Test case")
  let long = event("testCaseStarted", "a()", String(repeating: "a", count: 2_000_000))
  for line in [
    "the kite", "", String(ofACase.prefix(60)), String(ofACase.prefix(70)) + ofACase,
    event("testOfAKindToCome", "a()", "Test a()"),
    String(long.prefix(70)) + ofACase, String(long.prefix(1_500_000)) + ofACase,
    String(ofACase.prefix(70)) + long, String(long.dropLast()),
    event("a kind \(String(repeating: "a", count: 2_000_000))", "a()", "Test a()"),
  ] {
    try inAStream([begun, line, ended], of: three) {
      #expect($0.amiss?.hasPrefix("has 1 records") == true, "\(line.prefix(200))")
    }
  }
}

/// Each kind that Swift Testing of Swift 6.4.3 writes and that nothing is read of, of any length where it says it in time.
@Test func aWholeRecordOfAKindThatIsNotReadIsPassedOver() throws {
  let records =
    [
      "testCaseStarted", "testCaseEnded", "testCaseCancelled", "testCancelled", "valueAttached",
    ].map { event($0, "a()", "Test a()") } + [
      #"{"kind":"test","payload":{"id":"KiteTests.Kites","kind":"suite","name":"Kites"},"version":"6.3.0"}"#,
      event("testCaseStarted", "a()", String(repeating: "a", count: 3_000_000)),
      event("testStarted", "Kites", "Suite Kites started.")
        .replacing("\\/Kites.swift:3:4", with: ""),
    ]
  try inAStream(ofTwoTargets + [begun] + records + [ended], of: three) {
    #expect($0.amiss == nil)
  }
}

/// What is left out for the bound takes none of it from those that come after.
@Test func wordsThatAreNotHeldCountTowardsNoBound() throws {
  let large = try issue("a()", at: 5, [String(repeating: "a", count: 500_000)])
  let small = try issue("a()", at: 7, ["the kite"])
  let skips = [
    event("testSkipped", "a()", "Test a() skipped.", "skip"),
    event("testSkipped", "b()", #"Test b() skipped: \"why\""#, "skip"),
  ]
  try inAStream(
    [begun] + Array(repeating: large, count: 9) + [small] + skips + [ended], of: three
  ) {
    #expect($0.issues.count == 9)
    #expect($0.issues.last?.text == "Kites.swift:7:4: the kite")
    #expect($0.issuesLeftOut == 1)
    #expect($0.skipped.map(\.reason) == [nil, "why"])
  }
  // one that gave no reason is given none, though the bound is reached
  let full = try issue("a()", at: 5, [String(repeating: "a", count: (1 << 20) - 1000)])
  try inAStream([begun] + Array(repeating: full, count: 5) + skips + [ended], of: three) {
    #expect($0.skipped.first == SkippedTest(name: "KiteTests.a()", reason: nil))
  }
}

/// However often a stream says that one is skipped, no more are held than the list has of its name.
@Test func theSkippedTestsHeldAreBoundedByTheList() throws {
  let skip = event("testSkipped", "a()", "Test a() skipped.", "skip")
  try inAStream([begun] + Array(repeating: skip, count: 5000) + [ended], of: three) {
    #expect($0.skipped.count == 1)
  }
}

/// Two files of a target may each have a test of one name.
@Test func aTestThatWasLeftOutIsToldApartFromOneOfItsNameThatBegan() throws {
  let two = listedSwiftTests(in: "KiteTests.a()\nKiteTests.a()")
  let began = event("testStarted", "a()", "Test a() started.", "default")
  let leftOut = event("testSkipped", "a()", "Test a() skipped.", "skip")
  try inAStream([begun, began, leftOut], of: two) {
    #expect($0.notStarted(of: two) == [])
    #expect($0.startedAndNotEnded(of: two) == ["KiteTests.a()"])
  }
  let cancelled = event("testEnded", "a()", "Test a() was cancelled.", "skip")
  try inAStream([begun, began, cancelled], of: two) {
    #expect($0.notStarted(of: two) == ["KiteTests.a()"])
    #expect($0.startedAndNotEnded(of: two) == [])
  }
}

/// `swift test` printed one of its two, and the stream holds that one alone, or the other too.
@Test func theIssuesOfATestWhoseWordsAreLackingAreCounted() throws {
  let output = """
    ✘ Test a() recorded an issue at Kites.swift:5:4: Issue recorded
    ↳ one
    ✘ Test a() failed after 0.001 seconds with 2 issues.
    """
  let one = try issue("a()", at: 5, ["Issue recorded", "one"])
  let told = try said(output, [begun, one])
  #expect(
    told
      == "the test a() failed with 2 issues, and the words of 1 of them are lacking: swift test printed those of 1, and "
      + "the run's event stream ends before the run did: run it alone, by one-gate test --step 'server/unit' --filter 'a()'"
  )
  let both = try said(output, [begun, one, try issue("a()", at: 7, ["two"])])
  #expect(both.hasSuffix("Kites.swift:7:4: two"), "\(both)")
  // of three, with one more in the stream than was printed
  let three = try said(
    output.replacing("2 issues", with: "3 issues"), [begun, one, try issue("a()", at: 7, ["two"])])
  #expect(
    three.contains(
      "the words of 1 of them are lacking: swift test printed those of 1 and the lines of the event stream above hold "
        + "those of 1 more, and"), "\(three)")
}

#if os(Linux)
  /// In a process of its own, as the tests beside it hold memory too.
  @Test func anEventStreamIsNotHeldInMemory() async {
    await #expect(processExitsWith: .success) {
      let (count, kilobytes) = (2048, 64)
      try inFolder { folder in
        let path = "\(folder)/events"
        try write(["events": "\(begun)\n"], in: folder)
        let file = try #require(FileHandle(forWritingAtPath: path))
        try file.seekToEnd()
        let words = String(repeating: "a", count: kilobytes << 10)
        let record = Data((event("testStarted", "a()", words, "default") + "\n").utf8)
        for _ in 0..<count { try file.write(contentsOf: record) }
        try file.write(
          contentsOf: Data((passes("a()") + [ended, ""]).joined(separator: "\n").utf8))
        try file.close()

        let read = EventStreamOfARun(file: path, listed: listedSwiftTests(in: "KiteTests.a()"))
        #expect(read.amiss == nil)
        #expect(read.started == ["KiteTests.a()": count + 1])
        #expect(read.ended == ["KiteTests.a()": 1])
        let status = try String(contentsOfFile: "/proc/self/status", encoding: .utf8)
        let line = try #require(status.split(separator: "\n").first { $0.hasPrefix("VmHWM:") })
        let peak = try #require(
          line.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }.first)
        #expect(peak < count * kilobytes, "\(peak) kB, of a stream of \(count * kilobytes) kB")
      }
    }
  }
#endif

private func event(
  _ kind: String, _ test: String, _ text: String, _ symbol: String = "pass",
  in target: String = "KiteTests"
) -> String {
  """
  {"kind":"event","payload":{"kind":"\(kind)","messages":[{"symbol":"\(symbol)","text":"\(text)"}],\
  "testID":"\(target).\(test)\\/Kites.swift:3:4"},"version":"6.3.0"}
  """
}

/// What the stream tells of a test before the run begins.
private func record(of test: String, shownAs name: String) -> String {
  """
  {"kind":"test","payload":{"displayName":"\(name)","id":"KiteTests.\(test)\\/Kites.swift:3:4","kind":"function",\
  "name":"\(test)"},"version":"6.3.0"}
  """
}

private func passes(_ test: String, in target: String = "KiteTests") -> [String] {
  [
    event("testStarted", test, "Test \(test) started.", "default", in: target),
    event("testEnded", test, "Test \(test) passed after 0.001 seconds.", in: target),
  ]
}

private let three = listedSwiftTests(in: "KiteTests.a()\nKiteTests.b()\nOtherTests.a()")
/// What `swift test` printed of the three where a piece of it was dropped, the last line in it.
private let printedInPart = "◇ Test a() started.\n✔ Test b() passed after 0.001 seconds."
/// The streams of the two targets' processes, joined as SwiftPM joins them.
private let ofTwoTargets =
  [begun] + passes("a()", in: "OtherTests") + [ended, begun] + passes("a()") + passes("b()")
  + [ended]

private func judged(
  _ events: [String], cut: Int = 0, end: End = .exited(0), output: String = printedInPart
) throws -> (tests: [SkippedTest], source: String) {
  try inAStream(events, cut: cut, of: three) {
    try skippedOfSwiftTestsThatPassed(three, end: end, output: output, events: $0, step: "p/unit")
  }
}

private func refusal(
  _ events: [String], cut: Int = 0, end: End = .exited(0), output: String = printedInPart
) -> String {
  do {
    _ = try judged(events, cut: cut, end: end, output: output)
    return "it passed"
  } catch { return "\(error)" }
}

@Test func aRunWhoseLastLineWasNotPrintedPassesByItsEventStream() throws {
  let passed = try judged(ofTwoTargets)
  #expect(passed.tests == [])
  #expect(passed.source == "")
  // what the output counts is no second source, neither where it has more nor where it has fewer
  let other = "✔ Test run with 7 tests in 0 suites passed after 0.1 seconds."
  #expect(try judged(ofTwoTargets, output: other).source == "")
}

/// Though the run ended with 0 and its last line counts as many as are listed.
@Test func aRunOfFewerTestsThanAreListedIsRefusedByItsEventStream() {
  let whole = "✔ Test run with 3 tests in 0 suites passed after 0.1 seconds."
  // the process of a target that ran none writes its beginning and its end
  let one = [begun, ended, begun] + passes("a()") + passes("b()") + [ended]
  let missed = refusal(one, output: whole)
  #expect(missed.contains("\nthe tests listed that did not run: OtherTests.a()"), "\(missed)")
  // one that began and has no end did not run, nor does a second end of another stand for it
  let twice = [begun] + passes("a()") + passes("a()") + passes("b()") + [ended]
  #expect(refusal(twice, output: whole).contains("did not run: OtherTests.a()"))
  let more = refusal([begun] + passes("c()") + [ended] + ofTwoTargets, output: whole)
  #expect(more.contains("are not listed, the first of them: KiteTests.c()"), "\(more)")
}

@Test func aRunThatFailedByEitherOfTheTwoIsRefused() throws {
  let bad = [begun, try issue("a()", at: 5, ["the kite"]), ended] + ofTwoTargets
  #expect(refusal(bad).contains("ended with exit status 0 and a test failed: mend"))
  #expect(refusal(ofTwoTargets, end: .exited(1)).contains("swift test ended with exit status 1"))
  let printed = "✘ Test a() failed after 0.1 seconds with 1 issue."
  let unknown = refusal(ofTwoTargets, output: printed)
  #expect(
    unknown.contains("its output says what its event stream does not know, a(): mend"), "\(unknown)"
  )
  let run = "✘ Test run with 3 tests in 0 suites failed after 0.1 seconds with 1 issue."
  #expect(refusal(ofTwoTargets, output: run).contains("does not know, a run that failed: mend"))
  // the last line of a test or of a run that is marked as one that failed, of which no issue is written
  let test = ofTwoTargets.map {
    $0.contains("Test b() passed")
      ? event("testEnded", "b()", "Test b() failed after 0.001 seconds.", "fail") : $0
  }
  #expect(refusal(test).contains("ended with exit status 0 and a test failed: mend"))
  let failed = ended.replacing(
    #""messages":[]"#, with: #""messages":[{"symbol":"fail","text":"Test run failed."}]"#)
  #expect(
    refusal(ofTwoTargets.dropLast() + [failed]).contains(
      "ended with exit status 0 and a test failed: mend"))
  // a test that has a name of its own is printed by that one
  let named = "✘ Test \"the kite\" failed after 0.1 seconds with 1 issue."
  let ofItsOwn = refusal([record(of: "b()", shownAs: "the kite")] + ofTwoTargets, output: named)
  #expect(ofItsOwn.contains("does not know, \"the kite\": mend"), "\(ofItsOwn)")
  #expect(try judged(ofTwoTargets, output: named).tests == [])
  // a line of another package's test, which a test of this one ran and printed
  let another = "✘ Test ofAnother() failed after 0.1 seconds with 1 issue."
  #expect(try judged(ofTwoTargets, output: another).tests == [])
}

/// What failed before it was stopped is to be mended too, and else no test is said to have failed.
@Test func aRunStoppedAtItsBoundNamesTheKeyThatGivesItLongerAndWhatFailedOnlyWhereATestDid() throws
{
  let hung = refusal([begun] + passes("a()"), end: .pastItsBound(of: 1))
  #expect(
    hung.contains(", or give it longer (\"stops-after\"), as each test target's tests were to run"),
    "\(hung)")
  #expect(!hung.contains("mend what failed"), "\(hung)")
  let failed = refusal([begun, try issue("a()", at: 5, ["the kite"])], end: .pastItsBound(of: 1))
  #expect(
    failed.contains(", or give it longer (\"stops-after\"); mend what failed, as each"),
    "\(failed)")
}

/// A stream that is cut has no count of a run that passed, and the line says which source has.
@Test func aCutEventStreamLeavesTheCountToTheOutputAndSaysSo() throws {
  let whole = """
    ➜ Test b() skipped: "no server"
    ✔ Test run with 3 tests in 0 suites passed after 0.1 seconds.
    """
  let counted = try judged(ofTwoTargets, cut: 30, output: whole)
  #expect(counted.tests == [SkippedTest(name: "b()", reason: "no server")])
  #expect(
    counted.source
      == ", counted by what swift test printed, as the run's event stream ends before the run did")
  // of neither is it known that every test ran
  #expect(refusal(ofTwoTargets, cut: 30).contains("no passed run held the tests of"))
}

/// As where a later test's code ended the process with 0 and another package's run, which a test ran, counted as many.
@Test func aFailureRefusesARunWhoseEventStreamIsNotWholeThoughItsLastLinePassed() throws {
  let whole = "✔ Test run with 3 tests in 0 suites passed after 0.1 seconds."
  let printed = "✘ Test a() failed after 0.1 seconds with 1 issue.\n\(whole)"
  let known = [begun, try issue("a()", at: 5, ["the kite"]), ended]
  let notAnEvent = #"{"kind":"runStarted"}"#
  for (events, cut, amiss) in [
    (ofTwoTargets, 30, "ends before the run did"),
    ([notAnEvent] + ofTwoTargets, 0, "has 1 records that are longer than is read"),
  ] {
    #expect(try judged(events, cut: cut, output: whole).source.contains(amiss))
    let byTheStream = refusal(known + events, cut: cut, output: whole)
    #expect(
      byTheStream.contains("ended with exit status 0 and a test failed: mend"), "\(byTheStream)")
    let byTheOutput = refusal(events, cut: cut, output: printed)
    #expect(
      byTheOutput.contains(
        "and its output says what its event stream, which \(amiss)"), "\(byTheOutput)")
    #expect(byTheOutput.contains("does not know, a(): mend"), "\(byTheOutput)")
  }
}

/// A test is told by its whole name: `data()` ends as `a()` does.
@Test func aFailureWithNoWordsIsToldThoughAnotherTestsNameEndsAsItsDoes() throws {
  let events = [begun, try issue("data()", at: 5, ["the kite"])]
  for name in ["a()", "b()"] {
    let told = try said("✘ Test \(name) failed after 0.1 seconds with 1 issue.", events)
    #expect(told.contains("the test \(name) failed with 1 issue"), "\(told)")
  }
  for name in ["data()", "Kites/data()", "KiteTests.Kites/data()"] {
    let told = try said("✘ Test \(name) failed after 0.1 seconds with 1 issue.", events)
    #expect(told.contains("the kite"), "\(told)")
    #expect(!told.contains("is not known"), "\(told)")
  }
}

/// The output has the test's own name, and the stream's issue the function's.
@Test func aTestWithANameOfItsOwnWhoseWordsAreToldIsNotSaidToHaveFailedForNoKnownCause() throws {
  let events = [
    record(of: "Kites\\/data()", shownAs: "the data"), begun,
    try issue("data()", at: 5, ["the kite"]),
  ]
  let listed = listedSwiftTests(in: "KiteTests.Kites/data()")
  let told = try said(
    "✘ Test \"the data\" failed after 0.1 seconds with 1 issue.", events, of: listed)
  #expect(told.contains("the kite"), "\(told)")
  #expect(!told.contains("is not known"), "\(told)")
  let other = try said(
    "✘ Test \"other data\" failed after 0.1 seconds with 1 issue.", events, of: listed)
  #expect(other.contains("the test \"other data\" failed with 1 issue"), "\(other)")
}

/// Each record is written at once, so a cut stream still tells what each test of a run that was ended had come to.
@Test func theTestsOfARunThatWasEndedAreToldByWhatItsStreamHolds() {
  let events =
    [begun] + passes("a()") + [event("testStarted", "b()", "Test b() started.", "default")]
  for cut in [0, 30] {
    let said = refusal(
      events + passes("a()", in: "OtherTests").prefix(cut == 0 ? 0 : 1), cut: cut, end: .signaled(9)
    )
    #expect(said.contains("\nthe tests started and not ended: KiteTests.b()"), "\(said)")
    #expect(said.contains("does not show started: OtherTests.a()"), "\(said)")
  }
}

/// The reason is what the test's name leaves of the words, its quotes and line ends in it.
@Test func theTestsSkippedAreToldByTheEventStream() throws {
  let named = #"""
    {"kind":"test","payload":{"displayName":"a name skipped: \"b\"","id":"KiteTests.b()\/Kites.swift:3:4","kind":"function",\#
    "name":"b()"},"version":"6.3.0"}
    """#
  let suite = #"""
    {"kind":"event","payload":{"kind":"testSkipped","messages":[{"symbol":"skip","text":"Suite Off skipped."}],\#
    "testID":"KiteTests.Off"},"version":"6.3.0"}
    """#
  let events = [
    named, begun, suite,
    event("testSkipped", "b()", #"Test \"a name skipped: \"b\"\" skipped: \"why\""#, "skip"),
    event("testStarted", "a()", "Test a() started.", "default"),
    event(
      "testEnded", "a()", #"Test a() was cancelled after 0.001 seconds: \"no \"server\"\nhere\""#,
      "skip"),
    event("testSkipped", "a()", "Test a() skipped.", "skip", in: "OtherTests"), ended,
  ]
  #expect(
    try judged(events).tests == [
      SkippedTest(name: "KiteTests.b()", reason: "why"),
      SkippedTest(name: "KiteTests.a()", reason: "no \"server\" here"),
      SkippedTest(name: "OtherTests.a()", reason: nil),
    ])
}
