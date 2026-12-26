import Foundation

/// A system a gate runs on.
package enum GateSystem: String, Sendable, CaseIterable {
  case linux = "Linux"
  case macOS

  /// The one this process runs on.
  package static var current: GateSystem {
    #if os(macOS)
      .macOS
    #else
      .linux
    #endif
  }
}

package struct Part: Sendable {
  package let name: String
  package let system: GateSystem?
  /// Those of its checks and steps that run on this system, and of what they rest on.
  package let kinds: Set<KindOfAStep>
  /// The tools OneGate starts for those.
  package let tools: Set<ToolOfAStep>
  /// What the times of its checks and steps go by.
  let clock: ClockOfBounds
  let work: @Sendable (Steps) throws(PartStopped) -> Void

  /// `on` is the one system that runs the part, nil when each does: the others say that they leave it to that one,
  /// where a part left out by `#if os(…)` is missed by nobody. `kinds` and `tools` have no default, as no other thing
  /// tells that one was left out: its steps would be skipped by a pass that a count raised since, or another tool, is to void.
  package init(
    _ name: String, on system: GateSystem? = nil, kinds: Set<KindOfAStep>,
    tools: Set<ToolOfAStep>, clock: @escaping ClockOfBounds = { .now },
    work: @escaping @Sendable (Steps) throws(PartStopped) -> Void
  ) {
    self.name = name
    self.system = system
    self.kinds = kinds
    self.tools = tools
    self.clock = clock
    self.work = work
  }
}

/// What a test step builds that ships, as a deploy takes it, and the test steps of its part that run on it after it: in
/// a run of `one-gate test --all` that passes, each of them passed after it, and the files are kept for the tree
/// (`one-gate shipped`). It is written with one suite at least.
package struct Shipped: Sendable {
  /// Paths from the repository's root, as the step leaves them.
  package let files: [String]
  let suites: [String]

  package init(_ files: [String], testedBy suites: [String]) {
    self.files = files
    self.suites = suites
  }
}

/// A file a step shipped, by its path from the repository's root, and its sha256 when the step passed.
package struct ShippedFile: Equatable, Sendable {
  package let path: String
  package let sha256: String

  package init(path: String, sha256: String) {
    self.path = path
    self.sha256 = sha256
  }
}

/// The files a step of a part shipped in a run of all, once its suites passed after it.
package struct ShippedFiles: Equatable, Sendable {
  package let step: String
  package let files: [ShippedFile]
}

package struct PartStopped: Error, CustomStringConvertible {
  package let description: String
  /// The entries it stopped at, none where a signal ended it.
  let at: [String]
  /// Its lines stand among those of the checks that ran beside, in the order of the file.
  let isSaid: Bool

  fileprivate init(_ description: String, at: String?) {
    self.description = description
    self.at = at.map { [$0] } ?? []
    isSaid = false
  }

  fileprivate init(saidOfEach failed: [PartStopped]) {
    description = failed.map(\.description).joined(separator: "\n")
    at = failed.flatMap(\.at)
    isSaid = true
  }
}

package enum Line: Equatable, Sendable {
  case passed(String)
  case failed(String)
}

/// How a check or a step stands in a run by the passes recorded before it.
private enum Standing {
  case isSkipped(why: String)
  /// It never ran for what it reads, by the counts and with the tools of now.
  case neverRan
  /// It failed when it last ran, or this run goes by no pass.
  case runs
}

/// How a check ended, before it is told: of several at once each is told in the order of the file.
private struct Tried: Sendable {
  let result: Result<Void, any Error>
  /// Which has ended.
  let time: TimeOfAStep
  /// By the machine's clock.
  let began: Double
  let ended: Double

  init(by clock: @escaping ClockOfBounds, _ work: () throws -> Void) {
    let time = TimeOfAStep(by: clock)
    self.time = time
    began = Date().timeIntervalSince1970
    result = Result {
      try refuseIfInterrupted()
      try TimeOfAStep.$current.withValue(time, operation: work)
      try refuseIfInterrupted()
    }
    time.end()
    ended = Date().timeIntervalSince1970
  }
}

/// A check that only reads the repository's files, and so may run beside others.
struct CheckThatReads: Sendable {
  let name: String
  /// Nil for one with no `"reads"`.
  let recorded: StepOfARecord?
  /// Its `"reads"`.
  let reads: [String]?
  let work: @Sendable () throws -> Void
}

package final class Steps: ~Sendable {
  private let part: String
  private let system: GateSystem?
  private let running: StepsRun
  private let files: [String]
  private let root: String
  private let passes: StepPasses?
  private let clock: ClockOfBounds
  private let sayLine: (Line) -> Void
  private var ownFolder: String?
  /// After what the run's temporary folder was gone, as `<part>/<name>`, in this part or in one before it.
  fileprivate private(set) var temporaryFolderIsGoneAfter: String?
  /// What is said, once the part ends, of each check and step that left many entries in the run's temporary folder.
  fileprivate private(set) var saidOfWhatWasLeft: [String] = []
  fileprivate private(set) var failed: [String] = []
  /// The checks and steps whose line for one-gate reads could not be written.
  fileprivate private(set) var notNoted: [String] = []
  fileprivate private(set) var skipped: [String] = []
  fileprivate private(set) var passed: [String] = []
  fileprivate private(set) var elsewhere: [(step: String, system: GateSystem)] = []
  /// The one line that says so names all of the part.
  fileprivate private(set) var isSkippedWhole = false
  /// Each test step called, run or not.
  fileprivate private(set) var steps: [String] = []
  /// Each test step that ships files, in every run, with its suites.
  fileprivate private(set) var shipsDeclared: [(step: String, suites: [String])] = []
  /// Each step that shipped files in a run of all, and how many steps had passed when it did.
  fileprivate private(set) var shipping: [(shipped: ShippedFiles, suites: [String], after: Int)] =
    []
  /// A step's program passed, and the step failed for a file it ships.
  fileprivate private(set) var failedForWhatShips = false
  /// The steps that failed for the crash of another repository's test program alone, those that rest on one of them too.
  private var ofAnothersCrash: Set<String> = []

  fileprivate init(
    of part: Part, running: StepsRun, files: [String], root: String, passes: StepPasses?,
    temporaryFolderIsGoneAfter: String?, say: @escaping (Line) -> Void
  ) {
    self.temporaryFolderIsGoneAfter = temporaryFolderIsGoneAfter
    self.part = part.name
    system = part.system
    self.running = running
    self.files = files
    self.root = root
    self.passes = passes
    clock = part.clock
    self.sayLine = say
  }

  package var folder: String {
    get throws(PartStopped) {
      if let ownFolder { return ownFolder }
      let made = newFolder(for: part)
      do {
        _ = try temporaryFolderThatIsThere()
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: false)
      } catch {
        throw PartStopped("the part's folder \(made.path) cannot be made: \(error)", at: "folder")
      }
      ownFolder = made.path
      return made.path
    }
  }

  package func say(_ text: String) {
    sayLine(.passed("\(part): \(text)"))
  }

  /// The names in the run's temporary folder now, none where this process has none (`FolderOfTheRun.current`).
  private func namesLeft(by entry: String) -> NamesInAFolder {
    guard let folder = FolderOfTheRun.current?.temporary, folder.isThere else {
      return NamesInAFolder()
    }
    do { return try NamesInAFolder(in: folder.path) } catch {
      saidOfWhatWasLeft.append(
        "what \(entry) left in the run's temporary folder is not counted: \(error)")
      return NamesInAFolder()
    }
  }

  private func note(whatIsLeftBy entry: String, since before: NamesInAFolder) {
    guard let folder = FolderOfTheRun.current?.temporary,
      let said = namesLeft(by: entry).saidOfThoseLeft(since: before, in: folder.path)
    else { return }
    saidOfWhatWasLeft.append("\(entry) \(said)")
  }

  /// The work of a check or a step, which fails where the run's temporary folder is gone after it: all that runs later
  /// would have none, and is refused by that, named with the entry after which it was gone.
  private func inItsFolder<Made>(_ entry: String, _ work: () throws -> Made) throws -> Made {
    if let gone = goneTemporaryFolder(after: "what ran before \(entry)") { throw Refused(gone) }
    let made: Made
    do { made = try work() } catch {
      // the program's output went with it
      if interruptingSignal == nil, let gone = goneTemporaryFolder(after: entry) {
        throw Refused("\(gone): \(error)")
      }
      throw error
    }
    if interruptingSignal == nil, let gone = goneTemporaryFolder(after: entry) {
      throw Refused(gone)
    }
    return made
  }

  private func goneTemporaryFolder(after entry: String) -> String? {
    let after = temporaryFolderIsGoneAfter ?? entry
    guard let gone = FolderOfTheRun.current?.gone(after: after) else { return nil }
    temporaryFolderIsGoneAfter = after
    return gone
  }

  /// The root of the checkout the parts run for.
  package var repository: String { root }

  fileprivate func removeFolder() -> (folder: String, why: String)? {
    guard let ownFolder, FileManager.default.fileExists(atPath: ownFolder) else { return nil }
    do {
      try OneGateSteps.removeFolder(ownFolder)
      tellOfTheEnd(deleted: "the folder \(ownFolder)")
      return nil
    } catch {
      let amiss = keep(ownFolder)
      tellOfTheEnd(left: "the folder \(ownFolder), which cannot be removed: \(error)")
      return (ownFolder, "\(error)\(amiss)")
    }
  }

  @discardableResult
  package func check<Made>(_ name: String, _ work: () throws -> Made) throws(PartStopped) -> Made {
    try check(name, as: nil, reads: nil, work)
  }

  /// `recorded` is what the check's pass is kept for, and `reads` its own `"reads"`, both nil for one that has none. It
  /// runs whatever it passed for: where a check need not run its whole part is skipped (`skipWhole`).
  @discardableResult
  func check<Made>(
    _ name: String, as recorded: StepOfARecord?, reads: [String]?, _ work: () throws -> Made
  ) throws(PartStopped) -> Made {
    try refuse(checkNamed: name)
    try sayWhyItRuns(name, recorded)
    let killed = KillsForMemory.now()
    let there = namesLeft(by: name)
    defer { note(whatIsLeftBy: name, since: there) }
    var made: Made?
    let tried = Tried(by: clock) {
      made = try inItsFolder("\(part)/\(name)") {
        try during("the check \(part)/\(name)", work)
      }
    }
    try tell(tried, of: name, as: recorded, reads: reads) {
      memoryKillsSaid(before: killed, after: KillsForMemory.now())
    }
    guard let made else { fatalError("the check \(name) passed and made nothing") }
    return made
  }

  /// Checks of which none rests on one before it, as each only reads: they run side by side, as many at once as the
  /// machine has cores and never under two, on threads of the call's own, and each whatever the others found, so that one run shows every failure of them, each told in
  /// the order of `all`, and the part stops there. Under `one-gate reads` they run one after another, as the time at
  /// which a file was opened tells there which check opened it.
  func checks(_ all: [CheckThatReads]) throws(PartStopped) {
    if all.isEmpty { return }
    for one in all {
      try refuse(checkNamed: one.name)
      try sayWhyItRuns(one.name, one.recorded)
    }
    let names = all.map { "\(part)/\($0.name)" }.joined(separator: " ")
    // they start no program and leave nothing, so what is there of the run's folder is looked at once, before them all
    let gone = goneTemporaryFolder(after: "what ran before \(names)")
    let clock = clock
    let tried = during("the \(all.count == 1 ? "check" : "checks") \(names)") {
      if let gone { return all.map { _ in Tried(by: clock) { throw Refused(gone) } } }
      if case .traced = running { return all.map { Tried(by: clock, $0.work) } }
      // the system may have no second thread for atOnce while others use them, and one core has two at work all the same
      let most = max(2, ProcessInfo.processInfo.activeProcessorCount)
      return eachOnAThread(all, atMost: most) { Tried(by: clock, $0.work) }
    }
    var failed: [PartStopped] = []
    for (one, tried) in zip(all, tried) {
      do {
        try tell(tried, of: one.name, as: one.recorded, reads: one.reads)
      } catch {
        if interruptingSignal != nil { throw error }
        sayLine(.failed("\(part): \(error)"))
        failed.append(error)
      }
    }
    if !failed.isEmpty { throw PartStopped(saidOfEach: failed) }
  }

  private func refuse(checkNamed name: String) throws(PartStopped) {
    if let why = nameRefusal(name, of: "check") { throw PartStopped(why, at: name) }
  }

  /// Says how a check ended and records it; one that failed stops the part. `memory` tells what the system killed
  /// meanwhile, where the check started a program.
  private func tell(
    _ tried: Tried, of name: String, as recorded: StepOfARecord?, reads: [String]?,
    memory: () -> String = { "" }
  ) throws(PartStopped) {
    if reads != nil { note(name, isACheck: true, reads: reads, from: tried.began, to: tried.ended) }
    if case .failure(let error) = tried.result {
      if interruptingSignal != nil { throw PartStopped("\(error)", at: nil) }
      RunTimer.current?.step("\(part)/\(name)", took: tried.time, passed: false)
      if let recorded {
        // the list of a package's tests has no reads for a path to be added to
        if reads != nil { try sayWhereItWasSkippedSince(name, recorded) }
        try known(name) { try passes?.note(recorded, passed: false) }
      }
      throw PartStopped("\(name) failed after \(tried.time.said): \(error)\(memory())", at: name)
    }
    RunTimer.current?.step("\(part)/\(name)", took: tried.time, passed: true)
    sayLine(.passed("\(part): \(name) passed (\(tried.time.said))"))
    passed.append(name)
    if let recorded {
      try known(name) { try passes?.note(recorded, passed: true) }
      try sayWhyItsPassServesNone(recorded, name, hasPassed: true)
    }
  }

  /// For `one-gate reads`, whose run alone is traced.
  private func note(
    _ name: String, isACheck: Bool, reads: [String]?, from began: Double, to ended: Double
  ) {
    guard case .traced(let noted) = running else { return }
    do {
      try noted.note(
        StepRan(
          part: part, step: name, isACheck: isACheck, reads: reads.map(thoseThatNameAFile),
          began: began, ended: ended))
    } catch {
      sayLine(.failed("\(part): \(name) is not noted for one-gate reads: \(error)"))
      notNoted.append(name)
    }
  }

  private func thoseThatNameAFile(_ paths: [String]) -> [String] {
    paths.filter { path in files.contains { isInside($0, folder: path) } }
  }

  /// A check or a step as its passes are looked for and recorded. `paths` are those a change of which runs it again.
  func recorded(
    _ name: String, isACheck: Bool, of kinds: Set<KindOfAStep>, with tools: Set<ToolOfAStep>,
    paths: [String], saying says: String
  ) -> StepOfARecord {
    StepOfARecord(
      name: "\(part)/\(name)", isACheck: isACheck, kinds: kinds, tools: tools,
      paths: thoseThatNameAFile(paths), says: says)
  }

  /// Whether this run leaves out what passed before: `one-gate test` alone does.
  var goesByPasses: Bool {
    switch running {
    case .changed, .again: true
    case .all, .traced, .byHand: false
    }
  }

  /// Why this run need not run the check or the step, by what it passed for before; nil where it is to run.
  func whyItIsSkipped(
    _ name: String, _ recorded: StepOfARecord, onlyInAll: Bool = false
  ) throws(PartStopped) -> String? {
    if case .isSkipped(let why) = try standing(of: name, recorded, onlyInAll: onlyInAll) {
      why
    } else {
      nil
    }
  }

  private func standing(
    of name: String, _ recorded: StepOfARecord, onlyInAll: Bool = false
  ) throws(PartStopped) -> Standing {
    if case .again(let failed) = running {
      return failed.contains(recorded.name)
        ? .runs : .isSkipped(why: "it did not fail in the first try")
    }
    guard case .changed(let since, let runningAgain) = running,
      !runningAgain.contains(recorded.name)
    else { return .runs }
    if let end = try known(name, { try passes?.lastEnd(of: recorded) }) {
      // where it failed, whatever changed since the last pass of all: that run may have been the one it failed
      if !end.passed { return .runs }
      return .isSkipped(
        why: "it passed for the files it reads, by OneGate \(end.version)"
          + (try known(name) {
            try passes?.saidOfThoseNotFound(of: recorded, goingBy: end.tools) ?? ""
          }))
    }
    if onlyInAll {
      return try known(name, { try passes?.failedForTheLastCommit(recorded) }) == true
        ? .runs : .isSkipped(why: "it runs in one-gate test --all alone")
    }
    guard let last = try known(name, { try lastPass(serving: recorded, of: since) }),
      !last.changedWhatIsRead(by: recorded.paths)
    else { return .neverRan }
    return .isSkipped(
      why:
        "nothing it reads changed since \(last.commit), the last commit every step passed for, by OneGate "
        + last.version
        + (try known(name) {
          try passes?.saidOfThoseNotFound(of: recorded, goingBy: last.tools) ?? ""
        }))
  }

  /// Leaves the whole part out of this run, said in one line: each check and step of it here, with why it need not run.
  func skipWhole(_ entries: [(name: String, why: String)]) {
    let names = entries.map(\.name)
    var whys: [(why: String, names: [String])] = []
    for (name, why) in entries {
      if let at = whys.firstIndex(where: { $0.why == why }) {
        whys[at].names.append(name)
      } else {
        whys.append((why, [name]))
      }
    }
    let said = whys.map {
      "of \(whys.count == 1 ? "each" : $0.names.joined(separator: " ")), \($0.why)"
    }
    sayLine(
      .passed(
        "\(part): skipped \(names.joined(separator: " ")), the whole part: \(said.joined(separator: "; "))"
      ))
    skipped += names
    isSkippedWhole = true
  }

  /// Before a check or a step that has no end by the counts and tools of now: which of them voids the pass it had; and
  /// that the pass it may come to serves no later run, where that is known.
  private func sayWhyItRuns(
    _ name: String, _ recorded: StepOfARecord?, standing given: Standing? = nil
  ) throws(PartStopped) {
    guard let recorded else { return }
    let standing = if let given { given } else { try standing(of: name, recorded) }
    if case .changed(let since, _) = running, case .neverRan = standing,
      let raised = try known(
        name,
        {
          try passes?.whyAPassOfBeforeIsNone(
            recorded, lastPass: since.first { !$0.changedWhatIsRead(by: recorded.paths) })
        })
    {
      sayLine(.passed("\(part): \(name) \(raised)"))
    }
    try sayWhyItsPassServesNone(recorded, name, hasPassed: false)
  }

  /// Of one that failed in a run of all, for what is of this repository: that the runs of the changed steps left it out
  /// since the last pass of all, by its `"reads"`, so that these may miss a path.
  private func sayWhereItWasSkippedSince(
    _ name: String, _ recorded: StepOfARecord
  ) throws(PartStopped) {
    guard case .all(let since) = running, !failedForAnothersCrash(name),
      let last = try known(name, { try lastPass(serving: recorded, of: since) }),
      !last.changedWhatIsRead(by: recorded.paths),
      // where a tool is not found it may fail for that alone, whatever it reads
      try known(name, { try passes?.isMissingATool(recorded) }) != true
    else { return }
    let (left, whose) =
      recorded.isACheck
      ? ("may have skipped it with its part", "the check") : ("skipped it", "its test")
    sayLine(
      .failed(
        "\(part): \(name) reads none of the files changed since \(last.commit), the last commit every step "
          + "passed for, so each run of the changed steps since \(left): when its failure comes from a file "
          + "of those, add the path \(whose) reads to its reads"))
  }

  /// `onlyInAll` is for a step too slow for each commit, or one that takes another machine: `one-gate test` skips it, but
  /// where it failed for the last commit, so that its mend is tried. `ships` names the files the step builds that a
  /// deploy takes, kept by a run of `one-gate test --all` that passed. `says` is what the description says of the step and
  /// of those it rests on, which is read too, as a change of them is a change of what it does; nothing of a step written
  /// in Swift, as the tests' are. `kinds` are that of its entry and those of what it rests on, whose counts its pass is
  /// of, and `tools` those OneGate starts for them: they have no default, as a step recorded under another kind than its own
  /// would tell of it nowhere.
  @discardableResult
  package func step<Made>(
    _ name: String, of kinds: Set<KindOfAStep>, with tools: Set<ToolOfAStep>,
    on system: GateSystem? = nil, reads: [String]? = nil, onlyInAll: Bool = false,
    ships: Shipped? = nil,
    saying says: String = "", _ work: () throws -> Made
  ) throws(PartStopped) -> Made? {
    if let why = nameRefusal(name, of: "test step") { throw PartStopped(why, at: name) }
    steps.append(name)
    if let ships {
      try refuseWhatShipsWrong(ships, of: name)
      shipsDeclared.append((name, ships.suites))
    }
    if let reads {
      if reads.isEmpty {
        throw PartStopped(
          "the test step \(name) declares that it reads no path: name the paths it reads, or write \"always-runs\": true "
            + "in place of \"reads\"", at: name)
      }
      // one that names no file would never be seen to change; ./a and /a name none, as git lists every file from the
      // root, with no prefix
      for path in reads where !files.contains(where: { isInside($0, folder: path) }) {
        throw PartStopped(
          "the test step \(name) reads \(path), which names no file of the repository: name a file or folder "
            + "from its root, as git ls-files prints them", at: name)
      }
    }
    if onlyInAll, reads == nil {
      throw PartStopped(
        "the test step \(name) runs in one-gate test --all alone and declares no reads, which its last end is kept for: "
          + "name the paths it reads", at: name)
    }
    if let system, let partSystem = self.system, system != partSystem {
      throw PartStopped(
        "the test step \(name) is for \(system.rawValue) in a part for \(partSystem.rawValue) alone, so it runs on "
          + "none: take \"only-on\" out of the part, or out of the step", at: name)
    }
    if let system, system != .current {
      leave(name, to: system)
      return nil
    }
    let recorded = reads.map {
      self.recorded(name, isACheck: false, of: kinds, with: tools, paths: $0, saying: says)
    }
    if let recorded {
      let standing = try standing(of: name, recorded, onlyInAll: onlyInAll)
      if case .isSkipped(let why) = standing {
        sayLine(.passed("\(part): \(name) skipped: \(why)"))
        skipped.append(name)
        return nil
      }
      try sayWhyItRuns(name, recorded, standing: standing)
    }
    if let ships, case .all = running { try refuseWhatCannotShip(ships, of: name) }
    let time = TimeOfAStep(by: clock)
    let killed = KillsForMemory.now()
    let beganAt = Date().timeIntervalSince1970
    let there = namesLeft(by: name)
    defer {
      note(whatIsLeftBy: name, since: there)
      note(name, isACheck: false, reads: reads, from: beganAt, to: Date().timeIntervalSince1970)
    }
    do {
      try refuseIfInterrupted()
      let made = try inItsFolder("\(part)/\(name)") {
        try TimeOfAStep.$current.withValue(time) {
          try during("the step \(part)/\(name)", work)
        }
      }
      try refuseIfInterrupted()
      var shipped: [ShippedFile]?
      if let ships, case .all = running {
        do { shipped = try hashShipped(ships) } catch {
          failedForWhatShips = true
          throw error
        }
      }
      RunTimer.current?.step("\(part)/\(name)", took: time, passed: true)
      sayLine(.passed("\(part): \(name) passed (\(time.said))"))
      if let shipped, let ships {
        shipping.append(
          (ShippedFiles(step: name, files: shipped), ships.suites, after: passed.count + 1))
      }
      passed.append(name)
      if let recorded {
        try passes?.note(recorded, passed: true)
        try sayWhyItsPassServesNone(recorded, name, hasPassed: true)
      }
      return made
    } catch {
      if interruptingSignal != nil { throw PartStopped("\(error)", at: nil) }
      RunTimer.current?.step("\(part)/\(name)", took: time, passed: false)
      let memory = memoryKillsSaid(before: killed, after: KillsForMemory.now())
      sayLine(
        .failed("\(part): \(name) failed after \(time.said): \(error)\(memory)"))
      if let recorded { try sayWhereItWasSkippedSince(name, recorded) }
      failed.append("\(part)/\(name)")
      if let recorded { try known(name) { try passes?.note(recorded, passed: false) } }
      return nil
    }
  }

  /// The newest of `all` that serves the step: by another's counts it may have passed for less, or with another tool. With
  /// no passes to ask of a tool, one serves no step that has any.
  private func lastPass(serving step: StepOfARecord, of all: [LastPass]) throws -> LastPass? {
    try all.first {
      try passes?.serves($0, step)
        ?? (step.tools.isEmpty && $0.counts.serve(step.kinds, by: countsOfSteps))
    }
  }

  private func sayWhyItsPassServesNone(_ step: StepOfARecord, _ name: String, hasPassed: Bool)
    throws(PartStopped)
  {
    let whys = try known(name) {
      try passes?.whyItsPassServesNone(step, hasPassed: hasPassed) ?? []
    }
    for why in whys {
      sayLine(.passed("\(part): \(name): \(why) (said of the first step alone)"))
    }
  }

  /// What the records and the tools answer of a check or a step, whose part stops where they give none.
  private func known<Answer>(_ step: String, _ look: () throws -> Answer) throws(PartStopped)
    -> Answer
  {
    do { return try look() } catch {
      throw PartStopped(
        "what \(step) passed for before is not known: \(error)",
        at: interruptingSignal != nil ? nil : step)
    }
  }

  /// A check or a step of the description that another system runs: said, and named in the record as left to it.
  func leave(_ name: String, to system: GateSystem) {
    sayLine(.passed("\(part): \(name) not run here, as it is left to \(system.rawValue)"))
    elsewhere.append((name, system))
  }

  /// Said of a check or a step that fails for the crash of another repository's test program, as the run says of a failure
  /// of such alone that nothing is to be mended for it.
  func noteAnothersCrash(_ name: String) { ofAnothersCrash.insert(name) }

  func failedForAnothersCrash(_ name: String) -> Bool { ofAnothersCrash.contains(name) }

  /// A step that cannot run, for a reason of another entry: the part fails by it too.
  func fail(_ name: String, _ why: String) {
    sayLine(.failed("\(part): \(name) \(why)"))
    // a step of the part all the same, which another may name as its suite
    steps.append(name)
    failed.append("\(part)/\(name)")
  }
}

extension Steps {
  fileprivate func refuseWhatShipsWrong(_ ships: Shipped, of name: String) throws(PartStopped) {
    if ships.files.isEmpty {
      throw PartStopped(
        "the test step \(name) ships no file: name the files it builds that a deploy takes",
        at: name)
    }
    for path in ships.files where !isAPathFromTheRoot(path) {
      throw PartStopped(
        "the test step \(name) ships \(path), which is no path from the repository's root: write it as the step "
          + "leaves it there, as server/.build/release/server", at: name)
    }
    for suite in ships.suites {
      if let why = nameRefusal(suite, of: "test step") { throw PartStopped(why, at: name) }
      if suite == name {
        throw PartStopped(
          "the test step \(name) ships files tested by itself: name a later step of the part that tests them",
          at: name)
      }
    }
  }

  /// In a run of all, which keeps them, before the step's work: what ships is named by the tree, so the run reads no
  /// file git ignores, and the files are ignored by git, as a file the tree holds that the build writes is no longer
  /// the tree's once it has. The same Dockerfile names those reads for Linux, so a run on macOS, which reads them
  /// without it, ships nothing either.
  fileprivate func refuseWhatCannotShip(_ ships: Shipped, of name: String) throws(PartStopped) {
    do {
      let ignored = try readsNamed(repository: root)
      if !ignored.isEmpty {
        throw Refused(
          "the test step \(name) ships files, and \(containerFile) gives the run \(ignored.joined(separator: " ")) by "
            + "LABEL \(labelOfReads), which git ignores: what it builds from them is named by no tree, so it ships "
            + "none; take \"ships\" out of the step in \(descriptionFile), or the LABEL out of \(containerFile)"
        )
      }
      for path in ships.files where try !gitIgnores(path) {
        throw Refused(
          "the test step \(name) ships \(path), which git does not ignore: a file the tree holds changes the tree "
            + "when the build writes it, so add /\(path) to .gitignore and take it out of the tree, git rm --cached "
            + "\(path)")
      }
    } catch {
      throw PartStopped("\(error)", at: name)
    }
  }

  /// Whether git ignores the path, asked of each folder it is in from the root, then of the path: git asks about no path
  /// past a link, and SwiftPM's .build/release is one. A folder's own pattern (out/) takes a folder named with its last
  /// slash, there or not yet built; a link is asked as a file.
  private func gitIgnores(_ path: String) throws -> Bool {
    let parts = path.split(separator: "/").map(String.init)
    for count in 1...parts.count {
      let prefix = parts.prefix(count).joined(separator: "/")
      let linked = try isLink("\(root)/\(prefix)")
      let asked = count < parts.count && !linked ? "\(prefix)/" : prefix
      let (end, said) = try attemptInOneLog(git(["check-ignore", "--quiet", asked]), in: root)
      if end == .exited(0) { return true }
      guard end == .exited(1) else {
        throw Refused(
          "git cannot tell whether it ignores \(asked), of the shipped \(path): \(said)")
      }
    }
    return false
  }

  /// What the step left of the files it ships, hashed as it passed: refused where one is missing or a folder.
  fileprivate func hashShipped(_ ships: Shipped) throws -> [ShippedFile] {
    try ships.files.map { path in
      guard FileManager.default.fileExists(atPath: "\(root)/\(path)") else {
        throw Refused("it ships \(path), which it did not make: name the files its build leaves")
      }
      if isFolder("\(root)/\(path)") {
        throw Refused(
          "it ships \(path), which is a folder: name each file in it that a deploy takes")
      }
      return ShippedFile(path: path, sha256: try sha256(of: "\(root)/\(path)"))
    }
  }
}

package func seconds(since began: ContinuousClock.Instant) -> Int64 {
  (ContinuousClock.now - began).components.seconds
}

/// The gate's lines list names with spaces between, a part's with its own after a slash, and the record the parts'.
package func nameRefusal(_ name: String, of kind: String) -> String? {
  // by scalars: a mark that combines with a slash makes a Character no slash is equal to
  guard
    name.isEmpty || name.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0 == "/" })
  else { return nil }
  return
    "the \(kind) name \"\(name)\" is empty or holds a space or a slash: join its words with -, as the gate's "
    + "lines list names with spaces between, a part's with its own after a slash"
}

/// Whether what a step builds is named by a path under the repository's root.
func isAPathFromTheRoot(_ path: String) -> Bool {
  !path.isEmpty && !path.hasPrefix("/") && !path.split(separator: "/").contains("..")
}

/// By bytes, as git lists them: a mark that combines with the slash before it makes no other folder.
package func isInside(_ path: String, folder: String) -> Bool {
  var folder = Array(folder.utf8)
  while folder.last == UInt8(ascii: "/") { folder.removeLast() }
  let bytes = Array(path.utf8)
  return bytes == folder
    || (bytes.starts(with: folder) && bytes.dropFirst(folder.count).first == UInt8(ascii: "/"))
}

/// `sinceLastPass` are the last commits every step passed for, one for each counts such a pass was given by, the newest
/// first; none where none is known.
package enum StepsRun: Sendable {
  case all(sinceLastPass: [LastPass])
  /// With `runningAgain` each step named there, as `<part>/<step>`, whatever changed.
  case changed(sinceLastPass: [LastPass], runningAgain: Set<String> = [])
  /// The steps named, as `<part>/<step>`, which failed in a run of all before this one, whose files these are and whose
  /// record is gone. Of the others those with no `"reads"` run too, and each check of a part of which anything runs, as
  /// nothing says who takes what they build.
  case again(steps: Set<String>)
  /// Every step, its time noted for `one-gate reads`.
  case traced(StepsNoted)
  /// Every step, for work under way: nothing is recorded.
  case byHand
}

extension LastPass {
  /// Whether one of `reads` changed since, or what describes the step.
  fileprivate func changedWhatIsRead(by reads: [String]) -> Bool {
    changed.contains { path in
      (reads + [descriptionFile]).contains { isInside(path, folder: $0) }
    }
  }
}

/// `ends` says how the parts that did not pass ended, and `named` those of its words that name a check or a step.
/// `passed` are the steps and the checks that ran and passed, each as `<part>/<name>`; `needARunOfAll` is as
/// `WhereAGateStopped.parts` has it, and so is `isOfAnothersCrash`. `notNoted` are those that a traced run could not note,
/// each as `<part>/<name>`.
package func runParts(
  _ parts: [Part], running: StepsRun, files: [String], root: String = "",
  passes: StepPasses? = nil, say: @escaping (Line) -> Void
) throws -> (
  ends: [String], named: [String], passed: [String], skipped: [String],
  elsewhere: [(name: String, system: GateSystem)],
  shipped: [ShippedFiles], needARunOfAll: Bool, isOfAnothersCrash: Bool, notNoted: [String]
) {
  var notNoted: [String] = []
  var shipped: [ShippedFiles] = []
  var failed: [String] = []
  var passed: [String] = []
  var needARunOfAll = false
  var isOfAnothersCrash = true
  var skipped: [String] = []
  var elsewhere: [(name: String, system: GateSystem)] = []
  var left: [String] = []
  var ends: [String] = []
  var temporaryFolderIsGoneAfter: String?
  for part in parts {
    if let system = part.system, system != .current {
      say(.passed("\(part.name): not run here, as it is left to \(system.rawValue)"))
      elsewhere.append((part.name, system))
      continue
    }
    let steps = Steps(
      of: part, running: running, files: files, root: root, passes: passes,
      temporaryFolderIsGoneAfter: temporaryFolderIsGoneAfter, say: say)
    var stopped: PartStopped?
    do {
      try part.work(steps)
    } catch {
      stopped = error
    }
    temporaryFolderIsGoneAfter = steps.temporaryFolderIsGoneAfter
    for left in steps.saidOfWhatWasLeft { say(.passed("\(part.name): \(left)")) }
    let unremoved = steps.removeFolder()
    // said though a signal ended the run: the folder is left either way
    if let unremoved {
      say(
        .failed("\(part.name): \(unremoved.folder) cannot be removed: \(unremoved.why)"))
      left.append(unremoved.folder)
    }
    // a signal after the part's last step, in a check or a defer, ends the run before the next part
    try refuseIfInterrupted()
    failed += steps.failed
    notNoted += steps.notNoted.map { "\(part.name)/\($0)" }
    passed += steps.passed.map { "\(part.name)/\($0)" }
    if steps.failedForWhatShips || unremoved != nil { needARunOfAll = true }
    if let stopped {
      let failedSteps = steps.failed.map { String($0.dropFirst(part.name.count + 1)) }
      if stopped.at.isEmpty
        || !(stopped.at + failedSteps).allSatisfy(steps.failedForAnothersCrash)
      {
        isOfAnothersCrash = false
      }
      if !stopped.isSaid { say(.failed("\(part.name): \(stopped)")) }
      ends.append(
        "\(stoppedAt) \(stopped.at.map { "\(part.name)/\($0)" }.joined(separator: " "))")
      break
    }
    let (untested, isForWhatShips) = try shippedUntested(
      by: steps, of: part.name, root: root, into: &shipped, say: say)
    failed += untested
    if !(steps.failed + untested).allSatisfy({
      steps.failedForAnothersCrash(String($0.dropFirst(part.name.count + 1)))
    }) {
      isOfAnothersCrash = false
    }
    if isForWhatShips { needARunOfAll = true }
    skipped += steps.skipped.map { "\(part.name)/\($0)" }
    elsewhere += steps.elsewhere.map { ("\(part.name)/\($0.step)", $0.system) }
    if steps.failed.isEmpty, untested.isEmpty, unremoved == nil, !steps.isSkippedWhole {
      say(.passed("\(part.name): \(summary(passed: steps.passed, skipped: steps.skipped))"))
    }
  }
  if !failed.isEmpty {
    ends.append("\(failedAt) \(failed.joined(separator: " "))")
  }
  let named = ends
  ends += left.map { "left \($0), which cannot be removed, for what its line above says" }
  return (
    ends, named, passed, skipped, elsewhere, shipped, needARunOfAll,
    isOfAnothersCrash: isOfAnothersCrash && !ends.isEmpty && !needARunOfAll, notNoted
  )
}

/// The steps of the part whose shipped files no suite of theirs tested as they ship, each said; what the others shipped
/// goes into `shipped`. A suite is a test step of the part, in every run; in a run of all it passed after the step,
/// and the files are as the step left them, and no other step ships the same path. `isForWhatShips` is false where each
/// is told for a suite alone that failed itself, which a run of the steps that failed shows again.
private func shippedUntested(
  by steps: Steps, of part: String, root: String, into shipped: inout [ShippedFiles],
  say: (Line) -> Void
) throws -> (steps: [String], isForWhatShips: Bool) {
  var untested: [String] = []
  var isForWhatShips = false
  for (step, suites) in steps.shipsDeclared {
    let named = suites.filter { !steps.steps.contains($0) }
    if !named.isEmpty {
      say(
        .failed(
          "\(part): \(step) ships files tested by \(named.joined(separator: " ")), which is no test step of \(part): "
            + "name the steps of \(part) that run on them"))
      untested.append("\(part)/\(step)")
    }
  }
  for (made, suites, after) in steps.shipping where !untested.contains("\(part)/\(made.step)") {
    let paths = made.files.map(\.path).joined(separator: " ")
    let notAfter = suites.filter { !steps.passed.dropFirst(after).contains($0) }
    let changed = try made.files.filter { file in
      try sha256(ofWhatIsLeftOf: file.path, in: root) != file.sha256
    }
    let twice = made.files.filter { file in
      shipped.contains { $0.files.contains { $0.path == file.path } }
    }
    let why =
      if !notAfter.isEmpty {
        "tested by \(notAfter.joined(separator: " ")), which did not pass after it in this run: name the steps of "
          + "\(part) that run on them after it"
      } else if !changed.isEmpty {
        "and a later step of \(part) changed \(changed.map(\.path).joined(separator: " ")) after it passed: let no "
          + "step after it write what it ships"
      } else if !twice.isEmpty {
        "and an earlier step ships \(twice.map(\.path).joined(separator: " ")) too: let one step ship each file"
      } else {
        String?.none
      }
    guard let why else {
      shipped.append(made)
      continue
    }
    say(.failed("\(part): \(made.step) ships \(paths) \(why)"))
    untested.append("\(part)/\(made.step)")
    if !changed.isEmpty || !twice.isEmpty
      || !notAfter.allSatisfy({ steps.failed.contains("\(part)/\($0)") })
    {
      isForWhatShips = true
    } else if notAfter.allSatisfy(steps.failedForAnothersCrash) {
      steps.noteAnothersCrash(made.step)
    }
  }
  return (untested, isForWhatShips)
}

/// How an end of a run begins that names the steps that failed, each a word after it.
package let failedAt = "failed at"

/// How one begins that names the checks that ended it.
package let stoppedAt = "stopped at"

package let leftMark = "; left to "

/// The end of a gate's last line, and of its record: what it did not run, by the system it is left to; empty when it left nothing.
package func leftToAnother(_ elsewhere: [(name: String, system: GateSystem)]) -> String {
  guard let system = elsewhere.first?.system else { return "" }
  return "\(leftMark)\(system.rawValue): \(elsewhere.map(\.name).joined(separator: " "))"
}

func summary(passed: [String], skipped: [String]) -> String {
  let said = [
    passed.isEmpty ? nil : "passed \(passed.joined(separator: " "))",
    skipped.isEmpty ? nil : "skipped \(skipped.joined(separator: " "))",
  ].compactMap { $0 }
  return said.isEmpty ? "passed, with no check or test step" : said.joined(separator: "; ")
}
