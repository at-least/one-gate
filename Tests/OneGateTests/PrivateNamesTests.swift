import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A name stands as a word of its own, in any case: beside a path's slash, an apostrophe or a dot, and not inside a
/// longer word or a longer name joined by a hyphen.
@Test(
  arguments: [
    ("as kite's report says", ["kite"]), ("relativePath = \"../../kite/swift\";", ["kite"]),
    ("Kite[812:9931] [xpc]", ["kite"]), ("see kite.md and KITE", ["kite"]),
    ("kites and kiteboard", []), ("kite-pond and pond", ["kite-pond", "pond"]),
    ("--kite", ["kite"]), ("nothing here", []),
  ] as [(String, [String])])
func aPrivateNameIsFoundAsAWordOfItsOwn(text: String, found: [String]) {
  #expect(privateNamesIn(text, among: ["kite", "pond", "kite-pond"]) == found)
}

/// A line of any length is read piece by piece, and holds the names it holds as a whole.
@Test func aNameIsFoundInALineThatIsReadInPieces() {
  let names: Set = ["kite", "kite.js", ".github", "pond-x", "réseau", "a.b.c"]
  let long = String(repeating: "x", count: 40)
  let hyphens = String(repeating: "-", count: 40)
  let lines = [
    "as kite says", "kites kiteboard", "Read Kite.js, then .github/x.", "kite.json a.kite.jsx",
    "\(long)kite kite\(long)", "\(long).kite.js.\(long)", "\(hyphens)kite\(hyphens)",
    "\(hyphens)kite\(hyphens)x", "\(hyphens).\(hyphens)", "z.a.b.c.d.a.b", "a.b.a.b.a.b.c",
    "說kite，pond-x。réseau", "e\u{301}kite kite\u{301} _\u{301}kite .\u{301}github",
    "kite.\(long).js", "", "kite", "x.\(hyphens)kite", "KITE pond-x kite\tRÉSEAU",
    "🇹🇼kite🇹🇼 👨‍👩‍👧.github", String(repeating: "kite.js.", count: 30),
  ]
  for line in lines {
    for size in 1...7 {
      for most in [1, 5, 16] {
        var read = NamesInALine(among: names, holding: most)
        var characters = WholeCharacters()
        var rest = Array(line.utf8)[...]
        while !rest.isEmpty {
          read.read(String(decoding: characters.with(rest.prefix(size)), as: UTF8.self))
          rest = rest.dropFirst(size)
        }
        read.read(String(decoding: characters.with([], isTheLast: true), as: UTF8.self))
        let found = read.ends()
        #expect(Set(found) == Set(privateNamesIn(line, among: names)), "\(line), \(size), \(most)")
        #expect(Set(found).count == found.count, "\(line), \(size), \(most)")
      }
    }
  }
}

/// The names of `line` as they are found where it is read in pieces of `size` characters, of which no more than one is
/// waited for before what is held is looked at.
private func namesRead(of line: String, inPiecesOf size: Int, among names: Set<String>) -> [String]
{
  var read = NamesInALine(among: names, holding: 1)
  var rest = line[...]
  while !rest.isEmpty {
    read.read(rest.prefix(size))
    rest = rest.dropFirst(size)
  }
  return read.ends()
}

/// Wherever a piece ends, the names are those of the whole line: each line of up to three of the parts that the look
/// treats differently, among names that are shorter than a word with its separator, as long and longer.
@Test func aNameIsFoundWhereverAPieceOfItsLineEnds() {
  let parts = [" ", "-", "--", ".", "/", "é", "說", "，", "a", "kite", "kites", "ab.kite"]
  var lines = [""]
  var longest = [""]
  for _ in 1...3 {
    longest = longest.flatMap { begun in parts.map { begun + $0 } }
    lines += longest
  }
  lines += [
    "a --kite b", "a ----kite---- b", "x -a- kite", "說--réseau，kite", "a.--kite--.b",
    // a mark that is of the alphabet joins what stands before it, a hyphen too, and ends the word there
    "--\u{345}kite", "kiteboard-\u{345}kite", "a.-\u{345}kite", " \u{345}kite", "kite-\u{345}",
  ]
  let sets: [Set<String>] = [
    ["kite"], ["a"], ["é", "kite"], ["ab.kite"], ["kite.a", "a"], ["a-kite", "說"], ["kite-------a"],
  ]
  var lost: [String] = []
  for names in sets {
    for line in lines {
      let whole = Set(privateNamesIn(line, among: names))
      for size in 1...9 where size == 1 || size < line.count {
        let read = namesRead(of: line, inPiecesOf: size, among: names)
        if Set(read) != whole || read.count != whole.count {
          lost.append("\(names.sorted()) in \"\(line)\" by \(size): \(read), not \(whole.sorted())")
        }
      }
    }
  }
  #expect(lost.isEmpty, "\(lost.count) are read otherwise, as \(lost.prefix(10))")
}

/// What a push would publish, each commit origin lacks with its message and the lines it adds, and what is not yet
/// committed, is read for the names; a name that stands in origin's tree already is a word of the repository's own.
@Test func aPrivateNameInWhatAPushWouldPublishIsFoundAndOneOriginHoldsIsNot() throws {
  try inRepository(["README.md": "a tool, with a lens\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    let names: Set = ["kite", "pond", "lens", "reed"]
    let none = try #require(try keysAndPrivateNamesUnpublished(repository: folder, names: names))
    #expect(none.found == [])
    #expect(none.ordinary == ["lens"])

    try write(
      ["Tests/A.swift": "// one line\n// as kite's report says\n", "reed/B.swift": "// none\n"],
      in: folder)
    try commit("Read the lens of reed", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["README.md": "a tool, with a lens\nand Pond's way\n"], in: folder)
    try write(["notes/new.md": "of no name\n"], in: folder)
    try write(["kite/x.txt": "x\n"], in: folder)
    #expect(
      try keysAndPrivateNamesUnpublished(repository: folder, names: names)?.found == [
        "commit \(tip)'s message: reed", "commit \(tip), reed/B.swift, its path: reed",
        "commit \(tip), Tests/A.swift:2: kite",
        "kite/x.txt, not committed, its path: kite", "README.md:2, not committed: pond",
      ])

    try commit("Written", in: folder)
    try git(["push", "--quiet", "origin", "main"], in: folder)
    #expect(try keysAndPrivateNamesUnpublished(repository: folder, names: names)?.found == [])
  }
}

/// Git tells of some faults of a clone and answers all the same, as of a folder of objects it borrows from that is gone:
/// a word of what it tells, as of that folder's path, is no word of the repository's own.
@Test func aWordOfWhatGitWarnsOfIsNoWordOfTheRepositorys() throws {
  try inRepository(["README.md": "a tool, with a lens\n"]) { folder in
    try git(
      [
        "update-ref", "refs/remotes/origin/main", try gitAnswer(["rev-parse", "HEAD"], in: folder),
      ],
      in: folder)
    try write(["a.txt": "as kite's report says\n"], in: folder)
    try commit("Read the lens", in: folder)
    let tip = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    try write([".git/objects/info/alternates": "/srv/kite/objects\n"], in: folder)
    let read = try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite", "lens"])
    #expect(read?.found == ["commit \(tip), a.txt:1: kite"])
    #expect(read?.ordinary == ["lens"])
  }
}

/// Where git cannot read what origin's branch holds, which words are the repository's own is not known: it is no answer
/// that it holds none of the names, by which one it holds already would be refused as new.
@Test(arguments: ["no object\n", nil])
func aTreeGitCannotSearchIsNoAnswerThatItHoldsNoName(object text: String?) throws {
  try inRepository(["README.md": "a tool, with a lens\n"]) { folder in
    try git(
      [
        "update-ref", "refs/remotes/origin/main", try gitAnswer(["rev-parse", "HEAD"], in: folder),
      ],
      in: folder)
    let blob = try gitAnswer(["rev-parse", "HEAD:README.md"], in: folder)
    let object = "\(folder)/.git/objects/\(blob.prefix(2))/\(blob.dropFirst(2))"
    // as git makes an object's file read-only
    try FileManager.default.removeItem(atPath: object)
    try text.map { try Data($0.utf8).write(to: URL(fileURLWithPath: object)) }
    let refused = #expect(throws: Refused.self) {
      try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite"])
    }
    let said = refused?.description ?? ""
    #expect(
      said.hasPrefix("which of the private names origin's branch holds already is not known, "),
      "\(said)")
    // git's own words name the object, in whichever language it writes them
    #expect(said.contains(blob), "\(said)")
    #expect(refused?.end == .exited(128), "\(said)")
  }
}

/// A repository with no origin publishes nothing a push could read.
@Test func aRepositoryWithNoOriginHasNothingUnpublishedToRead() throws {
  try inRepository(["README.md": "of kite\n"]) { folder in
    let found = try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite"])
    #expect(found == nil)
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

/// Each name a text holds is told at each line it stands on, numbered from 1 as an editor numbers them: a line ends
/// at LF, CRLF or CR.
@Test func eachNameIsToldAtItsLine() {
  let found = privateNamesByLine(
    in: "As kite says\r\n\r\nkite and pond\rPond, pond\nnone", among: ["kite", "pond"])
  #expect(found.map { "\($0.line): \($0.name)" } == ["1: kite", "3: kite", "3: pond", "4: pond"])
}

/// A name that holds a dot, as GitHub allows, is found as a word of its own too, and not inside a longer word.
@Test func aNameThatHoldsADotIsFound() {
  #expect(
    privateNamesIn("Read Kite.js, then .github/x.", among: ["kite.js", ".github", "kite"])
      == ["kite", "kite.js", ".github"])
  #expect(
    privateNamesIn("Reads kite.json, a.kite.jsx and the.github", among: ["kite.js", ".github"])
      == [])
}

/// A character is read as the String reads it, by its scalars and not byte by byte: a mark that joins the letter before it
/// is of its word, which is longer than a name then and holds none; one that joins `_`, `-` or a dot makes a character
/// that is neither of a word nor a dot, and ends the word before it; and a name of letters outside ASCII is found in any
/// case, as one of ASCII is, alone and joined by a dot to another. A line feed after a carriage return is of its
/// character, with the marks after it.
@Test func aMarkThatJoinsACharacterIsReadAsPartOfItsWord() {
  let names: Set = ["kite", ".github", "kite.js", "réseau", "kite.réseau"]
  #expect(privateNamesIn("e\u{301}kite", among: names) == [])
  #expect(privateNamesIn("kite\r\n\u{301}x kite\rkite\u{301}", among: names) == ["kite"])
  #expect(privateNamesIn("kite\u{301}", among: names) == [])
  #expect(privateNamesIn("_\u{301}kite kite\u{301}", among: names) == ["kite"])
  #expect(privateNamesIn(".\u{301}github", among: names) == [])
  #expect(privateNamesIn("--\u{345}kite kite-\u{345}", among: names) == ["kite"])
  #expect(privateNamesIn("\u{345}kite \u{301}kite", among: names) == ["kite"])
  #expect(privateNamesIn("\u{0600}kite", among: names) == [])
  #expect(privateNamesIn("a\u{200D}😀kite", among: names) == ["kite"])
  #expect(privateNamesIn("👨‍👩‍👧.github", among: names) == [".github"])
  #expect(privateNamesIn("kite\u{200D} kite", among: names) == ["kite"])
  #expect(
    privateNamesIn("Kite.JS kite.réseau RéSEAU", among: names) == [
      "kite", "kite.js", "kite.réseau", "réseau",
    ])
}

/// A letter that joins the character after it (U+0D4E, of the kind `Prepend` of Unicode's grapheme clusters) makes one
/// character with a hyphen that follows it, and that hyphen is of the word as any letter is: `\u{0D4E}-` and `foo\u{0D4E}-`
/// are read whole, as `asReadInAText` reads them, and are a name's where the name is that whole and none other's, so the
/// word ends at no character's middle and the look ends in no fault.
@Test func aHyphenThatJoinsTheLetterBeforeItIsOfItsWord() {
  let letter = "\u{0D4E}"
  #expect(privateNamesIn("\(letter)-", among: ["\(letter)-"]) == ["\(letter)-"])
  #expect(privateNamesIn("foo\(letter)-", among: ["foo\(letter)-"]) == ["foo\(letter)-"])
  #expect(
    privateNamesIn("\(letter)- kite", among: ["\(letter)-", "kite"]) == ["\(letter)-", "kite"])
  #expect(
    privateNamesIn("\(letter)-.kite", among: ["\(letter)-", "kite"]) == ["\(letter)-", "kite"])
  #expect(privateNamesIn("\(letter)-", among: [letter]) == [])
  #expect(privateNamesIn("foo\(letter)-", among: ["foo\(letter)"]) == [])
  #expect(privateNamesIn("foo\(letter)- kite", among: ["kite", "foo\(letter)"]) == ["kite"])
  #expect(asReadInAText("\(letter)-") == "\(letter)-")
  var places: [String] = []
  let text = "x foo\(letter)- kite"
  eachPlaceOfAPrivateName(in: text, among: ["foo\(letter)-"]) { name, at in
    places.append("\(name) at \(text[at])")
  }
  #expect(places == ["foo\(letter)- at foo\(letter)-"])
}

/// A hyphen that is a character of its own after a letter outside ASCII is none of the word, as it is after one of ASCII: the
/// letter's last byte is outside ASCII, which alone tells nothing of the hyphen. `café-` and `réseau--` are read as `café` and
/// `réseau`, before a space and before a dot, as `asReadInAText` reads them, and the name with the hyphen is found in none of them.
@Test func aHyphenAfterALetterOutsideASCIIIsNoneOfTheWord() {
  let marked = "e\u{301}"
  #expect(privateNamesIn("café- kite", among: ["café", "kite"]) == ["café", "kite"])
  #expect(privateNamesIn("réseau--", among: ["réseau"]) == ["réseau"])
  #expect(privateNamesIn("\(marked)- kite", among: [marked, "kite"]) == [marked, "kite"])
  #expect(privateNamesIn("café-.kite", among: ["café", "kite"]) == ["café", "kite"])
  #expect(privateNamesIn("-café-", among: ["café"]) == ["café"])
  #expect(privateNamesIn("café-", among: ["café-"]) == [])
  #expect(asReadInAText("café-") == "café")
  var places: [String] = []
  let text = "x café- kite"
  eachPlaceOfAPrivateName(in: text, among: ["café"]) { name, at in
    places.append("\(name) at \(text[at])")
  }
  #expect(places == ["café at café"])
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

/// What the check said and what it refused, run on a repository whose origin is `url`, with `listed` as GitHub's
/// answer.
private func checked(
  origin url: String?, fetched: Bool = true, isEmpty: Bool = false,
  adding text: String = "of nothing\n",
  listed: @escaping () throws -> [PrivateRepository] = { ["owner/kite", "other/reed"] }
) throws -> (said: [Line], refused: String?) {
  try inRepository(["README.md": "a tool, with reed\n"]) { folder in
    if let url { try git(["remote", "add", "origin", url], in: folder) }
    if isEmpty {
      try reachAnEmptyOrigin(in: folder)
    } else {
      try reachOrigin(by: "false", in: folder)
    }
    if fetched { try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder) }
    try write(["notes.md": text], in: folder)
    var said: [Line] = []
    do {
      try refuseKeysAndPrivateNames(
        repository: folder, say: { said.append($0) }, privateRepositories: listed)
      return (said, nil)
    } catch let refused as Refused {
      return (said, refused.description)
    }
  }
}

/// A public repository on GitHub is refused a private one's name, of any owner GitHub gives, in what a push would
/// publish, and is told the names its own tree holds, which are not looked for.
@Test func aPublicRepositoryIsRefusedAPrivateOnesNameAndToldOfThoseItsTreeHolds() throws {
  let refused = try checked(
    origin: "git@github.com:owner/tool.git", adding: "as kite's report says\n")
  #expect(
    refused.refused
      == "notes.md:1, not committed: kite\neach place above names a private repository of the owner's, which owner/tool, a public one, must not: say "
      + "what it is in general words (an app, a user's report, a server); a file not yet committed is reworded "
      + "before its commit, and a commit before the push, by git commit --amend for HEAD and git rebase's edit or "
      + "reword for an older one; a word that is said here as an ordinary one may "
      + "stand once the private repository's owner lets its name be said, which is the owner's to decide: gh repo edit "
      + "<owner>/<name> --add-topic name-may-be-said")
  let passed = try checked(origin: "git@github.com:owner/tool.git")
  #expect(passed.refused == nil)
  guard case .passed(let line)? = passed.said.first, passed.said.count == 1 else {
    Issue.record("one passed line was wanted: \(passed.said)")
    return
  }
  #expect(
    line.hasPrefix(
      "gate: what a push would publish \(saidThatNoKeyIsHeld) and names none of the 2 private repositories GitHub gave, "
        + "but for reed, taken as words of the repository's own as origin's tree holds them"),
    "\(line)")
}

/// Its topic on GitHub lets the name of one private repository be said and opens nothing else of it: another owner's of
/// the same name keeps it, and the repository is a private one still, in which no name is looked for.
@Test func aNameWhoseRepositoryLetsItBeSaidIsNotRefused() throws {
  let open = PrivateRepository("owner/kite", nameMayBeSaid: true)
  func checkedOf(_ url: String, listed: [PrivateRepository]) throws -> (
    said: String, refused: String?
  ) {
    let result = try checked(origin: url, adding: "kite and heron\n", listed: { listed })
    return ("\(result.said)", result.refused)
  }
  let tool = "git@github.com:owner/tool.git"
  let passed = try checkedOf(tool, listed: [open, "owner/plover"])
  #expect(passed.refused == nil)
  #expect(
    passed.said.contains(
      "names none of the 1 private repositories GitHub gave; not counted: kite, which may be said, by the topic "
        + "name-may-be-said of the repository on GitHub"), "\(passed.said)")
  let beside = try checkedOf(tool, listed: [open, "owner/heron"])
  #expect(beside.refused?.hasPrefix("notes.md:1, not committed: heron\neach place") == true)
  // a name that is an ordinary word is refused as any, and nothing else tells the way out there is
  #expect(
    beside.refused?.contains(
      "a word that is said here as an ordinary one may stand once the private repository's owner lets its name be said, "
        + "which is the owner's to decide: gh repo edit <owner>/<name> --add-topic name-may-be-said"
    ) == true,
    "\(beside.refused ?? "")")
  let kept = try checkedOf(tool, listed: [open, "other/kite"])
  #expect(kept.refused?.hasPrefix("notes.md:1, not committed: kite\neach place") == true)
  let unsaid = try checked(origin: tool, adding: "nothing\n", listed: { [open, "other/kite"] })
  #expect(!"\(unsaid.said)".contains("may be said"), "\(unsaid.said)")
  let own = try checkedOf("git@github.com:owner/kite.git", listed: [open, "owner/heron"])
  #expect(own.said.contains("owner/kite is private itself"), "\(own.said)")
}

/// A private repository's name from before it was renamed is refused as its name now is, by the gate's own look, and the
/// line that names none says how many there were beside the repositories.
@Test func aFormerNameOfAPrivateRepositoryIsRefusedAsItsNameIs() throws {
  let tool = "git@github.com:owner/tool.git"
  let renamed = PrivateRepository(
    "owner/heron", description: "Of birds (formerly kite, pond)", nameMayBeSaid: false)
  let refused = try checked(origin: tool, adding: "as Kite's report says\n", listed: { [renamed] })
  #expect(
    refused.refused?.hasPrefix(
      "notes.md:1, not committed: kite\nkite is a former name of the private repository owner/heron\neach place"
    ) == true)
  let passed = try checked(origin: tool, listed: { [renamed, "other/plover"] })
  #expect(passed.refused == nil)
  #expect(
    "\(passed.said)".contains(
      "names none of the 2 private repositories GitHub gave, by its name or by one of the 2 former names"
    ),
    "\(passed.said)")

  // the topic is the repository's, so it lets each of its names be said
  let open = PrivateRepository(
    "owner/heron", description: "(formerly kite)", nameMayBeSaid: true)
  let said = try checked(origin: tool, adding: "kite and heron\n", listed: { [open] })
  #expect(said.refused == nil)
  #expect("\(said.said)".contains("; not counted: heron kite, which may be said"), "\(said.said)")

  let unread = PrivateRepository(
    "owner/heron", description: "(formerly the kite)", nameMayBeSaid: false)
  let stopped = try checked(origin: tool, listed: { [unread] })
  #expect(
    stopped.refused?.hasPrefix("the description of the private repository owner/heron") == true,
    "\(stopped)")
}

/// A clone made before the rename has the address of then, and says its own name everywhere: it is no public one.
@Test func aCloneWhoseOriginHasAPrivateRepositorysFormerAddressIsPrivate() throws {
  let renamed = PrivateRepository(
    "owner/heron", description: "(formerly kite)", nameMayBeSaid: false)
  func checkedOf(_ name: String) throws -> (said: [Line], refused: String?) {
    try checked(
      origin: "git@github.com:\(name).git", adding: "of kite\n", listed: { [renamed] })
  }
  let own = try checkedOf("owner/Kite")
  #expect(own.refused == nil)
  #expect(
    own.said == [
      .passed(
        "gate: what a push would publish \(saidThatNoKeyIsHeld); no private repository's name was looked for, as owner/Kite is private itself, as the former name of "
          + "owner/heron by that one's description on GitHub")
    ])
  // another owner's of that name is another repository
  #expect(try checkedOf("other/kite").refused?.hasPrefix("notes.md:1, not committed: kite") == true)
}

/// By each way of `one-gate private-names`: a commit, a text, and a text written again.
@Test func aFormerNameIsLookedForInACommitAndInATextAndReplaced() throws {
  let listed = {
    [
      PrivateRepository(
        "owner/heron", description: "(formerly kite)", nameMayBeSaid: false)
    ]
  }
  try inRepository(["README.md": "a tool\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(
      ["../texts/a.md": "As kite and heron say\n", "../texts/b.md": "Of none\n"], in: folder)
    try write(["a.md": "a\n"], in: folder)
    try commit("As kite says", in: folder)
    let commit = ended(["--commit", "HEAD"], in: folder, listed: listed)
    #expect(commit.status == privateNameFound, "\(commit)")
    #expect(
      commit.line.contains(
        "'s message:1: kite\nkite is a former name of the private repository owner/heron\n"),
      "\(commit)")
    let text = ended(["--text", "../texts/a.md"], in: folder, listed: listed)
    #expect(text.status == privateNameFound, "\(text)")
    #expect(text.line.contains("a.md:1: kite\n"), "\(text)")
    let none = ended(["--text", "../texts/b.md"], in: folder, listed: listed)
    #expect(
      none.line.contains(
        "none of the 1 private repositories GitHub gave, by its name or by one of the 1 former names"
      ),
      "\(none)")
    var printed = ""
    let replaced = ended(
      ["--text", "../texts/a.md", "--replaced-by", "an app"], in: folder, listed: listed,
      print: { printed = $0 })
    #expect(replaced.status == 0, "\(replaced)")
    #expect(printed == "As an app and an app say\n")
    #expect(
      replaced.line.contains(
        "the names of the 1 private repositories GitHub gave and the 1 former names were looked for"
      ),
      "\(replaced)")
  }
}

/// The first push to a repository just made publishes every commit, so each is read, and no word is origin's own.
@Test func aFirstPushToAnOriginWithNoBranchIsReadWhole() throws {
  let result = try checked(
    origin: "git@github.com:owner/tool.git", fetched: false, isEmpty: true, adding: "of kite\n")
  let refused = try #require(result.refused)
  #expect(refused.contains(", README.md:1: reed"), "\(refused)")
  #expect(refused.contains("notes.md:1, not committed: kite"), "\(refused)")
}

/// Before its first commit, what the checkout holds is read all the same: the paths and lines of what git has been
/// told of and of what it has not.
@Test func aRepositoryWithNoCommitYetIsReadToo() throws {
  try inFolder { folder in
    let new = "\(folder)/new"
    try git(["init", "--quiet", "--initial-branch=main", new], in: folder)
    try setOriginOnGitHub(in: new)
    try reachAnEmptyOrigin(in: new)
    try write(["added.md": "of reed\n"], in: new)
    try git(["add", "added.md"], in: new)
    try write(["notes.md": "of kite\n"], in: new)
    let refused = #expect(throws: Refused.self) {
      try refuseKeysAndPrivateNames(
        repository: new, say: { _ in }, privateRepositories: { ["owner/kite", "other/reed"] })
    }
    #expect(
      refused?.description.hasPrefix(
        "added.md:1, not committed: reed\nnotes.md:1, not committed: kite\n") == true,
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
    try write(["notes.md": "of kite\n"], in: folder)
    try commit("Tell of kite", in: folder)
    #expect(try headOrNoFile(of: folder) == "HEAD")
    try loseTheObject(try gitAnswer(["rev-parse", "HEAD"], in: folder), in: folder)
    #expect(try headOrNoFile(of: folder) == "HEAD")
    let lost = #expect(throws: Refused.self) {
      try refuseKeysAndPrivateNames(
        repository: folder, say: { _ in }, privateRepositories: { ["owner/kite"] })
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
    try write(["notes.md": "of kite\n"], in: folder)
    try commit("Tell of kite", in: folder)
    let branch = try gitAnswer(["symbolic-ref", "HEAD"], in: folder)
    try write([".git/\(branch)": ref], in: folder)
    let refused = #expect(throws: Refused.self) {
      try refuseKeysAndPrivateNames(
        repository: folder, say: { _ in }, privateRepositories: { ["owner/kite"] })
    }
    #expect(
      refused?.description.hasPrefix(
        "whether \(folder) has a commit yet is not known, as git cannot read \(branch), to which HEAD links: "
      )
        == true,
      "\(refused?.description ?? "")")
  }
}

/// A clone with a commit that is not pushed and names a private repository, origin's branch fetched into it, once `changes`
/// was made of its refs: what the look for keys and private names refused, and what it said.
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
    try write(["notes.md": "of kite\n"], in: folder)
    try commit("Tell of kite", in: folder)
    try changes(folder)
    var said: [Line] = []
    do {
      try refuseKeysAndPrivateNames(
        repository: folder, say: { said.append($0) }, privateRepositories: { ["owner/kite"] })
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
    #expect(refused?.contains("notes.md:1: kite") == true, "\(refused ?? "\(said)")")
  } else {
    #expect(refused == nil)
    #expect(
      said == [
        .passed(
          "gate: no key, no secret in plaintext and no private repository's name was looked for, as origin's branch is not fetched, so what a "
            + "push would publish is not known")
      ])
  }
}

/// Where the names cannot be had or need not be looked for, the check says why and passes, and that it looked for keys
/// where it did.
@Test(
  arguments: [
    (
      "/srv/tool.git", true,
      "what a push would publish \(saidThatNoKeyIsHeld); no private repository's name was looked for, as origin is no "
        + "repository on GitHub"
    ),
    (
      "git@github.com:owner/kite.git", true,
      "what a push would publish \(saidThatNoKeyIsHeld); no private repository's name was looked for, as owner/kite is "
        + "private itself"
    ),
    (
      "git@github.com:owner/tool.git", false,
      "no key, no secret in plaintext and no private repository's name was looked for, as origin's branch is not fetched, so what a push would "
        + "publish is not known"
    ),
  ] as [(String, Bool, String)])
func theCheckSaysWhyItLookedForNoName(origin: String, fetched: Bool, said: String) throws {
  let result = try checked(origin: origin, fetched: fetched, adding: "of kite\n")
  #expect(result.refused == nil)
  #expect(result.said == [.passed("gate: \(said)")])
}

/// GitHub's machines' token lists no private repository: the check says what gh said and passes.
@Test func aListGitHubDoesNotGiveIsSaidAndPasses() throws {
  let result = try checked(origin: "git@github.com:owner/tool.git", adding: "of kite\n") {
    throw Refused("gh api ended with exit status 1: Resource not accessible by integration")
  }
  #expect(result.refused == nil)
  #expect(
    result.said == [
      .passed(
        "gate: what a push would publish \(saidThatNoKeyIsHeld); no private repository's name was looked for, as "
          + "GitHub did not give them: gh api ended with exit status 1: Resource not accessible by integration"
      )
    ])
}

/// A path is read as git has it, whatever the user's git prints: one reached by a rename, one git quotes (a letter
/// outside ASCII, a space), and one with diff.noprefix or diff.mnemonicPrefix set.
@Test func aPathIsReadThroughARenameAQuoteAndTheUsersPrefixes() throws {
  try inRepository(["README.md": "a tool\n", "notes.md": "of nothing\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["config", "diff.noprefix", "true"], in: folder)
    try git(["config", "diff.mnemonicPrefix", "true"], in: folder)
    try git(["mv", "notes.md", "kite.md"], in: folder)
    try write(["新 reed.md": "of nothing\nof pond\n"], in: folder)
    try commit("Moved", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["mv", "README.md", "lens.md"], in: folder)
    let found = try keysAndPrivateNamesUnpublished(
      repository: folder, names: ["kite", "reed", "pond", "lens"])
    #expect(
      found?.found == [
        "commit \(tip), kite.md, its path: kite", "commit \(tip), 新 reed.md, its path: reed",
        "commit \(tip), 新 reed.md:2: pond", "lens.md, not committed, its path: lens",
      ])
  }
}

/// A file changed where origin's tree holds the name in a path publishes no new name: only the path of a file a
/// commit adds is read, and a name a path of origin's tree holds is a word of the repository's own.
@Test func aFileChangedInAFolderOriginsTreeNamesIsNotRefused() throws {
  try inRepository(["Sources/Kite/A.swift": "let a = 1\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(
      ["Sources/Kite/A.swift": "let a = 2\n", "Sources/Kite/B.swift": "let b = 1\n"], in: folder)
    try commit("Changed", in: folder)
    let found = try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite"])
    #expect(found?.found == [])
    #expect(found?.ordinary == ["kite"])
  }
}

/// An untracked file is read as git would commit it: a link for its own text, its target's path, never followed, as
/// one to a pipe would hold the run for good (git lists no pipe itself); a line of bytes that are no UTF-8 (Latin-1)
/// with each such byte replaced; and a repository inside, one with no commit too, for its path alone. Each path comes
/// before the lines.
@Test func anUntrackedFileIsReadAsGitWouldCommitIt() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["a.txt": "one\ntwo\nof kite\n"], in: folder)
    try (Data([0xE9, 0xE9]) + Data(" lens caf".utf8) + Data([0xE9, 0x0A])).write(
      to: URL(fileURLWithPath: "\(folder)/b.txt"))
    try run(["mkfifo", "\(folder)/pipe"], output: .ofThisProcess, errors: .ofThisProcess)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/reed.link", withDestinationPath: "\(folder)/pipe")
    // git publishes a link's own text, its target's path, and not what the target holds
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/c.link", withDestinationPath: "a.txt")
    try FileManager.default.createDirectory(
      atPath: "\(folder)/pond", withIntermediateDirectories: false)
    try git(["init", "--quiet"], in: "\(folder)/pond")
    try write(["pond/x.md": "of kite\n"], in: folder)
    let found = try keysAndPrivateNamesUnpublished(
      repository: folder, names: ["kite", "pond", "reed", "lens"])
    #expect(
      found?.found == [
        "pond/, not committed, its path: pond", "reed.link, not committed, its path: reed",
        "a.txt:3, not committed: kite", "b.txt:1, not committed: lens",
      ])
  }
}

/// dotfiles, a common word GitHub may give as a repository's name, is never looked for.
@Test func theCommonWordThatNamesAPrivateRepositoryIsNotLookedFor() throws {
  let result = try checked(origin: "git@github.com:owner/tool.git", adding: "of the dotfiles\n") {
    ["owner/dotfiles", "owner/kite"]
  }
  #expect(result.refused == nil)
  guard case .passed(let line)? = result.said.first, result.said.count == 1 else {
    Issue.record("one passed line was wanted: \(result.said)")
    return
  }
  #expect(
    line.hasPrefix(
      "gate: what a push would publish \(saidThatNoKeyIsHeld) and names none of the 1 private repositories GitHub gave"
    ),
    "\(line)")
}

/// What `one-gate private-names --commit` said and refused of HEAD's message, and whether it judged.
private func messageChecked(
  _ message: String, origin url: String = "git@github.com:owner/tool.git", fetched: Bool = true,
  isEmpty: Bool = false,
  listed: @escaping () throws -> [PrivateRepository] = {
    ["owner/kite", "owner/dotfiles", "other/reed"]
  }
) throws -> (said: [Line], refused: String?, judged: Bool, commit: String) {
  try inRepository(["README.md": "a tool, with reed\n"]) { folder in
    try git(["remote", "add", "origin", url], in: folder)
    if isEmpty {
      try reachAnEmptyOrigin(in: folder)
    } else {
      try reachOrigin(by: "false", in: folder)
    }
    if fetched { try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder) }
    try write(["a.md": "a\n"], in: folder)
    try commit(message, in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    var said: [Line] = []
    do {
      let passed = try refuseKeysAndPrivateNamesInTheCommit(
        of: "HEAD", repository: folder, privateRepositories: listed)
      said.append(.passed("one-gate private-names: \(passed)"))
      return (said, nil, true, tip)
    } catch let found as PrivateNameFound {
      return (said, found.description, true, tip)
    } catch let notJudged as NotJudged {
      return (said, notJudged.description, false, tip)
    }
  }
}

/// One commit's message is read as one-gate test reads it, for a hook right after the commit: a name is refused, one
/// origin's tree holds and the common word are not, and where nothing need be looked for it passes saying why.
@Test func aCommitsMessageIsRefusedAPrivateRepositorysName() throws {
  let refused = try messageChecked("As kite's report says")
  #expect(refused.judged)
  #expect(
    refused.refused?.hasPrefix(
      "commit \(refused.commit)'s message:1: kite\neach place above names a private repository of the owner's, "
        + "which owner/tool, a public one, must not") == true, "\(refused)")
  let passed = try messageChecked("Read reed and the dotfiles")
  #expect(passed.refused == nil)
  guard case .passed(let line)? = passed.said.first else {
    Issue.record("a passed line was wanted: \(passed.said)")
    return
  }
  #expect(
    line.contains(
      "commit \(passed.commit) \(saidThatNoKeyIsHeld) and names none of the 2 private repositories GitHub gave, but for "
        + "reed, taken as words of the repository's own as origin's tree holds them: one that names the private repository there is mended in "
        + "the tree"), "\(line)")
  let elsewhere = try messageChecked("As kite says", origin: "/srv/tool.git")
  #expect(elsewhere.refused == nil)
  #expect(elsewhere.said.count == 1)
}

/// A commit is read whole, as a push publishes it: its message, the paths it adds and the lines it adds.
@Test func aCommitIsReadForItsMessageItsPathsAndItsLines() throws {
  try inRepository(["README.md": "a tool, with reed\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["docs/kite/notes.md": "a\n", "b.md": "one\nas kite does\n"], in: folder)
    try commit("Of nothing", in: folder)
    let short = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    let read = ended(["--commit", "HEAD"], in: folder)
    #expect(read.status == 65, "\(read)")
    #expect(
      read.line.hasPrefix(
        "one-gate private-names: commit \(short), docs/kite/notes.md, its path: kite\ncommit \(short), b.md:2: kite\n"
      ), "\(read)")
    try write(["c.md": "of reed\n"], in: folder)
    try commit("Of reed alone", in: folder)
    let clean = ended(["--commit", "HEAD"], in: folder)
    #expect(clean.status == 0, "\(clean)")
    #expect(clean.line.contains("commit "), "\(clean)")
    #expect([read, clean].flatMap(\.wrong) == [], "each ending is one line, with its time")
  }
}

/// A hook before the first push to a repository just made judges the message, so the push needs no way round it.
@Test func aMessageIsJudgedBeforeTheFirstPushToAnOriginWithNoBranch() throws {
  let passed = try messageChecked("Of nothing", fetched: false, isEmpty: true)
  #expect(passed.judged)
  #expect(passed.refused == nil)
  let refused = try messageChecked("As reed says", fetched: false, isEmpty: true)
  #expect(refused.judged)
  #expect(refused.refused?.contains("'s message:1: reed") == true, "\(refused)")
}

/// Where GitHub gives no list, or origin's branch is not fetched, the message is not judged, which its exit status
/// tells apart from a pass.
@Test func aMessageIsNotJudgedWhereTheNamesOrOriginsWordsAreNotKnown() throws {
  let noList = try messageChecked("As kite says") {
    throw Refused("gh: Requires authentication (HTTP 401)")
  }
  #expect(!noList.judged)
  #expect(
    noList.refused?.contains(
      "in commit \(noList.commit), as GitHub did not give them: gh: Requires authentication (HTTP 401)"
    ) == true,
    "\(noList)")
  let notFetched = try messageChecked("As kite says", fetched: false)
  #expect(!notFetched.judged)
  #expect(
    notFetched.refused?.contains(
      "as origin's branch is not fetched, so the words its tree holds are not known") == true)
}

/// `one-gate private-names --commit <commit>` ends as the hook reads it, run from any folder of a checkout: 0 where
/// nothing is found or none need be looked for, 65 for a name found, 1 for other words or no commit, and 69 where
/// GitHub gave no list or origin's branch is not fetched, each said in one `Line` ending with its time.
@Test func oneGatePrivateNamesEndsWithAStatusForEachOutcome() throws {
  try inRepository(["README.md": "a tool\n", "docs/a.md": "a\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try write(["a.md": "a\n"], in: folder)
    try commit("As kite says", in: folder)
    try write(["b.md": "b\n"], in: folder)
    try commit("Of nothing", in: folder)
    var wrong: [String] = []
    func ending(
      _ words: [String], in place: String? = nil,
      listed: @escaping () throws -> [PrivateRepository] = { ["owner/kite"] }
    ) -> Int32 {
      let result = ended(words, in: place ?? "\(folder)/docs", listed: listed)
      wrong += result.wrong
      return result.status
    }
    #expect(ending(["--commit", "HEAD"]) == 69, "origin's branch is not fetched")
    try git(["update-ref", "refs/remotes/origin/main", "HEAD~2"], in: folder)
    #expect(ending(["--commit", "HEAD~1"]) == 65, "a name found")
    #expect(ending(["--commit", "HEAD"]) == 0, "none found")
    #expect(ending(["--commit", "nowhere"]) == 1, "no commit")
    #expect(ending(["HEAD"]) == 1, "other words")
    #expect(try inFolder { ending(["--commit", "HEAD"], in: $0) } == 1, "no checkout")
    let outside = try inFolder { nowhere in
      var said: [Line] = []
      _ = privateNamesMain(["--commit", "HEAD"], in: nowhere, say: { said.append($0) })
      return said
    }
    #expect(
      "\(outside)".contains("run one-gate private-names inside the checkout of the commit"),
      "\(outside)")
    #expect(ending(["--commit", "HEAD~1"]) { throw Refused("gh: no network") } == 69, "no list")
    #expect(
      ending(["--commit", "HEAD~1"]) { ["owner/kite", "owner/tool"] } == 0, "private itself")
    try git(["remote", "set-url", "origin", "/srv/tool.git"], in: folder)
    #expect(ending(["--commit", "HEAD~1"]) == 0, "origin is not on GitHub")
    #expect(wrong == [], "each ending is one line, of the program's name, with how long it took")
  }
}

/// What `one-gate private-names` ended with, its one line, and what is wrong with how it said it: each ending is one
/// line, which names the program and ends with its time.
private func ended(
  _ words: [String], in folder: String,
  listed: @escaping () throws -> [PrivateRepository] = {
    ["owner/kite", "owner/reed", "owner/dotfiles"]
  },
  print: (String) throws -> Void = { _ in }
) -> (status: Int32, line: String, wrong: [String]) {
  var said: [Line] = []
  let status = privateNamesMain(
    words, in: folder, say: { said.append($0) }, print: print, privateRepositories: listed)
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

/// `one-gate private-names --text <file>` reads a file's text as a commit's message is read, with the same names and
/// the same endings: 65 naming each name, beside bytes that are no UTF-8 too; 0 where none is found, a name origin's
/// tree holds passed over; 0 in a private repository, saying why; 69 where GitHub gives no list; and 1, with its fix,
/// for no file, a folder, and a file that holds a zero byte, as text in UTF-16 does. A link is read as the file it
/// names. Each line names the bytes read.
@Test func aFilesTextIsReadForTheNamesAsAMessageIs() throws {
  try inRepository(["README.md": "a tool, with reed\n", "docs/a.md": "a\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let texts = "\(folder)/../texts"
    try write(
      [
        "named.md": "## Proof\nAs kite's report says\n", "clean.md": "Read reed and the dotfiles\n",
      ],
      in: texts)
    try Data([0xFF] + Array("kite".utf8) + [0xC3, 0x0A]).write(
      to: URL(fileURLWithPath: "\(texts)/bytes.md"))
    try Data(try #require("As kite says".data(using: .utf16LittleEndian))).write(
      to: URL(fileURLWithPath: "\(texts)/utf16.md"))

    let named = ended(["--text", "\(texts)/named.md"], in: folder)
    #expect(named.status == 65)
    #expect(
      named.line.hasPrefix(
        "one-gate private-names: \(texts)/named.md:2: kite\neach place above names a private repository of the "
          + "owner's, which owner/tool, a public one, must not: say what it is in general words (an app, a user's "
          + "report, a server); a text is reworded before it is published, and read again; a word that is said here as an ordinary one may "
          + "stand once the private repository's owner lets its name be said, which is the owner's to decide: gh repo edit "
          + "<owner>/<name> --add-topic name-may-be-said ("),
      "\(named)")
    try FileManager.default.createSymbolicLink(
      atPath: "\(texts)/link.md", withDestinationPath: "\(texts)/named.md")
    let link = ended(["--text", "\(texts)/link.md"], in: folder)
    #expect(link.status == 65, "a link is read as the file it names: \(link)")
    let bytes = ended(["--text", "\(texts)/bytes.md"], in: folder)
    #expect(bytes.status == 65)
    #expect(
      bytes.line.hasPrefix("one-gate private-names: \(texts)/bytes.md:1: kite\n"), "\(bytes)"
    )

    let clean = ended(["--text", "../../texts/clean.md"], in: "\(folder)/docs")
    #expect(clean.status == 0)
    #expect(
      clean.line.hasPrefix(
        "one-gate private-names: ../../texts/clean.md (27 bytes) \(saidThatNoKeyIsHeld) and names none of the 2 private "
          + "repositories GitHub gave, but for reed, taken as words of the repository's own as origin's tree holds them"
      ),
      "\(clean)")

    let privateItself = ended(["--text", "\(texts)/named.md"], in: folder) {
      ["owner/kite", "owner/tool"]
    }
    #expect(privateItself.status == 0)
    #expect(
      privateItself.line.hasPrefix(
        "one-gate private-names: \(texts)/named.md (31 bytes) \(saidThatNoKeyIsHeld); no private repository's name "
          + "was looked for in it, as owner/tool is private itself ("), "\(privateItself)")
    let noList = ended(["--text", "\(texts)/named.md"], in: folder) {
      throw Refused("gh: no network")
    }
    #expect(noList.status == 69)
    #expect(noList.line.contains("as GitHub did not give them: gh: no network"), "\(noList)")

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
          + "a name's letters): write the text in UTF-8 and run it again"), "\(utf16)")
    #expect(
      [named, link, bytes, clean, privateItself, noList, missing, aFolder, utf16].flatMap(\.wrong)
        == [],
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

/// A mirror whose HEAD names no commit, as of an empty repository or of a branch deleted on origin, is told of its
/// HEAD: it is no worktree of a mirror, and to run it in the mirror itself would be told where it runs already.
@Test func aMirrorWhoseHeadNamesNoCommitIsToldToNameOriginsBranch() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    let mirror = "\(folder)/../mirror.git"
    try git(["clone", "--quiet", "--mirror", folder, mirror], in: folder)
    try setOriginOnGitHub(in: mirror)
    try git(["symbolic-ref", "HEAD", "refs/heads/gone"], in: mirror)
    try write(["text.md": "As kite says\n"], in: folder)
    let unborn = ended(["--text", "\(folder)/text.md"], in: mirror)
    #expect(unborn.status == 69)
    // the line holds the checkout's path too, which may be in a folder of any name
    #expect(!unborn.line.contains("a worktree of the mirror"), "\(unborn)")
    #expect(
      unborn.line.contains("/mirror.git names no commit by its HEAD (refs/heads/gone)"), "\(unborn)"
    )
    #expect(
      unborn.line.contains("git symbolic-ref HEAD refs/heads/<origin's branch>"), "\(unborn)")
    #expect(unborn.wrong == [])
    // one that names an object which is no commit, as where the commit was deleted on origin, is answered alike
    let tree = try gitAnswer(["rev-parse", "refs/heads/main^{tree}"], in: mirror)
    try git(["symbolic-ref", "HEAD", "refs/heads/main"], in: mirror)
    try (tree + "\n").write(toFile: "\(mirror)/HEAD", atomically: true, encoding: .utf8)
    let detached = ended(["--text", "\(folder)/text.md"], in: mirror)
    #expect(detached.status == 69)
    #expect(
      detached.line.contains("/mirror.git names no commit by its HEAD (detached at \(tree))"),
      "\(detached)")
    #expect(detached.wrong == [])
    // the fix it gives is enough
    try git(["symbolic-ref", "HEAD", "refs/heads/main"], in: mirror)
    #expect(ended(["--text", "\(folder)/text.md"], in: mirror).status == 65)
  }
}

/// A mirror of origin (git clone --mirror, bare), as commit-review keeps one, is read as a checkout is, its HEAD
/// standing for origin's branch, for a text and a message alike; so is a clone of the mirror with no files checked out
/// whose origin is set to GitHub's address, where commit-review reads an issue's text. A text is refused in a clone of
/// the mirror whose origin is the mirror's folder, no repository on GitHub, and in a bare repository that is no
/// mirror, whose branches are not known to be origin's; in a worktree of the mirror it is not judged (69), as that has
/// no origin/…, and the line names the clone to run it in.
@Test func aMirrorOfOriginIsReadAsACheckoutIs() throws {
  try inRepository(["README.md": "a tool, with reed\n"]) { folder in
    let (mirror, bare, texts) = (
      "\(folder)/../mirror.git", "\(folder)/../bare.git", "\(folder)/../texts"
    )
    try git(["clone", "--quiet", "--mirror", folder, mirror], in: folder)
    try git(["clone", "--quiet", "--bare", folder, bare], in: folder)
    for repository in [mirror, bare] {
      try setOriginOnGitHub(in: repository)
    }
    try write(["named.md": "As kite says\n", "clean.md": "Of reed\n"], in: texts)

    let named = ended(["--text", "\(texts)/named.md"], in: mirror)
    #expect(named.status == 65)
    #expect(
      named.line.hasPrefix("one-gate private-names: \(texts)/named.md:1: kite\n"),
      "\(named)")
    let clean = ended(["--text", "\(texts)/clean.md"], in: mirror)
    #expect(clean.status == 0)
    #expect(clean.line.contains("GitHub gave, but for reed, taken as words"), "\(clean)")
    let message = ended(["--commit", "HEAD"], in: mirror)
    #expect(message.status == 0)

    // a clone of the mirror has the mirror's folder for its origin, so where a text goes is not known there
    let clone = "\(folder)/../clone"
    try git(["clone", "--quiet", "--shared", mirror, clone], in: folder)
    let ofAClone = ended(["--text", "\(texts)/named.md"], in: clone)
    #expect(ofAClone.status == 1)
    #expect(
      ofAClone.line.contains(
        "as origin (\(mirror)) is no repository on GitHub: run one-gate private-names --text inside the checkout "
          + "of the repository the text goes to, or a mirror of it (git clone --mirror), whose origin is its "
          + "address on GitHub: a clone of a mirror has the mirror's folder for its origin ("),
      "\(ofAClone)")
    let messageOfAClone = ended(["--commit", "HEAD"], in: clone)
    #expect(messageOfAClone.status == 0, "a message off GitHub passes, as before")

    // commit-review's place: a clone of the mirror with no files checked out, its origin set to GitHub's address, so
    // origin/HEAD and origin/main stand for the published branch
    let snapshot = "\(folder)/../snapshot"
    try git(["clone", "--quiet", "--shared", "--no-checkout", mirror, snapshot], in: folder)
    try setOriginOnGitHub(in: snapshot)
    try write(
      ["issue.md": "Proof\n\nAs kite says\n", "issue-clean.md": "Proof\n\nOf reed\n"], in: texts)
    let inTheSnapshot = ended(["--text", "\(texts)/issue.md"], in: snapshot)
    #expect(inTheSnapshot.status == 65)
    #expect(
      inTheSnapshot.line.hasPrefix(
        "one-gate private-names: \(texts)/issue.md:3: kite\n"),
      "\(inTheSnapshot)")
    let cleanInTheSnapshot = ended(["--text", "\(texts)/issue-clean.md"], in: snapshot)
    #expect(cleanInTheSnapshot.status == 0)
    #expect(
      cleanInTheSnapshot.line.contains("GitHub gave, but for reed, taken as words"),
      "\(cleanInTheSnapshot)")

    // a worktree of the mirror shares its config but has no origin/…: not judged, and told what to run instead
    let worktree = "\(folder)/../worktree"
    try git(["worktree", "add", "--quiet", "--detach", worktree, "main"], in: mirror)
    let inAWorktree = ended(["--text", "\(texts)/named.md"], in: worktree)
    #expect(inAWorktree.status == 69)
    #expect(
      inAWorktree.line.contains("as it is run in a worktree of the mirror "), "\(inAWorktree)")
    #expect(
      inAWorktree.line.contains(
        "which has no origin/… for origin's branch: run it in a clone of the mirror whose origin is set to its "
          + "address on GitHub (git clone --shared --no-checkout "), "\(inAWorktree)")
    #expect(
      inAWorktree.line.contains(
        " <folder>, then git -C <folder> remote set-url origin git@github.com:owner/tool.git), or in the mirror "
          + "itself ("), "\(inAWorktree)")

    let notAMirror = ended(["--text", "\(texts)/clean.md"], in: bare)
    #expect(notAMirror.status == 1)
    #expect(
      notAMirror.line.contains(
        "is a bare repository but no mirror of origin, and origin's branch is not fetched into it, so what origin "
          + "holds is not known: fetch it there (git config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*', "
          + "then git fetch origin), or run one-gate private-names inside the checkout of the repository the text "
          + "goes to, or a mirror of it (git clone --mirror)"), "\(notAMirror)")
    // a bare repository that pushes its own branches is read once origin's branch is fetched into origin/…
    try git(["update-ref", "refs/remotes/origin/main", "main"], in: bare)
    let ofABare = ended(["--text", "\(texts)/named.md"], in: bare)
    #expect(ofABare.status == 65, "\(ofABare)")
    let cleanOfABare = ended(["--text", "\(texts)/clean.md"], in: bare)
    #expect(cleanOfABare.status == 0, "\(cleanOfABare)")
    #expect(
      cleanOfABare.line.contains("GitHub gave, but for reed, taken as words"), "\(cleanOfABare)")
    #expect(
      [
        named, clean, message, ofAClone, messageOfAClone, inTheSnapshot, cleanInTheSnapshot,
        inAWorktree, notAMirror, ofABare, cleanOfABare,
      ].flatMap(\.wrong) == [],
      "each ending is one line, with its time")
  }
}

/// A name another name extends across a dot (kite, kite.js) is still found as a word of origin's tree where the
/// longer one runs on into a longer word: a single alternation with git grep -w took the longer at kite.json, found
/// it no word, and left the line.
@Test func aNameAnotherExtendsIsFoundInOriginsTree() throws {
  try inRepository(["README.md": "Reads kite.json at start.\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let found = try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite", "kite.js"])
    #expect(found?.ordinary == ["kite"])
  }
}

/// What stands by chance in a binary file of origin's is no word of the repository's own, whatever the clone, the user's
/// settings or the files checked out say of the file, so the name is looked for; and what origin's own .gitattributes calls
/// text is read, a link of that name being none.
@Test func aNameInABinaryFileOfOriginsIsStillLookedFor() throws {
  try inRepository([
    ".gitattributes": "forced.dat diff\nhidden.txt -diff\n", "held.dat": "\u{0}\nof kite\n",
    "forced.dat": "\u{0}\nof lens\n", "hidden.txt": "of pond\n", "said.txt": "of reed\n",
  ]) { folder in
    try write(["in/a.txt": "of moss\n"], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/in/.gitattributes", withDestinationPath: "* -diff")
    try commit("A link", in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let names: Set = ["kite", "lens", "pond", "reed", "moss"]
    func ordinary() throws -> [String]? {
      try keysAndPrivateNamesUnpublished(repository: folder, names: names)?.ordinary
    }
    #expect(try ordinary() == ["lens", "moss", "reed"])
    let overruling = "*.dat diff\nhidden.txt diff\nsaid.txt -diff\n"
    try write([".git/info/attributes": overruling, ".git/of-the-user": "* diff\n"], in: folder)
    #expect(try ordinary() == ["lens", "moss", "reed"], "the clone's")
    try write([".git/info/attributes": "", ".gitattributes": overruling], in: folder)
    try git(["config", "core.attributesFile", "\(folder)/.git/of-the-user"], in: folder)
    #expect(try ordinary() == ["lens", "moss", "reed"], "the user's and the checkout's")
  }
}

/// A partial clone's git asks origin for each file of its branch before the search, a binary one and a link too, as one that
/// is not there refuses the search.
@Test func theWordsOfAPartialClonesOriginAreRead() throws {
  try inRepository(["README.md": "a tool\n"]) { origin in
    try git(["checkout", "--quiet", "-b", "other"], in: origin)
    try write(["other.txt": "of kite\n", "a.bin": "\u{0}\nof lens\n"], in: origin)
    try FileManager.default.createSymbolicLink(
      atPath: "\(origin)/link", withDestinationPath: "other.txt")
    try commit("Other", in: origin)
    try git(["checkout", "--quiet", "main"], in: origin)
    try git(["config", "uploadpack.allowFilter", "true"], in: origin)
    try git(["config", "uploadpack.allowAnySHA1InWant", "true"], in: origin)
    let clone = "\(origin)/../clone"
    try git(["clone", "--quiet", "--filter=blob:none", "file://\(origin)", clone], in: origin)
    // checked out are none of the files of origin's branch
    try git(["update-ref", "refs/remotes/origin/main", "origin/other"], in: clone)
    let found = try keysAndPrivateNamesUnpublished(repository: clone, names: ["kite", "lens"])
    #expect(found?.ordinary == ["kite"])
  }
}

/// An added line that begins with `++` is a line of the file, not a file's header: a patch shows it as `+++…`, and it
/// is read for the names, with its file and its number, as are the lines after it.
@Test func anAddedLineThatBeginsWithPlusesIsReadAsALine() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["a.md": "one\n++ kite\nof pond\n"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["README.md": "a tool\n++ reed\n"], in: folder)
    let found = try keysAndPrivateNamesUnpublished(
      repository: folder, names: ["kite", "pond", "reed"])
    #expect(
      found?.found == [
        "commit \(tip), a.md:2: kite", "commit \(tip), a.md:3: pond",
        "README.md:2, not committed: reed",
      ])
  }
}

/// The path of a file added with no line, empty or not text, is read as any added file's: git's patch gives it no
/// `+++` header.
@Test func thePathOfAnAddedFileOfNoLineIsRead() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["kite.md": "", "docs/pond.png": "\u{0}\u{1}"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["reed.md": ""], in: folder)
    try git(["add", "reed.md"], in: folder)
    let found = try keysAndPrivateNamesUnpublished(
      repository: folder, names: ["kite", "pond", "reed"])
    #expect(
      found?.found == [
        "commit \(tip), docs/pond.png, its path: pond", "commit \(tip), kite.md, its path: kite",
        "reed.md, not committed, its path: reed",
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
    try write(["a.txt": "one\r\nof kite\r\n", "b.txt": "one\nof pond\n"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["a.txt": "of reed\r\nof kite\r\n"], in: folder)
    let found = try keysAndPrivateNamesUnpublished(
      repository: folder, names: ["kite", "pond", "reed"])
    #expect(
      found?.found == [
        "commit \(tip), a.txt:2: kite", "commit \(tip), b.txt:2: pond",
        "a.txt:1, not committed: reed",
      ])
  }
}

/// An added line that begins with a mark joined to the character before it is read as any other.
@Test func anAddedLineThatBeginsWithAJoiningMarkIsRead() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["README.md": "a tool\n\u{301}kite\nof pond\n"], in: folder)
    let found = try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite", "pond"])
    #expect(
      found?.found == ["README.md:2, not committed: kite", "README.md:3, not committed: pond"])
  }
}

/// gitJudgesWhatIsText, one rule in each state: a file is walked from untracked to staged to committed, and in each
/// a binary file's lines are not read (a zero in its first 8000 bytes, or `binary` in `.gitattributes`) while its path
/// is, and a file `.gitattributes` calls `diff` is read whatever its bytes; a binary file origin holds and a change
/// edits is read on neither side, so a name in it is not refused.
@Test func aBinaryFileIsReadForItsPathAloneInEachState() throws {
  try inRepository([
    "README.md": "a tool\n", ".gitattributes": "*.dat binary\n*.txt diff\n",
    "held.bin": "\u{0}\nof pond\n",
  ]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(
      [
        "lens/n.bin": "\u{0}of kite\n", "t.dat": "of pond\n", "forced.txt": "\u{0}of reed\n",
        "held.bin": "\u{0}\nof pond\nof pond again\n",
      ], in: folder)
    let names: Set = ["kite", "pond", "reed", "lens"]
    let notCommitted = [
      "lens/n.bin, not committed, its path: lens", "forced.txt:1, not committed: reed",
    ]
    #expect(
      try keysAndPrivateNamesUnpublished(repository: folder, names: names)?.found == notCommitted)
    try git(["add", "--all"], in: folder)
    #expect(
      try keysAndPrivateNamesUnpublished(repository: folder, names: names)?.found == notCommitted)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    #expect(
      try keysAndPrivateNamesUnpublished(repository: folder, names: names)?.found == [
        "commit \(tip), lens/n.bin, its path: lens", "commit \(tip), forced.txt:1: reed",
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
    let utf16 = try #require("of pond\n".data(using: .utf16LittleEndian))
    try utf16.write(to: URL(fileURLWithPath: "\(folder)/f.u16"))
    try utf16.write(to: URL(fileURLWithPath: "\(folder)/g.u16"))
    try git(["add", "f.u16"], in: folder)
    try (utf16 + #require("of lens\n".data(using: .utf16LittleEndian))).write(
      to: URL(fileURLWithPath: "\(folder)/f.u16"))
    let found = try keysAndPrivateNamesUnpublished(repository: folder, names: ["pond", "lens"])
    #expect(
      found?.found == [
        "f.u16:1, not committed: pond", "f.u16:2, not committed: lens",
        "g.u16:1, not committed: pond",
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
        ["sh", "-c", "printf 'of kite\\n' > \"$(printf 'n\\377ame.md')\""], in: folder,
        output: .ofThisProcess, errors: .ofThisProcess)
      let found = try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite"])
      #expect(found?.found == ["n\u{FFFD}ame.md:1, not committed: kite"])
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
    try write(["a.md": "zero\none\ntwo\nof kite\n", "pond/e.md": ""], in: folder)
    try commit("Merged", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    let found = try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite", "pond"])
    #expect(
      found?.found == ["commit \(tip), pond/e.md, its path: pond", "commit \(tip), a.md:4: kite"])
  }
}

/// A merge of a branch origin holds publishes nothing of that branch's: its lines and files are not read again in the
/// merge, as they would be in what the merge adds to its first parent.
@Test func aMergeOfABranchOriginHoldsIsNotReadForThatBranchsLines() throws {
  try inRepository(["a.md": "one\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "other"], in: folder)
    try write(["a.md": "one\nof kite\n", "reed/b.md": "x\n"], in: folder)
    try commit("Other", in: folder)
    try git(["update-ref", "refs/remotes/origin/other", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["a.md": "zero\none\n"], in: folder)
    try commit("Main", in: folder)
    try git(["merge", "--quiet", "--no-ff", "--no-edit", "other"], in: folder)
    let found = try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite", "reed"])
    #expect(found?.found == [])
  }
}

/// A merge of three parents or more (an octopus) is read for what it adds to every parent, each line with its own
/// place, and each parent's lines once, in that parent's own commit.
@Test func anOctopusMergeIsReadForWhatItAddsToEveryParent() throws {
  try inRepository(["a.md": "one\ntwo\nthree\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "first"], in: folder)
    try write(["a.md": "one kite\ntwo\nthree\n"], in: folder)
    try commit("First", in: folder)
    let first = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["checkout", "--quiet", "main"], in: folder)
    try git(["checkout", "--quiet", "-b", "second"], in: folder)
    try write(["a.md": "one\ntwo\nthree\nof pond\n"], in: folder)
    try commit("Second", in: folder)
    let second = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["checkout", "--quiet", "main"], in: folder)
    try git(["merge", "--quiet", "--no-commit", "first", "second"], in: folder)
    try write(["a.md": "one kite\ntwo\nof lens\nthree\nof pond\n"], in: folder)
    try commit("Merged", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    let found = try keysAndPrivateNamesUnpublished(
      repository: folder, names: ["kite", "pond", "lens"])
    #expect(
      Set(found?.found ?? []) == [
        "commit \(first), a.md:1: kite", "commit \(second), a.md:4: pond",
        "commit \(tip), a.md:3: lens",
      ])
    #expect(found?.found.count == 3)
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

/// The text a name is taken out of is published as it is given back, so nothing else of it changes and no name is left,
/// one that came together of the words given and what stood beside a name among them.
@Test(
  arguments: [
    ("as kite's report\r\nsays: KITE\r\n", "as X's report\r\nsays: X\r\n", ["kite": 2]),
    ("e\u{301} --kite-- 說 kite.", "e\u{301} --X-- 說 X.", ["kite": 2]),
    ("kite.js and kite.json", "X and X.json", ["kite.js": 1, "kite": 1]),
    ("kite.github.io", "(X)(X).io", ["kite": 1, ".github": 1]),
    // the most of them, each made by the one before
    (
      "kite" + String(repeating: ".github", count: 9), String(repeating: "(X)", count: 10),
      ["kite": 1, ".github": 9]
    ),
    // the sign of kelvin, which is a k in small letters and takes three bytes for its one
    ("\u{212A}ITE.js", "X", ["kite.js": 1]),
    (String(repeating: "kite", count: 1000), String(repeating: "kite", count: 1000), [:]),
    ("kiteboard\n", "kiteboard\n", [:]),
    ("", "", [:]),
  ] as [(String, String, [String: Int])])
func eachPlaceOfANameIsWrittenAsTheWordsGiven(text: String, written: String, counts: [String: Int])
  throws
{
  let names: Set = ["kite", "kite.js", ".github"]
  let words = written.contains("(") ? "(X)" : "X"
  let result = try replacingPrivateNames(in: text, among: names, by: words)
  #expect(Array(result.text.utf8) == Array(written.utf8), "\(result.text)")
  #expect(result.counts == counts)
  #expect(privateNamesIn(result.text, among: names) == [])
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

@Test func wordsThatHoldANameOrMakeOneEachTimeAreRefused() throws {
  let holds = #expect(throws: Refused.self) {
    try replacingPrivateNames(in: "a kite", among: ["kite"], by: "not Kite")
  }
  #expect(holds?.description.contains("hold kite, a private repository's name") == true)
  let makes = #expect(throws: Refused.self) {
    try replacingPrivateNames(in: "kite.kite", among: ["kite", "a.a", "b.b", "b.a"], by: "a.b")
  }
  #expect(
    makes?.description.contains(
      "still holds a.a, a private repository's name, as the words given to --replaced-by, a.b, make one"
    ) == true,
    "\(String(describing: makes))")
}

/// A program reads both outputs: the text stands alone on one, so nothing is printed there of a text not judged.
@Test func aTextIsPrintedWithItsNamesReplacedAndTheirCountBesideIt() throws {
  try inRepository(["README.md": "a tool, with reed\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try write(["../report.md": "kite and reed: Kite.\n"], in: folder)
    var wrong: [String] = []
    func replaced(
      _ words: String...,
      listed: @escaping () throws -> [PrivateRepository] = { ["owner/kite", "owner/reed"] }
    ) -> (status: Int32, printed: [String], line: String) {
      var printed: [String] = []
      let result = ended(
        ["--text"] + words, in: folder, listed: listed, print: { printed.append($0) })
      // of one that printed the text the line is JSON, which a program reads
      if printed.isEmpty { wrong += result.wrong }
      return (result.status, printed, result.line)
    }
    let unfetched = replaced("../report.md", "--replaced-by", "(a repository)")
    #expect(unfetched.status == 69)
    #expect(unfetched.printed == [])
    #expect(
      unfetched.line.contains("in ../report.md (21 bytes), as origin's branch is not fetched"))
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let done = replaced("../report.md", "--replaced-by", "(a repository)")
    #expect(done.status == 0)
    #expect(done.printed == ["(a repository) and reed: (a repository).\n"])
    let told = try JSONSerialization.jsonObject(with: Data(done.line.utf8)) as? [String: Any]
    #expect(told?["replaced"] as? Int == 2)
    #expect(told?["names"] as? [String: Int] == ["kite": 2])
    #expect(told?["file"] as? String == "../report.md")
    #expect(told?["bytes"] as? Int == 21)
    #expect(told?["seconds"] as? Int != nil)
    let looked =
      "the names of the 2 private repositories GitHub gave were looked for, but for reed, taken as words"
    #expect((told?["said"] as? String)?.contains(looked) == true, "\(done.line)")
    let own = replaced("../report.md", "--replaced-by", "X") { ["owner/tool", "owner/kite"] }
    #expect(own.status == 0)
    #expect(own.printed == ["kite and reed: Kite.\n"])
    try Data([0x6b, 0xff, 0x0a]).write(to: URL(fileURLWithPath: "\(folder)/../bytes.md"))
    let bytes = replaced("../bytes.md", "--replaced-by", "X")
    #expect(bytes.line.contains("no UTF-8, the first after 1 bytes"), "\(bytes.line)")
    // of a repository off GitHub it is not known whether a name may stand there
    try git(["remote", "set-url", "origin", "/srv/tool.git"], in: folder)
    let refused = [
      bytes, replaced("../report.md", "--replaced-by", "X"),
      replaced("../report.md", "--replaced-by", ""),
      replaced("../report.md", "--replaced-by"),
    ]
    #expect(refused.map(\.status) == [1, 1, 1, 1])
    #expect(refused.flatMap(\.printed) == [])
    #expect(wrong == [], "each ending is one line, of the program's name, with how long it took")
  }
}
