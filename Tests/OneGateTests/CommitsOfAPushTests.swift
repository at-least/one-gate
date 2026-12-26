import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What `one-gate private-names` said, on standard output and on standard error, and its status. `given` stands on its
/// standard input.
private struct Ended {
  let status: Int32
  let output: [String]
  let errors: [String]
  let timesAsked: Int

  init(
    _ words: [String], given: String = "", in folder: String,
    listed: () throws -> [PrivateRepository] = { ["owner/kite", "owner/reed"] }
  ) throws {
    let input = "\(folder)/../given"
    try Data(given.utf8).write(to: URL(fileURLWithPath: input))
    let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: input))
    var (output, errors, asked): ([String], [String], Int) = ([], [], 0)
    status = privateNamesMain(
      words, in: folder, standardInput: handle,
      say: {
        switch $0 {
        case .passed(let text): output.append(text)
        case .failed(let text): errors.append(text)
        }
      },
      privateRepositories: {
        asked += 1
        return try listed()
      })
    (self.output, self.errors, timesAsked) = (output, errors, asked)
  }
}

/// A clone of a public repository whose origin holds its first commit.
private func inAClone(_ work: (String) throws -> Void) throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try work(folder)
  }
}

private func short(_ commit: String = "HEAD", in folder: String) throws -> String {
  try gitAnswer(["rev-parse", "--short", commit], in: folder)
}

/// Each commit that is refused has one line, with all it holds, and a status that is the one of a commit alone.
@Test func eachRefusedCommitHasALineWithTheKindsOfWhatItHolds() throws {
  try inAClone { folder in
    try write(["a.txt": "x\n\(madeUpToken)\n"], in: folder)
    try commit("Of kite\n\nand of reed", in: folder)
    let both = try short(in: folder)
    try write(
      [".gitattributes": "s/* filter=git-crypt\n", "s/a": "PASSWORD=hunter2\n"], in: folder)
    try commit("A secret", in: folder)
    let secret = try short(in: folder)
    try write(["reed/b.txt": "kite\n"], in: folder)
    try commit("Of names", in: folder)
    let names = try short(in: folder)
    try write(["c.txt": "c\n"], in: folder)
    try commit("Of nothing", in: folder)

    let words = ["--commit", "HEAD~3", "HEAD~2", "HEAD~1", "HEAD"]
    let all = try Ended(words, in: folder)
    #expect(all.status == keyFound)
    #expect(all.timesAsked == 1)
    try #require(
      all.output.dropLast() == [
        "\(both) key,name: a.txt:2: a GitHub token; its message:1: kite; its message:3: reed",
        "\(secret) plaintext: s/a: in plaintext",
        "\(names) name: reed/b.txt, its path: reed; reed/b.txt:1: kite",
      ])
    #expect(all.output.last?.contains(": the one commit left holds none of the ") == true, "\(all)")
    #expect(all.errors.count == 1)
    let mends = all.errors.first?.split(separator: "\n").dropFirst()
      .map { String($0.prefix { $0 != ":" }) }
    #expect(mends == ["key", "plaintext", "name"], "\(all.errors)")
    let given = try Ended(
      ["--commit", "--stdin"], given: "HEAD~3\nHEAD~2\nHEAD~1\nHEAD\n", in: folder)
    #expect(given.output.dropLast() == all.output.dropLast())

    #expect(try Ended(["--commit", "HEAD~2", "HEAD"], in: folder).status == keyFound, "plaintext")
    #expect(try Ended(["--commit", "HEAD~1", "HEAD"], in: folder).status == privateNameFound)
    let one = try Ended(["--commit", "--stdin"], given: "HEAD~1\n", in: folder)
    #expect(one.status == privateNameFound)
    #expect(one.output == [all.output[2]], "the form is the same for one")
    // each as often as it is given is one, whatever names it
    try git(["tag", "-a", "-m", "a", "v1", "HEAD"], in: folder)
    let twice = try Ended(["--commit", "HEAD", "v1", try short(in: folder)], in: folder)
    #expect(twice.status == 0)
    #expect(twice.output.first?.contains(": the one commit given holds none") == true, "\(twice)")
  }
}

/// A commit is told by its first places, and past them by how many more there are of each kind of key, each name and the
/// files in plaintext: whatever is left out, its kinds and the status are those of all it holds.
@Test func whatACommitHoldsPastItsFirstPlacesIsCounted() throws {
  try inAClone { folder in
    let kept = mostPlacesKept
    let names = Array(repeating: "kite", count: kept + 3) + ["reed"]
    let keys = Array(repeating: madeUpToken, count: kept + 1)
    let secrets = (1...(kept + 2)).map { ("s/\(100 + $0)", "PASSWORD=hunter2\n") }
    try write([".gitattributes": "s/* filter=git-crypt\n"], in: folder)
    try write(Dictionary(uniqueKeysWithValues: secrets), in: folder)
    try write(["a.txt": (names + keys).joined(separator: "\n") + "\n"], in: folder)
    try commit("Of much", in: folder)
    let commit = try short(in: folder)
    let first = (1...kept)
    let places =
      first.map { "a.txt:\(names.count + $0): a GitHub token" }
      + first.map { "s/\(100 + $0): in plaintext" } + first.map { "a.txt:\($0): kite" }
    let read = try Ended(["--commit", "--stdin"], given: "HEAD\n", in: folder)
    #expect(read.status == keyFound)
    #expect(
      read.output == [
        "\(commit) key,plaintext,name: "
          + (places + [
            "1 place more: a GitHub token", "2 places more: in plaintext", "3 places more: kite",
            "1 place more: reed",
          ]).joined(separator: "; ")
      ])

    // alone, and by the gate, whose places are lines of their own
    let alone = try Ended(["--commit", "HEAD"], in: folder)
    #expect(alone.status == keyFound)
    var refused = ""
    do {
      try refuseKeysAndPrivateNames(
        repository: folder, say: { _ in }, privateRepositories: { ["owner/kite", "owner/reed"] })
    } catch { refused = "\(error)" }
    for told in [refused, alone.errors.joined()] {
      #expect(told.contains("\ncommit \(commit), 2 places more: in plaintext\n"), "\(told)")
      #expect(told.contains("\ncommit \(commit), 1 place more: a GitHub token\n"), "\(told)")
      #expect(
        told.split(separator: "\n").filter { $0.hasSuffix("a GitHub token") }.count == kept + 1)
    }

    // names in a message of many lines, and in what is not committed
    try git(["update-ref", "refs/remotes/origin/main", "HEAD~1"], in: folder)
    try git(["reset", "--quiet", "--hard", "HEAD~1"], in: folder)
    try git(
      ["commit", "--quiet", "--allow-empty", "-m", names.joined(separator: "\n")], in: folder)
    let message = try Ended(["--commit", "HEAD"], in: folder)
    #expect(message.status == privateNameFound)
    #expect(
      message.errors.first?.contains(
        "\ncommit \(try short(in: folder)), 3 places more: kite\n") == true, "\(message)")
    try write(["b.txt": names.joined(separator: "\n") + "\n"], in: folder)
    do {
      try refuseKeysAndPrivateNames(
        repository: folder, say: { _ in }, privateRepositories: { ["owner/kite", "owner/reed"] })
      Issue.record("the names passed")
    } catch {
      #expect("\(error)".contains("\n3 places more, not committed: kite\n"), "\(error)")
      #expect("\(error)".contains("'s message: reed\n"), "\(error)")
    }
  }
}

/// What nobody could look for is told apart from what was found, and hides none of it.
@Test func aCommitThatWasFoundIsNotHiddenBehindNamesThatAreNotKnown() throws {
  try inAClone { folder in
    try write(["a.txt": "\(madeUpToken)\n"], in: folder)
    try commit("Of kite", in: folder)
    try write(["b.txt": "b\n"], in: folder)
    try commit("Of kite too", in: folder)
    let noList = { () throws -> [PrivateRepository] in throw Refused("gh: no network") }
    let found = try Ended(["--commit", "HEAD~1", "HEAD"], in: folder, listed: noList)
    #expect(found.status == keyFound)
    #expect(found.output == ["\(try short("HEAD~1", in: folder)) key: a.txt:1: a GitHub token"])
    #expect(found.errors.count == 2)
    #expect(
      found.errors.first?.contains("no private repository's name was looked for in them, as ")
        == true, "\(found.errors)")
    try git(["commit", "--quiet", "--allow-empty", "-m", "Of nothing"], in: folder)
    let notJudged = try Ended(["--commit", "HEAD~1", "HEAD"], in: folder, listed: noList)
    #expect(notJudged.status == 69)
    #expect(notJudged.output == [])
    #expect(notJudged.errors.count == 1)
  }
}

/// An error of the system that no refusal was made for is told as one with no known fix.
@Test func anErrorOfTheSystemAsTheNamesAreAskedForIsSaidToHaveNoKnownFix() throws {
  try inAClone { folder in
    try git(["commit", "--quiet", "--allow-empty", "-m", "Of nothing"], in: folder)
    let ended = try Ended(
      ["--commit", "HEAD~1", "HEAD"], in: folder, listed: { throw POSIXError(.EIO) })
    #expect(ended.status != 0)
    #expect(ended.output == [])
    #expect(
      ended.errors.first?.contains("the system gave an error OneGate has no refusal for") == true,
      "\(ended.errors)")
  }
}

/// A key in a commit that origin holds has another mend, as no rewording takes it back.
@Test func aKeyInACommitThatOriginHoldsIsOfAKindOfItsOwn() throws {
  try inAClone { folder in
    try write(["a.txt": "\(madeUpToken)\n"], in: folder)
    try commit("One", in: folder)
    try git(["update-ref", "refs/remotes/origin/other", "HEAD"], in: folder)
    try write(["b.txt": "\(madeUpToken)\n"], in: folder)
    try commit("Two", in: folder)
    let read = try Ended(["--commit", "HEAD~1", "HEAD"], in: folder)
    #expect(read.status == keyFound)
    #expect(
      read.output == [
        "\(try short("HEAD~1", in: folder)) pushed-key: a.txt:1: a GitHub token",
        "\(try short(in: folder)) key: b.txt:1: a GitHub token",
      ])
    #expect(read.errors.first?.contains("\npushed-key: each place above") == true)
  }
}

/// A word that is no commit is refused before GitHub is asked and before a commit is read, whatever stands beside it.
@Test func aWordThatNamesNoCommitIsRefusedBeforeAnythingIsRead() throws {
  try inAClone { folder in
    try write(["a.txt": "\(madeUpToken)\n"], in: folder)
    try commit("One", in: folder)
    let absent = String(repeating: "1234567890", count: 4)
    for (words, given, says) in [
      (["--commit", "HEAD", absent], "", "\(absent) names none here"),
      (["--commit", "HEAD", "nowhere"], "", "nowhere names none here"),
      (["--commit", "HEAD", "HEAD^{tree}"], "", "names a tree"),
      (["--commit", "HEAD", "HEAD\nHEAD"], "", "names none here"),
      (["--commit", "--stdin"], "HEAD\nnowhere\n", "nowhere names none here"),
      // git reads a name up to a zero byte, by which HEAD alone would be read
      (["--commit", "--stdin"], "HEAD\nHEAD\0nowhere\n", "HEAD\\0nowhere names none here"),
      (["--commit", "--stdin"], "HEAD\n\nHEAD\n", "line 2 is empty"),
      (
        ["--commit", "--stdin"], "HEAD\n" + String(repeating: "a", count: 5000), "line 2 is longer"
      ),
      (["--commit", "HEAD", "--stdin"], "", "--commit --stdin alone"),
      (["--commit"], "", "--commit --stdin alone"),
    ] {
      let ended = try Ended(words, given: given, in: folder)
      #expect(ended.status == 1, "\(words)")
      #expect(ended.output == [], "\(words)")
      #expect(ended.errors.count == 1, "\(words)")
      #expect(ended.errors.first?.contains(says) == true, "\(ended.errors)")
      #expect(ended.timesAsked == 0, "\(words)")
    }
  }
}

/// What listed the commits may have failed: an input with none, and one that ends within a line, is refused before GitHub
/// is asked and before a commit is read, though what stands on the line names a commit.
@Test func aListOfCommitsThatWasCutShortIsRefused() throws {
  try inAClone { folder in
    try write(["a.txt": "\(madeUpToken)\n"], in: folder)
    try commit("One", in: folder)
    let id = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    for (given, says) in [
      ("", "which holds none: none was read, "),
      (id, "line 1, \(id), is the last and has no line feed at its end"),
      ("HEAD~1\n\(id.prefix(9))", "line 2, \(id.prefix(9)), is the last and has no line feed"),
    ] {
      let ended = try Ended(["--commit", "--stdin"], given: given, in: folder)
      #expect(ended.status == 1, "\(ended)")
      #expect(ended.output == [], "\(ended)")
      #expect(ended.errors.count == 1, "\(ended)")
      #expect(ended.errors.first?.contains(says) == true, "\(ended)")
      #expect(ended.errors.first?.contains("see that what lists them (git rev-list)") == true)
      #expect(ended.timesAsked == 0, "\(ended)")
    }
  }
}

/// Several commits are read as each of them alone, whatever kind it is, and whatever the user's settings of git log.
@Test func severalCommitsHoldWhatEachHoldsAlone() throws {
  let names: Set = ["kite", "reed"]
  func each(_ commits: [String], together: Bool, in folder: String) throws -> [String] {
    try (together ? [commits] : commits.map { [$0] }).flatMap { some in
      var look = LookAtWhatIsPublished(
        repository: folder, names: names, tellsLinesOfAMessage: true)
      try look.read(commits: some)
      return look.found.flatMap { $0.keysTold + $0.namesTold + $0.binary.sorted() }
    }
  }
  try inRepository(["kite.md": "\(madeUpToken)\nkite\n"]) { folder in
    try git(["config", "log.showRoot", "false"], in: folder)
    try git(["config", "log.showSignature", "true"], in: folder)
    try git(["config", "log.diffMerges", "off"], in: folder)
    try git(["checkout", "--quiet", "-b", "side"], in: folder)
    try write(["\nreed": "a\n", "side": "of reed\n", "both": "1\n"], in: folder)
    try commit("side", in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["both": "2\nkite\n", "a.bin": "reed\0"], in: folder)
    try commit("of kite\r\nand\rreed\r\n", in: folder)
    let merged = try gitAttempt(["merge", "--quiet", "--no-commit", "side"], in: folder)
    // the conflict's status
    try #require(merged.end == .exited(1), "\(merged.log)")
    try write(["both": "1\n2\nof reed and kite\n", "reed.md": "kite\n"], in: folder)
    try commit("merge", in: folder)
    try git(["rm", "--quiet", "kite.md"], in: folder)
    try commit("removed", in: folder)
    try git(["commit", "--quiet", "--allow-empty", "--allow-empty-message", "-m", ""], in: folder)
    // the first's file goes on in the next, whose lines are none of its text
    try write(["key": "-----BEGIN PRIVATE KEY-----\n"], in: folder)
    try commit("begun", in: folder)
    try write(["last": "\u{1}commit kite\n/kite\n"], in: folder)
    try commit("\u{1}kite\n/reed", in: folder)
    let commits = try gitAnswer(["rev-list", "HEAD"], in: folder).split(separator: "\n")
      .map(String.init)
    try #require(commits.count == 8, "\(commits)")
    let alone = try each(commits, together: false, in: folder)
    #expect(try each(commits, together: true, in: folder) == alone)
    let root = try short(commits[7], in: folder)
    let merge = try short(commits[4], in: folder)
    let side = try short("side", in: folder)
    let other = try short(commits[4] + "^1", in: folder)
    for place in [
      "commit \(root), kite.md, its path: kite", "commit \(root), kite.md:1: a GitHub token",
      "commit \(merge), reed.md, its path: reed", "commit \(merge), both:3: kite",
      "commit \(side), \nreed, its path: reed", "commit \(other)'s message:1: kite",
      "commit \(other)'s message:3: reed", "a.bin",
    ] { #expect(alone.contains(place), "\(place) in \(alone)") }
    #expect(alone.allSatisfy { !$0.contains("\(merge), side") }, "the parent's own")
  }
}

/// A path may hold the end of a line, and each commit has one line all the same.
@Test func aCommitHasOneLineWhateverItsPathsHold() throws {
  try inAClone { folder in
    try write(["a\nb/kite": "a\n"], in: folder)
    try commit("One", in: folder)
    let read = try Ended(["--commit", "--stdin"], given: "HEAD\n", in: folder)
    #expect(read.output == ["\(try short(in: folder)) name: a b/kite, its path: kite"])
  }
}

/// The two bytes of a CRLF in a message may stand in two pieces of what git prints, and end one line.
@Test func aLineOfAMessageEndsOnceWhereverAPieceOfItEnds() throws {
  try inAClone { folder in
    for before in 65400...65400 + 150 where before % 50 < 3 || before > 65490 {
      let message = String(repeating: "a", count: before) + "\r\nkite\r\n"
      try write(["../message": message], in: folder)
      try git(
        ["commit", "--quiet", "--allow-empty", "--cleanup=verbatim", "-F", "../message"], in: folder
      )
    }
    let commits = try gitAnswer(["rev-list", "HEAD", "--not", "origin/main"], in: folder)
    let read = try Ended(["--commit", "--stdin"], given: "\(commits)\n", in: folder)
    let count = commits.split(separator: "\n").count
    #expect(read.output.count == count)
    #expect(read.output.allSatisfy { $0.hasSuffix(" name: its message:2: kite") }, "\(read.output)")
  }
}
