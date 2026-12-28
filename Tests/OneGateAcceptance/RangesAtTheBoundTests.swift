import Foundation
import OneGate
import OneGateFixtures
import Testing

// Reviews of ranges that OneGate ends at their bound, by the stand-ins of ReviewedRepository, with a bound of seconds.

#if os(Linux)
  /// Seconds that a review has here: enough for a stand-in to write its points in, on a machine that is busy too.
  private let bound = "8"

  /// Writes two points, one with a proof, and a file that is no point, and then says and does nothing more.
  private let writesTwoPointsAndWaits = """
    echo "$who begun" >>"$home/order"
    printf '# It breaks\\n\\nWhere: kite.txt\\n' >"$found/1.md"; mkdir "$found/1"; echo 'exit 1' >"$found/1/proof.sh"
    printf '# It leaks\\n\\nWhere: kite.txt\\n' >"$found/2.md"
    printf 'half a po' >"$found/3.md"
    sleep 900
    """

  /// Finds nothing, once it has kept the titles that it was given.
  private let findsNothingNew = """
    echo "$who begun" >>"$home/order"
    if [ -n "$range" ] && [ -f "$range/raised.txt" ]; then cat "$range/raised.txt" >>"$home/raised"; fi
    echo 'Points raised: 0'
    """

  private let ofTheBound =
    ": OneGate ended the review at its bound of 0 minutes, before the range was read whole"

  extension ReviewedRepository {
    /// The timer's run, each review of which has `bound`.
    fileprivate func waitingWithTheBound(by script: String) throws -> (end: End, text: String) {
      try started(
        [try besideTheTests("interrupted-gate"), "reviews-waiting", folder, bound, "900"],
        by: script)
    }

    /// The range named, or the next one, due or not, as one that a command by hand or another machine's asks for.
    fileprivate func rangeWithTheBound(_ range: String? = nil, by script: String) throws -> (
      end: End, text: String
    ) {
      try started(
        [try besideTheTests("interrupted-gate"), "range-with-a-bound", bound]
          + (range.map { [$0] } ?? []), by: script)
    }

    /// The finding of the id, as its file stands on origin.
    fileprivate func finding(_ id: String) throws -> String {
      try ofTheFindings("show", "main:\(id).md")
    }

    fileprivate func isOpen(_ id: String) throws -> Bool {
      try finding(id).hasPrefix("---\nstate: open\n")
    }

    /// The commit of `fake`'s notes, as origin has them.
    fileprivate func commitOfTheNotes() throws -> String {
      try gitAnswer(
        ["--git-dir", "\(folder)/kite.git", "rev-parse", "refs/notes/commit-review/fake"],
        in: folder)
    }

    /// A script by which another machine notes `line` on origin.
    fileprivate func noting(_ line: String, on commit: String) -> String {
      """
      git --git-dir "\(folder)/kite.git" -c user.name=other -c user.email=other@example.com notes \\
        --ref refs/notes/commit-review/fake append --message "\(line)" \(commit)
      """
    }

    /// From now on each git is `script` first, which finds the real one in `$git` and the home in `$home`.
    fileprivate func wrapGit(_ script: String) throws {
      let git = try answer(["sh", "-c", "command -v git"], in: home)
        .trimmingCharacters(in: .newlines)
      try write(
        ["bin/git": "#!/bin/sh\nhome=${0%/bin/*}\ngit=\(git)\n\(script)\nexec \"$git\" \"$@\"\n"],
        in: home)
      try makeExecutable("\(home)/bin/git")
    }

    /// Origin's notes of `fake` as they were at `commit`, as of a run that ended before its push of them.
    fileprivate func setTheNotes(to commit: String) throws {
      try git(
        [
          "--git-dir", "\(folder)/kite.git", "update-ref", "refs/notes/commit-review/fake", commit,
        ], in: folder)
    }
  }

  /// The points that a review had written by its bound are kept, and the same run reviews its commits in halves, whose
  /// reviewer is told the titles. The last of them closes the failed finding, and none is noted as finished for the points kept.
  @Test func aRangeThatComesToItsBoundKeepsItsPointsAndIsReviewedInHalves() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let commits = try reviewed.pushed(commits: 5, daysAgo: 3)
      let (end, text) = try reviewed.waitingWithTheBound(
        by: """
          if [ ! -f "$home/order" ]; then \(writesTwoPointsAndWaits); fi
          \(findsNothingNew)
          """)
      #expect(end == .exited(1), "\(text)")
      let lines = try commits.map { try reviewed.ranges(on: [$0]) }
      let words = "fake a-model range \(start)..\(commits[4]) failed at "
      #expect(lines[1] == ["fake a-model range \(start)..\(commits[1]) 0"], "\(text)")
      #expect(lines[3] == ["fake a-model range \(commits[1])..\(commits[3]) 0"], "\(text)")
      let last = lines[4]
      #expect(last.count == 2, "\(last)")
      let line = try #require(last.first)
      #expect(line.hasPrefix(words), "\(line)")
      #expect(line.hasSuffix(ofTheBound), "\(line)")
      #expect(last.last == "fake a-model range \(commits[3])..\(commits[4]) 0")
      #expect(text.contains(" so until that commit is reviewed each range holds 2 at"))

      let tip = commits[4].prefix(12)
      let failed = "kite/failed-range-\(tip)-fake"
      let points = [1, 2].map { "kite/bound-range-\(tip)-fake-\($0)" }
      #expect(try reviewed.idsOfTheFindings() == points + [failed], "\(text)")
      for id in points + [failed] {
        #expect(try reviewed.finding(id).contains("\nbound-minutes: 0\nnote: \(line)\n"))
        #expect(try reviewed.isOpen(id) == (id != failed))
      }
      let first = try reviewed.finding(points[0])
      #expect(first.contains("- `\(points[0])/proof.sh`"), "\(first)")
      #expect(first.contains("Left out of the answer: found/3.md begins with no title"), "\(first)")
      #expect(
        try reviewed.ofTheFindings("show", "main:\(points[0])/proof.sh") == "exit 1", "\(text)")
      #expect(
        try reviewed.lines(of: "raised")
          == Array(repeating: ["It breaks", "It leaks"], count: 3).flatMap { $0 }, "\(text)")
    }
  }

  /// Only OneGate's own bound is such an end: a signal, a stop of the sandbox's unit, whose status is a signal's, and a limit of
  /// the reviewer's own program are failures of which nothing is kept.
  @Test(arguments: [
    "kill -KILL $$", "kill -TERM $$", "exit 143", "exit 137", "exit 124", "exit 255",
  ])
  func anotherEndThanTheBoundIsAFailureThatKeepsNothing(ends: String) throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let commits = try reviewed.pushed(commits: 2)
      let (end, text) = try reviewed.review(
        "range", by: writesTwoPointsAndWaits.replacing("sleep 900", with: ends))
      #expect(end == .exited(1), "\(text)")
      let noted = try reviewed.ranges(on: commits)
      try #require(noted.count == 1, "\(noted)")
      #expect(noted[0].contains(": the reviewer ended with "), "\(noted)")
      let failed = "kite/failed-range-\(commits[1].prefix(12))-fake"
      #expect(try reviewed.idsOfTheFindings() == [failed], "\(text)")
      #expect(try !reviewed.finding(failed).contains("bound-minutes"), "\(text)")
    }
  }

  /// Points that hold a value the reviewer was given are kept nowhere, and the end is one at the bound all the same, or the
  /// range would run to it again.
  @Test func anEndAtTheBoundWhosePointsCannotBeKeptIsStillOne() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let file = "\(reviewed.home)/\(machineFile)"
      let machine = try String(contentsOfFile: file, encoding: .utf8)
      try write(
        [
          machineFile: machine.replacing(
            "\"environment\": {}", with: "\"environment\": {\"A_KEY\": \"KITES_KEY\"}")
        ], in: reviewed.home)
      let key = "the-value-of-the-key"
      let given = ReviewedRepository(
        checkout: reviewed.checkout, home: reviewed.home,
        environment: reviewed.environment.merging(["KITES_KEY": key]) { $1 })
      let commits = try reviewed.pushed(commits: 2)
      let (end, text) = try given.rangeWithTheBound(
        by: "printf '# It breaks\\n\\n\(key)\\n' >\"$found/1.md\"; sleep 900")
      #expect(end == .exited(81), "\(text)")
      let noted = try reviewed.ranges(on: commits)
      try #require(noted.count == 1, "\(noted)")
      #expect(noted[0].hasSuffix(ofTheBound), "\(noted)")
      let failed = "kite/failed-range-\(commits[1].prefix(12))-fake"
      #expect(try reviewed.idsOfTheFindings() == [failed], "\(text)")
      let finding = try reviewed.finding(failed)
      #expect(
        finding.contains(
          "**What is kept:** nothing that the reviewer had written is kept, as point 1 "),
        "\(finding)")
      #expect(!finding.contains(key))
      #expect(!text.contains(key))
    }
  }

  /// Origin refuses the points once and takes the end at the bound without them: the review has that end alone, and nothing is
  /// kept. The run gives no command to send it, and the finding gives one for a folder that stands, naming none.
  @Test func anEndAtTheBoundThatGotToOriginWithoutItsPointsKeepsNothingToBeSent() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let commits = try reviewed.pushed(commits: 2)
      try reviewed.refuseTheFindingsOnce()
      let (end, text) = try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits)
      #expect(end == .exited(81), "\(text)")
      try #require(reviewed.hasRefusedTheFindings(), "\(text)")
      let noted = try reviewed.ranges(on: commits)
      try #require(noted.count == 1, "\(noted)")
      #expect(noted[0].hasSuffix(ofTheBound), "\(noted)")
      let failed = "kite/failed-range-\(commits[1].prefix(12))-fake"
      #expect(try reviewed.idsOfTheFindings() == [failed], "\(text)")
      let finding = try reviewed.finding(failed)
      #expect(finding.contains("not now"), "\(finding)")
      #expect(
        finding.contains("run one-gate review send <that folder> in a checkout of kite"),
        "\(finding)")
      #expect(!finding.contains(/-[0-9a-f]{8}\.unsent/), "\(finding)")
      #expect(try reviewed.keptReviews() == [], "\(text)")
      #expect(!text.contains("review send"), "\(text)")
    }
  }

  /// The findings of a review name the file of its answer, which holds it still once the range was reviewed again.
  @Test func eachReviewOfARangeKeepsTheAnswerThatItsFindingsName() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let tip = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      for said in ["the first try", "the second try"] {
        let (end, text) = try reviewed.rangeWithTheBound(
          by: "echo '\(said)'; " + writesTwoPointsAndWaits)
        try #require(end == .exited(81), "\(text)")
      }
      try #require(reviewed.answersOfRanges(endingAt: tip).count == 2)
      for (point, said) in [(1, "the first try"), (3, "the second try")] {
        let finding = try reviewed.finding("kite/bound-range-\(tip.prefix(12))-fake-\(point)")
        let named = try reviewed.answersOfRanges(endingAt: tip).filter(finding.contains)
        try #require(named.count == 1, "\(finding)")
        let answer = try String(contentsOfFile: named[0], encoding: .utf8)
        #expect(answer.hasPrefix("\(said)\n"), "\(answer)")
      }
    }
  }

  /// The unit of the sandbox is not known to be stopped, so the reviewer may still write: nothing that it wrote is read, and
  /// the end is what it was, at the bound or before.
  @Test(arguments: [true, false])
  func nothingIsReadOfAReviewerThatMayStillWrite(isAtTheBound: Bool) throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let commits = try reviewed.pushed(commits: 2)
      try reviewed.letNoStopSucceed()
      let (end, text) = try reviewed.rangeWithTheBound(
        by: isAtTheBound
          ? writesTwoPointsAndWaits
          : "printf '# It breaks\\n\\nWhere: kite.txt\\n' >\"$found/1.md\"; echo 'Points raised: 1'"
      )
      #expect(end == .exited(81), "\(text)")
      let noted = try reviewed.ranges(on: commits)
      try #require(noted.count == 1, "\(noted)")
      #expect(noted[0].hasSuffix(ofTheBound) == isAtTheBound, "\(noted)")
      let failed = "kite/failed-range-\(commits[1].prefix(12))-fake"
      #expect(try reviewed.idsOfTheFindings() == [failed], "\(text)")
      let finding = try reviewed.finding(failed)
      #expect(
        finding.contains(
          " is not known to be stopped, as systemctl --user stop did not say so: the reviewer may still write, so nothing "
            + "it wrote is read"), "\(finding)")
    }
  }

  /// The end at the bound is told whatever fails after it, and the points are kept: where what the reviewer printed cannot be
  /// read back, where the folder that held it cannot be removed, and where its answer cannot be kept.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root may read a file whatever its rights, so none is refused: run this test as another user"),
    arguments: [
      ("rm \"$printed\"", "nothing that it printed is kept, as "),
      ("chmod 0 \"$printed\"", "but what it printed cannot be read from "),
      (
        "mkdir -p \"${printed%/*}/locked/inside\"; chmod 0 \"${printed%/*}/locked\"",
        "cannot be removed: "
      ),
      (
        ": >\"$home/.cache/one-gate/reviews/kite\"",
        "Left out of what it had written: what the reviewer said, "
      ),
    ])
  func anEndAtTheBoundIsToldWhateverFailsAfterIt(fails: String, said: String) throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let commits = try reviewed.pushed(commits: 2)
      let (end, text) = try reviewed.rangeWithTheBound(
        by: """
          printed=$(readlink /proc/$$/fd/1); echo "${printed%/*}" >"$home/left"; \(fails)
          \(writesTwoPointsAndWaits)
          """)
      let left = try #require(try reviewed.lines(of: "left").first, "\(text)")
      if isFolder("\(left)/locked") {
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o700], ofItemAtPath: "\(left)/locked")
      }
      // under its own name, or the one that a folder that stays is given
      for path in [left, "\(left).one-gate-keeps"]
      where FileManager.default.fileExists(atPath: path) {
        try FileManager.default.removeItem(atPath: path)
      }
      #expect(end == .exited(81), "\(text)")
      let noted = try reviewed.ranges(on: commits)
      try #require(noted.count == 1, "\(noted)")
      #expect(noted[0].hasSuffix(ofTheBound), "\(noted)")
      let tip = commits[1].prefix(12)
      let failed = "kite/failed-range-\(tip)-fake"
      #expect(
        try reviewed.idsOfTheFindings()
          == [1, 2].map { "kite/bound-range-\(tip)-fake-\($0)" } + [failed], "\(text)")
      let told = text + (try reviewed.finding(failed))
      #expect(told.contains(said), "\(told)")
    }
  }

  /// At the bound its systemd-run alone is ended, so its unit writes until it is stopped: what it wrote by then is kept.
  @Test func whatAUnitWroteBeforeItsStopAtTheBoundIsKept() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let commits = try reviewed.pushed(commits: 2)
      let systemctl = "\(reviewed.home)/bin/systemctl"
      let text = try String(contentsOfFile: systemctl, encoding: .utf8)
      let writing = text.replacing(
        "\"$home/stopped\" ;;",
        with: """
          "$home/stopped"
            stream=$(cat "$home/stream"); [ ! -e "$stream" ] || echo 'its last words' >>"$stream" ;;
          """)
      try #require(writing != text, "\(text)")
      try write(["bin/systemctl": writing], in: reviewed.home)
      try makeExecutable(systemctl)
      let ran = try reviewed.rangeWithTheBound(
        by:
          "stream=$(readlink /proc/$$/fd/1); echo \"$stream\" >\"$home/stream\"\n\(writesTwoPointsAndWaits)"
      )
      #expect(ran.end == .exited(81), "\(ran.text)")
      let answer = try String(
        contentsOfFile: reviewed.answerOfTheRange(endingAt: commits[1]), encoding: .utf8)
      #expect(answer.contains("its last words"), "\(answer)")
      #expect(try reviewed.lines(of: "stopped").count == 1, "\(ran.text)")
    }
  }

  /// A folder of proofs that cannot be read takes no point with it: it is named as left out.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root may read a file whatever its rights, so none is refused: run this test as another user")
  )
  func aFolderOfProofsThatCannotBeReadLosesNoPoint() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let commits = try reviewed.pushed(commits: 2)
      let (end, text) = try reviewed.rangeWithTheBound(
        by: writesTwoPointsAndWaits.replacing("sleep 900", with: "chmod 0 \"$found/1\"; sleep 900"))
      #expect(end == .exited(81), "\(text)")
      let tip = commits[1].prefix(12)
      let points = [1, 2].map { "kite/bound-range-\(tip)-fake-\($0)" }
      #expect(
        try reviewed.idsOfTheFindings() == points + ["kite/failed-range-\(tip)-fake"], "\(text)")
      let first = try reviewed.finding(points[0])
      #expect(
        first.contains("Left out of the answer: found/1/, which cannot be read: "), "\(first)")
    }
  }

  /// What is pushed as a proof is what was looked at, though a link stands in its place by then.
  @Test func aLinkThatComesInAProofsPlaceIsNotPushed() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let commits = try reviewed.pushed(commits: 2)
      try reviewed.letALinkComeInTheProofsPlace()
      let (end, text) = try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits)
      #expect(end == .exited(81), "\(text)")
      #expect(try reviewed.lines(of: "links") == ["put"], "\(text)")
      let point = "kite/bound-range-\(commits[1].prefix(12))-fake-1"
      #expect(try reviewed.ofTheFindings("show", "main:\(point)/proof.sh") == "exit 1", "\(text)")
    }
  }

  /// A run that ended between its push of the points and that of the note leaves neither a finished range nor points that are
  /// written twice: the next one, by name or by the timer, notes the line that the findings hold and starts no reviewer for it.
  @Test(arguments: [true, false])
  func pointsKeptThatStandWithNoNoteAreNotedAndTheRangeIsNotFinished(isNamed: Bool) throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let commits = try reviewed.pushed(commits: 4, daysAgo: 3)
      let before = try reviewed.commitOfTheNotes()
      let first = try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits)
      try #require(first.end == .exited(81), "\(first.text)")
      let line = try reviewed.ranges(on: [commits[3]])
      let ids = try reviewed.idsOfTheFindings()
      #expect(ids.count == 3, "\(ids)")
      try reviewed.setTheNotes(to: before)

      let next =
        try isNamed
        ? reviewed.rangeWithTheBound("\(start)..\(commits[3])", by: findsNothingNew)
        : reviewed.waitingWithTheBound(by: findsNothingNew)
      #expect(next.end == .exited(isNamed ? 81 : 0), "\(next.text)")
      #expect(try reviewed.idsOfTheFindings() == ids, "\(next.text)")
      #expect(try reviewed.ranges(on: [commits[3]]).first == line.first, "\(next.text)")
      #expect(
        try reviewed.ranges(on: Array(commits[0...2]))
          == (isNamed ? [] : ["fake a-model range \(start)..\(commits[1]) 0"]), "\(next.text)")
      #expect(try reviewed.lines(of: "order").count == (isNamed ? 1 : 3), "\(next.text)")
    }
  }

  /// A range that its reviewer is to have in halves is not made again by its name: it ends as one that is no longer to be made,
  /// with no reviewer started, and its commits stay to be reviewed.
  @Test func aRangeThatIsToBeHalvedIsNotMadeAgainByItsName() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let commits = try reviewed.pushed(commits: 4, daysAgo: 3)
      let named = "\(start)..\(commits[3])"
      let first = try reviewed.rangeWithTheBound(named, by: writesTwoPointsAndWaits)
      try #require(first.end == .exited(81), "\(first.text)")
      let second = try reviewed.rangeWithTheBound(named, by: writesTwoPointsAndWaits)
      #expect(second.end == .exited(79), "\(second.text)")
      #expect(
        second.text.contains("each range holds 2 at the most"), "\(second.text)")
      #expect(try reviewed.lines(of: "order").count == 1, "\(second.text)")
      let failed = "kite/failed-range-\(commits[3].prefix(12))-fake"
      #expect(
        try reviewed.finding(failed).contains("each range holds 2 at the most"),
        "\(second.text)")
      let next = try reviewed.review("range", by: findsNothingNew)
      #expect(next.end == .exited(0), "\(next.text)")
      #expect(
        try reviewed.ranges(on: [commits[1]]) == ["fake a-model range \(start)..\(commits[1]) 0"],
        "\(next.text)")
    }
  }

  /// Another machine looked for the next range itself, had the same one and noted its end while the reviewer read here: nothing
  /// of it is written, so no second line stands of it.
  @Test func theNextRangeThatAnotherMachineNotedMeanwhileIsNotWritten() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let commits = try reviewed.pushed(commits: 2, daysAgo: 3)
      let line =
        "fake a-model range \(start)..\(commits[1]) failed at 2026-12-22T07:00:00+0800\(ofTheBound)"
      let (end, text) = try reviewed.rangeWithTheBound(
        by: reviewed.noting(line, on: commits[1]) + "\n" + writesTwoPointsAndWaits)
      #expect(text.contains("another machine noted it meanwhile: \(line)"), "\(text)")
      #expect(end == .exited(79), "\(text)")
      #expect(try reviewed.ranges(on: commits) == [line], "\(text)")
      #expect(try reviewed.idsOfTheFindings() == [], "\(text)")
    }
  }

  /// Another machine finished the range after it was chosen here, and before the notes were fetched again for the ends that
  /// stand with no line: the range is chosen anew, and nobody is asked to read it a second time.
  @Test func theRangeIsChosenAnewWhereTheNotesWereFetchedAnew() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let commits = try reviewed.pushed(commits: 2, daysAgo: 3)
      let before = try reviewed.commitOfTheNotes()
      let first = try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits)
      try #require(first.end == .exited(81), "\(first.text)")
      try reviewed.setTheNotes(to: before)
      // the first fetch of the notes is before the range is chosen
      let git = try answer(["sh", "-c", "command -v git"], in: reviewed.home)
        .trimmingCharacters(in: .newlines)
      let line = "fake a-model range \(start)..\(commits[1]) 0"
      try write(
        [
          "bin/git": """
          #!/bin/sh
          home=${0%/bin/*}
          case " $* " in *" fetch "*commit-review*)
            echo fetched >>"$home/fetches"
            if [ "$(wc -l <"$home/fetches")" -eq 2 ]; then
              (cd / && \(reviewed.noting(line, on: commits[1]).replacing("git ", with: "\(git) ")))
            fi ;;
          esac
          exec "\(git)" "$@"

          """
        ], in: reviewed.home)
      try makeExecutable("\(reviewed.home)/bin/git")
      let next = try reviewed.rangeWithTheBound(by: findsNothingNew)
      #expect(try reviewed.lines(of: "order").count == 1, "\(next.text)")
      #expect(try reviewed.ranges(on: commits).contains(line), "\(next.text)")
      #expect(try reviewed.ranges(on: commits).filter { $0.hasSuffix(" 0") } == [line])
    }
  }

  /// The stage follows the range that is asked for alone: an older end that is noted on the way says nothing of it, so an
  /// error after that leaves it as one that was not begun.
  @Test func anOlderEndThatIsNotedSaysNothingOfTheRangeThatIsAskedFor() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      _ = try reviewed.pushed(commits: 4, daysAgo: 3)
      let before = try reviewed.commitOfTheNotes()
      let first = try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits)
      try #require(first.end == .exited(81), "\(first.text)")
      try reviewed.setTheNotes(to: before)
      let onTop = try reviewed.pushed(["kite.txt": "a new kite\n"], "Another kite", daysAgo: 2)
      // once the older note is pushed, origin's notes are not to be had
      try reviewed.wrapGit(
        """
        case " $* " in
          *" push "*commit-review*) "$git" "$@"; status=$?; : >"$home/pushed"; exit $status ;;
          *" fetch "*commit-review*) [ ! -f "$home/pushed" ] || exit 1 ;;
        esac
        """)
      let next = try reviewed.review(
        "one", "--reviewer", "fake", "range", "\(start)..\(onTop)", by: findsNothingNew)
      #expect(next.end == .exited(77), "\(next.text)")
      #expect(try reviewed.lines(of: "order").count == 1, "\(next.text)")
    }
  }

  /// Where another machine noted the very end meanwhile nothing is written, and nothing is said to be noted beside it.
  @Test func nothingIsSaidToBeNotedBesideAnEndThatWasNotWritten() throws {
    try withRangesBegun(notReviewing: [(path: "port/", why: "the port stands still")]) {
      reviewed, start in
      let tip = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened", daysAgo: 3)
      try #require(
        try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits).end == .exited(81))
      let before = try reviewed.commitOfTheNotes()
      try #require(
        try reviewed.rangeWithTheBound("\(start)..\(tip)", by: writesTwoPointsAndWaits).end
          == .exited(81))
      let line = try #require(try reviewed.noted(on: tip).dropLast().last)
      try reviewed.setTheNotes(to: before)
      try reviewed.wrapGit(
        """
        case " $* " in *" fetch "*one-gate-review-writing*)
          [ -f "$home/anothers" ] || {
            : >"$home/anothers"
            (cd / && \(reviewed.noting(line, on: tip).replacing("git ", with: "\"$git\" ")))
          } ;;
        esac
        """)
      let next = try reviewed.review("range", by: "exit 9")
      #expect(next.text.contains("noted it meanwhile"), "\(next.text)")
      #expect(!next.text.contains("noted beside its end"), "\(next.text)")
    }
  }

  /// By hand no day is waited, and a range of one commit cannot be cut: where its first end at the bound is noted by this
  /// run, that end is the run's, and the range is not read again at once.
  @Test func byHandARangeWhoseEndAtTheBoundIsNotedNowIsNotReadAgainAtOnce() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let commits = try reviewed.pushed(commits: 1, daysAgo: 3)
      let before = try reviewed.commitOfTheNotes()
      try #require(
        try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits).end == .exited(81))
      let line = try reviewed.ranges(on: commits)
      try reviewed.setTheNotes(to: before)
      let next = try reviewed.rangeWithTheBound(by: findsNothingNew)
      #expect(next.end == .exited(81), "\(next.text)")
      #expect(try reviewed.ranges(on: commits) == line, "\(next.text)")
      #expect(try reviewed.lines(of: "order").count == 1, "\(next.text)")
    }
  }

  /// What went in an older range that is noted on the way is said, by that range's own last commit.
  @Test func whatWentInAnOlderRangeThatIsNotedIsSaidByItsOwnTip() throws {
    try withRangesBegun(notReviewing: [(path: "port/", why: "the port stands still")]) {
      reviewed, _ in
      let tip = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened", daysAgo: 3)
      let before = try reviewed.commitOfTheNotes()
      try #require(
        try reviewed.rangeWithTheBound(
          by:
            "printf '# It breaks\\n\\nWhere: kite.txt\\n' >\"$found/1.md\"; echo 'Points raised: 1'"
        ).end == .exited(0))
      try reviewed.setTheNotes(to: before)
      _ = try reviewed.pushed(["kite.txt": "a new kite\n"], "Another kite", daysAgo: 2)
      let next = try reviewed.rangeWithTheBound(by: findsNothingNew)
      #expect(next.end == .exited(0), "\(next.text)")
      #expect(
        next.text.contains("port/ went from \"not-reviewed\" in \(tip.prefix(12))"), "\(next.text)")
    }
  }

  /// A run ended between its two pushes and a commit came on top, so another range is asked for, by name or as the next one:
  /// the end that stands is noted first, and that range is had by what it says, in halves.
  @Test(arguments: [true, false])
  func anEndAtTheBoundThatStandsWithNoNoteIsNotedWhateverRangeIsAskedFor(isNamed: Bool) throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let commits = try reviewed.pushed(commits: 4, daysAgo: 3)
      let before = try reviewed.commitOfTheNotes()
      let first = try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits)
      try #require(first.end == .exited(81), "\(first.text)")
      let line = try reviewed.ranges(on: [commits[3]])
      try reviewed.setTheNotes(to: before)
      let onTop = try reviewed.pushed(["kite.txt": "a new kite\n"], "Another kite", daysAgo: 2)

      let next = try reviewed.rangeWithTheBound(
        isNamed ? "\(start)..\(onTop)" : nil, by: findsNothingNew)
      #expect(next.end == .exited(isNamed ? 79 : 0), "\(next.text)")
      #expect(try reviewed.ranges(on: [commits[3]]) == line, "\(next.text)")
      #expect(
        try reviewed.ranges(on: [commits[1], onTop])
          == (isNamed ? [] : ["fake a-model range \(start)..\(commits[1]) 0"]), "\(next.text)")
      #expect(try reviewed.lines(of: "order").count == (isNamed ? 1 : 2), "\(next.text)")
    }
  }

  /// The same of a review that finished: what it read is not read again with the commit that came on top.
  @Test(arguments: [true, false])
  func aFinishedReviewThatStandsWithNoNoteIsNotedWhateverRangeIsAskedFor(isNamed: Bool) throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let commits = try reviewed.pushed(commits: 2, daysAgo: 3)
      let before = try reviewed.commitOfTheNotes()
      let first = try reviewed.rangeWithTheBound(
        by: "printf '# It breaks\\n\\nWhere: kite.txt\\n' >\"$found/1.md\"; echo 'Points raised: 1'"
      )
      try #require(first.end == .exited(0), "\(first.text)")
      try reviewed.setTheNotes(to: before)
      let onTop = try reviewed.pushed(["kite.txt": "a new kite\n"], "Another kite", daysAgo: 2)

      let next = try reviewed.rangeWithTheBound(
        isNamed ? "\(start)..\(onTop)" : nil, by: findsNothingNew)
      #expect(next.end == .exited(isNamed ? 79 : 0), "\(next.text)")
      #expect(
        try reviewed.ranges(on: commits + [onTop])
          == ["fake a-model range \(start)..\(commits[1]) 1"]
          + (isNamed ? [] : ["fake a-model range \(commits[1])..\(onTop) 0"]), "\(next.text)")
    }
  }

  /// The second time that a range of one commit comes to its bound is its last: its line has beside it what a finished one has,
  /// as no later range holds the commit, so the path whose entry went there is read. The points of the first stay, and the
  /// failed finding stays open when what came after is reviewed. A run that ended before the second line leaves it to the next.
  @Test(arguments: [true, false])
  func aRangeThatComesToItsBoundTwiceIsPassedOverWithWhatWentInIt(endsBeforeItsNote: Bool) throws {
    try withRangesBegun(notReviewing: [(path: "port/", why: "the port stands still")]) {
      reviewed, start in
      let tip = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened", daysAgo: 3)
      let words = "fake a-model range \(start)..\(tip) failed at "
      let first = try reviewed.rangeWithTheBound(by: writesTwoPointsAndWaits)
      try #require(first.end == .exited(81), "\(first.text)")
      #expect(try reviewed.noted(on: tip).count == 1, "\(first.text)")
      let before = try reviewed.commitOfTheNotes()
      // by its name, as another machine is asked for it: the line of the first try stood before this one began
      let second = try reviewed.rangeWithTheBound(
        "\(start)..\(tip)", by: writesTwoPointsAndWaits)
      try #require(second.end == .exited(81), "\(second.text)")
      let noted = try reviewed.noted(on: tip)
      if endsBeforeItsNote {
        try reviewed.setTheNotes(to: before)
        let next = try reviewed.review("range", by: "exit 9")
        #expect(next.end == .exited(0), "\(next.text)")
        try write(["said": next.text], in: reviewed.home)
      }
      if endsBeforeItsNote {
        // said by the run that noted the end, which passed the range over
        let next = try reviewed.lines(of: "said").joined(separator: "\n")
        #expect(next.contains("port/ went from \"not-reviewed\" in \(tip.prefix(12))"), "\(next)")
      }
      #expect(try reviewed.noted(on: tip) == noted)
      #expect(noted.count == 3, "\(noted)")
      #expect(noted.prefix(2).allSatisfy { $0.hasPrefix(words) && $0.hasSuffix(ofTheBound) })
      #expect(noted.last == "fake a-model not-reviewed-went \(start)..\(tip) port/", "\(noted)")
      let failed = "kite/failed-range-\(tip.prefix(12))-fake"
      #expect(
        try reviewed.idsOfTheFindings()
          == (1...4).map { "kite/bound-range-\(tip.prefix(12))-fake-\($0)" } + [failed])
      let finding = try reviewed.finding(failed)
      #expect(finding.contains("\nfailures: 2\n"), "\(finding)")
      #expect(
        finding.contains("this range was given to a reviewer 2 times and read whole neither time"))
      #expect(finding.contains(" The port is opened\n"), "\(finding)")

      // the path that went is read, by turns of its own
      let part = try reviewed.review(
        "range", by: "echo 'Not read: none'; echo 'Points raised: 0'")
      #expect(part.end == .exited(0), "\(part.text)")
      #expect(part.text.contains("is not reviewed, and nothing waits up to it"), "\(part.text)")
      #expect(!part.text.contains("reviewed already"), "\(part.text)")
      #expect(
        try reviewed.noted(on: tip).last == "fake a-model read-part-1-of-1 port/ \(tip) 0",
        "\(part.text)")
      let next = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite")
      let after = try reviewed.review("range", by: findsNothingNew)
      #expect(after.end == .exited(0), "\(after.text)")
      #expect(try reviewed.ranges(on: [next]) == ["fake a-model range \(tip)..\(next) 0"])
      #expect(try reviewed.isOpen(failed))
    }
  }

  /// A machine that gives its reviews to a command learns of the bound by the line on origin: the status is any failure's, and
  /// the halves are given out in the same run.
  @Test func theMachineThatGaveARangeOutGivesOutItsHalves() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let home = reviewed.home
      let commits = try reviewed.pushed(commits: 4, daysAgo: 3)
      let machine = try String(contentsOfFile: "\(home)/\(machineFile)", encoding: .utf8)
      try write(
        [
          "there/\(machineFile)": machine,
          machineFile: """
          {"findings": "\(reviewed.folder)/findings.git", "reviewers": [{"name": "fake", "model": "a-model", "at-once": 1,
            "given-to": ["\(home)/give"]}]}
          """,
          "give": """
          #!/bin/sh
          home=${0%/*}; echo "$7" >>"$home/given"
          HOME="$home/there" CFFIXED_USER_HOME="$home/there" \\
            exec "\(try besideTheTests("interrupted-gate"))" range-with-a-bound \(bound) "$7"

          """,
        ], in: home)
      try makeExecutable("\(home)/give")
      let (end, text) = try reviewed.waitingWithTheBoundAround(
        by: """
          if [ ! -f "$home/order" ]; then \(writesTwoPointsAndWaits); fi
          \(findsNothingNew)
          """)
      #expect(end == .exited(1), "\(text)")
      #expect(
        try reviewed.lines(of: "given") == [
          "\(start)..\(commits[3])", "\(start)..\(commits[1])", "\(commits[1])..\(commits[3])",
        ], "\(text)")
      #expect(text.contains("ended with exit status 81: "), "\(text)")
      #expect(!text.contains("origin has none"), "\(text)")
      #expect(try reviewed.ranges(on: commits).filter { $0.hasSuffix(" 0") }.count == 2, "\(text)")
    }
  }

  extension ReviewedRepository {
    /// The same of a machine that gives them to a command, which has a minute beside that.
    fileprivate func waitingWithTheBoundAround(by script: String) throws -> (end: End, text: String)
    {
      try started(
        [
          try besideTheTests("interrupted-gate"), "reviews-waiting", folder, bound, "900", "3600",
          "3600", "60",
        ], by: script)
    }
  }
#endif
