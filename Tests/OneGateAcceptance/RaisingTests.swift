import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What the library's session needs is all in the one file: who raised it, at which commit, and its words.
@Test func aPointIsRaisedAsAnOpenFindingOfTheLibrary() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "An empty frame hangs")
    #expect(id.wholeMatch(of: /heron\/feedback-kite-\d{8}T\d{6}Z/) != nil, "\(id)")
    let file = try kite.written(id)
    let head = try gitAnswer(["rev-parse", "HEAD"], in: kite.checkout)
    for line in [
      "state: open", "kind: feedback", "repository: heron", "raised-by: kite at \(head)",
      "# An empty frame hangs", "Version: 0.29.0", "for ever.",
      "Worked around: Sources/Wire.swift:3",
    ] { #expect(file.contains("\n\(line)\n"), "\(line): \(file)") }
    #expect(file.contains("one-gate review close \(id) mended <commit>"), "\(file)")
    #expect(file.contains("names no project that raised it"), "\(file)")
  }
}

/// A point that somebody waits for is not lost behind forty of the reviews, nor hidden for the paths it names, which are
/// another repository's, though this one has files of that name that are not reviewed.
@Test func aPointOfAUserIsListedFirstAndNewestNeverCutsItOff() throws {
  let gate = describedGate(notReviewing: [(path: "Sources/", why: "it stands still")])
  let reviews = Dictionary(
    uniqueKeysWithValues: (1...3).map {
      ("heron/range-a-fake-\($0).md", findingOfAReview("Of a review \($0)"))
    })
  try withAReviewedRepository(filesOfARaiser, findings: reviews) { kite in
    let heron = try kite.repository(
      "heron", filesOfARaiser.merging(["one-gate.json": gate]) { $1 })
    let id = try kite.raised(
      "heron", "An empty frame hangs", text: raisedText(["Worked around": "nowhere"]))
    let all = try heron.review("findings").text
    #expect(
      all.contains(
        "one-gate review: 3 open findings and 1 point of its users, of heron, all shown here, in "),
      "\(all)")
    let first = all.split(separator: "\n").first { $0.hasPrefix("- ") }
    #expect(first?.hasPrefix("- \(id) (feedback of kite, raised ") == true, "\(all)")
    let (end, newest) = try heron.review("findings", "--newest", "1")
    #expect(end == .exited(0), "\(newest)")
    let lines = newest.split(separator: "\n").filter { $0.hasPrefix("- ") }
    #expect(lines.count == 2, "\(newest)")
    #expect(lines.first?.hasPrefix("- \(id) ") == true, "\(newest)")
    #expect(
      newest.contains("Not shown: 2 more open findings. one-gate review findings lists all 4."),
      "\(newest)")
  }
}

/// Each refusal names its fix, all of a text at once, and nothing is written.
@Test func aTextThatLacksAPartIsRefusedWithEachPartToWrite() throws {
  try besideALibrary { kite in
    let lacking = raisedText().split(separator: "\n", omittingEmptySubsequences: false)
      .filter { !$0.hasPrefix("Version:") && !$0.hasPrefix("Wanted:") }.joined(separator: "\n")
    let (end, text) = try kite.raise("heron", "It hangs", text: lacking)
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains("no line that begins with Version: — write Version: <"), "\(text)")
    #expect(text.contains("no line that begins with Wanted: — write Wanted: <"), "\(text)")
    #expect(!text.contains("begins with Where:"), "\(text)")
    for (words, said) in [
      (["Did": ""], "nothing stands after Did: — write Did: <"),
      (
        ["Where": "in the reader"],
        "Where: in the reader is no <file>:<line>: write Where: <file>:<line>"
      ),
      (["Where": "Sources/Wire.swift"], "Sources/Wire.swift is no <file>:<line>"),
      (
        ["Where": "Sources/Gone.swift:1"],
        "HEAD holds no file Sources/Gone.swift: give its path from the root"
      ),
      (
        ["Where": "Sources/Wire.swift:4"],
        "Sources/Wire.swift has 3 lines at HEAD: give one of them"
      ),
      (["Worked around": "Sources:1"], "HEAD holds no file Sources"),
    ] {
      let refused = try kite.raise("heron", "It hangs", text: raisedText(words))
      #expect(refused.end == .exited(1), "\(refused.text)")
      #expect(refused.text.contains(said), "\(said): \(refused.text)")
    }
    let first = try kite.raise("heron", "It hangs", text: "Good day\n" + raisedText())
    #expect(first.text.contains("words of no part, before Version:"), "\(first.text)")
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

/// Nobody else finds a line that stands in this checkout alone.
@Test func aPlaceThatIsChangedAndNotCommittedIsRefused() throws {
  try besideALibrary { kite in
    try write(
      ["Sources/Wire.swift": "one\nchanged\nthree\n", "new.txt": "new\n"], in: kite.checkout)
    let changed = try kite.raise("heron", "It hangs")
    #expect(changed.end == .exited(1), "\(changed.text)")
    #expect(
      changed.text.contains(
        "is changed and not committed, so nobody else finds the line: commit the change"),
      "\(changed.text)")
    let new = try kite.raise(
      "heron", "It hangs", text: raisedText(["Where": "new.txt:1", "Worked around": "nowhere"]))
    #expect(new.text.contains("HEAD holds no file new.txt"), "\(new.text)")
    #expect(new.text.contains("commit it first where it is new"), "\(new.text)")
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

/// A line of a part may begin as another part does, and a path may hold a blank.
@Test func aPartHoldsLinesThatBeginAsAnEarlierOneAndSeveralPlacesStandBesideEachOther() throws {
  try besideALibrary { kite in
    let id = try kite.raised(
      "heron", "It hangs",
      text: raisedText([
        "Did": "Printed:\nVersion: 3\nWhere: nowhere", "Where": "a b.txt:1, Sources/Wire.swift:1",
      ]))
    let file = try kite.written(id)
    #expect(file.contains("\nraised-where: kite a b.txt:1, Sources/Wire.swift:1\n"), "\(file)")
    #expect(file.contains("\nVersion: 3\nWhere: nowhere\nCame: "), "\(file)")
  }
}

/// The findings are pushed: a key is taken out by who wrote it, and what is said of it holds none of it.
@Test func aKeyInTheTitleOrInTheTextIsRefused() throws {
  try besideALibrary { kite in
    let title = try kite.raise("heron", "It hangs with \(madeUpToken)")
    #expect(title.end == .exited(1), "\(title.text)")
    #expect(title.text.contains("nothing raised: the title holds a GitHub token"), "\(title.text)")
    let text = try kite.raise(
      "heron", "It hangs", text: raisedText(["Did": "Called it with \(madeUpToken)."]))
    #expect(text.end == .exited(1), "\(text.text)")
    #expect(text.text.contains("line 3 of the text holds a GitHub token"), "\(text.text)")
    #expect(text.text.contains("write in its place what it is a key of"), "\(text.text)")
    #expect(!showsAnyOfTheToken(title.text + text.text))
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

@Test func theLibraryTheTitleAndTheLengthAreRefusedWithTheFix() throws {
  try besideALibrary { kite in
    func refused(_ words: String..., text: String = raisedText(), saying said: String) throws {
      let (end, log) =
        words.count == 2
        ? try kite.raise(words[0], words[1], text: text)
        : try kite.raise(words[0], words[1], words[2], words[3], text: text)
      #expect(end == .exited(1), "\(log)")
      #expect(log.contains(said), "\(said): \(log)")
    }
    try refused(
      "osprey", "It hangs", saying: "know no repository osprey, but heron: give one of these, or")
    try refused("osprey", "It hangs", saying: "add --new-repository <the address of its origin>")
    try refused(
      "kite", "It hangs", saying: "kite is this checkout's own repository: mend the fault here")
    try refused("heron", " ", saying: "the title is empty: say the fault in one line")
    try refused(
      "heron", "It hangs", text: raisedText(["Came": String(repeating: "a", count: 256_000)]),
      saying: "longer than 256000 bytes: leave out")
    try refused("heron", "It hangs", "--same", "x", saying: "takes no --same")
    try refused(
      "osprey", "It hangs", "--new-repository", "\(kite.folder)/osprey.git",
      saying: "give the address that git clone takes")
    try refused(
      "osprey", "It hangs", "--new-repository", "\(kite.folder)/kite.git",
      saying: "filed by the last part of it, which is not osprey")
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

/// The words of the command, each of them wrong in one way, before anything else is looked at.
@Test(
  arguments: [
    (["heron"], "a library and a title are wanted: write one-gate review raise <library> "),
    (["--again", "It hangs"], "a library and a title are wanted: write one-gate review raise "),
    (
      ["owner/heron", "It hangs"],
      "owner/heron is no repository's name, which is the last part of its origin's address, without .git: write "
    ),
    (["heron", "--after"], "the title is no line of words: say the fault in one line: write "),
    (["heron", "It\nhangs"], "the title is no line of words: say the fault in one line: write "),
    (["heron", "It hangs", "--after"], "--after takes an id: write "),
    (["heron", "It hangs", "--same-as", ""], "--same-as takes an id: write "),
    (["heron", "It hangs", "--again", "--after", "heron/a-1"], "--again takes an id: write "),
    (
      ["osprey", "It hangs", "--new-repository"],
      "--new-repository takes the address of the library's origin: write "
    ),
    (
      ["heron", "It hangs", "--same-as", "osprey/feedback-kite-1"],
      "osprey/feedback-kite-1 is a finding of osprey, and the point is for heron: give one of heron"
    ),
    (
      ["heron", "It hangs", "--same-as", "heron/a-1", "--after", "heron/a-2"],
      "--after, --same-as and --again say how one point is raised, so one of them is given, once: write "
    ),
    (
      ["heron", "It hangs", "--again", "heron/a-1", "--again", "heron/a-1"],
      "--after, --same-as and --again say how one point is raised, so one of them is given, once: write "
    ),
  ] as [([String], String)])
func wordsThatRaiseNoPointAreRefusedWithTheFix(words: [String], said: String) throws {
  try besideALibrary { kite in
    let (end, text) = try kite.raise(by: words, given: Data(raisedText().utf8))
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains("nothing raised: \(said)"), "\(text)")
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

/// All its parts are there, so it is not said to lack the one that stands too early.
@Test func aTextWhosePartsStandInAnotherOrderIsRefusedWithTheOrder() throws {
  try besideALibrary { kite in
    let lines = raisedText().split(separator: "\n", omittingEmptySubsequences: false)
    let text = ([lines[1], lines[0]] + lines[2...]).joined(separator: "\n")
    try #require(text.hasPrefix("Where: "), "\(text)")
    try #require(text.contains("\nVersion: "), "\(text)")
    let (end, said) = try kite.raise("heron", "It hangs", text: text)
    #expect(end == .exited(1), "\(said)")
    #expect(
      said.contains(
        "the line Where: stands before one that it is to follow: the order is Version, Where, Did, Came, Wanted, Worked around"
      ), "\(said)")
    #expect(!said.contains("the text has no line that begins with"), "\(said)")
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

@Test func aTextThatIsNoUTF8IsRefused() throws {
  try besideALibrary { kite in
    let latin1 = Data(raisedText(["Did": "Read a caf"]).utf8) + [0xE9, 0x0A]
    let (end, said) = try kite.raise(by: ["heron", "It hangs"], given: latin1)
    #expect(end == .exited(1), "\(said)")
    #expect(
      said.contains("nothing raised: the text is no UTF-8: write it anew in UTF-8"), "\(said)")
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

/// The places are looked up at HEAD, which such a checkout has none of.
@Test func aCheckoutWithNoCommitRaisesNothing() throws {
  try besideALibrary { kite in
    let checkout = "\(kite.folder)/osprey"
    try write(filesOfARaiser, in: checkout)
    try git(["init", "--quiet", "--initial-branch=main"], in: checkout)
    try git(["remote", "add", "origin", "\(kite.folder)/osprey.git"], in: checkout)
    let osprey = ReviewedRepository(
      checkout: checkout, home: kite.home, environment: kite.environment)
    let (end, said) = try osprey.raise("heron", "It hangs")
    #expect(end == .exited(1), "\(said)")
    #expect(
      said.contains("osprey has no commit yet, by which the places are found: commit first"),
      "\(said)")
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

/// Its library is done with it, so nobody would read what is added there.
@Test func noRaiserIsAddedToAPointThatIsClosed() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let (closed, log) = try kite.repository("heron").review("close", id, "no-fault", "It is read")
    try #require(closed == .exited(0), "\(log)")
    let before = try kite.written(id)
    let (end, said) = try kite.repository("osprey").raise("heron", "It hangs", "--same-as", id)
    #expect(end == .exited(1), "\(said)")
    #expect(said.contains("nothing raised: \(id) was closed as no-fault at 2"), "\(said)")
    #expect(
      said.contains(": raise it as a point of its own, without --same-as"), "\(said)")
    #expect(try kite.written(id) == before)
  }
}

/// The first point of a repository that no review has reached: its origin is asked, by its address.
@Test func aRepositoryThatTheFindingsDoNotKnowIsRaisedOfByItsAddress() throws {
  try besideALibrary { kite in
    let osprey = try kite.repository("osprey")
    let id = try kite.raised(
      "osprey", "It hangs", "--new-repository", "\(kite.folder)/osprey.git")
    #expect(id.hasPrefix("osprey/feedback-kite-"))
    #expect(try osprey.review("findings").text.contains("- \(id) (feedback of kite, "))
  }
}

/// The open points are shown before another is written, with the commands that go on: a raiser more of one of them, or a new one,
/// which is refused where one came that was not shown.
@Test func aSecondPointIsWrittenOnlyOnceTheOpenOnesWereSeen() throws {
  try besideALibrary { kite in
    let first = try kite.raised("heron", "It hangs")
    let osprey = try kite.repository("osprey")
    let shown = try osprey.raise("heron", "It's slow")
    #expect(shown.end == .exited(1), "\(shown.text)")
    for said in [
      "nothing raised yet: users of heron raised 1 point that is open",
      "- \(first) (feedback of kite, ",
      "): It hangs", "Where, in kite: Sources/Wire.swift:2", "heron has 1 open finding of reviews",
      "one-gate review raise heron 'It'\\''s slow' --same-as <its id> < <the text>",
      "one-gate review raise heron 'It'\\''s slow' --after \(first) < <the text>",
    ] { #expect(shown.text.contains(said), "\(said): \(shown.text)") }
    #expect(!shown.text.contains("Of a review"), "\(shown.text)")
    let second = try osprey.raised("heron", "It's slow", "--after", first)
    // whoever saw the first alone is shown the second alone
    let overtaken = try kite.raise("heron", "It leaks", "--after", first)
    #expect(overtaken.end == .exited(1), "\(overtaken.text)")
    #expect(
      overtaken.text.contains("1 point more since \(first) that is open"), "\(overtaken.text)")
    #expect(overtaken.text.contains("- \(second) (feedback of osprey, "), "\(overtaken.text)")
    #expect(!overtaken.text.contains("- \(first) "), "\(overtaken.text)")
    #expect(overtaken.text.contains("--after \(second) <"), "\(overtaken.text)")
    #expect(try kite.ids(of: "heron", "feedback").count == 2)
    _ = try kite.raised("heron", "It leaks", "--after", second)
    let unknown = try kite.raise("heron", "It leaks", "--after", "heron/range-a-fake-1")
    #expect(
      unknown.text.contains("run the command without --after, which shows them"), "\(unknown.text)")
  }
}

@Test func anotherRaiserIsAddedToAPointWithItsOwnText() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let osprey = try kite.repository("osprey")
    let its = raisedText([
      "Did": "Read none.\n\n## How to handle it\n\nWell.", "Worked around": "nowhere",
    ])
    #expect(try osprey.raised("heron", "A read hangs", "--same-as", id, text: its) == id)
    let file = try kite.written(id)
    #expect(file.contains("\nraised-by: kite at "), "\(file)")
    #expect(file.contains("\nraised-by: osprey at "), "\(file)")
    #expect(file.contains("\nworked-around: osprey nowhere\n"), "\(file)")
    #expect(file.contains("\n## What osprey says\n"), "\(file)")
    #expect(file.contains(", as \"A read hangs\":"), "\(file)")
    // a third one's words stand before how to handle it too, whatever the second one's hold
    let teal = try kite.repository("teal")
    _ = try teal.raised("heron", "It hangs", "--same-as", id)
    let sections = try kite.written(id).split(separator: "\n").filter { $0.hasPrefix("## ") }
    #expect(
      sections == [
        "## What kite says", "## What osprey says", "## How to handle it", "## What teal says",
        "## How to handle it",
      ])
    let list = try kite.repository("heron").review("findings").text
    #expect(list.contains("(feedback of kite and osprey and teal, raised "), "\(list)")
    let again = try osprey.raise("heron", "It hangs", "--same-as", id)
    #expect(again.end == .exited(1), "\(again.text)")
    #expect(
      again.text.contains("osprey is a raiser of \(id) already: where there is more to say"),
      "\(again.text)")
    let ofAReview = try osprey.raise("heron", "It hangs", "--same-as", "heron/range-a-fake-1")
    #expect(
      ofAReview.text.contains("is no point that a user of the repository raised"),
      "\(ofAReview.text)")
  }
}

/// Another machine's push came first. A point beside its other change is written over that; where it raised one too, which nobody
/// was shown here, that one is shown and none is written.
@Test(arguments: [false, true])
func aPointThatAnotherPushCameBeforeIsWorkedOutAnew(theOtherIsAPoint: Bool) throws {
  try besideALibrary { kite in
    let point = findingOfAReview("It waits").replacing(
      "kind: range", with: "kind: feedback\nraised-by: osprey at 1234567")
    try write(["point.md": point], in: kite.home)
    let other =
      theOtherIsAPoint
      ? "cp \"\(kite.home)/point.md\" heron/feedback-osprey-1.md" : "echo x >another.txt"
    try kite.others(before: .findings, [kite.anotherClone(other, as: "another")])
    let (end, text) = try kite.raise("heron", "It hangs")
    #expect(text.contains("came first, so what is written there is worked out anew"), "\(text)")
    let ids = try kite.ids(of: "heron", "feedback")
    if theOtherIsAPoint {
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("- heron/feedback-osprey-1 (feedback of osprey, "), "\(text)")
      #expect(ids == ["heron/feedback-osprey-1"])
    } else {
      #expect(end == .exited(0), "\(text)")
      #expect(ids.count == 1)
      #expect(try kite.ofTheFindings("show", "main:another.txt") == "x")
      #expect(try kite.pushes(of: .findings) == 2)
    }
  }
}

/// Another machine's push came before a raiser was added to a point: this one is added to the point as it then stands, beside one
/// that came meanwhile, and not where the point was closed.
@Test(arguments: [false, true])
func aRaiserIsAddedToThePointAsAnotherPushLeftIt(theOtherClosedIt: Bool) throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let osprey = try kite.repository("osprey")
    let before = try kite.written(id)
    let (field, more) =
      theOtherClosedIt
      ? ("state: open", "state: closed\noutcome: no-fault\nclosed: 2026-12-21T10:00:00+0800")
      : (
        "repository: heron",
        "repository: heron\nraised-by: teal at 1234567\nraised-where: teal a.txt:1\nworked-around: teal nowhere"
      )
    let changed = before.replacing(field, with: more, maxReplacements: 1)
    try #require(changed != before, "\(before)")
    try write(["changed.md": changed + "\n"], in: kite.home)
    try osprey.others(
      before: .findings,
      [osprey.anotherClone("cp \"\(kite.home)/changed.md\" \(id).md", as: "another")])
    let (end, text) = try osprey.raise("heron", "A read hangs", "--same-as", id)
    #expect(text.contains("came first, so what is written there is worked out anew"), "\(text)")
    let file = try kite.written(id)
    if theOtherClosedIt {
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains(
          "\(id) was closed as no-fault at 2026-12-21T10:00:00+0800: raise it as a point"),
        "\(text)")
      #expect(file == changed)
      #expect(try osprey.pushes(of: .findings) == 1)
    } else {
      #expect(end == .exited(0), "\(text)")
      for raiser in ["kite at ", "teal at 1234567\n", "osprey at "] {
        #expect(file.contains("\nraised-by: \(raiser)"), "\(raiser): \(file)")
      }
      #expect(try osprey.pushes(of: .findings) == 2)
    }
  }
}

/// Whoever saw every open point is shown the one that another machine pushed meanwhile, and nothing is written.
@Test func aNewPointAfterTheLastOneSeenIsNotWrittenWhereANewerOneCameMeanwhile() throws {
  try besideALibrary { kite in
    let first = try kite.raised("heron", "It hangs")
    let newer = findingOfAReview("It waits").replacing(
      "kind: range", with: "kind: feedback\nraised-by: teal at 1234567")
    try write(["newer.md": newer], in: kite.home)
    try kite.others(
      before: .findings,
      [
        kite.anotherClone(
          "cp \"\(kite.home)/newer.md\" heron/feedback-teal-1.md", as: "another")
      ])
    let (end, text) = try kite.raise("heron", "It leaks", "--after", first)
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains("came first, so what is written there is worked out anew"), "\(text)")
    #expect(text.contains("1 point more since \(first) that is open"), "\(text)")
    #expect(text.contains("- heron/feedback-teal-1 (feedback of teal, "), "\(text)")
    #expect(text.contains("--after heron/feedback-teal-1 <"), "\(text)")
    #expect(try kite.ids(of: "heron", "feedback") == [first, "heron/feedback-teal-1"])
    #expect(try kite.pushes(of: .findings) == 1)
  }
}

/// What the refusal prints of an address and of git's words holds no password.
@Test(arguments: [
  "https://user@corp.example:word-of-mine@127.0.0.1:1/owner/osprey.git",
  "HTTPS://user:word-of-mine@127.0.0.1:1/owner/osprey.git",
  "ssh://user:word-of-mine@127.0.0.1:1/owner/osprey.git",
])
func aRefusedAddressIsSaidWithNoPassword(address: String) throws {
  try besideALibrary { kite in
    // stands for ssh, and says what it was given, as ssh does
    try write(["bin/says": "#!/bin/sh\necho \"$@\" >&2\nexit 1\n"], in: kite.home)
    try makeExecutable("\(kite.home)/bin/says")
    let asking = ReviewedRepository(
      checkout: kite.checkout, home: kite.home,
      environment: kite.environment.merging(["GIT_SSH_COMMAND": "\(kite.home)/bin/says"]) { $1 })
    for name in ["osprey", "teal"] {
      let (end, text) = try asking.raise(name, "It hangs", "--new-repository", address)
      #expect(end == .exited(1), "\(text)")
      #expect(!text.contains("word-of-mine"), "\(text)")
      #expect(text.contains("127.0.0.1:1/owner/osprey.git"), "\(text)")
    }
  }
}

/// git starts `git-remote-<x>` for an address `<x>::…`, and any command for `ext::…` where the user's settings let it.
@Test(arguments: ["marker::x/osprey", "ext::sh -c run-the-marker% x/osprey"])
func anAddressThatStartsAnotherProgramIsNotAsked(address: String) throws {
  try besideALibrary { kite in
    try kite.withAMarker()
    try git(["config", "protocol.ext.allow", "always"], in: kite.checkout)
    let (end, text) = try kite.raise("osprey", "It hangs", "--new-repository", address)
    #expect(end == .exited(1), "\(text)")
    #expect(!FileManager.default.fileExists(atPath: "\(kite.home)/started"), "\(text)")
    #expect(text.contains("file, http, https, ssh or git"), "\(text)")
  }
}

extension ReviewedRepository {
  /// Two programs on the PATH that note in the home's file `started` that they ran: git's helper for `marker::` and one that an
  /// `ext::` address names.
  func withAMarker() throws {
    for name in ["git-remote-marker", "run-the-marker"] {
      try write(["bin/\(name)": "#!/bin/sh\necho ran >\"\(home)/started\"\nexit 1\n"], in: home)
      try makeExecutable("\(home)/bin/\(name)")
    }
  }
}

/// Commas alone name no place, so nothing would be looked up at HEAD.
@Test(arguments: [
  ("Where", ","), ("Where", " , ,"), ("Worked around", ","), ("Worked around", ",\n,"),
])
func aPartOfPlacesThatNamesNoneIsRefused(part: String, words: String) throws {
  try besideALibrary { kite in
    let (end, text) = try kite.raise("heron", "It hangs", text: raisedText([part: words]))
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains("no place stands after \(part): — write \(part): <file>:<line>"), "\(text)")
    #expect(try kite.commitsOfTheFindings() == "1")
  }
}

/// Nothing bounds a line of a file that a place names: of two files of one line, the one of 40 MB more is to cost less than a
/// quarter of that.
@Test func theMemoryOfALookAtAPlaceDoesNotFollowTheLengthOfItsLine() throws {
  func held(megabytes: Int) throws -> Int {
    var held = 0
    try besideALibrary { kite in
      try write(
        ["long.txt": String(repeating: "a", count: megabytes << 20) + "\n"], in: kite.checkout)
      try commit("A long line", in: kite.checkout)
      let input = "\(kite.folder)/text-raised"
      try Data(raisedText(["Where": "long.txt:1"]).utf8).write(to: URL(fileURLWithPath: input))
      let ran = try attemptInOneLog(
        ["env"] + onThisMachine(kite.environment) + [
          try besideTheTests("interrupted-gate"), "memory-of-one-gate", "review", "raise", "heron",
          "It hangs",
        ], in: kite.checkout, environment: .ofThisProcess(adding: kite.environment), input: input,
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      try #require(ran.end == .exited(0), "\(ran.log)")
      let said = try #require(ran.log.components(separatedBy: "held at most ").last)
      held = try #require(Int(said.trimmingCharacters(in: .newlines)), "\(ran.log)")
    }
    return held
  }
  let (short, long) = (try held(megabytes: 1), try held(megabytes: 41))
  #expect(long - short < 10_000_000, "\(short) bytes, then \(long)")
}
