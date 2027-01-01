import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What a whole run of the clone at `folder` outside a container says that it stopped at, refused before its first part,
/// where GitHub gives no private repository. In a process of its own, as it sets a variable of the whole process.
private func stopped(in folder: String, refusal: String) throws -> WhereAGateStopped {
  let file = "\(folder)/../stopped"
  unsafe setenv(whereItStoppedVariable, file, 1)
  var said: [Line] = []
  let status = gateRun(
    ["test", "--all"], on: [.linux, .macOS], repository: folder, inAContainer: false,
    say: { said.append($0) }, privateRepositories: { [] },
    parts: { [Part("src") { (_) throws(PartStopped) in }] })
  try #require(status == 1, "\(said)")
  try #require("\(said)".contains(refusal), "\(said)")
  return try WhereAGateStopped.read(from: file)
}

/// A clone whose origin, by its address, is on GitHub and holds its first commit, `files`.
private func withCloneOfGitHubs(
  _ files: [String: String], _ work: (String) throws -> Void
) throws {
  try inRepository(files) { folder in
    try setOriginOnGitHub("git@github.com:owner/app.git", in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try work(folder)
  }
}

private let workflow = [gateWorkflow: gateWorkflowToWrite]

// Each look is told by its own name: a note says which refused, and nobody reads it on the machine that ran the gate.

@Test func aRefusalForGitHubsWorkflowIsToldAsThatLook() async {
  await #expect(processExitsWith: .success) {
    try withCloneOfGitHubs(["src/a": "1"]) { folder in
      let at = try stopped(in: folder, refusal: "it has no \(gateWorkflow)")
      try #require(at == .look(.workflow))
    }
  }
}

@Test func aRefusalForAKeyIsToldAsThatLook() async {
  await #expect(processExitsWith: .success) {
    try withCloneOfGitHubs(workflow) { folder in
      try write(["notes.md": "\(madeUpToken)\n"], in: folder)
      let at = try stopped(in: folder, refusal: "notes.md:1, not committed: a GitHub token")
      try #require(at == .look(.keysAndPlaintext))
    }
  }
}

@Test func aRefusalForAPlansReviewIsToldAsThatLook() async {
  await #expect(processExitsWith: .success) {
    try withCloneOfGitHubs(workflow) { folder in
      try write(["plans/20261218-a.md": "# A\n", "src/a.swift": "let a = 1\n"], in: folder)
      let at = try stopped(in: folder, refusal: "plans/20261218-a.md is not committed")
      try #require(at == .look(.planReviews))
    }
  }
}

@Test func aRefusalForACommitsTrailersIsToldAsThatLook() async {
  await #expect(processExitsWith: .success) {
    try withCloneOfGitHubs(workflow) { folder in
      try git(["commit", "--quiet", "--allow-empty", "--message", "No trailer"], in: folder)
      let at = try stopped(in: folder, refusal: "git reads no Gate: and Untested: trailer")
      try #require(at == .look(.trailers))
    }
  }
}

/// A clone that one look refuses, and what a gate of it is given.
private struct WhatALookRefuses {
  var systems: [GateSystem] = [.linux, .macOS]
  var part = Part("src") { (_) throws(PartStopped) in }
  /// Written once the first commit stands on origin.
  var written: [String: String] = [:]
  var lacksTheWorkflow = false
  var lacksTheTrailers = false
  var refusal: String
}

private let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux

/// What each look refuses, nil for one that `one-gate test` alone makes: a look that is added has to say here too which it
/// is.
private func refused(by look: LookBeforeTheParts) -> WhatALookRefuses? {
  switch look {
  case .description:
    WhatALookRefuses(
      systems: [.current], part: Part("src", on: other) { (_) throws(PartStopped) in },
      refusal: "the part src is left to \(other.rawValue), where")
  case .workflow: WhatALookRefuses(lacksTheWorkflow: true, refusal: "it has no \(gateWorkflow)")
  case .keysAndPlaintext:
    WhatALookRefuses(
      written: ["notes.md": "\(madeUpToken)\n"],
      refusal: "notes.md:1, not committed: a GitHub token")
  case .planReviews:
    WhatALookRefuses(
      written: ["plans/20261218-a.md": "# A\n", "src/a.swift": "let a = 1\n"],
      refusal: "plans/20261218-a.md is not committed")
  case .trailers:
    WhatALookRefuses(lacksTheTrailers: true, refusal: "git reads no Gate: and Untested: trailer")
  case .containerFile: WhatALookRefuses(refusal: "\(containerFile) is not there")
  case .standard, .image, .packages: nil
  }
}

private func said(
  _ words: [String], in folder: String, of one: WhatALookRefuses
) -> (status: Int32, lines: [Line]) {
  var lines: [Line] = []
  let status = gateRun(
    words, on: one.systems, repository: folder, inAContainer: false,
    say: { lines.append($0) }, privateRepositories: { [] }, parts: { [one.part] })
  return (status, withoutTheWaitForMemory(lines).map(withoutTheMachine))
}

/// Whoever waits for another machine is to be refused before by the very words the run there would end with.
@Test(arguments: LookBeforeTheParts.allCases)
func whatALookRefusesBeforeATestItRefusesAloneWithTheSameWordsAndStatus(
  _ look: LookBeforeTheParts
) throws {
  guard let one = refused(by: look) else {
    #expect(look.madeWithNoTool == nil)
    return
  }
  // a run of the changed steps needs no Dockerfile
  for words in look == .containerFile ? [["--all"]] : [[], ["--all"]] {
    try withCloneOfGitHubs(one.lacksTheWorkflow ? ["src/a": "1"] : workflow) { folder in
      try write(one.written, in: folder)
      if one.lacksTheTrailers {
        try git(["commit", "--quiet", "--allow-empty", "--message", "No trailer"], in: folder)
      }
      let alone = said([lookBeforeTest] + words, in: folder, of: one)
      let ofTheTest = said(["test"] + words, in: folder, of: one)
      #expect(alone.status == 1)
      #expect(alone.status == ofTheTest.status)
      #expect(alone.lines == ofTheTest.lines)
      guard case .failed(let last)? = alone.lines.last else {
        Issue.record("\(alone.lines)")
        return
      }
      #expect(last.contains(one.refusal), "\(last)")
    }
  }
}

/// The run may go to a machine of either system, so it is judged by what the gate names and not by this machine's.
@Test func theDockerfileIsLookedForWhereTheGateNamesLinuxOnEachSystem() throws {
  try withCloneOfGitHubs(workflow) { folder in
    for (systems, words, status) in [
      ([.linux], ["--all"], 1), ([.linux], [], 0), ([.macOS], ["--all"], 0), ([.macOS], [], 0),
    ] as [([GateSystem], [String], Int32)] {
      let ran = said([lookBeforeTest] + words, in: folder, of: .init(systems: systems, refusal: ""))
      #expect(ran.status == status, "\(systems) \(words): \(ran.lines)")
    }
  }
}

/// Each line tells its look's time, and the last that this was no gate.
@Test func theLooksAloneSayTheirSecondsAndThatTheyAreNoPass() throws {
  try withCloneOfGitHubs(workflow.merging([containerFile: "FROM swift:6.4.3-trixie\n"]) { $1 }) {
    folder in
    let ran = said([lookBeforeTest, "--all"], in: folder, of: .init(refusal: ""))
    #expect(ran.status == 0, "\(ran.lines)")
    // the description says nothing of its own here, and the last line is of them all
    let looks = LookBeforeTheParts.allCases.filter { $0.madeWithNoTool != nil }
    #expect(ran.lines.count == looks.count, "\(ran.lines)")
    for line in ran.lines {
      guard case .passed(let text) = line else {
        Issue.record("\(line)")
        continue
      }
      #expect(text.hasSuffix(" (0s)"), "\(text)")
    }
    #expect(
      ran.lines.last
        == .passed(
          "gate: the looks that one-gate test --all makes first passed, and nothing else was looked at: this is no pass, "
            + "as the standard and the steps are left to one-gate test --all (0s)"))
    let word = said([lookBeforeTest, "--note"], in: folder, of: .init(refusal: ""))
    #expect(word.status == 1)
    #expect(
      word.lines == [
        .failed(
          "gate: one-gate look-before-test takes no --note: one-gate look-before-test [--all]")
      ])
  }
}

/// Held in the container alone it would come after the image's build and the fetch of the packages read with a key, whose
/// failure is told as the machine's.
@Test func aRefusalForPinsOfAnotherManifestIsToldBeforeTheContainerIsBegun() async {
  await #expect(processExitsWith: .success) {
    let stale = #"{"originHash": "00", "pins": [], "version": 3}"#
    let files = [
      "Package.swift": "// swift-tools-version: 6.2\n", "Package.resolved": stale,
      containerFile: "FROM swift:6.4.3-trixie\n",
    ]
    try withCloneOfGitHubs(files.merging(workflow) { $1 }) { folder in
      let at = try stopped(in: folder, refusal: "Package.resolved: its originHash is 00…")
      try #require(at == .look(.standard))
    }
  }
}

/// A step of a container's may delete the home folder's files, that of the gate's end among them: the step is told all the
/// same, and where nothing can be written the run ends as it would, and says so.
@Test func theStepThatFailedIsToldThoughTheFolderOfItsFileIsGone() async {
  await #expect(processExitsWith: .success) {
    try inRepository(["a": "1"]) { folder in
      let part = Part("p") { (steps) throws(PartStopped) in
        try steps.step("unit") { throw Refused("no") }
      }
      func ran(sayingItIn file: String) throws -> [Line] {
        unsafe setenv(whereItStoppedVariable, file, 1)
        var said: [Line] = []
        let status = runGate([part], repository: folder, run: .all) { said.append($0) }
        try #require(status == 1, "\(said)")
        try #require(said.last == .failed("gate: failed at p/unit"), "\(said)")
        return said
      }
      let gone = "\(folder)/../gone/stopped"
      _ = try ran(sayingItIn: gone)
      let read = try WhereAGateStopped.read(from: gone)
      try #require(read == .parts(["failed at p/unit"]))
      // no folder can be made in a file
      let said = "\(try ran(sayingItIn: "\(folder)/a/stopped"))"
      try #require(
        said.contains("gate: where it stopped cannot be written for the program"), "\(said)")
    }
  }
}

@Test func aFileThatDoesNotSayWhereAGateStoppedIsRefusedWithWhatToLookFor() throws {
  try inFolder { folder in
    try write(["stopped": "a step's own words"], in: folder)
    let refused = #expect(throws: Refused.self) {
      try WhereAGateStopped.read(from: "\(folder)/stopped")
    }
    let said = "\(try #require(refused))"
    #expect(said.contains("look for a step that writes over it"), "\(said)")
    #expect(said.hasSuffix("It holds: a step's own words"), "\(said)")
  }
}
