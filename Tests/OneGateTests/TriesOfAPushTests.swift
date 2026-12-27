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
        // the lock of the clone is let go between two tries, so that another of this machine gets its turn
        clock: ClockOfATest().clock(eachPauseTaking: .seconds(25)) {
          let free = try attemptInOneLog(
            ["flock", "--nonblock", "\(home)/\(findingsCloneInHome).lock", "true"])
          #expect(free.end == .exited(0))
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

/// A checkout of `kite` with its origin, a home whose machine's file gives the findings and a reviewer, and a review kept
/// there whose one point is numbered 1.
private func withAKeptReview(
  standing: [String: String] = [:], points: [String] = [findingFileOfATest],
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
         "range-prompt": "/r", "quota-spent": "q", "tell": ["t", "{repository}", "{message}"], "at-once": 1}]}

        """
      ], in: home)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    let kept = try KeptReview.keep(
      in: "\(home)/kite.unsent", repository: "kite", reviewer: "fake", commit: tip,
      lines: ["fake m range \(tip)..\(tip) 1"],
      change: ChangeOfFindings(
        try points.enumerated().map { index, file in
          try #require(Finding(id: "kite/a-\(index + 1)", file: file))
        }, message: "a"))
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
    #expect(said.last?.contains("run one-gate review send \(kept)") == true, "\(said)")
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
    #expect(error?.description.contains(kept) == true)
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
