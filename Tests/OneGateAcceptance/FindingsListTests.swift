import Foundation
import OneGate
import OneGateFixtures
import Testing

private let files = [
  "README.md": "kite\n", "port/a.txt": "a\n", "port/deep/b c.txt": "b\n", "app/c.txt": "c\n",
  "app/run": "run\n", "Makefile": "all:\n",
]
private let port = (path: "port/", why: "the port stands still")

private let notWeighed = "not-taken-up"

/// A finding as OneGate writes one: the point is `says`, and what stands around it names a file of the app.
private func finding(
  _ says: String, kind: String = "range", closed: String? = nil
) -> String {
  """
  ---
  state: \(closed == nil ? "open" : "closed")
  kind: \(kind)
  repository: kite
  reviewer: fake
  raised: 2026-12-20T10:00:00+0800\(closed.map { "\noutcome: \($0)\nclosed: 2026-12-21T10:00:00+0800" } ?? "")
  ---
  # A title

  The range's 1 commit, newest first:

  - 1234567 Change app/c.txt

  ## The point

  \(says)

  ## Its proof

  - `kite/x/app/c.txt`

  """
}

/// The ids that the list names, in its order, without `kite/`.
private func listed(_ text: String) -> [String] {
  text.split(separator: "\n").filter { $0.hasPrefix("- kite/") }.map {
    String($0.dropFirst("- kite/".count).prefix { $0 != " " })
  }
}

private func withFindings(
  _ given: [String: String], notReviewing entries: [(path: String, why: String)] = [port],
  _ work: (ReviewedRepository) throws -> Void
) throws {
  try withAReviewedRepository(
    files.merging(["one-gate.json": describedGate(notReviewing: entries)]) { a, _ in a },
    findings: Dictionary(uniqueKeysWithValues: given.map { ("kite/\($0.key).md", $0.value) }), work)
}

/// The points of a part that stands still filled the list that a session is to handle: those of which every file named lies
/// in such a path are counted, and listed where they are asked for. One that names a file outside too, or none that is
/// there, stays in the list, as hiding one that is somebody's costs more than showing one too many.
@Test func thePointsOfPathsThatAreNotReviewedAreToldApart() throws {
  let lying = [
    "in-by-its-line": finding("Where: `port/a.txt:3`, which is wrong."),
    "in-by-the-sandboxs-path": finding("Where: /review/repository/kite/port/a.txt."),
    "in-by-its-end": finding("In a.txt the word is run, see https://example.com/a.html."),
    "in-with-a-blank": finding("Where: port/deep/b c.txt"),
    "in-with-one-that-is-gone": finding("Where: port/a.txt, and port/gone.txt before it."),
    "in-by-its-folder": finding("All of port/deep/ is wrong, port/a.txt first."),
    "in-with-its-proof": finding("Where: port/a.txt. Proof: found/1/run.sh, /tmp/x.txt"),
  ]
  let toHandle = [
    "out-too": finding("port/a.txt breaks app/c.txt."),
    "out-too-by-its-end": finding("port/a.txt breaks c.txt."),
    "out-too-in-a-diff": finding("port/a.txt breaks b/app/c.txt."),
    "out-too-by-one-word": finding("port/a.txt breaks `run`."),
    "out-too-and-gone": finding("port/a.txt broke app/gone.txt."),
    "out-too-at-the-root": finding("port/a.txt breaks the Makefile of all."),
    "out-too-by-a-folder": finding("port/a.txt breaks app/."),
    "out-too-beside-a-quote": finding("port/a.txt breaks app/c.txt\u{2019}s first line."),
    "out-too-beside-a-dash": finding("port/a.txt breaks app/c.txt\u{2014}see below."),
    "none-that-is-there": finding("Where: port/gone.txt"),
    "none": finding("The whole is wrong."),
    "failed": finding("Where: port/a.txt", kind: "failed"),
  ]
  try withFindings(lying.merging(toHandle) { a, _ in a }) { reviewed in
    let (end, text) = try reviewed.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(listed(text).sorted() == toHandle.keys.sorted(), "\(text)")
    #expect(
      text.contains("one-gate review: 12 open findings of kite, all shown here, in "), "\(text)")
    #expect(
      text.contains(
        "\n7 more open findings lie in paths that are not reviewed, port/ (the port stands still): one-gate review "
          + "findings --not-reviewed lists them"), "\(text)")
    let others = try reviewed.review("findings", "--not-reviewed")
    #expect(others.end == .exited(0), "\(others.text)")
    #expect(listed(others.text).sorted() == lying.keys.sorted(), "\(others.text)")
    let newest = try reviewed.review("findings", "--not-reviewed", "--newest", "2")
    #expect(listed(newest.text).count == 2, "\(newest.text)")
    #expect(
      newest.text.contains(
        "Not shown: 5 more such findings. one-gate review findings --not-reviewed lists all 7."),
      "\(newest.text)")
  }
}

/// An entry is read where everybody has it: one that the checkout alone holds, committed or not, hides nothing.
@Test func theEntriesAreReadAtOriginsDefaultBranch() throws {
  try withFindings(["one": finding("Where: port/a.txt")], notReviewing: []) { reviewed in
    try write(["one-gate.json": describedGate(notReviewing: [port])], in: reviewed.checkout)
    try commit("The port stands still", in: reviewed.checkout)
    #expect(listed(try reviewed.review("findings").text) == ["one"])
    try git(["push", "--quiet", "origin", "main"], in: reviewed.checkout)
    let (end, text) = try reviewed.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(listed(text) == [], "\(text)")
    #expect(text.contains("one-gate review: no open finding of kite to handle in "), "\(text)")
    #expect(text.contains("\n1 more open finding lies in paths that are not reviewed"), "\(text)")
  }
}

/// Which findings lie in such a path is not guessed: the whole list is shown, with why, where the clone does not know
/// origin's default branch.
@Test func aCloneThatDoesNotKnowOriginsBranchListsEveryFindingAndSaysSo() throws {
  try withFindings(["one": finding("Where: port/a.txt")]) { reviewed in
    try git(["remote", "set-head", "origin", "--delete"], in: reviewed.checkout)
    let (end, text) = try reviewed.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(listed(text) == ["one"], "\(text)")
    #expect(
      text.contains(
        "\nOf the paths that are not reviewed: which of them lie in paths that are not reviewed is not known, as "
      ),
      "\(text)")
    let asked = try reviewed.review("findings", "--not-reviewed")
    #expect(asked.end == .exited(1), "\(asked.text)")
    #expect(asked.text.contains("git remote set-head origin --auto"), "\(asked.text)")
  }
}

/// Once such a path is reviewed again, the points that nobody weighed are found by their outcome.
@Test func theFindingsThatWereNotTakenUpAreListedWhereAskedFor() throws {
  try withFindings([
    "open": finding("Where: app/c.txt"),
    "not-taken-up": finding("Where: port/a.txt", closed: notWeighed),
    "no-fault": finding("Where: port/a.txt", closed: "no-fault"),
  ]) { reviewed in
    let (end, text) = try reviewed.review("findings", "--not-taken-up")
    #expect(end == .exited(0), "\(text)")
    #expect(listed(text) == ["not-taken-up"], "\(text)")
    #expect(
      text.contains("one-gate review: 1 finding of kite closed as not taken up, all shown here"),
      "\(text)")
    #expect(text.contains("closed 2026-12-21T10:00:00+0800): A title"), "\(text)")
  }
}

#if os(Linux)
  /// A path that is reviewed again brings back the points that nobody weighed while it stood still: how many name its files is
  /// said where the path is said to be due, and in each run while a part of it is open.
  @Test func aPathThatIsReadAgainSaysHowManyOfItsPointsNobodyWeighed() throws {
    try withFindings([
      "one": finding("Where: port/a.txt", closed: notWeighed),
      "both": finding("port/a.txt breaks app/c.txt.", closed: notWeighed),
      "of-the-app": finding("Where: app/c.txt", closed: notWeighed),
      "no-fault": finding("Where: port/a.txt", closed: "no-fault"),
      "open": finding("Where: port/a.txt"),
    ]) { reviewed in
      let said =
        "port/, which is reviewed again, is named by 2 findings that were closed as not taken up: one-gate review findings "
        + "--not-taken-up in the checkout lists the repository's"
      let start = try reviewed.review("range")
      try #require(start.end == .exited(0), "\(start.text)")
      #expect(!start.text.contains("taken up"), "\(start.text)")
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened")
      let opened = try reviewed.review("range", by: findsNothing)
      #expect(opened.end == .exited(0), "\(opened.text)")
      #expect(opened.text.contains(said), "\(opened.text)")
      let waited = try reviewed.review("waiting", "--each", reviewed.folder)
      #expect(waited.text.contains(said), "\(waited.text)")
      let read = try reviewed.review("range", by: "echo 'Not read: none'; \(findsNothing)")
      #expect(read.end == .exited(0), "\(read.text)")
      let after = try reviewed.review("range")
      #expect(!after.text.contains("taken up"), "\(after.text)")
    }
  }
#endif

#if os(Linux)
  /// The points of a branch that has not landed are its writer's: they stand after the daily ones, under words of their own, no
  /// line begun or counted as those are. Where the branch is gone, whether what was reviewed landed stands beside them.
  @Test func theFindingsOfBranchesAreListedApart() throws {
    try withAReviewedRepository(files, findings: ["kite/daily.md": finding("Where: app/c.txt.")]) {
      reviewed in
      let start = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      var given: [String: String] = [:]
      for name in ["stands", "landed", "gone"] {
        let tip = try reviewed.pushed(["\(name).txt": "x\n"], onTheBranch: name)
        given["kite/of-\(name).md"] = finding("Where: app/c.txt.")
          .replacing(
            "reviewer: fake", with: "reviewer: fake\nreviewed: \(start)..\(tip)\nbranch: \(name)")
      }
      let findings = "\(reviewed.folder)/findings"
      try write(given, in: findings)
      try commit("of branches", in: findings)
      try git(["push", "--quiet", "origin", "main"], in: findings)
      try git(["merge", "--quiet", "--ff-only", "landed"], in: reviewed.checkout)
      try git(["push", "--quiet", "origin", "main", ":landed", ":gone"], in: reviewed.checkout)
      let (end, text) = try reviewed.review("findings")
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("one-gate review: 1 open finding of kite, all shown here"), "\(text)")
      #expect(listed(text) == ["daily"], "\(text)")
      #expect(
        text.contains("\nOf branches that were reviewed before they landed, 3 open findings: "),
        "\(text)")
      func line(_ name: String) throws -> String {
        let begins = "- of the branch \(name): kite/of-\(name) (range, raised "
        return String(
          try #require(
            text.split(separator: "\n").first { $0.hasPrefix(begins) }, "\(name)\n\(text)"))
      }
      #expect(try line("stands").hasSuffix(": A title"), "\(text)")
      #expect(try line("landed").hasSuffix("[what was reviewed has landed]"), "\(text)")
      #expect(
        try line("gone").contains(
          "[the branch is gone from origin, and its default branch does not hold "),
        "\(text)")
      // so many of each are shown, as the newest daily one is hidden by none of a branch
      let newest = try reviewed.review("findings", "--newest", "1").text
      #expect(listed(newest) == ["daily"], "\(newest)")
      #expect(newest.contains("\nNot shown: 2 more of branches."), "\(newest)")
      // the words that a session is told where no daily one is open
      let closed = try reviewed.review(
        "close", "kite/daily", "kite/of-landed", "no-fault", "It holds.")
      #expect(closed.end == .exited(0), "\(closed.text)")
      try git(
        ["remote", "set-url", "origin", "\(reviewed.folder)/no/kite.git"], in: reviewed.checkout)
      let none = try reviewed.review("findings").text
      #expect(none.contains("one-gate review: no open finding of kite "), "\(none)")
      #expect(none.contains("which of them origin still has is not known, as "), "\(none)")
      #expect(none.contains("\n- of the branch stands: kite/of-stands ("), "\(none)")
    }
  }

  /// A session mends a point on the branch before it lands, so a commit that only the branch holds closes it.
  @Test func aFindingOfABranchIsClosedByACommitOfTheBranch() throws {
    try withAReviewedRepository(files, findings: ["kite/one.md": finding("Where: app/c.txt.")]) {
      reviewed in
      let mend = try reviewed.pushed(["app/c.txt": "mended\n"], onTheBranch: "side")
      let (end, text) = try reviewed.review("close", "kite/one", "mended", mend)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.ofTheFindings("show", "main:kite/one.md").contains("mended \(mend)"))
    }
  }
  /// A finding of two branches on one commit is of a branch that origin has while either is there. Once both are gone and the
  /// clone lacks the default branch's last commit, whether what was reviewed landed is not known.
  @Test func aBranchThatIsGoneIsNotJudgedWithoutTheDefaultBranchsLastCommit() throws {
    try withAReviewedRepository(files) { reviewed in
      let start = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      let tip = try reviewed.pushed(["a.txt": "x\n"], onTheBranch: "one")
      try git(["push", "--quiet", "origin", "one:two"], in: reviewed.checkout)
      let findings = "\(reviewed.folder)/findings"
      try write(
        [
          "kite/of-two.md": finding("Where: app/c.txt.")
            .replacing(
              "reviewer: fake",
              with: "reviewer: fake\nreviewed: \(start)..\(tip)\nbranch: one two")
        ], in: findings)
      try commit("of two branches", in: findings)
      try git(["push", "--quiet", "origin", "main"], in: findings)
      func line() throws -> String {
        let (end, text) = try reviewed.review("findings")
        #expect(end == .exited(0), "\(text)")
        let begins = "- of the branches one and two: kite/of-two ("
        return String(
          try #require(text.split(separator: "\n").first { $0.hasPrefix(begins) }, "\(text)"))
      }
      try git(["push", "--quiet", "origin", ":one"], in: reviewed.checkout)
      #expect(try line().hasSuffix(": A title"))
      // main moves on elsewhere, so this clone does not hold its last commit
      let elsewhere = "\(reviewed.folder)/elsewhere"
      try git(
        ["clone", "--quiet", "\(reviewed.folder)/kite.git", elsewhere], in: reviewed.folder)
      try write(["more.txt": "more\n"], in: elsewhere)
      try commit("more", in: elsewhere)
      try git(["push", "--quiet", "origin", "main", ":two"], in: elsewhere)
      #expect(
        try line().hasSuffix(
          "[the branch is gone from origin, and whether its default branch holds what was reviewed is not known here: git "
            + "fetch origin, then ask again]"))
    }
  }
#endif
