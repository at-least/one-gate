import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What is asked of the machine once xcodebuild has ended, by stand-ins of xcodebuild, xcrun, log and pgrep: a machine too busy
/// to answer takes nothing from what the tests came to. One test asks the system itself of a real crash.

/// The words of a shell that print a program with no code, as a linker writes the head of a bundle, of the UUID given.
private func program(_ uuid: String?) -> String {
  func bytes(_ number: UInt32) -> [UInt8] {
    (0..<4).map { UInt8(truncatingIfNeeded: number >> ($0 * 8)) }
  }
  // <mach-o/loader.h>: a bundle for arm64, with one load command of 24 bytes or none
  let head: [UInt32] = [
    0xfeed_facf, 0x0100_000c, 0, 8, uuid == nil ? 0 : 1, uuid == nil ? 0 : 24, 0, 0,
  ]
  let digits = Array((uuid ?? "").filter { $0 != "-" })
  let id = stride(from: 0, to: digits.count, by: 2).compactMap {
    UInt8(String(digits[$0...$0 + 1]), radix: 16)
  }
  let all = head.flatMap(bytes) + (uuid == nil ? [] : bytes(0x1b) + bytes(24) + id)
  return "printf '"
    + all.map { "\\" + String($0, radix: 8) }.map {
      $0.count < 4 ? "\\" + String(repeating: "0", count: 4 - $0.count) + $0.dropFirst() : $0
    }.joined() + "'"
}

/// The words of a shell that print the head of a program for two processors, cut short before it says where each is.
private let programCutShort = #"printf '\312\376\272\276\000\000\000\002'"#

/// What stands in the program of the tests' bundle.
private let ownIdentifier = "44bc71dd-0c9e-353e-a260-403979b6ccd2"

/// A report of a crash of the tests.
private let ofTheTests = report(of: "KiteTests", ownIdentifier)

/// What a build does that leaves a second bundle of tests, whose program the words `program` print.
private func buildsMoreTests(_ program: String) -> String {
  """
  mkdir dd/Build/Products/MoreTests.xctest
  cp "$state/Info.plist" dd/Build/Products/MoreTests.xctest
  \(program) >dd/Build/Products/MoreTests.xctest/KiteTests
  """
}

/// Builds a bundle of one test, or of two where the file `lists-lands` is there, lists them, and ends its run with 0, a record left and, where the file `crashed` is there,
/// what it holds as a report of macOS. The build runs the file `build-does` as well, and the run
/// the file `run-does`, where one is there.
private let xcodebuild = """
  #!/bin/sh
  state=${0%/*}
  for word; do
    case $word in
      build-for-testing)
        mkdir -p dd/Build/Products/KiteTests.xctest
        cp "$state/Info.plist" dd/Build/Products/KiteTests.xctest
        \(program(ownIdentifier)) >dd/Build/Products/KiteTests.xctest/KiteTests
        [ ! -e "$state/build-does" ] || . "$state/build-does"
        exit ;;
      *.json)
        also=
        [ ! -e "$state/lists-lands" ] || also=', {"identifier": "KiteTests/lands()"}'
        echo '{"errors": [], "values": [{"enabledTests": [{"identifier": "KiteTests/flies()"}'"$also"'], "disabledTests": []}]}' >"$word"
        exit ;;
      *.xcresult)
        mkdir "$word"
        echo "what each test came to" >"$word/record"
        [ ! -e "$state/crashed" ] || cat "$state/crashed" >"$state/reports/\(first)"
        [ ! -e "$state/run-does" ] || . "$state/run-does"
        echo "** TEST EXECUTE SUCCEEDED **"
        exit ;;
    esac
  done
  exit 9
  """

/// Each question of `xcrun` and `pgrep` runs the file `<program>-does` first, where one is there. The tests began a second
/// before the crash that a `report` tells of, at 14:01:00.6 there, unless the file `began` answers otherwise.
private let xcrun = """
  #!/bin/sh
  state=${0%/*}
  if [ "$4" = summary ]; then
    [ ! -e "$state/began" ] || . "$state/began"
    echo '{"startTime": 4953765660.6}'
    exit
  fi
  [ "$2" = export ] || [ ! -e "$state/$1-does" ] || . "$state/$1-does"
  case "$1 $2" in
    "xcresulttool export")
      # --path <bundle> --output-path <folder>
      mkdir -p "$7"
      echo exported >>"$state/exported"
      [ ! -e "$state/diagnostics" ] || cp -R "$state/diagnostics/." "$7" ;;
    xcresulttool*)
      echo '{"testNodes": [{"name": "KiteTests", "nodeType": "Unit test bundle", "children": [
        {"name": "flies()", "nodeType": "Test Case", "nodeIdentifier": "flies()", "result": "Passed"}]}]}' ;;
  esac
  """

/// The Xcode in use is the one DEVELOPER_DIR names, or the folder `Xcode` beside this.
private let xcodeSelect = #"""
  #!/bin/sh
  echo "$*" >>"${0%/*}/xcode-asked"
  echo "${DEVELOPER_DIR:-${0%/*}/Xcode}"
  """#

private let pgrep = """
  #!/bin/sh
  state=${0%/*}
  echo "$*" >>"$state/asked"
  [ ! -e "$state/pgrep-does" ] || . "$state/pgrep-does"
  exit 1
  """

/// macOS's log, which tells of the crashes that the file `log-tells` holds, or of none.
private let log = """
  #!/bin/sh
  state=${0%/*}
  echo "$*" >>"$state/log-asked"
  [ ! -e "$state/log-does" ] || . "$state/log-does"
  if [ -e "$state/log-tells" ]; then cat "$state/log-tells"; else echo '{"count":0,"finished":1}'; fi
  """

/// What `planted` has in it for a Mac whose log cannot be read, so that its reports alone tell of a crash.
private let withNoLog = ["log-does": "echo 'log: Cannot run while sandboxed' >&2; exit 64"]

private let bundlesInfo = """
  <?xml version="1.0" encoding="UTF-8"?>
  <plist version="1.0"><dict><key>CFBundleExecutable</key><string>KiteTests</string>
  <key>CFBundleIdentifier</key><string>kite.tests</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
  """

private let testsRan = "tests: 1 tests ran, as xcodebuild lists them"

private struct Ran {
  let end: End
  let text: String
  /// The folder of macOS's reports.
  let reports: String
  /// What pgrep was asked.
  let asked: String
  /// What log was asked.
  let logAsked: String
  /// How often the run's record was asked for the numbers of its tests' processes.
  let exports: Int
  /// What xcode-select was asked, once for each time that what Xcode holds was read.
  let xcodeAsked: String
  /// What the run's record holds, where a refusal names it.
  let record: String?
  /// Where the gate stopped, as it tells the program that started it.
  let stopped: String
  /// The times the run kept in its clone, as a gate keeps them by RunTimer; nil where it kept none, as where no step ran.
  let times: RunTimes?

  /// Whether `words` stand after the line that says how many tests ran.
  func says(_ words: String) -> Bool {
    guard let line = text.range(of: testsRan) else { return false }
    return text[line.upperBound...].contains(words)
  }
}

/// A repository of one "xcodebuild-test", and in it the folder `state` of the stand-ins, `programs` by their names, and of
/// the files `planted` for them.
private func inTheKitesRepository<Result>(
  programs: [String: String], planted: [String: String], and moreSteps: String = "",
  saying more: String = "",
  _ work: (_ folder: String, _ state: String) throws -> Result
) throws -> Result {
  try inRepository([
    "Tests/a.swift": "a", ".gitignore": "dd/\nstate/\n",
    "one-gate.json": """
    {"systems": ["macOS"], "parts": [{"part": "p", "steps": [{"step": "tests", "reads": ["Tests"], "xcodebuild-test": {
      "project": "Kite.xcodeproj", "scheme": "Kite", "destination": "platform=macOS", "derived-data": "dd"}\(more)}\(moreSteps)]}]}
    """,
  ]) { folder in
    let state = "\(folder)/state"
    try write(programs, in: state)
    for program in programs.keys { try makeExecutable("\(state)/\(program)") }
    try write(["Info.plist": bundlesInfo].merging(planted) { $1 }, in: state)
    return try work(folder, state)
  }
}

/// What each question after the tests is given: few seconds for the one whose stand-in never answers, and as many as no
/// machine needs for each that does.
private struct Seconds {
  var forTheRecord = secondsUntilATestGivesUp
  var forAnAnswer = secondsUntilATestGivesUp
  var forAReport = secondsUntilATestGivesUp
  var untilTheLog = 0
  /// The folder of the log's files in `state`, which is there itself.
  var filesOfTheLog = ""
}

/// Runs the "xcodebuild-test" on the stand-ins, its entry saying `more`, by a OneGate that takes itself for one in a sandbox
/// where `inASandbox` says so. A DEVELOPER_DIR that whoever starts the tests has set is not handed on, as the Xcode in use
/// would be that one then, with its own programs, and not the stand-in's; one that `more` sets for the step counts.
private func run(
  _ planted: [String: String], seconds: Seconds = Seconds(), and moreSteps: String = "",
  saying more: String = "", filter: String? = nil, inASandbox: Bool = false
) throws -> Ran {
  try inTheKitesRepository(
    programs: [
      "xcodebuild": xcodebuild, "xcrun": xcrun, "log": log, "pgrep": pgrep,
      "xcode-select": xcodeSelect,
    ],
    planted: [
      "asked": "", "xcode-asked": "", "log-asked": "", "exported": "", "reports/.keep": "",
      "Xcode/Platforms/.keep": "",
      "Xcode/Toolchains/.keep": "",
    ].merging(planted) {
      $1
    }, and: moreSteps,
    saying: more
  ) { folder, state in
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let (end, text) = try attemptInOneLog(
      [
        // by env, as no program is started with the variable by its starter's environment
        "env", "ONE_GATE_STOPPED=\(state)/stopped",
        try besideTheTests("interrupted-gate"), "steps-of-xcodebuild", "\(state)/reports",
        "\(seconds.forTheRecord)", "\(seconds.forAnAnswer)", "\(seconds.forAReport)",
        "\(seconds.untilTheLog)", "\(state)\(seconds.filesOfTheLog)", "501", "\(inASandbox)",
      ] + (filter.map { [$0] } ?? []), in: folder,
      environment: .ofThisProcess(
        adding: [
          // by which Foundation finds the home on macOS, and by no HOME
          "PATH": "\(state):\(path)", "HOME": "\(state)/home", "CFFIXED_USER_HOME": "\(state)/home",
        ], leavingOut: ["DEVELOPER_DIR"]), stoppingAfter: .seconds(secondsUntilATestGivesUp))
    let record = text.firstMatch(of: /\(the run's whole record: ([^)]+)\)/)?.output.1
    return Ran(
      end: end, text: text, reports: "\(state)/reports",
      asked: try String(contentsOfFile: "\(state)/asked", encoding: .utf8),
      logAsked: try String(contentsOfFile: "\(state)/log-asked", encoding: .utf8),
      exports: try String(contentsOfFile: "\(state)/exported", encoding: .utf8)
        .split(separator: "\n").count,
      xcodeAsked: try String(contentsOfFile: "\(state)/xcode-asked", encoding: .utf8),
      record: record.flatMap { try? String(contentsOfFile: "\($0)/record", encoding: .utf8) },
      stopped: (try? String(contentsOfFile: "\(state)/stopped", encoding: .utf8)) ?? "",
      times: try timesKept(in: folder))
  }
}

/// The times a run of the gate kept in the clone at `folder`, where `one-gate times` reads them: one line, the run's. Nil where no
/// file is there; one that is there and cannot be read is a failure of the test, not a run that kept none.
private func timesKept(in folder: String) throws -> RunTimes? {
  let file = "\(folder)/.git/gate-records/times"
  guard FileManager.default.fileExists(atPath: file) else { return nil }
  let decoder = JSONDecoder()
  decoder.dateDecodingStrategy = .iso8601
  let text = try String(contentsOfFile: file, encoding: .utf8)
  return try decoder.decode(
    RunTimes.self,
    from: Data(text.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
}

/// How many tests a step ran, the skipped among them, as RunTimes.Tests keeps them with the step's time. That type is read here,
/// not made: its memberwise initializer is OneGateSteps' own, and this target takes the module through OneGate alone.
private struct Count: Equatable {
  let ran: Int
  let skipped: Int
}

/// The build and the tests each make the clock of their part go on by a second or more, where a list takes what it takes.
@Test func aStepOfXcodesTestsSaysHowLongItsBuildItsListAndItsTestsTook() throws {
  let ran = try run(["build-does": "sleep 2.1", "run-does": "sleep 1.1"])
  #expect(ran.end == .exited(0), "\(ran.text)")
  let line = try #require(
    ran.text.firstMatch(
      of:
        /p: tests: built in ([0-9]+)s, its tests listed in [0-9]+s and run in ([0-9]+)s, with no wait for a turn/
    ), "\(ran.text)")
  #expect(try #require(Int(line.1)) >= 2)
  #expect(try #require(Int(line.2)) >= 1)
}

/// What the step ran is kept with its time after its last refusal, as each runner of tests keeps it: by what the record says ran
/// and was skipped where the step passed, and by nothing where the step was refused for a crash of what it built after every test
/// passed, or for a test that failed.
@Test func aStepOfXcodesTestsKeepsItsCountWithItsTimeAfterItsLastRefusal() throws {
  /// How many the step ran and skipped among them, as the run kept them with its time; nil where it kept no count.
  func counted(_ ran: Ran) -> Count? {
    ran.times?.steps.first { $0.name == "p/tests" }?.tests.map {
      Count(ran: $0.ran, skipped: $0.skipped)
    }
  }
  // two tests, one skipped for a reason of its own
  let skipped = try run([
    "lists-lands": "",
    "record.json": """
    {"testNodes": [{"name": "KiteTests", "nodeType": "Unit test bundle", "children": [
      {"name": "flies()", "nodeType": "Test Case", "nodeIdentifier": "flies()", "result": "Passed"},
      {"name": "lands()", "nodeType": "Test Case", "nodeIdentifier": "lands()", "result": "Skipped", "children": [
        {"name": "Test skipped: no wind", "nodeType": "Skip Message"}]}]}]}
    """,
    "xcresulttool-does": #"cat "$state/record.json"; exit"#,
  ])
  #expect(skipped.end == .exited(0), "\(skipped.text)")
  #expect(
    skipped.text.contains(
      "tests: 2 tests ran, as xcodebuild lists them, 1 of them skipped: KiteTests/lands() (the reason given: no wind)"
    ),
    "\(skipped.text)")
  #expect(counted(skipped) == Count(ran: 2, skipped: 1), "\(skipped.text)")
  // one test, none skipped
  let one = try run([:])
  #expect(one.end == .exited(0), "\(one.text)")
  #expect(counted(one) == Count(ran: 1, skipped: 0), "\(one.text)")
  // every test passed, and the step was refused for a crash of what it built: a step that passed alone keeps its count
  let crashed = try run(withNoLog.merging(["crashed": ofTheTests]) { $1 })
  #expect(crashed.end == .exited(1), "\(crashed.text)")
  #expect(crashed.text.contains(testsRan), "\(crashed.text)")
  #expect(counted(crashed) == nil, "\(crashed.text)")
  // a test failed before the count of what ran was kept
  let failed = try runOfTestsThatFail(["flies()": ["no wind"]], reports: [:])
  #expect(failed.end == .exited(1), "\(failed.text)")
  #expect(counted(failed) == nil, "\(failed.text)")
}

/// Its build is stopped at the bound, or its tests are: no test need have failed.
@Test(arguments: [("build-does", 1), ("run-does", 20)])
func aStepOfXcodesTestsStoppedAtItsBoundNamesTheKeyThatGivesItLonger(
  hangs: String, seconds: Int
) throws {
  let ran = try run([hangs: "sleep 900"], saying: #", "stops-after": \#(seconds)"#)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains("ended with its stop past its bound of \(seconds) s"), "\(ran.text)")
  #expect(ran.text.contains(", or give it longer (\"stops-after\")"), "\(ran.text)")
  #expect(!ran.text.contains("mend what the lines above say"), "\(ran.text)")
}

/// The run has the test picked alone, by its name in the list of the build, and passes though the other did not run.
@Test func aFilterHasXcodebuildRunTheTestsItPicksAlone() throws {
  let saysItsWords = #"echo "its words: $*""#
  let both = ["lists-lands": "", "run-does": "\(saysItsWords)\nexit 65"]
  let one = try run(
    ["lists-lands": "", "run-does": #"echo "$*" >"$state/reports/words""#], filter: "flies")
  #expect(one.end == .exited(0), "\(one.text)")
  #expect(one.text.contains(testsRan), "\(one.text)")
  let named = try run(both, filter: "flies")
  #expect(
    named.text.contains(
      /its words: .* -resultBundlePath [^ ]+ -only-testing:KiteTests\/flies\(\)\n/),
    "\(named.text)")
  let none = try run(both, filter: "dives")
  #expect(none.end == .exited(1), "\(none.text)")
  #expect(
    none.text.contains(
      "no test of p/tests has a name that holds \"dives\", of the 2 that xcodebuild built for it: "),
    "\(none.text)")
  #expect(!none.text.contains("its words: "), "\(none.text)")
}

/// Whether a report is being written says when their folder may be read, and nothing of the tests.
@Test(arguments: [
  ("exec sleep 900", 3, "it ended with its stop past its bound of 3 s: "),
  (
    "echo 'no such\nlist' >&2; exit 3", secondsUntilATestGivesUp,
    "it ended with exit status 3: no such list): "
  ),
])
func aQuestionForTheReportBeingWrittenThatHasNoAnswerFailsNoStep(
  does: String, seconds: Int, why: String
) throws {
  let ran = try run(
    withNoLog.merging(["pgrep-does": does]) { $1 }, seconds: Seconds(forAnAnswer: seconds))
  #expect(ran.end == .exited(0), "\(ran.text)")
  // the one that never answers may be ended before it has written what it was asked
  if seconds == secondsUntilATestGivesUp {
    #expect(ran.asked == "-U 501 -x ReportCrashService\n")
  } else {
    #expect(ran.says(" busy to tell, as its load over the last 5 minutes is "), "\(ran.text)")
  }
  #expect(
    ran.says(
      "tests: pgrep -U 501 -x ReportCrashService, asked whether macOS was still writing the report of a crash, gave no answer ("
        + why), "\(ran.text)")
  #expect(
    ran.says(
      "): whether a process of these tests crashed as it exited after the last report is not known, and the reports "
        + "that are there are read\n"), "\(ran.text)")
}

/// A report that is written as the tests run already may be of a crash before them, though it be of the same bundle, as where
/// two entries share a build: it says when its crash was. Nobody waits for it before the tests.
@Test func aReportThatComesLateOfACrashBeforeTheTestsIsNoneOfTheirs() throws {
  let before = "xctest-2025-12-24-140100.ips"
  let late = ofTheTests.replacing("2126-12-24", with: "2025-12-24")
  let passed =
    "tests: macOS's report of a crash before these tests began came since then, and is passed over: "
  let ran = try run([
    "late": late, "run-does": #"cp "$state/late" "$state/reports/\#(before)""#,
  ])
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.says("\(passed)\(ran.reports)/\(before)"), "\(ran.text)")
  #expect(ran.asked == "-U 501 -x ReportCrashService\n")
  let failed = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report(), before: late])
  #expect(failed.text.contains("\(passed)\(failed.reports)/\(before)"), "\(failed.text)")
  #expect(failed.text.contains(nothingIsToBeMended), "\(failed.text)")
}

/// So may an old report be dated anew as the tests run already: the log tells of the crash it was for, and when that was.
@Test func anOldReportThatIsDatedAnewLateForACrashBeforeTheTestsRefusesNoRun() throws {
  let touch = "TZ=UTC-8 touch -t"
  let dated = [
    "reports/\(old)": ofTheTests,
    "build-does": #"\#(touch) 202501010000 "$state/reports/\#(old)""#,
    "run-does": #"\#(touch) 202512241401.02 "$state/reports/\#(old)""#,
  ]
  let crashed = tells(411).mapValues { $0.replacing("2126-12-24", with: "2025-12-24") }
  let ran = try run(dated.merging(crashed) { $1 })
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.says("and tells of 0\n"), "\(ran.text)")
  #expect(try run(dated).end == .exited(1))
  // it accounts for no date long after it, which macOS gave for another
  let later = dated.merging([
    "run-does": #"\#(touch) 202512241421 "$state/reports/\#(old)""#
  ]) { $1 }
  let refused = try run(later.merging(crashed) { $1 })
  #expect(refused.end == .exited(1), "\(refused.text)")
  #expect(refused.says("as it dated an old one anew, which names KiteTests: "), "\(refused.text)")
}

@Test func aReportStillBeingWrittenIsToldAndFailsNoStep() throws {
  let ran = try run(
    withNoLog.merging(["pgrep-does": "exit 0"]) { $1 }, seconds: Seconds(forAReport: 1))
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.says("tests: macOS was still writing the report of a crash after 1 s: "), "\(ran.text)")
}

/// The reports that are there are read all the same, and one of these tests fails the step.
@Test func aCrashIsToldThoughWhetherAReportIsBeingWrittenIsNotKnown() throws {
  let ran = try run(
    withNoLog.merging(["pgrep-does": "exit 3", "crashed": ofTheTests]) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says("every test passed, but what this run built crashed since they began: "),
    "\(ran.text)")
  #expect(
    ran.says(
      "report of it: xctest (\(ran.reports)/\(first)); a process that held tests crashed as it exited, so mend what runs then "
        + "(what atexit was given, a thread that still runs); "),
    "\(ran.text)")
}

private let toolsIdentifier = "649f55ba-16b5-3abc-9f64-824187ce892f"

/// A tool that the tests start holds none of them, and no test need tell that it crashed. Of one that is read in part
/// alone a report may name a UUID that is not known, and it is told by its name.
@Test(arguments: [program(toolsIdentifier), programCutShort])
func aCrashOfAToolThisRunBuiltIsToldThoughEveryTestPassed(built: String) throws {
  let ran = try run([
    "build-does": "\(built) >dd/Build/Products/kite-tool",
    "crashed": report(of: "kite-tool", toolsIdentifier, process: "kite-tool"),
  ])
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says("every test passed, but what this run built crashed since they began: "),
    "\(ran.text)")
  #expect(ran.says("kite-tool (\(ran.reports)/\(first))"), "\(ran.text)")
  #expect(!ran.says("(what atexit was given, "), "\(ran.text)")
  #expect(
    ran.says(
      "; where a test means the crash, have it come in an exit test of Swift Testing (#expect(processExitsWith: .failure)), "
        + "whose report macOS writes elsewhere, and in a target that swift test runs where the gate runs in a sandbox too, as "
        + "xcodebuild runs no exit test in one; or have the program end with a status, where it is a tool of its own"
    ),
    "\(ran.text)")
}

/// What tells a report to be of these tests or not is missing, in the tests' build or in the report itself: it may be of
/// them, and the step says so.
@Test(arguments: [
  (
    ["crashed": ofTheTests, "build-does": "rm dd/Build/Products/KiteTests.xctest/KiteTests"],
    "/KiteTests.xctest holds no program, by which a report is told to be of these tests or not\n"
  ),
  (
    ["crashed": ofTheTests, "build-does": "echo >dd/Build/Products/KiteTests.xctest/KiteTests"],
    "/KiteTests.xctest/KiteTests names no UUID, or none for one of the processors it is for, by which a report is told to be of these tests or not\n"
  ),
  (
    [
      "crashed": ofTheTests,
      "build-does": "\(programCutShort) >dd/Build/Products/KiteTests.xctest/KiteTests",
    ],
    "/KiteTests.xctest/KiteTests names no UUID, or none for one of the processors it is for, by which a report is told to be of these tests or not\n"
  ),
  (
    // beside another whose program has one
    ["crashed": ofTheTests, "build-does": buildsMoreTests(program(nil))],
    "/MoreTests.xctest/KiteTests names no UUID, or none for one of the processors it is for, by which a report is told to be of these tests or not\n"
  ),
  (
    ["run-does": #"mkdir "$state/reports/\#(first)""#],
    "/reports/\(first) cannot be read: "
  ),
  (["crashed": "{}"], "/reports/\(first) cannot be read: it holds one line, "),
  (
    // whole but for its length
    [
      "crashed": report(),
      "run-does":
        #"head -c 4194304 /dev/zero | tr '\0' ' ' >>"$state/reports/\#(first)""#,
    ],
    "/reports/\(first) cannot be read: it holds more than 4194304 bytes, and no more of one is read"
  ),
])
func aReportThatMayBeOfTheseTestsFailsTheStep(planted: [String: String], why: String) throws {
  let ran = try run(planted)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says(
      "every test passed, but a process that held them may have crashed as it exited: macOS wrote reports of crashes since "
        + "they began, or dated old ones anew, and "), "\(ran.text)")
  #expect(ran.says(why), "\(ran.text)")
  #expect(
    ran.says("and where none is, run it again: \(ran.reports)/\(first)"), "\(ran.text)")
  #expect(ran.record == "what each test came to\n", "\(ran.text)")
}

/// Nothing else says what each test came to, so the step fails, and its record is there for who reads it later.
@Test(arguments: [
  ("exec sleep 900", 3), ("echo 'it is locked' >&2; exit 64", secondsUntilATestGivesUp),
  ("echo '{'; exit 0", secondsUntilATestGivesUp),
])
func aRecordThatCannotBeReadFailsTheStepAndIsKept(does: String, seconds: Int) throws {
  let ran = try run(["xcresulttool-does": does], seconds: Seconds(forTheRecord: seconds))
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains(
      "xcodebuild ended with exit status 0, and its record, which alone says what each test came to, could not be read by "
        + "xcrun xcresulttool: "), "\(ran.text)")
  #expect(!ran.text.contains(testsRan), "\(ran.text)")
  #expect(ran.record == "what each test came to\n", "\(ran.text)")
}

/// A report as macOS writes one, of a process named xctest that ran the tests of `program` and crashed in `symbol`, on the
/// second of its threads. `folder` is the one of the program, as macOS writes it. `library` is the UUID of XCTestCore,
/// where the process had loaded a copy of it that stood in its own app, and `inASimulator` where it ran in one of iOS and
/// had loaded libraries of that one's runtime, each of a UUID that no Xcode holds.
private func report(
  of program: String = "OtherTests", _ identifier: String = "0f0ee4b2-1b5e-3b1d-9c1a-0a53e1d6d0c5",
  in symbol: String = "steps(on:)", process: String = "xctest", at second: String = "01.6116",
  from folder: String = "/Users/USER/*", library: String? = nil, inASimulator: Bool = false
) -> String {
  let ofTheRuntime = ["dyld_sim", "libMainThreadChecker.dylib", "UIKitCore", "Foundation"]
    .enumerated().map { number, name in
      #"{"name":"\#(name)","path":"/Volumes/VOLUME/*/\#(name)","uuid":"5c3b1f0\#(number)-6a55-3d0e-9a53-1a3c6b7d2e4f"},"#
    }
  return """
    {"app_name":"\(process)","bug_type":"309","name":"\(process)"}
    {
      "captureTime" : "2126-12-24 14:01:\(second) +0800",
      "procName" : "\(process)",
      "faultingThread" : 1,
      "threads" : [{"id":1,"frames":[{"imageOffset":3104,"symbol":"waits(for:)","imageIndex":2}]},
        {"id":2,"triggered":true,"frames":[{"imageOffset":8,"imageIndex":2},{"imageOffset":4,"symbol":"\(symbol)","imageIndex":1}]}],
      "usedImages" : [
        {"name":"\(process)","path":"/Applications/Xcode.app/*/\(process)","uuid":"4781697b-5ab5-3cae-8b8b-06d6a7da2d07"},
        {"name":"\(program)","path":"\(folder)/\(program)","uuid":"\(identifier)"},\(library.map {
        #"{"name":"XCTestCore","path":"/Users/USER/*/XCTestCore","uuid":"\#($0)"},"#
      } ?? "")\(inASimulator ? ofTheRuntime.joined() : "")
        {"name":"libsystem_c.dylib","path":"/usr/lib/system/libsystem_c.dylib","uuid":"7b6dca0c-d1b5-3bf8-8782-aa82e1aae770"}]
    }
    """
}

/// What XCTest fails a test by for a crash in `symbol`.
private func crash(in symbol: String = "steps(on:)") -> String {
  "Critical process xctest crashed in \(symbol)"
}

/// Runs the tests, of which each named in `failures` fails by the texts it is given and the others pass, while macOS writes
/// `reports`, each a file by its name.
private func runOfTestsThatFail(
  _ failures: [String: [String]], reports: [String: String], adding more: [String: String] = [:],
  seconds: Seconds = Seconds(), and moreSteps: String = "", inASandbox: Bool = false
) throws -> Ran {
  let cases = ["flies()", "lands()"].map { test in
    let texts = (failures[test] ?? []).map { #"{"name": "\#($0)", "nodeType": "Failure Message"}"# }
    let result = texts.isEmpty ? "Passed" : "Failed"
    return
      #"{"name": "\#(test)", "nodeType": "Test Case", "nodeIdentifier": "\#(test)", "result": "\#(result)", "children": [\#(texts.joined(separator: ", "))]}"#
  }
  let written = Dictionary(uniqueKeysWithValues: reports.map { ("written/\($0.key)", $0.value) })
  return try run(
    [
      "lists-lands": "",
      "record.json":
        #"{"testNodes": [{"name": "KiteTests", "nodeType": "UI test bundle", "children": [\#(cases.joined(separator: ", "))]}]}"#,
      "xcresulttool-does": #"cat "$state/record.json"; exit"#, "written/.keep": "",
      "run-does":
        #"cp "$state/written/"* "$state/reports/" 2>&-; echo "** TEST EXECUTE FAILED **"; exit 65"#,
    ].merging(written) { $1 }.merging(more) { $1 }, seconds: seconds, and: moreSteps,
    inASandbox: inASandbox)
}

/// Before how the run ended, and whether it passed or failed; a run whose record is not read says that it tells none.
@Test func theWarningsOfTheTestsAreToldFromTheRecordOfAStepOfXcodes() throws {
  let test = "test://com.apple.xcode/Heron/HeronTests/two()"
  let planted = [
    "details.json": XcodesRecordOfWarnings.twoOfHeron,
    "record.json": """
    {"testNodes": [{"name": "KiteTests", "nodeType": "Unit test bundle", "children": [{"name": "flies()",
      "nodeType": "Test Case", "nodeIdentifier": "flies()", "nodeIdentifierURL": "\(test)", "result": "Passed",
      "children": [{"name": "Multiple Runtime Warnings", "nodeType": "Runtime Warning"}]}]}]}
    """,
    "xcresulttool-does": """
    case "$4 $6" in
      tests*) cat "$state/record.json" ;;
      "test-details \(test)") cat "$state/details.json" ;;
      *) echo "asked for $*" >&2; exit 64 ;;
    esac
    exit
    """,
  ]
  let told = """
    p: tests: the run's record holds 2 warnings of its tests (any that Xcode itself gave as they ran is among them, as the record does not tell them apart)
    p: tests: warning: KiteTests/flies() at Heron.swift:8: the first of two
    p: tests: warning: KiteTests/flies() at Heron.swift:9: the second of two

    """
  let passed = try run(planted)
  #expect(passed.end == .exited(0), "\(passed.text)")
  #expect(passed.text.contains(told), "\(passed.text)")
  let failed = try run(planted.merging(["run-does": "exit 65"]) { $1 })
  #expect(failed.end == .exited(1), "\(failed.text)")
  #expect(failed.text.contains(told), "\(failed.text)")

  let none = try run([:])
  #expect(
    none.text.contains("p: tests: the run's record holds no warning of its tests\n"), "\(none.text)"
  )
  let notRead = try run(["xcresulttool-does": "echo 'it is locked' >&2; exit 64"])
  #expect(
    notRead.text.contains(
      "p: tests: whether its tests recorded warnings is not told, as the run's record was not read: it is locked "
    ),
    "\(notRead.text)")
}

/// Of tests in worker processes xcodebuild prints how each ended alone, and the bundle alone has the words.
@Test func whatFailedATestIsToldFromTheRecordWhereXcodebuildPrintedNoWordOfIt() throws {
  let failures = ["flies()": ["Expectation failed: 1 + 1 == 3"], "lands()": ["no wind"]]
  let ran = try runOfTestsThatFail(failures, reports: [:])
  #expect(ran.end == .exited(1), "\(ran.text)")
  let told = """
    the tests below failed for what the run's record says, as xcodebuild printed no word of it:
    ✘ Test KiteTests/flies() recorded an issue: Expectation failed: 1 + 1 == 3
    ✘ Test KiteTests/lands() recorded an issue: no wind
    xcodebuild ended with exit status 65: mend what the lines above say
    """
  #expect(ran.text.contains(told), "\(ran.text)")
  let printed = try runOfTestsThatFail(
    failures, reports: [:],
    adding: [
      "run-does": """
      echo "✘ Test flies() recorded an issue at a.swift:6:24: Expectation failed: 1 + 1 == 3"
      echo "a.swift:9: error: -[KiteTests lands] : no wind"
      echo "** TEST EXECUTE FAILED **"
      exit 65
      """
    ])
  #expect(printed.end == .exited(1), "\(printed.text)")
  #expect(printed.text.contains("error: -[KiteTests lands] : no wind"), "\(printed.text)")
  #expect(!printed.text.contains("the run's record says"), "\(printed.text)")
}

/// The test is right wherever the gate runs in no sandbox, and else its host is an app's, so the words differ.
@Test(arguments: [
  (true, "OneGate itself runs in one here, "), (false, "OneGate runs in none, so the tests' host "),
])
func anExitTestThatXcodeRunsInNoSandboxIsToldAsThatByTheStep(
  isInASandbox: Bool, whose: String
) throws {
  let notRun =
    #"A system failure occurred: Error Domain=com.apple.XCTestErrorDomain Code=109 \"Exit tests are not supported\""#
  let never =
    #"Expectation failed: expected exit status \".failure\", but \".exitCode(EXIT_SUCCESS)\" was reported instead"#
  let alone = try runOfTestsThatFail(
    ["flies()": [notRun, never]], reports: [:], inASandbox: isInASandbox)
  #expect(alone.end == .exited(1), "\(alone.text)")
  #expect(
    alone.text.contains(
      "xcodebuild ended with exit status 65: KiteTests/flies() failed as xcodebuild runs no exit test "
    ),
    "\(alone.text)")
  #expect(alone.text.contains(whose), "\(alone.text)")
  let beside = try runOfTestsThatFail(
    ["flies()": [notRun, never], "lands()": ["no wind"]], reports: [:], inASandbox: isInASandbox)
  #expect(
    beside.text.contains(
      "xcodebuild ended with exit status 65: mend what the lines above say; KiteTests/flies() failed as "
    ), "\(beside.text)")
}

private let first = "xctest-2126-12-24-140101.ips"
private let second = "xctest-2126-12-24-140101.123.ips"
private let nothingIsToBeMended =
  "nothing in this repository is to be mended for it, run it again"

/// Which run stopped so is told to the program that started it too, by which an unattended one notes no failure of the
/// commit, and nothing that is told there names the report or the program.
@Test(arguments: [
  (["flies()": [crash()]], [first: report()], ["OtherTests (/REPORTS/\(first))"]),
  (
    ["flies()": [crash()], "lands()": [crash(in: "parse(_:)")]],
    [first: report(), second: report(of: "MoreTests", in: "parse(_:)")],
    ["OtherTests (/REPORTS/\(first))", "MoreTests (/REPORTS/\(second))"]
  ),
])
func aUITestThatFailedForTheCrashOfAnotherRepositorysTestsAsksForNoMend(
  failures: [String: [String]], reports: [String: String], whose: [String]
) throws {
  let ran = try runOfTestsThatFail(failures, reports: reports)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains("xcodebuild ended with exit status 65, as "), "\(ran.text)")
  #expect(
    ran.text.contains(", which this run did not build: \(nothingIsToBeMended)"), "\(ran.text)")
  #expect(!ran.text.contains("mend what the lines above say"), "\(ran.text)")
  for test in failures.keys { #expect(ran.text.contains("KiteTests/\(test)"), "\(ran.text)") }
  for one in whose {
    #expect(ran.text.contains(one.replacing("/REPORTS", with: ran.reports)), "\(ran.text)")
  }
  #expect(ran.stopped.contains(#""isOfAnothersCrash":true"#), "\(ran.stopped)")
  #expect(!ran.stopped.contains("xctest"), "\(ran.stopped)")
  #expect(!ran.stopped.contains("OtherTests"), "\(ran.stopped)")
}

/// A plan that runs a failed test again passes by the next try, and xcodebuild ends with 0 then.
@Test func aTestThatFailedATryForAnothersCrashAndPassedAnotherIsToldSoToo() throws {
  let record = """
    {"testNodes": [{"name": "KiteTests", "nodeType": "UI test bundle", "children": [
      {"name": "flies()", "nodeType": "Test Case", "nodeIdentifier": "flies()", "result": "Passed", "children": [
        {"name": "First Run", "nodeType": "Repetition", "result": "Failed", "children": [
          {"name": "\(crash())", "nodeType": "Failure Message"}]},
        {"name": "Retry 1", "nodeType": "Repetition", "result": "Passed"}]}]}]}
    """
  func ran(_ text: String) throws -> Ran {
    try run([
      "record.json": text, "xcresulttool-does": #"cat "$state/record.json"; exit"#,
      "written.ips": report(), "run-does": #"cp "$state/written.ips" "$state/reports/\#(first)""#,
    ])
  }
  let forTheCrash = try ran(record)
  #expect(forTheCrash.end == .exited(1), "\(forTheCrash.text)")
  #expect(forTheCrash.text.contains(nothingIsToBeMended), "\(forTheCrash.text)")
  #expect(forTheCrash.stopped.contains(#""isOfAnothersCrash":true"#), "\(forTheCrash.stopped)")
  let forItself = try ran(record.replacing(crash(), with: "Kite.swift:3: XCTAssertTrue failed"))
  #expect(forItself.end == .exited(1), "\(forItself.text)")
  #expect(!forItself.text.contains(nothingIsToBeMended), "\(forItself.text)")
}

/// The app under test, a tool of the tests and what either loads are this repository's, though a report of theirs names no
/// bundle of tests. What Xcode copies into the apps that run or host tests is not, by the UUID it has in the Xcode in use:
/// the program of the app that runs UI tests, under the target's name, and the libraries of tests. A crash with no more
/// loaded than these may be of this run's own app before it loaded its tests, and it is not known whose it was.
@Test(arguments: [
  ("Kite.app/Kite.debug.dylib", "Kite.debug.dylib", "Kite", nil, false),
  ("Kite.app/Kite.debug.dylib", "Kite.debug.dylib", "Kite", nil, true),
  ("Tools/kite-tool", "kite-tool", "xctest", nil, false),
  ("Kite.framework/Versions/A/Kite", "Kite", "Swallow", nil, false),
  (
    "MoreTests-Runner.app/Contents/MacOS/MoreTests-Runner", "MoreTests-Runner", "xctest", nil,
    false
  ),
  (
    "MoreTests-Runner.app/Contents/MacOS/MoreTests-Runner", "Runner", "xctest",
    "Platforms/MacOSX.platform/Developer/Library/Xcode/Agents/XCTRunner.app/Contents/MacOS/XCTRunner",
    false
  ),
  (
    "KiteTests-Runner.app/Contents/Frameworks/XCTestCore.framework/Versions/A/XCTestCore",
    "XCTestCore", "xctest",
    "Platforms/MacOSX.platform/Developer/Library/PrivateFrameworks/XCTestCore.framework/Versions/A/XCTestCore",
    false
  ),
  (
    // before the bundle of the tests is loaded, and the simulator's own libraries are
    "KiteTests-Runner.app/Frameworks/XCTestCore.framework/XCTestCore", "XCTestCore",
    "KiteTests-Runner",
    "Platforms/iPhoneSimulator.platform/Developer/Library/PrivateFrameworks/XCTestCore.framework/XCTestCore",
    true
  ),
  (
    "Kite.app/Contents/Frameworks/libXCTestSwiftSupport.dylib", "libXCTestSwiftSupport.dylib",
    "xctest",
    "Platforms/MacOSX.platform/Developer/usr/lib/libXCTestSwiftSupport.dylib", false
  ),
  (
    // into each bundle that is built with the address sanitizer
    "KiteTests.xctest/Frameworks/libclang_rt.asan_osx_dynamic.dylib",
    "libclang_rt.asan_osx_dynamic.dylib",
    "xctest",
    "Toolchains/XcodeDefault.xctoolchain/usr/lib/clang/21/lib/darwin/libclang_rt.asan_osx_dynamic.dylib",
    false
  ),
])
func aCrashInWhatThisRunBuiltIsNotToldAsAnothers(
  file: String, image: String, process: String, inXcode: String?, inASimulator: Bool
) throws {
  let id = toolsIdentifier
  let isOwn = inXcode == nil
  let builds = """
    for file in "dd/Build/Products/\(file)" \(inXcode.map { #""$state/Xcode/\#($0)""# } ?? ""); do
      mkdir -p "$(dirname "$file")"
      \(program(id)) >"$file"
    done
    mkdir -p dd/Build/Products/MoreTests-Runner.app/Contents/PlugIns/MoreTests.xctest
    cp -R dd/Build/Products/KiteTests.xctest/* dd/Build/Products/MoreTests-Runner.app/Contents/PlugIns/MoreTests.xctest
    """
  let ran = try runOfTestsThatFail(
    ["flies()": ["Critical process \(process) crashed in steps(on:)"]],
    reports: [
      "\(process)-2126-12-24-140101.ips": report(
        of: image, id, process: process, inASimulator: inASimulator)
    ],
    adding: ["build-does": builds])
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains("it was a crash of what this run built") == isOwn, "\(ran.text)")
  #expect(ran.text.contains("it is not known whose crash it was") == !isOwn, "\(ran.text)")
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
}

/// What Xcode copied into the app of another repository's tests, and what the simulator they ran in has of its own, takes
/// nothing from what tells that they are another's, and is not named as theirs.
@Test(arguments: [false, true])
func aCrashOfAnothersTestsIsToldByTheirsAloneThoughTheyLoadedACopyOfXcodesLibrary(
  inASimulator: Bool
) throws {
  let library =
    "$state/Xcode/Platforms/MacOSX.platform/Developer/Library/PrivateFrameworks/XCTestCore"
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]],
    reports: [first: report(library: toolsIdentifier, inASimulator: inASimulator)],
    adding: [
      "build-does": """
      mkdir -p "$(dirname "\(library)")"
      \(program(toolsIdentifier)) >"\(library)"
      """
    ])
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains(
      ": it held OtherTests (\(ran.reports)/\(first)), which this run did not build: \(nothingIsToBeMended)"
    ),
    "\(ran.text)")
}

/// A sound run is refused for no crash of another's that had loaded what Xcode copies into each build, of the Xcode that the
/// step's DEVELOPER_DIR names; and where nothing tells what that holds, the refusal says so.
@Test(arguments: ["Other", "Lost"])
func anothersCrashRefusesNoSoundRunForWhatXcodePutIntoBoth(xcode: String) throws {
  let library = "XCTestCore.framework/Versions/A/XCTestCore"
  let ran = try run(
    [
      "crashed": report(of: "XCTestCore", toolsIdentifier),
      "build-does": """
      mkdir -p state/Other/Toolchains
      for folder in dd/Build/Products/KiteTests-Runner.app/Contents/Frameworks \
        state/Other/Platforms/iPhoneSimulator.platform/Developer/Library/PrivateFrameworks; do
        mkdir -p "$folder/$(dirname \(library))"
        \(program(toolsIdentifier)) >"$folder/\(library)"
      done
      """,
    ], saying: #", "environment": {"DEVELOPER_DIR": "state/\#(xcode)"}"#)
  #expect(ran.end == .exited(xcode == "Other" ? 0 : 1), "\(ran.text)")
  #expect(
    ran.says("Xcode copied there is not known: ") == (xcode == "Lost"), "\(ran.text)")
}

/// Each crash on the Mac leaves a report, and one may be read half written. It is said, and judged no further, but where
/// macOS named it for a process of the tests or for a program of the build.
@Test(arguments: [
  ("Swallow", true), ("xctest", false), ("kite-tool", false), ("Swallow-xctest", true),
])
func aReportThatCannotBeReadRefusesNoRunWhereItIsNamedForAnotherProgram(
  process: String, passes: Bool
)
  throws
{
  let name = "\(process)-2126-12-24-140102.ips"
  let builds = ["build-does": "\(program(toolsIdentifier)) >dd/Build/Products/kite-tool"]
  let passed = try run(
    builds.merging(["run-does": #"echo '{"bug_type": "309"}' >"$state/reports/\#(name)""#]) { $1 })
  #expect(passed.end == .exited(passes ? 0 : 1), "\(passed.text)")
  #expect(passed.says("/\(name) cannot be read: "), "\(passed.text)")
  let saysSo =
    "tests: macOS wrote a report of a crash since these tests began that is passed over, as it is named for no process "
    + "of theirs and no program of the build: "
  #expect(passed.says(saysSo) == passes, "\(passed.text)")
  let failed = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report(), name: ""], adding: builds)
  #expect(failed.text.contains(nothingIsToBeMended) == passes, "\(failed.text)")
  #expect(failed.text.contains(saysSo) == passes, "\(failed.text)")
  #expect(failed.text.contains("/\(name) cannot be read: "), "\(failed.text)")
}

/// A step that rests on it did not run for that crash alone, and one that failed itself is the commit's to mend.
@Test(arguments: [
  (#""needs": ["tests"], "run": ["true"]"#, "after not run, as tests failed", true),
  (#""tested-by": ["tests"], "run": ["true"]"#, "after not run, as tests failed", true),
  (#""run": ["false"]"#, "after failed after ", false),
])
func aStepAfterOneThatFailedForAnothersCrash(does: String, said: String, isOfAnothersCrash: Bool)
  throws
{
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report()],
    and: #", {"step": "after", "always-runs": true, "fix": "f", \#(does)}"#)
  #expect(ran.text.contains(said), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":\#(isOfAnothersCrash)"#), "\(ran.stopped)")
}

/// Whatever else may be, the step fails as it did, and what is known of the crash is said beside it.
@Test(
  arguments: [
    (
      "the run's own", ["flies()": [crash()]], [first: report(of: "KiteTests", ownIdentifier)],
      ["it was a crash of what this run built, to be mended by the stack in macOS's report: "]
    ),
    (
      "both", ["flies()": [crash()]],
      [first: report(), second: report(of: "KiteTests", ownIdentifier, in: "waits()")],
      [
        "it was a crash of what this run built, to be mended by the stack in macOS's report: /REPORTS/\(second)"
      ]
    ),
    (
      "no report", ["flies()": [crash()]], [:],
      [
        "it is not known whose crash it was",
        "macOS wrote none of a process named xctest since the run began",
      ]
    ),
    (
      "a report whose symbol is another", ["flies()": [crash()]], [first: report(in: "parse(_:)")],
      [
        "it is not known whose crash it was", "in steps(on:) that failed KiteTests/flies()",
        "began: /REPORTS/\(first)",
      ]
    ),
    (
      "a symbol of a thread that did not crash", ["flies()": [crash(in: "waits(for:)")]],
      [first: report()],
      ["it is not known whose crash it was", "began: /REPORTS/\(first)"]
    ),
    (
      "a report of a process of another name", ["flies()": [crash()]],
      ["Kite-2126-12-24-140101.ips": report(process: "Kite")],
      [
        "it is not known whose crash it was",
        "macOS wrote none of a process named xctest since the run began",
      ]
    ),
    (
      "another's, and the run's own in a process of another name", ["flies()": [crash()]],
      [
        first: report(),
        "Kite-2126-12-24-140101.ips": report(of: "KiteTests", ownIdentifier, process: "Kite"),
      ],
      [
        "it was a crash of what this run built, to be mended by the stack in macOS's report: "
          + "/REPORTS/Kite-2126-12-24-140101.ips"
      ]
    ),
    (
      "a report that names no program of tests", ["flies()": [crash()]],
      [first: report(of: "xctest")],
      ["it is not known whose crash it was", "began: /REPORTS/\(first)"]
    ),
    (
      "two failed tests and one report", ["flies()": [crash()], "lands()": [crash()]],
      [first: report()],
      [
        "it is not known whose crash it was", "that failed KiteTests/lands()",
        "began: /REPORTS/\(first)",
      ]
    ),
    (
      "a report that is cut short", ["flies()": [crash()]], [first: "{}"],
      [
        "it is not known whose crash it was", "\(first) cannot be read: ",
        "began: /REPORTS/\(first)",
      ]
    ),
    (
      "an assertion of another test",
      ["flies()": [crash()], "lands()": ["Kite.swift:3: XCTAssertTrue failed"]],
      [first: report()],
      [
        "mend what the lines above say; beside that, KiteTests/flies() failed as xctest crashed",
        "OtherTests (/REPORTS/\(first))",
      ]
    ),
    (
      "an assertion of the same test",
      ["flies()": [crash(), "Kite.swift:3: XCTAssertTrue failed"]],
      [first: report()],
      ["mend what the lines above say; beside that, KiteTests/flies() failed as xctest crashed"]
    ),
  ] as [(String, [String: [String]], [String: String], [String])])
func aUITestThatFailedForACrashThatMayBeItsOwnOrBesideAnotherFailureStaysAFailureOfTheStep(
  what: String, failures: [String: [String]], reports: [String: String], said: [String]
) throws {
  let ran = try runOfTestsThatFail(failures, reports: reports)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains("xcodebuild ended with exit status 65: mend what the lines above say; "),
    "\(ran.text)")
  for words in said {
    #expect(ran.text.contains(words.replacing("/REPORTS", with: ran.reports)), "\(ran.text)")
  }
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":false"#), "\(ran.stopped)")
}

/// A record of flies(), failed for a crash of another's, and of what else is given.
private func record(beside others: String, inFlies tries: String? = nil) -> String {
  let ofTheCrash = #"{"name": "\#(crash())", "nodeType": "Failure Message"}"#
  return """
    {"testNodes": [{"name": "KiteTests", "nodeType": "UI test bundle", "result": "Failed", "children": [
      {"name": "flies()", "nodeType": "Test Case", "nodeIdentifier": "flies()", "result": "Failed", "children": [
        \(tries.map { "\($0), " } ?? "")\(ofTheCrash)]}, \(others)]}]}
    """
}

private let landsPassed =
  #"{"name": "lands()", "nodeType": "Test Case", "nodeIdentifier": "lands()", "result": "Passed"}"#

/// What fails beside such a crash with no text of an assertion is to be mended all the same, and is named.
@Test(arguments: [
  (
    "echo '** TEST EXECUTE FAILED **'; exit 3", record(beside: landsPassed), "exit status 3",
    "the run ended with exit status 3, and xcodebuild ends with 65 where tests fail: "
  ),
  (
    "exit 65",
    record(
      beside: landsPassed + #", {"name": "Swallow", "nodeType": "Test Suite", "result": "Failed"}"#),
    "exit status 65",
    "the Test Suite Swallow failed, and the run's record says nothing of why"
  ),
  (
    "exit 65",
    record(
      beside: landsPassed,
      inFlies: #"{"name": "First Run", "nodeType": "Repetition", "result": "Failed"}"#),
    "exit status 65",
    "KiteTests/flies(): the Repetition First Run failed, and the run's record says nothing of why"
  ),
  (
    "exit 65",
    record(
      beside: """
        {"name": "lands()", "nodeType": "Test Case", "nodeIdentifier": "lands()", "result": "Skipped", "children": [
          {"name": "Dutch", "nodeType": "Test Plan Configuration", "result": "Failed", "children": [
            {"name": "Kite.swift:3: XCTAssertTrue failed", "nodeType": "Failure Message"}]},
          {"name": "Danish", "nodeType": "Test Plan Configuration", "result": "Skipped"}]}
        """), "exit status 65", "KiteTests/lands(): Kite.swift:3: XCTAssertTrue failed"
  ),
  (
    "exit 65", record(beside: #"{"name": "Kites", "nodeType": "Test Suite"}"#), "exit status 65",
    "KiteTests/lands()\nxcodebuild built the tests above and ran none of them: "
  ),
  (
    "echo 'Restarting after unexpected exit, crash, or test timeout'; exit 65",
    record(beside: landsPassed), "exit status 65",
    "xcodebuild started the tests' process again after it crashed or stood still"
  ),
])
func whatFailedBesideAnothersCrashIsNamedAndStaysAFailureOfTheStep(
  ends: String, record: String, end: String, names: String
) throws {
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report()],
    adding: [
      "record.json": record, "run-does": #"cp "$state/written/"* "$state/reports/"; "# + ends,
    ])
  #expect(
    ran.text.contains(
      "xcodebuild ended with \(end): mend what the lines above say; beside that, KiteTests/flies() failed as xctest crashed "
    ), "\(ran.text)")
  #expect(
    ran.text.contains("\nwhat failed for another reason than that crash:\n\(names)"), "\(ran.text)")
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":false"#), "\(ran.stopped)")
}

/// A report may be missing then, one of this run's own tests among them.
@Test(arguments: [
  (
    withNoLog.merging(["pgrep-does": "exit 0"]) { $1 },
    "macOS was still writing the report of a crash after 1 s"
  ),
  (
    withNoLog.merging(["pgrep-does": "exit 3"]) { $1 },
    "asked whether macOS was still writing the report of a crash, gave no answer"
  ),
  (
    ["build-does": buildsMoreTests(program(nil))],
    "/MoreTests.xctest/KiteTests names no UUID, or none for one of the processors it is for, by which a report is told to be of these tests or not"
  ),
  (
    // the one of a crash of the tests found no room, and one of before was dated anew for it
    kept(24, of: "xctest").merging([
      "reports/\(old)": report(of: "KiteTests"),
      "run-does":
        #"touch "$state/reports/\#(old)"; cp "$state/written/"* "$state/reports/"; exit 65"#,
    ]) { $1 },
    "as macOS may have written no report of it, as it dated an old one anew, which names KiteTests: "
  ),
  (
    // of the app that hosts these tests, beside the crash that failed them
    kept(24, of: "Kite").merging([
      "build-does": buildsAnApp, "reports/\(oldOfTheApp)": report(of: "KiteTests", process: "Kite"),
      "run-does":
        #"touch "$state/reports/\#(oldOfTheApp)"; cp "$state/written/"* "$state/reports/"; exit 65"#,
    ]) { $1 },
    "as macOS may have written no report of it, as it dated an old one anew, which names Kite, KiteTests: "
  ),
])
func aCrashOfWhichAReportMayBeMissingIsNotToldAsAnothers(more: [String: String], why: String) throws
{
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report()], adding: more,
    seconds: Seconds(forAReport: 1))
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains("it is not known whose crash it was, as "), "\(ran.text)")
  #expect(ran.text.contains(why), "\(ran.text)")
  #expect(ran.text.contains("those written since the run began: "), "\(ran.text)")
  // where the folder is full
  #expect(ran.text.contains(hasRoomOnce) == (more.count >= 25), "\(ran.text)")
  #expect(!ran.text.contains("rm "), "\(ran.text)")
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":false"#), "\(ran.stopped)")
}

/// What a build does that puts the tests in an app that hosts them.
private let buildsAnApp = """
  mkdir -p dd/Build/Products/Kite.app/PlugIns
  mv dd/Build/Products/KiteTests.xctest dd/Build/Products/Kite.app/PlugIns
  sed s/KiteTests/Kite/ "$state/Info.plist" >dd/Build/Products/Kite.app/Info.plist
  \(program("15782d52-688c-3bad-9c36-8ac6c6fbbfe5")) >dd/Build/Products/Kite.app/Kite
  """

/// What is said of a folder that holds as many reports of one name as macOS keeps.
private let hasRoomOnce =
  "it has room for more once some are deleted and the Mac was started anew after that"

/// `count` reports of crashes of before the run, by their names.
private func kept(_ count: Int, of process: String) -> [String: String] {
  Dictionary(
    uniqueKeysWithValues: (100_000..<100_000 + count).map {
      ("reports/\(process)-2025-12-24-\($0).ips", report(process: process))
    })
}

/// macOS keeps a number of reports of one name, and has no room for one more: where its log cannot be read the step passes,
/// as that tells of no crash, and says that it would have seen none.
@Test(arguments: [("xctest", [:]), ("Kite", ["build-does": buildsAnApp])])
func aFolderWithNoRoomForTheReportOfACrashIsSaidBesideThePass(
  process: String, planted: [String: String]
) throws {
  let full = try run(planted.merging(kept(25, of: process)) { $1 }.merging(withNoLog) { $1 })
  #expect(full.end == .exited(0), "\(full.text)")
  #expect(
    full.says(
      "tests: whether a process of these tests crashed as it exited is not known, as its report may not have been written: "
        + "\(full.reports) holds 25 reports of crashes of \(process), and macOS keeps 25 of one name: \(hasRoomOnce)"
    ),
    "\(full.text)")
  #expect(!full.text.contains("rm "), "\(full.text)")
  for others in [
    kept(24, of: process).merging(withNoLog) { $1 },
    kept(25, of: "Swallow").merging(withNoLog) { $1 },
    // the log tells that there was no such crash
    kept(25, of: process),
  ] {
    let ran = try run(planted.merging(others) { $1 })
    #expect(ran.end == .exited(0), "\(ran.text)")
    #expect(!ran.says("is not known"), "\(ran.text)")
  }
}

/// Each failure has a report of its own there, though the folder has no room for one more, which is said beside it.
@Test func aCrashOfAnotherRepositorysTestsIsToldThoughTheFolderIsFull() throws {
  let fills = { (planted: [String: String]) in
    kept(24, of: "xctest").merging(withNoLog) { $1 }.merging(planted) { $1 }
  }
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report()], adding: fills([:]))
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains(nothingIsToBeMended), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":true"#), "\(ran.stopped)")
  #expect(
    ran.text.contains(
      "tests: whether another process crashed as these tests ran may not have been reported: \(ran.reports) holds 25 "
    ),
    "\(ran.text)")
  // the one of a second failure found no room
  let missing = try runOfTestsThatFail(
    ["flies()": [crash()], "lands()": [crash()]], reports: [first: report()], adding: fills([:]))
  #expect(!missing.text.contains(nothingIsToBeMended), "\(missing.text)")
  #expect(
    missing.text.contains("; \(missing.reports) holds 25 reports of crashes of xctest"),
    "\(missing.text)")
}

private let old = "xctest-2025-12-24-140101.ips"
private let oldOfTheApp = "Kite-2025-12-24-140101.ips"

/// For a crash that macOS has no room for it may date an old report of the same crash anew. That is no report of a crash
/// of now, and it tells that there was one: of these tests where it names their program, by its name, as another build of
/// it has another UUID, or names none. It does so with fewer reports there than it keeps too, as it counts those deleted.
@Test(arguments: [
  (report(of: "KiteTests"), "names KiteTests"),
  (report(of: "KiteTests", ownIdentifier), "names KiteTests"),
  (report(of: "xctest"), "names no program"), ("", "tells nothing, as "),
])
func aReportOfBeforeThatMacOSDatedAnewTellsOfACrashWithNone(dated: String, why: String) throws {
  let anew = ["run-does": #"touch "$state/reports/\#(old)""#, "reports/\(old)": dated]
  for others in [0, 24] {
    let ran = try run(anew.merging(kept(others, of: "xctest")) { $1 })
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      ran.says(
        "every test passed, but a process that held them may have crashed as it exited: since they began macOS had a crash of "
          + "a process named xctest, and it may have written no report of it, as it dated an old one anew, "
          + "which \(why)"), "\(ran.text)")
    #expect(
      ran.says(
        "the old report may have the stack of that crash: mend it where it is of these tests, and run it again where it is not"
      ), "\(ran.text)")
    #expect(ran.text.contains(hasRoomOnce) == (others == 24), "\(ran.text)")
    #expect(!ran.text.contains("rm "), "\(ran.text)")
  }
}

/// A report that the run's time brought fills the folder as one of before does, and the app that hosts the tests is theirs
/// though its old report names a library of another place alone.
@Test(arguments: [
  (
    kept(23, of: "xctest").merging([
      "reports/\(old)": report(of: "KiteTests"), "crashed": report(),
      "run-does":
        #"touch "$state/reports/\#(old)""#,
    ]) { $1 }, "xctest", "names KiteTests"
  ),
  (
    kept(24, of: "Kite").merging([
      "build-does": buildsAnApp,
      "reports/\(oldOfTheApp)": report(of: "libkites.dylib", process: "Kite"),
      "run-does": #"touch "$state/reports/\#(oldOfTheApp)""#,
    ]) { $1 }, "Kite", "names Kite"
  ),
])
func aReportDatedAnewIsOfTheseTestsToo(planted: [String: String], process: String, why: String)
  throws
{
  let ran = try run(planted)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says(
      "since they began macOS had a crash of a process named \(process), and it may have written no report of it, as it "
        + "dated an old one anew, which \(why): "), "\(ran.text)")
}

/// The run's record of a run of `bundle`'s tests by the process `number` on `device`, as `xcresulttool export diagnostics`
/// writes it; nil for one that names no process.
private func ran(
  _ bundle: String = "KiteTests", in number: Int32?, on device: String = "My Mac", by run: Int = 1
) -> [String: String] {
  [
    "diagnostics/0_Test/\(bundle)-409EFDAB-6CEB-4B2E-8C4D-0A1B2C3D4E5F-Configuration-Test Scheme Action-Iteration-\(run)/scheduling.log":
      "2126-12-24 06:00:59 +0000: 1 test to run\n"
      + (number.map {
        "2126-12-24 06:01:00 +0000: Worker <XCTHTestRunner: 0x7b4fa3c000, PID: \($0), device: \(device) (4100)> finished bootstrapping\n"
      } ?? "")
  ]
}
private let ranIn411 = ran(in: 411)

/// Dates the old report of xctest anew as macOS does for the crash that `tells` tells of, soon after it.
private let datesTheOldOneAnew =
  #"TZ=UTC-8 touch -t 212612241401.02 "$state/reports/\#(old)""#

/// macOS's log, telling of a crash of the process `number` of `process` for whose report there was no room.
private func tells(
  _ number: Int32, of process: String = "xctest", at second: String = "01.100000"
) -> [String: String] {
  [
    "log-tells": answerOfTheLog(
      linesOfTheLog(ofACrashOf: process, number, writtenBy: 420, at: second))
  ]
}

private let noRoomSaysTheLog =
  "and macOS saved no report of it (client log create type 309 result FAILED: Log limit exceeded)"

/// macOS saves no report past those it keeps of one name, and may date none anew: its log alone tells of the crash then, and
/// that it was of these tests by the number of the process, which the run's record names.
@Test(arguments: [("xctest", [:]), ("Kite", ["build-does": buildsAnApp])])
func aCrashOfTheTestsWithNoReportIsToldByMacOSsLog(process: String, planted: [String: String])
  throws
{
  let ran = try run(
    planted.merging(ranIn411) { $1 }.merging(tells(411, of: process)) { $1 }
      .merging(kept(25, of: process)) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says(
      "every test passed, but a process that held them crashed as it exited: macOS's log tells of a crash of \(process), "
        + "process 411, at 2126-12-24T06:01:01Z, \(noRoomSaysTheLog), and these tests ran in process 411 (the run's record "
        + "was asked for the numbers of its tests' processes in "), "\(ran.text)")
  #expect(ran.says("mend what runs then (what atexit was given, "), "\(ran.text)")
  #expect(ran.says(hasRoomOnce), "\(ran.text)")
  #expect(!ran.text.contains("cannot be read"), "\(ran.text)")
  #expect(ran.exports == 1)
  #expect(
    ran.logAsked.wholeMatch(
      of: /show --start @\d+ --style ndjson --predicate process == "ReportCrashService"\n/) != nil,
    "\(ran.logAsked)")
}

/// The report of before that macOS dated anew for it has its stack.
@Test func aCrashOfTheTestsThatTheLogTellsOfIsToldWithTheOldReportThatMacOSDatedAnew() throws {
  let ran = try run(
    ranIn411.merging(tells(411)) { $1 }.merging([
      "reports/\(old)": report(of: "KiteTests"), "run-does": datesTheOldOneAnew,
    ]) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.says("a process that held them crashed as it exited: "), "\(ran.text)")
  #expect(
    ran.says(
      "macOS dated an old report anew since, which may have the stack of that crash: \(ran.reports)/\(old)"
    ),
    "\(ran.text)")
}

/// Every repository's tests run in processes named xctest: the number tells them apart.
@Test(arguments: [
  [:], ["reports/\(old)": report(), "run-does": datesTheOldOneAnew],
])
func aCrashWithNoReportOfAProcessThatRanNoneOfTheseTestsIsPassedOverAndSaid(
  planted: [String: String]
) throws {
  let ran = try run(ranIn411.merging(tells(412)) { $1 }.merging(planted) { $1 })
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.says(
      "tests: macOS's log tells of a crash of xctest, process 412, at 2126-12-24T06:01:01Z, \(noRoomSaysTheLog): it is "
        + "passed over as none of theirs, as these tests ran in process 411 ("), "\(ran.text)")
}

private let datedOfOthers = [
  "reports/\(old)": report(), "run-does": datesTheOldOneAnew,
]
private let datedOfTheTests = [
  "reports/\(old)": report(of: "KiteTests"), "run-does": datesTheOldOneAnew,
]

/// A crash is another's only where the run's record names each process that ran its tests, which it is known to do on the Mac
/// itself alone. One that is not known is refused, though each old report that macOS dated anew is of others, as macOS
/// dates one anew to make room for another crash too.
@Test(arguments: [
  (tells(411), "names no process of the tests of KiteTests"),
  (ran("MoreTests", in: 411), "names no process of the tests of KiteTests"),
  (
    ran(in: 411).merging(ran(in: nil, by: 2)) { $1 },
    "Iteration-2/scheduling.log names no process of the tests"
  ),
  (ran(in: 411, on: "iPhone 17"), "names a process that is not said to have run on this Mac: "),
  (datedOfOthers, "names no process of the tests of KiteTests"),
  (
    // of a whole record, and an old report that names what this run built
    ranIn411.merging(datedOfTheTests) { $1 },
    "macOS dated an old report anew, which names KiteTests: "
  ),
])
func aCrashWithNoReportOfWhichItIsNotKnownWhoseItWasFailsTheStep(
  planted: [String: String], why: String
) throws {
  let ran = try run(tells(412).merging(planted) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  for words in [
    "a process that held them may have crashed as it exited: macOS's log tells of a crash of xctest, process 41",
    ", and whose it was is not known, as ", why, "\nrun it again, ",
  ] {
    #expect(ran.says(words), "\(words) in \(ran.text)")
  }
  #expect(
    ran.says("which may have the stack of that crash: \(ran.reports)/\(old)")
      == (planted["reports/\(old)"] != nil), "\(ran.text)")
}

/// The same crash with a report fails the step too. The app that hosts the tests may run beside them, and a tool of
/// theirs is none of the processes that the record names.
@Test(arguments: [
  ("Kite", buildsAnApp, "a process that held them may have crashed as it exited: "),
  (
    "kite-tool", "\(program(toolsIdentifier)) >dd/Build/Products/kite-tool",
    "a program that this run built may have crashed since they began: "
  ),
])
func aCrashWithNoReportOfAProgramThisRunBuiltFailsTheStep(
  process: String, builds: String, said: String
) throws {
  let ran = try run(
    ranIn411.merging(tells(412, of: process)) { $1 }.merging(["build-does": builds]) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.says("\(said)macOS's log tells of a crash of \(process), process 412, "), "\(ran.text)")
  #expect(
    ran.says(
      "as these tests ran in process 411, and this run built a program named \(process) too"),
    "\(ran.text)")
}

/// No crash without a report is passed over in silence, though it be of none of these programs, or of a moment before.
@Test func eachCrashWithNoReportThatIsPassedOverIsNamed() throws {
  let before = linesOfTheLog(ofACrashOf: "xctest", 409, writtenBy: 419).map {
    $0.replacing("2126-12-24", with: "2025-12-24")
  }
  let ran = try run(
    ranIn411.merging([
      "log-tells": answerOfTheLog(
        before + linesOfTheLog(ofACrashOf: "Swallow", 412, writtenBy: 420)
          + linesOfTheLog(ofACrashOf: "Swallow", 413, writtenBy: 421))
    ]) { $1 })
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.says(
      "tests: macOS's log tells of crashes with no report that are passed over, as none was of a process named as these tests' "
        + "are or as a program that this run built: Swallow (412, 413)\n"), "\(ran.text)")
  #expect(
    ran.says(
      "tests: macOS's log tells of crashes with no report that are passed over, as they were before these tests began: xctest "
        + "(409)\n"), "\(ran.text)")
  #expect(ran.exports == 0)
}

/// An old report that macOS dated anew may be of a crash that the log does not tell of: one that it tells of accounts for
/// it only where it came before that date and has no report of its own, and for one alone.
@Test(arguments: [
  // of another repository's, 30 s before these tests, that has its report
  linesOfTheLog(
    ofACrashOf: "xctest", 409, writtenBy: 419, at: "00.100000",
    result: "success: /Users/kim/Library/Logs/DiagnosticReports/\(first)"),
  // after the old one was dated
  linesOfTheLog(ofACrashOf: "xctest", 412, writtenBy: 420, at: "03.100000"),
])
func anOldReportDatedAnewThatNoCrashOfTheLogAccountsForFailsTheStep(lines: [String]) throws {
  let planted = ranIn411.merging(datedOfTheTests) { $1 }.merging([
    "log-tells": answerOfTheLog(lines), "crashed": report(),
  ]) { $1 }
  let passed = try run(planted)
  #expect(passed.end == .exited(1), "\(passed.text)")
  #expect(
    passed.says(
      "may have written no report of it, as it dated an old one anew, which names KiteTests: "),
    "\(passed.text)")
  let failed = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report()],
    adding: planted.merging([
      "run-does": datesTheOldOneAnew + #"; cp "$state/written/"* "$state/reports/"; exit 65"#
    ]) { $1 })
  #expect(!failed.text.contains(nothingIsToBeMended), "\(failed.text)")
}

@Test func oneCrashAccountsForOneOldReportDatedAnewAlone() throws {
  let another = "xctest-2025-12-24-140102.ips"
  let ran = try run(
    ranIn411.merging(tells(412)) { $1 }.merging([
      "reports/\(old)": report(), "reports/\(another)": report(of: "KiteTests"),
      "run-does":
        #"\#(datesTheOldOneAnew); TZ=UTC-8 touch -t 212612241401.03 "$state/reports/\#(another)""#,
    ]) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.says("as it dated an old one anew, which names KiteTests: "), "\(ran.text)")
}

/// The record is exported for a crash of a process of the tests' name that has no report alone, as that takes time and room
/// on the disk; the crash of an exit test is by root's ReportCrashService, and one that has its report is told by that.
@Test(arguments: [
  ([:], true), (tells(411, of: "Swallow"), true),
  (
    [
      "log-tells": answerOfTheLog(
        linesOfTheLog(
          ofACrashOf: "xctest", 411, writtenBy: 420, of: 0,
          result: "success: /Library/Logs/DiagnosticReports/xctest-2126-12-24-140101.ips"))
    ], true
  ),
  (
    [
      "log-tells": answerOfTheLog(
        linesOfTheLog(
          ofACrashOf: "xctest", 411, writtenBy: 420,
          result: "success: /Users/kim/Library/Logs/DiagnosticReports/\(first)")),
      "crashed": report(),
    ], true
  ),
  (
    [
      "log-tells": answerOfTheLog(
        linesOfTheLog(
          ofACrashOf: "xctest", 411, writtenBy: 420,
          result: "success: /Users/kim/Library/Logs/DiagnosticReports/\(first)")),
      "crashed": ofTheTests,
    ], false
  ),
])
func theRunsRecordIsNotAskedForNumbersWhereNoCrashOfTheTestsNameLacksItsReport(
  planted: [String: String], passes: Bool
) throws {
  let ran = try run(ranIn411.merging(planted) { $1 })
  #expect(ran.end == .exited(passes ? 0 : 1), "\(ran.text)")
  #expect(ran.says("what this run built crashed since they began: ") == !passes, "\(ran.text)")
  #expect(ran.exports == 0)
  #expect(
    ran.says("tests: macOS's log was read for the crashes of this user's processes since "),
    "\(ran.text)")
}

/// macOS saved it, and somebody took it away before it was read, or macOS put it in its folder Retired.
@Test func aCrashWhoseReportIsGoneIsToldByTheLog() throws {
  let ran = try run(
    ranIn411.merging([
      "log-tells": answerOfTheLog(
        linesOfTheLog(
          ofACrashOf: "xctest", 411, writtenBy: 420,
          result: "success: /Users/kim/Library/Logs/DiagnosticReports/\(first)"))
    ]) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.says("and the report that macOS saved of it is gone (client log "), "\(ran.text)")
}

/// The step says so once, and the reports alone decide, as one of these tests does here beside a run that passes. The
/// folder of the log's files is macOS's for its administrators alone.
@Test(arguments: [
  (
    withNoLog, Seconds(),
    #"process == "ReportCrashService" ended with exit status 64"#
  ),
  (["log-does": "exec sleep 900"], Seconds(forAnAnswer: 3), "past its bound of 3 s"),
  (
    ["log-does": "exec sleep 900"], Seconds(forAnAnswer: 3),
    " busy to tell, as its load over the last 5 minutes is "
  ),
  (
    ["log-does": "head -c 200000 /dev/zero | tr '\\0' a; exit"], Seconds(),
    "holds a line of more than 65536 bytes"
  ),
  (["log-does": "exit 0"], Seconds(), "it ended before the line by which log show says that it is"),
  (
    [:], Seconds(filesOfTheLog: "/none"),
    "which macOS lets its administrators alone read, and which a sandbox may hide"
  ),
])
private func whereMacOSsLogCannotBeReadItsReportsAloneDecide(
  planted: [String: String], seconds: Seconds, why: String
) throws {
  for (crashed, end) in [([:], 0), (["crashed": ofTheTests], 1)] as [([String: String], Int32)] {
    let ran = try run(planted.merging(crashed) { $1 }, seconds: seconds)
    #expect(ran.end == .exited(end), "\(ran.text)")
    #expect(ran.says(why), "\(ran.text)")
    #expect(
      ran.text.split(
        separator:
          "macOS's log cannot be read for the crashes since these tests began, so its reports alone"
      )
      .count == 2, "\(ran.text)")
    #expect(ran.asked == "-U 501 -x ReportCrashService\n", "\(ran.text)")
  }
}

/// A ReportCrashService that runs may have written no line yet, on a busy Mac later than the second that is waited for.
@Test func macOSsLogIsAskedOnceNoReporterOfTheUsersRunsAnyMore() throws {
  let ran = try run(
    ranIn411.merging(tells(411)) { $1 }.merging([
      // runs as it is asked for the first time, and has told the log of its crash by the second
      "pgrep-does": #"[ -e "$state/ran" ] || { touch "$state/ran"; exit 0; }; touch "$state/told""#,
      "log-does": #"[ -e "$state/told" ] || { echo '{"count":0,"finished":1}'; exit; }"#,
    ]) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.says("a process that held them crashed as it exited: "), "\(ran.text)")
  #expect(
    ran.asked == "-U 501 -x ReportCrashService\n-U 501 -x ReportCrashService\n", "\(ran.asked)")
  for (does, why) in [
    ("exit 0", "macOS was still writing the report of a crash after 1 s: "),
    ("exit 3", "asked whether macOS was still writing the report of a crash, gave no answer ("),
  ] {
    let notKnown = try run(["pgrep-does": does], seconds: Seconds(forAReport: 1))
    #expect(notKnown.end == .exited(0), "\(notKnown.text)")
    #expect(notKnown.says(why), "\(notKnown.text)")
  }
}

/// The log tells of a crash first, and what came of its report once macOS has written that.
@Test func macOSsLogIsAskedAgainWhileAReportIsBeingWritten() throws {
  let lines = linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420)
  let begun = ["begun": answerOfTheLog([lines[0]])]
  let done = try run(
    ranIn411.merging(tells(411)) { $1 }.merging(begun) { $1 }.merging([
      "log-does": #"[ "$(wc -l <"$state/log-asked")" -gt 1 ] || { cat "$state/begun"; exit; }"#
    ]) { $1 })
  #expect(done.end == .exited(1), "\(done.text)")
  #expect(done.says("a process that held them crashed as it exited: "), "\(done.text)")
  let never = ["log-does": #"cat "$state/begun"; exit"#].merging(begun) { $1 }
  // by its number, as the log has its name in the last line alone
  let another = try run(never.merging(ran(in: 412)) { $1 }, seconds: Seconds(forAReport: 1))
  #expect(another.end == .exited(0), "\(another.text)")
  #expect(
    another.says(
      "tests: macOS was still writing the report of a crash after 1 s, by its log of process 411: whether a process of "
    ), "\(another.text)")
  let own = try run(never.merging(ranIn411) { $1 }, seconds: Seconds(forAReport: 1))
  #expect(own.end == .exited(1), "\(own.text)")
  #expect(
    own.says(
      "a process that held them crashed as it exited: macOS's log tells that the report of process 411 was begun, and not "
        + "that it was done, and these tests ran in process 411 ("), "\(own.text)")
}

/// What is left out of the log's answer is said.
@Test func theCrashesThatAnotherUsersReporterTellsOfAreCounted() throws {
  let ran = try run(
    ranIn411.merging([
      "log-tells": answerOfTheLog(
        linesOfTheLog(ofACrashOf: "xctest", 411, writtenBy: 420, of: 0)
          + linesOfTheLog(ofACrashOf: "xctest", 412, writtenBy: 421, of: 0))
    ]) { $1 })
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.says(
      "and tells of 0; the lines of 2 more are left out, as another user's ReportCrashService wrote them, as root's does those "
        + "of an exit test that crashes as it is to\n"), "\(ran.text)")
}

/// The answer is the entry point's to read, as the gate asks for it: 60 MB, of which no line tells of a crash but the last. It
/// is held to what the same program takes for that last line alone, as the program itself takes another size on each system.
@Test func macOSsLogIsReadInLittleMemoryHoweverLongItsAnswerIs() throws {
  func held(readingBefore planted: [String: String]) throws -> Int {
    let ran = try inTheKitesRepository(
      programs: ["log": log, "pgrep": pgrep],
      planted: ["asked": "", "log-asked": "", "reports/.keep": ""].merging(planted) { $1 }
        .merging(tells(411)) { $1 }
    ) { folder, state in
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      return try answer(
        [
          try besideTheTests("interrupted-gate"), "crashes-in-the-log", "0", "\(state)/reports",
          "600", "600", "600", "0", state, "501", "false",
        ], in: folder, environment: .ofThisProcess(adding: ["PATH": "\(state):\(path)"]))
    }
    return try #require(
      ran.wholeMatch(of: /411 xctest no report\nheld at most (\d+)\n?/)
        .flatMap { Int($0.output.1) }, "\(ran)")
  }
  let short = try held(readingBefore: [:])
  let long = try held(readingBefore: [
    "line":
      #"{"eventMessage":"\#(String(repeating: "a", count: 60_000))","processID":7,"userID":501}"#
      + "\n",
    "log-does": #"""
    n=0; while [ $n -lt 10 ]; do cat "$state/line"; n=$((n + 1)); done >"$state/lines"
    n=0; while [ $n -lt 100 ]; do cat "$state/lines"; n=$((n + 1)); done
    """#,
  ])
  #expect(
    long - short < 10 << 20, "\(long) bytes, of an answer of 60 MB, and \(short) of one line's")
}

/// Exit status 78 rests on a report alone: nobody has seen what the record of a run of UI tests names, so the log tells of a
/// crash with no report and never whose it was, and what it tells is said beside the failure.
@Test(arguments: [
  ([:], ranIn411.merging(tells(412)) { $1 }), ([:], ranIn411.merging(tells(411)) { $1 }),
  // a report of the process and the function that names no program tells of nobody's crash
  ([first: report(of: "xctest")], ranIn411.merging(tells(412)) { $1 }),
  // beside the crash of another's that failed the test
  ([first: report()], ranIn411.merging(tells(412)) { $1 }),
  (
    // the app under test, beside it
    [first: report()],
    ranIn411.merging(tells(412, of: "Kite")) { $1 }.merging(["build-does": buildsAnApp]) { $1 }
  ),
])
func aUITestThatFailedForACrashIsNoOthersToMendWhereTheLogTellsOfOneWithNoReport(
  reports: [String: String], planted: [String: String]
) throws {
  let ran = try runOfTestsThatFail(["flies()": [crash()]], reports: reports, adding: planted)
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains("xcodebuild ended with exit status 65: mend what the lines above say; "),
    "\(ran.text)")
  #expect(
    ran.text.contains("it is not known whose crash it was, as macOS's log tells of a crash of "),
    "\(ran.text)")
  #expect(ran.text.contains(noRoomSaysTheLog), "\(ran.text)")
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
  #expect(ran.stopped.contains(#""isOfAnothersCrash":false"#), "\(ran.stopped)")
  #expect(ran.exports == 0)
}

/// xcodebuild waits for its turn at the Mac's screen, and another repository's tests may crash the while. Its report is none
/// of what failed a test later, whose own report found no room.
@Test(arguments: [
  (
    "00.5999", "",
    "; those that tell of no crash since the tests began, at 2126-12-24T06:01:00Z: /REPORTS/\(first)"
  ),
  ("00.6001", "", nil),
  (
    "soon", "",
    "; those that tell of no crash since the tests began, at 2126-12-24T06:01:00Z: /REPORTS/\(first)"
  ),
  (
    "01.6116", "echo '{}'; exit",
    "as it is not known when the tests began, and a crash before that failed none of them: "
  ),
])
func aCrashOfBeforeTheTestsBeganFailedNoneOfThem(second: String, began: String, notKnown: String?)
  throws
{
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report(at: second)],
    adding: kept(24, of: "xctest").merging(["began": began]) { $1 })
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains(nothingIsToBeMended) == (notKnown == nil), "\(ran.text)")
  if let notKnown {
    #expect(ran.text.contains("it is not known whose crash it was, as "), "\(ran.text)")
    #expect(ran.text.contains(notKnown.replacing("/REPORTS", with: ran.reports)), "\(ran.text)")
  }
}

/// What Xcode holds is some ten thousand files, read to tell its own from what was built.
@Test func whatXcodeHoldsIsReadOnceAStepAndOnlyWhereAReportAsksForIt() throws {
  // one report written since, and one dated anew
  let both = kept(24, of: "xctest").merging([
    "reports/\(old)": report(),
    "run-does":
      #"touch "$state/reports/\#(old)"; cp "$state/written/"* "$state/reports/"; [ ! -e "$state/fails" ] || exit 65"#,
  ]) { $1 }
  let passed = try run(both.merging(["written/\(first)": report()]) { $1 })
  #expect(passed.end == .exited(0), "\(passed.text)")
  let failed = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report()], adding: both.merging(["fails": ""]) { $1 })
  #expect(failed.text.contains(nothingIsToBeMended), "\(failed.text)")
  for ran in [passed, failed] { #expect(ran.xcodeAsked == "-p\n", "\(ran.text)") }
  let withNone = try run([:])
  #expect(withNone.end == .exited(0), "\(withNone.text)")
  let failedWithNone = try runOfTestsThatFail(["flies()": [crash()]], reports: [:])
  for ran in [withNone, failedWithNone] { #expect(ran.xcodeAsked == "", "\(ran.text)") }
}

/// The price of leaving out what a simulator has of its own, whose folders a report names no otherwise.
@Test func aCrashOfTestsOnAnotherVolumeIsToldAsNotKnown() throws {
  let ran = try runOfTestsThatFail(
    ["flies()": [crash()]], reports: [first: report(from: "/Volumes/VOLUME/*")])
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains("it is not known whose crash it was"), "\(ran.text)")
  #expect(!ran.text.contains(nothingIsToBeMended), "\(ran.text)")
}

/// The crash it was dated anew for is the same, and so another repository's as the old one is, on another volume too.
@Test(arguments: ["/Users/USER/*", "/Volumes/VOLUME/*"])
func aReportOfAnotherRepositorysCrashDatedAnewRefusesNoStep(folder: String) throws {
  let ran = try run(
    kept(24, of: "xctest").merging([
      "reports/\(old)": report(from: folder), "run-does": #"touch "$state/reports/"*"#,
    ]) { $1 })
  #expect(ran.end == .exited(0), "\(ran.text)")
}

#if os(macOS)
  /// The folder macOS writes the reports of the user's crashes in, in the home the system holds of the user, whatever HOME
  /// and CFFIXED_USER_HOME say.
  private func folderOfReports() throws -> String {
    guard let user = unsafe getpwuid(getuid()) else {
      throw Refused(
        "the system holds no user of the number \(getuid()), whose home has the reports")
    }
    return unsafe "\(String(cString: user.pointee.pw_dir))/Library/Logs/DiagnosticReports"
  }

  /// Whether the system answers that this process may not read `folder`, as in a sandbox that hides it: false for one that
  /// is not there and for every other fault, which the test is to fail by.
  private func mayNotRead(_ folder: String) -> Bool {
    do {
      _ = try FileManager.default.contentsOfDirectory(atPath: folder)
      return false
    } catch {
      return (error as? CocoaError)?.code == .fileReadNoPermission
    }
  }

  /// Whether this process may delete no file of `folder`, which is there, as in a sandbox that shows it alone.
  private func mayNotWrite(_ folder: String) -> Bool {
    let files = FileManager.default
    return files.fileExists(atPath: folder) && !files.isWritableFile(atPath: folder)
  }

  /// The reports in `folder` of crashes of processes named `crasher`.
  private func reportsThere(of crasher: String, in folder: String) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder)
      .filter { $0.hasPrefix("\(crasher)-") && $0.hasSuffix(".ips") }.map { "\(folder)/\($0)" }
  }

  /// The crash, its report, what macOS's log tells of it and the bundle are the system's, and the program is one-gate itself, which looks in the user's
  /// own folder of reports where no CFFIXED_USER_HOME names another home. The stand-in of xcodebuild ends once the report
  /// is there, so what one-gate does while macOS still writes one is not held here. Where the report could not be seen or
  /// not be deleted nothing is crashed, as it would stay.
  ///
  /// What crashes is a copy of interrupted-gate under a name of this run's own. macOS keeps some 25 reports of one name and
  /// goes on counting those that were deleted, so one name for every run had no room left in the end. The name is no other
  /// project's either: a crash of a process named xctest fails whatever UI test runs on the Mac at that time.
  @Test(
    .disabled(
      if: try mayNotRead(folderOfReports()),
      """
      this process may not read ~\(NSUserName())/Library/Logs/DiagnosticReports, where macOS writes the reports of \
      crashes, as in a sandbox that hides it: a run outside a sandbox runs this test
      """),
    .disabled(
      if: try mayNotWrite(folderOfReports()),
      """
      this process may read ~\(NSUserName())/Library/Logs/DiagnosticReports, where macOS writes the reports of crashes, \
      and delete none there, as in a sandbox that shows it alone, so the report this test makes would stay: a run outside \
      a sandbox runs this test
      """))
  func aRunWhoseProcessCrashesAsItExitsIsRefusedByMacOSsReportOfIt() throws {
    let xcrunOfTheSystem = try programOnPath("xcrun")
    let contents = "dd/Build/Products/Debug/KiteTests.xctest/Contents"
    let bundle = "\(contents)/MacOS/KiteTests"
    let folderOfReports = try folderOfReports()
    let began = Date()
    let crasher = "kite-\(UUID().uuidString.prefix(8).lowercased())"
    try inTheKitesRepository(
      programs: ["xcodebuild": xcodebuild, "xcrun": xcrun],
      planted: [
        // of bytes no other run's has, and so of a UUID of its own
        "kite.c": "const char kite[] = \"\(UUID().uuidString)\";\n",
        // laid out as Xcode builds one for macOS, in place of the flat one, as one for iOS is
        "build-does": """
        rm -r dd/Build/Products/KiteTests.xctest
        mkdir -p \(contents)/MacOS
        cp "$state/Info.plist" \(contents)
        "\(xcrunOfTheSystem)" clang -bundle -o \(bundle) "$state/kite.c" || exit 9
        "\(xcrunOfTheSystem)" dwarfdump --uuid \(bundle) | cut -d ' ' -f 2 | tr A-F a-f >"$state/uuid"
        [ -s "$state/uuid" ] || { echo "dwarfdump named no UUID of \(bundle)"; exit 9; }
        """,
        // macOS begins the report some 0.1 s after the process has ended, by when a real xcodebuild still writes its
        // record: this one waits for the report, for some 30 s where none comes
        "run-does": """
        cp "\(try besideTheTests("interrupted-gate"))" "$state/\(crasher)" || exit 9
        "$state/\(crasher)" crashes-as-it-exits "$PWD/\(bundle)" &
        echo $! >"$state/number"
        wait $!
        ended=$?
        [ $ended = \(128 + SIGABRT) ] || { echo "\(crasher) ended with $ended, and not by SIGABRT"; exit 9; }
        reports="\(folderOfReports)"
        looks=0
        until grep -qsF -f "$state/uuid" "$reports/\(crasher)-"*.ips || [ $looks -ge 600 ]; do
          looks=$((looks + 1))
          sleep 0.05
        done
        """,
      ]
    ) { folder, state in
      let path = try #require(ProcessInfo.processInfo.environment["PATH"])
      let crashed = try attemptInOneLog(
        [try besideTheTests("one-gate"), "test", "p"], in: folder,
        environment: .ofThisProcess(
          adding: ["PATH": "\(state):\(path)"], leavingOut: ["CFFIXED_USER_HOME"]))
      #expect(crashed.end == .exited(1), "\(crashed.log)")
      #expect(
        crashed.log.contains(
          "every test passed, but what this run built crashed since they began: "),
        "\(crashed.log)")
      let printed = try String(contentsOfFile: "\(state)/uuid", encoding: .utf8)
      let uuid = try #require(printed.wholeMatch(of: /([0-9a-f-]{36})\n/), "\(printed)")
      let all = try reportsThere(of: crasher, in: folderOfReports)
      // what one-gate asks of macOS's log, asked again as this test may see all of the answer
      let told = try answer([
        try besideTheTests("interrupted-gate"), "crashes-in-the-log",
        "\(Int(began.timeIntervalSince1970))",
      ])
      let reports = all.filter {
        // one of another run of this test may be removed meanwhile
        guard let text = FileManager.default.contents(atPath: $0) else { return false }
        return String(decoding: text, as: UTF8.self).lowercased().contains(uuid.output.1)
      }
      for report in reports { try FileManager.default.removeItem(atPath: report) }
      #expect(
        reports.count == 1,
        """
        one report in \(folderOfReports) was to name \(uuid.output.1), the UUID of the bundle, and these do: \(reports). \
        Those there of a process named \(crasher): \(all). Where there is none, macOS's log says what became of it: log show \
        --last 30m --predicate 'process == "ReportCrashService" AND eventMessage CONTAINS "result"'. A process that asked \
        for no report has it in /Library/Logs/DiagnosticReports
        """)
      #expect(
        crashed.log.contains(
          "report of it: \(crasher) (\(reports.joined(separator: ", "))); a process that held tests crashed as it exited"
        ),
        "\(crashed.log)")
      // and macOS's log, asked by the gate's own words, tells of it by its number and names that report
      #expect(
        !crashed.log.contains("macOS's log cannot be read"), "\(crashed.log)")
      let number = try String(contentsOfFile: "\(state)/number", encoding: .utf8)
        .trimmingCharacters(in: .newlines)
      #expect(
        told.split(separator: "\n").filter { $0.contains(crasher) }
          == ["\(number) \(crasher) \(reports.first ?? "")"], "\(told)")
    }
  }
#endif
