import Foundation
import OneGate
import OneGateFixtures
import Testing

// The reviews of a repository whose gate runs on Linux and on macOS, each of which has its own review of a range, by the
// stand-ins of ReviewedRepository on a machine that runs Linux.

#if os(Linux)
  /// A gate that runs on `systems`, of which a step on macOS alone reads ios/ where that is one of them.
  private func gate(of systems: [String]) -> String {
    let onMacOS =
      #"{"step": "screens", "run": ["true"], "reads": ["ios"], "only-on": "macOS", "fix": "mend it"}, "#
    return """
      {"systems": [\(systems.map { "\"\($0)\"" }.joined(separator: ", "))], "parts": [{"part": "app", "steps": [
        \(systems == ["linux", "macOS"] ? onMacOS : "")
        {"step": "unit", "run": ["true"], "always-runs": true, "fix": "mend it"}]}]}

      """
  }

  /// `work` is given a repository with that gate, and the commit that the ranges begin after, for both systems.
  private func withRangesBegun(
    on systems: [String] = ["linux", "macOS"],
    _ work: (_ reviewed: ReviewedRepository, _ start: String) throws -> Void
  ) throws {
    let files = ["README.md": "kite\n", "ios/a": "a\n", "one-gate.json": gate(of: systems)]
    try withAReviewedRepository(files) { reviewed in
      let start = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      try reviewed.note("fake a-model start \(start)", on: start)
      try work(reviewed, start)
    }
  }

  extension ReviewedRepository {
    fileprivate func one(_ words: String..., by script: String) throws -> (end: End, text: String) {
      try started(
        [try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake"] + words, by: script)
    }

    /// The reviews of `fake` are given to `give`, whose own words end with `{system}`.
    fileprivate func giveTheSystem(to script: String) throws {
      try give(to: script)
      try change { machine in
        var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
        reviewers[0]["given-to"] = ["\(home)/give", "{repository}", "{system}"]
        machine["reviewers"] = reviewers
      }
    }
  }

  /// What a reviewer does that keeps the list of the files it is to judge, and finds nothing.
  private let keepsTheList =
    "if [ -f \"$range/files-to-review.txt\" ]; then cp \"$range/files-to-review.txt\" \"$home/list\"; fi\n"
    + nothingFound

  /// Linux's review judges the files that its list names, and its line leaves macOS's review to be made.
  @Test func aRangeOfBothSystemsIsReviewedForLinuxWithTheListOfItsFiles() throws {
    try withRangesBegun { reviewed, start in
      let tip = try reviewed.pushed(
        ["server/b": "1\n", "server/a\n": "1\n", "ios/b": "1\n"], "Both")
      let (end, text) = try reviewed.review("range", by: keepsTheList)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.lines(of: "list") == ["\"server/a\\n\"", "server/b"], "\(text)")
      #expect(
        try reviewed.promptGiven()?.contains(
          "the 2 files that /review/range/files-to-review.txt names")
          == true, "\(text)")
      #expect(
        try reviewed.noted(on: tip) == ["fake a-model range-linux \(start)..\(tip) 0"], "\(text)")
      #expect(text.contains("what is macOS's to review is left as it is"), "\(text)")
    }
  }

  /// A range of one system's files starts no reviewer for the other, whose line says 0 points of itself alone; and the one
  /// whose files they are has no list, as all of the range is its own.
  @Test func aRangeThatHasNoFileOfASystemAsksNobodyThere() throws {
    try withRangesBegun { reviewed, start in
      let tip = try reviewed.pushed(["ios/b": "1\n"], "Of macOS")
      let (end, text) = try reviewed.review(
        "range", "--system", "linux", by: "echo started >\"$home/read\"")
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.lines(of: "read") == [], "\(text)")
      #expect(
        try reviewed.noted(on: tip) == ["fake a-model range-linux \(start)..\(tip) 0"], "\(text)")
      let last = try reviewed.pushed(["server/a": "1\n"], "Of Linux")
      let own = try reviewed.review("range", "--system", "linux", by: keepsTheList)
      #expect(own.end == .exited(0), "\(own.text)")
      #expect(try reviewed.lines(of: "read") == ["read"], "\(own.text)")
      #expect(try reviewed.lines(of: "list") == [], "\(own.text)")
      #expect(
        try reviewed.noted(on: last) == ["fake a-model range-linux \(tip)..\(last) 0"],
        "\(own.text)")
    }
  }

  /// A one-gate.json that does not read divides nothing, and is no reason to leave the range unread: the log and the finding
  /// say so.
  @Test func aRangeWhoseGateDoesNotReadIsLinuxsWholeAndIsSaid() throws {
    try withRangesBegun { reviewed, start in
      let tip = try reviewed.pushed(
        ["one-gate.json": "{\"a-key-of-a-later-version\": true}\n", "ios/b": "1\n"],
        "Of a later version")
      let (end, text) = try reviewed.review("range", by: onePointFound)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.noted(on: tip) == ["fake a-model range \(start)..\(tip) 1"], "\(text)")
      let why = "one-gate.json of \(tip.prefix(12)) does not read: "
      #expect(text.contains(why), "\(text)")
      let id = try #require(try reviewed.idsOfTheFindings().first)
      #expect(try reviewed.ofTheFindings("show", "main:\(id).md").contains(why), "\(text)")
    }
  }

  /// A review for macOS is begun by no machine of Linux's, whether the words say so or the gate of the repository does:
  /// nothing of it is noted, and whoever sent it reads which system it needs.
  @Test func aReviewForTheOtherSystemStartsNoReviewer() throws {
    for (systems, more) in [(["linux", "macOS"], ["--system", "macos"]), (["macOS"], [])] {
      try withRangesBegun(on: systems) { reviewed, start in
        let tip = try reviewed.pushed(["ios/b": "1\n"], "Of macOS")
        let words = ["range", "\(start)..\(tip)"] + more
        let (end, text) = try reviewed.started(
          [try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake"] + words,
          by: nothingFound)
        #expect(end == .exited(77), "\(text)")
        #expect(text.contains("is to be reviewed on macOS, as "), "\(text)")
        #expect(text.contains("and this machine runs Linux"), "\(text)")
        #expect(try reviewed.lines(of: "read") == [], "\(text)")
        #expect(try reviewed.noted(on: tip) == [], "\(text)")
      }
    }
  }

  @Test func aSystemThatIsNoneIsRefused() throws {
    try withRangesBegun { reviewed, start in
      let tip = try reviewed.pushed(["ios/b": "1\n"], "Of macOS")
      for system in ["macOS", "bogus"] {
        let (end, text) = try reviewed.one(
          "range", "\(start)..\(tip)", "--system", system, by: nothingFound)
        #expect(end == .exited(1), "\(text)")
        #expect(text.contains("--system takes linux or macos"), "\(text)")
      }
    }
  }

  /// An entry that says nothing of a system sends what is Linux's, in the words it always had, and what is macOS's waits,
  /// which the run says with what would have it reviewed: that fails no run, and no line says that it was reviewed.
  @Test func whatNoReviewerCanReviewWaitsAndIsSaid() throws {
    try withRangesBegun { reviewed, start in
      let tip = try reviewed.pushed(["ios/b": "1\n", "server/a": "1\n"], "Both", daysAgo: 2)
      try reviewed.give(
        to:
          "git --git-dir \"$home/../kite.git\" -c user.name=other -c user.email=other@example.com notes --ref refs/notes/commit-review/fake append --message \"fake a-model range-linux \(start)..\(tip) 0\" \(tip)"
      )
      let (end, text) = try reviewed.waiting()
      #expect(end == .exited(0), "\(text)")
      #expect(
        try reviewed.lines(of: "given")
          == ["kite one-gate review one --reviewer fake range \(start)..\(tip)"], "\(text)")
      #expect(
        text.contains(
          "1 commits wait, as no entry of \(reviewed.home)/\(machineFile) has a review made on macOS: add \"{system}\" to the \"given-to\""
        ),
        "\(text)")
      #expect(
        try reviewed.noted(on: tip) == ["fake a-model range-linux \(start)..\(tip) 0"], "\(text)")
    }
  }

  /// One whose command is told the system has each review with that in its own words and in those of the review.
  @Test func aCommandThatTakesASystemIsGivenTheReviewOfEach() throws {
    try withRangesBegun { reviewed, start in
      let tip = try reviewed.pushed(["ios/b": "1\n", "server/a": "1\n"], "Both", daysAgo: 2)
      try reviewed.giveTheSystem(
        to:
          "git --git-dir \"$home/../kite.git\" -c user.name=other -c user.email=other@example.com notes --ref refs/notes/commit-review/fake append --message \"fake a-model range-$1 \(start)..\(tip) 0\" \(tip)"
      )
      let (end, text) = try reviewed.waiting()
      #expect(end == .exited(0), "\(text)")
      #expect(
        try reviewed.lines(of: "given").sorted()
          == ["linux", "macos"].map {
            "kite \($0) one-gate review one --reviewer fake range \(start)..\(tip) --system \($0)"
          }, "\(text)")
      #expect(!text.contains("no entry of "), "\(text)")
      #expect(
        try reviewed.noted(on: tip).sorted()
          == ["linux", "macos"].map { "fake a-model range-\($0) \(start)..\(tip) 0" }, "\(text)")
    }
  }

  /// A branch of files of both is two reviews, Linux's first, and the one that nobody can make has it end as one that no
  /// reviewer was started for, with the flag that asks for the other alone; one of Linux's files needs no other.
  @Test func aBranchIsReviewedForEachSystemWhoseFilesItChanges() throws {
    try withRangesBegun { reviewed, start in
      func branch(_ name: String, _ more: String..., by script: String = nothingFound) throws -> (
        end: End, text: String
      ) {
        try reviewed.started(
          withTheTask: Data("Do it.\n".utf8),
          [try besideTheTests("one-gate"), "review", "branch", name] + more, by: script)
      }
      let both = try reviewed.pushed(
        ["ios/b": "1\n", "server/a": "1\n"], onTheBranch: "both")
      let line = "fake a-model range-linux \(start)..\(both) 0"
      let (end, text) = try branch("both")
      #expect(end == .exited(77), "\(text)")
      #expect(text.contains("nobody reviews the branch both on macOS"), "\(text)")
      #expect(text.contains("--system linux has it reviewed for Linux alone"), "\(text)")
      #expect(try reviewed.noted(on: both) == [line], "\(text)")
      let alone = try branch("both", "--system", "linux")
      #expect(alone.end == .exited(0), "\(alone.text)")
      #expect(alone.text.contains("by the line on origin: \(line)"), "\(alone.text)")
      #expect(try reviewed.lines(of: "read") == ["read"], "\(alone.text)")
      // origin has macOS's line, by whichever machine
      try reviewed.note("fake a-model range-macos \(start)..\(both) 0", on: both)
      let whole = try branch("both")
      #expect(whole.end == .exited(0), "\(whole.text)")

      let server = try reviewed.pushed(["server/c": "1\n"], onTheBranch: "server")
      let ofOne = try branch("server")
      #expect(ofOne.end == .exited(0), "\(ofOne.text)")
      #expect(ofOne.text.contains("changes no file that is macOS's to review"), "\(ofOne.text)")
      #expect(
        try reviewed.noted(on: server) == ["fake a-model range-linux \(start)..\(server) 0"],
        "\(ofOne.text)")
    }
  }
#endif
