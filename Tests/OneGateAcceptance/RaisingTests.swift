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
