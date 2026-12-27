import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

private let unit = Part("clean") { (steps) throws(PartStopped) in
  try steps.step("unit") {}
}

private let unitRan = Line.passed("clean: unit passed (0s)")

/// The status and the lines of a run, each as `withoutTheMachine` gives it.
private func gateIn(_ parts: [Part], in folder: String, _ run: Run) -> (status: Int32, said: [Line])
{
  var said: [Line] = []
  let status = runGate(parts, repository: folder, run: run) { said.append(withoutTheMachine($0)) }
  return (status, said)
}

private func ranUnit(in folder: String) -> Bool {
  gateIn([unit], in: folder, .all).said.contains(unitRan)
}

/// A step no run on this system makes is never read as one that passed.
@Test func whatIsLeftToTheOtherSystemIsNamedInTheLastLineOfEachRun() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let app = Part("app", on: other) { _ in Issue.record("the part ran") }
  let here = Part("here") { (steps) throws(PartStopped) in
    try steps.step("unit", on: .current) {}
    try steps.step("screens", on: other, reads: ["a"]) { Issue.record("the step ran") }
  }
  try inRepository(["a/x": "1"]) { folder in
    let left = "; left to \(other.rawValue): here/screens app"
    let changed = gateIn([here, app], in: folder, .changed)
    #expect(changed.status == 0)
    #expect(
      changed.said.contains(
        .passed("here: screens not run here, as it is left to \(other.rawValue)")))
    #expect(changed.said.contains(.passed("app: not run here, as it is left to \(other.rawValue)")))
    #expect(changed.said.last.map { "\($0)".contains("every test step ran\(left); ") } == true)
    let all = gateIn([here, app], in: folder, .all)
    #expect(
      all.said.contains(
        .passed("gate: every part run here passed, none of its steps skipped: here\(left)")))
    // it passed here, so it is not run here again
    #expect(
      gateIn([here, app], in: folder, .all).said.last.map { "\($0)" }?.contains("nothing ran")
        == true)
  }
}

@Test func aTreeThatPassedIsNotGatedAgainUntilAFileChanges() throws {
  try inRepository(["a/x": "1"]) { folder in
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    let first = gateIn([unit], in: folder, .all)
    #expect(first.status == 0)
    #expect(first.said.contains(unitRan))
    #expect(
      first.said.contains(
        .passed("gate: every part run here passed, none of its steps skipped: clean")))
    #expect(first.said.last == .passed("gate: recorded for the tree \(tree)"))
    let again = gateIn([unit], in: folder, .all)
    #expect(again.status == 0)
    #expect(!again.said.contains(unitRan))
    #expect(again.said.last.map { "\($0)".contains("already passed on") } == true)

    // an uncommitted file is part of the tree, and its commit has the tree that passed
    try write(["b/y": "2"], in: folder)
    #expect(ranUnit(in: folder))
    #expect(try gitAnswer(["status", "--porcelain"], in: folder) == "?? b/")
    try commit("second", in: folder)
    #expect(!ranUnit(in: folder))

    try FileManager.default.removeItem(atPath: "\(folder)/a/x")
    #expect(ranUnit(in: folder))

    let more = Part("more") { (steps) throws(PartStopped) in
      try steps.step("unit") {}
    }
    #expect(
      gateIn([unit, more], in: folder, .all).said.contains(.passed("more: unit passed (0s)")))
  }
}

@Test func anIgnoredFileIsNoPartOfTheTree() throws {
  try inRepository([".gitignore": "*.log\n"]) { folder in
    #expect(ranUnit(in: folder))
    try write(["run.log": "noise"], in: folder)
    #expect(!ranUnit(in: folder))
  }
}

@Test func aWorktreeOrASubfolderOfTheCloneReadsTheSameRecord() throws {
  try inRepository(["a/x": "1"]) { folder in
    #expect(ranUnit(in: folder))
    #expect(!ranUnit(in: "\(folder)/a"))
    let worktree = "\(folder)/../worktree"
    try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
    #expect(!ranUnit(in: worktree))
  }
}

@Test func aTreeThatMayNotHoldTheFilesAsTheyAreIsNeitherReadNorRecorded() throws {
  for flag in ["--assume-unchanged", "--skip-worktree"] {
    try inRepository(["a/x": "1"]) { folder in
      try git(["update-index", flag, "a/x"], in: folder)
      #expect(ranUnit(in: folder))
      let again = gateIn([unit], in: folder, .all)
      #expect(again.said.contains(unitRan))
      #expect(
        again.said.first
          == .passed(
            "gate: no record is read or written, as git is told to take a/x as unchanged (assume-unchanged or "
              + "skip-worktree; undone by git update-index --no-assume-unchanged --no-skip-worktree a/x)"
          ))
    }
  }
}

private func withInnerRepository(tracked: Bool, _ work: (String, String) throws -> Void) throws {
  try inRepository(["a/x": "1"]) { folder in
    let inner = "\(folder)/inner"
    try FileManager.default.createDirectory(atPath: inner, withIntermediateDirectories: false)
    try git(["init", "--quiet", "--initial-branch=main"], in: inner)
    try write(["f": "1"], in: inner)
    try commit("inner", in: inner)
    if tracked { try commit("holds inner", in: folder) }
    try work(folder, inner)
  }
}

@Test func aRepositoryInsideTheFilesMakesTheTreeUntrusted() throws {
  for tracked in [true, false] {
    try withInnerRepository(tracked: tracked) { folder, inner in
      #expect(ranUnit(in: folder))
      try write(["f": "2"], in: inner)
      let again = gateIn([unit], in: folder, .all)
      #expect(again.said.contains(unitRan))
      #expect(
        again.said.first
          == .passed(
            "gate: no record is read or written, as inner is a repository inside the files, whose files no tree "
              + "holds (where a tool left it, remove it: rm -rf inner; where it is to stay, ignore it in .gitignore)"
          ))
    }
  }
}

@Test func aRepositoryInsideTheFilesWithNoCommitMakesTheTreeUntrusted() throws {
  try inRepository(["a/x": "1"]) { folder in
    let inner = "\(folder)/inner"
    try FileManager.default.createDirectory(atPath: inner, withIntermediateDirectories: false)
    try git(["init", "--quiet", "--initial-branch=main"], in: inner)
    try write(["f": "1"], in: inner)
    let first = gateIn([unit], in: folder, .all)
    #expect(first.status == 0)
    #expect(
      first.said.first.map {
        "\($0)".contains("no record is read or written, as git cannot add every file to the tree: ")
      } == true)
    #expect(ranUnit(in: folder))
  }
}

@Test func aPassIsRecordedForTheSwiftThatRanItAndAnotherSwiftRunsItAgain() throws {
  try inRepository(["a/x": "1"]) { folder in
    #expect(ranUnit(in: folder))
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    let record = "\(folder)/.git/gate-records/\(tree)"
    let line = try String(contentsOfFile: record, encoding: .utf8)
    let printed = try answer(["swift", "--version"])
    let version = try #require(
      printed.split(separator: " ").drop { $0 != "version" }.dropFirst().first)
    #expect(line.contains(", Swift \(version), OneGate \(oneGateVersion) ("))
    try line.replacingOccurrences(of: "Swift \(version)", with: "Swift 0.0").write(
      toFile: record, atomically: true, encoding: .utf8)
    #expect(ranUnit(in: folder))
  }
}

@Test func aGateThatFailedRecordsNothing() throws {
  try inRepository(["a/x": "1"]) { folder in
    let broken = Part("broken") { (steps) throws(PartStopped) in
      try steps.step("unit") { throw Refused("broke") }
    }
    let first = gateIn([broken], in: folder, .all)
    #expect(first.status == 1)
    #expect(first.said.last == .failed("gate: failed at broken/unit"))
    #expect(
      gateIn([broken], in: folder, .all).said.contains(.failed("gate: failed at broken/unit")))
  }
}

@Test func aPassWhileFilesChangedIsRecordedForNoTree() throws {
  try inRepository(["a/x": "1"]) { folder in
    let writes = Part("writes") { (steps) throws(PartStopped) in
      try steps.step("unit") { try write(["a/x": UUID().uuidString], in: folder) }
    }
    let first = gateIn([writes], in: folder, .all)
    #expect(first.status == 0)
    #expect(
      first.said.last
        == .passed("gate: the pass is recorded for no tree, as files changed while it ran: a/x"))
    #expect(ranUnit(in: folder))
  }
}

@Test func aNameOfNoneOrTwoWordsIsRefused() throws {
  try inRepository(["a/x": "1"]) { folder in
    let spaced = Part("a b") { _ in }
    let (status, said) = gateIn([spaced], in: folder, .all)
    #expect(status == 1)
    #expect(
      said.last
        == .failed(
          "gate: the part name \"a b\" is empty or holds a space or a slash: join its words with -, as the "
            + "gate's lines list names with spaces between, a part's with its own after a slash"))
  }
  try inRepository(["a/x": "1"]) { folder in
    #expect(gateIn([Part("") { _ in }], in: folder, .all).status == 1)
    let spaced = Part("p") { (steps) throws(PartStopped) in
      try steps.step("unit tests") {}
    }
    let (status, said) = gateIn([spaced], in: folder, .all)
    #expect(status == 1)
    #expect(
      said.contains(
        .failed(
          "p: the test step name \"unit tests\" is empty or holds a space or a slash: join its words with -, as "
            + "the gate's lines list names with spaces between, a part's with its own after a slash"
        )))
  }
}

private let declared = Part("p") { (steps) throws(PartStopped) in
  try steps.step("a", reads: ["a"]) {}
  try steps.step("b", reads: ["b/"]) {}
  try steps.step("any") {}
}

private func ran(_ said: [Line]) -> [String] {
  said.compactMap {
    guard case .passed(let text) = $0, text.hasSuffix("passed (0s)") else { return nil }
    return String(text.dropFirst("p: ".count).prefix { $0 != " " })
  }
}

/// Notes that every step passed for HEAD, as another machine does, and answers the commit: no step's own pass is kept.
/// With `by` the pass is of those counts, by OneGate 0.1.0, whose program was another.
private func noteThePass(
  of names: [String], by counts: CountsWritten? = nil, in folder: String
) throws -> String {
  let ref = noteRef(of: .current)
  let on = try toolchain()
  let line =
    counts.map {
      entry(
        of: names, on: on.replacing(#/OneGate .*/#, with: "OneGate 0.1.0 (000000000000)"),
        counts: $0)
    } ?? entry(of: names, on: on)
  try git(["notes", "--ref=\(ref)", "add", "--force", "-m", line], in: folder)
  return String(try gitAnswer(["rev-parse", "HEAD"], in: folder).prefix(12))
}

@Test func aChangedRunSkipsOnlyTheStepsThatReadNothingChanged() throws {
  try inRepository(["a/x": "1", "ab/x": "1", "b/x": "1"]) { folder in
    let passed = try noteThePass(of: ["p"], in: folder)
    #expect(ran(gateIn([declared], in: folder, .changed).said) == ["any"])

    // ab/ is not inside a/
    try write(["ab/x": "2", "b/new": "1"], in: folder)
    let changed = gateIn([declared], in: folder, .changed)
    #expect(changed.status == 0)
    #expect(ran(changed.said) == ["b", "any"])
    let reason =
      "nothing it reads changed since \(passed), the last commit every step passed for, by OneGate \(oneGateVersion)"
    #expect(changed.said.contains(.passed("p: a skipped: \(reason)")))
    #expect(
      changed.said.last
        == .passed(
          "gate: passed, skipped p/a, each for the reason on its line; \(passed), HEAD, is the last commit every step "
            + "passed for"))

    // from a subfolder, the paths are still from the root
    try write(["b/new": "2"], in: folder)
    #expect(
      ran(gateIn([declared], in: "\(folder)/a", .changed).said) == ["b", "any"])

    #expect(ran(gateIn([declared], in: folder, .all).said) == ["a", "b", "any"])
  }
}

/// The counts of now, but that of `"run"`, which was raised since.
private func countsBeforeRunWasRaised() -> CountsWritten {
  let now = countsOfSteps.written
  return CountsWritten(
    everyStep: now.everyStep,
    kinds: now.kinds.merging([
      KindOfAStep.run.rawValue: CountWritten(
        count: countsOfSteps.of(.run).written.count - 1, sha256: "00000000")
    ]) { $1 })
}

private let ofTwoKinds = Part("p", kinds: [.run, .swiftTest]) { (steps) throws(PartStopped) in
  try steps.step("one", reads: ["a"]) {}
  try steps.step("tests", of: [.swiftTest], reads: ["a"]) {}
}

@Test func eachStepGoesByTheNewestCommitWhosePassHasItsCounts() throws {
  try inRepository(["a": "1", "b": "1"]) { folder in
    let whole = try noteThePass(of: ["p"], by: countsOfSteps.written, in: folder)
    try write(["b": "2"], in: folder)
    try commit("what no step reads", in: folder)
    let before = try noteThePass(of: ["p"], by: countsBeforeRunWasRaised(), in: folder)
    let said = gateIn([ofTwoKinds], in: folder, .changed).said
    #expect(
      said == [
        .passed(
          "p: one skipped: nothing it reads changed since \(whole), the last commit every step passed for, by OneGate 0.1.0"
        ),
        .passed(
          "p: tests skipped: nothing it reads changed since \(before), the last commit every step passed for, by OneGate 0.1.0"
        ),
        .passed("p: skipped one tests"),
        .passed(
          "gate: passed, skipped p/one p/tests, each for the reason on its line; 1 commits since \(whole), the last one "
            + "every step passed for"),
      ])
  }
}

/// A gate that has no step of the kind whose count was raised goes by the pass as by one of now.
@Test func thatNoCommitPassedByTheCountsOfNowIsSaidWhereAStepOfTheGateIsOfOneThatWasRaised() throws
{
  try inRepository(["a": "1"]) { folder in
    let before = try noteThePass(of: ["p"], by: countsBeforeRunWasRaised(), in: folder)
    let noCommit =
      " by the counts of now, the last one before being \(before), by OneGate 0.1.0"
    let tests = Part("p", kinds: [.swiftTest]) { (steps) throws(PartStopped) in
      try steps.step("tests", of: [.swiftTest], reads: ["a"]) {}
    }
    let ofOne = gateIn([tests], in: folder, .changed).said
    #expect(!ofOne.contains { "\($0)".contains(noCommit) }, "\(ofOne)")
    #expect(
      ofOne.last
        == .passed(
          "gate: passed, skipped p/tests, each for the reason on its line; \(before), HEAD, is the last commit every step "
            + "passed for"))

    let ofTwo = gateIn([ofTwoKinds], in: folder, .changed).said
    let none =
      "gate: no commit of HEAD's history in this clone has every step passed for it on this system\(noCommit): a step goes by "
      + "the newest commit whose pass has its counts and tools, that one or one before it, and each other runs that has not "
      + "passed for the files it reads, whatever changed"
    #expect(ofTwo.first == .passed(none), "\(ofTwo)")
    #expect(ran(ofTwo) == ["one"])
    #expect(
      ofTwo.last
        == .passed(
          "gate: passed, skipped p/tests, each for the reason on its line; before this run no commit of HEAD's history in "
            + "this clone had every step passed for it on this system\(noCommit)"), "\(ofTwo)")
  }
}

@Test func originsNotesAreFetchedWhereThePassThisCloneKnowsIsOfCountsBefore() throws {
  try inRepository(["a": "1"]) { origin in
    _ = try noteThePass(of: ["p"], by: countsBeforeRunWasRaised(), in: origin)
    let clone = "\(folderHolding(origin))/clone"
    try git(["clone", "--quiet", origin, clone], in: origin)
    try Repository(holding: clone).fetchNotes()
    let commit = try noteThePass(of: ["p"], by: countsOfSteps.written, in: origin)
    let said = gateIn([ofTwoKinds], in: clone, .changed).said
    #expect(
      said.last
        == .passed(
          "gate: passed, skipped p/one p/tests, each for the reason on its line; \(commit), HEAD, is the last commit every "
            + "step passed for"), "\(said)")
  }
}

@Test func aMoveRunsTheStepsThatReadIt() throws {
  try inRepository(["a/x": "1", "a/y": "1", "b/x": "1"]) { folder in
    #expect(gateIn([declared], in: folder, .all).status == 0)
    try git(["switch", "--quiet", "--create", "work"], in: folder)
    try git(["mv", "a/x", "c"], in: folder)
    try commit("move", in: folder)
    #expect(ran(gateIn([declared], in: folder, .changed).said) == ["a", "any"])
  }
}

/// Two steps of a description, each step of `fails` refused as it runs; `b` says `says`.
private func twoSteps(failing fails: Set<String> = [], whereBSays says: String = "run b") -> Part {
  Part("p") { (steps) throws(PartStopped) in
    for name in ["a", "b"] {
      try steps.step(name, reads: [name], saying: name == "b" ? says : "run a") {
        if fails.contains(name) { throw Refused("broke") }
      }
    }
  }
}

private let twoStepsFiles = [
  "a/x": "1", "b/x": "1", "one-gate.json": "1",
]

/// What the description says of another step says nothing of what this one passed for; with no pass of its own kept, as
/// where another machine ran them, a step runs for any change of the description.
@Test func aChangeOfTheDescriptionRunsTheStepsWhoseWordsChangedAlone() throws {
  try inRepository(twoStepsFiles) { folder in
    #expect(gateIn([twoSteps()], in: folder, .all).status == 0)
    try write(["one-gate.json": "2"], in: folder)
    #expect(ran(gateIn([twoSteps()], in: folder, .changed).said).isEmpty)
    #expect(ran(gateIn([twoSteps(whereBSays: "run b twice")], in: folder, .changed).said) == ["b"])
  }
  try inRepository(twoStepsFiles) { folder in
    _ = try noteThePass(of: ["p"], in: folder)
    #expect(ran(gateIn([twoSteps()], in: folder, .changed).said).isEmpty)
    try write(["one-gate.json": "2"], in: folder)
    #expect(ran(gateIn([twoSteps()], in: folder, .changed).said) == ["a", "b"])
  }
}

/// On another commit, branch or worktree too, and after a run that another step failed.
@Test func aStepThatPassedForTheFilesItReadsIsNotRunForThemAgain() throws {
  try inRepository(twoStepsFiles) { folder in
    try write(["a/x": "2", "b/x": "2"], in: folder)
    let first = gateIn([twoSteps(failing: ["b"])], in: folder, .changed)
    #expect(first.status == 1)
    #expect(ran(first.said) == ["a"])

    try write(["b/x": "3"], in: folder)
    try commit("mended", in: folder)
    let mended = gateIn([twoSteps()], in: folder, .changed)
    #expect(ran(mended.said) == ["b"])
    #expect(
      mended.said.contains(
        .passed("p: a skipped: it passed for the files it reads, by OneGate \(oneGateVersion)")))

    let worktree = "\(folder)/../work"
    try git(["worktree", "add", "--quiet", "-b", "work", worktree], in: folder)
    try write(["a/x": "4", "b/x": "4"], in: worktree)
    let there = { gateIn([twoSteps()], in: worktree, .changed) }
    #expect(ran(there().said) == ["a", "b"])
    #expect(ran(there().said) == [])
    // what it passed for is all it reads: the files as they were pass too, and a run of all still runs each step
    #expect(ran(gateIn([twoSteps()], in: worktree, .all).said) == ["a", "b"])
  }
}

@Test func aStepWhoseFilesChangedWhileTheGateRanHasNoPassForThem() throws {
  try inRepository(twoStepsFiles) { folder in
    try write(["a/x": "2"], in: folder)
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("a", reads: ["a"]) {
        try write(["a/x": "3"], in: folder)
      }
    }
    #expect(ran(gateIn([part], in: folder, .changed).said) == ["a"])
    try write(["a/x": "2"], in: folder)
    let again = gateIn([part], in: folder, .changed).said
    #expect(ran(again) == ["a"], "\(again)")
  }
}

/// The run of all that failed it may be the only one it ran in since, so no change of its files tells of it.
@Test func aStepThatFailedForTheFilesItReadsRunsUntilItPassed() throws {
  try inRepository(twoStepsFiles) { folder in
    #expect(gateIn([twoSteps()], in: folder, .all).status == 0)
    // what b's failure comes from is not in its reads
    try write(["other": "1"], in: folder)
    #expect(gateIn([twoSteps(failing: ["b"])], in: folder, .all).status == 1)
    let again = { fails in
      gateIn([twoSteps(failing: fails)], in: folder, .changed)
    }
    let failed = again(["b"])
    #expect(failed.status == 1)
    #expect(
      failed.said.contains(
        .passed("p: a skipped: it passed for the files it reads, by OneGate \(oneGateVersion)")))
    #expect(ran(again([]).said) == ["b"])
    #expect(ran(again([]).said) == [])
  }
}

@Test func aStepOfTheRunOfAllAloneIsSkippedByGateTestUnlessItFailedLast() throws {
  try inRepository(twoStepsFiles) { folder in
    func slow(_ run: Run, fails: Bool = false) -> [Line] {
      let part = Part("p") { (steps) throws(PartStopped) in
        try steps.step("slow", reads: ["a"], onlyInAll: true) {
          if fails { throw Refused("broke") }
        }
      }
      return gateIn([part], in: folder, run).said
    }
    let skipped = slow(.changed)
    #expect(skipped.contains(.passed("p: slow skipped: it runs in one-gate test --all alone")))
    #expect(ran(slow(.all)) == ["slow"])
    try write(["a/x": "2"], in: folder)
    try commit("the fault", in: folder)
    #expect(ran(slow(.changed)) == [])
    #expect(ran(slow(.all, fails: true)) == [])
    // a pass for other files, as another branch's, says nothing of these
    try write(["a/x": "0"], in: folder)
    #expect(ran(slow(.all)) == ["slow"])
    // the mend is tried, and once it passed the step is left to the runs of all again
    try write(["a/x": "3"], in: folder)
    #expect(ran(slow(.changed)) == ["slow"])
    try commit("the mend", in: folder)
    try write(["a/x": "4"], in: folder)
    #expect(ran(slow(.changed)) == [])
  }
}

@Test func aStepOfTheRunOfAllAloneWithNoReadsIsRefused() throws {
  try inRepository(twoStepsFiles) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("slow", onlyInAll: true) {}
    }
    #expect(
      gateIn([part], in: folder, .all).said.contains(
        .failed(
          "p: the test step slow runs in one-gate test --all alone and declares no reads, which its last end is kept "
            + "for: name the paths it reads")))
  }
}

@Test func aStepThatDeclaresItReadsNoPathIsRefused() throws {
  try inRepository(["a/x": "1"]) { folder in
    let none = Part("p") { (steps) throws(PartStopped) in
      try steps.step("unit", reads: []) {}
    }
    let (status, said) = gateIn([none], in: folder, .all)
    #expect(status == 1)
    #expect(
      said.contains(
        .failed(
          "p: the test step unit declares that it reads no path: name the paths it reads, or write \"always-runs\": true "
            + "in place of \"reads\"")))
  }
}

@Test func aPathThatNamesNoFileIsRefusedInEveryRun() throws {
  try inRepository(["a/x": "1"]) { folder in
    for path in ["./a", "/a", "nothing"] {
      let part = Part("p") { (steps) throws(PartStopped) in
        try steps.step("unit", reads: [path]) {}
      }
      #expect(
        gateIn([part], in: folder, .all).said.contains(
          .failed(
            "p: the test step unit reads \(path), which names no file of the repository: name a file or folder "
              + "from its root, as git ls-files prints them")))
    }
  }
}

@Test func aPassWhoseRecordCannotBeWrittenStillPasses() throws {
  try inRepository(["a/x": "1"]) { folder in
    try write([".git/gate-records": ""], in: folder)
    let (status, said) = gateIn([unit], in: folder, .all)
    #expect(status == 0)
    #expect(
      said.last.map { "\($0)".contains("the pass is recorded for no tree, as recording it failed") }
        == true)
  }
}

@Test func aChangedRunOfAnUntrustedTreeRunsEveryStep() throws {
  try inRepository(["a/x": "1", "b/x": "1"]) { folder in
    try git(["update-index", "--assume-unchanged", "a/x"], in: folder)
    try write(["a/x": "2"], in: folder)
    let changed = gateIn([declared], in: folder, .changed)
    #expect(ran(changed.said) == ["a", "b", "any"])
    #expect(
      changed.said.first
        == .passed(
          "gate: no pass is recorded, as git is told to take a/x as unchanged (assume-unchanged or skip-worktree; undone by git update-index "
            + "--no-assume-unchanged --no-skip-worktree a/x), so every test step runs"))
    #expect(
      changed.said.last
        == .passed(
          "gate: passed, every test step ran; before this run no commit of HEAD's history in this clone had every step passed "
            + "for it on this system"
        ))
  }
}

/// The bound of the look reads as a count of commits, so a line names it only where HEAD's history has that many.
@Test func aLookThatFindsNoPassNamesTheCommitsItWasAmong() throws {
  try inRepository(["a/x": "1", "b/x": "1"]) { folder in
    try git(["commit", "--quiet", "--allow-empty", "-m", "a second"], in: folder)
    let repository = try Repository(holding: folder)
    for (bound, among) in [
      (1, "the last 1"), (2, "the last 2"), (3, "HEAD's history in this clone"),
    ] {
      let look = try repository.lookForPasses(
        of: ["p"], on: try toolchain(), servingEach: [.run], with: ToolsHere(), amongTheLast: bound)
      #expect(look.passes.isEmpty)
      #expect(look.among == among, "of 2 commits, looked among the last \(bound)")
    }
    let said = gateIn([declared], in: folder, .changed).said
    #expect(
      said.first
        == .passed(
          "gate: no commit of HEAD's history in this clone has every step passed for it on this system, so each test step "
            + "runs that has not passed for the files it reads, whatever changed"), "\(said)")
    #expect(
      said.last
        == .passed(
          "gate: passed, every test step ran; before this run no commit of HEAD's history in this clone had every step passed "
            + "for it on this system"), "\(said)")
  }
}

@Test func aChangedRunWithARepositoryInsideTheFilesRunsEveryStep() throws {
  try withInnerRepository(tracked: false) { folder, _ in
    try write(["b/x": "1"], in: folder)
    try commit("b and the gate", in: folder)
    let changed = gateIn([declared], in: folder, .changed)
    #expect(ran(changed.said) == ["a", "b", "any"])
  }
}

@Test func aGateOutsideARepositoryIsRefusedNamingTheFolder() throws {
  try inFolder { folder in
    let (status, said) = gateIn([unit], in: folder, .all)
    #expect(status == 1)
    #expect(said.last.map { "\($0)".contains("no git repository holds \(folder)") } == true)
  }
}

@Test func aReleaseAsksWhetherThePartsPassedOnTheFilesAsTheyAre() throws {
  try inRepository(["a/x": "1"]) { folder in
    #expect(try recordedPass(of: ["clean"], repository: folder) == nil)
    #expect(ranUnit(in: folder))
    #expect(try recordedPass(of: ["clean"], repository: folder) != nil)
    #expect(try recordedPass(of: ["clean", "more"], repository: folder) == nil)
    #expect(throws: Refused.self) { try recordedPass(of: ["clean more"], repository: folder) }
    // the same tree, once git is told not to read a file, may not be the files, and no run records it
    try git(["update-index", "--assume-unchanged", "a/x"], in: folder)
    #expect {
      try recordedPass(of: ["clean"], repository: folder)
    } throws: {
      "\($0)".hasSuffix(
        "as git is told to take a/x as unchanged (assume-unchanged or skip-worktree; undone by git update-index "
          + "--no-assume-unchanged --no-skip-worktree a/x): no run "
          + "records one until that is mended")
    }
  }
}

@Test func aFailingCheckEndsTheGateAndNamesTheStepsThatFailedBeforeIt() throws {
  try inRepository(["a/x": "1"]) { folder in
    let checked = Part("p") { (steps) throws(PartStopped) in
      try steps.step("early") { throw Refused("broke") }
      try steps.check("build") { throw Refused("the build broke") }
      try steps.step("late") {}
    }
    let next = Part("next") { (steps) throws(PartStopped) in
      try steps.step("unit") {}
    }
    let (status, said) = gateIn([checked, next], in: folder, .all)
    #expect(status == 1)
    #expect(
      said == [
        .failed("p: early failed after 0s: broke"),
        .failed("p: build failed after 0s: the build broke"),
        .failed("gate: stopped at p/build; failed at p/early"),
      ])
  }
}

@Test func aPartsLastLineNamesWhatPassedAndWhatAChangedRunSkipped() throws {
  try inRepository(["a/x": "1", "b/x": "1"]) { folder in
    let passed = try noteThePass(of: ["p", "q"], in: folder)
    try write(["b/x": "22"], in: folder)
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.check("build") {}
      try steps.step("a", reads: ["a"]) {}
      try steps.step("b", reads: ["b"]) {}
    }
    let empty = Part("q") { _ in }
    let said = gateIn([part, empty], in: folder, .changed).said
    #expect(
      said == [
        .passed("p: build passed (0s)"),
        .passed(
          "p: a skipped: nothing it reads changed since \(passed), the last commit every step passed for, by OneGate "
            + oneGateVersion),
        .passed("p: b passed (0s)"),
        .passed("p: passed build b; skipped a"),
        .passed("q: passed, with no check or test step"),
        .passed(
          "gate: passed, skipped p/a, each for the reason on its line; \(passed), HEAD, is the last commit every step "
            + "passed for"),
      ])
  }
}

@Test func aChangedRunOnMainCountsTheCommitsSinceTheLastPass() throws {
  try inRepository(["a/x": "1", "b/x": "1"]) { folder in
    #expect(gateIn([declared], in: folder, .all).status == 0)
    let passed = String(try gitAnswer(["rev-parse", "HEAD"], in: folder).prefix(12))
    // committed with no run of its own, as a merge is: nothing is left uncommitted
    try write(["a/x": "2"], in: folder)
    try commit("a merge", in: folder)
    let changed = gateIn([declared], in: folder, .changed)
    #expect(ran(changed.said) == ["a", "any"])
    #expect(
      changed.said.contains(
        .passed("p: b skipped: it passed for the files it reads, by OneGate \(oneGateVersion)")))
    #expect(
      changed.said.last
        == .passed(
          "gate: passed, skipped p/b, each for the reason on its line; 1 commits since \(passed), the "
            + "last one every step passed for"))
  }
}

@Test func aChangedRunWithAFailedStepFails() throws {
  try inRepository(["a/x": "1"]) { folder in
    let broken = Part("broken") { (steps) throws(PartStopped) in
      try steps.step("unit") { throw Refused("broke") }
    }
    let (status, said) = gateIn([broken], in: folder, .changed)
    #expect(status == 1)
    #expect(said.last == .failed("gate: failed at broken/unit"))
  }
}

/// Local main holds the very commit, as on a system the gate was just given: nothing changed since main, and nothing ran
/// there yet.
@Test func aChangedRunWithNoPassOfEveryStepRunsEachStep() throws {
  try inRepository(["a/x": "1", "b/x": "1"]) { folder in
    let first = gateIn([declared], in: folder, .changed)
    #expect(ran(first.said) == ["a", "b", "any"])
    #expect(first.said.map { "\($0)" }.contains { $0.contains("whatever changed") })
    // and a clone of one branch, as a CI's, has no main at all
    try git(["branch", "--move", "main", "work"], in: folder)
    let second = gateIn([declared], in: folder, .changed)
    #expect(second.status == 0)
    #expect(ran(second.said) == ["any"])
  }
}

@Test func aStepCanReadOneFile() throws {
  try inRepository(["a/x": "1", "a/y": "1"]) { folder in
    _ = try noteThePass(of: ["p"], in: folder)
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("x", reads: ["a/x"]) {}
      try steps.step("y", reads: ["a/y"]) {}
    }
    try write(["a/x": "22"], in: folder)
    #expect(ran(gateIn([part], in: folder, .changed).said) == ["x"])
  }
}

@Test func aStepCanReadAFileGitHasNotAddedYet() throws {
  try inRepository(["a/x": "1"]) { folder in
    try write(["new/x": "1"], in: folder)
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("new", reads: ["new"]) {}
    }
    let (status, said) = gateIn([part], in: folder, .all)
    #expect(status == 0)
    #expect(said.first == .passed("p: new passed (0s)"))
  }
}

@Test func aNameWithASlashOrACheckNameWithASpaceIsRefused() throws {
  try inRepository(["a/x": "1"]) { folder in
    let slashed = gateIn([Part("a/b") { _ in }], in: folder, .all)
    #expect(slashed.status == 1)
    #expect(
      slashed.said.last
        == .failed(
          "gate: the part name \"a/b\" is empty or holds a space or a slash: join its words with -, as the "
            + "gate's lines list names with spaces between, a part's with its own after a slash"))
    let spaced = Part("p") { (steps) throws(PartStopped) in
      try steps.check("unit tests") {}
    }
    let checked = gateIn([spaced], in: folder, .all)
    #expect(checked.status == 1)
    #expect(
      checked.said.first
        == .failed(
          "p: the check name \"unit tests\" is empty or holds a space or a slash: join its words with -, as "
            + "the gate's lines list names with spaces between, a part's with its own after a slash"
        ))
  }
}

@Test func aPassOfATreeThatMayNotHoldTheFilesIsRecordedForNoTree() throws {
  try inRepository(["a/x": "1"]) { folder in
    try git(["update-index", "--assume-unchanged", "a/x"], in: folder)
    #expect(ranUnit(in: folder))
    try git(["update-index", "--no-assume-unchanged", "a/x"], in: folder)
    #expect(ranUnit(in: folder))
  }
}

@Test func theRecordKeepsEachListOfPartsThatPassedOnATreeWhole() throws {
  try inRepository(["a/x": "1"]) { (folder) throws in
    let more = Part("more") { _ in }
    #expect(gateIn([unit, more], in: folder, .all).status == 0)
    #expect(try recordedPass(of: ["clean"], repository: folder) == nil)
    #expect(ranUnit(in: folder))
    #expect(try recordedPass(of: ["clean", "more"], repository: folder) != nil)
    #expect(try recordedPass(of: ["clean"], repository: folder) != nil)
  }
}

@Test func aCheckAnswersWhatItMadeAndAStepWhatItMadeOrNilWhenItFailed() throws {
  try inRepository(["a/x": "1"]) { folder in
    let made = Part("p") { (steps) throws(PartStopped) in
      let products = try steps.check("build") { "products" }
      let tested = try steps.step("unit") { "\(products) tested" }
      let failed = try steps.step("fuzz") { () throws -> String in throw Refused("broke") }
      try steps.check("report") {
        throw Refused("\(tested ?? "nil") and \(failed ?? "nil")")
      }
    }
    #expect(
      gateIn([made], in: folder, .all).said.contains(
        .failed("p: report failed after 0s: products tested and nil")))
  }
}

@Test func aPassIsRecordedForNoTreeWhenTheTreeBecomesUntrustedWhileItRan() throws {
  try inRepository(["a/x": "1"]) { folder in
    let untrusts = Part("clean") { (steps) throws(PartStopped) in
      try steps.step("unit") {
        try git(["update-index", "--assume-unchanged", "a/x"], in: folder)
        try write(["a/x": "2"], in: folder)
      }
    }
    let first = gateIn([untrusts], in: folder, .all)
    #expect(first.status == 0)
    #expect(first.said.last.map { "\($0)".contains("recorded for no tree") } == true)
    try git(["update-index", "--no-assume-unchanged", "a/x"], in: folder)
    try write(["a/x": "1"], in: folder)
    #expect(try recordedPass(of: ["clean"], repository: folder) == nil)
  }
}

@Test func aPartsFolderIsEmptyTheSameOnEachAskAndGoneAfterItsDefers() throws {
  try inRepository(["a/x": "1"]) { folder in
    let asked = Asked()
    let part = Part("p") { (steps) throws(PartStopped) in
      let made = try steps.folder
      asked.folders.append(made)
      defer {
        asked.wroteInDefer = FileManager.default.createFile(atPath: "\(made)/late", contents: nil)
      }
      asked.entries = try? FileManager.default.contentsOfDirectory(atPath: made)
      asked.folders.append(try steps.folder)
      try steps.step("unit") {}
    }
    let other = Part("q") { (steps) throws(PartStopped) in
      asked.folders.append(try steps.folder)
    }
    let (status, said) = gateIn([part, other], in: folder, .all)
    #expect(status == 0, "\(said)")
    #expect(asked.entries == [])
    #expect(asked.wroteInDefer)
    #expect(asked.folders.count == 3)
    #expect(asked.folders.first == asked.folders.dropFirst().first)
    #expect(asked.folders.first != asked.folders.last)
    for made in asked.folders { #expect(!FileManager.default.fileExists(atPath: made)) }
  }
}

/// Written inside the parts, read after the gate returned.
private final class Asked: Sendable {
  private struct State {
    var folders: [String] = []
    var entries: [String]?
    var wroteInDefer = false
  }

  private let state = Mutex(State())
  var folders: [String] {
    get { state.withLock { $0.folders } }
    set { state.withLock { $0.folders = newValue } }
  }
  var entries: [String]? {
    get { state.withLock { $0.entries } }
    set { state.withLock { $0.entries = newValue } }
  }
  var wroteInDefer: Bool {
    get { state.withLock { $0.wroteInDefer } }
    set { state.withLock { $0.wroteInDefer = newValue } }
  }
}

@Test func aPartsFolderIsGoneWhenACheckStoppedThePart() throws {
  try inRepository(["a/x": "1"]) { folder in
    let asked = Asked()
    let part = Part("p") { (steps) throws(PartStopped) in
      let made = try steps.folder
      asked.folders.append(made)
      asked.entries = try? FileManager.default.contentsOfDirectory(atPath: made)
      try steps.check("build") { throw Refused("the build broke") }
    }
    let (status, said) = gateIn([part], in: folder, .all)
    #expect(status == 1)
    #expect(said.last == .failed("gate: stopped at p/build"))
    #expect(asked.entries == [])
    #expect(asked.folders.count == 1)
    for made in asked.folders { #expect(!FileManager.default.fileExists(atPath: made)) }
  }
}

/// By the folder that a gate makes them in, TMPDIR's: on macOS Foundation answers the system's, which is another where
/// TMPDIR names one of its own, as in a sandbox that gives its programs folders.
private func folders(of part: String) -> [String] {
  let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent
  let all = (try? FileManager.default.contentsOfDirectory(atPath: temporaryFolder())) ?? []
  return all.filter { $0.hasPrefix("gate-\(here)-\(getpid())-\(part)-") }
}

@Test func aPartsFolderIsMadeOnlyWhenThePartAsksForIt() throws {
  try inRepository(["a/x": "1"]) { folder in
    let asked = Asked()
    let unasked = Part("unasked-folder") { (steps) throws(PartStopped) in
      try steps.step("lists") { asked.entries = folders(of: "unasked-folder") }
    }
    let asking = Part("asking-folder") { (steps) throws(PartStopped) in
      asked.folders.append(try steps.folder)
      try steps.step("lists") { asked.folders += folders(of: "asking-folder") }
    }
    #expect(gateIn([unasked, asking], in: folder, .all).status == 0)
    #expect(asked.entries == [])
    #expect(asked.folders.count == 2)
    #expect(
      asked.folders.first.map { URL(fileURLWithPath: $0).lastPathComponent } == asked.folders.last)
  }
}

/// A slash there would name a folder that nobody made. The folder of a call has the same beginning as a part's.
@Test(arguments: [("/", "root"), ("", "gone"), ("/a/kite", "kite")])
func aFoldersNameHoldsNoSlashAndIsNeverEmpty(path: String, word: String) {
  #expect(beginningOfAFoldersName(in: path) == "gate-\(word)-\(getpid())")
}

@Test func aPartsFolderThatCannotBeMadeStopsThePartNamingIt() throws {
  try inRepository(["a/x": "1"]) { folder in
    let longerThanAFileNameMayBe = String(repeating: "p", count: 300)
    let part = Part(longerThanAFileNameMayBe) { (steps) throws(PartStopped) in
      _ = try steps.folder
      try steps.step("unit") {}
    }
    let (status, said) = gateIn([part], in: folder, .all)
    #expect(status == 1)
    let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent
    let prefix = "\(temporaryFolder())/gate-\(here)-\(getpid())-\(longerThanAFileNameMayBe)-"
    guard case .failed(let stopped) = said.dropLast().last else {
      Issue.record("no failed line before the last: \(said)")
      return
    }
    #expect(stopped.hasPrefix("\(longerThanAFileNameMayBe): the part's folder \(prefix)"))
    #expect(stopped.contains(" cannot be made: "))
    #expect(said.last == .failed("gate: stopped at \(longerThanAFileNameMayBe)/folder"))
    #expect(!said.contains(.passed("\(longerThanAFileNameMayBe): unit passed (0s)")))
  }
}

@Test func aPartsFolderThatCannotBeMadeFailsTheCheckOrTheStepThatAsked() throws {
  try inRepository(["a/x": "1"]) { folder in
    let (stepping, checking) = (
      String(repeating: "s", count: 300), String(repeating: "c", count: 300)
    )
    let stepped = Part(stepping) { (steps) throws(PartStopped) in
      try steps.step("asks") { _ = try steps.folder }
      try steps.step("after") {}
    }
    let checked = Part(checking) { (steps) throws(PartStopped) in
      try steps.check("asks") { _ = try steps.folder }
      try steps.step("after") {}
    }
    let (status, said) = gateIn([stepped, checked], in: folder, .all)
    #expect(status == 1)
    #expect(said.contains(.passed("\(stepping): after passed (0s)")))
    #expect(!said.contains(.passed("\(checking): after passed (0s)")))
    #expect(said.last == .failed("gate: stopped at \(checking)/asks; failed at \(stepping)/asks"))
  }
}

@Test func aPartsFolderThePartRemovedItselfPasses() throws {
  try inRepository(["a/x": "1"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in
      let made = try steps.folder
      try steps.check("removes") { try FileManager.default.removeItem(atPath: made) }
    }
    let (status, said) = gateIn([part], in: folder, .all)
    #expect(status == 0, "\(said)")
    #expect(said.contains(.passed("p: passed removes")))
  }
}

@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func aPartsFolderThatCannotBeRemovedFailsTheGateNamingIt() throws {
  try inRepository(["a/x": "1"]) { folder in
    let asked = Asked()
    let part = Part("p") { (steps) throws(PartStopped) in
      let made = try steps.folder
      asked.folders.append(made)
      try steps.step("unit") {
        try FileManager.default.createDirectory(
          atPath: "\(made)/locked/inside", withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o555], ofItemAtPath: "\(made)/locked")
      }
    }
    let next = Part("next") { (steps) throws(PartStopped) in
      try steps.step("unit") {}
    }
    let (status, said) = gateIn([part, next], in: folder, .all)
    let made = try #require(asked.folders.first)
    #expect(status == 1)
    #expect(
      said.contains { "\($0)".contains(#"failed("p: \#(made) cannot be removed: "#) }, "\(said)")
    #expect(!said.contains(.passed("p: passed unit")))
    #expect(said.contains(.passed("next: passed unit")))
    #expect(
      said.last
        == .failed("gate: left \(made), which cannot be removed, for what its line above says"))
    // the command is the removal's own, and nothing stands after it
    let ofThePart = said.compactMap { line in
      if case .failed(let text) = line, text.hasPrefix("p: \(made) cannot be removed: ") {
        text
      } else {
        nil
      }
    }
    #expect(ofThePart.first?.hasSuffix(" && rm -rf '\(made)' removes it") == true, "\(said)")
    try removeWhatWasKept(made)
  }
}

@Test func aLineAPartSaysIsPassedAndNamedForThePart() throws {
  try inRepository(["a/x": "1"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("unit") { steps.say("unit: 3 tests ran") }
      steps.say("done")
    }
    let said = gateIn([part], in: folder, .all).said
    #expect(
      Array(said.prefix(3)) == [
        .passed("p: unit: 3 tests ran"), .passed("p: unit passed (0s)"), .passed("p: done"),
      ])
  }
}

@Test func aChangedRunSaysHowManyCommitsCameSinceEveryStepPassed() throws {
  try inRepository(["a/x": "1"]) { folder in
    #expect(gateIn([unit], in: folder, .all).status == 0)
    let first = String(try gitAnswer(["rev-parse", "HEAD"], in: folder).prefix(12))
    try write(["a/x": "uncommitted"], in: folder)
    #expect(
      gateIn([unit], in: folder, .changed).said.last.map { "\($0)" }?.contains(
        "; \(first), HEAD, is the last commit every step passed for") == true)
    for change in ["2", "3"] {
      try write(["a/x": change], in: folder)
      try commit(change, in: folder)
    }
    #expect(
      gateIn([unit], in: folder, .changed).said.last.map { "\($0)" }?.contains(
        "; 2 commits since \(first), the last one every step passed for") == true)
  }
}

@Test func aStepThatFailsReadingNoFileChangedSinceTheLastPassIsSaidToReadTooFew() throws {
  try inRepository(["a/x": "1", "b/x": "1"]) { folder in
    let broken = Asked()
    let part = Part("p") { (steps) throws(PartStopped) in
      for (name, reads) in [("a", ["a"]), ("b", ["b"]), ("any", nil)] as [(String, [String]?)] {
        try steps.step(name, reads: reads) { if broken.entries != nil { throw Refused("broke") } }
      }
      // nothing of the repository made it fail, so no path is missing
      steps.noteAnothersCrash("ui")
      try steps.step("ui", reads: ["a"]) { if broken.entries != nil { throw Refused("broke") } }
    }
    #expect(gateIn([part], in: folder, .all).status == 0)
    let last = String(try gitAnswer(["rev-parse", "HEAD"], in: folder).prefix(12))
    try write(["b/x": "2"], in: folder)
    try commit("b", in: folder)
    broken.entries = []
    let (status, said) = gateIn([part], in: folder, .all)
    #expect(status == 1)
    let readsTooFew = said.filter { "\($0)".contains("reads none of the files changed since") }
    #expect(
      readsTooFew == [
        .failed(
          "p: a reads none of the files changed since \(last), the last commit every step passed for, so each run "
            + "of the changed steps since skipped it: when its failure comes from a file of those, add the path its "
            + "test reads to its reads")
      ])
  }
}

@Test func aChangedRunOfATreeEveryStepPassedForRunsNothing() throws {
  try inRepository(["a/x": "1"]) { folder in
    try write(["a/x": "2"], in: folder)
    #expect(gateIn([unit], in: folder, .all).status == 0)
    let (status, said) = gateIn([unit], in: folder, .changed)
    #expect(status == 0)
    #expect(said.count == 1)
    let last = said.last.map { "\($0)" }
    #expect(last?.contains("already passed on ") == true)
    #expect(last?.contains(", so nothing ran: delete ") == true)
  }
}

@Test func aStepRunsAgainWhenAFileItReadsChangesItsMode() throws {
  try inRepository(["a/run.sh": "#!/bin/sh\necho ok\n"]) { folder in
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755], ofItemAtPath: "\(folder)/a/run.sh")
    try commit("executable", in: folder)
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("run", reads: ["a/run.sh"]) {}
    }
    #expect(gateIn([part], in: folder, .all).status == 0)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o644], ofItemAtPath: "\(folder)/a/run.sh")
    let changed = gateIn([part], in: folder, .changed)
    #expect(ran(changed.said) == ["run"])
  }
}

@Test func aStepWhoseWordsChangedIsNotSaidToHaveBeenSkippedInAll() throws {
  try inRepository(twoStepsFiles) { folder in
    #expect(gateIn([twoSteps()], in: folder, .all).status == 0)
    try write(["one-gate.json": "2"], in: folder)
    try commit("b says more", in: folder)
    let (status, said) = gateIn(
      [twoSteps(failing: ["b"], whereBSays: "run b twice")], in: folder, .all)
    #expect(status == 1)
    #expect(!said.contains { "\($0)".contains("reads none of the files changed since") })
  }
}
