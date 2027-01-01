import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A repository whose origin is on GitHub, and whose git connects to a folder of this machine in its place.
private func mirrored(_ work: (_ folder: String) throws -> Void) throws {
  try inRepository([gateWorkflowPath: "a: 1\n"]) { folder in
    try setOriginOnGitHub("https://github.com/owner/app.git", in: folder)
    try git(["config", "url./srv/mirror/.insteadOf", "https://github.com/"], in: folder)
    try work(folder)
  }
}

private let gateWorkflowPath = ".github/workflows/gate.yml"

/// An origin that git's config sends to a mirror is still the repository on GitHub its address names, so that it is
/// not taken for one off GitHub, whose workflow nothing is asked of.
@Test func anOriginSentToAMirrorIsNamedByItsConfiguredAddress() throws {
  try mirrored { folder in
    let connected = try gitAnswer(["remote", "get-url", "origin"], in: folder)
    #expect(connected == "/srv/mirror/owner/app.git")
    #expect(try configuredOrigin(of: folder) == "https://github.com/owner/app.git")
    #expect(try originOnGitHub(of: folder) == "owner/app")
    #expect(try reviewedName(of: folder) == "app")
  }
}

/// The check that asks GitHub which repositories are private asks it for a repository sent to a mirror.
@Test func theCheckOfAPrivateRepositorysWorkflowHoldsThroughAMirror() throws {
  try mirrored { folder in
    let workflow = #expect(throws: Refused.self) {
      try refuseAWorkflowOfAPrivateRepository(
        repository: folder, say: { _ in }, privateRepositories: { ["owner/app"] })
    }
    #expect(workflow?.description.contains("is of owner/app, a private repository") == true)
  }
}

/// An address that git's config shortens is read as the one git makes of it; one elsewhere, or none, is off GitHub.
@Test func anOriginByAShortenedAddressIsOnGitHub() throws {
  try inRepository(["a": "a\n"]) { folder in
    #expect(try configuredOrigin(of: folder) == nil)
    #expect(try originOnGitHub(of: folder) == nil)
    let refused = #expect(throws: Refused.self) { try reviewedName(of: folder) }
    #expect(refused?.description.contains("has no origin") == true)
    try setOriginOnGitHub("gh:owner/app", in: folder)
    #expect(try originOnGitHub(of: folder) == nil)
    try git(["config", "url.https://github.com/.insteadOf", "gh:"], in: folder)
    #expect(try originOnGitHub(of: folder) == "owner/app")
  }
}

/// Each review of the repository of findings would write findings there, which wait for a review in their turn. The timer
/// that reviews every clone passes over that one, whichever address its origin has, and no other.
@Test func theCloneOfTheFindingsIsPassedOverByAnyAddressOfItAndTheOthersAreReviewed() throws {
  try inFolder { folder in
    func clone(_ name: String, from origin: String?) throws -> String {
      let clone = "\(folder)/\(name)"
      try git(["init", "--quiet", clone], in: folder)
      if let origin { try git(["remote", "add", "origin", origin], in: clone) }
      try git(["config", "url.https://github.com/.insteadOf", "gh:"], in: clone)
      return clone
    }
    func passedOver(_ clone: String, _ findings: String?) throws -> String? {
      try whyNothingIsReviewed(of: clone, findings: findings, machineFile: "/home/me/review.json")
    }
    let onGitHub = [
      "git@github.com:o/found.git", "https://github.com/o/found",
      "ssh://git@github.com/o/found.git",
      "gh:o/found", "https://github.com/O/Found.git",
    ]
    let elsewhere = "ssh://git@example.com/o/found.git"
    let clones = try onGitHub.enumerated().map { try clone("found\($0.offset)", from: $0.element) }
    let away = try clone("away", from: elsewhere)
    let others = [
      try clone("app", from: "git@github.com:o/app.git"),
      try clone("of-another", from: "https://github.com/p/found.git"),
      try clone("of-another-by-a-short-address", from: "gh:p/found"),
      try clone("in-a-folder", from: "o/found"),
    ]
    for findings in onGitHub {
      for clone in clones {
        #expect(
          try passedOver(clone, findings)
            == "\(clone) is the repository of findings that /home/me/review.json names, whose commits one-gate writes "
            + "itself, so nothing of it is reviewed", "\(findings)")
      }
      #expect(try (others + [away]).filter { try passedOver($0, findings) != nil } == [])
    }
    #expect(try passedOver(away, elsewhere) != nil)
    #expect(try (others + clones).filter { try passedOver($0, elsewhere) != nil } == [])
    // a machine's file that names no findings
    #expect(try (others + clones + [away]).filter { try passedOver($0, nil) != nil } == [])
    let without = try clone("without", from: nil)
    #expect(
      try passedOver(without, elsewhere)
        == "\(without) has no origin, so nothing of it is reviewed")
  }
}

/// A program a test wrote starts though the file it wrote is still open for writing, as it is for a moment in a child
/// that another test forks.
@Test func aProgramATestWroteStartsWhileItsFileIsOpenForWriting() throws {
  try inFolder { folder in
    try write(["tool": "#!/bin/sh\necho started\n"], in: folder)
    let open = try #require(FileHandle(forWritingAtPath: "\(folder)/tool"))
    defer { try? open.close() }
    try makeExecutable("\(folder)/tool")
    #expect(try answer(["\(folder)/tool"]) == "started")
  }
}
