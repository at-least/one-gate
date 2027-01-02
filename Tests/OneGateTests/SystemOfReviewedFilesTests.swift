import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

// Which system's reviewer judges the files of a range, by the one-gate.json of its commits alone.

/// A step of one-gate.json, which reads `reads` and has the keys of `more` beside.
private func step(_ name: String, reads: [String] = [], _ more: String = "") -> String {
  let places = reads.map { "\"\($0)\"" }.joined(separator: ", ")
  let keys = [reads.isEmpty ? "" : "\"reads\": [\(places)]", more].filter { !$0.isEmpty }
  return #"{"step": "\#(name)", "run": ["true"], "fix": "mend it", "#
    + keys.joined(separator: ", ") + "}"
}

private func swiftTests(_ name: String, of package: String, _ more: String = "") -> String {
  #"{"step": "\#(name)", "swift-test": {"package": "\#(package)"}, "reads-its-sources": true, "fix": "mend it"\#(more)}"#
}

/// The check that builds what `swiftTests` runs.
private func builds(_ package: String) -> String {
  let at = package == "." ? "" : #", "--package-path", "\#(package)""#
  return
    #"{"check": "build", "run": ["swift", "build", "--build-tests"\#(at)], "reads": ["\#(package == "." ? "Package.swift" : package)"], \#(onMacOS), "fix": "mend it"}"#
}

private let onMacOS = #""only-on": "macOS""#

private func gate(
  _ steps: [String], checks: [String] = [], systems: [String] = ["linux", "macOS"],
  ofThePart more: String = ""
) -> String {
  let named = systems.map { "\"\($0)\"" }.joined(separator: ", ")
  let checked = checks.isEmpty ? "" : #""checks": [\#(checks.joined(separator: ", "))], "#
  return #"{"systems": [\#(named)], "parts": [{"part": "app", \#(more)\#(checked)"steps": ["#
    + steps.joined(separator: ", ") + "]}]}"
}

/// The range from `start` to HEAD of `folder`, or to `tip`.
private func range(in folder: String, after start: [String]) throws -> ReviewRange {
  let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
  let commits = try gitAnswer(["rev-list", "--reverse", tip, "--not"] + start, in: folder)
    .split(separator: "\n").map(String.init)
  let first = Date(timeIntervalSince1970: 0)
  return ReviewRange(
    branch: "refs/heads/main", tip: tip, excluded: start, commits: commits, due: first,
    failedOnTip: [:], behind: CommitsBehind(commits: commits.count, since: first))
}

/// How the files are shared out that one commit `files` changes, and that deletes `deleted`, on a repository of `before`.
private func division(
  before: [String: String], files: [String: String] = [:], deleted: [String] = [],
  notReviewed: [PathNotReviewed] = []
) throws -> RangeDivision {
  try inRepository(before) { folder in
    let start = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try write(files, in: folder)
    for file in deleted { try git(["rm", "--quiet", file], in: folder) }
    try commit("the change", in: folder)
    return try rangeDivision(
      try range(in: folder, after: [start]), notReviewed: notReviewed, in: folder)
  }
}

/// A repository with no one-gate.json has no gate that macOS runs, and nothing is wrong with it: Linux reviews it all.
@Test func aRepositoryWithNoDescriptionIsLinuxsAndNothingIsSaidOfIt() throws {
  let given = try division(before: ["a": "1"], files: ["a": "2"])
  #expect(given == .singleSystem(.linux, whyNotDivided: nil))
  #expect(given.hasFiles(for: .linux))
  #expect(!given.hasFiles(for: .macOS))
  #expect(given.said(for: .linux) == [])
  #expect(given.notedSystem(for: .linux) == nil)
  #expect(given.filesToReview(for: .linux) == nil)
}

/// A one-gate.json that cannot be read tells of no system: Linux has the whole range, and why is told, for a file that is no
/// JSON, one with a key that is refused, and one that is no file.
@Test(arguments: [
  ("{", "one-gate.json of "), (#"{"systems": ["linux", "macOS"], "steeps": []}"#, "steeps"),
])
func aDescriptionThatDoesNotReadLeavesTheRangeToLinuxAndIsTold(text: String, told: String) throws {
  let given = try division(before: ["a": "1"], files: ["a": "2", "one-gate.json": text])
  guard case .singleSystem(.linux, let why?) = given else {
    Issue.record(
      "of the one-gate.json \(text) the division was \(given), and is to be .singleSystem(.linux, whyNotDivided:) with why it does not read"
    )
    return
  }
  #expect(why.contains(told), "\(why)")
  #expect(why.contains(" does not read: "), "\(why)")
  #expect(given.said(for: .linux) == [saidOfARangeNotDivided(why: why)])
  #expect(given.whyNotDivided == why)
  #expect(given.notedSystem(for: .linux) == nil)
}

@Test func aDescriptionThatIsAFolderIsToldAsUnreadable() throws {
  let folder = try division(before: ["a": "1"], files: ["one-gate.json/a": "2"])
  #expect(
    folder.whyNotDivided?.contains(" is a tree and no file") == true, "\(folder)")
}

@Test func aRepositoryOfLinuxAloneIsReviewedByLinuxWhole() throws {
  let given = try division(
    before: [
      "one-gate.json": gate([step("unit", reads: ["src"])], systems: ["linux"]), "src/a": "1",
    ], files: ["src/a": "2"])
  #expect(given == .singleSystem(.linux, whyNotDivided: nil))
  #expect(given.notedSystem(for: .linux) == nil)
}

/// Linux runs no gate of it, so a text that no step reads is macOS's too: nobody else would read it.
@Test func aRepositoryOfMacOSAloneIsReviewedByMacOSWhole() throws {
  let described = gate([step("unit", reads: ["src"])], systems: ["macOS"])
  let given = try division(
    before: ["one-gate.json": described, "src/a": "1"],
    files: ["README.md": "1", "one-gate.json": described + "\n"])
  #expect(given == .singleSystem(.macOS, whyNotDivided: nil))
  #expect(given.hasFiles(for: .macOS))
  #expect(!given.hasFiles(for: .linux))
  #expect(given.notedSystem(for: .macOS) == .macOS)
  #expect(given.ownsNotReviewedLines(for: .macOS))
  #expect(given.filesToReview(for: .macOS) == nil)
}

/// Each file is macOS's that steps read which run there alone, and every other Linux's: a check, or a step that always runs,
/// tells of none.
@Test func aFileIsMacOSsWhereStepsOfMacOSAloneReadIt() throws {
  let described = try read(
    gate(
      [
        step("screens", reads: ["ios", "both", "one-gate.json"], onMacOS),
        step("server", reads: ["server", "both"]),
        step("linux", reads: ["ios/linux"], #""only-on": "linux""#),
        step("ends", #""always-runs": true, \#(onMacOS)"#),
      ],
      checks: [
        #"{"check": "signing", "run": ["true"], "reads": ["checked"], \#(onMacOS), "fix": "mend it"}"#
      ]))
  for (file, owner) in [
    ("ios/App.swift", GateSystem.macOS), ("ios/linux/a", .linux), ("server/a", .linux),
    ("both/a", .linux), ("checked/a", .linux), ("README.md", .linux), ("iosExtra/a", .linux),
    ("one-gate.json", .linux),
  ] {
    #expect(system(ofFile: file, in: described) == owner, "\(file)")
  }
}

/// A part that runs on macOS alone has no step that Linux runs.
@Test func aStepOfAPartOfMacOSAloneIsMacOSs() throws {
  let described = try read(gate([step("screens", reads: ["ios"])], ofThePart: onMacOS + ", "))
  #expect(system(ofFile: "ios/App.swift", in: described) == .macOS)
  #expect(system(ofFile: "README.md", in: described) == .linux)
}

/// SwiftPM alone says which folders a package's targets have, so the package stands for them, and the one at the root, which
/// would be every file, its manifest and the two folders where targets are by default.
@Test func aStepThatReadsItsSourcesReadsItsPackage() throws {
  let app = try read(gate([swiftTests("unit", of: "app", ", \(onMacOS)")], checks: [builds("app")]))
  #expect(system(ofFile: "app/Anything/a.swift", in: app) == .macOS)
  #expect(system(ofFile: "apps/a.swift", in: app) == .linux)
  #expect(system(ofFile: "Package.swift", in: app) == .linux)
  let root = try read(gate([swiftTests("unit", of: ".", ", \(onMacOS)")], checks: [builds(".")]))
  for file in ["Package.swift", "Sources/A/a.swift", "Tests/ATests/a.swift"] {
    #expect(system(ofFile: file, in: root) == .macOS, "\(file)")
  }
  for file in ["README.md", "SourcesExtra/a.swift", "app/a.swift"] {
    #expect(system(ofFile: file, in: root) == .linux, "\(file)")
  }
}

private func read(_ text: String) throws -> Description {
  let held = ["ios/linux", "ios", "server", "both", "checked"].map { "\($0)/kept" }
  return try description(
    reading: Data(text.utf8), files: ["app/Package.swift", "Package.swift", descriptionFile] + held)
}

private let dual = gate([
  step("screens", reads: ["ios"], onMacOS), step("server", reads: ["server"]),
])

/// A repository that `dual` describes, with a file in each place that a step reads, as a one-gate.json is refused that names
/// none.
private let ofBoth = ["one-gate.json": dual, "ios/kept": "1", "server/kept": "1"]

/// Each system's list is sorted and holds a file once, however many commits change it, and a range that is one system's
/// whole has none.
@Test func aRangeOfBothSystemsHasAListOfEach() throws {
  try inRepository(ofBoth) { folder in
    let start = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try write(["ios/b": "1", "ios/a": "1", "server/a": "1"], in: folder)
    try commit("one", in: folder)
    try write(["ios/b": "2"], in: folder)
    try commit("two", in: folder)
    let given = try rangeDivision(
      try range(in: folder, after: [start]), notReviewed: [], in: folder)
    #expect(given == .dualSystem(linux: ["server/a"], macOS: ["ios/a", "ios/b"]))
    #expect(given.filesToReview(for: .macOS) == ["ios/a", "ios/b"])
    #expect(given.filesToReview(for: .linux) == ["server/a"])
    #expect(given.notedSystem(for: .linux) == .linux)
    #expect(given.notedSystem(for: .macOS) == .macOS)
    #expect(given.ownsNotReviewedLines(for: .linux))
    #expect(!given.ownsNotReviewedLines(for: .macOS))
  }
  let ofOne = try division(before: ofBoth, files: ["server/a": "1"])
  #expect(ofOne == .dualSystem(linux: ["server/a"], macOS: []))
  #expect(ofOne.filesToReview(for: .linux) == nil)
  #expect(ofOne.hasFiles(for: .linux))
  #expect(!ofOne.hasFiles(for: .macOS))
}

/// A commit that deletes macOS's code often deletes its step with it: whose the files were is told by what the range began
/// with.
@Test func aDeletedFileIsItsSystemsOfTheRangesBeginning() throws {
  let files = ofBoth.merging(["ios/a": "1"]) { $1 }
  #expect(
    try division(before: files, deleted: ["ios/a"]) == .dualSystem(linux: [], macOS: ["ios/a"]))
  let without = gate([step("server", reads: ["server"])])
  #expect(
    try division(
      before: files, files: ["one-gate.json": without], deleted: ["ios/a", "ios/kept"])
      == .dualSystem(linux: ["one-gate.json"], macOS: ["ios/a", "ios/kept"]))
  // one of macOS alone had no step that Linux runs, whatever the file
  let alone = gate([step("screens", reads: ["ios"])], systems: ["macOS"])
  #expect(
    try division(
      before: ofBoth.merging(["one-gate.json": alone, "notes.md": "1"]) { $1 },
      files: ["one-gate.json": dual],
      deleted: ["notes.md"]) == .dualSystem(linux: ["one-gate.json"], macOS: ["notes.md"]))
}

/// Where the range's beginning cannot tell, the last commit's description does.
@Test(arguments: [nil, "{"])
func aDeletedFileIsItsSystemsOfTheTipWhereTheBeginningDoesNotTell(start: String?) throws {
  var before = ofBoth.merging(["ios/a": "1", "server/a": "1"]) { $1 }
  before["one-gate.json"] = start
  #expect(
    try division(before: before, files: ["one-gate.json": dual], deleted: ["ios/a", "server/a"])
      == .dualSystem(linux: ["one-gate.json", "server/a"], macOS: ["ios/a"]))
}

/// A range that begins after two commits has no one beginning, and a file that only a merged side held stands in none.
@Test func aDeletedFileOfAMergedSideIsItsSystemsOfTheTip() throws {
  let swapped = gate([
    step("screens", reads: ["server"], onMacOS), step("server", reads: ["ios"]),
  ])
  try inRepository(ofBoth.merging(["one-gate.json": swapped, "ios/a": "1"]) { $1 }) { folder in
    let first = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["switch", "--quiet", "--create", "side"], in: folder)
    try write(["ios/side": "1"], in: folder)
    try commit("side", in: folder)
    let side = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["switch", "--quiet", "main"], in: folder)
    try write(["one-gate.json": dual], in: folder)
    try commit("main", in: folder)
    try git(["merge", "--quiet", "--no-edit", "side"], in: folder)
    try git(["rm", "--quiet", "ios/a", "ios/side"], in: folder)
    try commit("neither", in: folder)
    // the beginning held ios/a alone, and has it as Linux's
    #expect(
      try rangeDivision(try range(in: folder, after: [first]), notReviewed: [], in: folder)
        == .dualSystem(linux: ["ios/a", "one-gate.json"], macOS: ["ios/side"]))
    #expect(
      try rangeDivision(try range(in: folder, after: [first, side]), notReviewed: [], in: folder)
        == .dualSystem(linux: ["one-gate.json"], macOS: ["ios/a", "ios/side"]))
  }
}

/// A path that "not-reviewed" leaves out is no reason to start macOS's reviewer, nor is it in a list of what one is to judge.
@Test func whatIsNotReviewedIsNoSystems() throws {
  let passedOver = [PathNotReviewed(path: "ios/port/", why: "a port")]
  let files = ["ios/port/a": "1", "server/a": "1"]
  let alone = try division(
    before: ofBoth, files: files, notReviewed: passedOver)
  #expect(alone == .dualSystem(linux: ["server/a"], macOS: []))
  #expect(!alone.hasFiles(for: .macOS))
  let beside = try division(
    before: ofBoth, files: files.merging(["ios/a": "1"]) { $1 },
    notReviewed: passedOver)
  #expect(beside.filesToReview(for: .macOS) == ["ios/a"])
}

/// The words of a note, of a command and of a finding have one spelling of a system, and one-gate.json's is another.
@Test func aSystemIsNamedInAReviewByItsLowerCase() {
  #expect(GateSystem.allCases.map(\.reviewName) == ["linux", "macos"])
  #expect(GateSystem(reviewName: "macos") == .macOS)
  #expect(GateSystem(reviewName: "linux") == .linux)
  for none in ["macOS", "Linux", "", "bogus"] {
    #expect(GateSystem(reviewName: none) == nil, "\(none)")
  }
}

/// Why a part is one system's is so of the gate it is told of: one that runs on both is not said to run on one alone.
@Test func whyThePartsAreOfOneSystemIsToldByWhatTheGateRunsOn() {
  let commit = String(repeating: "1", count: 40)
  func told(_ systems: [GateSystem], _ why: String? = nil) -> String {
    SystemsToReview(systems: systems, whyNotDivided: why).whyThePartsAreOfOne(asOf: commit)
  }
  let alone = "its gate runs on no other system as of 111111111111"
  #expect(told([.linux]) == alone)
  #expect(told([.macOS]) == alone)
  #expect(
    told([.linux, .macOS])
      == "Linux reads the parts of a repository whose gate runs on Linux and macOS, as its gate does as of 111111111111"
  )
  #expect(
    told([.linux], "one-gate.json of 1 does not read")
      == "what its gate runs on is not known: one-gate.json of 1 does not read")
}
