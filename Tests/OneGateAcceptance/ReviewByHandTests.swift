import Foundation
import OneGate
import OneGateFixtures
import Testing

// `one-gate review range` and `one-gate review plan` where the machine's file has two reviewers, `fake` and then `other`, by
// the stand-ins of ReviewedRepository.

#if os(Linux)
  /// `script` as the first reviewer does, and nothing found by the second, each counted in the home's file `order`.
  private func first(_ script: String) -> String {
    """
    echo "$who" >>"$home/order"
    if [ "$who" = fake ]; then \(script); fi
    echo 'Not read: none'; echo 'Points raised: 0'
    """
  }

  /// `work` is given a review of `kind` that is to be made and that neither has a line of.
  private func withOneForTwo(_ kind: KindOfReview, _ work: (OneToBeMade) throws -> Void) throws {
    try withOne(kind) { one in
      try one.reviewed.add(reviewer: "other", atOnce: 1)
      try work(one)
    }
  }

  extension OneToBeMade {
    /// The command by hand that has it made, with `words` after its own.
    fileprivate func byHand(_ words: [String] = [], by script: String) throws -> (
      end: End, text: String
    ) {
      let its = kind == .plan ? ["plan", commit] : ["range"]
      return try reviewed.started(
        [try besideTheTests("one-gate"), "review"] + its + words, by: script)
    }

    /// The lines of this very review by the second reviewer, as origin has them.
    fileprivate func notedByTheOther() throws -> [String] {
      let its = line.replacing("fake a-model", with: "other a-model")
      return try reviewed.noted(on: commit, by: "other").filter { $0.hasPrefix(its) }
    }
  }

  /// The first of the file makes it, and the second is not asked.
  @Test(arguments: KindOfReview.allCases)
  func aReviewByHandIsMadeByTheFirstOfTheFileAlone(kind: KindOfReview) throws {
    try withOneForTwo(kind) { one in
      let ran = try one.byHand(by: nothingFound)
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "read").count == 1, "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)0"], "\(ran.text)")
      #expect(try one.notedByTheOther() == [], "\(ran.text)")
    }
  }

  /// A spent quota and a failure of the first have the second asked, which is said, and the command ends well once that one
  /// made it: the failure stands on origin, and so does the spent quota of a plan alone.
  @Test(
    arguments: KindOfReview.allCases,
    [
      (does: "echo 'QUOTA SPENT'; exit 1", why: "fake's quota is spent"),
      ("exit 3", "fake did not make it"),
    ])
  func aReviewByHandGoesOnToTheNextOfTheFile(
    kind: KindOfReview, _ end: (does: String, why: String)
  ) throws {
    try withOneForTwo(kind) { one in
      let ran = try one.byHand(by: first(end.does))
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(ran.text.contains("\(end.why), so the \(kind) goes on to other"), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "order") == ["fake", "other"], "\(ran.text)")
      #expect(try one.notedByTheOther().last?.hasSuffix(" 0") == true, "\(ran.text)")
      let isNoted = end.does == "exit 3" || kind == .plan
      let noted = try one.noted()
      #expect(noted.count == (isNoted ? 1 : 0), "\(noted)\n\(ran.text)")
      #expect(noted.allSatisfy { !$0.hasSuffix(" 0") }, "\(noted)")
      if kind == .plan {
        #expect(ran.text.contains("the gate lets the work on plans/a.md through"), "\(ran.text)")
      }
    }
  }

  /// `--reviewer` has that one alone make it: what it does not finish goes on to nobody. A plan's spent quota is noted
  /// nowhere then, as the gate would let the work through before the other has read the plan.
  @Test(arguments: KindOfReview.allCases, ["fake", "other"])
  func aReviewByHandIsMadeByTheOneThatIsNamedAlone(kind: KindOfReview, name: String) throws {
    try withOneForTwo(kind) { one in
      let spent = try one.byHand(
        ["--reviewer", name], by: "echo \"$who\" >>\"$home/order\"; echo 'QUOTA SPENT'; exit 1")
      #expect(spent.end == .exited(0), "\(spent.text)")
      #expect(try one.reviewed.lines(of: "order") == [name], "\(spent.text)")
      #expect(try one.noted() + one.notedByTheOther() == [], "\(spent.text)")
      if kind == .plan {
        #expect(spent.text.contains("could still read the plan"), "\(spent.text)")
        #expect(spent.text.contains("the gate holds the work on plans/a.md back"), "\(spent.text)")
      }
      let failed = try one.byHand(
        ["--reviewer", name], by: "echo \"$who\" >>\"$home/order\"; exit 3")
      #expect(failed.end == .exited(1), "\(failed.text)")
      #expect(failed.text.contains("failed by \(name), each said above"), "\(failed.text)")
      #expect(try one.reviewed.lines(of: "order") == [name, name], "\(failed.text)")
      let unknown = try one.byHand(["--reviewer", "third"], by: "exit 9")
      #expect(unknown.end == .exited(1), "\(unknown.text)")
      #expect(unknown.text.contains("gives no reviewer third, but fake, other"), "\(unknown.text)")
    }
  }

  /// A review that was made and whose end is on origin nowhere goes on to nobody, as origin may have it by then.
  @Test func aReviewByHandWhoseEndIsNotOnOriginGoesOnToNobody() throws {
    try withOneForTwo(.range) { one in
      try write(["kite.git/hooks/pre-receive": "#!/bin/sh\nexit 1\n"], in: one.reviewed.folder)
      try makeExecutable("\(one.reviewed.folder)/kite.git/hooks/pre-receive")
      let ran = try one.byHand(by: nothingFound)
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(ran.text.contains("failed by fake, each said above"), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "read").count == 1, "\(ran.text)")
    }
  }

  /// Another reviewer's finished line ends a named review as one that is no longer to be made, and so does one that comes while
  /// it is under way, of which nothing is written then.
  @Test(arguments: KindOfReview.allCases, [true, false])
  func aNamedReviewThatAnotherReviewerFinishedIsNoLongerMade(
    kind: KindOfReview, isMeanwhile: Bool
  ) throws {
    try withOneForTwo(kind) { one in
      let its = one.line.replacing("fake a-model", with: "other a-model") + "0"
      if !isMeanwhile { try one.reviewed.note(its, on: one.commit, by: "other") }
      let adds =
        "git --git-dir \"\(one.reviewed.folder)/kite.git\" -c user.name=other -c user.email=other@example.com notes "
        + "--ref refs/notes/commit-review/other append --message \"\(its)\" \(one.commit)"
      let ran = try one.reviewed.started(
        [try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake"] + one.words,
        by: "\(isMeanwhile ? adds : "exit 9")\n\(onePointFound)")
      #expect(ran.end == .exited(79), "\(ran.text)")
      #expect(try one.noted() == [], "\(ran.text)")
      #expect(try one.reviewed.idsOfTheFindings() == [], "\(ran.text)")
      #expect(try one.reviewed.lines(of: "read").count == (isMeanwhile ? 1 : 0), "\(ran.text)")
    }
  }

  /// The points of a range that stand with no note end no other range of the same last commit, which nobody would read then:
  /// they were raised of the commits that their finding names.
  @Test func theFindingsOfAnotherRangeOfTheSameTipEndNone() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.add(reviewer: "other", atOnce: 1)
      let commits = try reviewed.pushed(commits: 2)
      func range(_ words: String, by reviewer: String, _ script: String) throws -> (
        end: End, text: String
      ) {
        try reviewed.review("one", "--reviewer", reviewer, "range", words, by: script)
      }
      let notes = ["--git-dir", "\(reviewed.folder)/kite.git"]
      let ref = "refs/notes/commit-review/fake"
      let before = try gitAnswer(notes + ["rev-parse", ref], in: reviewed.folder)
      try #require(
        try range("\(start)..\(commits[1])", by: "fake", onePointFound).end == .exited(0))
      try git(notes + ["update-ref", ref, before], in: reviewed.folder)
      try #require(
        try range("\(start)..\(commits[0])", by: "other", nothingFound).end == .exited(0))
      let (end, text) = try range("\(commits[0])..\(commits[1])", by: "fake", nothingFound)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.lines(of: "read").count == 3, "\(text)")
      #expect(
        try reviewed.ranges(on: commits) == ["fake a-model range \(commits[0])..\(commits[1]) 0"],
        "\(text)")
      #expect(try reviewed.idsOfTheFindings().count == 1, "\(text)")
    }
  }

  /// Each reviewer that a range goes on to is told the cut by the notes as they are then: the one before may have left an
  /// end at its bound, by which the next is given half.
  @Test func theNextReviewerIsToldTheCutByTheNotesAsTheyAreThen() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.add(reviewer: "other", atOnce: 1)
      let commits = try reviewed.pushed(commits: 5, daysAgo: 3)
      // of a shorter range than this one, as of another machine's, so that this one's end is still written
      let line =
        "third a-model range \(start)..\(commits[3]) failed at 2026-12-22T07:00:00+0800: OneGate ended the review at its "
        + "bound of 1 minutes, before the range was read whole"
      let ran = try reviewed.review(
        "range",
        by: """
          if [ "$who" = fake ]; then
            git --git-dir "\(reviewed.folder)/kite.git" -c user.name=other -c user.email=other@example.com notes \
              --ref refs/notes/commit-review/third append --message "\(line)" \(commits[3])
            exit 3
          fi
          echo 'Points raised: 0'
          """)
      let goesOn = try #require(ran.text.range(of: "goes on to other"), "\(ran.text)")
      #expect(
        ran.text[goesOn.upperBound...].contains(
          "5 commits wait, so the range ends at \(commits[1].prefix(12))"),
        "\(ran.text)")
    }
  }
#endif
