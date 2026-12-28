import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A clock that a test moves: each pause takes `step` of it.
private final class ClockOfATest: Sendable {
  private let passed = Mutex(Duration.zero)
  private let began = ContinuousClock.now

  func clock(
    eachPauseTaking step: Duration, then check: @escaping @Sendable () throws -> Void = {}
  ) -> ClockOfPushes {
    ClockOfPushes(
      now: { self.began + self.passed.withLock { $0 } },
      pause: {
        self.passed.withLock { $0 += step }
        try check()
      })
  }
}

/// An origin of findings whose main no push can move, as another stands there first each time.
private func withAnOriginThatAlwaysWins(
  _ work: (_ origin: String, _ home: String, _ pushes: () throws -> Int) throws -> Void
) throws {
  try inRepository(["README.md": "findings\n"]) { seed in
    let folder = (seed as NSString).deletingLastPathComponent
    let (origin, home) = ("\(folder)/findings.git", "\(folder)/home")
    try git(["init", "--quiet", "--bare", "--initial-branch=main", origin], in: folder)
    try git(["push", "--quiet", origin, "main"], in: seed)
    try write(
      [
        "findings.git/hooks/update": """
        #!/bin/sh
        echo refused >>"\(folder)/pushes"
        echo "cannot lock ref" >&2
        exit 1

        """
      ], in: folder)
    try makeExecutable("\(origin)/hooks/update")
    try work(origin, home) {
      try String(contentsOfFile: "\(folder)/pushes", encoding: .utf8).split(separator: "\n").count
    }
  }
}

/// A change is tried again until the bound, by the clock, and not a number of times: what is said of it is the first try and
/// one a minute, and the refusal says how often and how long.
@Test func aChangeThatLosesEveryRaceIsTriedUntilTheBoundAndSaidOnceAMinute() throws {
  try withAnOriginThatAlwaysWins { origin, home, pushes in
    var said: [String] = []
    var refused: String?
    do {
      _ = try changeFindings(
        at: origin, home: home, nothing: "nothing closed", mend: "run it again",
        atMost: .seconds(300),
        // the lock of the clone is let go between two tries, so that another of this machine gets its turn: it is taken
        // by a file opened anew, which is held off where the lock is held still, by this process too
        clock: ClockOfATest().clock(eachPauseTaking: .seconds(25)) {
          close(try takeTheLock("\(home)/\(findingsCloneInHome).lock"))
        },
        say: { line in
          if case .passed(let text) = line { said.append(text) }
        }
      ) { findings in
        let finding = try #require(Finding(id: "kite/a", file: findingFileOfATest))
        return ChangeOfFindings([finding], message: "a")
      }
    } catch let error as PushOfNoKnownEnd { refused = error.description }
    // a pause of 25 s each: 12 tries are inside 300 s, and the 13th is at its end
    #expect(try pushes() == 13)
    #expect(
      refused?.hasSuffix(
        "another push came first 13 times in 300s, as long as is tried, and the clone is origin's main again: run it again"
      ) == true, "\(refused ?? "")")
    #expect(
      said.filter { $0.contains("came first") }.map {
        $0.split(separator: "(").last.map(String.init)
      }
        == [
          "try 2, 0s of 300s at the most)", "try 5, 75s of 300s at the most)",
          "try 8, 150s of 300s at the most)", "try 11, 225s of 300s at the most)",
        ], "\(said)")
  }
}

/// Another command holds the clone: a change that is to be over at an end waits for it until then, and is refused with
/// nothing pushed.
@Test func aChangeThatHasAnEndWaitsForTheCloneNoLonger() throws {
  try withAnOriginThatAlwaysWins { origin, home, _ in
    let other = try takeTheLock("\(home)/\(findingsCloneInHome).lock")
    defer { close(other) }
    let refused = #expect(throws: Refused.self) {
      _ = try changeFindings(
        at: origin, home: home, nothing: "nothing closed", until: .now + .milliseconds(200),
        say: { _ in }
      ) { _ in
        Issue.record("the change was worked out")
        return nil
      }
    }
    #expect(
      refused?.description.contains("s for OneGate's clone of the findings (") == true,
      "\(refused?.description ?? "")")
  }
}

private let findingFileOfATest = """
  ---
  state: open
  kind: range
  ---
  # A

  Words.

  """

/// The file of the finding `id` that `origin` holds.
private func written(_ id: String, on origin: String) throws -> String {
  try gitAnswer(["show", "main:\(id).md"], in: origin) + "\n"
}

private let failedIdOfATest = "kite/failed-range-aaaaaaaaaaaa-fake"

/// The finding of a failed review, `failures` times by now, with `text`.
private func failedFinding(_ failures: Int, _ text: String, kind: String = "failed") -> String {
  "---\nstate: open\nkind: \(kind)\nfailures: \(failures)\nraised: \(failures)\n---\n# Review failed\n\n\(text)\n"
}

private let closedAt = "2026-12-22T07:00:00+0800"

/// The finding of `file` as a finished review closes it.
private func closed(_ file: String) throws -> String {
  try #require(Finding(id: failedIdOfATest, file: file))
    .closed(.reviewed(range: "aaaaaaa..bbbbbbb"), at: closedAt).file
}

/// A checkout of `kite` with its origin, a home whose machine's file gives the findings and a reviewer, and a review kept
/// there whose one point is numbered 1: with no `line` one that is noted nowhere, as a branch's that came to its bound.
private func withAKeptReview(
  standing: [String: String] = [:], points: [String] = [findingFileOfATest], failed: String? = nil,
  line: String? = "fake m range TIP..TIP 1", tell: String? = nil, proofs: [String: String] = [:],
  _ work: (_ checkout: String, _ home: String, _ origin: String, _ kept: String) throws -> Void
) throws {
  try inRepository(["README.md": "kite\n"]) { checkout in
    let folder = (checkout as NSString).deletingLastPathComponent
    let (origin, home, seed) = ("\(folder)/findings.git", "\(folder)/home", "\(folder)/seed")
    for (bare, from) in [("kite.git", checkout), ("findings.git", seed)] {
      if from == seed {
        try write(standing.merging(["README.md": "findings\n"]) { a, _ in a }, in: seed)
        try git(["init", "--quiet", "--initial-branch=main", seed], in: folder)
        try commit("findings", in: seed)
      }
      try git(
        ["init", "--quiet", "--bare", "--initial-branch=main", "\(folder)/\(bare)"], in: folder)
      try git(["push", "--quiet", "\(folder)/\(bare)", "main"], in: from)
    }
    try git(["remote", "add", "origin", "\(folder)/kite.git"], in: checkout)
    try git(["fetch", "--quiet", "origin"], in: checkout)
    try git(["remote", "set-head", "origin", "main"], in: checkout)
    try write(
      [
        ".config/one-gate/review.json": """
        {"findings": "\(origin)", "shown": [], "memory": "1G", "reviewers": [{"name": "fake", "model": "m",
         "program": "/x", "words": ["{prompt}"], "copied": [], "marks": [], "environment": {}, "plan-prompt": "/p",
         "range-prompt": "/r", "quota-spent": "q", "tell": ["\(home)/tell", "{repository}", "{message}"], "at-once": 1}]}

        """,
        "tell": """
        #!/bin/sh
        printf '%s' "$2" >>"\(home)/told"
        exit "$(cat "\(home)/tell-ends-with" 2>/dev/null || echo 0)"

        """,
      ], in: home)
    try makeExecutable("\(home)/tell")
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    let kept = try KeptReview.keep(
      in: KeptReview.folder(ofTheReviewAnsweredIn: "\(home)/kite.txt"), repository: "kite",
      reviewer: "fake",
      commit: line.map { _ in tip }, lines: line.map { [$0.replacing("TIP", with: tip)] } ?? [],
      change: ChangeOfFindings(
        try points.enumerated().map { index, file in
          try #require(Finding(id: "kite/a-\(index + 1)", file: file))
        } + (try failed.map { [try #require(Finding(id: failedIdOfATest, file: $0))] } ?? []),
        proofs: try proofs.sorted { $0.key < $1.key }.map { path, text in
          try write(["proofs/\(path)": text], in: home)
          return (from: "\(home)/proofs/\(path)", to: "kite/a-1/\(path)")
        }, message: "a"), tell: tell)
    try work(checkout, home, origin, kept.folder)
  }
}

private func send(
  _ kept: String, in checkout: String, home: String, clock: ClockOfPushes = ClockOfPushes()
) throws -> [String] {
  var said: [String] = []
  try sendKept(
    kept, in: checkout, home: home, clock: clock,
    say: { line in
      switch line {
      case .passed(let text), .failed(let text): said.append(text)
      }
    })
  return said
}

/// `kept` as `review send` names it in what it says: as `standardizedFileURL` spells the path it is given, which on macOS
/// takes /private off a temporary folder's.
private func asReviewSendNames(_ kept: String) -> String {
  URL(fileURLWithPath: kept).standardizedFileURL.path
}

/// What the refusal of a folder says of it, each by words that no other says.
private enum MendOfAKeptFolder: String, CaseIterable {
  case deleted =
    "; nothing of it is sent, the review is made again where its end is not on origin, and the folder can be deleted"
  case deletedOnceItsPointsAreTold =
    "; nothing of it is sent, and origin may have the note of that review already, which is not made again then: look first "
  case sentByTheOneThatWroteIt =
    "; nothing of it is sent here, and it may be the only place of what the review found, so keep the folder: "
  case notGiven = "; give the folder in which a review was kept, "
  case read = "so mend what keeps this process from it"
}

/// Whether a refusal of a kept folder says this of it, and nothing of what another refusal says.
private func names(_ mend: MendOfAKeptFolder, _ refusal: (any Error)?) -> Bool {
  let said = refusal.map { "\($0)" } ?? ""
  let mayBeDeleted = [.deleted, .deletedOnceItsPointsAreTold].contains(mend)
  return MendOfAKeptFolder.allCases.filter { said.contains($0.rawValue) } == [mend]
    && said.contains("deleted") == mayBeDeleted
}

/// The bound ends before origin takes the push: the folder stays, the command is named again, and it sends it once the
/// others are done.
@Test func whatIsNotSentByTheBoundStaysAndIsSentLater() throws {
  try withAKeptReview { checkout, home, origin, kept in
    try write(["hooks/update": "#!/bin/sh\necho 'cannot lock ref' >&2\nexit 1\n"], in: origin)
    try makeExecutable("\(origin)/hooks/update")
    var said: [String] = []
    #expect(throws: PushOfNoKnownEnd.self) {
      try sendKept(
        kept, in: checkout, home: home,
        clock: ClockOfATest().clock(eachPauseTaking: .seconds(200)),
        say: { line in
          if case .failed(let text) = line { said.append(text) }
        })
    }
    #expect(
      said.last?.contains("run one-gate review send \(asReviewSendNames(kept))") == true, "\(said)")
    #expect(FileManager.default.fileExists(atPath: kept))
    try FileManager.default.removeItem(atPath: "\(origin)/hooks/update")
    _ = try send(kept, in: checkout, home: home)
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
}

/// A number that another review has taken meanwhile is not written over.
@Test func aPointWhoseNumberIsTakenGetsTheNextFreeOne() throws {
  let other = findingFileOfATest.replacing("# A", with: "# Another")
  try withAKeptReview(standing: ["kite/a-1.md": other]) { checkout, home, origin, kept in
    _ = try send(kept, in: checkout, home: home)
    func shown(_ file: String) throws -> String {
      try gitAnswer(["--git-dir", origin, "show", "main:\(file)"], in: checkout)
    }
    #expect(try shown("kite/a-1.md").contains("# Another"))
    #expect(try shown("kite/a-2.md").contains("# A\n"))
  }
}

/// Each point names its proofs by its own number, and a new number may be the former one of the point after it.
@Test func pointsThatAreNumberedAnewNameTheirOwnProofs() throws {
  func point(_ number: Int) -> String {
    findingFileOfATest.replacing("Words.", with: "Proof: kite/a-\(number)/proof.")
      .replacing("# A", with: "# Point \(number)")
  }
  let other = findingFileOfATest.replacing("# A", with: "# Another")
  try withAKeptReview(standing: ["kite/a-1.md": other], points: [point(1), point(2)]) {
    checkout, home, origin, kept in
    _ = try send(kept, in: checkout, home: home)
    for (id, proof) in [("a-2", "kite/a-2/proof"), ("a-3", "kite/a-3/proof")] {
      let file = try gitAnswer(["--git-dir", origin, "show", "main:kite/\(id).md"], in: checkout)
      #expect(file.contains("Proof: \(proof)."), "\(file)")
    }
  }
}

/// What a finished review closed is closed as it stands by now: a later failure keeps its own words, and the kept ones, which an
/// older OneGate may have written with a key, go nowhere.
@Test func aKeptClosingClosesWhatStandsThereAndWritesNoOlderTextOverIt() throws {
  let later = failedFinding(3, "The third, which says more.")
  try withAKeptReview(
    standing: ["\(failedIdOfATest).md": later],
    failed: try closed(failedFinding(1, "The first, \(madeUpToken)."))
  ) { checkout, home, origin, kept in
    _ = try send(kept, in: checkout, home: home)
    #expect(try written(failedIdOfATest, on: origin) == closed(later))
  }
}

/// A later failure is written over one that was closed, as a run that fails now does.
@Test func aKeptFailureOpensAClosedOneAgainAsARunThatFailsDoes() throws {
  let failed = failedFinding(2, "The second.")
  try withAKeptReview(
    standing: ["\(failedIdOfATest).md": try closed(failedFinding(1, "The first."))],
    failed: failed
  ) { checkout, home, origin, kept in
    _ = try send(kept, in: checkout, home: home)
    #expect(try written(failedIdOfATest, on: origin) == failed)
  }
}

/// A finding of another kind that has the id of a failed review's is neither closed nor written over.
@Test(arguments: [false, true])
func aKeptFailureTouchesNoFindingOfAnotherKind(isClosed: Bool) throws {
  let other = failedFinding(0, "Another's.", kind: "range")
  let failed = failedFinding(2, "The second.")
  try withAKeptReview(
    standing: ["\(failedIdOfATest).md": other], failed: isClosed ? try closed(failed) : failed
  ) { checkout, home, origin, kept in
    _ = try send(kept, in: checkout, home: home)
    #expect(try written(failedIdOfATest, on: origin) == other)
    #expect(try written("kite/a-1", on: origin).contains("# A\n"))
  }
}

/// What the header of a kept finding says that is not open and that no review closed so: a review closes a failed one alone.
private let closingsThatAreNoReviews = [
  (kind: "failed", state: "closed", outcome: "outcome: no-fault"),
  (kind: "failed", state: "closed", outcome: "outcome: mended aaaaaaa"),
  (kind: "failed", state: "closed", outcome: "outcome: not-taken-up"),
  // the mark makes one character with the space before it, and is no part of what is cut off
  (kind: "failed", state: "closed", outcome: "outcome: reviewed \u{301}aaaaaaa..bbbbbbb"),
  (kind: "failed", state: "closed", outcome: nil),
  (kind: "failed", state: "elsewhere", outcome: nil),
  (kind: "range", state: "closed", outcome: "outcome: reviewed aaaaaaa..bbbbbbb"),
  (kind: "range", state: "closed", outcome: "outcome: no-fault"),
  (kind: "range", state: "elsewhere", outcome: nil),
  (kind: "feedback", state: "closed", outcome: "outcome: mended aaaaaaa"),
  (kind: "answer", state: "closed", outcome: "outcome: not-taken-up"),
  (
    kind: "-" + String(repeating: "\u{301}\u{316}", count: 2000), state: "closed",
    outcome: "outcome: reviewed aaaaaaa..bbbbbbb"
  ),
]

/// What a folder closes otherwise than a review closes a failed one is refused, with nothing pushed and the folder left.
@Test(arguments: closingsThatAreNoReviews)
func aKeptClosingThatIsNoReviewsIsRefused(kind: String, state: String, outcome: String?) throws {
  let failed = failedFinding(1, "The first.")
  let header = ["state: \(state)", outcome, "closed: \(closedAt)"].compactMap { $0 }
  try withAKeptReview(
    standing: ["\(failedIdOfATest).md": failed],
    failed: failedFinding(1, "The first.", kind: kind)
      .replacing("state: open", with: header.joined(separator: "\n"))
  ) { checkout, home, origin, kept in
    let before = try gitAnswer(["rev-parse", "main"], in: origin)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    #expect(
      error?.description.contains("\(asReviewSendNames(kept))/findings/\(failedIdOfATest).md is ")
        == true, "\(error?.description ?? "")")
    #expect(try gitAnswer(["rev-parse", "main"], in: origin) == before)
    #expect(
      try gitAnswer(["ls-remote", "origin", "\(reviewNotesOnOrigin)*"], in: checkout).isEmpty)
    #expect(FileManager.default.fileExists(atPath: kept))
  }
}

private let lineOfAPlan = "fake m plan TIP^..TIP 1"

/// Has the first push to `ref` of the bare repository `origin` lost to another, which makes it the commit of `prepared` and does
/// `more`, a line of a shell's.
private func loseTheFirstPush(
  to ref: String, of origin: String, toOneThatBrings prepared: String, doing more: String = ":"
) throws {
  try write(
    [
      "hooks/update": """
      #!/bin/sh
      [ "$1" = "\(ref)" ] && [ ! -e "\(origin)/lost" ] || exit 0
      : >"\(origin)/lost"
      \(more)
      unset GIT_QUARANTINE_PATH
      git update-ref "\(ref)" "\(prepared)"
      echo "cannot lock ref" >&2
      exit 1

      """
    ], in: origin)
  try makeExecutable("\(origin)/hooks/update")
}

/// What the repository's session was told, nil where it was told nothing.
private func told(by home: String) throws -> String? { try textIfThere(ofFile: "\(home)/told") }

/// Notes `line` on the last commit of `checkout` in origin's ref of `reviewer`.
private func noteOnOrigin(_ line: String, by reviewer: String = "fake", in checkout: String) throws
{
  let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
  let ref = "\(reviewNotesOnOrigin)\(reviewer)"
  try git(
    [
      "notes", "--ref", ref, "append", "--message", line.replacing("TIP", with: tip), tip,
    ], in: checkout)
  try git(["push", "--quiet", "origin", ref], in: checkout)
  try git(["update-ref", "-d", ref], in: checkout)
}

/// The points of a plan whose note origin took before the run could tell them are told by the sending of its folder, once.
@Test func thePointsOfAPlanAreToldWhereOriginHasItsVeryLine() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, _, kept in
    try noteOnOrigin(lineOfAPlan, in: checkout)
    let said = try send(kept, in: checkout, home: home)
    #expect(try told(by: home) == "the points", "\(said)")
    #expect(said.contains { $0.contains("its points told by") }, "\(said)")
    #expect(!said.contains { $0.contains("nothing was to be sent") }, "\(said)")
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
}

/// So are they where the line comes to origin between the look at its notes and the push of the note.
@Test func thePointsOfAPlanAreToldWhereItsLineComesMeanwhile() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, _, kept in
    let folder = (checkout as NSString).deletingLastPathComponent
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    let (ref, prepared) = ("\(reviewNotesOnOrigin)fake", "refs/heads/prepared")
    // the first push is lost to one that brings the very line
    try noteOnOrigin(lineOfAPlan, in: checkout)
    try git(["update-ref", prepared, ref], in: "\(folder)/kite.git")
    try git(["update-ref", "-d", ref], in: "\(folder)/kite.git")
    try loseTheFirstPush(to: ref, of: "\(folder)/kite.git", toOneThatBrings: prepared)
    let said = try send(kept, in: checkout, home: home)
    try #require(FileManager.default.fileExists(atPath: "\(folder)/kite.git/lost"), "\(said)")
    #expect(try told(by: home) == "the points", "\(said)")
    #expect(!said.contains { $0.contains("another machine") }, "\(said)")
    #expect(!FileManager.default.fileExists(atPath: kept))
    let note = try gitAnswer(["notes", "--ref", ref, "show", tip], in: "\(folder)/kite.git")
    #expect(note == lineOfAPlan.replacing("TIP", with: tip))
  }
}

/// Another's end of the plan has had its own points told from where it was made.
@Test func thePointsOfAPlanThatAnotherEndedAreToldToNobody() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, _, kept in
    try noteOnOrigin("other m plan TIP^..TIP 4", by: "other", in: checkout)
    let said = try send(kept, in: checkout, home: home)
    #expect(try told(by: home) == nil, "\(said)")
    #expect(said.contains { $0.contains("nothing was to be sent") }, "\(said)")
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
}

/// Nor are they where that end comes to the reviewer's own notes between the look at them and the push of the note, which
/// then holds that end alone.
@Test func thePointsOfAPlanThatAnotherEndsMeanwhileAreNeitherToldNorNoted() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, _, kept in
    let kite = "\((checkout as NSString).deletingLastPathComponent)/kite.git"
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    let (ref, prepared) = ("\(reviewNotesOnOrigin)fake", "refs/heads/prepared")
    let another = "fake m plan TIP^..TIP 4"
    try noteOnOrigin(another, in: checkout)
    try git(["update-ref", prepared, ref], in: kite)
    try git(["update-ref", "-d", ref], in: kite)
    try loseTheFirstPush(to: ref, of: kite, toOneThatBrings: prepared)
    let said = try send(kept, in: checkout, home: home)
    try #require(FileManager.default.fileExists(atPath: "\(kite)/lost"), "\(said)")
    #expect(try told(by: home) == nil, "\(said)")
    #expect(said.contains { $0.contains("as another machine noted it meanwhile") }, "\(said)")
    #expect(!FileManager.default.fileExists(atPath: kept))
    #expect(
      try gitAnswer(["notes", "--ref", ref, "show", tip], in: kite)
        == another.replacing("TIP", with: tip))
  }
}

/// What the sending of `kept`, a folder of a plan, says where its points were not told: its lines, and the refusal's words, nil of
/// a sending that throws no `PointsNotTold`.
private func saidWhereThePointsWereNotTold(_ kept: String, in checkout: String, home: String) throws
  -> (lines: [String], refusal: String?)
{
  let lines = Mutex<[String]>([])
  var refusal: String?
  do {
    try sendKept(
      kept, in: checkout, home: home,
      say: { line in
        switch line {
        case .passed(let text), .failed(let text): lines.withLock { $0.append(text) }
        }
      })
  } catch let error as PointsNotTold { refusal = error.description }
  return (lines.withLock { $0 }, refusal)
}

/// Points of which the session got nothing stay in their folder, whichever sending noted them: the words say to send the folder
/// again, which tells them, and not that origin is to be written.
@Test func pointsThatWereNotSentStayAndAreToldByTheNextSending() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, _, kept in
    try write(["tell-ends-with": "\(nothingWasSent)"], in: home)
    for sending in 1...2 {
      let (lines, said) = try saidWhereThePointsWereNotTold(kept, in: checkout, home: home)
      let refusal = try #require(said)
      #expect(
        refusal.contains(
          "; run one-gate review send \(asReviewSendNames(kept)) in a checkout of kite on "),
        "\(refusal)")
      #expect(!refusal.contains("to the session of"), "\(refusal)")
      #expect(!lines.contains { $0.contains("once origin can be written") }, "\(lines)")
      #expect(try told(by: home) == String(repeating: "the points", count: sending))
    }
    try FileManager.default.removeItem(atPath: "\(home)/told")
    try write(["tell-ends-with": "0"], in: home)
    _ = try send(kept, in: checkout, home: home)
    #expect(try told(by: home) == "the points")
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
}

/// Points that the session may have are not to be told twice: the words say to look there first, to delete the folder where it has
/// them, and to send again only where it has not.
@Test func pointsThatTheSessionMayHaveAreLookedForBeforeTheyAreSentAgain() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, _, kept in
    try write(["tell-ends-with": "1"], in: home)
    let (lines, said) = try saidWhereThePointsWereNotTold(kept, in: checkout, home: home)
    let refusal = try #require(said)
    let folder = asReviewSendNames(kept)
    #expect(
      refusal.contains(
        "; look first whether the session of kite has them: where it has, delete the folder \(folder), and only where it "
          + "has not, run one-gate review send \(folder) in a checkout of kite on "), "\(refusal)")
    #expect(!lines.contains { $0.contains("once origin can be written") }, "\(lines)")
    #expect(try told(by: home) == "the points")
    #expect(FileManager.default.fileExists(atPath: kept))
  }
}

/// A machine's file may give the reviewer no command that tells a session by then: the review is noted, and its points stay in the
/// folder. No sending would tell them, so the words say to send them by hand and then to delete it.
@Test func pointsStayWhereTheMachineGivesNoCommandThatTellsASession() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, origin, kept in
    try write([".config/one-gate/review.json": machineFileThatGivesReviewsAway(origin)], in: home)
    let (lines, said) = try saidWhereThePointsWereNotTold(kept, in: checkout, home: home)
    let refusal = try #require(said)
    let folder = asReviewSendNames(kept)
    #expect(
      refusal.hasSuffix(
        "; send the \"tell\" of \(folder)/review.json to the session of kite, and then delete the folder \(folder)"
      ),
      "\(refusal)")
    #expect(!lines.contains { $0.contains("once origin can be written") }, "\(lines)")
    #expect(try told(by: home) == nil)
    #expect(FileManager.default.fileExists(atPath: kept))
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    try git(
      ["fetch", "--quiet", "origin", "\(reviewNotesOnOrigin)fake:refs/notes/seen"], in: checkout)
    #expect(
      try gitAnswer(["notes", "--ref", "seen", "show", tip], in: checkout)
        == lineOfAPlan.replacing("TIP", with: tip))
  }
}

/// An open finding of a kind that no review writes, as what one repository tells another, is refused, with nothing pushed and the
/// folder left.
@Test(arguments: ["feedback", "answer"])
func aKeptFindingOfAKindThatNoReviewWritesIsRefused(kind: String) throws {
  try withAKeptReview(
    points: [findingFileOfATest.replacing("kind: range", with: "kind: \(kind)")]
  ) { checkout, home, origin, kept in
    let before = try gitAnswer(["rev-parse", "main"], in: origin)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(
      said.contains("\(asReviewSendNames(kept))/findings/kite/a-1.md is of the kind \(kind)"),
      "\(said)")
    #expect(try gitAnswer(["rev-parse", "main"], in: origin) == before)
    #expect(
      try gitAnswer(["ls-remote", "origin", "\(reviewNotesOnOrigin)*"], in: checkout).isEmpty)
    #expect(FileManager.default.fileExists(atPath: kept))
  }
}

/// A kind that is far longer than any is refused, and the refusal shows its beginning alone. It is of combining marks, of
/// which a comparison of texts orders each run first, in a time that is the square of its length: it is compared by its bytes.
@Test func aKeptFindingWhoseKindIsFarTooLongIsRefusedByItsBeginning() throws {
  // two classes in turn, so that there is something to order
  let kind = String(repeating: "\u{301}\u{323}", count: 50_000)
  try withAKeptReview { checkout, home, _, kept in
    try write(
      [
        "findings/kite/a-1.md": findingFileOfATest.replacing("kind: range", with: "kind: \(kind)")
      ], in: kept)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    // by its bytes, as a letter and all its marks are one character
    let said = Array((error?.description ?? "").utf8)
    // past it the words are not looked for in it, as that would take as long as the comparison
    try #require(said.count < 2_000)
    #expect(names(.deleted, error))
    #expect(
      !said.ranges(of: Array("/findings/kite/a-1.md is of the kind \u{301}\u{323}".utf8)).isEmpty)
    #expect(!said.ranges(of: Array("…, and a review raises findings of the kinds ".utf8)).isEmpty)
  }
}

/// A kind that is missing, and one that is there and empty, are told by the same word.
@Test(arguments: ["", "kind:\n", "kind: \n"])
func aKeptFindingWithNoKindIsRefusedAsOfNone(line: String) throws {
  try withAKeptReview(points: [findingFileOfATest.replacing("kind: range\n", with: line)]) {
    checkout, home, _, kept in
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(said.contains("a-1.md is of the kind none, and a review raises"), "\(said)")
  }
}

/// A machine's file whose one reviewer has its reviews made by a command, and so gives none that tells a session.
private func machineFileThatGivesReviewsAway(_ findings: String) -> String {
  """
  {"findings": "\(findings)", "shown": [], "memory": "1G", "reviewers": [{"name": "fake", "model": "m", "at-once": 1,
   "given-to": ["/x", "{repository}"]}]}

  """
}

/// A folder with no findings is sent where the machine's file names no repository of them and origin's default branch is not
/// known.
@Test func aFolderWithNoFindingsAsksForNoRepositoryOfThem() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, origin, kept in
    let file = "\(home)/.config/one-gate/review.json"
    let text = try String(contentsOfFile: file, encoding: .utf8)
    try write(
      [".config/one-gate/review.json": text.replacing("\"findings\": \"\(origin)\", ", with: "")],
      in: home)
    try git(["remote", "set-head", "origin", "--delete"], in: checkout)
    try FileManager.default.removeItem(atPath: origin)
    _ = try send(kept, in: checkout, home: home)
    #expect(try told(by: home) == "the points")
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
}

/// What a try that lost would have closed is not told of the last one, which closed nothing of it: a sending that finds all of
/// it there by then, and a closing that could not look at the notes any more.
@Test(arguments: [false, true])
func aLineOfATryThatLostIsNotTold(isAClosing: Bool) throws {
  try withAKeptReview { checkout, home, origin, kept in
    let folder = (checkout as NSString).deletingLastPathComponent
    let begun = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    try write(["kite.txt": "a kite\n"], in: checkout)
    try commit("Add a kite", in: checkout)
    try git(["push", "--quiet", "origin", "main"], in: checkout)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    try noteOnOrigin(
      "other m start \(begun)\nother m range \(begun)..TIP 0", by: "other", in: checkout)
    // a failure whose commit is read by now, and what comes first: it closed, and the kept point
    let failed = "kite/failed-range-\(tip.prefix(12))-fake"
    let open = failedFinding(1, "The first.").replacing(
      "failures: 1", with: "failures: 1\nreviewed: \(begun)..\(tip)")
    let other = "\(folder)/other"
    try git(["clone", "--quiet", origin, other], in: folder)
    try write(
      ["\(failed).md": open, "kite/point.md": findingFileOfATest.replacing("# A", with: "# B")],
      in: other)
    try commit("a failure", in: other)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: other)
    try write(["\(failed).md": try closed(open), "kite/a-1.md": findingFileOfATest], in: other)
    try commit("closed", in: other)
    try git(["push", "--quiet", "origin", "HEAD:refs/heads/meanwhile"], in: other)
    try loseTheFirstPush(
      to: "refs/heads/main", of: origin, toOneThatBrings: "refs/heads/meanwhile",
      doing: isAClosing ? "mv \"\(folder)/kite.git\" \"\(folder)/gone\"" : ":")
    let lines = Mutex<[String]>([])
    if isAClosing {
      try review(["close", "kite/point", "no-fault", "it holds"], in: checkout, home: home) {
        line in
        switch line {
        case .passed(let text), .failed(let text): lines.withLock { $0.append(text) }
        }
      }
    }
    let said = isAClosing ? lines.withLock { $0 } : try send(kept, in: checkout, home: home)
    try #require(FileManager.default.fileExists(atPath: "\(origin)/lost"), "\(said)")
    #expect(!said.contains { $0.contains("closed as reviewed") }, "\(said)")
  }
}

/// A later review of the same range takes nothing from one that was not sent.
@Test func twoReviewsOfOneAnswerAreKeptApart() {
  let answer = "/reviews/kite/range-abc-fake.txt"
  #expect(
    KeptReview.folder(ofTheReviewAnsweredIn: answer)
      != KeptReview.folder(ofTheReviewAnsweredIn: answer))
}

/// What a machine kept is sent by the version that is installed there by then, as the folder's form is the same.
@Test func aFolderThatAnotherVersionWroteInTheSameFormIsSent() throws {
  try withAKeptReview { checkout, home, origin, kept in
    let manifest = "\(kept)/review.json"
    let text = try String(contentsOfFile: manifest, encoding: .utf8)
    let older = text.replacing(/"version" : "[^"]*"/, with: "\"version\" : \"0.0.0\"")
    try #require(older != text, "\(text)")
    try #require(older.contains("\"form\" : 1,"), "\(text)")
    try write(["review.json": older], in: kept)
    _ = try send(kept, in: checkout, home: home)
    let sent = try gitAnswer(["--git-dir", origin, "show", "main:kite/a-1.md"], in: checkout)
    #expect(sent.contains("# A"))
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
}

/// A kept review goes to the repository it is of, whichever checkout it is sent from: that of another is refused, naming both.
@Test func aKeptReviewIsNotSentFromACheckoutOfAnotherRepository() throws {
  try withAKeptReview { checkout, home, origin, kept in
    let before = try gitAnswer(["rev-parse", "main"], in: origin)
    let folder = (checkout as NSString).deletingLastPathComponent
    try FileManager.default.moveItem(atPath: "\(folder)/kite.git", toPath: "\(folder)/reed.git")
    try git(["remote", "set-url", "origin", "\(folder)/reed.git"], in: checkout)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    #expect(
      error?.description
        == "\(asReviewSendNames(kept)) keeps a review of kite, and this checkout is of reed: run it in a checkout of kite"
    )
    #expect(try gitAnswer(["rev-parse", "main"], in: origin) == before)
    #expect(
      try gitAnswer(["ls-remote", "origin", "\(reviewNotesOnOrigin)*"], in: checkout).isEmpty)
    #expect(FileManager.default.fileExists(atPath: kept))
  }
}

/// A review by a reviewer whom the machine's file does not give is refused before anything is pushed, naming that file.
@Test func aKeptReviewByAReviewerWhomTheMachineDoesNotGiveIsRefused() throws {
  try withAKeptReview { checkout, home, origin, kept in
    let before = try gitAnswer(["rev-parse", "main"], in: origin)
    let file = ".config/one-gate/review.json"
    let text = try String(contentsOfFile: "\(home)/\(file)", encoding: .utf8)
    try write([file: text.replacing("\"name\": \"fake\"", with: "\"name\": \"other\"")], in: home)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    #expect(
      error?.description
        == "\(asReviewSendNames(kept)) keeps a review by fake, whom \(home)/\(file) does not give: run it on the machine "
        + "that made the review")
    #expect(try gitAnswer(["rev-parse", "main"], in: origin) == before)
    #expect(
      try gitAnswer(["ls-remote", "origin", "\(reviewNotesOnOrigin)*"], in: checkout).isEmpty)
    #expect(FileManager.default.fileExists(atPath: kept))
  }
}

/// A branch's review that came to its bound has points and no line: they are written, nothing is noted, and the folder goes.
@Test func aKeptReviewWithNoLineIsWrittenAndNotedNowhere() throws {
  try withAKeptReview(line: nil) { checkout, home, origin, kept in
    let said = try send(kept, in: checkout, home: home)
    #expect(try written("kite/a-1", on: origin) == findingFileOfATest)
    #expect(said.contains { $0.contains("1 findings written to \(origin) as ") }, "\(said)")
    #expect(!said.contains { $0.contains("noted") || $0.contains("is kept in") }, "\(said)")
    #expect(
      try gitAnswer(["ls-remote", "origin", "\(reviewNotesOnOrigin)*"], in: checkout).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
}

/// A folder that was not written as it is read, or that would lead outside its findings is refused, and nothing is written.
@Test(
  arguments: [
    ("\"kite\\/a-1\"", "\"kite\\/..\"", "is no finding's id of kite"),
    ("\"proofs\" : [", "\"proofs\" : [\"kite\\/a-1\\/..\\/x\"", "is no path of a proof"),
    ("\"commit\" : \"", "\"commit\" : \"--", "its commit is no whole hash"),
    ("\"fake m ", "\"other m ", "a line of it is none of its reviewer's"),
  ])
func aKeptReviewThatIsWrittenWrongIsRefused(old: String, new: String, why: String) throws {
  try withAKeptReview { checkout, home, origin, kept in
    let manifest = "\(kept)/review.json"
    let text = try String(contentsOfFile: manifest, encoding: .utf8)
    let wrong = text.replacing(old, with: new)
    try #require(wrong != text, "\(text)")
    try write(["review.json": wrong], in: kept)
    let findings = try gitAnswer(["--git-dir", origin, "rev-parse", "main"], in: checkout)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    #expect(error?.description.contains(why) == true, "\(error?.description ?? "")")
    #expect(error?.description.contains(asReviewSendNames(kept)) == true)
    #expect(names(.deleted, error), "\(error?.description ?? "")")
    #expect(try gitAnswer(["--git-dir", origin, "rev-parse", "main"], in: checkout) == findings)
  }
}

/// A folder that a run was ended in the writing of was never whole: the refusal says what becomes of it.
@Test func aKeptReviewThatWasNeverWrittenWholeIsRefused() throws {
  try withAKeptReview { checkout, home, origin, kept in
    let writing = "\(kept).writing"
    try FileManager.default.moveItem(atPath: kept, toPath: writing)
    let before = try gitAnswer(["rev-parse", "main"], in: origin)
    let error = #expect(throws: Refused.self) { try send(writing, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(said.contains("\(asReviewSendNames(writing)) is no kept review"), "\(said)")
    #expect(said.contains("it was never written whole"), "\(said)")
    #expect(names(.deleted, error), "\(said)")
    #expect(try gitAnswer(["rev-parse", "main"], in: origin) == before)
  }
}

/// A folder of another form is sent by the version that wrote it, so its refusal names that one and where its findings stand,
/// and gives no leave to delete it.
@Test func aFolderOfAnotherFormIsLeftToTheVersionThatWroteIt() throws {
  try withAKeptReview(tell: "the points") { checkout, home, origin, kept in
    let text = try String(contentsOfFile: "\(kept)/review.json", encoding: .utf8)
    let other = text.replacing("\"form\" : 1,", with: "\"form\" : 2,").replacing(
      "\"\(oneGateVersion)\"", with: "\"999.0.0\"")
    try write(["review.json": other], in: kept)
    let before = try gitAnswer(["rev-parse", "main"], in: origin)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(said.contains("it is of the form 2, and the form 1 is read"), "\(said)")
    #expect(
      said.hasSuffix(
        "one-gate review send of OneGate 999.0.0, which wrote it, sends it, and its findings can be read under "
          + "\(asReviewSendNames(kept))/findings/"), "\(said)")
    #expect(names(.sentByTheOneThatWroteIt, error), "\(said)")
    #expect(FileManager.default.fileExists(atPath: kept))
    #expect(try gitAnswer(["rev-parse", "main"], in: origin) == before)
  }
}

/// Origin may have the note of a review whose folder holds points to tell, and then nobody makes it again: its refusal has the
/// session looked at first, and says where the points stand.
@Test func aRefusedFolderThatHoldsPointsToTellIsNotDeletedBeforeTheyAreLookedFor() throws {
  try withAKeptReview(tell: "the points") { checkout, home, _, kept in
    let text = try String(contentsOfFile: "\(kept)/review.json", encoding: .utf8)
    let wrong = text.replacing("\"commit\" : \"", with: "\"commit\" : \"--")
    try #require(wrong != text, "\(text)")
    try write(["review.json": wrong], in: kept)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(
      said.hasSuffix(
        "look first whether the session of the repository has the points, which stand in the \"tell\" of "
          + "\(asReviewSendNames(kept))/review.json, and only where it has them, or got them by hand, the folder can be "
          + "deleted"), "\(said)")
    #expect(names(.deletedOnceItsPointsAreTold, error), "\(said)")
  }
}

/// A `review.json` that the system does not let this process read tells nothing of the folder: the machine is to be mended.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"))
func aKeptReviewThatCannotBeReadIsNotSaidToBeDeletable() throws {
  try withAKeptReview { checkout, home, _, kept in
    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: "\(kept)/review.json")
    let error = #expect(throws: NotRead.self) { try send(kept, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(
      said.hasPrefix(
        "\(asReviewSendNames(kept))/review.json was not read, as the system answered Permission denied: "
      ), "\(said)")
    #expect(names(.read, error), "\(said)")
    #expect(FileManager.default.fileExists(atPath: kept))
  }
}

/// The names that OneGate gives, whole and while they are written, and those that another may give a folder of its own.
@Test func aKeptFolderIsKnownByTheNameThatItIsGiven() {
  for answer in ["/reviews/kite/range-abc-fake.txt", "/reviews/kite/plan"] {
    let folder = KeptReview.folder(ofTheReviewAnsweredIn: answer)
    #expect(KeptReview.isNamedAsOne(folder), "\(folder)")
    #expect(KeptReview.isNamedAsOne("\(folder).writing"), "\(folder)")
  }
  for other in [
    "drafts.unsent", ".unsent", "notes.unsent.writing", "a-0123456.unsent", "a-0123456g.unsent",
    "a-01234567.unsent.old", "a-01234567", "-01234567.unsent", "a-01234567.unsent/drafts",
  ] {
    #expect(!KeptReview.isNamedAsOne("/home/\(other)"), "\(other)")
  }
}

/// The finding of a failure is read days after its run, with none of its lines at hand: its mend says where a folder would lie,
/// names no line of the run, and gives the command on the condition that a folder stands there, which may be gone.
@Test func theMendOfAFailureSaysWhereAKeptFolderWouldLie() {
  #expect(
    KeptReview.sentWhereOneStands(in: "kite")
      == "where a folder in which the review was kept stands on the machine that made it, beside the review's answer in "
      + "~/\(reviewsFolderInHome)/kite/, by a name that ends in .unsent, run one-gate review send <that folder> in a "
      + "checkout of kite on that machine")
}

/// A folder given where no checkout tells the repository: its place is written with the name left to be filled in.
@Test func aRefusalOfWhatIsNoKeptFolderLeavesANameThatIsNotKnownToBeFilledIn() {
  let error = #expect(throws: Refused.self) { try KeptReview(at: "/nowhere", of: nil) }
  let said = error?.description ?? ""
  #expect(said.contains("~/\(reviewsFolderInHome)/<repository>/, by a name"), "\(said)")
}

/// A path given by mistake, or a folder that another named as OneGate ends its own names, is of nothing that OneGate wrote, so
/// nobody is told that it can be deleted, but what to give.
@Test(
  arguments: [
    ".", "nowhere.unsent", "README.md", "drafts.unsent", ".unsent", "notes.unsent.writing",
    "form/drafts.unsent",
  ])
func whatIsNoKeptFolderIsNotSaidToBeDeletable(given: String) throws {
  try withAKeptReview { checkout, home, _, _ in
    try write(
      [
        "drafts.unsent/a.txt": "a draft\n", ".unsent/review.json": "{}\n",
        "notes.unsent.writing/a.txt": "a note\n",
        "form/drafts.unsent/review.json": "{\"form\": 2, \"version\": \"1\"}\n",
      ], in: checkout)
    let error = #expect(throws: Refused.self) { try send(given, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(names(.notGiven, error), "\(said)")
    #expect(
      said.hasSuffix(
        "; give the folder in which a review was kept, on the machine that made it, beside the review's answer in "
          + "~/\(reviewsFolderInHome)/kite/, by a name that ends in .unsent"), "\(said)")
  }
}

/// A finding's file that is a link would bring a file of the machine into the repository of findings.
@Test func aKeptFindingThatIsALinkIsRefused() throws {
  try withAKeptReview { checkout, home, _, kept in
    let file = "\(kept)/findings/kite/a-1.md"
    try FileManager.default.removeItem(atPath: file)
    try FileManager.default.createSymbolicLink(atPath: file, withDestinationPath: "/etc/hostname")
    #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
  }
}

/// Where a kept folder may hold a key, written there by hand.
enum PlaceOfAKey: CaseIterable {
  case finding, nameOfAProof, proof, line, message, tell, version
}

/// A key goes to origin from no place of a folder: it is refused before anything is pushed, by its kind and where it stands, and
/// is not told.
@Test(arguments: PlaceOfAKey.allCases)
func aKeptReviewThatHoldsAKeyIsRefused(at place: PlaceOfAKey) throws {
  try withAKeptReview(tell: "the points", proofs: ["proof": "a proof\n"]) {
    checkout, home, origin, kept in
    let findings = "\(kept)/findings/kite"
    func replace(_ old: String, with new: String, in path: String) throws {
      let text = try String(contentsOfFile: "\(kept)/\(path)", encoding: .utf8)
      try #require(text.contains(old), "\(text)")
      try write([path: text.replacing(old, with: new)], in: kept)
    }
    let holding: String
    switch place {
    case .finding:
      try replace("Words.", with: "Words, \(madeUpToken).", in: "findings/kite/a-1.md")
      holding = "findings/kite/a-1.md"
    case .nameOfAProof:
      try FileManager.default.moveItem(
        atPath: "\(findings)/a-1/proof", toPath: "\(findings)/a-1/\(madeUpToken)")
      try replace("a-1\\/proof", with: "a-1\\/\(madeUpToken)", in: "review.json")
      holding = "review.json"
    case .proof:
      try replace("a proof", with: madeUpToken, in: "findings/kite/a-1/proof")
      holding = "findings/kite/a-1/proof"
    case .line:
      try replace("\"fake m ", with: "\"fake \(madeUpToken) ", in: "review.json")
      holding = "review.json"
    case .message:
      try replace("\"message\" : \"a", with: "\"message\" : \"\(madeUpToken)", in: "review.json")
      holding = "review.json"
    case .tell:
      try replace("the points", with: madeUpToken, in: "review.json")
      holding = "review.json"
    case .version:
      // of another form, whose refusal names the version
      try replace("\"form\" : 1,", with: "\"form\" : 2,", in: "review.json")
      try replace("\"\(oneGateVersion)\"", with: "\"\(madeUpToken)\"", in: "review.json")
      holding = "review.json"
    }
    let before = try gitAnswer(["rev-parse", "main"], in: origin)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(said.contains("a GitHub token"), "\(place)")
    #expect(said.contains("\(asReviewSendNames(kept))/\(holding)"), "\(place)")
    #expect(!showsAnyOfTheToken(said), "\(place)")
    #expect(
      names(place == .version ? .deleted : .deletedOnceItsPointsAreTold, error), "\(place)")
    #expect(try gitAnswer(["rev-parse", "main"], in: origin) == before)
    #expect(
      try gitAnswer(["ls-remote", "origin", "\(reviewNotesOnOrigin)*"], in: checkout).isEmpty)
    #expect(try told(by: home) == nil)
  }
}

/// A folder that is a link, or whose review.json is one, is none that OneGate wrote.
@Test(arguments: [false, true])
func aKeptReviewThatIsALinkIsRefused(isTheFolder: Bool) throws {
  try withAKeptReview { checkout, home, _, kept in
    let link = isTheFolder ? "\(home)/link.unsent" : "\(kept)/review.json"
    let file = isTheFolder ? kept : "\(home)/elsewhere.json"
    if !isTheFolder { try FileManager.default.moveItem(atPath: link, toPath: file) }
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: file)
    let error = #expect(throws: Refused.self) {
      try send(isTheFolder ? link : kept, in: checkout, home: home)
    }
    #expect(
      error?.description.contains("\(asReviewSendNames(link)) is a link") == true,
      "\(error?.description ?? "")")
  }
}

/// More than this process could hold.
private let farPastTheMemory: UInt64 = 1 << 40

/// A file of a folder that is far larger than the memory should be is refused by its size, and is not read.
@Test(arguments: ["review.json", "findings/kite/a-1.md", "findings/kite/a-1/proof"])
func aFileOfAKeptReviewPastItsBoundIsRefusedUnread(path: String) throws {
  try withAKeptReview(proofs: ["proof": "a proof\n"]) { checkout, home, _, kept in
    let file = try FileHandle(forUpdating: URL(fileURLWithPath: "\(kept)/\(path)"))
    try file.truncate(atOffset: farPastTheMemory)
    try file.close()
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(said.contains("\(asReviewSendNames(kept))/\(path)"))
    #expect(said.contains(" bytes"), "\(said)")
    #expect(names(.deleted, error), "\(said)")
  }
}

/// A size of which no file system of a test holds a file is past the bound as any other is, and is not added to end the program.
@Test func aSizeIsComparedWithWhatIsLeftBeforeItIsAdded() {
  #expect(sum(of: 3, and: 7, atMost: 10) == 10)
  #expect(sum(of: 3, and: 8, atMost: 10) == nil)
  #expect(sum(of: 10, and: 0, atMost: 10) == 10)
  #expect(sum(of: 1, and: .max, atMost: 10) == nil)
  #expect(sum(of: 1, and: .max, atMost: .max) == nil)
}

/// Findings of which each is as large as one may be are refused by their sizes together, at the first that is past what all may
/// hold, and none of them is read: each file is NUL bytes alone, which a reading refuses as no finding.
@Test func theFindingsOfAKeptReviewPastTheirBoundTogetherAreRefusedUnread() throws {
  let (ofOne, ofAll) = (4 << 20, 64 << 20)
  let first = ofAll / ofOne + 1
  try withAKeptReview(points: Array(repeating: findingFileOfATest, count: first + 1)) {
    checkout, home, _, kept in
    for number in 1...(first + 1) {
      let path = "\(kept)/findings/kite/a-\(number).md"
      let file = try FileHandle(forUpdating: URL(fileURLWithPath: path))
      try file.truncate(atOffset: 0)
      try file.truncate(atOffset: UInt64(ofOne))
      try file.close()
    }
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    let said = error?.description ?? ""
    #expect(
      said.contains(
        "with \(asReviewSendNames(kept))/findings/kite/a-\(first).md its findings hold more than the \(ofAll) bytes"
      ),
      "\(said)")
  }
}

/// More findings, points or proofs than a review has are refused, the number of names before any file is looked at.
@Test(
  arguments: [
    (1, 0, findingsOfAKeptReviewBound, "names \(findingsOfAKeptReviewBound + 1) findings"),
    (1, namesOfProofsBound + 1, 0, "names \(namesOfProofsBound + 1) proofs"),
    (pointsOfFoundBound + 1, 0, 0, "holds more than the \(pointsOfFoundBound) points"),
  ])
func aKeptReviewOfMoreThanAReviewHasIsRefused(
  points: Int, proofs: Int, moreFindings: Int, why: String
) throws {
  try withAKeptReview(points: Array(repeating: findingFileOfATest, count: points)) {
    checkout, home, _, kept in
    func list(_ paths: [String]) -> String {
      paths.map { "\"\($0)\", " }.joined()
    }
    let text = try String(contentsOfFile: "\(kept)/review.json", encoding: .utf8)
    let more = text.replacing(
      "\"findings\" : [", with: "\"findings\" : [" + list((0..<moreFindings).map { "kite/b-\($0)" })
    ).replacing(
      /"proofs" : \[\s*\]/,
      with: "\"proofs\" : [" + list((0..<proofs).map { "kite/a-1/\($0)" }).dropLast(2) + "]")
    try write(["review.json": more], in: kept)
    let error = #expect(throws: Refused.self) { try send(kept, in: checkout, home: home) }
    #expect(error?.description.contains(why) == true, "\(error?.description ?? "")")
  }
}

/// As much as a review may have is sent: a point of the most bytes that its file may hold and what its finding says beside it, as
/// many points as are read, a closing, and proofs of the most bytes.
@Test func aKeptReviewOfAllThatAReviewMayHaveIsSent() throws {
  let line = "A line of the point's text.\n"
  func point(_ bytes: Int) -> String {
    findingFileOfATest + String(repeating: line, count: bytes / line.utf8.count)
  }
  let least = (textsOfPointsBound - proofsBound) / pointsOfFoundBound
  let points =
    [point(proofsBound + (64 << 10))]
    + Array(repeating: point(least), count: pointsOfFoundBound - 1)
  try withAKeptReview(
    points: points, failed: try closed(failedFinding(1, "The first.")),
    proofs: ["proof": String(repeating: "a", count: proofsBound)]
  ) { checkout, home, origin, kept in
    _ = try send(kept, in: checkout, home: home)
    #expect(try written("kite/a-1", on: origin) == points[0])
    #expect(try written("kite/a-\(pointsOfFoundBound)", on: origin) == points[1])
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
}
