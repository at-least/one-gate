import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(
  path: "../../scripts/released-is-at-the-newest-tag.sh"
).standardizedFileURL.path

/// A clone of an origin whose main has a commit for each of the versions 0.9.0 and 0.10.0, each with its tag, and one of
/// 0.11.0 with none, which the clone has checked out: 0.10.0 is the newest by its numbers and not by its letters.
private struct Released {
  let folder: String
  /// The commits of 0.9.0, 0.10.0 and 0.11.0.
  let commits: [String]

  func write(version: String) throws {
    try OneGateFixtures.write([Self.file: Self.text(version)], in: folder)
  }

  /// Moves origin's branch, and has the clone know of it.
  func moveTheBranch(to commit: String) throws {
    try git(["push", "--quiet", "--force", "origin", "\(commit):refs/heads/released"], in: folder)
  }

  func check() throws -> (end: End, text: String) {
    let (end, text) = try attemptInOneLog([script], in: folder)
    return (end, text)
  }

  static let file = "Sources/OneGateSteps/Version.swift"
  static func text(_ version: String) -> String {
    "/// This version.\npackage let oneGateVersion = \"\(version)\"\n"
  }
}

private func released(_ work: (Released) throws -> Void) throws {
  try inRepository([Released.file: Released.text("0.9.0")]) { folder in
    func head() throws -> String { try gitAnswer(["rev-parse", "HEAD"], in: folder) }
    let origin = "\(folder)/../origin.git"
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    var commits = [try head()]
    try git(["tag", "--annotate", "--message", "0.9.0", "v0.9.0"], in: folder)
    for version in ["0.10.0", "0.11.0"] {
      try write([Released.file: Released.text(version)], in: folder)
      try commit("Version \(version)", in: folder)
      commits.append(try head())
      if version == "0.10.0" {
        try git(["tag", "--annotate", "--message", version, "v\(version)"], in: folder)
      }
    }
    // names no version, and stands above each by its letters
    try git(["tag", "vNext"], in: folder)
    try git(["push", "--quiet", "origin", "main", "--tags"], in: folder)
    try work(Released(folder: folder, commits: commits))
  }
}

/// The commands a refusal gives, each a line of its own.
private func commands(in refusal: String) -> [String] {
  refusal.split(separator: "\n").filter { $0.hasPrefix("git ") }.map(String.init)
}

/// The commands of the refusal are run as they stand, and the check passes then.
@Test func aBranchReleasedThatWasNotMovedToTheNewestTagIsRefusedWithWhatMovesIt() throws {
  try released { made in
    try made.moveTheBranch(to: made.commits[0])
    let (end, text) = try made.check()
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains("released is at \(made.commits[0]) (v0.9.0)"), "\(text)")
    #expect(text.contains("the newest tag, v0.10.0, is at \(made.commits[1])"), "\(text)")
    #expect(text.contains("The version here is 0.11.0 already"), "\(text)")
    #expect(text.contains("which may be old"), "\(text)")
    let mends = commands(in: text)
    #expect(
      mends == [
        "git fetch --tags origin '+refs/heads/released:refs/remotes/origin/released'",
        "git push origin \(made.commits[1]):refs/heads/released",
      ], "\(text)")
    for mend in mends { _ = try answer(["bash", "-c", mend], in: made.folder) }
    let mended = try made.check()
    #expect(mended.end == .exited(0), "\(mended.text)")
  }
}

/// Another clone moved the branch, so the fetch alone mends it.
@Test func aRefusalByRefsThatAreOldGoesByItsFetch() throws {
  try released { made in
    try made.moveTheBranch(to: made.commits[1])
    try git(
      ["update-ref", "refs/remotes/origin/released", made.commits[0]], in: made.folder)
    let (end, text) = try made.check()
    #expect(end == .exited(1), "\(text)")
    _ = try answer(["bash", "-c", try #require(commands(in: text).first)], in: made.folder)
    let fetched = try made.check()
    #expect(fetched.end == .exited(0), "\(fetched.text)")
  }
}

@Test func aBranchReleasedThatNoFastForwardMovesIsRefusedWithNoPush() throws {
  try released { made in
    try made.moveTheBranch(to: made.commits[2])
    let (end, text) = try made.check()
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains("(a commit with no version's tag)"), "\(text)")
    #expect(commands(in: text).last == "git log v0.10.0..refs/remotes/origin/released", "\(text)")
    #expect(!text.contains("git push"), "\(text)")
  }
}

/// The version is raised by a commit that has no tag yet, and the branch is where the tag before it is.
@Test func theCommitOfAVersionPassesBeforeItsTagWhereTheBranchReleasedDoesNotLag() throws {
  try released { made in
    try made.moveTheBranch(to: made.commits[1])
    let (end, text) = try made.check()
    #expect(end == .exited(0), "\(text)")
    #expect(text == "released: it is at the newest tag, v0.10.0", "\(text)")
  }
}

/// The version is the newest tag's, or one before it, as of a branch made before that tag.
@Test(arguments: ["0.10.0", "0.9.0"])
func aBranchReleasedThatIsYetToMoveIsNotRefusedOnceItsTagIsMade(version: String) throws {
  try released { made in
    try made.moveTheBranch(to: made.commits[0])
    try made.write(version: version)
    let (end, text) = try made.check()
    #expect(end == .exited(0), "\(text)")
    #expect(
      text
        == "released: nothing to refuse, as the version here, \(version), is not above the newest tag, v0.10.0",
      "\(text)")
  }
}

@Test func aCheckoutWithNoBranchReleasedOrNoTagSaysThatItDidNotLook() throws {
  try released { made in
    let without = try made.check()
    #expect(without.end == .exited(0), "\(without.text)")
    #expect(
      without.text
        == "released: not looked at, as this checkout has no refs/remotes/origin/released",
      "\(without.text)")
    try made.moveTheBranch(to: made.commits[0])
    // vNext stays, which is no version's
    try git(["tag", "--delete", "v0.9.0", "v0.10.0"], in: made.folder)
    let untagged = try made.check()
    #expect(untagged.end == .exited(0), "\(untagged.text)")
    #expect(
      untagged.text == "released: not looked at, as this checkout has no tag v<x>.<y>.<z>",
      "\(untagged.text)")
  }
}

/// The check reads the version from the file by a pattern of its own.
@Test func theCheckOfTheBranchReleasedKnowsTheVersionOfTheProgram() throws {
  try released { made in
    try made.moveTheBranch(to: made.commits[0])
    let source = URL(fileURLWithPath: script).deletingLastPathComponent().appending(
      path: "../\(Released.file)")
    try write(
      [Released.file: try String(contentsOf: source, encoding: .utf8)], in: made.folder)
    #expect(try made.check().text.contains("The version here is \(oneGateVersion) already"))
    try made.write(version: "of a form that is no version's")
    let (end, text) = try made.check()
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains("\(Released.file) has no line "), "\(text)")
  }
}
