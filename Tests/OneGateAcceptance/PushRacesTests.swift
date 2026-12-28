import Foundation
import OneGate
import OneGateFixtures
import Testing

// A push of findings or of a note that another push came before: the other one is made on purpose, by a stand-in of git, once
// the command has fetched and is about to push, or by a hook of origin, while it takes the push.

/// Stands for git and hands every word on to it. A push whose words hold what a folder of the home's `others` is named by is
/// counted there first, in `pushes`, and has the first script of that folder run and deleted before it goes. One whose folder
/// holds `answer-lost` goes through, and ends once as where the connection dropped before origin's answer came.
private let gitWithOthers = """
  #!/bin/sh
  home=${0%/bin/*}
  PATH=$(printf %s "$PATH" | sed "s#$home/bin:##g")
  export PATH
  case " $* " in *" push "*)
    for folder in "$home"/others/*/; do
      case " $* " in *"$(basename "$folder")"*)
        echo pushed >>"$folder/pushes"
        for script in "$folder"*.sh; do
          [ ! -f "$script" ] || { mv "$script" "$folder/begun" && sh "$folder/begun"; break; }
        done
        if rm "$folder/answer-lost" 2>/dev/null; then
          git "$@" || exit
          if [ -f "$folder/after" ]; then sh "$folder/after"; fi
          echo "fatal: the remote end hung up unexpectedly" >&2
          exit 1
        fi ;;
      esac
    done ;;
  esac
  exec git "$@"

  """

/// The words of a push that name the findings' branch, and a note's ref.
enum Pushed: String {
  case findings = "main"
  case note = "commit-review"
}

extension ReviewedRepository {
  /// The first `scripts.count` pushes of `pushed` have each script run before them.
  func others(before pushed: Pushed, _ scripts: [String]) throws {
    try write(["bin/git": gitWithOthers, "others/\(pushed.rawValue)/pushes": ""], in: home)
    try makeExecutable("\(home)/bin/git")
    for (number, script) in scripts.enumerated() {
      try write(["others/\(pushed.rawValue)/\(number).sh": "set -e\n" + script + "\n"], in: home)
    }
  }

  /// The next push of `pushed`, once `others` stand before it, lands and is answered by nothing, and `after` runs then.
  fileprivate func loseTheAnswer(to pushed: Pushed, after script: String = ":") throws {
    try write(
      [
        "others/\(pushed.rawValue)/answer-lost": "",
        "others/\(pushed.rawValue)/after": "set -e\n\(script)\n",
      ], in: home)
  }

  /// How many pushes of `pushed` were begun, once `others` stand before them.
  func pushes(of pushed: Pushed) throws -> Int {
    try String(contentsOfFile: "\(home)/others/\(pushed.rawValue)/pushes", encoding: .utf8)
      .split(separator: "\n").count
  }

  /// A script by which another clone of the findings has `change`, run in it, on origin's main.
  func anotherClone(_ change: String, as message: String) -> String {
    """
    cd "\(folder)/findings"
    git pull --quiet origin main
    \(change)
    git add --all
    git -c user.name=other -c user.email=other@example.com -c commit.gpgsign=false commit --quiet --message "\(message)"
    git push --quiet origin HEAD:main
    """
  }

  fileprivate func finding(_ id: String) throws -> String {
    try ofTheFindings("show", "main:\(id).md")
  }
}

private func openFinding(_ title: String) -> String {
  """
  ---
  state: open
  kind: range
  repository: kite
  reviewer: other
  model: a-model
  reviewed: 1111111..2222222
  point: 1 of 1
  machine: linux-box
  system: linux
  raised: 2026-12-20T10:00:00+0800
  ---
  # \(title)

  The point's words.

  """
}

/// The other push is there before the command's own begins, or comes in between, while origin takes it: what is closed is
/// written over what the other left, and both stand.
@Test(arguments: [false, true])
func aClosingThatAnotherPushCameBeforeIsWrittenOverIt(whileOriginTakesIt: Bool) throws {
  let id = "kite/range-a-other-1"
  try withAReviewedRepository(findings: ["\(id).md": openFinding("Mine")]) { reviewed in
    try write(["another.md": openFinding("Another's")], in: reviewed.home)
    let other = reviewed.anotherClone(
      "cp \"\(reviewed.home)/another.md\" kite/range-b-other-1.md", as: "another")
    if whileOriginTakesIt {
      // once: the hook of the other's own push finds itself gone. Out of the quarantine git holds the push's objects in
      let hook = "\(reviewed.folder)/findings.git/hooks/update"
      try write(
        [
          "findings.git/hooks/update": """
          #!/bin/sh
          rm "\(hook)"
          for name in $(env | sed -n 's/^\\(GIT_[A-Z_]*\\)=.*/\\1/p'); do unset "$name"; done
          \(other)

          """
        ], in: reviewed.folder)
      try makeExecutable(hook)
      try reviewed.others(before: .findings, [])
    } else {
      try reviewed.others(before: .findings, [other])
    }
    let (end, text) = try reviewed.review("close", id, "no-fault", "it holds not")
    #expect(end == .exited(0), "\(text)")
    #expect(text.contains("came first, so what is written there is worked out anew"), "\(text)")
    #expect(try reviewed.finding(id).contains("\noutcome: no-fault\n"))
    #expect(try reviewed.finding("kite/range-b-other-1").contains("Another's"))
    #expect(try reviewed.pushes(of: .findings) == 2)
  }
}

/// What is written is worked out by what then stands: a finding that the other push closed is not closed once more.
@Test func aFindingThatAnotherPushClosedIsNotClosedOnceMore() throws {
  let id = "kite/range-a-other-1"
  let open = openFinding("Mine")
  try withAReviewedRepository(findings: ["\(id).md": open]) { reviewed in
    let closed = open.replacing(
      "state: open", with: "state: closed\noutcome: no-fault\nclosed: 2026-12-21T10:00:00+0800")
    try write(["closed.md": closed], in: reviewed.home)
    try reviewed.others(
      before: .findings,
      [reviewed.anotherClone("cp \"\(reviewed.home)/closed.md\" \(id).md", as: "closed")])
    let (end, text) = try reviewed.review("close", id, "no-fault", "it holds not")
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains("\(id) was closed as no-fault already, at 2026-12-21T10:00:00"), "\(text)")
    #expect(try reviewed.finding(id) == closed.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}

#if os(Linux)
  /// Raises one point with a proof, and counts its reviews in the home's file `reviews`.
  private let raisesAPoint = """
    echo reviewed >>"$home/reviews"
    mkdir "$found/1"; echo true >"$found/1/proof.sh"
    printf '# It breaks\\n\\n## Where\\n\\nkite.txt\\n\\n## What is wrong\\n\\nIt.\\n\\n## How checked\\n\\nRead.\\n\\n## Proof\\n\\nIt.\\n' \
      >"$found/1.md"
    echo 'Points raised: 1'
    """

  /// `work` is given a commit that waits for the review of its range.
  private func withARange(_ work: (_ reviewed: ReviewedRepository, _ tip: String) throws -> Void)
    throws
  {
    try withAReviewedRepository { reviewed in
      let start = try reviewed.review("range")
      try #require(start.end == .exited(0), "\(start.text)")
      try work(reviewed, try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite"))
    }
  }

  extension ReviewedRepository {
    fileprivate func reviewsHad() throws -> Int {
      try String(contentsOfFile: "\(home)/reviews", encoding: .utf8).split(separator: "\n").count
    }

    /// A script by which another machine has a line of the reviewer's noted on `commit` first.
    fileprivate func anotherNote(_ line: String, on commit: String) -> String {
      "git --git-dir \"\(folder)/kite.git\" -c user.name=other -c user.email=other@example.com notes "
        + "--ref refs/notes/commit-review/fake append --message \"\(line)\" \(commit)"
    }
  }

  /// The findings and then the note each lose the race once: the one review of the range is all that is needed, and what the
  /// others pushed stands beside what it gave.
  @Test func aReviewWhoseTwoPushesLostTheRaceIsNotThrownAway() throws {
    try withARange { reviewed, tip in
      try reviewed.others(
        before: .findings, [reviewed.anotherClone("echo x >another.txt", as: "another")])
      try reviewed.others(
        before: .note, [reviewed.anotherNote("fake a-model plan another", on: tip)])
      let (end, text) = try reviewed.review("range", by: raisesAPoint)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.reviewsHad() == 1)
      let id = "kite/range-\(tip.prefix(12))-fake-1"
      #expect(try reviewed.finding(id).contains("It breaks"))
      #expect(try reviewed.ofTheFindings("show", "main:\(id)/proof.sh") == "true")
      #expect(try reviewed.ofTheFindings("show", "main:another.txt") == "x")
      let noted = try reviewed.noted(on: tip).filter { !$0.isEmpty }
      #expect(noted.first == "fake a-model plan another")
      #expect(noted.count == 2, "\(noted)")
      #expect(noted.last?.hasSuffix(" 1") == true, "\(noted)")
      #expect(text.contains("came first, so the note is written over what it holds now"), "\(text)")
    }
  }

  /// Origin takes each push and git hears no answer: the change is on origin, so nothing is written twice, though another
  /// push came after it and stands on it.
  @Test(arguments: [false, true])
  func aPushThatLandedAndWhoseAnswerWasLostIsNotMadeAgain(anotherComesAfter: Bool) throws {
    try withARange { reviewed, tip in
      try reviewed.others(before: .findings, [])
      try reviewed.others(before: .note, [])
      try reviewed.loseTheAnswer(
        to: .findings,
        after: anotherComesAfter ? reviewed.anotherClone("echo x >another.txt", as: "another") : ":"
      )
      try reviewed.loseTheAnswer(
        to: .note,
        after: anotherComesAfter ? reviewed.anotherNote("fake a-model plan another", on: tip) : ":")
      let (end, text) = try reviewed.review("range", by: raisesAPoint)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.idsOfTheFindings() == ["kite/range-\(tip.prefix(12))-fake-1"])
      let ranges = try reviewed.noted(on: tip).filter { $0.contains(" range ") }
      #expect(ranges.count == 1, "\(ranges)")
      #expect(ranges.first?.hasSuffix(" 1") == true, "\(ranges)")
      #expect(try reviewed.pushes(of: .findings) == 1)
      #expect(try reviewed.pushes(of: .note) == 1)
      #expect(
        text.contains("so the push that brought it is done, though git push ended"), "\(text)")
    }
  }

  /// Origin takes the points and answers nothing after: whether they are there is not known, so the range is not noted as
  /// failed, and the next review of it finds them and notes them, with no reviewer started again.
  @Test func pointsWhosePushEndedWithOriginGoneAreNotedByTheNextReview() throws {
    try withARange { reviewed, tip in
      let (origin, gone) = ("\(reviewed.folder)/findings.git", "\(reviewed.folder)/gone.git")
      try reviewed.others(before: .findings, [])
      try reviewed.loseTheAnswer(to: .findings, after: "mv \"\(origin)\" \"\(gone)\"")
      let first = try reviewed.review("range", by: raisesAPoint)
      try FileManager.default.moveItem(atPath: gone, toPath: origin)
      #expect(first.end == .exited(1), "\(first.text)")
      #expect(
        first.text.contains("unless origin took it all the same, which is not known"),
        "\(first.text)")
      #expect(try reviewed.noted(on: tip) == [])
      let next = try reviewed.review("range", by: raisesAPoint)
      #expect(next.end == .exited(0), "\(next.text)")
      #expect(try reviewed.reviewsHad() == 1)
      #expect(try reviewed.idsOfTheFindings() == ["kite/range-\(tip.prefix(12))-fake-1"])
      #expect(try reviewed.noted(on: tip).last?.hasSuffix(" 1") == true)
    }
  }

  /// Others' pushes come first many times in a row, as where one closes findings one by one for minutes: each change is tried
  /// again until it lands, and what is said of it is the first loss and how it ended, not a line for each.
  @Test func aPushThatLostSevenRacesInARowLandsAtTheEighth() throws {
    try withARange { reviewed, tip in
      try reviewed.others(
        before: .findings,
        (1...7).map { reviewed.anotherClone("echo \($0) >another.txt", as: "another") })
      try reviewed.others(
        before: .note,
        (1...7).map { reviewed.anotherNote("fake a-model plan another-\($0)", on: tip) })
      let (end, text) = try reviewed.review("range", by: raisesAPoint)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.reviewsHad() == 1)
      #expect(try reviewed.pushes(of: .findings) == 8)
      #expect(try reviewed.pushes(of: .note) == 8)
      #expect(try reviewed.idsOfTheFindings() == ["kite/range-\(tip.prefix(12))-fake-1"])
      #expect(try reviewed.noted(on: tip).filter { $0.contains(" range ") }.count == 1)
      let lines = text.split(separator: "\n")
      #expect(lines.filter { $0.contains("came first, so") }.count == 2, "\(text)")
      #expect(text.contains("the findings' change is pushed at try 8, after "), "\(text)")
      #expect(text.contains("the note is pushed at try 8, after "), "\(text)")
    }
  }
#endif

/// Another machine notes a baseline between the look and the push. The two are told apart by the notes: at one commit in one ref the
/// first push has it, and else both lines stand and that of the earlier commit counts, or at one commit the first by its reviewer's
/// name. The command says whose counts, and is refused where that is not its own.
@Test(
  arguments: [
    (
      "fake", true, true, 1,
      "no baseline is noted here, as another was noted at the same time: the baseline of fake"
    ),
    (
      "fake", false, true, 1,
      "counts for nothing, as another was noted at the same time: the baseline of fake"
    ),
    (
      "another", true, true, 1,
      "counts for nothing, as another was noted at the same time: the baseline of another"
    ),
    ("other", true, true, 0, "is read whole once as it stands at "),
    ("another", true, false, 0, "is read whole once as it stands at "),
  ] as [(String, Bool, Bool, Int32, String)])
func ofTwoBaselinesNotedAtTheSameTimeOneCounts(
  by other: String, atTheTip: Bool, oursIsAtTheTip: Bool, status: Int32, said: String
) throws {
  try withAReviewedRepository { reviewed in
    let first = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
    let tip = try reviewed.pushed(["a.txt": "a\n"], "More")
    let (theirs, ours) = (atTheTip ? tip : first, oursIsAtTheTip ? tip : first)
    let line = "\(other) a-model baseline \(theirs)"
    try reviewed.others(
      before: .note,
      [
        """
        git --git-dir "\(reviewed.folder)/kite.git" -c user.name=other -c user.email=other@example.com \
          notes --ref refs/notes/commit-review/\(other) append --message "\(line)" \(theirs)
        """
      ])
    let (end, text) = try reviewed.review("baseline", "--reviewer", "fake", ours)
    #expect(end == .exited(status), "\(text)")
    #expect(text.contains(said), "\(text)")
    #expect(try reviewed.noted(on: theirs, by: other).contains(line), "\(text)")
    #expect(try reviewed.noted(on: ours) == ["fake a-model baseline \(ours)"], "\(text)")
    // once more where the other line came into the same ref, on another commit
    #expect(
      try reviewed.pushes(of: .note) == (other == "fake" && theirs != ours ? 2 : 1), "\(text)")
  }
}

#if os(Linux)
  /// Keeps origin from taking any push of the findings, as it refuses one for a reason of its own.
  private func refuseTheFindings(of reviewed: ReviewedRepository) throws {
    try write(
      ["findings.git/hooks/update": "#!/bin/sh\necho 'not today' >&2\nexit 1\n"],
      in: reviewed.folder)
    try makeExecutable("\(reviewed.folder)/findings.git/hooks/update")
  }

  extension ReviewedRepository {
    /// Has origin refuse the next push of the findings for a reason of its own, and take each after it.
    func refuseTheFindingsOnce() throws {
      let hook = "findings.git/hooks/update"
      try write([hook: "#!/bin/sh\nrm \"$0\"\necho 'not now' >&2\nexit 1\n"], in: folder)
      try makeExecutable("\(folder)/\(hook)")
    }

    /// Whether origin has refused that push.
    func hasRefusedTheFindings() -> Bool {
      !FileManager.default.fileExists(atPath: "\(folder)/findings.git/hooks/update")
    }
  }

  private func takeTheFindingsAgain(of reviewed: ReviewedRepository) throws {
    try FileManager.default.removeItem(atPath: "\(reviewed.folder)/findings.git/hooks/update")
  }

  extension ReviewedRepository {
    /// The finding `id` made open again on origin, as one that an earlier version left.
    fileprivate func reopen(_ id: String) throws {
      let seed = "\(folder)/reopen"
      try git(["clone", "--quiet", "\(folder)/findings.git", seed], in: folder)
      let file = try String(contentsOfFile: "\(seed)/\(id).md", encoding: .utf8)
      try write(["\(id).md": file.replacing("state: closed", with: "state: open")], in: seed)
      try commit("reopened", in: seed)
      try git(["push", "--quiet", "origin", "main"], in: seed)
    }

    /// The folders that keep a review of kite, by their paths.
    func keptReviews() throws -> [String] {
      let folder = "\(home)/.cache/one-gate/reviews/kite"
      return try FileManager.default.contentsOfDirectory(atPath: folder)
        .filter { $0.hasSuffix(".unsent") }.sorted().map { "\(folder)/\($0)" }
    }

    /// `one-gate review send`, by a reviewer that records it where one is started.
    fileprivate func sent(_ folder: String) throws -> (end: End, text: String) {
      try review("send", folder, by: "echo asked >>\"$home/asked\"; exit 9")
    }
  }

  /// A review whose findings origin did not take is kept whole, its run names the folder and the command, and
  /// `review send` writes the findings, their proofs and the note with no reviewer started. Sent twice, the second says that
  /// origin has its end.
  @Test(arguments: [false, true])
  func aReviewThatWasNotSentIsKeptAndSentByOneCommand(isOfABranch: Bool) throws {
    try withARange { reviewed, landed in
      var tip = landed
      let ran: (end: End, text: String)
      if isOfABranch {
        try git(["switch", "--quiet", "--create", "kites"], in: reviewed.checkout)
        tip = try reviewed.committed(["b.txt": "b\n"], "A branch")
        try git(["push", "--quiet", "origin", "kites"], in: reviewed.checkout)
        try refuseTheFindings(of: reviewed)
        try write(["task.txt": "Add a kite\n"], in: reviewed.home)
        ran = try reviewed.started(
          [
            "sh", "-c", "exec \"$0\" review branch kites < \"$1\"",
            try besideTheTests("one-gate"), "\(reviewed.home)/task.txt",
          ], by: raisesAPoint)
      } else {
        let start = try gitAnswer(["rev-parse", "\(tip)^"], in: reviewed.checkout)
        try refuseTheFindings(of: reviewed)
        ran = try reviewed.review(
          "one", "--reviewer", "fake", "range", "\(start)..\(tip)", by: raisesAPoint)
      }
      #expect(ran.end == .exited(75), "\(ran.text)")
      let kept = try reviewed.keptReviews()
      try #require(kept.count == 1, "\(ran.text)")
      let last = ran.text.split(separator: "\n").suffix(4).joined(separator: "\n")
      #expect(
        last.contains("run one-gate review send \(kept[0]) in a checkout of kite"), "\(ran.text)")
      #expect(try reviewed.noted(on: tip).allSatisfy { !$0.contains(" range ") }, "\(ran.text)")

      let copy = "\(reviewed.home)/a-copy.unsent"
      try FileManager.default.copyItem(atPath: kept[0], toPath: copy)
      try takeTheFindingsAgain(of: reviewed)
      let (end, text) = try reviewed.sent(kept[0])
      #expect(end == .exited(0), "\(text)")
      let id = "kite/range-\(tip.prefix(12))-fake-1"
      #expect(try reviewed.idsOfTheFindings() == [id], "\(text)")
      #expect(try reviewed.ofTheFindings("show", "main:\(id)/proof.sh") == "true")
      #expect(try reviewed.noted(on: tip).contains { $0.contains(" range ") && $0.hasSuffix(" 1") })
      #expect(try reviewed.keptReviews() == [], "\(text)")
      #expect(try reviewed.lines(of: "asked") == [], "\(text)")

      let findings = try reviewed.ofTheFindings("rev-parse", "main")
      let again = try reviewed.sent(copy)
      #expect(again.end == .exited(0), "\(again.text)")
      #expect(
        again.text.contains("nothing was to be sent, as origin has the end of that review already"),
        "\(again.text)")
      #expect(!FileManager.default.fileExists(atPath: copy))
      #expect(try reviewed.ofTheFindings("rev-parse", "main") == findings)
      #expect(try reviewed.noted(on: tip).filter { $0.contains(" range ") }.count == 1)
    }
  }

  /// A failure whose commit another reviewer has read since, and that no later range holds, is closed the next time that
  /// findings of the repository are written: by a review, and by a closing.
  @Test(arguments: [false, true])
  func aStandingFailureOfACommitThatIsReviewedIsClosedByTheNextWriting(isByAClosing: Bool) throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.add(reviewer: "other", atOnce: 1)
      let tip = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let failed = try reviewed.review("range", "--reviewer", "fake", by: "exit 9")
      try #require(failed.end == .exited(1), "\(failed.text)")
      let id = "kite/failed-range-\(tip.prefix(12))-fake"
      try #require(try reviewed.idsOfTheFindings() == [id], "\(failed.text)")
      // another's end, written by no run that would close the failure
      try reviewed.note("other a-model range \(start)..\(tip) 0", on: tip, by: "other")
      _ = try reviewed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 3)
      let next = try reviewed.review(
        "range", "--reviewer", "fake",
        by: "printf '# It breaks\\n\\nWhere: reed.txt\\n' >\"$found/1.md\"; echo 'Points raised: 1'"
      )
      try #require(next.end == .exited(0), "\(next.text)")
      if isByAClosing {
        let point = try #require(try reviewed.idsOfTheFindings().first { $0.contains("/range-") })
        // as an earlier version left it
        try reviewed.reopen(id)
        let closing = try reviewed.review("close", point, "no-fault", "it holds not")
        try #require(closing.end == .exited(0), "\(closing.text)")
        #expect(
          closing.text.contains(
            "closed as reviewed, their last commits being reviewed by now: \(id)"),
          "\(closing.text)")
      } else {
        #expect(
          next.text.contains("closed as reviewed, their last commits being reviewed by now: \(id)"),
          "\(next.text)")
      }
      let file = try reviewed.ofTheFindings("show", "main:\(id).md")
      #expect(file.contains("outcome: reviewed \(start)..\(tip)"), "\(file)")
    }
  }

  /// Origin refuses the findings once and takes the failure that is written in their place: the review has that end alone, so
  /// nothing is kept and the run gives no command to send it, which would give the review a second end. The finding, written
  /// before that is known, gives the command for a folder that stands, and names none.
  @Test func aReviewWhoseFailureGotToOriginKeepsNothingToBeSent() throws {
    try withARange { reviewed, tip in
      try reviewed.refuseTheFindingsOnce()
      let (end, text) = try reviewed.review("range", by: raisesAPoint)
      #expect(end == .exited(1), "\(text)")
      try #require(reviewed.hasRefusedTheFindings(), "\(text)")
      let noted = try reviewed.noted(on: tip).filter { $0.contains(" range ") }
      try #require(noted.count == 1, "\(noted)")
      #expect(noted[0].contains(" failed at "), "\(noted)")
      let failed = "kite/failed-range-\(tip.prefix(12))-fake"
      #expect(try reviewed.idsOfTheFindings() == [failed], "\(text)")
      let finding = try reviewed.finding(failed)
      #expect(finding.contains("not now"), "\(finding)")
      #expect(
        finding.contains(
          "where a folder in which the review was kept stands on the machine that made it, beside the review's answer in "
            + "~/\(reviewsFolderInHome)/kite/, by a name that ends in .unsent, run one-gate review send <that folder> in a "
            + "checkout of kite on that machine"), "\(finding)")
      #expect(!finding.contains("last line"), "\(finding)")
      #expect(!finding.contains(/-[0-9a-f]{8}\.unsent/), "\(finding)")
      #expect(try reviewed.keptReviews() == [], "\(text)")
      #expect(!text.contains("review send"), "\(text)")
    }
  }

  /// Origin takes the finding of the failure and not its note, so the review has no end there: what it found stays, and a
  /// line of the run names the folder. Sent once origin takes notes again, it writes the points and a finished end. The
  /// failure's finding stands open then, as the notes were read before that end was among them, and the next writing closes
  /// it: a closing of another finding, or a later review with no point.
  @Test(arguments: [false, true])
  func aReviewWhoseFailureIsNotNotedStaysToBeSent(theNextIsAClosing: Bool) throws {
    try withARange { reviewed, tip in
      try reviewed.refuseTheFindingsOnce()
      let hook = "kite.git/hooks/pre-receive"
      try write([hook: "#!/bin/sh\nexit 1\n"], in: reviewed.folder)
      try makeExecutable("\(reviewed.folder)/\(hook)")
      let (end, text) = try reviewed.review("range", by: raisesAPoint)
      #expect(end == .exited(1), "\(text)")
      let kept = try reviewed.keptReviews()
      try #require(kept.count == 1, "\(text)")
      #expect(text.contains("run one-gate review send \(kept[0]) in a checkout of kite"), "\(text)")
      #expect(try reviewed.noted(on: tip).allSatisfy { !$0.contains(" range ") }, "\(text)")
      try #require(reviewed.hasRefusedTheFindings(), "\(text)")
      let failed = "kite/failed-range-\(tip.prefix(12))-fake"
      try #require(try reviewed.idsOfTheFindings() == [failed], "\(text)")

      try FileManager.default.removeItem(atPath: "\(reviewed.folder)/\(hook)")
      let sent = try reviewed.sent(kept[0])
      #expect(sent.end == .exited(0), "\(sent.text)")
      let point = "kite/range-\(tip.prefix(12))-fake-1"
      #expect(try Set(reviewed.idsOfTheFindings()) == [failed, point], "\(sent.text)")
      let noted = try reviewed.noted(on: tip).filter { $0.contains(" range ") }
      try #require(noted.count == 1, "\(noted)")
      #expect(noted[0].hasSuffix(" 1"), "\(noted)")
      #expect(try reviewed.keptReviews() == [], "\(sent.text)")
      #expect(try reviewed.finding(failed).contains("state: open"), "\(sent.text)")

      let next: (end: End, text: String)
      if theNextIsAClosing {
        next = try reviewed.review("close", point, "no-fault", "it holds not")
      } else {
        _ = try reviewed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 3)
        next = try reviewed.review("range", by: "echo 'Points raised: 0'")
      }
      #expect(next.end == .exited(0), "\(next.text)")
      #expect(
        next.text.contains(
          "closed as reviewed, their last commits being reviewed by now: \(failed)"), "\(next.text)"
      )
      let closed = try reviewed.finding(failed)
      #expect(closed.contains("state: closed"), "\(closed)")
      #expect(closed.contains("outcome: reviewed "), "\(closed)")
    }
  }

  /// The other order: a failure that was kept is sent after another reviewer has read its commit, in a longer range: none
  /// is raised.
  @Test func aKeptFailureOfACommitThatIsReviewedByThenIsNotRaised() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let tip = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      try refuseTheFindings(of: reviewed)
      let ran = try reviewed.review("range", by: "exit 9")
      let kept = try reviewed.keptReviews()
      try #require(kept.count == 1, "\(ran.text)")
      try takeTheFindingsAgain(of: reviewed)
      let later = try reviewed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 3)
      try reviewed.note("other a-model range \(start)..\(later) 0", on: later, by: "other")
      let (end, text) = try reviewed.sent(kept[0])
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.idsOfTheFindings() == [], "\(text)")
      #expect(text.contains("kite/failed-range-\(tip.prefix(12))-fake is not raised"), "\(text)")
      #expect(try reviewed.keptReviews() == [], "\(text)")
    }
  }

  /// A run that a signal ends between its reviewer's answer and its push loses nothing.
  @Test func aRunEndedByASignalBeforeItsPushKeepsWhatItWasToWrite() throws {
    try withARange { reviewed, tip in
      // the script is a child of the stand-in of git, itself one of the program
      try reviewed.others(
        before: .findings,
        [
          "p=$PPID; while [ $p -gt 1 ] && [ \"$(cat /proc/$p/comm)\" != one-gate ]; do p=$(cut -d' ' -f4 /proc/$p/stat); done; "
            + "kill -TERM $p; sleep 30"
        ])
      let ran = try reviewed.review("range", by: raisesAPoint)
      #expect(ran.end == .exited(143), "\(ran.text)")
      let kept = try reviewed.keptReviews()
      try #require(kept.count == 1, "\(ran.text)")
      #expect(ran.text.contains("run one-gate review send \(kept[0])"), "\(ran.text)")
      #expect(try reviewed.idsOfTheFindings() == [])
      let (end, text) = try reviewed.sent(kept[0])
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.idsOfTheFindings() == ["kite/range-\(tip.prefix(12))-fake-1"], "\(text)")
      #expect(try reviewed.noted(on: tip).contains { $0.hasSuffix(" 1") }, "\(text)")
      #expect(try reviewed.lines(of: "asked") == [], "\(text)")
    }
  }

  /// A plan's note that did not get there is sent too, and the session is told its points then.
  @Test func aPlansNoteThatWasNotSentIsSentAndItsPointsAreTold() throws {
    try withAReviewedRepository { reviewed in
      let plan = try reviewed.pushed(["plans/kites.md": "# Kites\n"], "Plan the kites")
      let hook = "\(reviewed.folder)/kite.git/hooks/pre-receive"
      try write(["kite.git/hooks/pre-receive": "#!/bin/sh\nexit 1\n"], in: reviewed.folder)
      try makeExecutable(hook)
      let ran = try reviewed.review(
        "one", "--reviewer", "fake", "plan", plan,
        by: "printf '### 1. A\\n\\nIt.\\n\\nPoints raised: 1\\n'")
      #expect(ran.end == .exited(75), "\(ran.text)")
      let kept = try reviewed.keptReviews()
      try #require(kept.count == 1, "\(ran.text)")
      try FileManager.default.removeItem(atPath: hook)
      let (end, text) = try reviewed.sent(kept[0])
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.noted(on: plan).contains { $0.hasSuffix(" 1") }, "\(text)")
      let told = try String(contentsOfFile: "\(reviewed.home)/told", encoding: .utf8)
      #expect(told.contains("### 1. A"), "\(told)")
      #expect(try reviewed.keptReviews() == [], "\(text)")
    }
  }
#endif
