import Foundation
import OneGate
import OneGateFixtures
import Testing

// Reviewers whose sign-in is refused in their sandbox, by the stand-ins of ReviewedRepository.

#if os(Linux)
  /// What a reviewer does that is not signed in, as its program says it on standard error and ends by itself.
  private let isNotSignedIn = "echo read >>\"$home/read\"; echo 'SIGN IN: timed out' >&2; exit 1"

  private let saidOfTheSignIn =
    "it says that it is not signed in: SIGN IN: timed out: look at whether its sign-in on this machine still serves"

  extension ReviewedRepository {
    /// The machine's file with the words by which each of its reviewers says that it is not signed in.
    fileprivate func knowTheWordsOfTheSignIn() throws {
      try change { machine in
        let reviewers = try #require(machine["reviewers"] as? [[String: Any]])
        machine["reviewers"] = reviewers.map {
          $0.merging(["not-signed-in": "SIGN IN"]) { _, new in new }
        }
      }
    }
  }

  extension OneToBeMade {
    /// What is written of the review that was to be made: its lines on origin, the findings, and what a session was told.
    func written() throws -> [String] {
      try noted() + reviewed.idsOfTheFindings() + reviewed.lines(of: "told")
    }
  }

  /// Nothing is wrong with what was to be reviewed: a line on its commit would hold it back for a day, and a finding would ask a
  /// session to weigh it.
  @Test(arguments: KindOfReview.allCases)
  func aReviewerThatIsNotSignedInLeavesTheReviewToBeMade(kind: KindOfReview) throws {
    try withOne(kind) { one in
      try one.reviewed.knowTheWordsOfTheSignIn()
      func made(by script: String) throws -> (end: End, text: String) {
        try one.reviewed.started(
          [try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake"] + one.words,
          by: script)
      }
      let (end, text) = try made(by: isNotSignedIn)
      #expect(end == .exited(77), "\(text)")
      #expect(try one.reviewed.lines(of: "read").count == 1, "\(text)")
      #expect(text.contains(saidOfTheSignIn), "\(text)")
      #expect(!text.contains("; no reviewer was started"), "\(text)")
      #expect(try one.written() == [], "\(text)")
      let again = try made(by: nothingFound)
      #expect(again.end == .exited(0), "\(again.text)")
    }
  }

  /// The timer's run fails and says when it tries again, and the same reviewer has the review of another repository meanwhile.
  @Test(arguments: KindOfReview.allCases)
  func aRunGoesOnWithTheOtherReviewsOfOneThatIsNotSignedIn(kind: KindOfReview) throws {
    try withOne(kind, daysAgo: 3) { one in
      try one.reviewed.knowTheWordsOfTheSignIn()
      let other = try one.reviewed.another("reed")
      let tip = try other.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (end, text) = try one.reviewed.waiting(
        by: "[ \"$of\" != kite ] || { \(isNotSignedIn); }\n\(nothingFound)")
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains(", so it is tried again in 60 minutes, or by the next run"), "\(text)")
      #expect(text.contains(saidOfTheSignIn), "\(text)")
      #expect(!text.contains("; no reviewer was started"), "\(text)")
      #expect(try one.written() == [], "\(text)")
      let noted = try gitAnswer(
        [
          "--git-dir", "\(one.reviewed.folder)/reed.git", "notes", "--ref",
          "refs/notes/commit-review/fake", "show", tip,
        ], in: one.reviewed.folder)
      #expect(noted.hasSuffix("..\(tip) 0"), "\(noted)\n\(text)")
    }
  }

  /// The machine that makes the review ends with 77, by which the one that gave it out writes nothing either.
  @Test(arguments: KindOfReview.allCases)
  func aGivenReviewByOneThatIsNotSignedInIsWrittenNowhere(kind: KindOfReview) throws {
    try withOne(kind, daysAgo: 3) { one in
      try one.reviewed.knowTheWordsOfTheSignIn()
      try one.reviewed.giveToThisProgram()
      let (end, text) = try one.reviewed.waiting(by: isNotSignedIn)
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("ended with exit status 77: "), "\(text)")
      #expect(text.contains(", so it is tried again in 60 minutes, or by the next run"), "\(text)")
      #expect(text.contains(saidOfTheSignIn), "\(text)")
      #expect(!text.contains("; no reviewer was started"), "\(text)")
      #expect(try one.written() == [], "\(text)")
      #expect(try one.reviewed.lines(of: "given").count == 1, "\(text)")
    }
  }
#endif
