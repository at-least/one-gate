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
/// there whose one point is numbered 1.
private func withAKeptReview(
  standing: [String: String] = [:], points: [String] = [findingFileOfATest], failed: String? = nil,
  line: String = "fake m range TIP..TIP 1", tell: String? = nil, proofs: [String: String] = [:],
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
      in: "\(home)/kite.unsent", repository: "kite", reviewer: "fake", commit: tip,
      lines: [line.replacing("TIP", with: tip)],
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

/// What a finished review closed is closed as it stands by now: a later failure keeps its own words.
@Test func aKeptClosingClosesWhatStandsThereAndWritesNoOlderTextOverIt() throws {
  let later = failedFinding(3, "The third, which says more.")
  try withAKeptReview(
    standing: ["\(failedIdOfATest).md": later],
    failed: try closed(failedFinding(1, "The first."))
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

/// Nor does a kept finding of another kind that is closed close a failed review's.
@Test func aKeptClosingOfAnotherKindClosesNoFailedReview() throws {
  let failed = failedFinding(1, "The first.")
  try withAKeptReview(
    standing: ["\(failedIdOfATest).md": failed],
    failed: try closed(failedFinding(1, "The first.", kind: "range"))
  ) { checkout, home, origin, kept in
    _ = try send(kept, in: checkout, home: home)
    #expect(try written(failedIdOfATest, on: origin) == failed)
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

/// Points that did not reach the session stay in their folder, whichever sending noted them, and are told by the next one.
@Test func pointsThatWereNotTakenStayAndAreToldByTheNextSending() throws {
  try withAKeptReview(points: [], line: lineOfAPlan, tell: "the points") {
    checkout, home, _, kept in
    try write(["tell-ends-with": "\(nothingWasSent)"], in: home)
    for _ in 1...2 {
      let error = #expect(throws: PointsNotTold.self) { try send(kept, in: checkout, home: home) }
      #expect(
        error?.description.contains("\(asReviewSendNames(kept))/review.json") == true,
        "\(error?.description ?? "")")
    }
    try FileManager.default.removeItem(atPath: "\(home)/told")
    try write(["tell-ends-with": "0"], in: home)
    _ = try send(kept, in: checkout, home: home)
    #expect(try told(by: home) == "the points")
    #expect(!FileManager.default.fileExists(atPath: kept))
  }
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

/// A folder of another form, that was not written as it is read, or that would lead outside its findings is
/// refused, and nothing is written.
@Test(
  arguments: [
    ("\"form\" : 1,", "\"form\" : 2,", "it is of the form 2, and the form 1 is read; OneGate "),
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
    #expect(try gitAnswer(["--git-dir", origin, "rev-parse", "main"], in: checkout) == findings)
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
