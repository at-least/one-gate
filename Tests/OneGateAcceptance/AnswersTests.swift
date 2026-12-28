import Foundation
import OneGate
import OneGateFixtures
import Testing

/// Each raiser learns of the outcome in its own list, by its own places, and by no message.
@Test func aPointOfTwoRaisersIsAnsweredToEachInTheCommitThatClosesIt() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let osprey = try kite.repository("osprey")
    _ = try osprey.raised(
      "heron", "It hangs", "--same-as", id, text: raisedText(["Worked around": "nowhere"]))
    let heron = try kite.repository("heron")
    let mend = try heron.pushed(["Sources/Wire.swift": "mended\n"], "An empty frame is read")
    let before = try #require(Int(try kite.commitsOfTheFindings()))
    let (end, text) = try heron.review("close", id, "heron/range-a-fake-1", "mended", mend)
    #expect(end == .exited(0), "\(text)")
    #expect(try kite.commitsOfTheFindings() == "\(before + 1)")
    let ofKite = try #require(try kite.ids(of: "kite", "answer").first)
    let ofOsprey = try #require(try kite.ids(of: "osprey", "answer").first)
    #expect(ofKite.hasPrefix("kite/answer-heron-"))
    #expect(text.contains("in its own list: \(ofKite), \(ofOsprey)"), "\(text)")
    let answer = try kite.written(ofKite)
    for line in [
      "state: open", "kind: answer", "answers: \(id)", "answered: mended \(mend)", "# It hangs",
      "Where: Sources/Wire.swift:2", "Worked around: Sources/Wire.swift:3",
    ] { #expect(answer.contains("\n\(line)\n"), "\(line): \(answer)") }
    #expect(
      answer.contains("The work is this project's: once a version of heron holds the commit"),
      "\(answer)"
    )
    #expect(
      answer.contains("take away the workaround at Sources/Wire.swift:3, and close this"),
      "\(answer)")
    #expect(try kite.written(ofOsprey).contains("see that the fault is gone, and close this"))
  }
}

/// The three words say what became of the workaround, and an answer is closed for good by them as any finding is.
@Test func anAnswerIsListedUntilTheRaiserClosesItByWhatBecameOfTheWorkaround() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let answer = try #require(try kite.ids(of: "kite", "answer").first)
    let list = try kite.review("findings", "--newest", "1").text
    #expect(
      list.contains("0 open findings and 1 answer to what it raised, of kite, all shown here"),
      "\(list)")
    #expect(
      list.contains("- \(answer) (answer of heron, raised "), "\(list)")
    #expect(
      list.contains("): It hangs [heron closed it as no-fault, and the file says why]"), "\(list)")
    let file = try kite.written(answer)
    #expect(file.contains("\nDid not hold: a frame has a byte\n"), "\(file)")
    #expect(
      file.contains("`one-gate review raise heron 'It hangs' --again \(id) < <the text>`"),
      "\(file)")
    let (end, text) = try kite.review("close", answer, "not-taken-up", "the port needs it")
    #expect(end == .exited(0), "\(text)")
    #expect(try kite.written(answer).hasSuffix("The workaround stays: the port needs it"))
    #expect(try kite.review("findings").text.contains("no open finding of kite"))
    // that somebody weighed it is no reason to weigh it again
    #expect(
      try kite.review("findings", "--not-taken-up").text.contains(
        "no finding closed as not taken up"))
    #expect(try kite.review("close", answer, "mended", "HEAD").end == .exited(0))
    #expect(try kite.written(answer).contains("The workaround was taken away in commit "))
  }
}

/// A wrong closing is put right, and whoever was told the wrong one is told the right one, though it had closed that.
@Test func aPointThatIsClosedAnewIsAnsweredAnew() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let answer = try #require(try kite.ids(of: "kite", "answer").first)
    #expect(try kite.review("close", answer, "not-taken-up", "it stays").end == .exited(0))
    let mend = try heron.pushed(["Sources/Wire.swift": "mended\n"], "An empty frame is read")
    let (end, text) = try heron.review("close", id, "mended", mend)
    #expect(end == .exited(0), "\(text)")
    #expect(try kite.ids(of: "kite", "answer") == [answer])
    let file = try kite.written(answer)
    #expect(file.contains("\nstate: open\n"), "\(file)")
    #expect(file.contains("\nanswered: mended \(mend)\n"), "\(file)")
    #expect(!file.contains("a frame has a byte"), "\(file)")
  }
}

/// Several points of one project closed by one call have an answer each, though they are of one second.
@Test func twoPointsClosedByOneCallHaveAnAnswerEach() throws {
  try besideALibrary { kite in
    let first = try kite.raised("heron", "It hangs")
    let second = try kite.raised("heron", "It leaks", "--after", first)
    let heron = try kite.repository("heron")
    let (end, text) = try heron.review("close", first, second, "not-taken-up", "heron stands still")
    #expect(end == .exited(0), "\(text)")
    let answers = try kite.ids(of: "kite", "answer").map { try kite.written($0) }
    #expect(answers.count == 2)
    #expect(answers.count { $0.contains("\nanswers: \(first)\n") } == 1)
    #expect(answers.count { $0.contains("\nanswers: \(second)\n") } == 1)
  }
}

/// A raiser that finds the answer wrong says what the library did not see: the new point names the old one with its answer, asks for
/// no look at the others, and closes the answer.
@Test func aPointAnsweredWronglyIsRaisedAgain() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let open = try kite.raise("heron", "It hangs", "--again", id)
    #expect(open.end == .exited(1), "\(open.text)")
    #expect(
      open.text.contains("\(id) is open still, so nothing was answered to it yet"), "\(open.text)")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let osprey = try kite.repository("osprey")
    let other = try osprey.raised("heron", "It leaks")
    let notIts = try osprey.raise("heron", "It hangs", "--again", id)
    #expect(notIts.text.contains("\(id) is no point that osprey raised"), "\(notIts.text)")
    let again = try kite.raised("heron", "It hangs still", "--again", id)
    #expect(![id, other].contains(again))
    let file = try kite.written(again)
    #expect(file.contains("\nagain: \(id)\n"), "\(file)")
    #expect(
      file.contains("raised before as `\(id)`, which heron closed as no-fault at "), "\(file)")
    #expect(file.contains("\nDid not hold: a frame has a byte\n"), "\(file)")
    let answer = try kite.written(try #require(try kite.ids(of: "kite", "answer").first))
    #expect(answer.contains("\noutcome: raised-again \(again)\n"), "\(answer)")
    let twice = try kite.raise("heron", "It hangs still", "--again", id)
    #expect(twice.text.contains("\(id) was raised-again \(again) already"), "\(twice.text)")
  }
}

/// The findings are pushed, and a clone may be made by an address with a token in it.
@Test func anAnswerHoldsNoPasswordOfTheLibrarysAddress() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    try setOriginOnGitHub("https://name:word@github.com/owner/heron.git", in: heron.checkout)
    let (end, text) = try heron.review("close", id, "no-fault", "a frame has a byte")
    #expect(end == .exited(0), "\(text)")
    let answer = try kite.written(try #require(try kite.ids(of: "kite", "answer").first))
    #expect(answer.contains("\nlibrary-origin: https://github.com/owner/heron.git\n"), "\(answer)")
  }
}

/// Another machine added a raiser while the point was being closed: it is answered too.
@Test func aRaiserWhoseAdditionCameBeforeTheClosingIsAnsweredToo() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let osprey = try kite.repository("osprey")
    let heron = try kite.repository("heron")
    let its = try kite.written(id).replacing(
      "\nmachine: ",
      with: "\nraised-by: osprey at 1234567\nworked-around: osprey a.txt:1\nmachine: ")
    try write(["both.md": its + "\n"], in: kite.home)
    try heron.others(
      before: .findings, [kite.anotherClone("cp \"\(kite.home)/both.md\" \(id).md", as: "another")])
    let (end, text) = try heron.review("close", id, "no-fault", "a frame has a byte")
    #expect(end == .exited(0), "\(text)")
    #expect(text.contains("came first, so what is written there is worked out anew"), "\(text)")
    #expect(try osprey.review("findings").text.contains("- osprey/answer-heron-"))
    #expect(try kite.review("findings").text.contains("- kite/answer-heron-"))
  }
}

/// The answer is closed and the new point raised by one push, that lost to another once.
@Test func aPointRaisedAgainIsWorkedOutAnewWhereAnotherPushCameFirst() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    try kite.others(before: .findings, [kite.anotherClone("echo x >another.txt", as: "another")])
    let again = try kite.raised("heron", "It hangs still", "--again", id)
    #expect(try kite.pushes(of: .findings) == 2)
    let answer = try kite.written(try #require(try kite.ids(of: "kite", "answer").first))
    #expect(answer.contains("\noutcome: raised-again \(again)\n"), "\(answer)")
  }
}

/// Each closing that its project made stays in the text, with its time and its words, however often the point is closed anew.
@Test func anAnswerWrittenAnewKeepsEachClosingThatItsProjectMade() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let answer = try #require(try kite.ids(of: "kite", "answer").first)
    #expect(try kite.review("close", answer, "not-taken-up", "it stays").end == .exited(0))
    let first = try #require(
      try kite.written(answer).firstMatch(
        of: #/\n## Closed at [^\n]+\n\nThe workaround stays: it stays/#)
    )
    .output
    let mend = try heron.pushed(["Sources/Wire.swift": "mended\n"], "An empty frame is read")
    #expect(try heron.review("close", id, "mended", mend).end == .exited(0))
    var file = try kite.written(answer)
    #expect(file.contains("\nstate: open\n"), "\(file)")
    #expect(!file.contains("\nclosed: "), "\(file)")
    #expect(file.contains(first), "\(file)")
    #expect(try kite.review("close", answer, "no-fault", "it is gone").end == .exited(0))
    #expect(try heron.review("close", id, "not-taken-up", "heron stands still").end == .exited(0))
    file = try kite.written(answer)
    #expect(file.contains(first), "\(file)")
    #expect(file.contains("\n\nNothing was to be taken away: it is gone"), "\(file)")
    #expect(file.components(separatedBy: "\n## Closed at ").count == 3, "\(file)")
    #expect(file.components(separatedBy: "## How to handle it").count == 2, "\(file)")
  }
}

/// The project closed its answer on another machine while the library was closing the point anew.
@Test func aClosingOfAnAnswerThatCameByAPushBetweenIsKept() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let answer = try #require(try kite.ids(of: "kite", "answer").first)
    let closed =
      try kite.written(answer).replacing(
        "state: open",
        with: "state: closed\noutcome: not-taken-up\nclosed: 2026-12-21T10:00:00+0800")
      + "\n\n## Closed at 2026-12-21T10:00:00+0800\n\nThe workaround stays: by a push between\n"
    try write(["closed.md": closed], in: kite.home)
    try heron.others(
      before: .findings,
      [kite.anotherClone("cp \"\(kite.home)/closed.md\" \(answer).md", as: "closed")])
    let (end, text) = try heron.review("close", id, "not-taken-up", "heron stands still")
    #expect(end == .exited(0), "\(text)")
    #expect(text.contains("came first, so what is written there is worked out anew"), "\(text)")
    let file = try kite.written(answer)
    #expect(file.contains("\nstate: open\n"), "\(file)")
    #expect(
      file.contains(
        "\n\n## Closed at 2026-12-21T10:00:00+0800\n\nThe workaround stays: by a push between"),
      "\(file)")
  }
}

/// What was raised again goes on in the new point: the answer to the old one stays closed, and the old one is not raised a
/// second time.
@Test func anAnswerThatWasRaisedAgainIsNotWrittenAnew() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let answer = try #require(try kite.ids(of: "kite", "answer").first)
    let again = try kite.raised("heron", "It hangs still", "--again", id)
    let before = try kite.written(answer)
    let (end, text) = try heron.review("close", id, "not-taken-up", "heron stands still")
    #expect(end == .exited(0), "\(text)")
    #expect(try kite.written(answer) == before)
    #expect(try kite.ids(of: "kite", "answer") == [answer])
    #expect(
      text.contains(
        "\(answer) was not written anew, as its project raised \(id) again: the point goes on as \(again)"
      ),
      "\(text)")
    let twice = try kite.raise("heron", "It hangs still", "--again", id)
    #expect(twice.end == .exited(1), "\(twice.text)")
    #expect(twice.text.contains("\(id) was raised-again \(again) already"), "\(twice.text)")
  }
}

/// Where the project had closed its answer before it raised the point again, the point goes on as the new one all the same.
@Test func anAnswerClosedBeforeItsPointWasRaisedAgainIsNotWrittenAnew() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let answer = try #require(try kite.ids(of: "kite", "answer").first)
    #expect(try kite.review("close", answer, "not-taken-up", "it stays").end == .exited(0))
    let again = try kite.raised("heron", "It hangs still", "--again", id)
    let before = try kite.written(answer)
    let (end, text) = try heron.review("close", id, "not-taken-up", "heron stands still")
    #expect(end == .exited(0), "\(text)")
    #expect(try kite.written(answer) == before)
    #expect(try kite.ids(of: "kite", "answer") == [answer])
    #expect(
      text.contains(
        "\(answer) was not written anew, as its project raised \(id) again: the point goes on as \(again)"
      ),
      "\(text)")
  }
}

/// A point that an older OneGate closed has no answer: closing it anew writes none where it was raised again.
@Test func aPointRaisedAgainWithNoAnswerIsGivenNoneAsItIsClosedAnew() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let answer = try #require(try kite.ids(of: "kite", "answer").first)
    try write(
      ["drop.sh": kite.anotherClone("git rm --quiet \(answer).md", as: "dropped")], in: kite.home)
    let (dropped, log) = try kite.started(["sh", "-e", "\(kite.home)/drop.sh"], by: "exit 9")
    try #require(dropped == .exited(0), "\(log)")
    let again = try kite.raised("heron", "It hangs still", "--again", id)
    let (end, text) = try heron.review("close", id, "not-taken-up", "heron stands still")
    #expect(end == .exited(0), "\(text)")
    #expect(try kite.ids(of: "kite", "answer") == [])
    #expect(
      text.contains(
        "kite is given no answer, as it raised \(id) again: the point goes on as \(again)"),
      "\(text)")
  }
}

/// An answer that its project had closed takes no mark of being raised again, and the new point says it.
@Test func aPointIsRaisedAgainOnceThoughItsAnswerWasClosedBefore() throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    #expect(try heron.review("close", id, "no-fault", "a frame has a byte").end == .exited(0))
    let answer = try #require(try kite.ids(of: "kite", "answer").first)
    #expect(try kite.review("close", answer, "not-taken-up", "it stays").end == .exited(0))
    let again = try kite.raised("heron", "It hangs still", "--again", id)
    let twice = try kite.raise("heron", "It hangs still", "--again", id)
    #expect(twice.end == .exited(1), "\(twice.text)")
    #expect(twice.text.contains("\(id) was raised-again \(again) already"), "\(twice.text)")
  }
}
