import Foundation
import OneGate
import OneGateFixtures
import Testing

// Reviewers whose entries in the machine's file keep them from what some writers wrote, and one that stands by for those commits
// alone, by the stand-ins of ReviewedRepository.

#if os(Linux)
  private let byAgy = "Co-Authored-By: agy (gemini-4-neon high)"
  private let byClaude = "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
  private let byGemini = "Co-Authored-By: Gemini 4 Neon <g@example.com>"
  private let itsWriters: [String: any Sendable] = [
    "never-reviews-commits-written-by": ["agy", "Gemini"]
  ]
  private let standingBy: [String: any Sendable] = [
    "stands-by-for-commits-no-other-entry-may-review": true
  ]

  /// A reviewer that writes down who it is, and finds nothing.
  private let whoReads = "echo \"$who\" >>\"$home/order\"; \(nothingFound)"

  extension ReviewedRepository {
    /// The entries of the machine's file from now on, in this order: `fake`'s, each by its name and with these keys more.
    fileprivate func have(_ entries: [(name: String, keys: [String: Any])]) throws {
      try change { machine in
        let first = try #require((machine["reviewers"] as? [[String: Any]])?.first)
        machine["reviewers"] = entries.map { entry in
          first.merging(entry.keys) { _, given in given }.merging(["name": entry.name]) { $1 }
        }
      }
    }

    /// `fake`, which never reviews what agy wrote, and `standby`, which stands by.
    fileprivate func haveOneThatStandsBy() throws {
      try have([("fake", itsWriters), ("standby", standingBy)])
    }

    /// `file` changed in a commit that has the attribution `lines`, pushed.
    fileprivate func wrote(_ file: String, _ lines: String..., daysAgo: Int = 3) throws -> String {
      try pushed(
        [file: "\(UUID().uuidString)\n"], "Change \(file)\n\n\(lines.joined(separator: "\n"))",
        daysAgo: daysAgo)
    }

    /// The timer's runs until one of them starts no reviewer more, at most five: what they said, and who read, in order.
    fileprivate func waitingUntilNoneReads() throws -> (text: String, readers: [String]) {
      var said = ""
      for _ in 1...5 {
        let before = try lines(of: "order")
        let (end, text) = try waiting(by: whoReads)
        guard end == .exited(0) else { throw Refused("a run of what waits failed:\n\(text)") }
        said += text
        let readers = try lines(of: "order")
        if readers == before { return (said, readers) }
      }
      throw Refused("five runs of what waits each started a reviewer:\n\(said)")
    }

    /// `one-gate review` with `words` and a task on its standard input, by a reviewer that finds nothing.
    fileprivate func asked(_ words: [String]) throws -> (end: End, text: String) {
      try started(
        withTheTask: Data("Add a kite.\n".utf8),
        [try besideTheTests("one-gate"), "review"] + words, by: whoReads)
    }
  }

  /// The words name the writer in whatever case, and of several lines each names one. The next entry of the file has the review.
  @Test(arguments: [
    [byAgy], ["co-authored-by: GEMINI Neon"], [byClaude, byAgy],
  ])
  func aReviewerIsNotGivenACommitOfAWriterThatItsEntryNames(lines: [String]) throws {
    let attribution = lines.joined(separator: "\n")
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.have([("fake", itsWriters), ("other", [:])])
      let tip = try reviewed.wrote("kite.txt", attribution)
      let (text, readers) = try reviewed.waitingUntilNoneReads()
      #expect(readers == ["other"], "\(text)")
      #expect(try reviewed.noted(on: tip) == [], "\(text)")
      #expect(
        try reviewed.noted(on: tip, by: "other") == ["other a-model range \(start)..\(tip) 0"],
        "\(text)")
      let plan = try reviewed.wrote("plans/a.md", attribution, daysAgo: 0)
      let planned = try reviewed.waitingUntilNoneReads()
      #expect(planned.readers == ["other", "other"], "\(planned.text)")
      #expect(
        try reviewed.noted(on: plan, by: "other") == ["other a-model plan \(plan)^..\(plan) 0"],
        "\(planned.text)")
    }
  }

  /// It comes first in the file here, and has nothing for that of what the other may have.
  @Test func anEntryThatStandsByIsGivenWhatNoOtherEntryMayReviewAndNothingElse() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.have([("standby", standingBy), ("fake", itsWriters)])
      let claudes = try reviewed.wrote("plans/a.md", byClaude)
      let first = try reviewed.waitingUntilNoneReads()
      #expect(first.readers == ["fake", "fake"], "\(first.text)")
      #expect(try reviewed.noted(on: claudes, by: "standby") == [], "\(first.text)")
      let agys = try reviewed.wrote("plans/b.md", byAgy)
      let second = try reviewed.waitingUntilNoneReads()
      #expect(second.readers == ["fake", "fake", "standby", "standby"], "\(second.text)")
      #expect(try reviewed.noted(on: agys) == [], "\(second.text)")
      #expect(
        Set(try reviewed.noted(on: agys, by: "standby")) == [
          "standby a-model plan \(agys)^..\(agys) 0",
          "standby a-model range \(claudes)..\(agys) 0",
        ], "\(second.text) from \(start)")
    }
  }

  /// A range ends where the next commit is another reviewer's, so that the one that stands by reads its own commits alone; what
  /// one of them read is read, and the other is given the rest.
  @Test func aRangeIsCutWhereTheWritersLetAnotherReviewerReadOn() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.haveOneThatStandsBy()
      _ = try reviewed.wrote("a.txt", byClaude)
      let claudes = try reviewed.wrote("b.txt", byClaude)
      _ = try reviewed.wrote("c.txt", byAgy)
      let agys = try reviewed.wrote("d.txt", byAgy)
      let tip = try reviewed.wrote("e.txt", "No line of a writer")
      let (text, readers) = try reviewed.waitingUntilNoneReads()
      #expect(readers == ["fake", "standby", "fake"], "\(text)")
      #expect(
        try reviewed.noted(on: claudes) == ["fake a-model range \(start)..\(claudes) 0"], "\(text)")
      #expect(
        try reviewed.noted(on: agys, by: "standby")
          == ["standby a-model range \(claudes)..\(agys) 0"], "\(text)")
      #expect(try reviewed.noted(on: tip) == ["fake a-model range \(agys)..\(tip) 0"], "\(text)")
    }
  }

  /// A merge is read with what it brings, by one that may have each of its commits.
  @Test func aMergeIsReviewedWithWhatItMergesByOneThatMayHaveItAll() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.haveOneThatStandsBy()
      let checkout = reviewed.checkout
      try git(["switch", "--quiet", "--create", "kites"], in: checkout)
      _ = try reviewed.committed(["a.txt": "a\n"], "A kite\n\n\(byAgy)", daysAgo: 3)
      try git(["switch", "--quiet", "main"], in: checkout)
      let before = try reviewed.committed(["b.txt": "b\n"], "Another\n\n\(byClaude)", daysAgo: 3)
      try git(
        ["merge", "--quiet", "--no-ff", "--message", "The kites\n\n\(byClaude)", "kites"],
        in: checkout)
      let merge = try reviewed.wrote("c.txt", byAgy)
      let (text, readers) = try reviewed.waitingUntilNoneReads()
      #expect(readers == ["fake", "standby"], "\(text)")
      #expect(
        try reviewed.noted(on: before) == ["fake a-model range \(start)..\(before) 0"], "\(text)")
      #expect(
        try reviewed.noted(on: merge, by: "standby")
          == ["standby a-model range \(before)..\(merge) 0"], "\(text)")
    }
  }

  private enum Named: String, CaseIterable {
    case range
    case plan
    case branch
    case oneRange
    case onePlan
    case oneBranch
  }

  /// The words that ask `reviewer` for the review, and what the refusal names it as.
  private func words(
    _ named: Named, by reviewer: String, from start: String, to commit: String
  ) -> (asked: [String], instead: String) {
    let range = "\(start)..\(commit)"
    return switch named {
    case .range: (["range", "--reviewer", reviewer], "one-gate review range --reviewer ")
    case .plan:
      (["plan", commit, "--reviewer", reviewer], "one-gate review plan \(commit) --reviewer ")
    case .branch: (["branch", "kites", "--reviewer", reviewer], "one-gate review branch kites ")
    case .oneRange:
      (["one", "--reviewer", reviewer, "range", range], "one-gate review one --reviewer ")
    case .onePlan:
      (["one", "--reviewer", reviewer, "plan", commit], "one-gate review one --reviewer ")
    case .oneBranch:
      (["one", "--reviewer", reviewer, "branch", range], "one-gate review one --reviewer ")
    }
  }

  /// Nobody is started and nothing is noted; the command that the refusal gives has the review made.
  @Test(arguments: Named.allCases, [true, false])
  private func aReviewerAskedForByNameIsRefusedWhatItMayNotReview(named: Named, isOfAgy: Bool)
    throws
  {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.haveOneThatStandsBy()
      let line = isOfAgy ? byAgy : byClaude
      let isOnABranch = named == .branch || named == .oneBranch
      let checkout = reviewed.checkout
      let commit: String
      if isOnABranch {
        try git(["switch", "--quiet", "--create", "kites"], in: checkout)
        commit = try reviewed.committed(["kite.txt": "a\n"], "A kite\n\n\(line)")
        try git(["push", "--quiet", "origin", "kites"], in: checkout)
        try git(["switch", "--quiet", "main"], in: checkout)
      } else {
        commit = try reviewed.wrote("plans/a.md", line)
      }
      let (refused, may) = isOfAgy ? ("fake", "standby") : ("standby", "fake")
      let (asked, instead) = words(named, by: refused, from: start, to: commit)
      let (end, text) = try reviewed.asked(asked)
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("\(refused) does not review "), "\(text)")
      #expect(
        text.contains(
          isOfAgy
            ? "\(commit.prefix(12)) has the line \"\(line)\"" : "it stands by, by \"stands-by-"),
        "\(text)")
      #expect(text.contains("have it reviewed by \(may), which may: "), "\(text)")
      #expect(text.contains(instead), "\(text)")
      #expect(try reviewed.lines(of: "order") == [], "\(text)")
      #expect(try reviewed.noted(on: commit, by: refused) == [], "\(text)")
      let made = try reviewed.asked(words(named, by: may, from: start, to: commit).asked)
      #expect(made.end == .exited(0), "\(made.text)")
      #expect(try reviewed.lines(of: "order") == [may], "\(made.text)")
      #expect(try reviewed.noted(on: commit, by: may).count == 1, "\(made.text)")
    }
  }

  /// A branch is read as one whole, by the first entry that may have each of its commits.
  @Test func aBranchIsReviewedByTheFirstThatMayHaveEachOfItsCommits() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.haveOneThatStandsBy()
      let checkout = reviewed.checkout
      try git(["switch", "--quiet", "--create", "kites"], in: checkout)
      _ = try reviewed.committed(["a.txt": "a\n"], "A kite\n\n\(byAgy)")
      let tip = try reviewed.committed(["b.txt": "b\n"], "Another\n\n\(byClaude)")
      try git(["push", "--quiet", "origin", "kites"], in: checkout)
      let (end, text) = try reviewed.asked(["branch", "kites"])
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("fake is not asked to review "), "\(text)")
      #expect(try reviewed.lines(of: "order") == ["standby"], "\(text)")
      #expect(try reviewed.noted(on: tip, by: "standby").count == 1, "\(text)")
    }
  }

  /// It is said once in a run, which does not fail by it, and the range of another repository and a plan are read all the same.
  @Test func whatNoEntryMayReviewIsSaidOnceAndHoldsNothingElseBack() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.have([("fake", itsWriters), ("other", itsWriters)])
      let another = try reviewed.another("swallow")
      let agys = try reviewed.wrote("a.txt", byAgy)
      _ = try reviewed.wrote("b.txt", byAgy)
      let plan = try reviewed.wrote("plans/a.md", byClaude)
      let read = try another.wrote("c.txt", byClaude)
      let (end, text) = try reviewed.waiting(by: whoReads)
      #expect(end == .exited(0), "\(text)")
      let heldUp =
        "3 commits wait, and its ranges are held up at \(agys.prefix(12)), as no reviewer may review "
      #expect(text.components(separatedBy: heldUp).count == 2, "\(text)")
      let line = try #require(text.split(separator: "\n").first { $0.contains(heldUp) })
      #expect(line.contains("\(reviewed.checkout): "), "\(text)")
      #expect(line.contains("\"\(byAgy)\""), "\(text)")
      #expect(
        line.contains("write into \"reviewers\" of the machine's file \(machineFile) an entry"),
        "\(text)")
      #expect(line.contains("\"stands-by-for-commits-no-other-entry-may-review\": true"), "\(text)")
      #expect(!text.contains("tried again in"), "\(text)")
      #expect(try reviewed.noted(on: plan) == ["fake a-model plan \(plan)^..\(plan) 0"], "\(text)")
      #expect(try reviewed.lines(of: "order").count == 2, "\(text)")
      #expect(
        text.contains("\(another.checkout): reviewed up to its tip, \(read.prefix(12))"), "\(text)")
    }
  }

  /// Where ranges begin is noted by the first that does not stand by, and what waits for that one leaves the other with nothing
  /// that waits.
  @Test func anEntryThatStandsByBeginsNoRangesAndHasNothingWaitingOfAnothers() throws {
    try withAReviewedRepository { reviewed in
      try reviewed.have([("standby", standingBy), ("fake", itsWriters)])
      let start = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      let begun = try reviewed.waiting(by: whoReads)
      #expect(begun.end == .exited(0), "\(begun.text)")
      #expect(try reviewed.noted(on: start) == ["fake a-model start \(start)"], "\(begun.text)")
      #expect(try reviewed.noted(on: start, by: "standby") == [], "\(begun.text)")
      let tip = try reviewed.wrote("a.txt", byClaude, daysAgo: 0)
      let (end, text) = try reviewed.waiting(by: whoReads)
      #expect(end == .exited(0), "\(text)")
      #expect(!text.contains(" by standby: 1 commits"), "\(text)")
      #expect(text.contains(" by fake: 1 commits up to \(tip.prefix(12)) wait"), "\(text)")
      #expect(text.contains("standby: nothing begun"), "\(text)")
      #expect(try reviewed.lines(of: "order") == [], "\(text)")
      let read = try reviewed.asked(["range", "--reviewer", "fake"])
      #expect(read.end == .exited(0), "\(read.text)")
      #expect(try reviewed.noted(on: tip) == ["fake a-model range \(start)..\(tip) 0"], "\(text)")
    }
  }

  /// A baseline's files are read whoever wrote them, agy too, by the reviewer that it was noted for and by no other.
  @Test(arguments: ["fake", "standby"])
  func aBaselineIsReadByAnEntryThatStandsByOnlyWhereItIsNamed(named: String) throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.haveOneThatStandsBy()
      let tip = try reviewed.wrote("a.txt", byAgy)
      let (end, text) = try reviewed.asked(["baseline", "--reviewer", named])
      try #require(end == .exited(0), "\(text)")
      let (said, readers) = try reviewed.waitingUntilNoneReads()
      // the range is the one's that stands by, whoever has the baseline
      #expect(readers.sorted() == [named, "standby"].sorted(), "\(said)")
      #expect(
        try reviewed.noted(on: tip, by: named)
          .contains("\(named) a-model read-part-1-of-1 ./ \(tip) 0"), "\(said)")
    }
  }

  /// A path that is taken out of `not-reviewed` opens parts that are of no baseline: the one that stands by has none of them.
  @Test func aPartOfAnOpenedPathIsNotGivenToAnEntryThatStandsBy() throws {
    try withOne(.part, daysAgo: 3) { one in
      try one.reviewed.have([("standby", standingBy), ("fake", itsWriters)])
      let (text, readers) = try one.reviewed.waitingUntilNoneReads()
      #expect(readers == ["fake"], "\(text)")
      #expect(try one.noted().count == 1, "\(text)")
    }
  }

  private let port = (path: "port/", why: "the port stands still")

  extension ReviewedRepository {
    /// The lines on `commit` that are of a part, as `reviewer` noted them.
    fileprivate func parts(on commit: String, by reviewer: String = "fake") throws -> [String] {
      try noted(on: commit, by: reviewer).filter { $0.contains(" read-part-") }
    }
  }

  /// By hand, where no reviewer is named, a part of a path is given to one that stands by never, and the part of a baseline that
  /// is noted for it is read by it, as the timer's run has it: review range read none of it before, as it asked those alone that do
  /// not stand by.
  @Test func aBaselineOfAnEntryThatStandsByIsReadByHandWhereNoReviewerIsNamed() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      try reviewed.haveOneThatStandsBy()
      let opened = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let path = try reviewed.asked(["range"])
      #expect(path.end == .exited(0), "\(path.text)")
      #expect(try reviewed.lines(of: "order") == ["fake"], "\(path.text)")
      #expect(try reviewed.parts(on: opened).count == 1, "\(path.text)")
      let tip = try reviewed.wrote("a.txt", byClaude)
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      try #require(try reviewed.asked(["baseline", "--reviewer", "standby"]).end == .exited(0))
      let (end, text) = try reviewed.asked(["range"])
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.lines(of: "order") == ["fake", "standby"], "\(text)")
      #expect(!text.contains("no part is read"), "\(text)")
      #expect(text.contains("the next due for standby at "), "\(text)")
      #expect(
        try reviewed.parts(on: tip, by: "standby")
          == ["standby a-model read-part-1-of-1 ./ \(tip) 0"], "\(text)")
    }
  }

  /// By hand too, a part of a path that is of no baseline is given to one that stands by never where no reviewer is named,
  /// even where the other fails its turn: the command fails and nobody else is asked.
  @Test func aPartOfAPathIsNotGivenToAnEntryThatStandsByByHandWhereNoReviewerIsNamed() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      try reviewed.haveOneThatStandsBy()
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let (end, text) = try reviewed.review(
        "range",
        by: """
          echo "$who" >>"$home/order"
          if [ "$who" != fake ]; then echo 'Points raised: 0'; else exit 3; fi
          """)
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("failed by fake, each said above"), "\(text)")
      #expect(try reviewed.lines(of: "order") == ["fake"], "\(text)")
    }
  }

  /// The first review of all in a repository may be a branch's, made by one that stands by as agy wrote its commit: the start
  /// that is noted before its line is the first other entry's, where nothing counts yet and where ranges of an old program count
  /// with no start, as one that stands by notes no start of a repository.
  @Test(arguments: ["start", "range 1234567890abcdef1234567890abcdef12345678.."])
  func aBranchReviewedByOneThatStandsByNotesItsStartByTheFirstOther(before: String) throws {
    try withAReviewedRepository { reviewed in
      try reviewed.haveOneThatStandsBy()
      let checkout = reviewed.checkout
      let start = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
      if before != "start" {
        try reviewed.note("fake a-model \(before)\(start) 0", on: start)
      }
      try git(["switch", "--quiet", "--create", "kites"], in: checkout)
      let tip = try reviewed.committed(["kite.txt": "a kite\n"], "A kite\n\n\(byAgy)")
      try git(["push", "--quiet", "origin", "kites"], in: checkout)
      try git(["switch", "--quiet", "main"], in: checkout)
      let (end, text) = try reviewed.asked(["branch", "kites"])
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("fake is not asked to review the branch kites, as "), "\(text)")
      #expect(try reviewed.lines(of: "order") == ["standby"], "\(text)")
      #expect(
        try reviewed.noted(on: tip, by: "standby") == ["standby a-model range \(start)..\(tip) 0"],
        "\(text)")
      // where ranges of an old program count with no start, the start stands where the next range begins, after them
      #expect(try reviewed.noted(on: start).last == "fake a-model start \(start)", "\(text)")
      #expect(try reviewed.noted(on: start, by: "standby") == [], "\(text)")
      #expect(try reviewed.noted(on: tip, by: "fake") == [], "\(text)")
    }
  }

  /// A path that a range opens is said, once the range is finished, to be due to those that read parts of a path: where one that
  /// stands by finished it, the parts are not said to be due to that one, which reads none but a baseline's.
  @Test func aPathOpenedByARangeOfOneThatStandsByIsSaidDueToTheOthers() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      try reviewed.haveOneThatStandsBy()
      _ = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let opened = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: []), "a.txt": "agy\n"],
        "The port is opened\n\n\(byAgy)")
      let first = try reviewed.asked(["range"])
      #expect(first.end == .exited(0), "\(first.text)")
      #expect(first.text.contains("no reviewer was started"), "\(first.text)")
      #expect(try reviewed.lines(of: "order") == [], "\(first.text)")
      let second = try reviewed.asked(["range"])
      #expect(second.end == .exited(0), "\(second.text)")
      #expect(try reviewed.lines(of: "order") == ["standby"], "\(second.text)")
      #expect(
        second.text.contains(
          "\(reviewed.checkout): port/ went from \"not-reviewed\" in \(opened.prefix(12)) and is read whole as it stood "
            + "there: 1 of 1 part open, the next due for fake at "), "\(second.text)")
      #expect(!second.text.contains("the next due for standby at"), "\(second.text)")
    }
  }

  extension ReviewedRepository {
    /// The machine's file with the reviews of `name` given to the home's program `give`, which does what `script` says, and its
    /// entry first of "reviewers".
    fileprivate func givenFirst(_ name: String, to script: String = "exit 9") throws {
      try give(name, to: script)
      try change { machine in
        var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
        let at = try #require(reviewers.firstIndex { $0["name"] as? String == name })
        reviewers.insert(reviewers.remove(at: at), at: 0)
        machine["reviewers"] = reviewers
      }
    }
  }

  /// A review that the named reviewer may not make is refused with the command that has another make it, and that names one that
  /// reviews here before one whose reviews are given to a command, which review one would give on for ever where it is started.
  @Test func aRefusalNamesAReviewerThatReviewsHereBeforeOneGivenToACommand() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.have([("standby", standingBy), ("fake", itsWriters), ("other", [:])])
      try reviewed.givenFirst("standby")
      let plan = try reviewed.wrote("plans/a.md", byAgy)
      let (end, text) = try reviewed.asked(["one", "--reviewer", "fake", "plan", plan])
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains(
          "have it reviewed by other, which may: one-gate review one --reviewer other plan \(plan)"),
        "\(text)")
      #expect(!text.contains("have it reviewed by standby"), "\(text)")
      let made = try reviewed.asked(["one", "--reviewer", "other", "plan", plan])
      #expect(made.end == .exited(0), "\(made.text)")
      #expect(try reviewed.lines(of: "order") == ["other"], "\(made.text)")
    }
  }

  /// Where the only entry that may have it gives its reviews to a command, the refusal names that one and the machine where its
  /// command is to run, as review one on this machine gives such a review on for ever: the command by hand has it made here all the
  /// same, as it gives it to that program.
  @Test func aRefusalNamesTheMachineOfAReviewerThatIsOnlyGivenToACommand() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.haveOneThatStandsBy()
      let plan = try reviewed.wrote("plans/a.md", byAgy)
      try reviewed.givenFirst(
        "standby",
        to: """
          git --git-dir "\(reviewed.folder)/kite.git" -c user.name=other -c user.email=other@example.com notes \
            --ref refs/notes/commit-review/standby append --message "standby a-model plan \(plan)^..\(plan) 0" \(plan)
          echo 'Points raised: 0'; exit 0
          """)
      let (end, text) = try reviewed.asked(["one", "--reviewer", "fake", "plan", plan])
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains(
          "have it reviewed by standby, which may, on a machine whose file has standby review there: one-gate review one "
            + "--reviewer standby plan \(plan)"), "\(text)")
      #expect(!text.contains("nor may another entry"), "\(text)")
      // which this machine is not
      let here = try reviewed.asked(["one", "--reviewer", "standby", "plan", plan])
      #expect(here.end == .exited(77), "\(here.text)")
      #expect(here.text.contains("gives the reviews of standby to a command"), "\(here.text)")
      let given = try reviewed.review("plan", plan, "--reviewer", "standby")
      #expect(given.end == .exited(0), "\(given.text)")
      #expect(
        try reviewed.lines(of: "given") == [
          "kite one-gate review one --reviewer standby plan \(plan)"
        ], "\(given.text)")
      #expect(
        try reviewed.noted(on: plan, by: "standby") == ["standby a-model plan \(plan)^..\(plan) 0"],
        "\(given.text)")
    }
  }

  private let gateThatCloses = describedGate(notReviewing: [], closing: ["api.example.com"])

  /// What the timer's run says of `fake` where the repository closes a host that it needs.
  private func whyHeld(_ name: String = "fake") -> String {
    "\(name) reviews nothing of this repository, as it cannot work without api.example.com, by \"needs-hosts\" of its entry in "
      + "the machine's file \(machineFile), and \"hosts-closed-to-reviews\" of one-gate.json of "
      + "refs/remotes/origin/main at "
  }

  extension ReviewedRepository {
    /// `name` cannot work without the host from now on.
    fileprivate func needTheHost(by name: String) throws {
      try change { machine in
        var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
        let at = try #require(reviewers.firstIndex { $0["name"] as? String == name })
        reviewers[at]["needs-hosts"] = ["api.example.com"]
        machine["reviewers"] = reviewers
      }
    }
  }

  /// A reviewer that needs a host the repository closes has no part in what is reckoned where another of its kind may have all
  /// that it would, and the run ends well: one that never reviews what a writer wrote is left out by one that reviews everything,
  /// and by nobody that stands by, as such a one is given nothing that it may review, so that what would be due for it fails the
  /// run, and what no other entry may have is read by the one that stands by.
  @Test func aHeldReviewerIsLeftOutByAnotherOfItsKindAlone() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.have([("fake", itsWriters), ("other", [:]), ("standby", standingBy)])
      try reviewed.needTheHost(by: "fake")
      _ = try reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed", daysAgo: 3)
      let claudes = try reviewed.wrote("a.txt", byClaude, daysAgo: 3)
      let (end, text) = try reviewed.waiting(by: whoReads)
      #expect(end == .exited(0), "\(text)")
      #expect(text.components(separatedBy: whyHeld()).count == 2, "\(text)")
      #expect(!text.contains("tried again in"), "\(text)")
      #expect(try reviewed.lines(of: "order") == ["other"], "\(text)")
      #expect(
        try reviewed.noted(on: claudes, by: "other")
          == ["other a-model range \(start)..\(claudes) 0"], "\(text)")
      try reviewed.change { machine in
        machine["reviewers"] = try #require(machine["reviewers"] as? [[String: Any]]).filter {
          $0["name"] as? String != "other"
        }
      }
      let agys = try reviewed.wrote("b.txt", byAgy, daysAgo: 3)
      let agyRead = try reviewed.waiting(by: whoReads)
      #expect(agyRead.end == .exited(0), "\(agyRead.text)")
      #expect(try reviewed.lines(of: "order") == ["other", "standby"], "\(agyRead.text)")
      #expect(
        try reviewed.noted(on: agys, by: "standby") == [
          "standby a-model range \(claudes)..\(agys) 0"
        ],
        "\(agyRead.text)")
      _ = try reviewed.wrote("c.txt", byClaude, daysAgo: 3)
      let held = try reviewed.waiting(by: whoReads)
      #expect(held.end == .exited(1), "\(held.text)")
      #expect(held.text.components(separatedBy: whyHeld()).count == 2, "\(held.text)")
      #expect(
        held.text.contains("one-gate: failed: \(reviewed.checkout), each said above"),
        "\(held.text)")
      #expect(try reviewed.lines(of: "order") == ["other", "standby"], "\(held.text)")
    }
  }

  /// Another of its kind leaves a held reviewer out only where it never reviews nothing, so that it may have all that this one
  /// would: beside one that is kept from the same writers the held one is reckoned with still, its range said by its name and read
  /// by the other, and beside one that is kept from nothing it is left out, and nothing is said of a range of its.
  @Test func aHeldReviewerIsLeftOutByOneThatNeverReviewsNothingAlone() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.have([("fake", itsWriters), ("other", itsWriters)])
      try reviewed.needTheHost(by: "fake")
      _ = try reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed", daysAgo: 3)
      let claudes = try reviewed.wrote("a.txt", byClaude, daysAgo: 3)
      let reckoned = try reviewed.waiting(by: whoReads)
      #expect(reckoned.end == .exited(0), "\(reckoned.text)")
      #expect(
        reckoned.text.contains(
          "\(reviewed.checkout) by fake: 2 commits up to \(claudes.prefix(12)) wait"),
        "\(reckoned.text)")
      #expect(reckoned.text.components(separatedBy: whyHeld()).count == 2, "\(reckoned.text)")
      #expect(try reviewed.lines(of: "order") == ["other"], "\(reckoned.text)")
      #expect(
        try reviewed.noted(on: claudes, by: "other").contains {
          $0.hasPrefix("other a-model range ")
        },
        "\(reckoned.text)")
      try reviewed.change { machine in
        var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
        let at = try #require(reviewers.firstIndex { $0["name"] as? String == "other" })
        reviewers[at].removeValue(forKey: "never-reviews-commits-written-by")
        machine["reviewers"] = reviewers
      }
      _ = try reviewed.wrote("b.txt", byClaude, daysAgo: 3)
      let leftOut = try reviewed.waiting(by: whoReads)
      #expect(leftOut.end == .exited(0), "\(leftOut.text)")
      #expect(!leftOut.text.contains(" by fake: "), "\(leftOut.text)")
      #expect(leftOut.text.components(separatedBy: whyHeld()).count == 2, "\(leftOut.text)")
      #expect(try reviewed.lines(of: "order") == ["other", "other"], "\(leftOut.text)")
    }
  }

  /// A plan that no entry may review waits for nobody, which the timer's run says once, with why each may not and what to write
  /// into the machine's file, and reads on what another wrote.
  @Test func aPlanThatNoEntryMayReviewIsSaidOnceAndWaitsForNobody() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.have([("fake", itsWriters), ("other", itsWriters)])
      let agys = try reviewed.wrote("plans/a.md", byAgy)
      let claudes = try reviewed.wrote("plans/b.md", byClaude)
      let (end, text) = try reviewed.waiting(by: whoReads)
      #expect(end == .exited(0), "\(text)")
      let heldUp = "no reviewer may review the plan of \(agys.prefix(12)): "
      #expect(text.components(separatedBy: heldUp).count == 2, "\(text)")
      let line = try #require(text.split(separator: "\n").first { $0.contains(heldUp) })
      #expect(line.contains("\(reviewed.checkout): \(heldUp)"), "\(text)")
      #expect(
        line.contains("fake does not, as \(agys.prefix(12)) has the line \"\(byAgy)\""), "\(text)")
      #expect(line.contains("; other does not, as "), "\(text)")
      #expect(
        line.contains("write into \"reviewers\" of the machine's file \(machineFile) an entry"),
        "\(text)")
      #expect(try reviewed.lines(of: "order") == ["fake"], "\(text)")
      #expect(try reviewed.noted(on: agys) == [], "\(text)")
      #expect(
        try reviewed.noted(on: claudes) == ["fake a-model plan \(claudes)^..\(claudes) 0"],
        "\(text)")
    }
  }

  /// one-gate review plan with no --reviewer asks those alone that may have the plan, which is said, and where the one that may
  /// has its quota spent, that is noted as the gate lets the work through, as nobody else may read it.
  @Test func aPlanByHandSkipsThoseThatMayNotAndNotesASpentQuotaWhereNoOtherMay() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.haveOneThatStandsBy()
      let plan = try reviewed.wrote("plans/a.md", byAgy)
      let (end, text) = try reviewed.review(
        "plan", plan, by: "echo \"$who\" >>\"$home/order\"; echo 'QUOTA SPENT'; exit 1")
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.contains(
          "one-gate review: fake is not asked to review the plan of \(plan.prefix(12)), as \(plan.prefix(12)) has the line "
            + "\"\(byAgy)\""), "\(text)")
      #expect(try reviewed.lines(of: "order") == ["standby"], "\(text)")
      #expect(
        text.contains("the gate lets the work on plans/a.md through, as each quota is spent"),
        "\(text)")
      #expect(try reviewed.noted(on: plan) == [], "\(text)")
      let noted = try reviewed.noted(on: plan, by: "standby")
      try #require(noted.count == 1, "\(noted)\n\(text)")
      #expect(noted[0].contains("quota"), "\(noted)\n\(text)")
    }
  }

  /// one-gate review range with no --reviewer notes the start by the first that does not stand by, though one that stands by comes
  /// first in the file, cuts the range by the writers of its commits, and refuses where no entry may review what waits first, with
  /// why each may not.
  @Test func aRangeByHandWithNoReviewerNamedIsCutByTheWritersAndRefusedWhereNoneMay() throws {
    try withAReviewedRepository { reviewed in
      // standby first, so that the start is noted by the first that does not stand by and not by the first of the file
      try reviewed.have([("standby", standingBy), ("fake", itsWriters)])
      let checkout = reviewed.checkout
      let start = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
      let begun = try reviewed.asked(["range"])
      #expect(begun.end == .exited(0), "\(begun.text)")
      #expect(try reviewed.noted(on: start) == ["fake a-model start \(start)"], "\(begun.text)")
      #expect(try reviewed.noted(on: start, by: "standby") == [], "\(begun.text)")
      _ = try reviewed.wrote("a.txt", byClaude)
      let claudes = try reviewed.wrote("b.txt", byClaude)
      let agys = try reviewed.wrote("c.txt", byAgy)
      let tip = try reviewed.wrote("d.txt", byAgy)
      let first = try reviewed.asked(["range"])
      #expect(first.end == .exited(0), "\(first.text)")
      #expect(try reviewed.lines(of: "order") == ["fake"], "\(first.text)")
      #expect(
        try reviewed.noted(on: claudes) == ["fake a-model range \(start)..\(claudes) 0"],
        "\(first.text)")
      let second = try reviewed.asked(["range"])
      #expect(second.end == .exited(0), "\(second.text)")
      #expect(
        second.text.contains(
          "fake is not asked to review what waits first in \(checkout), as \(agys.prefix(12)) has the line"
        ), "\(second.text)")
      #expect(try reviewed.lines(of: "order") == ["fake", "standby"], "\(second.text)")
      #expect(
        try reviewed.noted(on: tip, by: "standby") == [
          "standby a-model range \(claudes)..\(tip) 0"
        ],
        "\(second.text)")
    }
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.have([("fake", itsWriters), ("other", itsWriters)])
      let agys = try reviewed.wrote("a.txt", byAgy)
      _ = try reviewed.wrote("b.txt", byAgy)
      let (end, text) = try reviewed.asked(["range"])
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains(
          "no reviewer may review what waits first in \(reviewed.checkout): fake does not, as \(agys.prefix(12)) has the "
            + "line \"\(byAgy)\""), "\(text)")
      #expect(text.contains("; other does not, as "), "\(text)")
      #expect(
        text.contains("write into \"reviewers\" of the machine's file \(machineFile) an entry"),
        "\(text)")
      #expect(try reviewed.lines(of: "order") == [], "\(text)")
    }
  }

  /// Where the reviewer named by one-gate review baseline needs a host the repository closes, the refusal has another reviewer read
  /// the repository, and never one that stands by, which reads a baseline of its own alone: where there is none but such a one, no
  /// command is given.
  @Test func aRefusedBaselineNamesAnotherReviewerThatDoesNotStandBy() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.haveOneThatStandsBy()
      try reviewed.add(reviewer: "other", atOnce: 1)
      try reviewed.needTheHost(by: "fake")
      let tip = try reviewed.pushed(["one-gate.json": gateThatCloses], "The host is closed")
      let withOther = try Data(contentsOf: URL(fileURLWithPath: "\(reviewed.home)/\(machineFile)"))
      try reviewed.change { machine in
        machine["reviewers"] = try #require(machine["reviewers"] as? [[String: Any]]).filter {
          $0["name"] as? String != "other"
        }
      }
      let refused = try reviewed.review("baseline", "--reviewer", "fake")
      #expect(refused.end == .exited(1), "\(refused.text)")
      #expect(refused.text.contains(whyHeld()), "\(refused.text)")
      #expect(
        !refused.text.contains("or have another reviewer read the repository"), "\(refused.text)")
      #expect(!refused.text.contains("--reviewer standby"), "\(refused.text)")
      #expect(try reviewed.noted(on: tip) == [], "\(refused.text)")
      try withOther.write(to: URL(fileURLWithPath: "\(reviewed.home)/\(machineFile)"))
      let named = try reviewed.review("baseline", "--reviewer", "fake")
      #expect(named.end == .exited(1), "\(named.text)")
      #expect(
        named.text.contains(
          "\nor have another reviewer read the repository: one-gate review baseline --reviewer other"
        ), "\(named.text)")
      let made = try reviewed.review("baseline", "--reviewer", "other")
      #expect(made.end == .exited(0), "\(made.text)")
      #expect(
        try reviewed.noted(on: tip, by: "other") == ["other a-model baseline \(tip)"],
        "\(made.text)")
    }
  }

  /// An entry with both keys has those commits alone that name none of its writers and that no other entry may have: what its words
  /// name is given to another that may, and what it and the other may not have holds the ranges up, which is said.
  @Test func anEntryWithBothKeysHasWhatNoOtherMayReviewAndItsWordsNameNot() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.have([
        ("claude", ["never-reviews-commits-written-by": ["Claude"]]),
        (
          "both",
          [
            "never-reviews-commits-written-by": ["Gemini"],
            "stands-by-for-commits-no-other-entry-may-review": true,
          ]
        ),
      ])
      let claudes = try reviewed.wrote("a.txt", byClaude)
      let first = try reviewed.waitingUntilNoneReads()
      #expect(first.readers == ["both"], "\(first.text)")
      #expect(
        try reviewed.noted(on: claudes, by: "both") == [
          "both a-model range \(start)..\(claudes) 0"
        ],
        "\(first.text)")
      #expect(try reviewed.noted(on: claudes, by: "claude") == [], "\(first.text)")
      let geminis = try reviewed.wrote("b.txt", byGemini)
      let second = try reviewed.waitingUntilNoneReads()
      #expect(second.readers == ["both", "claude"], "\(second.text)")
      #expect(
        try reviewed.noted(on: geminis, by: "claude") == [
          "claude a-model range \(claudes)..\(geminis) 0"
        ],
        "\(second.text)")
      #expect(try reviewed.noted(on: geminis, by: "both") == [], "\(second.text)")
      let nobodys = try reviewed.wrote("c.txt", "\(byClaude)\n\(byGemini)")
      let third = try reviewed.waiting(by: whoReads)
      #expect(third.end == .exited(0), "\(third.text)")
      #expect(try reviewed.lines(of: "order") == ["both", "claude"], "\(third.text)")
      let heldUp =
        "commits wait, and its ranges are held up at \(nobodys.prefix(12)), as no reviewer may review what waits there "
      #expect(third.text.components(separatedBy: heldUp).count == 2, "\(third.text)")
      let line = try #require(third.text.split(separator: "\n").first { $0.contains(heldUp) })
      #expect(
        line.contains(
          "claude does not, as \(nobodys.prefix(12)) has the line \"\(byClaude)\""), "\(third.text)"
      )
      #expect(
        line.contains("both does not, as \(nobodys.prefix(12)) has the line \"\(byGemini)\""),
        "\(third.text)")
      for name in ["claude", "both"] {
        #expect(try reviewed.noted(on: nobodys, by: name) == [], "\(third.text)")
      }
    }
  }
#endif
