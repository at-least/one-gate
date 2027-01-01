import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What a push would publish, each commit origin lacks with its message, the paths and the lines it adds, and what is not
/// yet committed, is read for keys; what origin holds already is not read again.
@Test func aKeyInWhatAPushWouldPublishIsFoundAndOneOriginHoldsIsNot() throws {
  try inRepository(["README.md": "a tool, with \(madeUpStripeKey)\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    #expect(try keysAndPlaintextUnpublished(repository: folder)?.keys == [])

    try write(
      [
        "Tests/A.swift": "// one line\n// as \(madeUpToken) says\n",
        "\(madeUpHuggingFaceToken)/B.swift": "// none\n",
      ], in: folder)
    try commit("Read \(madeUpHuggingFaceToken)", in: folder)
    let tip = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    try write(
      ["README.md": "a tool, with \(madeUpStripeKey)\nand \(madeUpNpmToken)\n"], in: folder)
    try write(["notes/new.md": "of no key\n"], in: folder)
    try write(["\(madeUpToken)/x.txt": "x\n"], in: folder)
    #expect(
      try keysAndPlaintextUnpublished(repository: folder)?.keys == [
        "commit \(tip)'s message:1: a Hugging Face token",
        "commit \(tip), \(madeUpHuggingFaceToken)/B.swift, its path: a Hugging Face token",
        "commit \(tip), Tests/A.swift:2: a GitHub token",
        "\(madeUpToken)/x.txt, not committed, its path: a GitHub token",
        "README.md:2, not committed: an npm token",
      ])

    try commit("Written", in: folder)
    try git(["push", "--quiet", "origin", "main"], in: folder)
    #expect(try keysAndPlaintextUnpublished(repository: folder)?.keys == [])
  }
}

/// The name of a repository is no more than the word it is: none is looked for, in whatever a push publishes or a text
/// holds, and each pass says so.
@Test func aWordThatMayNameAPrivateRepositoryIsNotLookedFor() throws {
  let words = "Read owner/kite, git@github.com:owner/kite.git and the dotfiles of Pond\n"
  let checked = try checked(origin: "git@github.com:owner/tool.git", adding: words)
  #expect(checked.refused == nil)
  #expect(
    checked.said == [
      .passed(
        "gate: what a push would publish \(saidThatNoKeyIsHeld), and none of its commits a file of git-crypt's in "
          + "plaintext; private repositories' names are not looked for")
    ])
  try inRepository(["README.md": "a tool\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try write(["kite/pond.md": words], in: folder)
    try commit("As kite's report says: \(words)", in: folder)
    for given in [
      ["--commit", "HEAD"], ["--commit", "HEAD", "HEAD~1"], ["--text", "kite/pond.md"],
    ] {
      let read = ended(given, in: folder)
      #expect(read.status == 0, "\(read)")
      #expect(read.line.contains("; \(saidOfPrivateNames) ("), "\(read)")
      #expect(read.wrong == [])
    }
  }
}

/// A repository with no origin publishes nothing a push could read.
@Test func aRepositoryWithNoOriginHasNothingUnpublishedToRead() throws {
  try inRepository(["README.md": "of \(madeUpToken)\n"]) { folder in
    let read = try keysAndPlaintextUnpublished(repository: folder)
    #expect(read == nil)
  }
}

/// GitHub names a repository by its origin's URL, by ssh or https, with .git or without.
@Test(
  arguments: [
    ("git@github.com:owner/tool.git", "owner/tool"),
    ("https://github.com/owner/tool", "owner/tool"),
    ("https://github.com/owner/tool.git", "owner/tool"),
    ("ssh://git@github.com/owner/tool.git", "owner/tool"),
    ("https://x-access-token:secret@github.com/owner/tool.git", "owner/tool"),
    ("ssh://git@github.com:22/owner/tool.git", "owner/tool"),
    ("git@gitlab.com:owner/tool.git", nil), ("/srv/tool.git", nil),
    ("https://github.com.example.org/owner/tool.git", nil),
  ] as [(String, String?)])
func aGitHubRepositoryIsNamedByItsOrigin(url: String, name: String?) {
  #expect(gitHubName(ofOrigin: url) == name)
}

/// Has git reach an origin over ssh by `command` in place of ssh, so that no test asks GitHub: `false` for one that
/// does not answer.
private func reachOrigin(by command: String, in folder: String) throws {
  try git(["config", "core.sshCommand", command], in: folder)
  try git(["config", "ssh.variant", "simple"], in: folder)
}

/// An origin that answers, and has no branch.
private func reachAnEmptyOrigin(in folder: String) throws {
  let empty = "\(folder)/../empty.git"
  try git(["init", "--quiet", "--bare", empty], in: folder)
  try reachOrigin(by: "sh -c 'exec git upload-pack \"\(empty)\"'", in: folder)
}

/// What the check said and what it refused, run on a repository whose origin is `url`, of which no test asks the network.
private func checked(
  origin url: String, fetched: Bool = true, isEmpty: Bool = false, adding text: String
) throws -> (said: [Line], refused: String?) {
  try inRepository(["README.md": "a tool, with \(madeUpHuggingFaceToken)\n"]) { folder in
    try git(["remote", "add", "origin", url], in: folder)
    if isEmpty {
      try reachAnEmptyOrigin(in: folder)
    } else {
      try reachOrigin(by: "false", in: folder)
    }
    if fetched { try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder) }
    try write(["notes.md": text], in: folder)
    var said: [Line] = []
    do {
      try refuseKeysAndPlaintext(repository: folder, say: { said.append($0) })
      return (said, nil)
    } catch let refused as Refused {
      return (said, refused.description)
    }
  }
}

/// The first push to a repository just made publishes every commit, so each is read.
@Test func aFirstPushToAnOriginWithNoBranchIsReadWhole() throws {
  let result = try checked(
    origin: "git@github.com:owner/tool.git", fetched: false, isEmpty: true,
    adding: "of \(madeUpToken)\n")
  let refused = try #require(result.refused)
  #expect(refused.contains(", README.md:1: a Hugging Face token"), "\(refused)")
  #expect(refused.contains("notes.md:1, not committed: a GitHub token"), "\(refused)")
}

/// Before its first commit, what the checkout holds is read all the same: the paths and lines of what git has been
/// told of and of what it has not.
@Test func aRepositoryWithNoCommitYetIsReadToo() throws {
  try inFolder { folder in
    let new = "\(folder)/new"
    try git(["init", "--quiet", "--initial-branch=main", new], in: folder)
    try setOriginOnGitHub(in: new)
    try reachAnEmptyOrigin(in: new)
    try write(["added.md": "of \(madeUpHuggingFaceToken)\n"], in: new)
    try git(["add", "added.md"], in: new)
    try write(["notes.md": "of \(madeUpToken)\n"], in: new)
    let refused = #expect(throws: Refused.self) {
      try refuseKeysAndPlaintext(repository: new, say: { _ in })
    }
    #expect(
      refused?.description.hasPrefix(
        "added.md:1, not committed: a Hugging Face token\nnotes.md:1, not committed: a GitHub token\n"
      ) == true,
      "\(refused?.description ?? "")")
  }
}

/// Takes the object `id` names out of the repository, as where a disk lost it.
func loseTheObject(_ id: String, in folder: String) throws {
  try FileManager.default.removeItem(
    atPath: "\(folder)/.git/objects/\(id.prefix(2))/\(id.dropFirst(2))")
}

/// A commit git cannot read is no first commit that is not made yet, for which nothing would be searched and nothing said:
/// one taken away is refused by git's words of it, and a HEAD that is no ref by those of that.
@Test func aHeadGitCannotReadIsNoRepositoryWithoutACommit() throws {
  try inFolder { folder in
    try git(["init", "--quiet"], in: folder)
    #expect(try headOrNoFile(of: folder) == "4b825dc642cb6eb9a060e54bf8d69288fbee4904")
    // by a branch that links to the one without a commit
    try git(["symbolic-ref", "refs/heads/link", "refs/heads/unborn"], in: folder)
    try git(["symbolic-ref", "HEAD", "refs/heads/link"], in: folder)
    #expect(try headOrNoFile(of: folder) == "4b825dc642cb6eb9a060e54bf8d69288fbee4904")
  }
  try inRepository(["README.md": "a tool\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["notes.md": "of \(madeUpToken)\n"], in: folder)
    try commit("Tell of \(madeUpToken)", in: folder)
    #expect(try headOrNoFile(of: folder) == "HEAD")
    try loseTheObject(try gitAnswer(["rev-parse", "HEAD"], in: folder), in: folder)
    #expect(try headOrNoFile(of: folder) == "HEAD")
    let lost = #expect(throws: Refused.self) {
      try refuseKeysAndPlaintext(repository: folder, say: { _ in })
    }
    #expect(lost?.end == .exited(128), "\(lost?.description ?? "")")
    try write([".git/HEAD": "no ref\n"], in: folder)
    let noRef = #expect(throws: Refused.self) { try headOrNoFile(of: folder) }
    #expect(
      noRef?.description.hasPrefix(
        "whether \(folder) has a commit yet is not known, as git cannot read HEAD: ")
        == true,
      "\(noRef?.description ?? "")")
  }
}

/// A ref git cannot read ends its question for HEAD as a branch with no commit yet does, and there are commits to search.
@Test(arguments: ["", "\0\0\0\0", "no commit\n"])
func aBranchWhoseRefGitCannotReadIsNoRepositoryWithoutACommit(ref: String) throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["notes.md": "of \(madeUpToken)\n"], in: folder)
    try commit("Tell of \(madeUpToken)", in: folder)
    let branch = try gitAnswer(["symbolic-ref", "HEAD"], in: folder)
    try write([".git/\(branch)": ref], in: folder)
    let refused = #expect(throws: Refused.self) {
      try refuseKeysAndPlaintext(repository: folder, say: { _ in })
    }
    #expect(
      refused?.description.hasPrefix(
        "whether \(folder) has a commit yet is not known, as git cannot read \(branch), to which HEAD links: "
      )
        == true,
      "\(refused?.description ?? "")")
  }
}

/// A clone with a commit that is not pushed and holds a key, origin's branch fetched into it, once `changes` was made of its
/// refs: what the look refused, and what it said.
private func checkedOnceItsRefsChanged(_ changes: (String) throws -> Void) throws -> (
  refused: String?, said: [Line]
) {
  try inRepository(["README.md": "a tool\n"]) { folder in
    let origin = "\(folder)/../origin"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    // git's own address in place of the one the look reads, so that origin answers
    try git(["config", "url.\(origin).insteadOf", "git@github.com:owner/tool.git"], in: folder)
    try setOriginOnGitHub(in: folder)
    // a fetch of git 2.48 or later makes origin's HEAD, an earlier one none
    try git(["config", "remote.origin.followRemoteHEAD", "never"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["notes.md": "of \(madeUpToken)\n"], in: folder)
    try commit("Tell of \(madeUpToken)", in: folder)
    try changes(folder)
    var said: [Line] = []
    do {
      try refuseKeysAndPlaintext(repository: folder, say: { said.append($0) })
    } catch let refused as Refused { return ("\(refused)", said) }
    return (nil, said)
  }
}

/// A ref of origin's that git cannot read is no branch that is not fetched, at which the look would pass over what a push
/// publishes: it is refused by the ref that is broken, origin/main or the one its HEAD links to.
@Test(arguments: ["main", "other"])
func aBranchOfOriginsWhoseRefGitCannotReadIsNotTakenForOneNotFetched(branch: String) throws {
  let (refused, said) = try checkedOnceItsRefsChanged { folder in
    if branch != "main" {
      try git(
        ["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/\(branch)"], in: folder)
    }
    try write([".git/refs/remotes/origin/\(branch)": ""], in: folder)
  }
  let words = try #require(refused, "\(said)")
  let link = branch == "main" ? "" : ", to which refs/remotes/origin/HEAD links"
  #expect(
    words.contains(
      " is not known, as git cannot read refs/remotes/origin/\(branch)\(link): "),
    "\(words)")
}

/// A fetch that prunes leaves origin's HEAD where the branch it links to is gone: git can read that, and origin's branch is
/// its main where that is fetched, and else is not fetched.
@Test(arguments: [true, false])
func aHeadOfOriginsThatLinksToABranchThatIsGoneIsPassedOver(mainIsFetched: Bool) throws {
  let (refused, said) = try checkedOnceItsRefsChanged { folder in
    try git(["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/gone"], in: folder)
    if !mainIsFetched { try git(["update-ref", "-d", "refs/remotes/origin/main"], in: folder) }
  }
  if mainIsFetched {
    #expect(refused?.contains("notes.md:1: a GitHub token") == true, "\(refused ?? "\(said)")")
  } else {
    #expect(refused == nil)
    #expect(
      said == [
        .passed(
          "gate: no key and no secret in plaintext was looked for, as origin's branch is not fetched, so what a push would "
            + "publish is not known")
      ])
  }
}

/// Wherever origin is, the same is looked for, and where origin's branch is not fetched the check says that nothing was.
@Test(arguments: ["/srv/tool.git", "git@github.com:owner/tool.git"])
func theCheckLooksTheSameWhereverOriginIs(origin: String) throws {
  let refused = try checked(origin: origin, adding: "of \(madeUpToken)\n")
  #expect(refused.refused?.hasPrefix("notes.md:1, not committed: a GitHub token\n") == true)
  let passed = try checked(origin: origin, adding: "of nothing\n")
  #expect(passed.refused == nil)
  #expect("\(passed.said)".contains("gate: what a push would publish \(saidThatNoKeyIsHeld), and"))
  let notFetched = try checked(origin: origin, fetched: false, adding: "of \(madeUpToken)\n")
  #expect(notFetched.refused == nil)
  #expect(
    notFetched.said == [
      .passed(
        "gate: no key and no secret in plaintext was looked for, as origin's branch is not fetched, so what a push would "
          + "publish is not known")
    ])
}

/// A path is read as git has it, whatever the user's git prints: one reached by a rename, one git quotes (a letter
/// outside ASCII, a space), and one with diff.noprefix or diff.mnemonicPrefix set.
@Test func aPathIsReadThroughARenameAQuoteAndTheUsersPrefixes() throws {
  try inRepository(["README.md": "a tool\n", "notes.md": "of nothing\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["config", "diff.noprefix", "true"], in: folder)
    try git(["config", "diff.mnemonicPrefix", "true"], in: folder)
    try git(["mv", "notes.md", "\(madeUpToken).md"], in: folder)
    try write(["新 \(madeUpHuggingFaceToken).md": "of nothing\nof \(madeUpNpmToken)\n"], in: folder)
    try commit("Moved", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["mv", "README.md", "\(madeUpStripeKey).md"], in: folder)
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      found?.keys == [
        "commit \(tip), \(madeUpToken).md, its path: a GitHub token",
        "commit \(tip), 新 \(madeUpHuggingFaceToken).md, its path: a Hugging Face token",
        "commit \(tip), 新 \(madeUpHuggingFaceToken).md:2: an npm token",
        "\(madeUpStripeKey).md, not committed, its path: a Stripe key",
      ])
  }
}

/// An untracked file is read as git would commit it: a link for its own text, its target's path, never followed, as
/// one to a pipe would hold the run for good (git lists no pipe itself); a line of bytes that are no UTF-8 (Latin-1)
/// with each such byte replaced; and a repository inside, one with no commit too, for its path alone. Each path comes
/// before the lines.
@Test func anUntrackedFileIsReadAsGitWouldCommitIt() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["a.txt": "one\ntwo\nof \(madeUpToken)\n"], in: folder)
    try (Data([0xE9, 0xE9]) + Data(" \(madeUpStripeKey) caf".utf8) + Data([0xE9, 0x0A])).write(
      to: URL(fileURLWithPath: "\(folder)/b.txt"))
    try run(["mkfifo", "\(folder)/pipe"], output: .ofThisProcess, errors: .ofThisProcess)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/\(madeUpHuggingFaceToken).link", withDestinationPath: "\(folder)/pipe")
    // git publishes a link's own text, its target's path, and not what the target holds
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/c.link", withDestinationPath: "a.txt")
    try FileManager.default.createDirectory(
      atPath: "\(folder)/\(madeUpNpmToken)", withIntermediateDirectories: false)
    try git(["init", "--quiet"], in: "\(folder)/\(madeUpNpmToken)")
    try write(["\(madeUpNpmToken)/x.md": "of \(madeUpToken)\n"], in: folder)
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      found?.keys == [
        "\(madeUpNpmToken)/, not committed, its path: an npm token",
        "\(madeUpHuggingFaceToken).link, not committed, its path: a Hugging Face token",
        "a.txt:3, not committed: a GitHub token", "b.txt:1, not committed: a Stripe key",
      ])
  }
}

/// A commit is read whole, as a push publishes it: its message, the paths it adds and the lines it adds.
@Test func aCommitIsReadForItsMessageItsPathsAndItsLines() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try write(
      ["docs/\(madeUpToken)/notes.md": "a\n", "b.md": "one\nas \(madeUpNpmToken) does\n"],
      in: folder)
    try commit("Of \(madeUpStripeKey)", in: folder)
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let read = ended(["--commit", "HEAD"], in: folder)
    #expect(read.status == 66, "\(read)")
    #expect(
      read.line.hasPrefix(
        "one-gate private-names: commit \(short)'s message:1: a Stripe key\n"
          + "commit \(short), docs/\(madeUpToken)/notes.md, its path: a GitHub token\n"
          + "commit \(short), b.md:2: an npm token\n"), "\(read)")
    try write(["c.md": "of nothing\n"], in: folder)
    try commit("Of nothing", in: folder)
    let clean = ended(["--commit", "HEAD"], in: folder)
    #expect(clean.status == 0, "\(clean)")
    let itself = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    #expect(
      clean.line.hasPrefix(
        "one-gate private-names: commit \(itself) \(saidThatNoKeyIsHeld) and no file of git-crypt's in plaintext; "
          + "private repositories' names are not looked for ("), "\(clean)")
    #expect([read, clean].flatMap(\.wrong) == [], "each ending is one line, with its time")
  }
}

/// `one-gate private-names --commit <commit>` ends as the hook reads it, run from any folder of a checkout: 0 where
/// nothing is found, 66 for a key, whether origin's branch is fetched or not, and 1 for other words, no commit or no
/// repository, each said in one `Line` ending with its time.
@Test func oneGatePrivateNamesEndsWithAStatusForEachOutcome() throws {
  try inRepository(["README.md": "a tool\n", "docs/a.md": "a\n"]) { folder in
    try write(["a.md": "a\n"], in: folder)
    try commit("As \(madeUpToken) says", in: folder)
    try write(["b.md": "b\n"], in: folder)
    try commit("Of nothing", in: folder)
    var wrong: [String] = []
    func ending(_ words: [String], in place: String? = nil) -> Int32 {
      let result = ended(words, in: place ?? "\(folder)/docs")
      wrong += result.wrong
      return result.status
    }
    #expect(ending(["--commit", "HEAD"]) == 0, "none found, with no origin")
    #expect(ending(["--commit", "HEAD~1"]) == 66, "a key found, with no origin")
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD~2"], in: folder)
    #expect(ending(["--commit", "HEAD~1"]) == 66, "a key found")
    #expect(ending(["--commit", "HEAD"]) == 0, "none found")
    #expect(ending(["--commit", "nowhere"]) == 1, "no commit")
    #expect(ending(["HEAD"]) == 1, "other words")
    let outside = try inFolder { ended(["--commit", "HEAD"], in: $0) }
    #expect(outside.status == 1, "no checkout")
    #expect(
      outside.line.contains("run one-gate private-names inside the checkout of the commit"),
      "\(outside)")
    #expect(
      wrong + outside.wrong == [],
      "each ending is one line, of the program's name, with how long it took")
  }
}

/// What `one-gate private-names` ended with, its one line, and what is wrong with how it said it: each ending is one
/// line, which names the program and ends with its time.
private func ended(
  _ words: [String], in folder: String, print: (String) throws -> Void = { _ in }
) -> (status: Int32, line: String, wrong: [String]) {
  var said: [Line] = []
  let status = privateNamesMain(words, in: folder, say: { said.append($0) }, print: print)
  let texts = said.map { line in
    switch line {
    case .passed(let text), .failed(let text): text
    }
  }
  let wrong =
    (texts.count == 1 ? [] : ["\(words): not one line: \(texts)"])
    + texts.filter {
      !$0.hasPrefix("one-gate private-names: ") || $0.wholeMatch(of: /(?s).* \([0-9.]+s\)/) == nil
    }.map { "\(words): no program's name or no time: \($0)" }
  return (status, texts.joined(separator: "\n"), wrong)
}

/// `one-gate private-names --text <file>` reads a file's text as a commit's message is read, in any folder, one of no
/// repository too: 66 naming each key's place, beside bytes that are no UTF-8 too; 0 where none is found; and 1, with its
/// fix, for no file, a folder, and a file that holds a zero byte, as text in UTF-16 does. A link is read as the file it
/// names. Each line names the bytes read.
@Test func aFilesTextIsReadForKeysAsAMessageIs() throws {
  try inFolder { folder in
    let texts = "\(folder)/texts"
    try write(
      ["held.md": "## Proof\nAs \(madeUpToken) says\n", "clean.md": "Read the dotfiles of kite\n"],
      in: texts)
    try Data([0xFF] + Array(madeUpToken.utf8) + [0xC3, 0x0A]).write(
      to: URL(fileURLWithPath: "\(texts)/bytes.md"))
    try Data(try #require("As \(madeUpToken) says".data(using: .utf16LittleEndian))).write(
      to: URL(fileURLWithPath: "\(texts)/utf16.md"))

    let held = ended(["--text", "\(texts)/held.md"], in: folder)
    #expect(held.status == 66)
    #expect(
      held.line.hasPrefix(
        "one-gate private-names: \(texts)/held.md:2: a GitHub token\neach place above holds a key that gives access to "
          + "a service, "), "\(held)")
    #expect(
      held.line.contains(
        "take it out before it is published: a text is reworded before it is published, and read again;"
      ), "\(held)")
    try FileManager.default.createSymbolicLink(
      atPath: "\(texts)/link.md", withDestinationPath: "\(texts)/held.md")
    let link = ended(["--text", "\(texts)/link.md"], in: folder)
    #expect(link.status == 66, "a link is read as the file it names: \(link)")
    let bytes = ended(["--text", "\(texts)/bytes.md"], in: folder)
    #expect(bytes.status == 66)
    #expect(
      bytes.line.hasPrefix("one-gate private-names: \(texts)/bytes.md:1: a GitHub token\n"),
      "\(bytes)")

    let clean = ended(["--text", "clean.md"], in: texts)
    #expect(clean.status == 0)
    #expect(
      clean.line.hasPrefix(
        "one-gate private-names: clean.md (26 bytes) \(saidThatNoKeyIsHeld); private repositories' names are not looked "
          + "for ("), "\(clean)")

    let missing = ended(["--text", "\(texts)/none.md"], in: folder)
    let none = URL(fileURLWithPath: "\(texts)/none.md").standardized.path
    #expect(missing.status == 1)
    #expect(
      missing.line.contains(
        "--text takes a regular file that holds the text, and \(none) does not exist: give the text's file, by "
          + "its path from the folder it runs in or from /, and run it again ("), "\(missing)")
    let aFolder = ended(["--text", texts], in: folder)
    #expect(aFolder.status == 1)
    #expect(aFolder.line.contains("texts is a folder: give the text's file"), "\(aFolder)")
    let utf16 = ended(["--text", "\(texts)/utf16.md"], in: folder)
    #expect(utf16.status == 1)
    #expect(
      utf16.line.contains(
        "utf16.md holds a zero byte at byte 1, so it is read as no text (UTF-16 or UTF-32 writes a zero between "
          + "a key's letters): write the text in UTF-8 and run it again"), "\(utf16)")
    #expect(
      [held, link, bytes, clean, missing, aFolder, utf16].flatMap(\.wrong) == [],
      "each ending is one line, with its time")
  }
}

/// The refusal of a link says what is wrong with the link, as its path is there: a link to a file that is not, and
/// links that lead round to themselves.
@Test func aLinkToNoFileIsRefusedAsTheLinkItIs() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    for (link, target) in [("broken.md", "gone.md"), ("a.md", "b.md"), ("b.md", "a.md")] {
      try FileManager.default.createSymbolicLink(
        atPath: "\(folder)/\(link)", withDestinationPath: target)
    }
    let broken = ended(["--text", "broken.md"], in: folder)
    #expect(broken.status == 1)
    #expect(
      broken.line.contains("broken.md is a link to gone.md, which leads to no file: give the"),
      "\(broken)")
    let round = ended(["--text", "a.md"], in: folder)
    #expect(round.status == 1)
    #expect(
      round.line.contains("a.md cannot be looked at (Too many levels of symbolic links): give the"),
      "\(round)")
    #expect([broken, round].flatMap(\.wrong) == [])
  }
}

/// An added line that begins with `++` is a line of the file, not a file's header: a patch shows it as `+++…`, and it
/// is read for keys, with its file and its number, as are the lines after it.
@Test func anAddedLineThatBeginsWithPlusesIsReadAsALine() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["a.md": "one\n++ \(madeUpToken)\nof \(madeUpNpmToken)\n"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["README.md": "a tool\n++ \(madeUpHuggingFaceToken)\n"], in: folder)
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      found?.keys == [
        "commit \(tip), a.md:2: a GitHub token", "commit \(tip), a.md:3: an npm token",
        "README.md:2, not committed: a Hugging Face token",
      ])
  }
}

/// The path of a file added with no line, empty or not text, is read as any added file's: git's patch gives it no
/// `+++` header.
@Test func thePathOfAnAddedFileOfNoLineIsRead() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["\(madeUpToken).md": "", "docs/\(madeUpNpmToken).png": "\u{0}\u{1}"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["\(madeUpHuggingFaceToken).md": ""], in: folder)
    try git(["add", "\(madeUpHuggingFaceToken).md"], in: folder)
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      found?.keys == [
        "commit \(tip), docs/\(madeUpNpmToken).png, its path: an npm token",
        "commit \(tip), \(madeUpToken).md, its path: a GitHub token",
        "\(madeUpHuggingFaceToken).md, not committed, its path: a Hugging Face token",
      ])
  }
}

/// A file whose lines end with CRLF is read line by line as any other, and the file after it keeps its own place.
@Test func aFileOfCRLFLinesIsReadLineByLine() throws {
  // git keeps the CRs, whatever core.autocrlf the user has
  try inRepository([".gitattributes": "*.txt -text\n", "a.txt": "one\r\ntwo\r\n", "b.txt": "one\n"])
  {
    folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(
      ["a.txt": "one\r\nof \(madeUpToken)\r\n", "b.txt": "one\nof \(madeUpNpmToken)\n"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["a.txt": "of \(madeUpHuggingFaceToken)\r\nof \(madeUpToken)\r\n"], in: folder)
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      found?.keys == [
        "commit \(tip), a.txt:2: a GitHub token", "commit \(tip), b.txt:2: an npm token",
        "a.txt:1, not committed: a Hugging Face token",
      ])
  }
}

/// An added line that begins with a mark joined to the character before it is read as any other.
@Test func anAddedLineThatBeginsWithAJoiningMarkIsRead() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["README.md": "a tool\n\u{301}\(madeUpToken)\nof \(madeUpNpmToken)\n"], in: folder)
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      found?.keys == [
        "README.md:2, not committed: a GitHub token", "README.md:3, not committed: an npm token",
      ])
  }
}

/// gitJudgesWhatIsText, one rule in each state: a file is walked from untracked to staged to committed, and in each
/// a binary file's lines are not read (a zero in its first 8000 bytes, or `binary` in `.gitattributes`) while its path
/// is, and a file `.gitattributes` calls `diff` is read whatever its bytes; a binary file origin holds and a change
/// edits is read on neither side, so a key in its lines, held or added, is not refused.
@Test func aBinaryFileIsReadForItsPathAloneInEachState() throws {
  try inRepository([
    "README.md": "a tool\n", ".gitattributes": "*.dat binary\n*.txt diff\n",
    "held.bin": "\u{0}\nof \(madeUpNpmToken)\n",
  ]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(
      [
        "\(madeUpStripeKey)/n.bin": "\u{0}of \(madeUpToken)\n", "t.dat": "of \(madeUpNpmToken)\n",
        "forced.txt": "\u{0}of \(madeUpHuggingFaceToken)\n",
        "held.bin": "\u{0}\nof \(madeUpNpmToken)\nof \(madeUpNpmToken) again\n",
      ], in: folder)
    let notCommitted = [
      "\(madeUpStripeKey)/n.bin, not committed, its path: a Stripe key",
      "forced.txt:1, not committed: a Hugging Face token",
    ]
    #expect(
      try keysAndPlaintextUnpublished(repository: folder)?.keys == notCommitted)
    try git(["add", "--all"], in: folder)
    #expect(
      try keysAndPlaintextUnpublished(repository: folder)?.keys == notCommitted)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    #expect(
      try keysAndPlaintextUnpublished(repository: folder)?.keys == [
        "commit \(tip), \(madeUpStripeKey)/n.bin, its path: a Stripe key",
        "commit \(tip), forced.txt:1: a Hugging Face token",
      ])
  }
}

/// A file whose bytes on disk are not what git commits (UTF-16 by working-tree-encoding) is read as git commits it,
/// untracked and staged alike.
@Test func aFileIsReadAsGitCommitsItsBytes() throws {
  try inRepository([
    "README.md": "a tool\n", ".gitattributes": "*.u16 working-tree-encoding=UTF-16LE\n",
  ]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let utf16 = try #require("of \(madeUpNpmToken)\n".data(using: .utf16LittleEndian))
    try utf16.write(to: URL(fileURLWithPath: "\(folder)/f.u16"))
    try utf16.write(to: URL(fileURLWithPath: "\(folder)/g.u16"))
    try git(["add", "f.u16"], in: folder)
    try (utf16 + #require("of \(madeUpStripeKey)\n".data(using: .utf16LittleEndian))).write(
      to: URL(fileURLWithPath: "\(folder)/f.u16"))
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      found?.keys == [
        "f.u16:1, not committed: an npm token", "f.u16:2, not committed: a Stripe key",
        "g.u16:1, not committed: an npm token",
      ])
  }
}

#if os(Linux)
  /// An untracked file whose path holds a byte that is no UTF-8 is read, found by its bytes: the path is shown with
  /// the byte replaced. (macOS refuses such a name.)
  @Test func anUntrackedFileWhosePathIsNoUTF8IsRead() throws {
    try inRepository(["README.md": "a tool\n"]) { folder in
      try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
      try run(
        ["sh", "-c", "printf 'of \(madeUpToken)\\n' > \"$(printf 'n\\377ame.md')\""], in: folder,
        output: .ofThisProcess, errors: .ofThisProcess)
      let found = try keysAndPlaintextUnpublished(repository: folder)
      #expect(found?.keys == ["n\u{FFFD}ame.md:1, not committed: a GitHub token"])
    }
  }
#endif

/// A merge is read for what it adds to every parent, each line with its own place: a line or a file of one parent's
/// is read in that parent's own commit, where it is not yet published.
@Test func aMergeIsReadForWhatItAddsToEveryParent() throws {
  try inRepository(["a.md": "one\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "side"], in: folder)
    try write(["a.md": "one\ntwo\n"], in: folder)
    try commit("Side", in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["a.md": "zero\none\n"], in: folder)
    try commit("Main", in: folder)
    try git(["merge", "--quiet", "--no-ff", "--no-commit", "side"], in: folder)
    try write(
      ["a.md": "zero\none\ntwo\nof \(madeUpToken)\n", "\(madeUpNpmToken)/e.md": ""], in: folder)
    try commit("Merged", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      found?.keys == [
        "commit \(tip), \(madeUpNpmToken)/e.md, its path: an npm token",
        "commit \(tip), a.md:4: a GitHub token",
      ])
  }
}

/// A merge of a branch origin holds publishes nothing of that branch's: its lines and files are not read again in the
/// merge, as they would be in what the merge adds to its first parent.
@Test func aMergeOfABranchOriginHoldsIsNotReadForThatBranchsLines() throws {
  try inRepository(["a.md": "one\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "other"], in: folder)
    try write(
      ["a.md": "one\nof \(madeUpToken)\n", "\(madeUpHuggingFaceToken)/b.md": "x\n"], in: folder)
    try commit("Other", in: folder)
    try git(["update-ref", "refs/remotes/origin/other", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["a.md": "zero\none\n"], in: folder)
    try commit("Main", in: folder)
    try git(["merge", "--quiet", "--no-ff", "--no-edit", "other"], in: folder)
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(found?.keys == [])
  }
}

/// A merge of three parents or more (an octopus) is read for what it adds to every parent, each line with its own
/// place, and each parent's lines once, in that parent's own commit.
@Test func anOctopusMergeIsReadForWhatItAddsToEveryParent() throws {
  try inRepository(["a.md": "one\ntwo\nthree\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "first"], in: folder)
    try write(["a.md": "one \(madeUpToken)\ntwo\nthree\n"], in: folder)
    try commit("First", in: folder)
    let first = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["checkout", "--quiet", "main"], in: folder)
    try git(["checkout", "--quiet", "-b", "second"], in: folder)
    try write(["a.md": "one\ntwo\nthree\nof \(madeUpNpmToken)\n"], in: folder)
    try commit("Second", in: folder)
    let second = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["checkout", "--quiet", "main"], in: folder)
    try git(["merge", "--quiet", "--no-commit", "first", "second"], in: folder)
    try write(
      ["a.md": "one \(madeUpToken)\ntwo\nof \(madeUpStripeKey)\nthree\nof \(madeUpNpmToken)\n"],
      in: folder)
    try commit("Merged", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    let found = try keysAndPlaintextUnpublished(repository: folder)
    #expect(
      Set(found?.keys ?? []) == [
        "commit \(first), a.md:1: a GitHub token", "commit \(second), a.md:4: an npm token",
        "commit \(tip), a.md:3: a Stripe key",
      ])
    #expect(found?.keys.count == 3)
  }
}

/// A hunk header git would never write, with no `+<line>` to read, is refused, naming the header, rather than read with
/// the line numbers of the hunk before it.
@Test func aHunkHeaderWithNoLineToReadIsRefused() throws {
  let patch = "diff --git a/x.md b/x.md\n--- a/x.md\n+++ b/x.md\n@@ -1 @@ of pond\n+of kite\n"
  let refusal = #expect(throws: Refused.self) {
    try reading(whatIsPrintedBy: ["printf", "%s", patch], in: ".") {
      try eachPieceAdded(in: &$0) { _ in }
    }
  }
  #expect(refusal?.description.contains("in x.md: @@ -1 @@;") == true)
  #expect(refusal?.description.contains("pond") == false, "it is a line of the file, cut")
}

/// Such a byte is read as U+FFFD, which is written EF BF BD.
@Test(
  arguments: [
    ([0x6b, 0xff, 0x0a], 1), ([0x6b, 0xef, 0x0a], 1), ([0x6b, 0xef, 0xbf, 0x0a], 1),
    ([0x6b, 0xef, 0xbf, 0xbd, 0xef], 4), ([0xef, 0xbf], 0), ([0xc3, 0xa9, 0xe8, 0xaa], 2),
    ([0x6b, 0xef, 0xbf, 0xbd], nil), ([], nil),
  ] as [([UInt8], Int?)])
func theFirstByteThatIsNoUTF8IsToldByItsPlace(bytes: [UInt8], before: Int?) {
  let text = String(decoding: bytes, as: UTF8.self)
  #expect(bytesBeforeTheFirstOfNoUTF8(in: Data(bytes), readAs: text) == before)
}

/// A program reads both outputs: the text stands alone on one, so nothing is printed there of a text that is refused. The
/// line of JSON keeps the fields of when names were replaced too, `names` and `replaced`, which count none.
@Test func aTextIsPrintedWithItsKeysReplacedAndTheirCountBesideIt() throws {
  try inFolder { folder in
    let text = "\(madeUpToken) and kite: \(madeUpToken), \(madeUpNpmToken).\n"
    try write(["report.md": text], in: folder)
    var wrong: [String] = []
    func replaced(_ words: String...) -> (status: Int32, printed: [String], line: String) {
      var printed: [String] = []
      let result = ended(["--text"] + words, in: folder, print: { printed.append($0) })
      // of one that printed the text the line is JSON, which a program reads
      if printed.isEmpty { wrong += result.wrong }
      return (result.status, printed, result.line)
    }
    let done = replaced("report.md", "--replaced-by", "(a key)")
    #expect(done.status == 0)
    #expect(done.printed == ["(a key) and kite: (a key), (a key).\n"])
    let told = try #require(
      try JSONSerialization.jsonObject(with: Data(done.line.utf8)) as? [String: Any])
    #expect(
      Set(told.keys) == ["replaced", "names", "keys", "said", "file", "bytes", "seconds"])
    #expect(told["replaced"] as? Int == 0)
    #expect((told["names"] as? [String: Any])?.isEmpty == true)
    #expect(told["keys"] as? [String: Int] == ["a GitHub token": 2, "an npm token": 1])
    #expect(told["file"] as? String == "report.md")
    #expect(told["bytes"] as? Int == text.utf8.count)
    #expect(told["seconds"] as? Int != nil)
    #expect(
      told["said"] as? String
        == "\(kindsOfKeys.count) kinds of key were looked for; private repositories' names are not looked for"
    )
    try Data([0x6b, 0xff, 0x0a]).write(to: URL(fileURLWithPath: "\(folder)/bytes.md"))
    let bytes = replaced("bytes.md", "--replaced-by", "X")
    #expect(bytes.line.contains("no UTF-8, the first after 1 bytes"), "\(bytes.line)")
    let empty = replaced("report.md", "--replaced-by", "")
    #expect(empty.line.contains("--replaced-by was given no words"), "\(empty.line)")
    let aKey = replaced("report.md", "--replaced-by", "as \(madeUpToken)")
    #expect(
      aKey.line.contains("the words given to --replaced-by hold a GitHub token: give others"),
      "\(aKey.line)")
    let refused = [
      bytes, empty, aKey, replaced("report.md", "--replaced-by"),
      replaced(".", "--replaced-by", "X"),
    ]
    #expect(refused.map(\.status) == [1, 1, 1, 1, 1])
    #expect(refused.flatMap(\.printed) == [])
    #expect(wrong == [], "each ending is one line, of the program's name, with how long it took")
  }
}
