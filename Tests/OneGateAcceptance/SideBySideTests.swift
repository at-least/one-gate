import Foundation
import OneGate
import OneGateFixtures
import Testing

// Whole runs of one-gate review waiting with several reviews under way at once, by the stand-ins of ReviewedRepository.

#if os(Linux)
  /// Shell that goes on once `condition` holds, and has the review fail where it does not within a minute.
  func until(_ condition: String) -> String {
    let told = condition.unicodeScalars.split(separator: "\"", omittingEmptySubsequences: false)
      .map(String.init).joined(separator: "'")
    return """
      tries=0
      until \(condition); do
        tries=$((tries + 1)); [ $tries -lt 1200 ] || { echo "waited a minute for: \(told)"; exit 7; }
        sleep 0.05
      done
      """
  }

  /// `fake` and `other` have one review at once each: the range due longest goes to the first of the file and the next to the
  /// second beside it, the third to whoever has a free place first, and each is reviewed by one alone. Each line that a review
  /// says names its reviewer and its repository.
  @Test func theRangesOfARunAreSharedAndUnderWaySideBySide() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let hay = try kite.another("hay")
      let tips = [
        try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 4),
        try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 3),
        try hay.pushed(["hay.txt": "hay\n"], "Add hay", daysAgo: 2),
      ]
      let (end, text) = try kite.waiting(
        by: """
          touch "$home/begun-$who-$of"
          case "$who-$of" in
          fake-kite)
            \(until("[ -f \"$home/begun-other-hay\" ]")) ;;
          other-reed)
            \(until("[ -f \"$home/begun-fake-kite\" ]")) ;;
          esac
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      for (repository, commit, reviewer, another) in [
        (kite, tips[0], "fake", "other"), (reed, tips[1], "other", "fake"),
        (hay, tips[2], "other", "fake"),
      ] {
        #expect(
          try repository.noted(on: commit, by: reviewer).last?.hasSuffix(" 0") == true, "\(text)")
        #expect(try repository.noted(on: commit, by: another) == [], "\(text)")
      }
      let sandboxes = text.split(separator: "\n").filter { $0.contains(" in the sandbox ") }
      #expect(sandboxes.count == 3, "\(text)")
      for begins in ["kite by fake", "reed by other", "hay by other"] {
        #expect(sandboxes.count { $0.hasPrefix("one-gate review: \(begins): ") } == 1, "\(text)")
      }
      #expect(text.contains("fake: ranges 1; other: ranges 2 ("), "\(text)")
    }
  }

  /// Two reviewers whose numbers differ share the ranges of one repository, one after the other: each range begins where the
  /// last one ended, whoever made it, and is cut by the number of the reviewer that has it.
  @Test func aRangeBeginsWhereAnotherReviewersEndedAndIsCutByItsOwnNumber() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.add(reviewer: "other", atOnce: 1)
      try reviewed.cutRanges(at: 1)
      let commits = try reviewed.pushed(commits: 4, daysAgo: 3)
      // the first has its quota spent once it has made one range
      let (end, text) = try reviewed.waiting(
        by: """
          if [ "$who" = fake ] && [ -f "$home/made" ]; then echo 'QUOTA SPENT'; exit 1; fi
          touch "$home/made"; echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(
        try reviewed.ranges(on: commits) == ["fake a-model range \(start)..\(commits[0]) 0"],
        "\(text)")
      #expect(
        try reviewed.ranges(on: commits, by: "other") == [
          "other a-model range \(commits[0])..\(commits[3]) 0"
        ], "\(text)")
      #expect(try reviewed.noted(on: start, by: "other") == [], "\(text)")
    }
  }

  /// The range of the first reviewer whose quota is spent, or whose review fails, goes to the second in the same run, and so
  /// does the range after it where the quota was spent. The failed finding of the first is closed by the second's finished range.
  @Test(arguments: ["echo 'QUOTA SPENT'; exit 1", "exit 3"])
  func whatTheFirstReviewerDoesNotFinishGoesToTheSecond(script: String) throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let older = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let newer = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (end, text) = try kite.waiting(
        by: """
          if [ "$who" = fake ]; then \(script); fi
          echo 'Points raised: 0'
          """)
      #expect(try kite.noted(on: older, by: "other").last?.hasSuffix(" 0") == true, "\(text)")
      #expect(try reed.noted(on: newer, by: "other").last?.hasSuffix(" 0") == true, "\(text)")
      if script == "exit 3" {
        #expect(end == .exited(1), "\(text)")
        #expect(text.contains("failed: \(kite.checkout) by fake"), "\(text)")
        #expect(try kite.noted(on: older).last?.contains(" failed at ") == true, "\(text)")
        let failed = "kite/failed-range-\(older.prefix(12))-fake"
        #expect(try kite.idsOfTheFindings() == [failed], "\(text)")
        #expect(
          try !kite.ofTheFindings("show", "main:\(failed).md").hasPrefix("---\nstate: open\n"),
          "\(text)")
      } else {
        #expect(end == .exited(0), "\(text)")
        #expect(try kite.noted(on: older) == [], "\(text)")
        #expect(text.contains("fake: ranges 1, and its quota is spent"), "\(text)")
      }
      let behind = text.split(separator: "\n").last { $0.contains("is behind by") }
      #expect(behind?.hasSuffix(" is behind by nothing") == (script == "exit 3"), "\(text)")
    }
  }

  /// One reviewer reads a plan, while the other has the range that is due, and the next one where the first failed: what the first said is
  /// noted once the second has answered, and is no reason to review the plan again in the run.
  @Test(arguments: [true, false])
  func aPlanGoesToTheNextReviewerAndTheFailureIsNotedOnceItHasAnswered(isRead: Bool) throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let plan = try kite.pushed(["plans/a.md": "# A plan\n"], "A plan", daysAgo: 2)
      let origin = "\(kite.folder)/kite.git"
      let (end, text) = try kite.waiting(
        by: """
          if [ -n "$copy" ]; then echo "$who range" >>"$home/order"; echo 'Points raised: 0'; exit 0; fi
          echo "$who plan" >>"$home/order"
          [ "$who" = other ] || exit 3
          git --git-dir "\(origin)" notes --ref refs/notes/commit-review/fake show \(plan) \\
            >>"$home/before" 2>/dev/null
          \(isRead ? "echo 'Points raised: 0'" : "exit 4")
          """)
      #expect(end == .exited(1), "\(text)")
      let order = try kite.lines(of: "order")
      #expect(order.filter { $0.hasSuffix(" plan") } == ["fake plan", "other plan"], "\(order)")
      #expect(try !kite.lines(of: "before").contains { $0.contains(" plan ") }, "\(text)")
      #expect(
        try kite.noted(on: plan).contains { $0.contains(" plan ") && $0.contains(" failed: ") },
        "\(text)")
      let ofTheOther = try kite.noted(on: plan, by: "other").first { $0.contains(" plan ") }
      #expect(ofTheOther?.hasSuffix(" 0") == isRead, "\(text)")
      #expect(text.contains("the gate lets the work on plans/a.md through") == isRead, "\(text)")
    }
  }

  /// A review whose end cannot be noted is said and is not made again and again by the same run, but a day later; and with
  /// nothing else under way that run ends, refused.
  @Test func aReviewWhoseEndIsNotNotedIsMadeOnceInARun() throws {
    try withAReviewedRepository { kite in
      try #require(try kite.review("range").end == .exited(0))
      let tip = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 2)
      let hook = "\(kite.folder)/kite.git/hooks/pre-receive"
      try write(["kite.git/hooks/pre-receive": "#!/bin/sh\nexit 1\n"], in: kite.folder)
      try makeExecutable(hook)
      let (end, text) = try kite.waiting(by: "echo 'Points raised: 0'")
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains(
          "sends what was kept, and else it is tried again in 1440 minutes, or by the next run"
        ), "\(text)")
      #expect(text.contains("fake: ranges 1"), "\(text)")
      #expect(try kite.noted(on: tip) == [], "\(text)")
    }
  }

  /// Answers nothing and heeds no signal, nor does what it starts.
  private let hangs = "trap '' TERM; while :; do sleep 1; done"

  /// A reviewer that hangs is ended at its review's bound, and that is noted as a failure like any other, while the other
  /// reviewer goes on from its first review to what is left, the range that the first did not read among it.
  @Test func aReviewerThatHangsEndsAtItsBoundAndTheOtherGoesOn() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let older = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let newer = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (end, text) = try kite.started(
        [try besideTheTests("interrupted-gate"), "reviews-waiting", kite.folder, "20", "900"],
        by: """
          if [ "$who" = fake ]; then touch "$home/hangs"; \(hangs); fi
          \(until("[ -f \"$home/hangs\" ]"))
          echo "$who $of" >>"$home/order"
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(1), "\(text)")
      let noted = try kite.noted(on: older).last ?? ""
      #expect(noted.contains(" failed at "), "\(text)")
      #expect(
        noted.hasSuffix(
          ": OneGate ended the review at its bound of 0 minutes, before the range was read whole"),
        "\(noted)")
      for (repository, commit) in [(kite, older), (reed, newer)] {
        #expect(
          try repository.noted(on: commit, by: "other").last?.hasSuffix(" 0") == true, "\(text)")
      }
      #expect(try reed.noted(on: newer) == [], "\(text)")
      #expect(try kite.lines(of: "order") == ["other reed", "other kite"], "\(text)")
    }
  }

  /// The run's reviews wait each for a lock of its own, and none of those waits is where the run is: a signal's lines name what
  /// the thread does that runs the command, though one review waited last, and one goes on.
  @Test func aSignalsLastLineNamesNoWaitOfOneReview() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      _ = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      _ = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (_, text) = try kite.started(
        [
          "bash", "-c",
          """
          locks="$HOME/.cache/onegate/locks"; mkdir -p "$locks"
          exec 9>"$locks/reviews@kite.lock" && flock 9 || exit
          "$@" >"$HOME/said" 2>&1 9>&- & pid=$!
          until [ -f "$HOME/begun" ] && grep -q "waiting for the reviews of kite" "$HOME/said"; do
            kill -0 $pid && [ $SECONDS -lt 60 ] || break; sleep 0.05
          done
          kill -TERM $pid; wait $pid; cat "$HOME/said"
          """, "bash", try besideTheTests("one-gate"), "review", "waiting", "--each", kite.folder,
        ], by: "touch \"$home/begun\"; sleep 900")
      let last = try #require(text.split(separator: "\n").last, "\(text)")
      #expect(last.contains("gate: ended by SIGTERM, exit status 143, "), "\(text)")
      #expect(last.contains(" s into the reviews of what waits. Ended: "), "\(last)")
    }
  }

  /// The temporary folder of a run is one for all its reviews, stands until the last has ended, and is gone with the run and
  /// all that they made in it.
  @Test func theTemporaryFolderOfARunStandsForEachReviewAndIsGoneAfter() throws {
    try withAReviewedRepository { kite in
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      _ = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      _ = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (end, text) = try kite.waiting(
        by: """
          cd "$TMPDIR" && pwd -P >>"$home/folders" && touch "left-by-$of"
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      let folders = try kite.lines(of: "folders")
      try #require(folders.count == 2, "\(text)")
      #expect(folders[0] == folders[1])
      #expect(folders[0].contains("/og-"), "\(folders)")
      #expect(!FileManager.default.fileExists(atPath: folders[0]), "\(text)")
    }
  }

  /// A stop of the run (SIGTERM, as a service's) with two reviews under way, one of which heeds no signal: both sandboxes are
  /// stopped, no note and no finding is written, no folder stays, nothing more begins, and the run has ended within a minute.
  @Test func aStopEndsEveryReviewUnderWayAndLeavesNothing() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let tips = [
        try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3),
        try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2),
      ]
      let findings = try kite.ofTheFindings("rev-parse", "main")
      let (end, text) = try kite.started(
        [
          "bash", "-c",
          """
          "$@" & pid=$!
          until [ -f "$HOME/begun-fake" ] && [ -f "$HOME/begun-other" ] || ! kill -0 $pid; do sleep 0.05; done
          SECONDS=0; kill -TERM $pid; wait $pid; echo "ended with $? within a minute: $((SECONDS < 60))"
          """, "bash", try besideTheTests("one-gate"), "review", "waiting", "--each", kite.folder,
        ],
        by: """
          echo "# A point" >"$found/1.md"; echo $$ >>"$home/processes"; touch "$home/begun-$who"
          [ "$who" = other ] || { sleep 900; exit; }
          \(hangs)
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.split(separator: "\n").last == "ended with 143 within a minute: 1", "\(text)")
      #expect(Set(try kite.lines(of: "stopped")).count >= 2, "\(text)")
      let processes = try kite.lines(of: "processes").compactMap { Int32($0) }
      #expect(processes.count == 2, "\(text)")
      for process in processes { #expect(kill(process, 0) == -1, "\(process): \(text)") }
      for reviewer in ["fake", "other"] {
        #expect(try kite.noted(on: tips[0], by: reviewer) == [], "\(text)")
        #expect(try reed.noted(on: tips[1], by: reviewer) == [], "\(text)")
      }
      #expect(try kite.ofTheFindings("rev-parse", "main") == findings)
      let running = "\(kite.home)/.cache/one-gate/reviews/.running"
      #expect(try FileManager.default.contentsOfDirectory(atPath: running) == [], "\(text)")
    }
  }
#endif
