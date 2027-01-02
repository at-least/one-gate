import Foundation
import OneGate
import OneGateFixtures
import Testing

/// A `one-gate.json` whose entries of "not-reviewed" are `entries`, each a path and why, and which closes `hosts` to its
/// reviews; none of either where it is empty. Its gate runs on Linux alone, as one on both has two reviews of each range.
func describedGate(
  notReviewing entries: [(path: String, why: String)], closing hosts: [String] = []
) -> String {
  let list = entries.map {
    "    {\n      \"path\": \"\($0.path)\",\n      \"why\": \"\($0.why)\"\n    }"
  }.joined(separator: ",\n")
  let key =
    (entries.isEmpty ? "" : "  \"not-reviewed\": [\n\(list)\n  ],\n")
    + (hosts.isEmpty
      ? ""
      : "  \"hosts-closed-to-reviews\": [\n\(hosts.map { "    \"\($0)\"" }.joined(separator: ",\n"))\n  ],\n")
  return """
    {
      "systems": ["linux"],
    \(key)  "parts": [
        {
          "part": "app",
          "steps": [
            {
              "step": "unit",
              "run": ["true"],
              "always-runs": true,
              "fix": "mend it"
            }
          ]
        }
      ]
    }

    """
}

private let files = [
  "README.md": "kite\n", "port/a.txt": "a\n", "port/deep/b.txt": "b\n", "app/c.txt": "c\n",
]

/// What `one-gate standard` says of a repository with `entries`.
private func standard(_ entries: [(path: String, why: String)]) throws -> (end: End, text: String) {
  let gate = describedGate(notReviewing: entries)
  return try inRepository(files.merging(["one-gate.json": gate]) { given, _ in given }) { folder in
    let (end, text) = try oneGate("standard", in: folder)
    return (end, text)
  }
}

/// A file, a folder with its /, and the whole repository are what an entry names.
@Test(arguments: [["port/", "app/c.txt"], ["./"]])
func anEntryOfAFileAFolderOrEverythingMeetsTheStandard(paths: [String]) throws {
  let (end, text) = try standard(paths.map { ($0, "it stands still") })
  #expect(end == .exited(0), "\(text)")
}

/// Entries, each a path and why, and what the refusal of them says.
private let mistakenEntries: [(KeyValuePairs<String, String>, String)] = [
  (
    ["port/": ""],
    "one-gate.json:6: \"why\" of an entry of \"not-reviewed\" is the string \"\", empty"
  ),
  (["port/": "  "], "one-gate.json:6: \"why\" of an entry of \"not-reviewed\" is blank: write why"),
  (["part/": "x"], "names \"part/\", which names no file that git lists: write \"port/\""),
  (["port/*": "x"], "names \"port/*\", which names no file that git lists: "),
  (["port": "x"], "names \"port\", which is a folder: write it with its /, \"port/\""),
  (["README.md/": "x"], "names \"README.md/\", which is a file: write \"README.md\""),
  (["./port/": "x"], "write it from the root with nothing before it, \"port/\""),
  (["one-gate.json": "x"], "names \"one-gate.json\", which is always reviewed"),
  (
    ["port/": "x", "port/deep/": "y"],
    "one-gate.json:9: \"port/deep/\" of \"not-reviewed\" is inside \"port/\", another entry"
  ),
  (
    ["port/deep/b.txt": "x", "./": "y"],
    "one-gate.json:5: \"port/deep/b.txt\" of \"not-reviewed\" is inside \"./\""
  ),
  (["port\u{2028}x/": "x"], "which holds a line's end or another control character"),
  (["port/": "x", "port/": "y"], "one-gate.json:9: \"not-reviewed\" names \"port/\" twice"),
]

/// Each mistake in an entry is refused with its line and what to write, as an entry that holds nothing would leave a session
/// to believe that its path is not reviewed.
@Test(arguments: mistakenEntries)
func aMistakenEntryIsRefusedByTheStandard(
  entries: KeyValuePairs<String, String>, refusal: String
) throws {
  let (end, text) = try standard(entries.map { ($0.key, $0.value) })
  #expect(end == .exited(1), "\(text)")
  #expect(text.contains(refusal), "\(text)")
}

/// An entry that lacks one of its two keys is told which.
@Test func anEntryWithoutItsPathOrItsReasonIsRefused() throws {
  let gate = describedGate(notReviewing: [("port/", "x")]).replacing(
    "\"path\": \"port/\",\n      \"why\"", with: "\"path\": \"port/\" }, { \"why\"")
  try inRepository(files.merging(["one-gate.json": gate]) { given, _ in given }) { folder in
    let (end, text) = try oneGate("standard", in: folder)
    #expect(end == .exited(1), "\(text)")
    for (line, key) in [(4, "why"), (5, "path")] {
      #expect(
        text.contains(
          "one-gate.json:\(line): an entry of \"not-reviewed\" has no \"\(key)\": add \"\(key)\": "),
        "\(text)")
    }
  }
}

#if os(Linux)
  /// `work` is given a repository of `files` with `entries` in its `one-gate.json`, and the commit its reviewer's ranges
  /// begin after.
  func withRangesBegun(
    notReviewing entries: [(path: String, why: String)], ids: String = "sha1",
    _ work: (_ reviewed: ReviewedRepository, _ start: String) throws -> Void
  ) throws {
    let gate = describedGate(notReviewing: entries)
    let files = files.merging(["one-gate.json": gate]) { given, _ in given }
    try withAReviewedRepository(files, ids: ids) { reviewed in
      let (end, text) = try reviewed.review("range")
      try #require(end == .exited(0), "\(text)")
      try work(reviewed, try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout))
    }
  }

  private let port = (path: "port/", why: "the port stands still")

  /// What a reviewer does that finds nothing, once it has kept its prompt in the home.
  let findsNothing = "printf %s \"$last\" >\"$home/prompt\"; echo 'Points raised: 0'"

  extension ReviewedRepository {
    /// The prompt of the reviewer that `findsNothing` was, nil where none was started since it was asked for last.
    func promptGiven() throws -> String? {
      let file = "\(home)/prompt"
      guard FileManager.default.fileExists(atPath: file) else { return nil }
      defer { try? FileManager.default.removeItem(atPath: file) }
      return try String(contentsOfFile: file, encoding: .utf8)
    }
  }

  /// Nothing of such a range is asked of a reviewer, whose quota it would take. Its first line is that of any finished
  /// range, which an older OneGate reads, and the second says what was passed over.
  @Test func aRangeOfPathsThatAreNotReviewedAloneStartsNoReviewer() throws {
    try withRangesBegun(notReviewing: [port, ("app/c.txt", "it is made")]) { reviewed, start in
      _ = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let tip = try reviewed.pushed(["port/a.txt": "c\n", "app/c.txt": "d\n"], "Both")
      let (end, text) = try reviewed.review("range")
      #expect(end == .exited(0), "\(text)")
      #expect(
        try reviewed.noted(on: tip) == [
          "fake a-model range \(start)..\(tip) 0",
          "fake a-model not-reviewed \(start)..\(tip) 2 port/",
          "fake a-model not-reviewed \(start)..\(tip) 1 app/c.txt",
        ], "\(text)")
      #expect(
        text.contains(
          "no reviewer was started, as each commit of the range changes only paths that are not reviewed, port/ (the port "
            + "stands still), app/c.txt (it is made)"), "\(text)")
      let again = try reviewed.review("range")
      #expect(again.text.contains("the default branch's tip, is reviewed already"), "\(again.text)")
    }
  }

  /// A round could else free its own work of a review: an entry counts from the range after the one that brought it, and
  /// the range in which it goes is read whole again. The note of each names the entry.
  @Test func anEntryFreesNothingOfTheRangeThatBringsItOrTakesItAway() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      _ = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let brings = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [port])], "The port stands still")
      let first = try reviewed.review("range", by: findsNothing)
      #expect(first.end == .exited(0), "\(first.text)")
      let prompt = try #require(try reviewed.promptGiven(), "\(first.text)")
      #expect(!prompt.contains("not reviewed"), "\(prompt)")
      #expect(
        try reviewed.noted(on: brings) == [
          "fake a-model range \(start)..\(brings) 0",
          "fake a-model not-reviewed-came \(start)..\(brings) port/",
        ])

      let freed = try reviewed.pushed(["port/a.txt": "c\n"], "The port again")
      let second = try reviewed.review("range")
      #expect(second.end == .exited(0), "\(second.text)")
      #expect(
        try reviewed.noted(on: freed) == [
          "fake a-model range \(brings)..\(freed) 0",
          "fake a-model not-reviewed \(brings)..\(freed) 1 port/",
        ])

      _ = try reviewed.pushed(["port/a.txt": "d\n"], "The port once more")
      let takes = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened")
      let third = try reviewed.review("range", by: findsNothing)
      #expect(third.end == .exited(0), "\(third.text)")
      let last = try #require(try reviewed.promptGiven(), "\(third.text)")
      #expect(!last.contains("not reviewed"), "\(last)")
      #expect(
        try reviewed.noted(on: takes) == [
          "fake a-model range \(freed)..\(takes) 0",
          "fake a-model not-reviewed-went \(freed)..\(takes) port/",
        ])
    }
  }

  /// The package would not build without the files, so they stand in the reviewer's copy, and the prompt says which are not
  /// reviewed, why, and the one point of them that is wanted.
  @Test func aMixedRangesReviewerIsToldWhatIsNotReviewedAndHasItsFiles() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, start in
      _ = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let tip = try reviewed.pushed(["app/c.txt": "d\n"], "The app")
      let (end, text) = try reviewed.review(
        "range", by: "[ \"$(cat \"$copy/port/a.txt\")\" = b ] || exit 8; \(findsNothing)")
      #expect(end == .exited(0), "\(text)")
      let prompt = try #require(try reviewed.promptGiven(), "\(text)")
      #expect(
        prompt.contains(
          "These paths are not reviewed, by \"not-reviewed\" of one-gate.json: port/ (the port stands still). "
        ),
        "\(prompt)")
      #expect(
        prompt.contains(
          "One exception: a fault in one of them that breaks what is under review is a point"),
        "\(prompt)")
      #expect(
        try reviewed.noted(on: tip) == [
          "fake a-model range \(start)..\(tip) 0",
          "fake a-model not-reviewed \(start)..\(tip) 1 port/",
        ])
    }
  }

  /// The entries are the one place that says what no reviewer sees, so a change of them is seen, under "./" too.
  @Test func theDescriptionIsReviewedThoughEverythingElseIsNot() throws {
    try withRangesBegun(notReviewing: [("./", "it stands still")]) { reviewed, start in
      let passed = try reviewed.pushed(["app/c.txt": "d\n", "README.md": "reed\n"], "All of it")
      let first = try reviewed.review("range")
      #expect(first.end == .exited(0), "\(first.text)")
      #expect(
        try reviewed.noted(on: passed).last == "fake a-model not-reviewed \(start)..\(passed) 1 ./")
      let tip = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [("./", "nobody works on it")])], "Why")
      let second = try reviewed.review("range", by: findsNothing)
      #expect(second.end == .exited(0), "\(second.text)")
      #expect(try reviewed.promptGiven() != nil, "\(second.text)")
      #expect(try reviewed.noted(on: tip) == ["fake a-model range \(passed)..\(tip) 0"])
    }
  }

  /// An entry that stands in the checkout's files alone is nobody's yet.
  @Test func anEntryThatIsNotCommittedFreesNothing() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      _ = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      try write(["one-gate.json": describedGate(notReviewing: [port])], in: reviewed.checkout)
      let (end, text) = try reviewed.review("range", by: findsNothing)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.promptGiven() != nil, "\(text)")
    }
  }

  /// A merge changes what it took from none of its parents, so one that joins two histories of the port starts no reviewer,
  /// though it differs from each parent by the other's files, and one that writes a file of the app besides does.
  @Test(arguments: [false, true])
  func aMergeIsTakenForWhatItWritesItself(writesTheApp: Bool) throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, start in
      let checkout = reviewed.checkout
      try git(["switch", "--quiet", "--create", "side", start], in: checkout)
      try write(["port/deep/b.txt": "side\n"], in: checkout)
      try commit("The side", in: checkout)
      try git(["switch", "--quiet", "main"], in: checkout)
      let app = try reviewed.pushed(["app/c.txt": "d\n"], "The app")
      let reviewedApp = try reviewed.review("range", by: findsNothing)
      try #require(reviewedApp.end == .exited(0), "\(reviewedApp.text)")
      _ = try reviewed.promptGiven()
      try git(["merge", "--quiet", "--no-commit", "side"], in: checkout)
      let tip = try reviewed.pushed(writesTheApp ? ["app/c.txt": "e\n"] : [:], "The merge")
      let (end, text) = try reviewed.review("range", by: findsNothing)
      #expect(end == .exited(0), "\(text)")
      #expect(try (reviewed.promptGiven() != nil) == writesTheApp, "\(text)")
      #expect(
        try reviewed.noted(on: tip) == [
          "fake a-model range \(app)..\(tip) 0",
          "fake a-model not-reviewed \(app)..\(tip) 1 port/",
        ], "\(text)")
    }
  }

  /// A merge that takes the side's old copy of a file that main had changed writes nothing itself by git's word, as it took each
  /// file from one parent as it was. The range takes that change back all the same, so a reviewer has it.
  @Test func aMergeThatTakesBackAFileOfTheAppIsReviewed() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, start in
      let checkout = reviewed.checkout
      try git(["switch", "--quiet", "--create", "side", start], in: checkout)
      try write(["port/deep/b.txt": "side\n"], in: checkout)
      try commit("The side", in: checkout)
      try git(["switch", "--quiet", "main"], in: checkout)
      let mended = try reviewed.pushed(["app/c.txt": "mended\n"], "The app is mended")
      let ofTheMend = try reviewed.review("range", by: findsNothing)
      try #require(ofTheMend.end == .exited(0), "\(ofTheMend.text)")
      _ = try reviewed.promptGiven()
      try git(["merge", "--quiet", "--no-commit", "side"], in: checkout)
      try git(["checkout", "--quiet", start, "--", "app"], in: checkout)
      let tip = try reviewed.pushed([:], "The merge")
      let printed = try gitAnswer(
        ["show", "--format=", "--name-only", "--diff-merges=combined", tip], in: checkout)
      try #require(printed == "")
      let (end, text) = try reviewed.review("range", by: findsNothing)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.promptGiven() != nil, "\(text)")
      #expect(try reviewed.noted(on: tip).contains("fake a-model range \(mended)..\(tip) 0"))
    }
  }

  /// The timer's run gives each reviewer one turn, which a range that starts none does not take: the next one due has it.
  @Test func aRangeThatStartsNoReviewerTakesNoTurnOfTheTimers() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      // another repository beside it, whose range is due later
      let reed = try reviewed.another("reed")
      let passed = try reviewed.pushed(["port/a.txt": "b\n"], "The port", daysAgo: 3)
      _ = try reed.pushed(["README.md": "a reed\n"], "The reed", daysAgo: 2)
      let (end, text) = try reviewed.waiting(by: findsNothing)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.noted(on: passed).count == 2, "\(text)")
      #expect(try reviewed.promptGiven()?.contains("The repository is reed.") == true, "\(text)")
      #expect(
        text.contains(
          "fake: ranges 1, ranges that ask nobody anything 1"), "\(text)")
    }
  }

  /// One that the standard would refuse, as a gate that was not run lets it in, frees nothing, and that is said.
  @Test(arguments: [
    (#""not-reviewed": [{ "path": "port/", "why": " " }],"#, "is no entry of \"not-reviewed\""),
    (#""not-reviewed": "port/","#, "is no entry of \"not-reviewed\""),
  ])
  func anEntryWrittenWrongFreesNothingAndIsSaid(key: String, said: String) throws {
    let wrong = describedGate(notReviewing: []).replacing(
      "  \"parts\"", with: "  \(key)\n  \"parts\"")
    try withAReviewedRepository(files.merging(["one-gate.json": wrong]) { given, _ in given }) {
      reviewed in
      try #require(try reviewed.review("range").end == .exited(0))
      _ = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let (end, text) = try reviewed.review("range", by: findsNothing)
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains(said), "\(text)")
      #expect(try reviewed.promptGiven() != nil, "\(text)")
    }
  }

  /// A range that begins at a file that is no JSON is reviewed whole, once the file is mended: where the default branch has it
  /// so still, no review of the repository begins (`HostsClosedToReviewsTests`).
  @Test func aDescriptionThatIsNoJSONWhereTheRangeBeginsFreesNothingAndIsSaid() throws {
    let gate = describedGate(notReviewing: [port])
    let wrong = gate.replacing("\"parts\"", with: "parts")
    try withAReviewedRepository(files.merging(["one-gate.json": wrong]) { given, _ in given }) {
      reviewed in
      try #require(try reviewed.review("range").end == .exited(0))
      _ = try reviewed.pushed(["port/a.txt": "b\n", "one-gate.json": gate], "The port")
      let (end, text) = try reviewed.review("range", by: findsNothing)
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("is no JSON, at line "), "\(text)")
      #expect(try reviewed.promptGiven() != nil, "\(text)")
    }
  }

  /// A plan holds work back until it is reviewed, so it is, whatever the entries say of its path.
  @Test func aPlanIsReviewedThoughItsPathIsNot() throws {
    try withRangesBegun(notReviewing: [("./", "it stands still")]) { reviewed, _ in
      let plan = try reviewed.pushed(["plans/kite.md": "# The kite\n"], "A plan")
      let (end, text) = try reviewed.review("plan", plan, by: findsNothing)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.promptGiven()?.contains("its plan plans/kite.md") == true, "\(text)")
      #expect(try reviewed.noted(on: plan) == ["fake a-model plan \(plan)^..\(plan) 0"])
    }
  }

  /// A file's name may hold any character but two, and one that git lists beside the commits is no commit.
  @Test func aFileOfAnOddNameIsPassedOverAsAnyOther() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, start in
      let tip = try reviewed.pushed(
        ["port/x\u{1}y": "b\n", "port/\nz": "b\n", "port/\u{e9}": "b\n"], "Odd names")
      let (end, text) = try reviewed.review("range")
      #expect(end == .exited(0), "\(text)")
      #expect(
        try reviewed.noted(on: tip) == [
          "fake a-model range \(start)..\(tip) 0",
          "fake a-model not-reviewed \(start)..\(tip) 1 port/",
        ], "\(text)")
    }
  }

  /// A clone that lacks what the entries are read from does not say that there are none, which would note each as gone; and the
  /// range is noted as failed, as one with no note is due before every other at each run.
  @Test func aRangeWhoseEntriesCannotBeReadIsNotedAsFailed() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, start in
      let tip = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let gate = try gitAnswer(["rev-parse", "\(tip):one-gate.json"], in: reviewed.checkout)
      try FileManager.default.removeItem(
        atPath: "\(reviewed.checkout)/.git/objects/\(gate.prefix(2))/\(gate.dropFirst(2))")
      let (end, text) = try reviewed.review("range", by: findsNothing)
      #expect(end == .exited(1), "\(text)")
      let noted = try reviewed.noted(on: tip)
      #expect(noted.count == 1, "\(text)")
      #expect(noted.first?.hasPrefix("fake a-model range \(start)..\(tip) failed at ") == true)
      #expect(try reviewed.promptGiven() == nil)
      #expect(try reviewed.idsOfTheFindings() == ["kite/failed-range-\(tip.prefix(12))-fake"])
    }
  }
#endif
