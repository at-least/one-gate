import Foundation
import OneGate
import OneGateFixtures
import Testing

// The one review of a branch that `one-gate review one` is given, by the stand-ins of ReviewedRepository.

#if os(Linux)
  /// The branch `kites` of kite, pushed, whose one commit adds a kite on the start of the ranges.
  struct BranchToBeReviewed {
    let reviewed: ReviewedRepository
    let start: String
    let tip: String

    var words: String { "\(start)..\(tip)" }
    /// The line of its review that found nothing.
    var line: String { "fake a-model range \(words) 0" }

    /// `one-gate review one` of it.
    func one(_ words: [String]? = nil, task: String = "Add a kite.\n", by script: String = "exit 9")
      throws -> (end: End, text: String)
    {
      try reviewed.started(
        withTheTask: Data(task.utf8),
        [try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake"]
          + (words ?? ["branch", self.words]), by: script)
    }

    /// Whatever stands of notes of reviews on origin's commit `tip`, by `fake`.
    func noted() throws -> [String] { try reviewed.noted(on: tip) }
  }

  extension ReviewedRepository {
    /// A program with its words in the checkout, with `task` on its standard input.
    func started(withTheTask task: Data, _ command: [String], by script: String) throws -> (
      end: End, text: String
    ) {
      try task.write(to: URL(fileURLWithPath: "\(home)/task-given"))
      return try started(
        ["sh", "-c", "exec \"$@\" <\"$HOME/task-given\"", "sh"] + command, by: script)
    }

    /// `files` committed on the branch `name`, made from the checkout's HEAD where it is not there, and pushed: the commit. The
    /// checkout is on main again after.
    @discardableResult
    func pushed(_ files: [String: String], onTheBranch name: String, daysAgo: Int = 0) throws
      -> String
    {
      let isThere =
        try gitAttempt(["show-ref", "--verify", "refs/heads/\(name)"], in: checkout).end
        == .exited(0)
      try git(["switch", "--quiet"] + (isThere ? [] : ["--create"]) + [name], in: checkout)
      let commit = try committed(files, "On \(name)", daysAgo: daysAgo)
      try git(["push", "--quiet", "origin", name], in: checkout)
      try git(["switch", "--quiet", "main"], in: checkout)
      return commit
    }
  }

  func withABranch(
    files: [String: String] = ["kite.txt": "a kite\n"], daysAgo: Int = 0,
    _ work: (BranchToBeReviewed) throws -> Void
  ) throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let tip = try reviewed.pushed(files, onTheBranch: "kites", daysAgo: daysAgo)
      try work(BranchToBeReviewed(reviewed: reviewed, start: start, tip: tip))
    }
  }

  /// `review one` is told a range by a machine that looked a while ago: it looks at origin itself.
  @Test func aBranchThatIsNamedIsHeldToWhatOriginHasNow() throws {
    try withABranch { branch in
      let reviewed = branch.reviewed
      func ends(_ range: String, _ status: Int32, _ says: String) throws {
        let (end, text) = try branch.one(["branch", range], by: nothingFound)
        #expect(end == .exited(status), "\(range)\n\(text)")
        #expect(text.contains(says), "\(range)\n\(text)")
      }
      try ends("\(branch.start),\(branch.tip)..\(branch.tip)", 1, "from the one commit")
      try ends("\(branch.start.prefix(12))..\(branch.tip)", 1, "by its whole hash")
      let more = try reviewed.pushed(["kite.txt": "two kites\n"], onTheBranch: "kites")
      try ends(branch.words, 79, "no branch of origin ends at \(branch.tip.prefix(12)) any more")
      try ends("\(branch.tip)..\(more)", 79, "and not at \(branch.tip.prefix(12))")
      try git(["push", "--quiet", "origin", "kites:main"], in: reviewed.checkout)
      try ends("\(branch.start)..\(more)", 79, "origin's default branch holds its last commit")
      #expect(try reviewed.lines(of: "read") == [])
    }
  }

  /// It is made with the task from standard input, noted as any range and filed with the branch, and what a daily review is
  /// told of a failure is told of none.
  @Test func oneReviewOfABranchIsMadeWithItsTask() throws {
    try withABranch { branch in
      let failed = try branch.one(by: "exit 3")
      #expect(failed.end == .exited(81), "\(failed.text)")
      #expect(failed.text.contains("ended with exit status 3"), "\(failed.text)")
      #expect(try branch.noted() == [], "\(failed.text)")
      #expect(try branch.reviewed.idsOfTheFindings() == [], "\(failed.text)")
      let (end, text) = try branch.one(
        task: "Add it.\n", by: "cp \"$range/task.txt\" \"$home/task\"\n" + onePointFound)
      #expect(end == .exited(0), "\(text)")
      #expect(try branch.reviewed.lines(of: "task") == ["Add it."], "\(text)")
      #expect(try branch.noted() == ["fake a-model range \(branch.words) 1"], "\(text)")
      let id = "kite/range-\(branch.tip.prefix(12))-fake-1"
      #expect(
        try branch.reviewed.ofTheFindings("show", "main:\(id).md").contains("\nbranch: kites\n"))
      let empty = try branch.one(task: " \n")
      #expect(empty.end == .exited(1), "\(empty.text)")
      #expect(empty.text.contains("the task on standard input is empty"), "\(empty.text)")
    }
  }

  /// A range of a branch that is reviewed is refused with its line and when it was noted.
  @Test func aBranchThatIsReviewedIsRefusedWithItsLineAndItsTime() throws {
    try withABranch { branch in
      try #require(try branch.one(by: nothingFound).end == .exited(0))
      let ran = try branch.one(by: nothingFound)
      #expect(ran.end == .exited(79), "\(ran.text)")
      let today = Date().formatted(.iso8601.year().month().day())
      #expect(
        ran.text.contains("is reviewed already: \(branch.line), noted at \(today)"), "\(ran.text)")
    }
  }
#endif
