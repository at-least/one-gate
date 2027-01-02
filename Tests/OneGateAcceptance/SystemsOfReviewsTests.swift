import Foundation
import OneGate
import OneGateFixtures
import Testing

// The reviews of a repository whose gate runs on Linux and on macOS, each of which has its own review of a range, by the
// stand-ins of ReviewedRepository.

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

extension GateSystem {
  /// As `"systems"` of a one-gate.json names it.
  fileprivate var inTheGate: String { self == .linux ? "linux" : "macOS" }
  /// As `--system` and a line of a note name it.
  fileprivate var asked: String { self == .linux ? "linux" : "macos" }
  fileprivate var theOther: GateSystem { self == .linux ? .macOS : .linux }
}

/// What a command does that has the review it is given made elsewhere: it notes the line of a finished one on origin's `tip`.
/// `kind` is that of the line, as `range-linux`.
private func notes(_ kind: String, _ range: String, on tip: String, by reviewer: String = "fake")
  -> String
{
  "git --git-dir \"$home/../kite.git\" -c user.name=other -c user.email=other@example.com notes "
    + "--ref refs/notes/commit-review/\(reviewer) append --message \"\(reviewer) a-model \(kind) \(range) 0\" \(tip)"
}

extension ReviewedRepository {
  /// `one-gate review branch` with its words and a task.
  fileprivate func branch(_ words: String..., by script: String = "exit 9") throws -> (
    end: End, text: String
  ) {
    try started(
      withTheTask: Data("Do it.\n".utf8),
      [try besideTheTests("one-gate"), "review", "branch"] + words, by: script)
  }

  /// The machine's file with two entries whose reviews `give` has made: `mac`, which has them made on either system and has
  /// none of a commit that Claude wrote, and `lin`, which has them made on Linux alone.
  fileprivate func giveToMacAndLin(to script: String) throws {
    try give(to: script)
    try change { machine in
      let entry: [String: Any] = ["model": "a-model", "at-once": 1]
      let words = ["\(home)/give", "{repository}"]
      machine["reviewers"] = [
        entry.merging([
          "name": "mac", "given-to": words + ["{system}"],
          "never-reviews-commits-written-by": ["Claude"],
        ]) { $1 },
        entry.merging(["name": "lin", "given-to": words]) { $1 },
      ]
      machine["shown"] = nil
      machine["memory"] = nil
    }
  }

  /// From now on git reads no message of a commit once the home's file `given` is there, so that who wrote a commit is not
  /// known after the first review that was given to a command.
  fileprivate func letNoMessageBeReadAfterAReviewIsGiven() throws {
    let git = try answer(["sh", "-c", "command -v git"], in: home)
      .trimmingCharacters(in: .newlines)
    try write(
      [
        "bin/git": """
        #!/bin/sh
        home=${0%/bin/*}
        case "$*" in
          *--no-walk=unsorted*) [ ! -f "$home/given" ] || { echo "no message is read" >&2; exit 1; } ;;
        esac
        exec "\(git)" "$@"

        """
      ], in: home)
    try makeExecutable("\(home)/bin/git")
  }
}

/// What ends the review of a branch on its second system before a reviewer is asked there is no end of the first one's, whose
/// line is on origin: no reviewer was started for what is left, and nothing is said of findings that could not be read.
@Test func aSecondSystemThatNoReviewerWasStartedForIsNotTakenForOneThatWasNoted() throws {
  try withRangesBegun { reviewed, start in
    let tip = try reviewed.pushed(["ios/b": "1\n", "server/a": "1\n"], onTheBranch: "both")
    try reviewed.giveTheSystem(to: notes("range-$1", "\(start)..\(tip)", on: tip))
    try reviewed.change { machine in
      var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
      reviewers[0]["never-reviews-commits-written-by"] = ["agy"]
      machine["reviewers"] = reviewers
    }
    try reviewed.letNoMessageBeReadAfterAReviewIsGiven()
    let (end, text) = try reviewed.branch("both")
    #expect(text.contains("no message is read"), "\(text)")
    #expect(try reviewed.lines(of: "given").count == 1, "\(text)")
    #expect(
      try reviewed.noted(on: tip) == ["fake a-model range-linux \(start)..\(tip) 0"], "\(text)")
    #expect(end == .exited(77), "\(text)")
  }
}

/// A system that the repository's gate does not run on is no word that a machine could mend: whichever command names it is
/// refused, and no reviewer is started.
@Test(arguments: GateSystem.allCases)
func aSystemThatTheGateDoesNotRunOnIsRefusedByEachReviewByHand(system: GateSystem) throws {
  let asked = system.theOther.asked
  try withRangesBegun(on: [system.inTheGate]) { reviewed, start in
    try reviewed.giveTheSystem(to: "exit 3")
    let tip = try reviewed.pushed(["server/a": "1\n"], onTheBranch: "kites")
    let ofABranch = try reviewed.branch("kites", "--system", asked)
    let ofARange = try reviewed.review("range", "--system", asked)
    for (end, text) in [ofABranch, ofARange] {
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("--system \(asked) asks for what the gate of "), "\(text)")
      #expect(text.contains("it runs on \(system.rawValue) alone"), "\(text)")
    }
    #expect(try reviewed.lines(of: "given") == [])
    #expect(try reviewed.noted(on: tip) == [])
  }
}

/// `review one` is refused too, whichever system this machine runs. Where that is the one its words name, a range that has no
/// file of it would else be noted as reviewed on it, by a line that nothing reads; where it is not, another machine would be
/// asked for what none can make.
@Test(arguments: GateSystem.allCases)
func oneReviewForASystemThatTheGateDoesNotRunOnIsRefusedAndNotNoted(system: GateSystem) throws {
  let asked = system.theOther.asked
  try withRangesBegun(on: [system.inTheGate]) { reviewed, start in
    let ofTheBranch = try reviewed.pushed(["server/b": "1\n"], onTheBranch: "kites")
    let tip = try reviewed.pushed(["server/a": "1\n"], "A change")
    for (kind, last) in [("range", tip), ("branch", ofTheBranch)] {
      let (end, text) = try reviewed.started(
        withTheTask: Data("Do it.\n".utf8),
        [
          try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake", kind,
          "\(start)..\(last)", "--system", asked,
        ], by: "echo read >>\"$home/read\"")
      #expect(end == .exited(1), "\(kind)\n\(text)")
      #expect(
        text.contains("--system \(asked) asks for what the gate of "), "\(kind)\n\(text)")
      #expect(try reviewed.noted(on: last) == [], "\(kind)\n\(text)")
    }
    #expect(try reviewed.lines(of: "read") == [])
  }
}

/// A part that the other system reads is begun by no reviewer of this one's, and nothing of it is noted: whoever sent it
/// reads which system it needs.
@Test func aPartOfTheOtherSystemStartsNoReviewer() throws {
  let here = GateSystem.current
  try withRangesBegun(on: [here.theOther.inTheGate]) { reviewed, start in
    let tip = try reviewed.pushed(["ios/b": "1\n"], "A change")
    let kind = here == .linux ? "range-macos" : "range"
    try reviewed.note("fake a-model \(kind) \(start)..\(tip) 0", on: tip)
    try reviewed.note("fake a-model not-reviewed-went \(start)..\(tip) ios/", on: tip)
    let before = try reviewed.noted(on: tip)
    let (end, text) = try reviewed.one(
      "part", "ios/", tip, "1-of-1", by: "echo read >>\"$home/read\"; exit 9")
    #expect(end == .exited(77), "\(text)")
    #expect(text.contains("is to be reviewed on \(here.theOther.rawValue), as "), "\(text)")
    #expect(text.contains("and this machine runs \(here.rawValue)"), "\(text)")
    #expect(try reviewed.lines(of: "read") == [], "\(text)")
    #expect(try reviewed.noted(on: tip) == before, "\(text)")
  }
}

/// A reviewer that has no review made on a system is none that may review there: no command names it for that, and what
/// waits for that system alone is said to wait for nobody.
@Test func whatNoReviewerOfASystemMayReviewIsSentToNoneThatCannot() throws {
  try withRangesBegun { reviewed, start in
    try reviewed.giveToMacAndLin(to: "exit 3")
    let message = "Both\n\nCo-Authored-By: Claude <noreply@example.com>"
    try write(["ios/b": "1\n", "server/a": "1\n"], in: reviewed.checkout)
    let tip = try reviewed.pushed(["ios/c": "1\n"], message, daysAgo: 2)
    try git(["switch", "--quiet", "--create", "both"], in: reviewed.checkout)
    _ = try reviewed.committed(["ios/d": "1\n", "server/d": "1\n"], message)
    try git(["push", "--quiet", "origin", "both"], in: reviewed.checkout)
    try git(["switch", "--quiet", "main"], in: reviewed.checkout)

    let ofARange = try reviewed.review("range", "--reviewer", "mac", "--system", "macos")
    #expect(ofARange.end == .exited(1), "\(ofARange.text)")
    let ofABranch = try reviewed.branch("both", "--reviewer", "mac", "--system", "macos")
    #expect(ofABranch.end == .exited(1), "\(ofABranch.text)")
    for (_, text) in [ofARange, ofABranch] {
      #expect(text.contains("mac does not review "), "\(text)")
      #expect(
        text.contains("nor may another entry that has a review made on macOS"), "\(text)")
      #expect(!text.contains("--reviewer lin"), "\(text)")
    }
    // on Linux it may, and the command that has it reviewed there says for which system
    let onLinux = try reviewed.branch("both", "--reviewer", "mac", "--system", "linux")
    #expect(onLinux.end == .exited(1), "\(onLinux.text)")
    #expect(
      onLinux.text.contains(
        "one-gate review branch both --reviewer lin --system linux < <the task>"),
      "\(onLinux.text)")

    let waiting = try reviewed.waiting()
    let held = "1 commits wait, and its ranges are held up at \(tip.prefix(12)), as "
    #expect(
      waiting.text.contains("on macOS: \(held)no reviewer may review what waits there first"),
      "\(waiting.text)")
    #expect(waiting.text.contains("lin has no review made on macOS"), "\(waiting.text)")
    #expect(
      try reviewed.lines(of: "given").allSatisfy { !$0.contains("macos") }, "\(waiting.text)")
  }
}

/// A reviewer that is named and has no review made on macOS is said to be that, and not that no entry of the file has one.
@Test func aNamedReviewerThatCannotReviewOnASystemIsSaidToBeTheOne() throws {
  try withRangesBegun { reviewed, start in
    let tip = try reviewed.pushed(["ios/b": "1\n", "server/a": "1\n"], onTheBranch: "both")
    try reviewed.giveToMacAndLin(
      to: notes("range-linux", "\(start)..\(tip)", on: tip, by: "lin"))
    let (end, text) = try reviewed.branch("both", "--reviewer", "lin")
    #expect(end == .exited(77), "\(text)")
    #expect(
      try reviewed.noted(on: tip, by: "lin") == ["lin a-model range-linux \(start)..\(tip) 0"],
      "\(text)")
    #expect(
      text.contains("none of the reviewers asked, lin, has a review made on macOS"), "\(text)")
    #expect(!text.contains("no entry of "), "\(text)")
  }
}

extension ReviewedRepository {
  /// The one review that the command was given since this was asked for last, by the words it was started with. `text` is
  /// what the run said.
  fileprivate func theOneGiven(_ text: String) throws -> String {
    let given = try lines(of: "given")
    try #require(given.count == 1, "\(given)\n\(text)")
    try FileManager.default.removeItem(atPath: "\(home)/given")
    return given[0]
  }
}

/// A plan is Linux's whatever the gate runs on, and is named with no `--system`, as it is no system's.
@Test(arguments: [["linux"], ["macOS"], ["linux", "macOS"]])
func aPlanIsGivenToTheCommandAsLinuxs(systems: [String]) throws {
  try withRangesBegun(on: systems) { reviewed, _ in
    let commit = try reviewed.pushed(["plans/a.md": "# A plan\n"], "A plan")
    try reviewed.giveTheSystem(to: "exit 81")
    let (_, text) = try reviewed.review("plan", commit)
    #expect(
      try reviewed.theOneGiven(text)
        == "kite linux one-gate review one --reviewer fake plan \(commit)", "\(text)")
  }
}

/// A part is read on macOS where the gate runs there alone, and else on Linux: the command is told, and the review's own
/// words name none.
@Test(arguments: [
  (["linux"], "linux"), (["macOS"], "macos"), (["linux", "macOS"], "linux"),
])
func aPartIsGivenToTheCommandForTheSystemThatReadsIt(systems: [String], told: String) throws {
  try withRangesBegun(on: systems) { reviewed, start in
    let tip = try reviewed.pushed(["ios/b": "1\n"], "A change")
    // a line that names no system counts for both
    let kind = systems == ["macOS"] ? "range-macos" : "range"
    try reviewed.note("fake a-model \(kind) \(start)..\(tip) 0", on: tip)
    try reviewed.note("fake a-model not-reviewed-went \(start)..\(tip) ios/", on: tip)
    try reviewed.giveTheSystem(to: "exit 81")
    let (_, text) = try reviewed.review("range")
    #expect(
      try reviewed.theOneGiven(text)
        == "kite \(told) one-gate review one --reviewer fake part ios/ \(tip) 1-of-1", "\(text)")
  }
}

/// A command that is told the system has it in the words of a branch's review too, and one that is told of none has the words
/// that it was always given, which are Linux's.
@Test func aBranchIsGivenToTheCommandWithItsSystemWhereThatIsToldOfOne() throws {
  try withRangesBegun { reviewed, start in
    for (system, file) in [("linux", "server/a"), ("macos", "ios/b")] {
      let tip = try reviewed.pushed([file: "\(system)\n"], onTheBranch: system)
      try reviewed.giveTheSystem(to: "exit 81")
      let (_, text) = try reviewed.branch(system)
      #expect(
        try reviewed.theOneGiven(text)
          == "kite \(system) one-gate review one --reviewer fake branch \(start)..\(tip) --system \(system)",
        "\(text)")
      guard system == "linux" else { continue }
      try reviewed.give(to: "exit 81")
      let legacy = try reviewed.branch(system)
      #expect(
        try reviewed.theOneGiven(legacy.text)
          == "kite one-gate review one --reviewer fake branch \(start)..\(tip)", "\(legacy.text)")
    }
  }
}

/// Each system's review of a branch tells and counts its own points: as many as the line of the other counts do not stand in
/// for one that it lacks.
@Test(arguments: [(ofMacOS: 1, status: Int32(0)), (2, 82)])
func theFindingsOfABranchAreToldAndCountedBySystem(ofMacOS: Int, status: Int32) throws {
  try withRangesBegun { reviewed, start in
    let tip = try reviewed.pushed(["ios/b": "1\n", "server/a": "1\n"], onTheBranch: "both")
    let id = "kite/range-\(tip.prefix(12))-fake"
    let points = [(1, "linux", "A fault of Linux"), (2, "macos", "A fault of macOS")]
    let findings = "\(reviewed.folder)/findings"
    try write(
      Dictionary(
        uniqueKeysWithValues: points.map { number, system, title in
          (
            "\(id)-\(number).md",
            """
            ---
            state: open
            kind: range
            reviewer: fake
            system: \(system)
            reviewed: \(start)..\(tip)
            ---
            # \(title)

            Where: a file.

            """
          )
        }), in: findings)
    try commit("the points", in: findings)
    try git(["push", "--quiet", "origin", "main"], in: findings)
    try reviewed.note("fake a-model range-linux \(start)..\(tip) 1", on: tip)
    try reviewed.note("fake a-model range-macos \(start)..\(tip) \(ofMacOS)", on: tip)

    let (end, text) = try reviewed.branch("both")
    #expect(end == .exited(status), "\(text)")
    for (number, _, title) in points {
      let said = text.components(separatedBy: "one-gate review: \(id)-\(number): \(title) (")
      #expect(said.count == 2, "\(text)")
    }
    #expect(!text.contains("the line of fake counts 1 points"), "\(text)")
    #expect(
      text.contains("the line of fake counts 2 points, and ") == (status == 82), "\(text)")
    #expect(!text.contains("holds 2 of them"), "\(text)")
  }
}

#if os(Linux)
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
