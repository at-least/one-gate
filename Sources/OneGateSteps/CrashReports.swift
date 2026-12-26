import Foundation

/// The program macOS starts to write the report of a crash, and only for as long as it writes it.
let reportWriter = "ReportCrashService"

/// The reports of processes of one name that macOS keeps in a user's folder, whatever their days, as read on macOS
/// 27.3.1 in what writes them (OSAnalytics.framework, which the system's osanalyticshelper calls) and seen by having it
/// count files in a folder of a test's own. (/Library/Logs/DiagnosticReports, which is not looked at, was seen to hold
/// more of one name.) Files in the folder Retired there count for nothing.
///
/// macOS holds the count in the memory of osanalyticshelper, one process that runs for days, and a file that somebody
/// deletes goes on counting: 25 were counted where 15 files stood, and where none did. It counts the files again as that
/// process starts, so as the Mac does, and where one single file is gone, the first that it met as it counted last, whose
/// name it writes to its log as private. Nobody can tell that file, which may be of another name, so deleting some makes
/// room for certain only once the Mac was started anew, and fewer files than these do not tell that there is room.
///
/// Of a crash past them:
/// - where the same crash is among those kept, it writes nothing, and dates one of these anew;
/// - where another crash is there more than once, it deletes the oldest report of that one, dates another of it anew, and
///   writes the new report;
/// - where all those kept are of different crashes, it writes nothing and dates nothing anew.
let reportsMacOSKeeps = 25

/// What a run of `xcodebuild-test` asks the machine once its tests have ended, and for how long: this machine's, or a
/// test's own.
package struct QuestionsAfterXcodesTests: Sendable {
  /// The folder macOS writes the reports of crashes in.
  let reports: String
  /// The seconds xcresulttool is given to print the run's record.
  let secondsForTheRecord: Int
  /// The seconds each program is given that is asked of a crash, or of a test's warnings.
  let secondsForAnAnswer: Int
  /// The seconds a report being written is waited for.
  let secondsForAReport: Int
  /// The seconds after the end of the tests before which macOS's log is not asked (`CrashesAsked`).
  let secondsUntilTheLog: Int
  /// The folder macOS keeps its log in.
  let filesOfTheLog: String
  /// The user whose processes the tests are.
  let user: UInt32
  /// Whether OneGate itself runs in a sandbox, by which it is told why an exit test was not run: nil where that is not known.
  let isInASandbox: Bool?

  package static let ofThisMachine = QuestionsAfterXcodesTests(
    reports: "\(NSHomeDirectory())/Library/Logs/DiagnosticReports",
    secondsForTheRecord: Int(programTimeBound / .seconds(1)),
    secondsForAnAnswer: secondsForAQuestion, secondsForAReport: 60,
    secondsUntilTheLog: 1, filesOfTheLog: "/var/db/diagnostics", user: getuid(),
    isInASandbox: OneGateSteps.isInASandbox())
}

/// A run of xcodebuild's tests that has ended, of which it is asked whether a process crashed.
struct EndedRunOfTests {
  let build: BuildForTests
  /// macOS's reports as the tests began.
  let before: Result<CrashReportsHeld, any Error>
  let end: ContinuousClock.Instant
}

/// What tells of the crashes on this Mac since the tests of a run began: macOS's reports, and its log.
struct CrashesSinceTheTests {
  /// The reports as the tests began.
  let then: CrashReportsHeld
  /// Those after the log was read, so that each report it tells of is there.
  let now: CrashReportsHeld
  /// nil where it cannot be read: the reports alone tell of crashes then.
  let log: CrashesInTheLog?
  /// Why a report may be missing though its crash is not told either.
  let notWhole: String?
  /// How long after a crash macOS may still date an old report anew for it.
  private let secondsForAReport: Int

  /// `say` is told what the log came to. It throws where the reports cannot be read.
  init(
    of run: EndedRunOfTests, asking questions: QuestionsAfterXcodesTests, say: (String) -> Void
  ) throws {
    func cannotBeRead(_ error: any Error) -> Refused {
      Refused("macOS's reports of crashes in \(questions.reports) cannot be read: \(error)")
    }
    do { then = try run.before.get() } catch { throw cannotBeRead(error) }
    secondsForAReport = questions.secondsForAReport
    let began = ContinuousClock.now
    // from before the tests on, as the report of an earlier crash may come since, or an old one be dated anew for it
    let asked = try CrashesAsked(
      since: then.taken.addingTimeInterval(-Double(questions.secondsForAReport)), tests: run.end,
      asking: questions)
    notWhole = asked.notWhole
    switch asked.log {
    case .success(let told):
      log = told
      let since = then.taken
      say(
        "macOS's log was read for the crashes of this user's processes since these tests began, in "
          + "\(seconds(since: began))s, and tells of \(told.ended.count { $0.began >= since })"
          + (told.ofOtherUsers == 0
            ? ""
            : "; the lines of \(told.ofOtherUsers) more are left out, as another user's \(reportWriter) wrote them, as "
              + "root's does those of an exit test that crashes as it is to"))
    case .failure(let error):
      log = nil
      say(
        "macOS's log cannot be read for the crashes since these tests began, so its reports alone tell of them, and one "
          + "that it saved no report of may be missed: \(onOneLineWithoutKeys("\(error)"))")
    }
    do { now = try CrashReportsHeld(in: questions.reports) } catch { throw cannotBeRead(error) }
  }

  var written: [String] { now.written(since: then) }

  /// The crashes of any process that the log tells of and that have no report, those shortly before the tests too: macOS
  /// saved none, or it is gone.
  private var withNoReport: [CrashInTheLog] {
    (log?.ended ?? []).filter { !($0.savedAs.map(now.holds) ?? false) }
  }

  /// Those of them since the tests began, of processes named `names`.
  func withNoReport(of names: Set<String>) -> [CrashInTheLog] {
    withNoReport.filter { $0.began >= then.taken && names.contains($0.process) }
  }

  /// Whether any of it may be of what the run built, for which that is read.
  var asksWhatWasBuilt: Bool {
    !written.isEmpty || !now.renewed(since: then).isEmpty
      || withNoReport.contains { $0.began >= then.taken }
  }

  /// Names to `say` each crash with no report that is passed over with no look at whose it was.
  func sayWhichArePassedOver(otherThan names: Set<String>, say: (String) -> Void) {
    func tell(_ crashes: [CrashInTheLog], _ why: String) {
      if crashes.isEmpty { return }
      let numbers = Dictionary(grouping: crashes, by: \.process).mapValues {
        $0.map { "\($0.number)" }.joined(separator: ", ")
      }
      say(
        "macOS's log tells of crashes with no report that are passed over, as \(why): "
          + numbers.keys.sorted().map { "\($0) (\(numbers[$0] ?? ""))" }.joined(separator: ", "))
    }
    tell(withNoReport.filter { $0.began < then.taken }, "they were before these tests began")
    tell(
      withNoReport.filter { $0.began >= then.taken && !names.contains($0.process) },
      "none was of a process named as these tests' are or as a program that this run built")
  }

  /// The old reports of processes named `names` that macOS dated anew since the tests began, each with the crash that
  /// accounts for it (`accounts(of:by:within:)`): one that the log tells of, with no report of its own. nil where none does:
  /// it was dated for a crash that the log does not tell of, or to make room for the report of another.
  func datedAnew(of names: Set<String>) -> [(path: String, crash: CrashInTheLog?)] {
    accounts(
      of: now.renewed(since: then).filter { process(ofTheReport: $0).map(names.contains) ?? false }
        .map { ($0, now.date(of: $0)) },
      by: (log?.ended ?? []).filter { $0.savedAs == nil }, within: secondsForAReport)
  }
}

/// Each of the old reports `dated` anew, the earliest date first, with the crash of `crashes` that accounts for it: one of its
/// name that was begun before that date and no more than `seconds` before it, as macOS dates a report anew while it takes up
/// the crash, and each for one file. Of several it is the last one begun. nil where none does.
func accounts(
  of dated: [(path: String, date: Date)], by crashes: [CrashInTheLog], within seconds: Int
) -> [(path: String, crash: CrashInTheLog?)] {
  var left = crashes
  return dated.map { path, date in
    let its = left.indices.filter {
      isReport(path, ofA: left[$0].process)
        && (0...Double(seconds)).contains(date.timeIntervalSince(left[$0].began))
    }.max { left[$0].began < left[$1].began }
    return (path, its.map { left.remove(at: $0) })
  }
}

/// The reports macOS wrote since `before` of a crash of a process that had something loaded of `build`. A process
/// that crashes as it exits, after its last test, is told by its report alone: xcodebuild ends with 0, and neither
/// its lines nor its result bundle name the crash, as was seen with Xcode 27.2 on macOS 27.3.1 on 2026-12-24. The test
/// `aRunWhoseProcessCrashesAsItExitsIsRefusedByMacOSsReportOfIt` holds it with a program of another name than xctest,
/// since the crash of a process named xctest fails whatever UI test runs on the Mac at that time.
/// Of a crash that macOS saved no report of its log tells, and whose it was by the number of the process, which `numbers`
/// answers of those that ran the tests, in seconds and with room on the disk, so it is asked for such a crash alone.
/// `say` is told where the reports may not be whole. It throws where there are reports and it is not known whose they
/// are, and where a process of the tests' name or a program that the run built had a crash with no report, but where that is
/// known to be another's: a run that is started again costs less than a crash that nobody sees. Where the log cannot be
/// read, a folder that is full is said and no more, as that alone tells of no crash: refused for it, every commit would
/// fail on that Mac until somebody emptied the folder.
///
/// None of them is of an exit test that crashes as it is to. Swift Testing takes the port away from its child by which a
/// process asks for a report, and macOS wrote the one of such a crash to /Library/Logs/DiagnosticReports, as was seen with
/// Xcode 27.2 on macOS 27.3.1 of a program that Swift Testing ran; that the child XCTest starts does the same was read in
/// XCTest's symbols alone. Nor does the log tell of one here: root's ReportCrashService writes that, whose lines are left out.
func reportsOfCrashes(
  in run: EndedRunOfTests, numbers: () throws -> Set<Int32>,
  asking questions: QuestionsAfterXcodesTests, say: (String) -> Void
) throws -> [CrashOfTheBuild] {
  let since: CrashesSinceTheTests
  do { since = try CrashesSinceTheTests(of: run, asking: questions, say: say) } catch {
    try refuseIfInterrupted()
    throw Refused(
      "whether a process that held them crashed as it exited is not known, as \(error)")
  }
  if let notWhole = since.notWhole {
    say(
      "\(notWhole): whether a process of these tests crashed as it exited after the last report is not known, and the "
        + "reports that are there are read")
  }
  let processes = processes(ofTheTestsBuiltIn: run.build.derivedData)
  let built: ProgramsBuilt?
  do {
    built = since.asksWhatWasBuilt ? try ProgramsBuilt(of: run.build) : nil
    let own = try built.map {
      try crashes(
        toldBy: since.written, since: since.then.taken, of: $0, runBy: processes, say: say
      ).own
    }
    if let own, !own.isEmpty { return own }
  } catch {
    try refuseIfInterrupted()
    let told = since.written + since.now.renewed(since: since.then)
    throw Refused(
      "a process that held them may have crashed as it exited: "
        + (told.isEmpty
          ? "macOS's log tells of crashes with no report since they began, and \(error)\nrun it again"
          : "macOS wrote reports of crashes since they began, or dated old ones anew, and \(error)\nread whether one of the "
            + "reports is of these tests, and where none is, run it again: \(told.joined(separator: ", "))")
    )
  }
  let names = Set(processes).union(built?.names ?? [])
  since.sayWhichArePassedOver(otherThan: names, say: say)
  let mayHaveCrashed = { (process: String) in
    processes.contains(process)
      ? "a process that held them may have crashed as it exited"
      : "a program that this run built may have crashed since they began"
  }
  func noRoom(for process: String) -> String {
    since.now.saidOfNoRoom(for: process).map { "; \($0)" } ?? ""
  }
  let datedAnew = since.datedAnew(of: names)
  let withNoReport = since.withNoReport(of: names)
  let underWay = since.log?.underWay ?? []
  if !withNoReport.isEmpty || !underWay.isEmpty {
    let numbers = try NumbersOfTheTests(asking: numbers)
    let andTheTests = "these tests ran in \(numbers.said) (\(numbers.saidOfTheTime))"
    let mend = "\nmend what runs then (what atexit was given, a thread that still runs)"
    if let own = underWay.first(where: numbers.hold) {
      throw Refused(
        "a process that held them crashed as it exited: macOS's log tells that the report of process \(own) was begun, and "
          + "not that it was done, and \(andTheTests)\(mend)")
    }
    func oldReport(of crash: CrashInTheLog, _ words: String) -> String {
      datedAnew.first { $0.crash == crash }.map {
        "; macOS dated an old report anew\(words), which may have the stack of that crash: \($0.path)"
      } ?? ""
    }
    if let own = withNoReport.first(where: { numbers.hold($0.number) }) {
      throw Refused(
        "a process that held them crashed as it exited: macOS's log tells of \(own.said), and \(andTheTests)\(mend)"
          + oldReport(of: own, " since") + noRoom(for: own.process))
    }
    for crash in withNoReport {
      let itsOld = datedAnew.filter { $0.crash == crash }.map(\.path)
      let why =
        numbers.whyNotAnothers(
          crash, beside: names.subtracting([xcodesTestProgram]))
        ?? built.flatMap { whatMayBeOfTheTests(among: itsOld, of: $0) }.map {
          "\(andTheTests), and macOS dated an old report anew, which \($0.what): \($0.path)"
        }
      guard let why else {
        say(
          "macOS's log tells of \(crash.said): it is passed over as none of theirs, as \(andTheTests)"
        )
        continue
      }
      throw Refused(
        "\(mayHaveCrashed(crash.process)): macOS's log tells of \(crash.said), and whose it was is not known, as "
          + "\(why)\(oldReport(of: crash, ""))\nrun it again, and mend what crashes where it comes again"
          + noRoom(for: crash.process))
    }
  }
  if let built,
    let old = whatMayBeOfTheTests(
      among: datedAnew.filter { $0.crash == nil }.map(\.path), of: built)
  {
    let process = process(ofTheReport: old.path) ?? ""
    throw Refused(
      "\(mayHaveCrashed(process)): since they began macOS had a crash of a process named \(process), and it "
        + "\(mayHaveWrittenNone(old))\nthe old report may have the stack of that crash: mend it where it is of these tests, "
        + "and run it again where it is not\(noRoom(for: process))")
  }
  // where the log was read it tells that there was no such crash
  if since.log == nil {
    for noRoom in processes.compactMap(since.now.saidOfNoRoom) {
      say(
        "whether a process of these tests crashed as it exited is not known, as its report may not have been written: "
          + noRoom)
    }
  }
  return []
}

/// A crash of a process that had something loaded of what the run built.
struct CrashOfTheBuild {
  let report: CrashReport
  /// Whether a test bundle was among it: a tool of the tests has none, nor has the app they start.
  let heldTests: Bool
}

/// A crash of a process that had nothing loaded of what the run built.
struct CrashNotOfTheBuild {
  let report: CrashReport
  /// The names of what it had loaded that is neither the system's, a simulator's or Xcode's, by which it was another
  /// repository's. Where there is none nothing tells whose it was: the app that runs UI tests is Xcode's, as are the
  /// libraries it holds, and it may crash before it has loaded the tests, this run's as any other's.
  let programs: [String]

  /// Whether it is `crash`, and another repository's.
  func tells(of crash: CrashNamedByXCTest) -> Bool {
    guard let symbol = crash.symbol else { return false }
    return report.process == crash.process && report.symbols.contains(symbol) && !programs.isEmpty
  }
}

/// The crashes since `start` that the files `reports` tell of, `own` those of a process that had something loaded of `built`, whatever its
/// name was: it is the app where one holds the tests, and it may be a tool of theirs. It throws why that is not known of
/// one that macOS named for a process of `processes` or for a program built. `say` is told of any other that cannot be
/// read, as each crash on the Mac leaves one and no run is to be refused for it, and of one that tells by its own time that
/// the crash was before `start`, whose report came late.
func crashes(
  toldBy reports: [String], since start: Date, of built: ProgramsBuilt, runBy processes: [String],
  say: (String) -> Void
) throws -> (own: [CrashOfTheBuild], others: [CrashNotOfTheBuild]) {
  let read = try reports.compactMap { path -> CrashReport? in
    do {
      let report = try CrashReport(readFrom: path)
      if let captured = report?.captured, captured < start {
        say(
          "macOS's report of a crash before these tests began came since then, and is passed over: \(path)"
        )
        return nil
      }
      return report
    } catch {
      let process = process(ofTheReport: path)
      if let process, processes.contains(process) || built.names.contains(process) { throw error }
      say(
        "macOS wrote a report of a crash since these tests began that is passed over, as it is named for no process of "
          + "theirs and no program of the build: \(error)")
      return nil
    }
  }
  let isOwn = { (report: CrashReport) in report.images.contains(where: built.hold) }
  return (
    read.filter(isOwn).map {
      CrashOfTheBuild(report: $0, heldTests: $0.images.contains(where: built.isOfTheTests))
    },
    read.filter { !isOwn($0) }.map {
      CrashNotOfTheBuild(
        report: $0,
        programs: $0.programs.filter { !built.isXcodes($0) && !mayBeOfASimulatorsRuntime($0) }
          .compactMap(\.name))
    }
  )
}

/// Whether the report names the image as one of another volume, whose name macOS writes as `VOLUME`. So it names each
/// library of the runtime of an iOS simulator (`/Volumes/VOLUME/*/dyld_sim`, UIKitCore), which each process in one has
/// loaded before any test, and whose UUIDs are the runtime's and not the Xcode's. A repository on another volume is named
/// so too: the price is that a crash of its tests may be told as one of which it is not known whose it was. An old report
/// that macOS dated anew is not read by this (`whatMayBeOfTheTests`): such a repository's would name no program, and
/// refuse a sound run.
private func mayBeOfASimulatorsRuntime(_ image: CrashReport.Image) -> Bool {
  image.path?.hasPrefix("/Volumes/VOLUME/") == true
}

/// The reports of crashes a folder of macOS's holds at a time, each with the file's date. A Mac that never wrote one has no
/// such folder.
struct CrashReportsHeld {
  private let folder: String
  /// When they were looked at.
  let taken: Date
  private var dates: [String: Date] = [:]

  init(in folder: String) throws {
    self.folder = folder
    taken = Date()
    for name in try namesIfThere(inFolder: folder) ?? [] where name.hasSuffix(".ips") {
      let path = "\(folder)/\(name)"
      // none for one that was put away meanwhile
      dates[path] = try attributesIfThere(at: path)?[.modificationDate] as? Date
    }
  }

  /// Those that were not there at `before`: one of an earlier crash may be among them, as a report is written some time after
  /// its crash, and is told by the time it names (`crashes(toldBy:)`).
  func written(since before: CrashReportsHeld) -> [String] {
    dates.keys.filter { before.dates[$0] == nil }.sorted()
  }

  /// Whether the file that macOS's log names `path` stands there, by its name, as the log may name the folder otherwise.
  func holds(_ path: String) -> Bool {
    dates["\(folder)/\((path as NSString).lastPathComponent)"] != nil
  }

  /// Those that were there at `before` and that macOS dated anew since, the earliest date first, as a crash came for which
  /// it had no room, or for which it had to make some. How many stand there tells nothing of that, as macOS counts those
  /// deleted too (`reportsMacOSKeeps`), and nothing else of what writes them dates one anew.
  func renewed(since before: CrashReportsHeld) -> [String] {
    dates.keys.filter { path in
      before.dates[path].map { $0 < date(of: path) } ?? false
    }.sorted { (date(of: $0), $0) < (date(of: $1), $1) }
  }

  func date(of path: String) -> Date { dates[path] ?? .distantPast }

  /// What is said of a folder that is known to have no room for a report of `process`, as macOS keeps no more than stand
  /// there. Nil tells of no room, as macOS may count more than stand there. No command is told, as none makes room.
  func saidOfNoRoom(for process: String) -> String? {
    let count = of(process).count
    if count < reportsMacOSKeeps { return nil }
    return
      "\(folder) holds \(count) reports of crashes of \(process), and macOS keeps \(reportsMacOSKeeps) of one name: it has "
      + "room for more once some are deleted and the Mac was started anew after that, as until then it goes on counting "
      + "those deleted"
  }

  private func of(_ process: String) -> [String] {
    dates.keys.filter { isReport($0, ofA: process) }.sorted()
  }
}

/// The first of `renewed`, old reports that macOS dated anew, that may be of a crash of the tests of `built`, with what tells
/// so: a verb and what it names. macOS dates one anew that is of the same crash as the one it was dated for, or another to
/// make room (`reportsMacOSKeeps`), so where each names other programs than these it was none of theirs that is known,
/// and this is nil. They and the process, which may be the app that hosts the tests, are told by their names, as an
/// earlier build of the same has other UUIDs. A copy of a library of Xcode's is a program of others here: a process that
/// ran these tests to their end names their bundle beside it.
func whatMayBeOfTheTests(
  among renewed: [String], of built: ProgramsBuilt
) -> (path: String, what: String)? {
  for path in renewed {
    do {
      guard let report = try CrashReport(readFrom: path) else { continue }
      let these = ([report.process] + report.programs.compactMap(\.name))
        .filter(built.names.contains)
      if !report.programs.isEmpty, these.isEmpty { continue }
      return (path, these.isEmpty ? "names no program" : "names \(these.joined(separator: ", "))")
    } catch { return (path, "tells nothing, as \(error)") }
  }
  return nil
}

/// The end of a sentence on a crash that macOS had, by an old report that it dated anew.
func mayHaveWrittenNone(_ old: (path: String, what: String)) -> String {
  "may have written no report of it, as it dated an old one anew, which \(old.what): \(old.path)"
}

/// The name of the process for whose crash macOS named the file: `xctest-2026-12-24-101500.ips`, a part of the second
/// after that where one of the name was there. Nil of a file it named otherwise.
func process(ofTheReport path: String) -> String? {
  (path as NSString).lastPathComponent
    .wholeMatch(of: /(.+)-\d{4}-\d\d-\d\d-\d{6}(?:\.\d+)?\.ips/).map { String($0.output.1) }
}

func isReport(_ path: String, ofA process: String) -> Bool {
  OneGateSteps.process(ofTheReport: path) == process
}

/// The program of Xcode's that runs each test bundle that no app holds, whichever repository's.
let xcodesTestProgram = "xctest"

/// The names of the processes that run the test bundles built in `derivedData`, by which macOS names their reports: of a
/// bundle inside an app that app's program, which hosts its tests or runs its UI tests, and Xcode's xctest of any other.
func processes(ofTheTestsBuiltIn derivedData: String) -> [String] {
  let products = "\(derivedData)/Build/Products"
  return Set(
    bundlesOfTests(in: products).map { bundle in
      guard let app = bundle.range(of: ".app/", options: .backwards) else {
        return xcodesTestProgram
      }
      let path = String(bundle[..<app.lowerBound])
      return Bundle(path: "\(products)/\(path).app")?.executableURL?.lastPathComponent
        ?? (path as NSString).lastPathComponent
    }
  ).sorted()
}

private func bundlesOfTests(in folder: String) -> [String] {
  let paths = FileManager.default.enumerator(atPath: folder)?.compactMap { $0 as? String } ?? []
  return paths.filter { $0.hasSuffix(".xctest") }
}
