import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// As git-crypt writes a file: what it begins with, then bytes.
private let encrypted = "\0GITCRYPT\0 of twelve and more"
private let secret = "PASSWORD=hunter2\n"

/// A repository whose origin holds a commit of README.md and `published`, and none of what `work` commits.
private func inAClone(
  published: [String: String] = [:], _ work: (String) throws -> Void
) throws {
  try inRepository(["README.md": "a\n"].merging(published) { $1 }) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try work(folder)
  }
}

/// The place of a file told of the commit `commit`.
private func place(_ path: String, of commit: String = "HEAD", in folder: String) throws -> String {
  "commit \(try gitAnswer(["rev-parse", "--short", commit], in: folder)), \(path): in plaintext"
}

/// What the look at a push finds in the commits origin lacks.
private func unpublished(_ folder: String) throws -> [String] {
  try #require(try keysAndPlaintextUnpublished(repository: folder)).ofGitCrypt.inPlaintext
}

private func refused(ofCommit commit: String = "HEAD", in folder: String) -> String? {
  do {
    _ = try refuseKeysAndPlaintextInTheCommit(of: commit, repository: folder)
    return nil
  } catch { return "\(error)" }
}

struct CommitOfSecrets: CustomTestStringConvertible {
  let testDescription: String
  var published: [String: String] = [:]
  let files: [String: String]
  var removed: [String] = []
  /// Of the files, those that are told.
  var told: [String] = []
}

@Test(arguments: [
  CommitOfSecrets(
    testDescription: "a secret in plaintext",
    files: [
      ".gitattributes": "secrets/** filter=git-crypt diff=git-crypt\n", "secrets/a b": secret,
      "c": "c\n",
    ],
    told: ["secrets/a b"]),
  CommitOfSecrets(
    testDescription: "one of a key with a name",
    published: [".gitattributes": "*.env filter=git-crypt-me\n"],
    files: ["app/x.env": secret], told: ["app/x.env"]),
  CommitOfSecrets(
    testDescription: "one of a filter given by a macro",
    published: [".gitattributes": "[attr]secret filter=git-crypt\n*.env secret\n"],
    files: ["x.env": secret],
    told: ["x.env"]),
  CommitOfSecrets(
    testDescription:
      "encrypted ones, an empty one, one of another filter, and the .gitattributes of the folder",
    files: [
      "s/.gitattributes": "* filter=git-crypt\n", "s/a": encrypted, "s/empty": "",
      "b/.gitattributes": "* filter=git-crypted\nc -filter\n", "b/a": secret, "b/c": secret,
    ]),
  CommitOfSecrets(
    testDescription: "attributes that come after the secret, of which all are asked",
    published: ["s/a": secret, "s/b": encrypted, "c": "c\n"],
    files: [".gitattributes": "s/** filter=git-crypt\n"],
    told: ["s/a"]),
  CommitOfSecrets(
    testDescription: "attributes that are gone, which had kept a file from the filter",
    published: [
      ".gitattributes": "s/** filter=git-crypt\n", "s/t/.gitattributes": "a -filter\n",
      "s/t/a": secret,
    ],
    files: [:], removed: ["s/t/.gitattributes"], told: ["s/t/a"]),
  CommitOfSecrets(
    testDescription: "a file beside a secret that stood in plaintext before",
    published: [".gitattributes": "s/** filter=git-crypt\n", "s/a": secret], files: ["c": "c\n"]),
  CommitOfSecrets(
    testDescription:
      "a file beneath a .gitattributes that is encrypted, by which git reads no attribute",
    published: ["s/.gitattributes": encrypted],
    files: ["s/t/a": secret, "s/b": encrypted, "sa": "a\n"],
    told: ["s/t/a"]),
])
func aSecretCommittedInPlaintextIsRefusedByItsPath(_ given: CommitOfSecrets) throws {
  try inAClone(published: given.published) { folder in
    try write(given.files, in: folder)
    for path in given.removed { try FileManager.default.removeItem(atPath: "\(folder)/\(path)") }
    try commit("Of secrets", in: folder)
    let told = try given.told.map { try place($0, in: folder) }
    #expect(try unpublished(folder) == told)
    let refused = refused(in: folder)
    #expect((refused == nil) == told.isEmpty, "\(refused ?? "")")
    guard let refused else { return }
    #expect(
      refused.hasPrefix(
        told.joined(separator: "\n") + "\neach file above is one that the commit gives to git-crypt"
      ))
    #expect(refused.contains("git-crypt status -f"), "\(refused)")
    #expect(refused.contains("the secret in it is revoked with whoever gave it"), "\(refused)")
    #expect(!refused.contains("hunter2"), "none of the file is told: \(refused)")
  }
}

/// The commit's own attributes are read: what the checkout, the clone or the user's settings say would hide a secret.
@Test func noAttributeOfTheCheckoutOrTheCloneHidesASecret() throws {
  try inAClone { folder in
    try write([".gitattributes": "s/** filter=git-crypt\n", "s/a": secret], in: folder)
    try commit("Of a secret", in: folder)
    try write(
      [
        ".gitattributes": "s/** -filter\n", ".git/info/attributes": "* -filter\n",
        ".git/of-the-user": "* -filter\n",
      ], in: folder)
    try git(["config", "core.attributesFile", "\(folder)/.git/of-the-user"], in: folder)
    #expect(try unpublished(folder) == [try place("s/a", in: folder)])
  }
}

/// The words of a link are the path it leads to and no attributes, though git takes them for some where it reads a tree or
/// the index, so a link that is named as if it were some hides no secret either.
@Test func noAttributeThatALinkIsNamedForHidesASecret() throws {
  try inAClone { folder in
    try write([".gitattributes": "s/** filter=git-crypt\n", "s/a": secret], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/s/.gitattributes", withDestinationPath: "* -filter")
    try commit("Of a secret", in: folder)
    #expect(try unpublished(folder) == [try place("s/a", in: folder)])
  }
}

/// Each commit that a push would publish is asked for its own files by its own attributes, as one that encrypts a secret
/// later publishes the earlier still; and a key found beside one is told too.
@Test func aSecretEncryptedInALaterCommitIsRefusedInTheEarlier() throws {
  try inAClone { folder in
    let key = "ghp_" + String(repeating: "q7Zk3X", count: 6)
    try write([".gitattributes": "s/** filter=git-crypt\n", "s/a": "KEY=\(key)\n"], in: folder)
    try commit("Of a secret", in: folder)
    try write(["s/a": encrypted, "b": "b\n"], in: folder)
    try commit("Encrypted", in: folder)
    #expect(try unpublished(folder) == [try place("s/a", of: "HEAD~1", in: folder)])
    let passed = try refuseKeysAndPlaintextInTheCommit(of: "HEAD", repository: folder)
    #expect(
      passed.contains(" (its 1 file of git-crypt's encrypted or empty) holds none of"), "\(passed)")
    let refused = try #require(refused(ofCommit: "HEAD~1", in: folder))
    #expect(refused.contains(": in plaintext\n"), "\(refused)")
    #expect(refused.contains("s/a:1: a GitHub token\n"), "\(refused)")
    #expect(!refused.contains(key))
  }
}

/// A merge brings files and attributes together that neither parent had together; what a parent has in plaintext already
/// is told of its own commit, or origin holds it, so a branch of origin's is merged all the same.
@Test func aMergeIsAskedForTheSecretsThatNoParentPublishesInPlaintext() throws {
  try inAClone { folder in
    try git(["checkout", "--quiet", "-b", "attributes"], in: folder)
    try write([".gitattributes": "s/** filter=git-crypt\n", "s/old": secret], in: folder)
    try commit("Attributes", in: folder)
    let old = try place("s/old", in: folder)
    try git(["checkout", "--quiet", "-b", "files", "origin/main"], in: folder)
    try write(["s/new": secret], in: folder)
    try commit("Files", in: folder)
    try git(["merge", "--quiet", "--no-ff", "-m", "Both", "attributes"], in: folder)
    #expect(try unpublished(folder).sorted() == [old, try place("s/new", in: folder)].sorted())
    let refused = try #require(refused(in: folder))
    #expect(!refused.contains("s/old"), "\(refused)")
  }
}

/// git tells such a file once for each parent that it differs from.
@Test func aSecretThatAMergeResolvesInPlaintextIsToldOnce() throws {
  try inAClone(published: [".gitattributes": "s/** filter=git-crypt\n", "s/a": encrypted]) {
    folder in
    for branch in ["one", "other"] {
      try git(["checkout", "--quiet", "-b", branch, "origin/main"], in: folder)
      try write(["s/a": "\(encrypted) of \(branch)"], in: folder)
      try commit(branch, in: folder)
    }
    try git(["merge", "--quiet", "--no-ff", "--no-commit", "-s", "ours", "one"], in: folder)
    try write(["s/a": secret], in: folder)
    try commit("Both", in: folder)
    let merge = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let found = try filesOfGitCrypt(committedBy: [merge], repository: folder)
    #expect(found.inPlaintext == [try place("s/a", in: folder)])
    #expect(found.asked == 1)
  }
}

/// A repository of SHA-256 ids, in which the tree of no file has another id, whose .gitattributes gives s/ to git-crypt and
/// which holds a secret there in plaintext, not committed yet.
private func inARepositoryOfSHA256Ids(_ work: (String) throws -> Void) throws {
  try inFolder { folder in
    try git(["init", "--quiet", "--initial-branch=main", "--object-format=sha256"], in: folder)
    try write([".gitattributes": "s/** filter=git-crypt\n", "s/a": secret], in: folder)
    try work(folder)
  }
}

/// git ends with 0 where it is given the tree of the other ids to hold a commit's against, as if it had told the attributes.
@Test func aSecretInARepositoryOfSHA256IdsIsRefused() throws {
  try inARepositoryOfSHA256Ids { folder in
    try commit("Of a secret", in: folder)
    let commit = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let found = try filesOfGitCrypt(committedBy: [commit], repository: folder)
    #expect(found.inPlaintext == [try place("s/a", in: folder)])
  }
}

@Test func whatIsNotCommittedIsHeldAgainstNoFileInARepositoryOfSHA256Ids() throws {
  try inARepositoryOfSHA256Ids { folder in
    let none = try headOrNoFile(of: folder)
    #expect(try gitAnswer(["ls-tree", none], in: folder).isEmpty)
  }
}

/// git says nothing of a .gitattributes it cannot read, and takes it for none.
@Test func aCommitWhoseAttributesGitCannotReadIsNotPassed() throws {
  try inAClone { folder in
    try write([".gitattributes": "s/** filter=git-crypt\n", "s/a": secret], in: folder)
    try commit("Of a secret", in: folder)
    let id = try gitAnswer(["rev-parse", "HEAD:.gitattributes"], in: folder)
    try loseTheObject(id, in: folder)
    let refused = #expect(throws: Refused.self) {
      try filesOfGitCrypt(
        committedBy: [try gitAnswer(["rev-parse", "HEAD"], in: folder)], repository: folder)
    }
    #expect(
      refused?.description.contains("is not known, as git cannot read it") == true,
      "\(String(describing: refused))")
    #expect(
      refused?.description.hasSuffix("\(id) missing\n\(mendOfWhatNoOriginPromised)") == true,
      "\(String(describing: refused))")
  }
}
