import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Foundation rounds such a time up to a second's billionth nanosecond, which the system refuses to set.
@Test func theTreeIsWrittenWhateverTheTimeOfGitsIndex() throws {
  let id = try inRepository(["a": "a"]) { folder in
    try run(
      ["touch", "-d", "2026-12-15T10:00:00.999999500", "\(folder)/.git/index"],
      output: .ofThisProcess, errors: .ofThisProcess)
    return try Repository(holding: folder).writeTree().id
  }
  #expect(id.count == 40)
}

/// A file outside a sparse checkout's cone that is on the disk is of the tree as it stands there, so no pass is noted of
/// files that were not those tested. One that is not on the disk makes the tree one that is not trusted.
@Test func theTreeHoldsWhatIsOnTheDiskOutsideASparseCheckoutsCone() throws {
  try inRepository(["in/a": "1", "out/b": "1"]) { folder in
    let repository = try Repository(holding: folder)
    try git(["sparse-checkout", "set", "--cone", "in"], in: folder)
    #expect(try repository.writeTree().untrustedBecause?.description.contains("out/b") == true)
    try write(["out/b": "2", "out/c": "3"], in: folder)
    let (id, untrusted) = try repository.writeTree()
    #expect(untrusted == nil)
    #expect(try gitAnswer(["show", "\(id):out/b"], in: folder) == "2")
    #expect(try gitAnswer(["show", "\(id):out/c"], in: folder) == "3")
  }
}

/// The index that the tree is written by, and that the look at what is not committed and the attributes of a tree are
/// written by, is OneGate's own: no hook of the user's hears of it, and none of it stays in the repository's git folder.
@Test func aScratchIndexLeavesNothingInTheRepositoryAndRunsNoHook() throws {
  try inRepository(["a": "1"]) { folder in
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/.gitattributes", withDestinationPath: "* -diff")
    try commit("A link", in: folder)
    let heard = "\(folder)/../heard"
    try write([".git/hooks/post-index-change": "#!/bin/sh\necho heard >>'\(heard)'\n"], in: folder)
    try makeExecutable("\(folder)/.git/hooks/post-index-change")
    try git(["config", "core.hooksPath", "\(folder)/.git/hooks"], in: folder)
    try git(["config", "core.splitIndex", "true"], in: folder)
    try write(["a": "2", "b": "3"], in: folder)
    try? FileManager.default.removeItem(atPath: heard)
    let held = { try FileManager.default.contentsOfDirectory(atPath: "\(folder)/.git").sorted() }
    let before = try held()
    _ = try Repository(holding: folder).writeTree()
    #expect(!FileManager.default.fileExists(atPath: heard), "the tree of the files")
    #expect(try held() == before, "the tree of the files")
    var look = LookAtWhatIsPublished(repository: folder)
    try look.readWhatIsNotCommitted(since: "HEAD")
    try look.read(commits: [gitAnswer(["rev-parse", "HEAD"], in: folder)])
    #expect(!FileManager.default.fileExists(atPath: heard), "the look")
    #expect(try held() == before, "the look")
  }
}

/// One that git lists and the checkout lacks is none of the files. One in a folder that this user may not look into is there,
/// so the list is refused and is not one without it, by which a step that reads it would be skipped.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may look into a folder whatever its rights, so none is refused: run this test as another user"
  )
)
func aFileThatIsThereAndIsNotReadIsNotLeftOutOfTheRepositorysFiles() throws {
  try inRepository(["a": "1", "gone": "1", "kept/b": "1"]) { folder in
    try FileManager.default.removeItem(atPath: "\(folder)/gone")
    let repository = try Repository(holding: folder)
    #expect(try repository.files().sorted() == ["a", "kept/b"])
    let kept = "\(folder)/kept"
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: kept)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: kept)
    }
    let refused = #expect(throws: NotRead.self) { try repository.files() }
    #expect(refused?.path.hasSuffix("/kept/b") == true)
  }
}
