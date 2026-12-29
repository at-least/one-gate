import Foundation

/// What `one-gate test` was asked by its words that start with `--`.
struct Asked: Equatable {
  var run: Run
  var givesWay = false
  var notes = false
}

enum Run: Sendable, Equatable {
  case all
  case changed
  /// Every step under strace, when each ran noted in the file.
  case traced(to: String)

  /// The flag by which `one-gate reads` starts its own traced run, before the file.
  static let stepsTo = "--steps-to="

  /// The word that has a whole gate's failure noted as its pass is, for a run nobody watches.
  static let unattended = "--unattended"

  /// What `one-gate test`'s words ask for, `--all` for every step and `--give-way` and `--note` beside it. Any other word
  /// is refused, as a mistyped one would run the changed steps unseen.
  static func asked(by arguments: [String]) throws -> Asked {
    let noted = arguments.first { $0.hasPrefix(stepsTo) }.map {
      String($0.dropFirst(stepsTo.count))
    }
    if let unknown = arguments.first(where: {
      !["--all", "--give-way", "--note", unattended].contains($0) && !$0.hasPrefix(stepsTo)
    }) {
      throw noSuchWord(unknown)
    }
    if arguments.contains(unattended), Set(arguments) != ["--all", "--note", unattended] {
      throw Refused(
        "one-gate test takes \(unattended) with --all and --note alone, as it notes how the commit's whole gate ended, a "
          + "failure too, and gives way to nobody: one-gate test --all --note \(unattended)")
    }
    let all = arguments.contains("--all")
    if !all, let alone = arguments.first {
      throw Refused(
        "one-gate test \(alone) is for a run of every step, as --give-way ends one when another run waits for it and "
          + "--note tells of its pass: one-gate test --all \(alone), or one-gate test alone")
    }
    return Asked(
      run: noted.map { .traced(to: $0) } ?? (all ? .all : .changed),
      givesWay: arguments.contains("--give-way"), notes: arguments.contains("--note"))
  }

  private static func noSuchWord(_ word: String) -> Refused {
    Refused(
      "one-gate test takes no \(word): --all runs every step (one-gate test --all), and with none the steps that read a "
        + "change run (one-gate test): \(usage(of: "test"))")
  }
}

/// The version of a release, `6.4.3`. Each snapshot of a branch says the same one, `6.5-dev`, so the commit of Swift it was
/// built from, which it says too, stands after it: a pass of one is none of another's. One that does not say its commit is
/// refused, as nothing would tell a pass of it from one of another snapshot, a machine's own Swift too where a whole run is
/// of the container's, as the machine's other runs are of its own. `command` is what printed it.
func swiftVersion(
  in printed: String, by command: String = "swift --version"
) throws(Refused) -> String? {
  guard let start = printed.range(of: "Swift version ") else { return nil }
  let said = printed[start.upperBound...].prefix { !$0.isNewline }
  guard let version = said.split(separator: " ").first else { return nil }
  guard version.hasSuffix("-dev") else { return String(version) }
  guard let commit = said.firstMatch(of: /Swift ([0-9a-f]+)\)/) else {
    throw Refused(
      "\(command) names a snapshot, \(version), and no commit of Swift it was built from, so a pass of it could not be "
        + "told from one of another snapshot: use a release, or a snapshot whose first line ends as swift.org's do, "
        + "(LLVM <commit>, Swift <commit>), on the PATH, or in \(containerFile) where docker was asked. It printed: \(printed)"
    )
  }
  return "\(version)-\(commit.output.1)"
}

func toolchain(printedBy words: [String] = ["swift", "--version"]) throws -> String {
  // its errors taken too, and dropped where it answers: the Swift of macOS writes its driver's version there, with no
  // newline, and the gate's own output would carry it
  let (end, printed, errors) = try attempt(words)
  guard end == .exited(0) else {
    throw Refused("\(words.joined(separator: " ")) ended with \(end.whatHappened): \(errors)")
  }
  guard let version = try swiftVersion(in: printed, by: words.joined(separator: " ")) else {
    throw Refused(
      "swift --version printed no Swift version, which the record is kept for: \(printed)")
  }
  // a pass on one system says nothing of the other, whose parts differ
  let on = "\(GateSystem.current.rawValue), Swift \(version)"
  // the standard's pass and a whole run's hold for the program that gave them, as what it checks is its own; a step's
  // is of the counts of what runs it (`countsOfSteps`)
  return "\(on), OneGate \(oneGateVersion) (\(try hashOfTheProgram.get()))"
}

/// The seconds git has to fetch or push a note.
let networkBound: Duration = .seconds(120)

/// A push that origin answered and whose ref it did not take, as one that moved since it was fetched or that a hook of its
/// keeps: git push ends with 1 then, and with 128 where origin gave no answer.
struct PushRefused: Error, CustomStringConvertible {
  let description: String
}

extension Repository {
  /// HEAD, nil when the files are not all as it has them.
  func commitOfTheFiles() throws -> String? {
    let (tree, untrusted) = try writeTree()
    guard untrusted == nil, try tree == self.tree(of: "HEAD") else { return nil }
    return try commit("HEAD")
  }

  /// Where a run of all keeps what its steps ship, a folder for each tree and system, beside the records.
  func shippedFolder() throws -> String {
    "\(try read(["rev-parse", "--path-format=absolute", "--git-common-dir"]))/gate-shipped"
  }

  /// Whether `pass` is older than the newest commit of origin's main that HEAD holds, of which origin may have a note.
  func mayHaveANewerPass(than pass: CommitThatPassed?) throws -> Bool {
    guard let shared = try readWhereItPasses(["merge-base", "refs/remotes/origin/main", "HEAD"])
    else { return false }
    guard let pass else { return true }
    return try shared != pass.commit
      && readWhereItPasses(["merge-base", "--is-ancestor", pass.commit, shared]) != nil
  }

  func changed(from tree: String, to other: String) throws -> [String] {
    paths(try read(["diff-tree", "-r", "--name-only", "-z", "--no-renames", tree, other]))
  }

  /// Each file that differs between two trees, as `changed a/x`, `deleted b` or `added c`.
  func changesSaid(from tree: String, to other: String) throws -> [String] {
    let words = paths(
      try read(["diff-tree", "-r", "--name-status", "-z", "--no-renames", tree, other]))
    // git writes the letter of what became of a file, then its path
    return stride(from: 0, to: words.count - 1, by: 2).map { at in
      let became = ["A": "added", "D": "deleted"][words[at]] ?? "changed"
      return "\(became) \(words[at + 1])"
    }
  }

  /// The commit's whole id, nil when `name` names none.
  func commit(_ name: String) throws -> String? {
    try commitNamed(name, whichTells: "whether \(name) is a commit", in: root)
  }

  /// Makes this clone's refs of the notes what origin holds now, one that origin does not have gone: those whose name
  /// begins with one of `beginnings`. They are named by a pattern, as a fetch of one ref that origin does not hold is refused.
  func fetchNotes(
    _ beginnings: [String] = [notesFolder], stoppingAfter bound: Duration = networkBound
  ) throws {
    try read(
      [
        "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--prune", "--refmap=", "origin",
      ] + beginnings.map { "+\($0)*:\($0)*" }, stoppingAfter: bound)
  }

  /// Origin's folder, where it is one of this machine and no address.
  func originThatIsAFolder() throws -> String? {
    guard let origin = try readWhereItPasses(["remote", "get-url", "origin"]) else { return nil }
    let path = origin.hasPrefix("file://") ? String(origin.dropFirst("file://".count)) : origin
    var isFolder: ObjCBool = false
    let whole = path.hasPrefix("/") ? path : "\(root)/\(path)"
    return unsafe FileManager.default.fileExists(atPath: whole, isDirectory: &isFolder)
      && isFolder.boolValue ? path : nil
  }

  func note(of commit: String, in ref: String) throws -> String? {
    try readWhereItPasses(["notes", "--ref=\(ref)", "show", commit])
  }

  /// Git's id of a file as the commit has it, nil where it has none.
  func blob(_ path: String, of commit: String) throws -> String? {
    try readWhereItPasses(["rev-parse", "--verify", "--quiet", "\(commit):\(path)"])
  }

  /// The newest of the `commitsLookedBack` commits before `commit` that has a note in `ref`, nil when none has.
  func newestCommit(with ref: String, before commit: String) throws -> String? {
    paths(
      try read([
        "log", "-z", "--format=%H %N", "--notes=\(ref)", "-n", "\(commitsLookedBack)", commit,
      ])
    )
    .map { $0.split(separator: " ", maxSplits: 1).map(String.init) }
    .first { $0.count == 2 && $0[0] != commit && !$0[1].allSatisfy(\.isWhitespace) }?[0]
  }

  /// The notes in `ref` of HEAD's last `commitsLookedBack` commits that have one, the newest commit's first.
  func notes(in ref: String) throws -> [String] {
    if try commit("HEAD") == nil { return [] }
    return paths(
      try read(["log", "-z", "--format=%N", "--notes=\(ref)", "-n", "\(commitsLookedBack)", "HEAD"])
    )
    .filter { !$0.isEmpty }
  }

  /// Gives the commit the note that `text` makes of the one origin's `ref` has, as last fetched, nil where that is to
  /// stay, pushes it and answers it. It is read from a ref of this run's own and built there, as any fetch of the notes
  /// in this clone moves `ref` meanwhile: a note made of the older one would take the place of the newer. It throws
  /// `PushRefused` where origin answered and did not take it, as when origin's has moved.
  @discardableResult
  func pushNote(
    of commit: String, to ref: String, say: (Line) -> Void, _ text: (_ noted: String?) -> String?
  ) throws -> String? {
    let own = "refs/notes/gate-unpushed/\(UUID().uuidString)"
    // before anything writes it: the wait for a git that wrote it throws where a signal came
    defer { deleteAWrittenRef(own, in: root, say: say) }
    if let fetched = try readWhereItPasses(["rev-parse", "--verify", "--quiet", ref]) {
      try read(["update-ref", own, fetched])
    }
    guard let wanted = text(try note(of: commit, in: own)) else { return nil }
    try read(["notes", "--ref=\(own)", "add", "--force", "--message", wanted, commit])
    do {
      try read(["push", "--quiet", "origin", "\(own):\(ref)"], stoppingAfter: networkBound)
    } catch let error as Refused where error.end == .exited(1) {
      throw PushRefused(description: error.description)
    }
    return wanted
  }
}

/// Seconds that git is given to delete a ref, one small file, for whose lock it waits `refLockWaitedFor` at the most.
private let refDeletedWithin: Duration = .seconds(60)

/// Deletes the ref a note was built in once it is pushed or given up, and says where it is left (`tellOfWhatIsLeft`). Git
/// refuses none that was never written.
func deleteAWrittenRef(_ ref: String, in root: String, say: (Line) -> Void) {
  let end = attemptOfACleanup(
    gitThatWritesRefs(["update-ref", "-d", ref]), in: root, stoppingAfter: refDeletedWithin)?.end
  if end != .exited(0) {
    tellOfWhatIsLeft(
      "the ref \(ref) of \(root): git update-ref -d \(ref) deletes it", say: say)
  }
}

/// The files of a repository as a run began, by which it says at its end which of them changed meanwhile: what it says is
/// then of no one tree. That is told alone, and the run ends as it did.
struct FilesAsARunBegan {
  private let repository: Repository
  let look: LookAtTheFiles

  init(in folder: String) throws {
    repository = try Repository(holding: folder)
    look = try repository.writeTree()
  }

  /// `last` is the look the run ended with, nil where it had none. Where git cannot be trusted with the files that is said,
  /// as none is compared. Nothing is said after a signal, whose own line is the last.
  func sayWhichChanged(asOf last: LookAtTheFiles? = nil, _ say: (Line) -> Void) {
    if interruptingSignal != nil { return }
    let notTold = "gate: whether files changed while it ran is not known, as"
    if let untrusted = look.untrustedBecause { return say(.passed("\(notTold) \(untrusted)")) }
    do {
      let (now, untrustedNow) = try last ?? repository.writeTree()
      if let untrustedNow { return say(.passed("\(notTold) \(untrustedNow) since it began")) }
      if now == look.id { return }
      say(
        .passed(
          "gate: files changed while it ran, so what it says is of no one tree: "
            + (try repository.changesSaid(from: look.id, to: now)).joined(separator: ", ")))
    } catch {
      if interruptingSignal != nil { return }
      say(.passed("\(notTold) git gives no answer: \(error)"))
    }
  }
}

func runGate(
  _ parts: [Part], repository: String, run: Run, secondTry: SecondTry? = nil,
  since began: FilesAsARunBegan? = nil,
  say: @escaping (Line) -> Void = say
) -> Int32 {
  do {
    if let why = parts.lazy.compactMap({ nameRefusal($0.name, of: "part") }).first {
      throw Refused(why)
    }
    let repository = try Repository(holding: repository)
    let status =
      switch run {
      case .all: try runAll(parts, in: repository, secondTry: secondTry, say: say)
      case .changed where secondTry?.isInANewContainer == true:
        try runAgain(parts, in: repository, secondTry: secondTry, since: began, say: say)
      case .changed:
        try runChanged(parts, in: repository, secondTry: secondTry, since: began, say: say)
      case .traced(let file): try runTraced(parts, in: repository, notedIn: file, say: say)
      }
    // a signal while the pass was recorded is an end of the run too
    try refuseIfInterrupted()
    return status
  } catch {
    if let status = interruptedStatus { return status }
    began?.sayWhichChanged(say)
    say(.failed("gate: \(saidOfAnEnd(by: error))"))
    if case .traced(let noted) = run { TracedEnd.write(refusal: error, beside: noted, say: say) }
    return 1
  }
}

private func runTraced(
  _ parts: [Part], in repository: Repository, notedIn file: String, say: @escaping (Line) -> Void
) throws -> Int32 {
  let files = try repository.files()
  let ran = try runParts(
    parts, running: .traced(StepsNoted(file: file)), files: files, root: repository.root, say: say)
  // a program a step left running keeps strace from its end, so the run says its own
  try TracedEnd(ends: ran.ends, notNoted: ran.notNoted).write(beside: file)
  return ran.ends.isEmpty ? 0 : 1
}

/// Why a run records no pass of the whole nor of a step, and goes by none recorded, so that every step runs; nil where it
/// does both. Under a tracer a program may end otherwise, and a test that starts a tracer of its own skips, so a pass
/// there would have the next run skip a step whose tests did not all run. The run that `one-gate reads` starts is
/// `runTraced`, which has no record to keep from.
///
/// `fix` ends the line that says why, "" where `why` holds what mends it.
private func whyNoPassIsRecorded(
  _ untrusted: UntrustedTree?
) throws -> (why: String, fix: String)? {
  if let untrusted { return ("\(untrusted)", "") }
  return try tracerOfThisGate().map {
    (
      "this process is traced by \($0), and tests may skip or end otherwise under a tracer",
      "; run it where nothing traces it to have its passes recorded"
    )
  }
}

private func runAll(
  _ parts: [Part], in repository: Repository, secondTry: SecondTry?, say: @escaping (Line) -> Void
) throws -> Int32 {
  let names = parts.map(\.name).joined(separator: " ")
  let (tree, untrusted) = try repository.writeTree()
  if let (why, fix) = try whyNoPassIsRecorded(untrusted) {
    say(.passed("gate: no record is read or written, as \(why)\(fix)"))
    guard
      let (_, shipped) = try passed(
        parts, in: repository, named: names, since: [], passes: nil, say: say)
    else { return 1 }
    if !shipped.isEmpty {
      say(.passed("gate: \(notKept(shipped)), as no pass of this run is recorded"))
    }
    return 0
  }
  let on = try toolchain()
  let entry = entry(of: parts.map(\.name), on: on)
  let record = try repository.recordFile(of: tree)
  let again = try shippedFromAnotherCommit(in: repository, tree: tree, say: say)
  if try alreadyPassed(
    names, on: on, tree: tree, record: record, entry: entry, again: again, secondTry: secondTry,
    say: say)
  {
    return 0
  }
  secondTry?.sayWhatItIs(say)
  let versions = VersionsOfTools(root: repository.root)
  let tools = try versions.here(toolsRunHere(by: parts))
  let since = try repository.whatChanged(
    since: repository.lookForPasses(
      of: parts.map(\.name), on: on, servingEach: kindsRunHere(by: parts), with: tools), to: tree)
  let passes = try StepPasses(
    of: tree, in: repository, on: systemAndSwift(of: on), asking: versions,
    program: try hashOfTheProgram.get(),
    recordingPasses: secondTry == nil)
  let allPassed = try passed(
    parts, in: repository, named: names, since: since, passes: passes, say: say)
  keep(passes, say: say)
  guard let (elsewhere, shipped) = allPassed else { return 1 }
  do {
    let (now, untrustedNow) = try repository.writeTree()
    let keptNone = shipped.isEmpty ? "" : ", and \(notKept(shipped))"
    // the files were git's to hold as the run began, so what they are now is what a step made of them
    if haveFilesChanged(since: tree, now: now, untrustedBecause: untrustedNow) {
      sayToTheStarter(.afterItsLastPart(.filesChanged), say: say)
    }
    if let untrustedNow {
      say(
        .passed(
          "gate: the pass is recorded for no tree\(keptNone), as \(untrustedNow) since it began"))
      return 0
    }
    guard now == tree else {
      let files = try repository.changed(from: tree, to: now)
      say(
        .passed(
          "gate: the pass is recorded for no tree\(keptNone), as files changed while it ran: "
            + files.joined(separator: " ")))
      return 0
    }
    if secondTry != nil {
      // looked at though none is kept, as else a commit whose shipped files a later part writes would pass here
      if try haveChanged(shipped, in: repository, say: say) {
        sayToTheStarter(.afterItsLastPart(.shippedFilesChanged), say: say)
        say(
          .failed(
            "gate: every part passed, and that is no pass, as \(StopAfterTheParts.shippedFilesChanged.rawValue): let no "
              + "later part write what a step ships"))
        return 1
      }
      say(
        .passed(
          "gate: every part passed, and the pass is not recorded\(keptNone), as \(SecondTry.whyNoPassIsRecorded)"
        ))
      return 0
    }
    // before the record, so that a keep that fails leaves the tree to run again
    if !shipped.isEmpty {
      do {
        try keepShipped(shipped, of: repository, tree: tree, entry: entry, say: say)
      } catch {
        if interruptingSignal != nil { throw error }
        if try haveChanged(shipped, in: repository, say: say) {
          sayToTheStarter(.afterItsLastPart(.shippedFilesChanged), say: say)
        }
        say(
          .failed(
            "gate: every part passed, and the pass is not recorded, as "
              + "\(shipped.flatMap(\.files).map(\.path).joined(separator: " ")) cannot be kept for one-gate shipped: \(error)"
          ))
        return 1
      }
    }
    let ofTools = saidOfTools(tools.written)
    if ofTools.leftOut > 0 {
      say(
        .passed(
          "gate: the pass leaves out \(ofTools.leftOut) of the \(tools.written.count) tools its steps ran with, as its line "
            + "names \(bytesOfToolsAtMost) bytes of them at most: a step of one left out runs again where no pass of its own "
            + "is kept"))
    }
    try add(entry + ofTools.said + leftToAnother(elsewhere), toRecord: record)
    sayToTheStarter(.onceItsPassWasRecorded, say: say)
    tellOfTheRecord("every part, for the tree \(tree)")
  } catch {
    // a signal is no failure to record: the gate ends with it
    if interruptingSignal != nil { throw error }
    say(
      .passed(
        "gate: the pass is recorded for no tree, as recording it failed: \(error)"
          + (shipped.isEmpty
            ? ""
            : "; one-gate shipped gives none of what its steps shipped, as it is no recorded run's")
      )
    )
    return 0
  }
  say(.passed("gate: recorded for the tree \(tree)"))
  return 0
}

/// The line that says the files shipped are not kept, so that `one-gate shipped` gives none.
func notKept(_ shipped: [ShippedFiles]) -> String {
  "\(shipped.flatMap(\.files).map(\.path).joined(separator: " ")) not kept, so one-gate shipped gives none of them"
}

/// Whether nothing is to run, as `record` holds `entry`, a pass of every step for the files as they are, and no other
/// commit's shipped files are to be built again (`again` says why they are, and the steps run); each said, and the first
/// to the program that started this gate too. In a second try a pass from before the first is none (`SecondTry`).
func alreadyPassed(
  _ names: String, on: String, tree: String, record: String, entry: String, again: String?,
  secondTry: SecondTry?, say: (Line) -> Void
) throws -> Bool {
  let before = secondTry?.linesNotCounted(of: tree) ?? 0
  guard try passRecorded(in: record, for: entry, after: before) != nil else { return false }
  if let again {
    say(.passed("gate: \(names) passed on \(on) for the tree \(tree), and \(again)"))
    return false
  }
  say(
    .passed(
      "gate: \(names) already passed on \(on) for the tree \(tree), so nothing ran: delete \(record) to run "
        + "them again"))
  sayToTheStarter(.atARecordedPass, say: say)
  return true
}

/// The toolchain of a whole run here that this clone recorded for the files as they are, where nothing is to run, which
/// is said; nil where the steps are to run, and where they run again for what they ship, that is said. It is asked before
/// a container is begun, as its image takes minutes to build, so a pass of any Swift counts, where the container's file,
/// which is among the files, fixes the Swift. Where it does not (`whatFixesNoSwift`), that is said, and `runInAContainer`
/// looks for a pass of the image's own Swift once it is built.
func passedInAnEarlierRun(
  _ names: [String], in repository: Repository, secondTry: SecondTry?, say: (Line) -> Void
) throws -> String? {
  let (tree, untrusted) = try repository.writeTree()
  guard untrusted == nil,
    let pass = try recordedPass(of: names, repository: repository.root, secondTry: secondTry)
  else { return nil }
  let again = try shippedFromAnotherCommit(in: repository, tree: tree, say: say)
  // where the steps run again for what they ship, they do so whatever Swift the image has
  if again == nil, let open = try whatFixesNoSwift(repository: repository.root) {
    say(
      .passed(
        "gate: \(names.joined(separator: " ")) passed on \(pass.on) for the tree \(tree), and \(open) fixes no Swift, so "
          + "the image is built and asked for its Swift, and nothing more runs where a pass of that one is recorded"
      ))
    return nil
  }
  let passed = try alreadyPassed(
    names.joined(separator: " "), on: pass.on, tree: tree,
    record: try repository.recordFile(of: tree), entry: entry(of: names, on: pass.on),
    again: again, secondTry: secondTry, say: say)
  return passed ? pass.on : nil
}

/// The last line of a run whose parts did not pass, and before it the same for the program that started it. Of `ends`
/// those that name no check and no step, which `stopped` lacks, are the folders the parts left. `needARunOfAll` is as
/// `WhereAGateStopped.parts` has it, and so is `isOfAnothersCrash`.
private func sayTheEnds(
  _ ends: [String], naming stopped: [String], needARunOfAll: Bool, isOfAnothersCrash: Bool,
  say: (Line) -> Void
) {
  sayToTheStarter(
    stopped.isEmpty
      ? .afterItsLastPart(.folderLeft)
      : .parts(stopped, needARunOfAll: needARunOfAll, isOfAnothersCrash: isOfAnothersCrash),
    say: say
  )
  say(.failed("gate: \(ends.joined(separator: "; "))"))
}

/// Writes where the gate stopped for the program that started it: where that cannot be written, it is said, and the run
/// ends as it would.
private func sayToTheStarter(_ stopped: WhereAGateStopped, say: (Line) -> Void) {
  do {
    try stopped.writeForTheStarter()
  } catch {
    say(
      .failed(
        "gate: where it stopped cannot be written for the program that started it, which then knows of no step: \(error)"
      ))
  }
}

/// Whether a file that shipped is no more the one that passed, as a later part wrote or deleted it: what keeps it from
/// being kept is else the machine's, as a full disk is. It throws for a signal alone: where the files cannot be read
/// again, that is said, and none is taken for changed.
private func haveChanged(
  _ shipped: [ShippedFiles], in repository: Repository, say: (Line) -> Void
) throws -> Bool {
  do {
    return try shipped.flatMap(\.files).contains { file in
      try sha256(ofWhatIsLeftOf: file.path, in: repository.root) != file.sha256
    }
  } catch {
    if interruptingSignal != nil { throw error }
    say(
      .failed(
        "gate: what is left of the files shipped cannot be read, so whether a later part wrote them is not known: \(error)"
      ))
    return false
  }
}

/// What was left to the other system when every part passed; nil when one failed.
private func passed(
  _ parts: [Part], in repository: Repository, named names: String,
  since: [LastPass], passes: StepPasses?, say: @escaping (Line) -> Void
) throws -> (elsewhere: [(name: String, system: GateSystem)], shipped: [ShippedFiles])? {
  let ran = try runParts(
    parts, running: .all(sinceLastPass: since), files: try repository.files(),
    root: repository.root,
    passes: passes, say: say)
  guard ran.ends.isEmpty else {
    sayTheEnds(
      ran.ends, naming: ran.named, needARunOfAll: ran.needARunOfAll,
      isOfAnothersCrash: ran.isOfAnothersCrash, say: say)
    return nil
  }
  let here = parts.filter { part in !ran.elsewhere.contains { $0.name == part.name } }.map(\.name)
  say(
    .passed(
      "gate: every part run here passed, none of its steps skipped: \(here.joined(separator: " "))"
        + leftToAnother(ran.elsewhere)))
  return (ran.elsewhere, ran.shipped)
}

/// A step whose end is not recorded is said, and no failure.
/// Answers the look at the files it took, if any.
@discardableResult
private func keep(_ passes: StepPasses, say: (Line) -> Void) -> LookAtTheFiles? {
  do {
    return try passes.record()
  } catch {
    if interruptingSignal == nil {
      say(
        .passed(
          "gate: how a step ended is not recorded, so one that passed runs again, and one that failed may be skipped by a "
            + "pass of before: \(error)"))
    }
    return nil
  }
}

/// The beginning of the line of a whole run's pass, `Linux, Swift 6.4.3, OneGate 0.45.1 (0123456789ab), every step 1, run 1: server`. It is
/// of the program that gave it, and holds the counts as well, by which a step is skipped under a later one
/// (`LineOfAPass`). The tools its steps ran with follow it, then what it left to another system.
func entry(
  of names: [String], on toolchain: String, counts: CountsWritten = countsOfSteps.written
) -> String {
  "\(toolchain), \(counts): \(names.joined(separator: " "))"
}

func add(_ line: String, toRecord file: String) throws {
  try append(line, to: file)
}

/// The lines of a tree's record, none where it has none: what each run that passed added at its end.
func linesOfARecord(_ record: String) throws -> [String] {
  guard FileManager.default.fileExists(atPath: record) else { return [] }
  return try textOfAll(ofFile: record).split(separator: "\n").map(String.init)
}

func recordHolds(_ record: String, entry: String) throws -> Bool {
  try linesOfARecord(record).contains(entry)
}

/// The newest line of a run of all for `entry` after the first `lines` of the record, which ends with what that run left
/// to the other system; nil when there is none.
func passRecorded(in record: String, for entry: String, after lines: Int = 0) throws -> String? {
  try linesOfARecord(record).dropFirst(lines).last { isPass($0, of: entry) }
}

/// The line of a tree's record that says its files met the standard of this OneGate with the toolchain: one of
/// another version is no pass, as a new OneGate may hold the files to more.
func standardEntry(on toolchain: String) -> String {
  "\(toolchain): the standard of OneGate \(oneGateVersion)"
}

/// A line of this clone's record, or the start or the whole of the one looked for there, as a whole run of this machine
/// is found by it: on Linux without its Swift, as the run is in a container, whose Swift is its image's and may be another than the machine's.
func ofAWholeRunHere(_ line: String) -> String {
  GateSystem.current == .linux
    ? line.replacing(#/, Swift [^,]+/#, with: "", maxReplacements: 1) : line
}

/// The lines of a tree's record that are passes of a whole run here (`ofAWholeRunHere`) with the toolchain, which hold
/// counts where the standard's pass has none, the first `lines` left out.
func runsOfAll(in record: String, on toolchain: String, after lines: Int = 0) throws -> [String] {
  try linesOfARecord(record).dropFirst(lines)
    .filter {
      ofAWholeRunHere($0).hasPrefix("\(ofAWholeRunHere(toolchain)), \(CountsWritten.beginning)")
    }
}

/// Whether a line of a record, or a note, is of a run of all for `entry`, whatever tools it names and whatever it left to
/// the other system. An image's tools may be others than the machine's, and a run of all is one of the files, whose
/// container's file is among them.
func isPass(_ line: String, of entry: String) -> Bool {
  line == entry || line.hasPrefix("\(entry); ")
}

/// What a run of all recorded of the parts asked for.
package struct RecordedPass: Equatable, Sendable {
  /// The system, the Swift and the OneGate it passed on, as its record has them.
  package let on: String
  /// What that run left to the other system and nobody ran here: a part by its name, a step as `<part>/<step>`.
  package let leftToTheOtherSystem: [String]
}

/// The pass of the parts named that a run of all recorded on this system for the files as they are; nil when there is none. What it left to the other system
/// did not pass here: a release of it asks there, or `one-gate passed`. On Linux a pass of any Swift counts
/// (`ofAWholeRunHere`), and `on` says which it was: where the container's file fixes none (`whatFixesNoSwift`), it is of
/// the Swift of its day, as the image alone tells today's.
package func recordedPass(
  of names: [String], repository: String
) throws -> RecordedPass? {
  try recordedPass(of: names, repository: repository, secondTry: nil)
}

/// The same, where in a second try a pass from before the first is none.
private func recordedPass(
  of names: [String], repository: String, secondTry: SecondTry?
) throws -> RecordedPass? {
  if let why = names.lazy.compactMap({ nameRefusal($0, of: "part") }).first { throw Refused(why) }
  let repository = try Repository(holding: repository)
  let (tree, untrusted) = try repository.writeTree()
  if let untrusted {
    throw Refused(
      "no pass is recorded for the files of \(repository.root), as \(untrusted): no run records one until "
        + "that is mended")
  }
  let on = try toolchain()
  let entry = ofAWholeRunHere(entry(of: names, on: on))
  let passes = try runsOfAll(
    in: try repository.recordFile(of: tree), on: on,
    after: secondTry?.linesNotCounted(of: tree) ?? 0)
  guard let pass = passes.last(where: { isPass(ofAWholeRunHere($0), of: entry) }) else {
    return nil
  }
  return RecordedPass(
    on: String(
      pass[..<(pass.range(of: ", \(CountsWritten.beginning)")?.lowerBound ?? pass.endIndex)]),
    leftToTheOtherSystem: leftToTheOther(in: pass))
}

/// Makes the file, empty, where none is; one another process made in the meantime is kept as it is.
func createIfMissing(_ path: String) throws {
  try FileManager.default.createDirectory(
    at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
  let descriptor = unsafe openUninterrupted(path, O_WRONLY | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    throw Refused("cannot open \(path): \(systemsWords())")
  }
  close(descriptor)
}

/// How many of HEAD's commits are read for a pass of every step or a note, newest first: more than a clone sees between
/// two runs of all, and few enough that git log reads them in a moment.
let commitsLookedBack = 1000

/// Origin's notes are fetched where they may tell of a newer pass than this clone knows, some two seconds: a pass of
/// GitHub's run is in no clone's record.
private func lookForPassesFetchingNotes(
  of parts: [Part], on toolchain: String, with tools: ToolsHere, in repository: Repository,
  say: (Line) -> Void
) throws -> LookForPasses {
  let (names, kinds) = (parts.map(\.name), kindsRunHere(by: parts))
  let known = try repository.lookForPasses(
    of: names, on: toolchain, servingEach: kinds, with: tools)
  guard try repository.mayHaveANewerPass(than: known.servingEachStep) else { return known }
  do {
    try repository.fetchNotes(stoppingAfter: .seconds(20))
  } catch {
    try refuseIfInterrupted()
    say(
      .passed(
        "gate: origin's notes of passes are not fetched, so those fetched before count: \(error)"))
    return known
  }
  return try repository.lookForPasses(of: names, on: toolchain, servingEach: kinds, with: tools)
}

private func runChanged(
  _ parts: [Part], in repository: Repository, secondTry: SecondTry?,
  since began: FilesAsARunBegan?, say: @escaping (Line) -> Void
) throws -> Int32 {
  let files = try repository.files()
  let (tree, untrusted) = try repository.writeTree()
  let unrecorded = try whyNoPassIsRecorded(untrusted)
  let on = try toolchain()
  let entry = entry(of: parts.map(\.name), on: on)
  let versions = VersionsOfTools(root: repository.root)
  let look = try lookForPassesFetchingNotes(
    of: parts, on: on, with: versions.here(toolsRunHere(by: parts)), in: repository, say: say)
  let pass = look.servingEachStep
  // from the last pass, so commits made after it with no run of their own (a merge, a stage committed on main) are
  // changed too
  let since = try repository.whatChanged(since: look, to: tree)
  if unrecorded == nil,
    try alreadyPassed(
      parts.map(\.name).joined(separator: " "), on: on, tree: tree,
      record: try repository.recordFile(of: tree), entry: entry,
      // one-gate test keeps no shipped files
      again: nil, secondTry: secondTry, say: say)
  {
    began?.sayWhichChanged(say)
    return 0
  }
  secondTry?.sayWhatItIs(say)
  let failed = secondTry?.steps ?? []
  // of files git cannot be trusted with, one may have changed unseen, and under a tracer a pass is asked for anew
  if let (why, fix) = unrecorded {
    say(.passed("gate: no pass is recorded, as \(why), so every test step runs\(fix)"))
  } else if pass == nil {
    say(
      .passed(
        "gate: no commit of \(look.among) has every step passed for it on this system"
          + (look.saidOfTheLastBefore.map {
            "\($0): a step goes by the newest commit whose pass has its counts and tools, that one or one before it, and "
              + "each other"
          } ?? ", so each test step")
          + " runs that has not passed for the files it reads, whatever changed"
      ))
  }
  let passes =
    unrecorded == nil
    ? try StepPasses(
      of: tree, in: repository, on: systemAndSwift(of: on), asking: versions,
      program: try hashOfTheProgram.get(),
      recordingPasses: secondTry == nil)
    : nil
  let last: String
  if let pass {
    let commit = pass.commit.prefix(12)
    last =
      pass.after == 0
      ? "\(commit), HEAD, is the last commit every step passed for"
      : "\(pass.after) commits since \(commit), the last one every step passed for"
  } else {
    // the steps that ran are why this line is read, so it says that it is of the time before them
    last =
      "before this run no commit of \(look.among) had every step passed for it on this system"
      + (look.saidOfTheLastBefore ?? "")
  }
  return try runSteps(
    of: parts,
    running: unrecorded == nil
      ? .changed(sinceLastPass: since, runningAgain: Set(failed)) : .all(sinceLastPass: []),
    whichFailedBefore: failed, files: files, in: repository, passes: passes, since: began,
    endingWith: last, say: say)
}

/// The second try of the steps that failed in a container, in a new one (`SecondTry.isInANewContainer`). No pass is looked
/// for, as the machine did that, and this copy of the clone has none of the first try's.
private func runAgain(
  _ parts: [Part], in repository: Repository, secondTry: SecondTry?, since began: FilesAsARunBegan?,
  say: @escaping (Line) -> Void
) throws -> Int32 {
  let failed = secondTry?.steps ?? []
  let (tree, untrusted) = try repository.writeTree()
  secondTry?.sayWhatItIs(say)
  let unrecorded = try whyNoPassIsRecorded(untrusted)
  if let (why, fix) = unrecorded {
    say(.passed("gate: which steps fail is not recorded, as \(why)\(fix)"))
  }
  let passes =
    unrecorded == nil
    ? try StepPasses(
      of: tree, in: repository, on: systemAndSwift(of: try toolchain()),
      asking: VersionsOfTools(root: repository.root), program: try hashOfTheProgram.get(),
      recordingPasses: false)
    : nil
  return try runSteps(
    of: parts, running: .again(steps: Set(failed)), whichFailedBefore: failed,
    files: try repository.files(), in: repository, passes: passes, since: began,
    endingWith: "each step that failed in the first try passed", say: say)
}

/// Runs the parts as `running` says, records how their steps ended and says how the run did, by a last line that ends with
/// `last` where it passed: no pass where one of the steps `failed` did not run.
private func runSteps(
  of parts: [Part], running: StepsRun, whichFailedBefore failed: [String], files: [String],
  in repository: Repository, passes: StepPasses?, since began: FilesAsARunBegan?,
  endingWith last: String, say: @escaping (Line) -> Void
) throws -> Int32 {
  let ran = try runParts(
    parts, running: running, files: files, root: repository.root, passes: passes, say: say)
  let lookAtTheFiles = passes.flatMap { keep($0, say: say) }
  // before the last line, which names the steps that failed
  began?.sayWhichChanged(asOf: lookAtTheFiles, say)
  guard ran.ends.isEmpty else {
    sayTheEnds(
      ran.ends, naming: ran.named, needARunOfAll: ran.needARunOfAll,
      isOfAnothersCrash: ran.isOfAnothersCrash, say: say)
    return 1
  }
  // as of a description that a step wrote anew: that is an error of the run's, which says nothing of the commit
  let notRun = failed.filter { !ran.passed.contains($0) }
  guard notRun.isEmpty else {
    say(
      .failed(
        "gate: \(notRun.joined(separator: " ")) failed in the first try and did not run in this one, as no part has such "
          + "a step now, so whether it passes is not known"))
    return 1
  }
  say(
    .passed(
      "\(beginningOfTheLastLineOfAPassedRun(skipping: ran.skipped))\(leftToAnother(ran.elsewhere)); \(last)"
    ))
  return 0
}

/// The last line of `one-gate test` where it ran its steps and passed begins so; the refusal of a `Gate:` that names the
/// command alone (Trailers.swift) quotes it as the line to write.
func beginningOfTheLastLineOfAPassedRun(skipping skipped: [String]) -> String {
  "gate: passed, "
    + (skipped.isEmpty
      ? "every test step ran"
      : "skipped \(skipped.joined(separator: " ")), each for the reason on its line")
}
