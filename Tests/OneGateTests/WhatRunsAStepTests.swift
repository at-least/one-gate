import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().path

private let folder = "Sources/OneGateSteps"
private let table = "TableOfCounts.swift"

/// The files the hash leaves out, as a change of a count, of the hash itself or of the version changes no step's run,
/// each with the names it declares, and it may declare no other.
private let leftOut = [
  table: ["countsOfSteps", "hashOfWhatRunsAStep", "whyNoOtherCountIsRaised"],
  "Version.swift": ["oneGateVersion"],
]

/// The SHA-256 of all that runs and judges a step in the checkout `root`: the target's files by their names, but those of
/// `leftOut`, the versions of the packages it is built of, and how Package.swift says that it is built. A file that is no
/// Swift is hashed too, as SwiftPM would take one as a resource or refuse it; a hidden one it passes over.
private func hash(ofWhatRunsAStepIn root: String) throws -> String {
  var whole = Data()
  let files = try FileManager.default.subpathsOfDirectory(atPath: "\(root)/\(folder)").sorted()
  for file in files
  where leftOut[file] == nil && !file.split(separator: "/").contains(where: { $0.hasPrefix(".") })
    && !isFolder("\(root)/\(folder)/\(file)")
  {
    let bytes = try Data(contentsOf: URL(fileURLWithPath: "\(root)/\(folder)/\(file)"))
    whole.append(Data("\(file) \(bytes.count)\n".utf8) + bytes)
  }
  for package in try packages(in: root) { whole.append(Data("\(package)\n".utf8)) }
  for text in try howItIsBuilt(in: root) { whole.append(Data("\(text)\n".utf8)) }
  return try inFolder { scratch in
    try whole.write(to: URL(fileURLWithPath: "\(scratch)/whole"))
    return try sha256(of: "\(scratch)/whole")
  }
}

/// The words of the package that say what it is called, gives, takes and is made of, and nothing of how a target is built.
/// What of them is OneGateSteps' own is hashed by itself.
private let wordsOfNoBuild: Set<Substring> = ["name", "products", "dependencies", "targets"]

/// What Package.swift says of how the target is built: the version of the tools that read it, the target's own words, its
/// settings and plugins among them, each constant of the file that those name (`strict`), and the package's words that hold
/// for each target (`platforms:`, `swiftLanguageModes:`), with all that the file does to the package after it.
private func howItIsBuilt(in root: String) throws -> [String] {
  let manifest = try String(contentsOfFile: "\(root)/Package.swift", encoding: .utf8)
  let tools = try #require(
    manifest.split(separator: "\n").first.map(String.init), "Package.swift is empty")
  let begin = try #require(
    manifest.firstRange(of: #/\.target\(\s*name: "OneGateSteps"/#),
    "Package.swift has no target OneGateSteps written as before"
  ).lowerBound
  var open = 0
  let end = try #require(
    manifest[begin...].firstIndex {
      if $0 == "(" { open += 1 }
      if $0 == ")" { open -= 1 }
      return $0 == ")" && open == 0
    }, "the target OneGateSteps of Package.swift does not end")
  let target = String(manifest[begin...end])
  // each from its let to the line before the next word that stands at the start of one
  let constants = manifest.matches(
    of: #/^let (?<name>\w+)\b.*?(?=^[\w\/])/#.anchorsMatchLineEndings().dotMatchesNewlines()
  ).filter { constant in
    target.split { !$0.isLetter && !$0.isNumber && $0 != "_" }.contains(constant.output.name)
  }.map { String($0.output.0) }
  // as the layout has it: a word of the package's own stands two in, and its end at the start of a line
  let package = try #require(
    manifest.firstMatch(
      of: #/^let package = Package\(\n(?<words>.*?)^\)\n(?<after>.*)/#.anchorsMatchLineEndings()
        .dotMatchesNewlines()), "Package.swift has no package written as before"
  ).output
  let words = package.words.matches(
    of: #/^  (?<word>\w+):.*?(?=^  \w+:|\z)/#.anchorsMatchLineEndings().dotMatchesNewlines())
  let ofNoBuild = words.map(\.output.word).filter(wordsOfNoBuild.contains)
  try #require(
    Set(ofNoBuild) == wordsOfNoBuild,
    "the words of Package.swift's package are not read: \(ofNoBuild)")
  let ofEach = words.filter { !wordsOfNoBuild.contains($0.output.word) }.map { String($0.output.0) }
  return [tools, target] + constants + ofEach
    + (package.after.isEmpty ? [] : [String(package.after)])
}

/// Each package the target is built of, as `process-runner 0.9.0 <its commit>`.
private func packages(in root: String) throws -> [String] {
  struct Resolved: Decodable {
    struct Pin: Decodable {
      struct State: Decodable {
        let revision: String
        let version: String?
      }
      let identity: String
      let state: State
    }
    let pins: [Pin]
  }
  let manifest = try String(contentsOfFile: "\(root)/Package.swift", encoding: .utf8)
  let target = try #require(
    manifest.firstMatch(
      of: #/name: "OneGateSteps",\s*dependencies: \[(?<these>.*?)\],\s*swiftSettings/#
        .dotMatchesNewlines()), "Package.swift has no target OneGateSteps written as before")
  let named = target.output.these.matches(of: #/\.product\(name: "\w+", package: "([\w-]+)"\)/#)
  // a target of this package that it took would be hashed by nothing
  let others = target.output.these.replacing(#/\.product\([^)]*\)/#, with: "").filter {
    !$0.isWhitespace && $0 != ","
  }
  try #require(
    others.isEmpty, "OneGateSteps is built of \(others) too, whose sources no hash holds")
  let pins = try JSONDecoder().decode(
    Resolved.self, from: Data(contentsOf: URL(fileURLWithPath: "\(root)/Package.resolved"))
  ).pins
  return try named.map { String($0.output.1) }.sorted().map { name in
    let pin = try #require(pins.first { $0.identity == name }, "Package.resolved pins no \(name)")
    return "\(name) \(pin.state.version ?? "") \(pin.state.revision)"
  }
}

/// The commands that show what changed since the hash `written` was: what differs from the commit that wrote it, and the
/// files of the target that git does not hold yet, which no diff shows. That commit need not be the table's last, and may
/// be a merge, whose own change git leaves out unless it is asked. Where several brought the hash in, as a merge that took
/// one side's does, it is the oldest, as the hash is of the sources that one held; and HEAD where no commit holds it yet.
private func commandsThatShow(whatChangedSince written: String) -> [String] {
  [
    "git diff \(commit(thatBroughtIn: written)) -- \(folder) Package.swift Package.resolved",
    "git status --short -- \(folder)",
  ]
}

/// The command for a hash that was written in a commit which this history does not hold, as one picked or rebased onto it:
/// the sources it is of are in no commit here, and the one that brought it in may hold others already. So that one's own
/// change is shown too, from its parent on.
private func commandThatShows(sinceThePickOf written: String) -> String {
  "git diff \(commit(thatBroughtIn: written))^ -- \(folder) Package.swift Package.resolved"
}

private func commit(thatBroughtIn written: String) -> String {
  "$(git log --topo-order --format=%h --diff-merges=first-parent --no-patch -S\(written) -- "
    + "\(folder)/\(table) | tail -1 | grep . || echo HEAD)"
}

/// What the table's sentence is to be replaced with, whose own words are for whoever looked at the change to write.
private let toBeWritten = "<what changed, and why>"

/// Why the checkout `root` is refused, whose table holds `written` and `why`; nil where the hash is that and the sentence is
/// of it.
private func refusal(in root: String, holding written: String, because why: String) throws
  -> String?
{
  let now = try hash(ofWhatRunsAStepIn: root)
  let ofNow = "\(now.prefix(8)): "
  if now == written, why.hasPrefix(ofNow), why.count > ofNow.count, !why.contains(toBeWritten) {
    return nil
  }
  return """
    \(folder), its words in Package.swift, or the version of a package it is built of, is not what \(folder)/\(table) was written for, so whether \
    the passes that steps have still hold is not said. These show what changed since the hash there was written, and which files git does not hold yet:
    \(commandsThatShow(whatChangedSince: written).joined(separator: "\n"))
    Where they show nothing, the hash was written in a commit that this history does not hold, as after a pick or a rebase, \
    and this shows what changed since the parent of the commit that brought it in here:
    \(commandThatShows(sinceThePickOf: written))
    Look at each change there, then do one of the two in the table:
    - where a step that passed before could fail now, or is run otherwise: raise its count by one, "everyStep" or that of \
    each kind it is of, write what is stricter now as its words, and write both lines below;
    - where no step that passed before could fail now and none is run otherwise: write both lines below alone.
    In the second line stands, in one sentence, what changed and why no step, or none of another count than those raised, \
    could fail by it that passed before, nor runs otherwise.
    package let hashOfWhatRunsAStep =
      "\(now)"
    package let whyNoOtherCountIsRaised =
      "\(ofNow)\(toBeWritten)"
    """
}

@Test func aChangeOfWhatRunsAStepIsCountedOrSaidToBeNone() throws {
  if let refused = try refusal(
    in: root, holding: hashOfWhatRunsAStep, because: whyNoOtherCountIsRaised)
  {
    Issue.record("\(refused)")
  }
}

/// A copy of what the hash is of, in a folder of its own, which `work` changes.
private func inACopy(_ work: (_ root: String) throws -> Void) throws {
  try inFolder { copy in
    try FileManager.default.createDirectory(
      atPath: "\(copy)/Sources", withIntermediateDirectories: true)
    for path in [folder, "Package.swift", "Package.resolved"] {
      try FileManager.default.copyItem(atPath: "\(root)/\(path)", toPath: "\(copy)/\(path)")
    }
    try work(copy)
  }
}

@Test func aPlantedChangeOfASourceIsRefusedWithTheTwoWaysToGoAndTheHashToWrite() throws {
  let before = try hash(ofWhatRunsAStepIn: root)
  let why = "\(before.prefix(8)): only a comment changed"
  func change(_ file: String, _ text: String, _ other: String, in copy: String) throws {
    let held = try String(contentsOfFile: "\(copy)/\(file)", encoding: .utf8)
    try #require(held.contains(text), "\(file) holds no \(text)")
    try write([file: held.replacingOccurrences(of: text, with: other)], in: copy)
  }
  let revision = try #require(packages(in: root).first?.split(separator: " ").last.map(String.init))
  for (file, text, other) in [
    ("\(folder)/Parts.swift", "failed after", "ended after"),
    ("Package.resolved", revision, String(revision.reversed())),
    ("Package.swift", "  .strictMemorySafety(),\n", ""),
    ("Package.swift", "tools-version: ", "tools-version: 1"),
    ("Package.swift", ".macOS(.v26)", ".macOS(.v27)"),
    ("Package.swift", "\n  ]\n)\n", "\n  ],\n  swiftLanguageModes: [.v5]\n)\n"),
    (
      "Package.swift", "\n  ]\n)\n",
      "\n  ]\n)\nfor target in package.targets { target.swiftSettings = [] }\n"
    ),
    (
      "Package.swift", "\"process-runner\")],\n      swiftSettings: strict)",
      "\"process-runner\")],\n      swiftSettings: strict, plugins: [\"Words\"])"
    ),
  ] {
    try inACopy { copy in
      #expect(try refusal(in: copy, holding: before, because: why) == nil)
      try change(file, text, other, in: copy)
      let refused = try #require(try refusal(in: copy, holding: before, because: why), "\(file)")
      let now = try hash(ofWhatRunsAStepIn: copy)
      #expect(now != before)
      for said in [
        "raise its count by one", "write both lines below alone", "\"\(now)\"",
        "git diff $(git log", "git status --short", "after a pick or a rebase",
        commandThatShows(sinceThePickOf: before),
      ] {
        #expect(refused.contains(said), "\(refused)")
      }
    }
  }
  // a new file, of Swift or not, but one that SwiftPM passes over
  try inACopy { copy in
    for name in ["New.swift", "words.json", ".DS_Store"] {
      try write(["\(folder)/\(name)": ""], in: copy)
      #expect(
        try (refusal(in: copy, holding: before, because: why) == nil) == name.hasPrefix("."),
        "\(name)")
      try FileManager.default.removeItem(atPath: "\(copy)/\(folder)/\(name)")
      #expect(try refusal(in: copy, holding: before, because: why) == nil)
    }
  }
  // a count that is raised and the next version change no source it is of
  try inACopy { copy in
    try change("\(folder)/\(table)", "StepCount(1", "StepCount(2", in: copy)
    try change("\(folder)/Version.swift", "\(oneGateVersion)", "9.9.9", in: copy)
    #expect(try refusal(in: copy, holding: before, because: why) == nil)
  }
}

/// The hash written by a merge, a source changed after it, and then the table alone, for another line of it.
@Test func theCommandsOfTheRefusalShowEachChangeSinceTheHashWasWritten() throws {
  let written = String(repeating: "a", count: 64)
  let source = "\(folder)/Parts.swift"
  try inRepository([source: "one\n", "\(folder)/\(table)": "before\n"]) { repository in
    let main = try gitAnswer(["branch", "--show-current"], in: repository)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    try git(["switch", "--quiet", "--create", "side"], in: repository)
    try write(["side": ""], in: repository)
    try commit("side", in: repository)
    try git(["switch", "--quiet", main], in: repository)
    try write(["main": ""], in: repository)
    try commit("main", in: repository)
    try git(["merge", "--quiet", "--no-ff", "--no-commit", "side"], in: repository)
    try write(["\(folder)/\(table)": "\(written)\n"], in: repository)
    try commit("merge", in: repository)
    try write([source: "two\n"], in: repository)
    try commit("a source, with no hash", in: repository)
    try write(["\(folder)/\(table)": "\(written)\nanother line\n"], in: repository)
    try commit("the table alone", in: repository)
    try write(["\(folder)/New.swift": ""], in: repository)
    let shown = try commandsThatShow(whatChangedSince: written).map {
      try answer(["sh", "-c", $0], in: repository)
    }
    #expect(shown[0].contains("-one\n+two\n"), "\(shown)")
    #expect(!shown[0].contains("-before"), "\(shown)")
    #expect(shown[1].contains("?? \(folder)/New.swift"), "\(shown)")
  }
}

/// Two branches that each change a source and write their own hash, the merge of which conflicts in the table and takes the
/// merged-in side's: that side's commit wrote the hash for its own sources, and the merge brought in the other's change.
@Test func theCommandsOfTheRefusalShowWhatAMergeBroughtInBesideTheHashItTook() throws {
  let (ours, theirs) = (String(repeating: "a", count: 64), String(repeating: "b", count: 64))
  let sources = ["\(folder)/Ours.swift": "one\n", "\(folder)/Theirs.swift": "one\n"]
  try inRepository(sources.merging(["\(folder)/\(table)": "before\n"]) { $1 }) { repository in
    let main = try gitAnswer(["branch", "--show-current"], in: repository)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    try git(["switch", "--quiet", "--create", "side"], in: repository)
    try write(
      ["\(folder)/Theirs.swift": "theirs\n", "\(folder)/\(table)": "\(theirs)\n"], in: repository)
    try commit("theirs", in: repository)
    try git(["switch", "--quiet", main], in: repository)
    try write(
      ["\(folder)/Ours.swift": "ours\n", "\(folder)/\(table)": "\(ours)\n"], in: repository)
    try commit("ours", in: repository)
    let merged = try gitAttempt(
      ["merge", "--quiet", "--no-ff", "--no-commit", "side"], in: repository)
    try #require(merged.end == .exited(1), "\(merged.log)")
    // their hash, and a sentence of the merge's own, by which the table is neither side's
    try write(["\(folder)/\(table)": "\(theirs)\nof both\n"], in: repository)
    try commit("merge", in: repository)
    let shown = try answer(
      ["sh", "-c", commandsThatShow(whatChangedSince: theirs)[0]], in: repository)
    #expect(shown.contains("-one\n+ours\n"), "\(shown)")
    #expect(!shown.contains("+theirs"), "\(shown)")
  }
}

/// Two branches that each change a source and write their own hash, one picked onto the other, whose conflict in the table
/// was resolved by the picked one's hash.
@Test func theCommandOfTheRefusalForAPickShowsWhatThePickedCommitChanged() throws {
  let (ours, theirs) = (String(repeating: "a", count: 64), String(repeating: "b", count: 64))
  let sources = ["\(folder)/Ours.swift": "one\n", "\(folder)/Theirs.swift": "one\n"]
  try inRepository(sources.merging(["\(folder)/\(table)": "before\n"]) { $1 }) { repository in
    let main = try gitAnswer(["branch", "--show-current"], in: repository)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    try git(["switch", "--quiet", "--create", "side"], in: repository)
    try write(
      ["\(folder)/Theirs.swift": "theirs\n", "\(folder)/\(table)": "\(theirs)\n"], in: repository)
    try commit("theirs", in: repository)
    try git(["switch", "--quiet", main], in: repository)
    try write(
      ["\(folder)/Ours.swift": "ours\n", "\(folder)/\(table)": "\(ours)\n"], in: repository)
    try commit("ours", in: repository)
    let picked = try gitAttempt(["cherry-pick", "--no-commit", "side"], in: repository)
    try #require(picked.end == .exited(1), "\(picked.log)")
    try write(["\(folder)/\(table)": "\(theirs)\n"], in: repository)
    try commit("theirs, picked", in: repository)
    func shown(_ command: String) throws -> String {
      try answer(["sh", "-c", command], in: repository)
    }
    #expect(try shown(commandsThatShow(whatChangedSince: theirs)[0]) == "")
    let ofThePick = try shown(commandThatShows(sinceThePickOf: theirs))
    #expect(ofThePick.contains("-one\n+theirs"), "\(ofThePick)")
  }
}

/// All that changed is staged, the table with its new hash too.
@Test func theCommandsOfTheRefusalShowWhatIsStagedWhereNoCommitHoldsTheHash() throws {
  let source = "\(folder)/Parts.swift"
  try inRepository([source: "one\n", "\(folder)/\(table)": "before\n"]) { repository in
    let written = String(repeating: "a", count: 64)
    try write([source: "two\n", "\(folder)/\(table)": "\(written)\n"], in: repository)
    try git(["add", "--all"], in: repository)
    let shown = try answer(
      ["sh", "-c", commandsThatShow(whatChangedSince: written)[0]], in: repository)
    #expect(shown.contains("-one\n+two\n"), "\(shown)")
  }
}

/// Else a new hash alone would be the shortest way past the refusal, with nobody having looked at what changed.
@Test func theHashAloneIsRefusedWithoutTheSentenceOnTheSourcesItIsOf() throws {
  let now = try hash(ofWhatRunsAStepIn: root)
  for why in [
    "00000000: only a comment changed", "only a comment changed", "", "\(now.prefix(8)): ",
    "\(now.prefix(8)): \(toBeWritten)",
  ] {
    #expect(try refusal(in: root, holding: now, because: why) != nil, "\(why)")
  }
  let said = "\(now.prefix(8)): only a comment changed"
  #expect(try refusal(in: root, holding: now, because: said) == nil)
}

@Test func theDigitsBesideEachCountAreThoseOfItsWords() throws {
  let all =
    [("everyStep", countsOfSteps.everyStep)]
    + KindOfAStep.allCases.map { ("\($0)", countsOfSteps.of($0)) }
  try inFolder { folder in
    for (count, held) in all {
      try write(["words": held.stricter], in: folder)
      let digits = try sha256(of: "\(folder)/words").prefix(8)
      #expect(
        held.written.sha256 == digits,
        "\(table) holds other digits than those of the words of \(count): write sha256: \"\(digits)\" there"
      )
    }
  }
}

/// Else a change of what runs a step could stand in one of them unseen.
@Test func theFilesTheHashLeavesOutDeclareTheirOwnNamesAlone() throws {
  for (file, names) in leftOut {
    let code = try String(contentsOfFile: "\(root)/\(folder)/\(file)", encoding: .utf8)
      .split(separator: "\n").filter { !$0.hasPrefix("//") }.joined(separator: "\n")
    let declared = code.matches(
      of: #/\b(?:func|var|let|struct|class|enum|extension|actor|typealias|protocol|import)\s+(\w+)/#
    ).map { String($0.output.1) }
    #expect(declared == names, "\(file)")
  }
}
