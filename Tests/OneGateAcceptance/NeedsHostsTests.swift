import Foundation
import OneGate
import OneGateFixtures
import Testing

// Repositories that close a host which the reviewer itself needs, by the stand-ins of ReviewedRepository.

#if os(Linux)
  private let needed = "api.example.com"
  private let gateThatCloses = describedGate(notReviewing: [], closing: [needed])
  private let whyRefused =
    "fake reviews nothing of this repository, as it cannot work without api.example.com, by \"needs-hosts\" of its entry in the "
    + "machine's file .config/one-gate/review.json, and \"hosts-closed-to-reviews\" of one-gate.json of "
    + "refs/remotes/origin/main at "

  extension ReviewedRepository {
    /// `fake` cannot work without the host from now on.
    fileprivate func needTheHost() throws {
      try change { machine in
        var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
        let at = try #require(reviewers.firstIndex { $0["name"] as? String == "fake" })
        reviewers[at]["needs-hosts"] = [needed]
        machine["reviewers"] = reviewers
      }
    }

    /// The lines of reviews that `reviewer` noted on any commit, as origin has them: all but where its ranges begin.
    fileprivate func notedOnAnyCommit(by reviewer: String) throws -> [String] {
      let its = "refs/notes/commit-review/\(reviewer)"
      let origin = ["--git-dir", "\(folder)/kite.git"]
      guard try !gitAnswer(origin + ["for-each-ref", its], in: folder).isEmpty else { return [] }
      return try gitAnswer(origin + ["grep", "-h", "^", its], in: folder).split(separator: "\n")
        .map(String.init).filter { !$0.contains(" start ") }
    }
  }

  /// No sandbox is made for a reviewer that could only fail there, and nothing says so of what was to be reviewed: once the
  /// repository has mended its list the same review is made.
  @Test(arguments: KindOfReview.allCases)
  func aReviewerIsNotStartedWhereAHostThatItNeedsIsClosed(kind: KindOfReview) throws {
    try withOne(kind) { one in
      try one.reviewed.needTheHost()
      _ = try one.reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed")
      func made() throws -> (end: End, text: String) {
        try one.reviewed.started(
          [try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake"] + one.words,
          by: nothingFound)
      }
      let (end, text) = try made()
      #expect(end == .exited(77), "\(text)")
      #expect(text.contains(whyRefused), "\(text)")
      #expect(try one.reviewed.lines(of: "read") == [], "\(text)")
      #expect(try one.written() == [], "\(text)")
      _ = try one.reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The host is open")
      let mended = try made()
      #expect(mended.end == .exited(0), "\(mended.text)")
    }
  }

  @Test func aBranchIsRefusedAtOnceWhereAHostThatItsReviewerNeedsIsClosed() throws {
    try withABranch { branch in
      let reviewed = branch.reviewed
      try reviewed.needTheHost()
      _ = try reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed")
      let (end, text) = try reviewed.started(
        withTheTask: Data("Add a kite.\n".utf8),
        [try besideTheTests("one-gate"), "review", "branch", "kites"], by: nothingFound)
      #expect(end == .exited(77), "\(text)")
      #expect(text.contains(whyRefused), "\(text)")
      #expect(try reviewed.lines(of: "read") == [], "\(text)")
      #expect(try branch.noted() == [], "\(text)")
      #expect(try reviewed.idsOfTheFindings() == [], "\(text)")
    }
  }

  /// The machine that makes the review knows what its reviewer needs, and the one that gave it out writes nothing either.
  @Test(arguments: KindOfReview.allCases)
  func aGivenReviewWhoseReviewerNeedsAClosedHostIsWrittenNowhere(kind: KindOfReview) throws {
    try withOne(kind, daysAgo: 3) { one in
      try one.reviewed.needTheHost()
      try one.reviewed.giveToThisProgram()
      let before = try one.reviewed.notedOnAnyCommit(by: "fake")
      _ = try one.reviewed.pushed(
        ["one-gate.json": gateThatCloses], "The host is closed", daysAgo: 3)
      let (end, text) = try one.reviewed.waiting(by: nothingFound)
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains(whyRefused), "\(text)")
      #expect(text.contains("ended with exit status 77: "), "\(text)")
      #expect(try one.reviewed.lines(of: "read") == [], "\(text)")
      #expect(try one.reviewed.notedOnAnyCommit(by: "fake") == before, "\(text)")
      #expect(try one.written() == [], "\(text)")
    }
  }

  /// The second entry has the review at once, so that the run ends well, and the first is given none, by no later run either.
  @Test(arguments: KindOfReview.allCases)
  func theNextReviewerHasWhatAClosedHostKeepsFromTheFirst(kind: KindOfReview) throws {
    try withOne(kind, daysAgo: 3) { one in
      let reviewed = one.reviewed
      try reviewed.add(reviewer: "other", atOnce: 1)
      try reviewed.needTheHost()
      let before = try reviewed.notedOnAnyCommit(by: "fake")
      let tip = try reviewed.pushed(
        ["one-gate.json": gateThatCloses], "The host is closed", daysAgo: 3)
      let script = "echo \"$who\" >>\"$home/order\"; \(nothingFound)"
      let (end, text) = try reviewed.waiting(by: script)
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains(whyRefused), "\(text)")
      #expect(!text.contains("tried again in"), "\(text)")
      // the range goes on to the commit that closes the host
      let line = one.line.replacing("fake a-model", with: "other a-model")
      let its = kind == .range ? line.replacing("..\(one.commit) ", with: "..\(tip) ") : line
      let noted = try reviewed.notedOnAnyCommit(by: "other")
      #expect(noted.contains("\(its)0"), "\(noted)\n\(text)")
      let later = try reviewed.waiting(by: script)
      #expect(later.end == .exited(0), "\(later.text)")
      #expect(try reviewed.notedOnAnyCommit(by: "other") == noted, "\(later.text)")
      #expect(Set(try reviewed.lines(of: "order")) == ["other"], "\(text)\n\(later.text)")
      #expect(try reviewed.notedOnAnyCommit(by: "fake") == before, "\(text)\n\(later.text)")
      #expect(try one.written() == [], "\(text)\n\(later.text)")
    }
  }

  /// With no other entry the run fails by it, asks nobody, and leaves no pause: the next one reviews once the list is mended.
  @Test func aRunFailsWhereNoReviewerIsLeftThatDoesNotNeedAClosedHost() throws {
    try withOne(.range, daysAgo: 3) { one in
      let reviewed = one.reviewed
      try reviewed.needTheHost()
      _ = try reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed", daysAgo: 3)
      let before = try reviewed.notedOnAnyCommit(by: "fake")
      let (end, text) = try reviewed.waiting(by: nothingFound)
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains(whyRefused), "\(text)")
      #expect(text.contains("fake: nothing begun"), "\(text)")
      #expect(try reviewed.lines(of: "read") == [], "\(text)")
      #expect(try reviewed.notedOnAnyCommit(by: "fake") == before, "\(text)")
      #expect(try one.written() == [], "\(text)")
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The host is open", daysAgo: 3)
      let mended = try reviewed.waiting(by: nothingFound)
      #expect(mended.end == .exited(0), "\(mended.text)")
      #expect(try reviewed.lines(of: "read").count == 1, "\(mended.text)")
    }
  }

  /// The one that needs no closed host has had its turn, by which nothing is due for it now: its quota was spent on the plan, or it
  /// failed the range or the part. That the other would have it but for the host fails no run.
  @Test(arguments: KindOfReview.allCases)
  func aRunEndsWellWhereTheReviewerThatNeedsNoClosedHostHasHadItsTurn(kind: KindOfReview) throws {
    try withOne(kind, daysAgo: 3) { one in
      let reviewed = one.reviewed
      try reviewed.add(reviewer: "other", atOnce: 1)
      try reviewed.needTheHost()
      _ = try reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed", daysAgo: 3)
      let its = kind == .plan ? "echo 'QUOTA SPENT'; exit 1" : "exit 3"
      let script = "echo \"$who\" >>\"$home/order\"; \(its)"
      let first = try reviewed.waiting(by: script)
      #expect(first.end == .exited(kind == .plan ? 0 : 1), "\(first.text)")
      let turns = try reviewed.lines(of: "order")
      #expect(Set(turns) == ["other"], "\(first.text)")
      let next = try reviewed.waiting(by: script)
      #expect(next.end == .exited(0), "\(next.text)")
      #expect(next.text.contains(whyRefused), "\(next.text)")
      #expect(try reviewed.lines(of: "order") == turns, "\(next.text)")
      if kind != .plan {
        #expect(next.text.contains(" by other: "), "\(next.text)")
        #expect(!next.text.contains(" by fake: "), "\(next.text)")
        #expect(next.text.contains("; kite waits until "), "\(next.text)")
      }
    }
  }

  /// The one that needs a closed host never reads the plan, so the spent quota of the only other one is noted, and the gate lets
  /// the work through as it does after a run of what waits. Asked by its own name it refuses.
  @Test(arguments: [[], ["--reviewer", "other"]])
  func theSpentQuotaOfAPlanWaitsForNoReviewerThatNeedsAClosedHost(asked: [String]) throws {
    try withOne(.plan) { one in
      let reviewed = one.reviewed
      try reviewed.add(reviewer: "other", atOnce: 1)
      try reviewed.needTheHost()
      _ = try reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed")
      func byHand(_ words: [String]) throws -> (end: End, text: String) {
        try reviewed.started(
          [try besideTheTests("one-gate"), "review", "plan", one.commit] + words,
          by: "echo \"$who\" >>\"$home/order\"; echo 'QUOTA SPENT'; exit 1")
      }
      let named = try byHand(["--reviewer", "fake"])
      #expect(named.end == .exited(1), "\(named.text)")
      #expect(named.text.contains(whyRefused), "\(named.text)")
      #expect(try reviewed.lines(of: "order") == [], "\(named.text)")
      let (end, text) = try byHand(asked)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.lines(of: "order") == ["other"], "\(text)")
      #expect(text.components(separatedBy: whyRefused).count == 2, "\(text)")
      #expect(try one.noted() == [], "\(text)")
      let noted = try reviewed.noted(on: one.commit, by: "other")
      #expect(noted.count == 1, "\(noted)\n\(text)")
      #expect(
        text.contains("the gate lets the work on plans/a.md through, as each quota is spent"),
        "\(text)")
    }
  }

  /// A repository has one baseline, so one that its reviewer can never read would keep out the one of a reviewer that can.
  @Test func aBaselineOfAReviewerThatNeedsAClosedHostIsRefused() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.add(reviewer: "other", atOnce: 1)
      let both = try Data(contentsOf: URL(fileURLWithPath: "\(reviewed.home)/\(machineFile)"))
      try reviewed.change { machine in
        let reviewers = try #require(machine["reviewers"] as? [[String: Any]])
        machine["reviewers"] = Array(reviewers.dropLast())
      }
      try reviewed.needTheHost()
      let tip = try reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed")
      let alone = try reviewed.review("baseline", "--reviewer", "fake")
      #expect(alone.end == .exited(1), "\(alone.text)")
      #expect(alone.text.contains(whyRefused), "\(alone.text)")
      #expect(!alone.text.contains("one-gate review baseline"), "\(alone.text)")
      try both.write(to: URL(fileURLWithPath: "\(reviewed.home)/\(machineFile)"))
      try reviewed.needTheHost()
      let refused = try reviewed.review("baseline", "--reviewer", "fake", tip)
      #expect(refused.end == .exited(1), "\(refused.text)")
      #expect(refused.text.contains(whyRefused), "\(refused.text)")
      #expect(
        refused.text.contains(": one-gate review baseline --reviewer other \(tip)"),
        "\(refused.text)")
      #expect(try reviewed.noted(on: tip) == [], "\(refused.text)")
      let made = try reviewed.review("baseline", "--reviewer", "other", tip)
      #expect(made.end == .exited(0), "\(made.text)")
    }
  }

  /// The default branch has opened the host that the reviewer needs, and the range begins where it was closed: it is reviewed with
  /// that host open, and with the other one closed that was taken out beside it.
  @Test func aRangeThatBeginsWhereANeededHostIsClosedIsReviewedOnceMainHasOpenedIt() throws {
    let closesBoth = describedGate(notReviewing: [], closing: [needed, "b.example"])
    try withAReviewedRepository(["README.md": "kite\n", "one-gate.json": closesBoth]) { reviewed in
      try #require(try reviewed.review("range").end == .exited(0))
      let begins = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      try reviewed.needTheHost()
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The hosts are open")
      let (end, text) = try reviewed.review(
        "range", by: "cp \"$hosts\" \"$home/hosts\"; \(nothingFound)")
      #expect(end == .exited(0), "\(text)")
      let hosts = try reviewed.lines(of: "hosts")
      #expect(hosts.last == ":: b.example b.example.", "\(hosts)\n\(text)")
      #expect(!hosts.contains { $0.contains(needed) }, "\(hosts)\n\(text)")
      #expect(
        text.contains(
          "closed them where the range begins, at \(begins.prefix(12)), are the hosts \(needed), "),
        "\(text)")
    }
  }
#endif
