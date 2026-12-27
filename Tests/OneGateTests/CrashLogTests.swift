import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func told(_ text: String, of user: UInt32 = 501) throws -> CrashesInTheLog {
  try inFolder { folder in
    try write(["log": text], in: folder)
    var bytes = try BytesRead(file: "\(folder)/log", printedBy: ["log", "show"])
    return try crashes(toldBy: &bytes, of: user)
  }
}

/// macOS starts a process for each report, by whose number the lines of two crashes at once are told apart.
@Test func theLogTellsOfEachCrashWithItsNumberItsNameAndWhatCameOfItsReport() throws {
  let saved = "success: /Users/kim/Library/Logs/DiagnosticReports/Kite App-2126-12-24-140101.ips"
  let one = linesOfTheLog(ofACrashOf: "Kite App", 411, writtenBy: 420, result: saved)
  let two = linesOfTheLog(ofACrashOf: "xctest", 412, writtenBy: 421, at: "01.250000")
  let log = try told(answerOfTheLog([one[0], two[0], two[1], one[1], one[2], two[2]]))
  let second = try #require(date(ofACrash: "2126-12-24 14:01:01 +0800"))
  #expect(
    log.ended == [
      CrashInTheLog(
        number: 411, process: "Kite App", began: second.addingTimeInterval(0.1),
        result: "client log create type 309 result \(saved)"),
      CrashInTheLog(
        number: 412, process: "xctest", began: second.addingTimeInterval(0.25),
        result: "client log create type 309 result FAILED: Log limit exceeded"),
    ])
  #expect(log.ended.map(\.savedAs) == [String(saved.dropFirst("success: ".count)), nil])
  #expect(log.underWay == [])
}

/// `log show` that is asked in the moment in which a line is written may give that line twice.
@Test func aLineThatTheLogGivesTwiceTellsOfOneCrash() throws {
  let lines = linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420)
  let once = try told(answerOfTheLog(lines))
  #expect(once.ended.map(\.number) == [411])
  for at in lines.indices {
    var twice = lines
    twice.insert(lines[at], at: at)
    #expect(try told(answerOfTheLog(twice)) == once, "\(lines[at])")
  }
  let begun = try told(answerOfTheLog([lines[0], lines[0]]))
  #expect(begun.underWay == [411])
  let ofRoot = linesOfTheLog(ofACrashOf: "xctest", 412, writtenBy: 421, of: 0)
  #expect(try told(answerOfTheLog([ofRoot[0]] + ofRoot + lines)).ended == once.ended)
}

/// Root's ReportCrashService writes the report of an exit test that crashes as it is to.
@Test func theCrashOfAnExitTestIsNoneOfTheUsers() throws {
  let lines =
    linesOfTheLog(
      ofACrashOf: "xctest", 411, writtenBy: 420, of: 0,
      result: "success: /Library/Logs/DiagnosticReports/xctest-2126-12-24-140101.ips")
    + linesOfTheLog(ofACrashOf: "Kite", 412, writtenBy: 421)
  let log = try told(answerOfTheLog(lines))
  #expect(log.ended.map(\.number) == [412])
  #expect(log.ofOtherUsers == 1)
}

/// Any program may be named ReportCrashService, and log whatever it likes.
@Test func aLineOfAnotherProgramOfTheReportersNameTellsOfNoCrash() throws {
  let lines = linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420).map {
    $0.replacing(
      #""processImagePath":"\/System\/Library\/"#, with: #""processImagePath":"\/Users\/kim\/"#)
  }
  #expect(try told(answerOfTheLog(lines)) == CrashesInTheLog())
  #expect(try told(answerOfTheLog(lines), of: 0) == CrashesInTheLog())
}

/// What `CrashesAsked` asked of a machine whose reporter answers `reporter` and whose log tells of `underWay`, and when, in
/// milliseconds after the tests' end, by a clock that goes on as it waits alone.
private func asked(
  _ questions: QuestionsAfterXcodesTests, reporter: ReporterOfCrashes = .none,
  underWay: [Int32] = []
) throws -> (times: [String], notWhole: String?) {
  let end = ContinuousClock.now
  var now = end
  var times: [String] = []
  func at() -> Int { Int((end.duration(to: now) / .milliseconds(1)).rounded()) }
  var told = CrashesInTheLog()
  told.underWay = underWay
  let asked = try CrashesAsked(
    after: end, within: questions, clock: { now }, sleep: { now += $0 },
    reporter: {
      times.append("reporter \(at())")
      return reporter
    },
    log: {
      times.append("log \(at())")
      return told
    })
  return (times, asked.notWhole)
}

/// macOS took up a crash within 0.3 s of the end of its process, on a Mac at rest: the log is asked once a second has gone by
/// and no reporter runs, and what is not done after a minute is waited for no longer.
@Test func thisMachinesLogIsAskedASecondAfterTheTestsAndForAMinuteWhileAReportIsWritten() throws {
  let quiet = try asked(.ofThisMachine)
  #expect(quiet.times == ["reporter 1000", "log 1000"])
  #expect(quiet.notWhole == nil)
  let runs = try asked(.ofThisMachine, reporter: .runs)
  #expect(runs.times.filter { $0.hasPrefix("log") } == ["log 61000"])
  #expect(runs.notWhole == "macOS was still writing the report of a crash after 60 s")
  let begun = try asked(.ofThisMachine, underWay: [411])
  #expect(begun.times.prefix(4) == ["reporter 1000", "log 1000", "reporter 1200", "log 1200"])
  #expect(begun.times.last == "log 61000")
  #expect(
    begun.notWhole
      == "macOS was still writing the report of a crash after 60 s, by its log of process 411")
}

@Test func aCrashWhoseReportIsNotDoneIsUnderWay() throws {
  let whole = linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420)
  for lines in [whole.prefix(1), whole.prefix(2)] {
    let log = try told(answerOfTheLog(Array(lines)))
    #expect(log.ended == [])
    #expect(log.underWay == [411])
  }
  // the report of something else than a crash
  let other = whole.map { $0.replacing("[309]", with: "[298]") }
  #expect(try told(answerOfTheLog(other)) == CrashesInTheLog())
}

/// What is not the whole answer, or not one as macOS 27.3.1 gives it, tells of no crash and is not taken for one of none.
@Test(arguments: [
  ("", "it ended before the line by which log show says that it is whole"),
  (
    linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420).joined(separator: "\n"),
    "it ended before the line by which log show says that it is whole"
  ),
  (
    "Timestamp Thread Type\n", "a line of it is no JSON of a line of the log: Timestamp Thread Type"
  ),
  (
    answerOfTheLog([
      linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420)[0],
      linesOfTheLog(ofACrashOf: "xctest", 412, writtenBy: 420)[0],
    ]), "ReportCrashService 420 says otherwise than on macOS 27.3.1 which crash it reports: "
  ),
  (
    answerOfTheLog([
      linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420)[0],
      linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420, at: "01.100001")[0],
    ]), "ReportCrashService 420 says otherwise than on macOS 27.3.1 which crash it reports: "
  ),
  (
    answerOfTheLog([#"{"eventMessage":"\#(String(repeating: "a", count: 1 << 16))"}"#]),
    "holds a line of more than 65536 bytes, and no more of one is read"
  ),
  (
    answerOfTheLog(
      (1...1001).flatMap { linesOfTheLog(ofACrashOf: "xctest", $0, writtenBy: 5000 + $0) }),
    "it tells of more than 1000 crashes, and no more are read"
  ),
])
func anAnswerOfTheLogThatIsNotWholeOrPastItsBoundsIsRefused(text: String, why: String) throws {
  let refused = try #require(throws: Refused.self) { try told(text) }
  #expect("\(refused)".contains(why), "\(refused)")
}

/// As `xcresulttool export diagnostics` wrote it of unit tests on macOS, a file for each run of a bundle.
@Test func theNumbersOfTheProcessesThatRanTheTestsAreReadOfTheRunsDiagnostics() throws {
  func worker(_ number: Int, _ said: String) -> String {
    "2126-12-24 14:01:00 +0000: Worker <XCTHTestRunner: 0x7b4fa3c000, PID: \(number), device: My Mac (4100)> \(said)\n"
  }
  try inFolder { folder in
    try write(
      [
        "a/KiteTests-\(run)/scheduling.log": "2126-12-24 14:00:59 +0000: 4 tests to run\n"
          + worker(411, "finished bootstrapping") + worker(411, "finished successfully"),
        "a/MoreTests-\(run)/scheduling.log": worker(412, "finished bootstrapping"),
        "a/MoreTests-\(run)/session.log": worker(413, "finished bootstrapping"),
      ], in: folder)
    #expect(
      try numbersOfTheTestsProcesses(of: ["KiteTests", "MoreTests"], toldIn: folder) == [411, 412])
    let refused = try #require(throws: Refused.self) {
      try numbersOfTheTestsProcesses(of: ["Kite", "KiteTests", "LostTests"], toldIn: folder)
    }
    #expect(
      "\(refused)".contains("names no process of the tests of Kite, LostTests in a scheduling.log"),
      "\(refused)")
  }
}

/// macOS dates one anew as it takes up the crash, which ends within the time that a report is waited for. A crash shortly
/// before the tests would else account for the date that another gave during them, which the log does not tell of.
@Test func aCrashAccountsForAnOldReportDatedAnewWithinTheTimeOfAReportAlone() {
  let start = Date(timeIntervalSince1970: 1_000_000)
  func crash(_ number: Int32, _ seconds: Double, of process: String = "xctest") -> CrashInTheLog {
    CrashInTheLog(
      number: number, process: process, began: start.addingTimeInterval(seconds), result: nil)
  }
  func numbers(_ dated: [Double], _ crashes: CrashInTheLog...) -> [Int32?] {
    accounts(
      of: dated.enumerated().map {
        ("/r/xctest-2025-12-24-14010\($0).ips", start.addingTimeInterval($1))
      }, by: crashes, within: 60
    ).map { $0.crash?.number }
  }
  #expect(numbers([0.5], crash(1, 0)) == [1])
  #expect(numbers([60], crash(1, 0)) == [1])
  #expect(numbers([61], crash(1, 0)) == [nil])
  #expect(numbers([1200], crash(1, 0)) == [nil])
  // nor one that came after the date, or of another program
  #expect(numbers([0.5], crash(1, 1)) == [nil])
  #expect(numbers([0.5], crash(1, 0, of: "Kite")) == [nil])
  // the nearest before it, and each for one alone
  #expect(numbers([30, 31], crash(1, 0), crash(2, 29)) == [2, 1])
  #expect(numbers([1, 2], crash(1, 0)) == [1, nil])
}

/// The folder's names come in an order of the system's.
@Test func ofSeveralFoldersOfNoKnownBundleTheFirstByNameIsNamed() throws {
  let worker =
    "2126-12-24 14:01:00 +0000: Worker <XCTHTestRunner: 0x7b4fa3c000, PID: 411, device: My Mac (4100)> finished bootstrapping\n"
  try inFolder { folder in
    for at in 10..<50 { try write(["a/x\(at)/scheduling.log": worker], in: folder) }
    let refused = try #require(throws: Refused.self) {
      try numbersOfTheTestsProcesses(of: ["KiteTests"], toldIn: folder)
    }
    #expect("\(refused)".contains("; whose a/x10/scheduling.log is, is not known"), "\(refused)")
  }
}

/// What `xcresulttool` puts behind a bundle's name for each run of it.
private let run =
  "409EFDAB-6CEB-4B2E-8C4D-0A1B2C3D4E5F-Configuration-Test Scheme Action-Iteration-1"

/// A bundle's name may begin another's, whose folder is none of its own, though that one has no result.
@Test func theFolderOfARunIsOfTheBundleWhoseNameStandsBeforeTheRunsUUIDAlone() throws {
  let worker =
    "2126-12-24 14:01:00 +0000: Worker <XCTHTestRunner: 0x7b4fa3c000, PID: 411, device: My Mac (4100)> finished bootstrapping\n"
  try inFolder { folder in
    try write(["a/Kite-Tests-\(run)/scheduling.log": worker], in: folder)
    #expect(try numbersOfTheTestsProcesses(of: ["Kite-Tests"], toldIn: folder) == [411])
    for bundles in [["Kite", "Kite-Tests"], ["Kite"]] as [Set<String>] {
      let refused = try #require(throws: Refused.self) {
        try numbersOfTheTestsProcesses(of: bundles, toldIn: folder)
      }
      #expect(
        "\(refused)".hasSuffix("names no process of the tests of Kite in a scheduling.log"),
        "\(refused)")
    }
    try write(["a/Kite-\(run)/scheduling.log": worker.replacing("411", with: "412")], in: folder)
    #expect(
      try numbersOfTheTestsProcesses(of: ["Kite", "Kite-Tests"], toldIn: folder) == [411, 412])
  }
}

/// Whose tests it is of is not known then, so the numbers are not, and the refusal shows the name.
@Test(arguments: [
  "Kite", "Kite-1", "Kite-409EFDAB-Iteration-1", "409EFDAB-6CEB-4B2E-8C4D-0A1B2C3D4E5F",
])
func aFolderOfARunThatIsNamedOtherwiseIsOfNoBundleAndIsTold(name: String) throws {
  try inFolder { folder in
    try write(
      [
        "a/\(name)/scheduling.log":
          "2126-12-24 14:01:00 +0000: Worker <XCTHTestRunner: 0x7b4fa3c000, PID: 411, device: My Mac (4100)> finished bootstrapping\n"
      ], in: folder)
    let refused = try #require(throws: Refused.self) {
      try numbersOfTheTestsProcesses(of: ["Kite"], toldIn: folder)
    }
    #expect(
      "\(refused)".hasSuffix(
        "names no process of the tests of Kite in a scheduling.log; whose a/\(name)/scheduling.log is, is not known, "
          + "as its folder is not named by a bundle, a hyphen and the run's UUID"), "\(refused)")
  }
}
