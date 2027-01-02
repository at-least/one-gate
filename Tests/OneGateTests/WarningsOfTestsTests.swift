import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// As swift test printed them on Linux, by Swift 6.4.3.
@Test func eachWarningIsReadWithItsTestItsPlaceAndItsWords() {
  #expect(
    swiftTestsWarnings(
      """
      ◇ Test one() started.
      ⚠︎ Test one() recorded a warning at WarnTests.swift:5:32: Issue recorded
      ↳ one warning
      ⚠︎ Test bare() recorded a warning at WarnTests.swift:12:33: Issue recorded
      a line the test printed
      ⚠︎ Test broken() recorded a warning at WarnTests.swift:11:35: Issue recorded
      ↳ its first line
        
        its second line
      another printed
      ◇ Test case passing 1 argument n → 1 to cases(n:) started.
      ⚠︎ Test cases(n:) recorded a warning with 1 argument n → 1 at WarnTests.swift:10:59: Issue recorded
      ↳ of the case 1
      ⚠︎ Test "a "display" name" recorded a warning at WarnTests.swift:15:60: Issue recorded
      ↳ of a display name
      ⚠︎ Suite "a suite" recorded a warning at More.swift:4:186: Issue recorded
      ↳ of its scope
      ⚠︎ Test downgraded() recorded a warning at More.swift:9:101: Expectation failed: 1 == 2
      ↳ said
        more
      ↳ 1 == 2 → false
      printed with no newline⚠︎ Test late() recorded a warning at More.swift:20:1: Issue recorded
      ↳ behind it
      ━ Test known() recorded a known issue at WarnTests.swift:17:51: Issue recorded
      ↳ a known warning
      ✔ Test one() passed after 0.004 seconds with 1 warning.
      """) == [
        "one() at WarnTests.swift:5:32:\none warning",
        "bare() at WarnTests.swift:12:33: Issue recorded",
        "broken() at WarnTests.swift:11:35:\nits first line\n\nits second line",
        "cases(n:) with 1 argument n → 1 at WarnTests.swift:10:59:\nof the case 1",
        "\"a \"display\" name\" at WarnTests.swift:15:60:\nof a display name",
        "Suite \"a suite\" at More.swift:4:186:\nof its scope",
        "downgraded() at More.swift:9:101: Expectation failed: 1 == 2\nsaid\nmore\n1 == 2 → false",
        "late() at More.swift:20:1:\nbehind it",
      ])
}

/// Lines that swift test printed into a file on macOS 27.3.1, by Swift 6.4.2, of several runs, put together, and one of a
/// test that hangs, which none of those did.
private let printedOnAMac = """
  ◇ Test run started.
  ↳ Testing Library Version: 2403
  ↳ Target Platform: arm64e-apple-macos14.0
  ◇ Test fails() started.
  ⚠︎ Suite "a suite" recorded a warning at Warns.swift:33:17: Issue recorded
  ↳ of the suite's scope
  ➜ Test off() skipped: "the reason"
  ◇ Test hangs() started.
  ━ Test knownError() recorded a known issue at Warns.swift:25:69: Issue recorded
  ↳ a known error
  ↳ why known
  ◇ Test case passing 1 argument text → "x
  y" to argued(text:) started.
  ⚠︎ Test fails() recorded a warning at Warns.swift:15:15: Issue recorded
  ↳ beside a failure
  ⚠︎ Test broken() recorded a warning at Warns.swift:12:35: Issue recorded
  ↳ its first line
    its second line
  ⎙ Attached 'a.txt' to attaches().
  ⚠︎ Test argued(text:) recorded a warning with 1 argument text → "x
  y" at Warns.swift:22:68: Issue recorded
  ↳ argued
  ✘ Test fails() recorded an issue at Warns.swift:16:3: Expectation failed: 1 == 2
  ↳ the failure's words
  ↳ 1 == 2 → false
  ➜ Test cancels() was cancelled after 0.001 seconds: "cancelled because"
  ⚠︎ Test downgraded() recorded a warning at Warns.swift:19:15: Caught error: it broke
  and there
  ↳ a comment
  ✔ Test broken() passed after 0.001 seconds with 1 warning.
  ━ Test knownError() passed after 0.001 seconds with 1 known issue.
  ✘ Test fails() failed after 0.001 seconds with 2 issues (including 1 warning).
  ✘ Test run with 16 tests in 2 suites failed after 0.001 seconds with 16 issues (including 13 warnings and 2 known issues).
  Note: Some test targets reported failures:
    - PlantTests (Swift Testing)
  """

/// Those lines by the marks they had there; by those of SF Symbols, which swift test printed with
/// SWT_SF_SYMBOLS_ENABLED=1, two spaces after each; and with the spaces of no width, one or two, that stood before some of
/// them in what xcodebuild 27.2 printed. Written by what was seen to differ. An enum, as swift test prints a test's argument, and
/// these lines would then be taken for those of a run that failed.
private enum LinesOfAMac: CaseIterable {
  case withTheMarksOfLinux, withThoseOfSFSymbols, passedOnByXcodebuild

  var printed: String {
    switch self {
    case .withTheMarksOfLinux: printedOnAMac
    case .withThoseOfSFSymbols:
      [
        ("◇ ", "\u{1007C8}  "), ("↳ ", "\u{100135}  "), ("⚠\u{FE0E} ", "\u{1001FF}  "),
        ("➜ ", "\u{10065F}  "), ("━ ", "\u{100882}  "), ("✘ ", "\u{100884}  "),
        ("✔ ", "\u{10105B}  "), ("⎙ ", "\u{100237}  "),
        ("  its second line", "   its second line"),
      ].reduce(printedOnAMac) { $0.replacing($1.0, with: $1.1) }
    case .passedOnByXcodebuild:
      [("⚠\u{FE0E}", 1), ("◇", 1), ("✔", 2)].reduce(printedOnAMac) {
        $0.replacing(
          "\n\($1.0)", with: "\n\(String(repeating: "\u{200B}", count: $1.1))\($1.0)")
      }
    }
  }
}

@Test(arguments: LinesOfAMac.allCases)
private func whatAMacsSwiftTestPrintsIsReadByAnyOfItsMarks(lines: LinesOfAMac) throws {
  let printed = lines.printed
  #expect(
    swiftTestsWarnings(printed) == [
      "Suite \"a suite\" at Warns.swift:33:17:\nof the suite's scope",
      "fails() at Warns.swift:15:15:\nbeside a failure",
      "broken() at Warns.swift:12:35:\nits first line\nits second line",
      "argued(text:) with 1 argument text → \"x\ny\" at Warns.swift:22:68:\nargued",
      "downgraded() at Warns.swift:19:15: Caught error: it broke\nand there\na comment",
    ])
  #expect(
    swiftTestsSkipped(printed) == [
      SkippedTest(name: "off()", reason: "the reason"),
      SkippedTest(name: "cancels()", reason: "cancelled because"),
    ])
  let run = try #require(swiftTestRuns(in: printed).first)
  #expect(run.tests == 16)
  #expect(!run.passed)
  #expect(run.warnings == 13)
  #expect(testsStartedAndNotEnded(printed) == ["hangs()"])
}

/// The lines after an issue are its description up to the next line of Swift Testing's own.
@Test(arguments: LinesOfAMac.allCases)
private func whyARunFailedIsToldByAnyMarkOfAMacs(ofAMac: LinesOfAMac) throws {
  let lines = ofAMac.printed.split(separator: "\n").map(String.init)
  let issue = try #require(lines.firstIndex { $0.contains("fails() recorded an issue") })
  // each kind of line in its turn is the one after the issue, but for another issue and those that tell more of it
  for next in lines where next.first?.isASCII == false {
    if next.contains(" recorded an issue") || next.contains(/^[↳\u{100135}]/) { continue }
    let told = why(
      ([lines[issue], "more of the issue", next, "printed by the test"]
        + (1...20).map { "a line \($0)" }).joined(separator: "\n"))
    #expect(told.contains(lines[issue] + "\nmore of the issue"), "\(told)")
    #expect(!told.contains("printed by the test"), "\(told)")
  }
  let told = why((lines + (1...20).map { "a line \($0)" }).joined(separator: "\n"))
  for words in ["fails() recorded an issue", "the failure's words", "1 == 2 → false"] {
    #expect(told.contains(words), "\(told)")
  }
  #expect(!told.contains("Target Platform"), "\(told)")
}

/// Swift Testing holds the mark of a difference, by which no line was seen to be printed yet.
@Test(arguments: ["±", "\u{10017A} "]) func aDifferenceAfterAnIssueIsToldWithIt(mark: String) {
  let printed =
    ["✘ Test a() recorded an issue at A.swift:1:1: Expectation failed: a == b"]
    + ["\(mark) inserted [3]"] + (1...30).map { "a line \($0)" }
  #expect(why(printed.joined(separator: "\n")).contains("inserted [3]"))
}

@Test func theLastLineOfARunIsReadWholeWhereItWasCutBySFSymbolsToo() {
  let line = "\u{10105B}  Test run with 12 tests in 3 suites passed after 4.5 seconds."
  for cut in 1..<line.count - 1 {
    let output = "\(line.prefix(cut))warning: deprecated.\n\(line.dropFirst(cut))"
    #expect(swiftTestsPassed(output, counts: [12]), "\(output)")
  }
}

/// An argument's text and an error's description are written with their line ends as they are.
@Test func aWarningWhoseLineHoldsLineEndsIsReadWhole() {
  #expect(
    swiftTestsWarnings(
      """
      ⚠︎ Test argued(text:) recorded a warning with 1 argument text → "x
      y" at More.swift:8:104: Issue recorded
      ↳ argued
      ⚠︎ Test broke() recorded a warning at More.swift:9:2: Caught error: it broke
      and there
      ↳ a comment
      ⚠︎ Test cut() recorded a warning at More.swift:9:2: Caught error: it broke
      what may be its second line
      ✔ Test cut() passed after 0.001 seconds with 1 warning.
      """) == [
        "argued(text:) with 1 argument text → \"x\ny\" at More.swift:8:104:\nargued",
        "broke() at More.swift:9:2: Caught error: it broke\nand there\na comment",
        "cut() at More.swift:9:2: Caught error: it broke … (its first line: it may go on in the lines printed after it)",
      ])
}

@Test func aWarningThatAnotherIssueQuotesIsNone() {
  let warning = "⚠︎ Test one() recorded a warning at A.swift:1:1: Issue recorded"
  #expect(
    swiftTestsWarnings(
      """
      ✘ Test check() recorded an issue at T.swift:1:1: Expectation failed: read("\(warning)")
      ↳ \(warning)
        \(warning)
        ↳ words
      ✘ Test "a name" recorded an issue at T.swift:1:1: read(\(warning))
      """) == [])
  // the words of a warning may be another's lines
  #expect(
    swiftTestsWarnings(
      """
      ⚠︎ Test quotes() recorded a warning at B.swift:7:43: Issue recorded
      ↳ \(warning)
        \(warning)
      """
    ).count == 1)
}

/// An argument and the reason of a skip are written as they are, on the line of the case and of the test.
@Test(arguments: ["⚠\u{FE0E} ", "\u{1001FF}  "])
func aLineThatQuotesAWarningInAnArgumentOrInAReasonIsNone(mark: String) {
  let warning = "\(mark)Test one() recorded a warning at A.swift:1:1: Issue recorded"
  let printed = """
    ◇ Test holds(line:) started.
    ◇ Test case passing 1 argument line → "\(warning)" to holds(line:) started.
    ➜ Test off() skipped: "\(warning)"
    ➜ Test "a name" skipped: "\(warning)"
    ➜ Test "another" skipped: "the test "one" recorded a warning at A.swift:1:1: Issue recorded"
    """
  #expect(swiftTestsWarnings(printed) == [])
  #expect(
    swiftTestsSkipped(printed) == [
      SkippedTest(name: "off()", reason: warning),
      SkippedTest(name: "\"a name\"", reason: warning),
      SkippedTest(
        name: "\"another\"",
        reason: "the test \"one\" recorded a warning at A.swift:1:1: Issue recorded"),
    ])
  #expect(testsStartedAndNotEnded(printed) == ["holds(line:)"])
}

/// A display name may hold the words by which another line is told.
@Test(arguments: ["a \"skipped: \"b", "case passing 1", "it recorded an issue"])
func aWarningOfATestWhoseNameHoldsTheWordsOfAnotherLineIsTold(name: String) {
  let printed = "⚠︎ Test \"\(name)\" recorded a warning at A.swift:1:1: Issue recorded\n↳ words"
  #expect(swiftTestsWarnings(printed) == ["\"\(name)\" at A.swift:1:1:\nwords"])
}

/// What a `"run"` prints may be any program's.
@Test func linesOfAnotherProgramThatReadLikeAWarningOrLikeARunAreNone() {
  #expect(
    saidOfWarnings(
      in: """
        - Test one() recorded a warning at the start of the day
        * Suite b recorded a warning: see above
        log: Test two() recorded a warning with no words
        Test run with 5 warnings
        """) == [])
}

/// A run is known by its count of tests; one that a test's program printed may have no mark.
@Test func aRunIsToldByItsCountOfTests() {
  let printed = """
    Test run with 5 retries passed
    Test run with 0 tests passed
    ✔ Test run with 1 test in 0 suites passed after 0.001 seconds.
    """
  #expect(swiftTestRuns(in: printed).map(\.tests) == [0, 1])
  #expect(!swiftTestsPassed(printed, counts: [1]))
}

/// A program's own list of what it did is of no test that Swift Testing ran.
@Test func aLineWithAMarkOfASCIIIsNoTests() {
  let printed =
    "- Test one() started.\n* Test two() skipped.\n: Test three() passed after 0.5 seconds."
  #expect(testsStartedAndNotEnded(printed) == [])
  #expect(swiftTestsSkipped(printed) == [])
}

@Test func warningsAreToldOneToALineAfterTheirCount() {
  #expect(
    saidOfWarnings(
      in: """
        ⚠︎ Test broken() recorded a warning at A.swift:11:35: Issue recorded
        ↳ its first line
          its second line
        ✔ Test run with 1 test in 0 suites passed after 0.001 seconds with 1 warning.
        """) == [
        "its tests recorded 1 warning",
        "warning: broken() at A.swift:11:35: its first line its second line",
      ])
  #expect(
    saidOfWarnings(in: "✔ Test run with 1 test in 0 suites passed after 0.001 seconds.") == [])
}

private func recorded(_ words: String) -> String {
  "⚠︎ Test a() recorded a warning at A.swift:1:1: Issue recorded\n↳ \(words)\n"
}

@Test func whatIsLeftOutOfManyOrLongWarningsIsSaidAndKeptWhole() throws {
  try inFolder { folder in
    func said(_ output: String) throws -> (first: String, warnings: [String], whole: String) {
      let said = saidOfWarnings(in: output, keptIn: folder)
      let first = try #require(said.first)
      let file = try #require(first.firstMatch(of: /all it printed: (\S+)$/), "\(first)").1
      return (
        first, Array(said.dropFirst()), try String(contentsOfFile: String(file), encoding: .utf8)
      )
    }
    let many = (1...warningsTold + 3).map { recorded("number \($0).") }.joined()
    let ofMany = try said(many)
    #expect(
      ofMany.first.hasPrefix(
        "its tests recorded \(warningsTold + 3) warnings, of which are left out here: 3 past the first \(warningsTold); "
      ), "\(ofMany.first)")
    #expect(ofMany.warnings.count == warningsTold)
    #expect(ofMany.warnings.last == "warning: a() at A.swift:1:1: number \(warningsTold).")
    #expect(ofMany.whole.contains("number \(warningsTold + 3)."))

    let long = try said(recorded(String(repeating: "x", count: charactersOfAWarningTold) + "end"))
    #expect(long.first.contains("the end of 1 longer than \(charactersOfAWarningTold) characters"))
    #expect(long.warnings.first?.hasSuffix("x…") == true)
    #expect(long.whole.contains("xend"))

    // the count of the run's last line, where SwiftPM wrote into the middle of a warning's
    let cut = try said(
      "\(recorded("read"))⚠︎ Test b() recwarning: deprecated\norded a warning at A.swift:2:1: Issue recorded\n"
        + "✘ Test run with 2 tests in 0 suites failed after 0.1 seconds with 3 issues (including 2 warnings)."
    )
    #expect(cut.first.contains("its tests recorded 2 warnings"), "\(cut.first)")
    #expect(cut.first.contains("1 that the run counts and whose words were not found"))
    #expect(cut.warnings == ["warning: a() at A.swift:1:1: read"])
  }
}

/// Its output is told by the refusal alone, as nothing of it comes back to the step. No time goes by until it is printed.
@Test func aRunEndedAsSilentTellsItsWarnings() throws {
  let refused = try inFolder { folder in
    #expect(throws: Refused.self) {
      try attemptInOneLog(
        [
          "sh", "-c", "printf '%s' \"$1\"; touch printed; exec sleep 900", "sh",
          recorded("before it hung"),
        ], in: folder, environment: [:], stoppingAfter: .seconds(secondsUntilATestGivesUp),
        orSilentFor: 1,
        fix: "mend it", asItHangs: nil, clock: clockThatStands(untilThereIs: "\(folder)/printed"))
    }
  }
  let said = refused?.description ?? ""
  #expect(
    said.hasSuffix(
      "\nits tests recorded 1 warning\nwarning: a() at A.swift:1:1: before it hung"), "\(said)")
}

/// A `swift test` that is ended by a record of its event stream that could not be read, as one that is ended by the silence of
/// its tests, tells nothing of what it printed to the step, as its refusal ends the call: what it printed is given to
/// `tellingWarningsOf` first, that the step tells the warnings its tests recorded. A record too long to be held, of a kind whose
/// whole is needed, is the one not read here.
@Test func aSwiftTestEndedByARecordOfItsStreamNotReadGivesWhatItPrintedToBeTold() throws {
  try inFolder { folder in
    var told: [String] = []
    let stream = "\(folder)/events.jsonl"
    let started =
      #"{"kind":"event","payload":{"kind":"testStarted","testID":"T.a()/T.swift:1:2"},"version":"6.3.0"}"#
      + "\n"
    let refused = #expect(throws: Refused.self) {
      try attemptInOneLog(
        [
          "sh", "-c",
          #"printf '%s' "$1"; printf '%s' "$2" > "$3"; head -c 1100000 /dev/zero | tr '\000' x >> "$3"; touch "$4"; exec sleep 900"#,
          "sh", recorded("before it was ended"),
          started
            + #"{"kind":"event","payload":{"kind":"testEnded","messages":[{"symbol":"pass","text":""#,
          stream, "\(folder)/printed",
        ],
        in: folder, environment: [:], stoppingAfter: .seconds(secondsUntilATestGivesUp),
        orSilentFor: nil, fix: "mend the test that hangs", asItHangs: nil,
        silentTests: SilentTests(events: stream, silentFor: .seconds(2)),
        tellingWarningsOf: { told.append($0) })
    }
    // trimmed of its last line end, as what a program printed is given
    #expect(told == [recorded("before it was ended").trimmingCharacters(in: .newlines)], "\(told)")
    let said = refused?.description ?? ""
    #expect(
      said.contains(
        "1 records of Swift Testing's event stream that may tell of a test were not read as the run went on"
      ),
      "\(said)")
  }
}

/// A key is masked before a warning is cut and before its lines are joined.
@Test func aKeyInAWarningIsToldByItsKind() throws {
  try inFolder { folder in
    let filler = String(repeating: "x", count: charactersOfAWarningTold - 40)
    let body = String(repeating: "Ab1", count: 21)
    let begin = "-----BEGIN PRIVATE " + "KEY-----"
    let end = "-----END PRIVATE " + "KEY-----"
    let said = saidOfWarnings(
      in: recorded("the token \(madeUpToken)") + recorded("\(filler) \(madeUpToken)")
        + recorded("\(begin)\n  \(body)\n  \(body)\n  \(end)"), keptIn: folder)
    #expect(said.count == 4)
    #expect(!said.contains(where: showsAnyOfTheToken), "\(said)")
    #expect(said[1] == "warning: a() at A.swift:1:1: the token <a GitHub token>")
    #expect(said[3] == "warning: a() at A.swift:1:1: <a private key in PEM>", "\(said[3])")
  }
}

/// A warning has the lines of its own, and is no part of the issue printed before it.
@Test func theDescriptionOfAnIssueEndsAtAWarning() {
  let printed =
    ["✘ Test fails() recorded an issue at A.swift:1:1: Caught error: it broke", "and there"]
    + ["⚠︎ Test one() recorded a warning at A.swift:2:1: Issue recorded"]
    + (1...30).map { "a line \($0)" }
  let told = why(printed.joined(separator: "\n"))
  #expect(told.contains("and there"))
  #expect(!told.contains("recorded a warning"), "\(told)")
}

@Test(arguments: [
  "with 3 warnings", "with 1 warning and 2 known issues", "with 1 known issue",
  "with 4 issues (including 2 warnings)", "with 4 issues (including 1 warning and 1 known issue)",
])
func theLastLineOfARunWithWarningsIsReadWholeWhereItWasCut(end: String) {
  let output = """
    ✔ Test run with 12 testswarning: '--build-system native' has been deprecated.
     in 3 suites passed after 4.5 seconds \(end).
    """
  #expect(swiftTestsPassed(output, counts: [12]))
}

/// A test that recorded several at once is asked about by its URL, as another bundle may hold one of its name, and what it
/// answers stands in place of the test's own, of which some may be in the list of the tests.
@Test func theWarningsOfXcodesTestsAreReadFromTheRunsRecord() throws {
  let ran = try xcodeTestsRan(Data(XcodesRecordOfWarnings.tests.utf8))
  #expect(ran.ends["HeronTests/two()"] == "Passed")
  #expect(ran.ends["HeronTests/known()"] == "Expected Failure")
  #expect(ran.failed == ["HeronTests/fails()"])
  #expect(
    ran.failures["HeronTests/fails()"] == ["Expectation failed: 1 == 2: the failure's words"])
  #expect(ran.failuresOfNoTest.isEmpty)
  let said = saidOfXcodesWarnings(ran.warnings) { words in
    #expect(words.dropLast() == ["test-details", "--test-id"], "\(words)")
    return Data(try #require(XcodesRecordOfWarnings.details[words.last ?? ""], "\(words)").utf8)
  }
  let summary = try wordsOfXcodesWarnings(
    inTheSummary: Data(XcodesRecordOfWarnings.summary.utf8))
  #expect(said.count == summary.count + 1)
  #expect(
    said == [
      "the run's record holds 15 warnings of its tests (any that Xcode itself gave as they ran is among them, as the record does "
        + "not tell them apart)",
      "warning: OtherTests/two() at Other.swift:4: the first of another two",
      "warning: OtherTests/two() at Other.swift:5: the second of another two",
      "warning: HeronTests/logs() at Heron.swift:24: a runtime issue",
      "warning: HeronTests/two() at Heron.swift:8: the first of two",
      "warning: HeronTests/two() at Heron.swift:9: the second of two",
      "warning: HeronTests/fails() at Heron.swift:19: beside a failure",
      "warning: HeronTests/one() at Heron.swift:6: one warning",
      "warning: HeronTests/broken() at Heron.swift:16: its first line its second line",
      "warning: HeronTests/cases(n:) with the arguments 1 at Heron.swift:11: of the case 1",
      "warning: HeronTests/cases(n:) with the arguments 2 at Heron.swift:11: of the case 2",
      "warning: HeronTests/bare() at Heron.swift:17: Issue recorded",
      "warning: HeronTests/pairs(n:text:) with the arguments 2, \"a, b\" at Heron.swift:13: first",
      "warning: HeronTests/pairs(n:text:) with the arguments 2, \"a, b\" at Heron.swift:14: second",
      "warning: HeronTests/pairs(n:text:) with the arguments 1, \"a, b\" at Heron.swift:13: first",
      "warning: HeronTests/Old/testWarns() at Heron.swift: with no place",
    ])
}

/// The record's nodes of `test` in the bundle T, in which it recorded `warnings`, each by its words.
private func recordedInXcodes(_ test: String, _ warnings: [String]) -> String {
  let nodes = warnings.map {
    #"{"name": "\#($0)", "nodeType": "Runtime Warning", "sourceLocation": {"filePath": "/a/A.swift", "lineNumber": 3}}"#
  }
  let several = #"{"name": "Multiple Runtime Warnings", "nodeType": "Runtime Warning"}"#
  return
    #"{"name": "\#(test)", "nodeType": "Test Case", "nodeIdentifier": "\#(test)", "nodeIdentifierURL": "test://\#(test)", "result": "Passed", "children": [\#(nodes.count > 1 ? several : nodes.joined())]}"#
}

private func warningsInXcodesRecord(ofTests nodes: [String]) throws -> [WarningsInTheRecord] {
  try xcodeTestsRan(
    Data(
      #"{"testNodes": [{"name": "T", "nodeType": "Unit test bundle", "children": [\#(nodes.joined(separator: ", "))]}]}"#
        .utf8)
  ).warnings
}

@Test func aRecordWithNoWarningIsSaidToHoldNone() throws {
  let none = try warningsInXcodesRecord(ofTests: [recordedInXcodes("a()", [])])
  #expect(
    saidOfXcodesWarnings(none) { _ in throw Refused("asked") } == [
      "the run's record holds no warning of its tests"
    ])
}

/// One test is asked about after the other until as many warnings are read as are told, and the record then says how many
/// there are.
@Test func noMoreOfXcodesTestsAreAskedAboutThanAreTold() throws {
  try inFolder { folder in
    let tests = warningsTold
    let recorded = try warningsInXcodesRecord(
      ofTests: (1...tests).map { recordedInXcodes("t\($0)()", ["", ""]) })
    var asked: [String] = []
    let said = saidOfXcodesWarnings(recorded, keptIn: folder) { words in
      asked.append(words.last ?? "")
      if words == ["summary"] {
        let all = (1...tests * 2).map { #"{"message": "Issue recorded: word \#($0)."}"# }
        return Data(#"{"runtimeWarnings": [\#(all.joined(separator: ", "))]}"#.utf8)
      }
      let two = #"{"name": "Issue recorded: w", "nodeType": "Runtime Warning"}"#
      return Data(
        #"{"testRuns": [{"name": "1", "nodeType": "Repetition", "children": [\#(two), \#(two)]}]}"#
          .utf8)
    }
    #expect(asked == (1...tests / 2).map { "test://t\($0)()" } + ["summary"])
    let first = try #require(said.first)
    #expect(
      first.hasPrefix("the run's record holds \(tests * 2) warnings of its tests ("), "\(first)")
    #expect(
      first.contains(
        "), of which are left out here: \(tests) of \(tests / 2) tests that recorded several each; the words of those read: "
      ), "\(first)")
    #expect(said.count == warningsTold + 1)
    let file = try #require(first.firstMatch(of: /the words of those read: (\S+)$/), "\(first)").1
    let whole = try String(contentsOfFile: String(file), encoding: .utf8)
    #expect(whole.contains("T/t\(tests)()"))
    #expect(whole.contains("word \(tests * 2)."))
  }
}

/// No run is judged by a warning, so what cannot be read of one is said, and what was read is told.
@Test func anAnswerOnXcodesWarningsThatDoesNotComeIsSaid() throws {
  try inFolder { folder in
    let recorded = try warningsInXcodesRecord(ofTests: [
      recordedInXcodes("a()", ["", ""]), recordedInXcodes("b()", ["Issue recorded: of b"]),
      recordedInXcodes("c()", ["", ""]),
    ])
    var asked = 0
    let said = saidOfXcodesWarnings(recorded, keptIn: folder) { _ in
      asked += 1
      throw Refused("it is locked\nby another")
    }
    #expect(asked == 1)
    #expect(said.count == 2)
    let first = try #require(said.first)
    #expect(first.hasPrefix("the run's record holds at least 1 warning of its tests ("), "\(first)")
    #expect(
      first.contains(
        "), of which are left out here: those of 2 tests that recorded several each, as xcresulttool's test-details of the "
          + "run's record was not read: it is locked by another; the words of those read: "),
      "\(first)")
    #expect(said.last == "warning: T/b() at A.swift:3: of b")
  }
}

/// Of an answer that still has several in one, the others are no whole answer.
@Test func anAnswerThatHoldsSeveralWarningsInOneIsNotTakenForAllOfThem() throws {
  try inFolder { folder in
    let recorded = try warningsInXcodesRecord(ofTests: [recordedInXcodes("a()", ["", ""])])
    let said = saidOfXcodesWarnings(recorded, keptIn: folder) { _ in
      Data(
        #"""
        {"testRuns": [{"name": "Repetition 1", "nodeType": "Repetition", "children": [
          {"name": "Issue recorded: w", "nodeType": "Runtime Warning"},
          {"name": "Multiple Runtime Warnings", "nodeType": "Runtime Warning"}]}]}
        """#.utf8)
    }
    #expect(said.count == 1)
    #expect(said.first?.contains("at least 0 warnings") == true, "\(said)")
    #expect(
      said.first?.contains("it does not hold each warning of T/a() by itself") == true, "\(said)")
  }
}

/// The answer on a test is of all its runs, for each of which a record may have a node.
@Test func aTestOfTwoNodesInXcodesRecordIsAskedAboutOnce() throws {
  let recorded = try warningsInXcodesRecord(ofTests: [
    recordedInXcodes("a()", ["Issue recorded: w"]), recordedInXcodes("a()", ["", ""]),
  ])
  var asked = 0
  let said = saidOfXcodesWarnings(recorded) { _ in
    asked += 1
    let one = #"{"name": "Issue recorded: w", "nodeType": "Runtime Warning"}"#
    return Data(
      #"{"testRuns": [{"name": "1", "nodeType": "Device", "children": [\#(one), \#(one), \#(one)]}]}"#
        .utf8)
  }
  #expect(asked == 1)
  #expect(said.dropFirst() == ["warning: T/a(): w", "warning: T/a(): w", "warning: T/a(): w"])
}

/// No record was seen to hold one, which would else be left out with no word.
@Test func aWarningOfNoTestIsToldByItsBundle() throws {
  let warning = #"{"name": "w", "nodeType": "Runtime Warning"}"#
  let said = saidOfXcodesWarnings(try warningsInXcodesRecord(ofTests: [warning])) { _ in
    throw Refused("asked")
  }
  #expect(said.last == "warning: T: w")
}

@Test func aKeyInOneOfXcodesWarningsIsToldByItsKindAndALongOneIsCut() throws {
  try inFolder { folder in
    let filler = String(repeating: "x", count: charactersOfAWarningTold - 40)
    let said = saidOfXcodesWarnings(
      try warningsInXcodesRecord(ofTests: [
        recordedInXcodes("a()", ["Issue recorded: the token \(madeUpToken)"]),
        recordedInXcodes("b()", ["Issue recorded: \(filler) \(madeUpToken) \(filler)"]),
      ]), keptIn: folder
    ) { _ in throw Refused("asked") }
    #expect(said.count == 3)
    #expect(!said.contains(where: showsAnyOfTheToken), "\(said)")
    #expect(said[0].contains("the end of 1 longer than \(charactersOfAWarningTold) characters"))
    #expect(said[1] == "warning: T/a() at A.swift:3: the token <a GitHub token>")
    #expect(said[2].hasSuffix("…"))
  }
}

/// Of a step of OneGate's own words for swift test, and of one whose words start it. A pass keeps no warning, so a run that
/// skips the step by it tells none.
@Test func theWarningsOfAStepsTestsAreToldWhereItPassesAndWhereItFails() throws {
  try inRepository([
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "P", targets: [.testTarget(name: "ATests"), .testTarget(name: "BTests")])

    """,
    "Tests/ATests/A.swift": """
    import Testing

    @Test func quiet() {}
    @Test func broken() { Issue.record("its first line\\nits second line", severity: .warning) }
    @Test(arguments: [1, 2]) func cases(n: Int) { Issue.record("of the case \\(n)", severity: .warning) }

    """,
    "Tests/BTests/B.swift": "import Testing\n\n@Test func none() {}\n",
    ".gitignore": ".build/\n",
    descriptionFile: """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "mend the errors", "reads": ["Package.swift", "Tests"]}],
      "steps": [
        {"step": "a", "swift-test": {"package": ".", "targets": ["ATests"]}, "stops-when-silent": 60, "reads-its-sources": true},
        {"step": "b", "swift-test": {"package": ".", "targets": ["BTests"]}, "stops-when-silent": 60, "reads-its-sources": true},
        {"step": "own", "run": ["swift", "test", "--skip-build"], "fix": "mend it", "reads": ["Package.swift", "Tests"]}
      ]}]}

    """,
  ]) { folder in
    func run() throws -> (status: Int32, said: [String]) {
      let made = try description(
        reading: Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(descriptionFile)")),
        files: Repository(holding: folder).files())
      var said: [String] = []
      let status = runGate(made.gateParts(), repository: folder, run: .changed) {
        said.append("\($0)")
      }
      return (status, said)
    }
    func tellsEachWarning(_ said: [String]) {
      for step in ["a", "own"] {
        for line in [
          "its tests recorded 3 warnings",
          "warning: broken() at A.swift:4:35: its first line its second line",
          "warning: cases(n:) with 1 argument n → 1 at A.swift:5:59: of the case 1",
          "warning: cases(n:) with 1 argument n → 2 at A.swift:5:59: of the case 2",
        ] {
          #expect(
            said.count { $0.contains("\"p: \(step): \(line)\"") } == 1, "\(step): \(line)\n\(said)")
        }
      }
    }
    let passed = try run()
    #expect(passed.status == 0, "\(passed.said)")
    tellsEachWarning(passed.said)
    #expect(
      passed.said.contains { $0.contains("p: b: its output holds no warning of its tests") },
      "\(passed.said)")

    let skipped = try run()
    #expect(skipped.status == 0, "\(skipped.said)")
    #expect(!skipped.said.contains { $0.contains("warning") }, "\(skipped.said)")

    try write(
      ["Tests/ATests/Fails.swift": "import Testing\n\n@Test func fails() { #expect(1 == 2) }\n"],
      in: folder)
    let failed = try run()
    #expect(failed.status == 1, "\(failed.said)")
    #expect(failed.said.contains { $0.contains("p: a failed") }, "\(failed.said)")
    tellsEachWarning(failed.said)
  }
}
