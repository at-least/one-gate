import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let reviewer = Reviewer(
  name: "fake", model: "a-model", program: "/bin/true", words: ["{prompt}"], copied: [], marks: [],
  environment: [:],
  planPrompt: "/dev/null", rangePrompt: "/dev/null", quotaSpent: "QUOTA SPENT",
  tell: ["true", "{repository}", "{message}"], atOnce: 1)

/// Each line a plan's review notes is one the gate's check of plans reads as the end it was: a count of points as a
/// finished review, a spent quota as one that holds nothing back, and any other failure as neither.
@Test func eachNoteLineIsReadByTheGateAsWhatItSays() {
  let commit = String(repeating: "a", count: 40)
  let finished = planNoteLine(reviewer, commit: commit, isFirst: false, end: .points(3))
  #expect(finished == "fake a-model plan \(commit)^..\(commit) 3")
  #expect(isAFinishedPlanReview(finished))
  #expect(
    isAFinishedPlanReview(planNoteLine(reviewer, commit: commit, isFirst: true, end: .points(0))))
  let spent = planNoteLine(reviewer, commit: commit, isFirst: false, end: .quotaSpent)
  #expect(isAPlanReviewWithNoQuota(spent))
  #expect(!isAFinishedPlanReview(spent))
  let failed = planNoteLine(
    reviewer, commit: commit, isFirst: false, end: .failed("it ended\nwith 3"))
  #expect(failed.hasSuffix(" failed: it ended with 3"))
  #expect(!isAFinishedPlanReview(failed))
  #expect(!isAPlanReviewWithNoQuota(failed))
}

private let noPointsAndAHeading =
  "its last line says 0 points, and lines of it begin as a point's heading does, with #s and a number: 1"

/// A review's end is the count of the last line of its standard output where it exited 0, else a spent quota where either
/// stream says so, the answer only where it holds no point, and else a failure, by itself where the program wrote its answer nowhere it is read.
@Test(
  arguments: [
    (End.exited(0), "### 1. A\n\nPoints raised: 1\n\n", "", ReviewEnd.points(1)),
    (.exited(0), "Nothing found.\nPoints raised: 0", "a warning", .points(0)),
    (.exited(1), "QUOTA SPENT, resets Monday", "", .quotaSpent),
    (.exited(3), "", "QUOTA SPENT, resets Monday", .quotaSpent),
    // a finished answer may quote the words, as of a plan about quotas
    (
      .exited(0), "### 1. QUOTA SPENT is said\n\n### 2. B\nPoints raised: 2", "", .points(2)
    ),
    (.exited(0), "QUOTA SPENT", "", .quotaSpent),
    (.exited(3), "Points raised: 1", "", .failed("the reviewer ended with exit status 3")),
    // a count and points that contradict each other
    (
      .exited(0), "### 1. A\n\nIt breaks.\n\nPoints raised: 0", "",
      .failed("its last line says 0 points, and it holds 1 headings ### <n>. <title>")
    ),
    (
      .exited(0), "### 1. A\n### B\n#### 2. C\nPoints raised: 2", "",
      .failed("its last line says 2 points, and it holds 1 headings ### <n>. <title>")
    ),
    (
      .exited(0), "Points raised: 99999999999999999999", "",
      .failed("its last line gives a count of 20 digits, which is no count of points")
    ),
    // a review of a plan about quotas that quoted the words, then was cut short or broke
    (
      .pastItsBound(of: 2700), "QUOTA SPENT", "",
      .failed("the reviewer ended with \(End.pastItsBound(of: 2700).whatHappened)")
    ),
    (.signaled(9), "", "QUOTA SPENT", .failed("the reviewer ended with \(End.signaled(9))")),
    (.exited(137), "QUOTA SPENT", "", .failed("the reviewer ended with exit status 137")),
    (.exited(255), "", "QUOTA SPENT", .failed("the reviewer ended with exit status 255")),
    (
      .exited(1), "The plan says QUOTA SPENT.\none\ntwo\nthree", "a\n\nb\nc",
      .failed("the reviewer ended with exit status 1")
    ),
    (.exited(1), "one\ntwo\nQUOTA SPENT\n\nthree\n", "", .quotaSpent),
    // a review that broke off after it began its points, of which the words are one's own
    (
      .exited(0), "### 1. The plan matches QUOTA SPENT anywhere", "",
      .failed("its answer does not end with the line Points raised: <n>")
    ),
    (
      .exited(1), "### 1. The plan matches QUOTA SPENT anywhere", "",
      .failed("the reviewer ended with exit status 1")
    ),
    (.exited(1), "### 1. A kite\n", "QUOTA SPENT", .quotaSpent),
    // a point under a heading of another form than the prompt's
    (
      .exited(0), "## 1. A kite\nPoints raised: 0", "", .failed(noPointsAndAHeading)
    ),
    (.exited(0), "### 1) A kite\nPoints raised: 0", "", .failed(noPointsAndAHeading)),
    (.exited(0), "  ### 1. A kite\nPoints raised: 0", "", .failed(noPointsAndAHeading)),
    (.exited(0), "## What was read\n#a\nPoints raised: 0", "", .points(0)),
    (
      .exited(0), "### 1. A\n", "Points raised: 1",
      .failed("its answer does not end with the line Points raised: <n>")
    ),
    (
      .exited(0), " \n", "",
      .failed(
        "the reviewer ended with exit status 0 and wrote nothing on standard output, where its answer is read, nor on "
          + "standard error")
    ),
    (
      .exited(0), "", "Points raised: 1",
      .failed(
        "the reviewer ended with exit status 0 and wrote nothing on standard output, where its answer is read: what it "
          + "wrote is on standard error alone")
    ),
  ])
func aReviewsEndIsReadFromItsAnswer(ended: End, answer: String, errors: String, end: ReviewEnd)
  throws
{
  let its = try reviewEnd(
    ended, answer: answer, errors: errors, quotaSpent: "QUOTA SPENT", notSignedIn: "SIGN IN",
    pointsAre: .headings)
  #expect(its == end)
  // the words of a reviewer that is not signed in are read as those of a spent quota are, and nowhere else
  func with(_ text: String) -> String { text.replacing("QUOTA SPENT", with: "SIGN IN") }
  let read = Result { () throws(NotSignedIn) in
    try reviewEnd(
      ended, answer: with(answer), errors: with(errors), quotaSpent: "QUOTA SPENT",
      notSignedIn: "SIGN IN", pointsAre: .headings)
  }
  switch read {
  case .success(let its): #expect(its == end)
  case .failure(let none):
    #expect(end == .quotaSpent, "\(none)")
    #expect(none.line.contains("SIGN IN"), "\(none)")
  }
}

/// Without the key such an end is a review that failed, as it was before there was one.
@Test func aReviewerWithNoWordsOfASignInFailsByThem() throws {
  let end = try reviewEnd(
    .exited(1), answer: "", errors: "SIGN IN", quotaSpent: "QUOTA SPENT", notSignedIn: nil,
    pointsAre: .files)
  #expect(end == .failed("the reviewer ended with exit status 1"))
}

/// The turn of one that is not signed in is as one that did not begin, though its reviewer was started, and every other error
/// from there on is of a review whose end is lost.
@Test func aReviewerThatIsNotSignedInHadNoTurn() {
  let stage = StageOfATurn.reviewing
  #expect(stage.end(by: NotSignedIn(line: "SIGN IN")) == .notBegun)
  #expect(stage.end(by: Refused("no")) == .notNoted)
}

/// The machine's reviewer is refused with what to write where a key is missing or unknown, where a name
/// would not stand as one word of a note's line, and where a word the review needs is not among its words.
@Test func aWrongReviewerIsRefusedWithWhatToWrite() {
  let all: [String: Any] = [
    "name": "fake", "model": "a-model", "program": "/x", "words": ["{prompt}"], "copied": [],
    "marks": [], "environment": ["A_KEY": "ITS_KEY"], "plan-prompt": "/p", "range-prompt": "/r",
    "quota-spent": "q",
    "tell": ["t", "{repository}", "{message}"], "at-once": 2,
  ]
  func refusal(_ change: (inout [String: Any]) -> Void) -> String {
    var object = all
    change(&object)
    do {
      _ = try Reviewer(object, number: 1, in: "review.json")
      return "no refusal"
    } catch {
      return "\(error)"
    }
  }
  #expect(refusal { _ in } == "no refusal")
  for (said, change) in [
    ("gives no name", { (object: inout [String: Any]) in object["name"] = nil }),
    ("gives no needs-hosts as a list of words", { object in object["needs-hosts"] = "a.example" }),
    ("has an empty needs-hosts", { object in object["needs-hosts"] = [String]() }),
    ("gives no not-signed-in", { object in object["not-signed-in"] = "" }),
    ("gives no range-prompt", { object in object["range-prompt"] = nil }),
    ("a model of letters, digits", { object in object["model"] = "a model" }),
    ("has the key modle", { object in object["modle"] = "m" }),
    ("has no {prompt} among its words", { object in object["words"] = ["-p"] }),
    ("gives no environment as an object", { object in object["environment"] = ["A_KEY"] }),
    (
      "reviewer fake has in its environment a word that is no variable's name",
      { object in object["environment"] = ["A_KEY": "a-key"] }
    ),
    (
      "reviewer fake has HOME in its environment, which each sandbox gives by itself",
      { object in object["environment"] = ["HOME": "A_HOME"] }
    ),
    (
      "reviewer fake has LANG, PATH in its environment",
      { object in object["environment"] = ["PATH": "A_PATH", "LANG": "LANG", "A_KEY": "A_KEY"] }
    ),
    (
      "reviewer fake has CFFIXED_USER_HOME in its environment, which each sandbox gives by itself",
      { object in object["environment"] = ["CFFIXED_USER_HOME": "A_HOME"] }
    ),
    (
      "reviewer fake has TMPDIR in its environment, which each sandbox gives by itself",
      { object in object["environment"] = ["TMPDIR": "TMPDIR"] }
    ),
    ("is no path under the home folder", { object in object["copied"] = ["../x"] }),
    ("gives no at-once", { object in object["at-once"] = nil }),
    ("has the at-once 0, which is no whole number from 1 on", { object in object["at-once"] = 0 }),
    ("has the at-once 1.5, which is no", { object in object["at-once"] = 1.5 }),
    ("has the at-once \"two\", which is no", { object in object["at-once"] = "two" }),
    ("has the at-once true, which is no", { object in object["at-once"] = true }),
    (
      "has the range-commits 0, which is no whole number from 1 on",
      { object in object["range-commits"] = 0 }
    ),
    ("has the range-commits true, which is no", { object in object["range-commits"] = true }),
    ("has the range-commits \"15\", which is no", { object in object["range-commits"] = "15" }),
  ] as [(String, (inout [String: Any]) -> Void)] {
    let refused = refusal(change)
    #expect(refused.contains(said), "\(refused)")
    if !said.contains("model") {
      #expect(refused.contains("write each of \"reviewers\" as {\"name\""), "\(refused)")
    }
  }
}

/// A review's sandbox on macOS finds a swift and an xcodebuild of OneGate's own by those names, so no entry of either kind has
/// one: it is refused as the file is read, before a review is begun that could only fail.
@Test(arguments: ["swift", "xcodebuild"])
func aReviewerNamedAsAProgramOfTheSandboxIsRefused(name: String) {
  let ofAnAgent: [String: Any] = [
    "name": name, "model": "a-model", "program": "/x", "words": ["{prompt}"], "copied": [],
    "marks": [], "environment": [:], "plan-prompt": "/p", "range-prompt": "/r", "quota-spent": "q",
    "tell": ["{repository}", "{message}"], "at-once": 2,
  ]
  let givenToACommand: [String: Any] = [
    "name": name, "model": "a-model", "at-once": 2, "given-to": ["send", "{repository}"],
  ]
  for entry in [ofAnAgent, givenToACommand] {
    let refused = #expect(throws: Refused.self) {
      try Reviewer(entry, number: 1, in: "review.json")
    }
    #expect(
      refused?.description.hasPrefix(
        "review.json's reviewer \(name) has the name of a program that each review's sandbox on macOS has by itself"
      )
        == true, "\(String(describing: refused))")
  }
}

/// The most commits of a range is a reviewer's own number, in an entry of either kind, and `rangeCommitsBound` where it gives
/// none, so that no machine's file has to change.
@Test func aReviewerMayHaveItsOwnMostCommitsOfARange() throws {
  let ofAnAgent: [String: Any] = [
    "name": "fake", "model": "a-model", "program": "/x", "words": ["{prompt}"], "copied": [],
    "marks": [], "environment": [:], "plan-prompt": "/p", "range-prompt": "/r", "quota-spent": "q",
    "tell": ["{repository}", "{message}"], "at-once": 2,
  ]
  let givenToACommand: [String: Any] = [
    "name": "fake", "model": "a-model", "at-once": 2, "given-to": ["send", "{repository}"],
  ]
  for entry in [ofAnAgent, givenToACommand] {
    func most(_ given: Int?) throws -> Int {
      var entry = entry
      entry["range-commits"] = given
      return try Reviewer(entry, number: 1, in: "review.json").rangeCommits
    }
    #expect(try most(nil) == rangeCommitsBound)
    #expect(try most(15) == 15)
  }
}

/// An entry whose reviews are given to a command has no key of a review made here, as it would do nothing: each is refused with
/// that reason, and a misspelt one as ever.
@Test func aReviewerGivenToACommandHasNoKeyOfTheMachineThatReviews() throws {
  let all: [String: Any] = [
    "name": "fake", "model": "a-model", "at-once": 2, "given-to": ["send", "{repository}"],
  ]
  let one = try Reviewer(all, number: 1, in: "review.json")
  #expect(one.madeBy == .command(["send", "{repository}"]))
  #expect(one.agent == nil)
  #expect(one.atOnce == 2)
  func refusal(of key: String, _ value: Any?) throws -> String {
    var object = all
    object[key] = value
    let refused = #expect(throws: Refused.self) {
      try Reviewer(object, number: 1, in: "review.json")
    }
    return refused?.description ?? ""
  }
  for key in [
    "program", "words", "copied", "marks", "environment", "plan-prompt", "range-prompt",
    "quota-spent", "not-signed-in", "needs-hosts", "tell",
  ] {
    let refused = try refusal(of: key, "a")
    #expect(
      refused.contains("reviewer fake has \(key) beside given-to, which would do nothing here: "),
      "\(refused)")
    #expect(refused.contains(": take \(key) out of this entry, or given-to, "), "\(refused)")
  }
  for (key, value, said) in [
    ("givento", "a", "has the key givento, which one-gate review does not read"),
    ("given-to", [], "names no program in given-to"),
    ("given-to", [""], "names no program in given-to"),
    ("given-to", "send", "gives no given-to as a list of words"),
    ("model", nil, "gives no model"), ("at-once", nil, "gives no at-once"),
  ] as [(String, Any?, String)] {
    let refused = try refusal(of: key, value)
    #expect(refused.contains(said), "\(refused)")
    #expect(refused.contains("\"given-to\": [\"<program>\", "), "\(refused)")
  }
}

/// A reviewer is told what makes its answer a failed review.
@Test func thePromptOfAPlanSaysHowItsPointsAreCounted() {
  let prompt = planPrompt(
    own: "Review.", repository: "kite", commit: "a", plans: ["plans/a.md"], closed: nil)
  #expect(
    prompt.contains(
      " begin no other line with #s and a number: an answer with more or fewer points than its last line says is a "
        + "failed review. "), "\(prompt)")
}

/// A program that may not be run is refused before any review is begun, as what is wrong with the machine, and not noted
/// on a plan as a review that failed; the command that mends it is one to type, whatever the path holds.
@Test func aReviewersProgramThatMayNotBeRunIsRefused() throws {
  try inFolder { folder in
    let home = "\(folder)/a home"
    try write(["fake": "#!/bin/sh\n"], in: home)
    let reviewer = Reviewer(
      name: "fake", model: "a-model", program: "\(home)/fake", words: ["{prompt}"], copied: [],
      marks: [], environment: [:], planPrompt: "/dev/null", rangePrompt: "/dev/null",
      quotaSpent: "QUOTA SPENT", tell: ["true", "{repository}", "{message}"], atOnce: 1)
    let refused = #expect(throws: Refused.self) {
      try refuseWhatIsMissing(for: [reviewer], shown: [], home: home)
    }
    #expect(
      refused?.description
        == "the machine's file \(reviewFileInHome) gives the reviewer fake the program \(home)/fake, which this user may "
        + "not run: chmod +x '\(home)/fake', or write the path of its program",
      "\(refused?.description ?? "")")
  }
}

/// What a script's first line names is what runs it, and nothing is guessed behind an option of env's.
@Test(arguments: [
  ("#!/bin/sh -e", ["/bin/sh"]), ("#! /opt/node\t--x", ["/opt/node"]),
  ("#!/usr/bin/env node", ["/usr/bin/env", "node"]),
  ("#!/usr/bin/env -S A=b node --x", ["/usr/bin/env", "node"]),
  ("#!/usr/bin/env -u A node", ["/usr/bin/env"]), ("#!/usr/bin/env", ["/usr/bin/env"]),
  ("#!", []), ("echo of no interpreter", []), ("", []),
])
func theProgramsAScriptsFirstLineNames(line: String, programs: [String]) throws {
  try inFolder { folder in
    try write(["script": "\(line)\necho '#!/bin/other'\n"], in: folder)
    #expect(try programsNamedToRun(theScript: "\(folder)/script") == programs)
  }
}

/// With no first line it would name no program that a sandbox lacks, and each review by it would fail.
@Test func aScriptThatIsNotReadNamesNoProgramsAndIsRefused() throws {
  try inFolder { folder in
    try write(["script/a": ""], in: folder)
    #expect(try programsNamedToRun(theScript: "\(folder)/none") == [])
    let refused = #expect(throws: NotRead.self) {
      try programsNamedToRun(theScript: "\(folder)/script")
    }
    #expect(refused?.path == "\(folder)/script")
  }
}

/// The machine's file of a version before 0.38.0, whose reviewer stood under `plans`, is refused with the names it has
/// now, so that a machine that kept the old file is told what to change.
@Test func theReviewerUnderItsOldKeyIsRefusedWithItsNewNames() throws {
  try inRepository(["README.md": "a\n"]) { home in
    try write(
      [
        ".config/one-gate/review.json":
          "{\"findings\": \"x\", \"plans\": {\"reviewer\": \"fake\"}}\n"
      ],
      in: home)
    do {
      let taken = try ReviewMachineFile(home: home)
      Issue.record(
        "ReviewMachineFile(home:) took the file whose reviewer stands under plans, and gave \(taken)"
      )
    } catch {
      #expect(
        "\(error)".contains(
          "has the key plans, which is reviewers since OneGate 0.39.0, a list, and the reviewer's own key reviewer is name, "
            + "and its prompt plan-prompt"), "\(error)")
    }
  }
}

/// The timer reviews each plan standing on a branch of origin, in a commit of documents alone, that nobody finished a review
/// of, by the reviewers that have no line of one noted: one finished, whoever did, one committed beside code, and one only the
/// checkout holds are left, and one that a reviewer failed on is another's to review.
@Test func theTimerReviewsThePlansOriginHoldsWithNoReviewNoted() throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    func added(_ files: [String: String], _ message: String) throws -> String {
      try write(files, in: folder)
      try commit(message, in: folder)
      return try gitAnswer(["rev-parse", "HEAD"], in: folder)
    }
    let reviewed = try added(["plans/a.md": "# A\n"], "Plan a")
    let waiting = try added(["plans/b.md": "# B\n", "notes/why.txt": "why\n"], "Plan b")
    let failed = try added(["plans/c.md": "# C\n"], "Plan c")
    _ = try added(["plans/d.md": "# D\n", "src/d.swift": "let d = 1\n"], "Plan d beside code")
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["switch", "--quiet", "--create", "side"], in: folder)
    let onASide = try added(["plans/e.md": "# E\n"], "Plan e")
    try git(["push", "--quiet", "origin", "side"], in: folder)
    _ = try added(["plans/f.md": "# F\n"], "Plan f, not pushed")
    let ref = "refs/notes/commit-review/fake"
    try git(
      ["notes", "--ref", ref, "append", "-m", "fake m plan \(reviewed)^..\(reviewed) 2", reviewed],
      in: folder)
    try git(
      [
        "notes", "--ref", ref, "append", "-m", "fake m plan \(failed)^..\(failed) failed: it broke",
        failed,
      ],
      in: folder)
    let other = "refs/notes/commit-review/other"
    try git(
      [
        "notes", "--ref", other, "append", "-m",
        "other m plan \(waiting)^..\(waiting) failed: it broke", waiting,
      ],
      in: folder)
    try git(["push", "--quiet", "origin", ref, other], in: folder)
    try git(["update-ref", "-d", ref], in: folder)
    try git(["update-ref", "-d", other], in: folder)
    try fetchForReviews(folder, say: { _ in })
    let plans = try plansToReview(in: folder, by: ["fake", "other", "third"])
    let by = Dictionary(uniqueKeysWithValues: plans.map { ($0.commit, $0.by) })
    #expect(
      by == [
        waiting: ["fake", "third"], failed: ["other", "third"],
        onASide: ["fake", "other", "third"],
      ])
    #expect(
      Set(try plansToReview(in: folder, by: ["fake"]).map(\.commit)) == [waiting, onASide])
  }
}

/// git writes a name outside ASCII in quotes and by its bytes' numbers unless it is told otherwise, as which it is no
/// plan's. The gate holds the work on such a plan back until a review of it is noted, so it is among those to review.
@Test func aPlanWithANameOutsideASCIIIsReviewed() throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try write(["plans/é.md": "# É\n"], in: folder)
    try commit("Plan é", in: folder)
    let added = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try fetchForReviews(folder, say: { _ in })
    #expect(try plansToReview(in: folder, by: ["fake"]).map(\.commit) == [added])
    #expect(try PlanToReview(added, in: folder, of: "app").plans == ["plans/é.md"])
  }
}

/// A range that failed, one whose reviewer's quota was spent, one of which a part has no count and one of commits main no longer reaches
/// are no beginning: the ranges are to begin at the tip, where a start is noted next. One that ended with its count and no start
/// before it is one.
@Test(
  arguments: [
    (["range A..B failed at 2026-12-21T00:44:05+0800: it broke"], false),
    (["range A..B failed at 2026-12-21T00:44:05+0800: new's quota is spent"], false),
    (["range A..B failed: it broke"], false),
    (["range-part-1-of-2 A..B 3", "range-part-2-of-2 A..B failed: it broke"], false),
    (["range A..GONE 3"], false),
    (["range A..B 3"], true), (["range A..B failed: it broke", "range A..B 0"], true),
    (["range-part-1-of-2 A..B 3", "range-part-2-of-2 A..B 0"], true),
  ] as [([String], Bool)])
func theRangesHaveBegunOnceOneEndedWithACount(lines: [String], hasBegun: Bool) throws {
  try inRepository(["README.md": "a\n"]) { folder in
    func head() throws -> String { try gitAnswer(["rev-parse", "HEAD"], in: folder) }
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    let first = try head()
    try git(["switch", "--quiet", "--create", "rebased"], in: folder)
    try write(["gone.md": "a\n"], in: folder)
    try commit("Rebased since", in: folder)
    let gone = try head()
    try git(["switch", "--quiet", "main"], in: folder)
    try write(["plans/built.md": "# Built\n"], in: folder)
    try commit("Plan built", in: folder)
    let built = try head()
    func note(_ line: String, by reviewer: String) throws {
      let ref = "refs/notes/commit-review/\(reviewer)"
      try git(["notes", "--ref", ref, "append", "-m", "\(reviewer) m \(line)", built], in: folder)
      try git(["push", "--quiet", "origin", "HEAD:main", ref], in: folder)
    }
    try note("plan \(built)^..\(built) 2", by: "old")
    for line in lines {
      try note(
        line.replacing("GONE", with: gone).replacing("A..", with: "\(first)..")
          .replacing("..B", with: "..\(built)"), by: "new")
    }
    try git(["fetch", "--quiet", "origin"], in: folder)
    try git(["remote", "set-head", "origin", "main"], in: folder)
    try fetchForReviews(folder, say: { _ in })
    let range = try rangeToReview(in: folder, by: "new", commitsAtMost: rangeCommitsBound).found
    #expect(range == (hasBegun ? .reviewed(tip: built) : .start(tip: built)))
  }
}

/// Once the default branch was renamed and `git fetch --prune` took the old one away, refs/remotes/origin/HEAD names a ref
/// that is gone: that is no answer that the ranges have not begun, so they are refused with the command that sets it.
@Test func aDefaultBranchThatIsGoneIsNoAnswerThatAReviewerHasNotBegun() throws {
  try inRepository(["plans/a.md": "# A\n"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["update-ref", "refs/remotes/origin/new", tip], in: folder)
    try git(
      ["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/old"], in: folder)
    try git(
      [
        "notes", "--ref", "\(reviewNotesFetched)one", "append", "-m", "one m start \(tip)", tip,
      ], in: folder)
    let refused = #expect(throws: Refused.self) {
      try rangeToReview(in: folder, by: "one", commitsAtMost: rangeCommitsBound)
    }
    let text = refused?.description ?? ""
    #expect(text.contains("refs/remotes/origin/old, which is gone there"), "\(text)")
    #expect(text.contains("git remote set-head origin --auto"), "\(text)")
  }
}

/// What git rev-list ends with where it cannot read the history is no answer that the default branch does not reach the commit.
@Test func aHistoryGitCannotReadIsNoAnswerThatAReviewerHasNotBegun() throws {
  try inRepository(["a": "1"]) { folder in
    func next(_ text: String) throws -> String {
      try write(["a": text], in: folder)
      try commit(text, in: folder)
      return try gitAnswer(["rev-parse", "HEAD"], in: folder)
    }
    let first = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let lost = try next("2")
    let tip = try next("3")
    try git(["update-ref", "refs/remotes/origin/main", tip], in: folder)
    try git(
      ["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main"], in: folder)
    try FileManager.default.removeItem(
      atPath: "\(folder)/.git/objects/\(lost.prefix(2))/\(lost.dropFirst(2))")
    try noted("one m start \(first)", on: first, in: folder)
    let refused = #expect(throws: Refused.self) {
      try rangeToReview(in: folder, by: "one", commitsAtMost: rangeCommitsBound)
    }
    let text = refused?.description ?? ""
    #expect(
      text.contains("which commits refs/remotes/origin/main reaches is not known in "),
      "\(text)")
    #expect(text.contains("ended with exit status 128"), "\(text)")
    #expect(text.contains("\ngit fsck run there names what the clone lacks"), "\(text)")

    // nor is it where the branch's last commit is lacking or cannot be read, which no other default branch mends
    let object = "\(folder)/.git/objects/\(tip.prefix(2))/\(tip.dropFirst(2))"
    try FileManager.default.removeItem(atPath: object)
    func saidOfTheLastCommit() -> String {
      let refused = #expect(throws: Refused.self) {
        try rangeToReview(in: folder, by: "one", commitsAtMost: rangeCommitsBound)
      }
      return refused?.description ?? ""
    }
    let lacking = saidOfTheLastCommit()
    try "no object".write(toFile: object, atomically: true, encoding: .utf8)
    let unread = saidOfTheLastCommit()
    #expect(lacking.contains(", as the ref stands there and its commit does not"), "\(lacking)")
    #expect(unread.contains("exit status 128: "), "\(unread)")
    for said in [lacking, unread] {
      #expect(
        said.contains("the last commit of refs/remotes/origin/main is not known in"), "\(said)")
      #expect(said.contains("\ngit fsck run there names what the clone lacks"), "\(said)")
      #expect(!said.contains("git remote set-head"), "\(said)")
    }
  }
}

/// It is no fault of the clone's, which git fsck would name.
@Test func theIdOfAFileOrOfATreeIsToldAsNoCommits() throws {
  try inRepository(["a": "1"]) { folder in
    let file = try gitAnswer(["rev-parse", "HEAD:a"], in: folder)
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    try git(["tag", "--annotate", "--message", "a file", "of-a-file", file], in: folder)
    for (name, kind) in [(file, "blob"), (tree, "tree"), ("of-a-file", "blob")] {
      let refused = #expect(throws: Refused.self) {
        try commitNamed(name, whichTells: "whether \(name) is a commit", in: folder)
      }
      #expect(
        refused?.description
          == "\(name) names a \(kind) in \(folder), and no commit: give the id of a commit, as git log names them"
      )
    }
  }
}

/// A commit of a line that git cannot read is no answer that the clone lacks it, by which ranges that have begun would be taken
/// for some that have not; one the clone lacks is passed over.
@Test func aCommitGitCannotReadIsNoAnswerThatTheCloneLacksIt() throws {
  try inRepository(["a": "1"]) { folder in
    let started = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["switch", "--quiet", "--orphan", "other"], in: folder)
    try write(["b": "1"], in: folder)
    try commit("Of another history", in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(
      ["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main"], in: folder)
    let object = "\(folder)/.git/objects/\(started.prefix(2))/\(started.dropFirst(2))"
    try FileManager.default.removeItem(atPath: object)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try noted("one m start \(started)", on: tip, in: folder)
    func look() throws -> RangeFound {
      try rangeToReview(in: folder, by: "one", commitsAtMost: rangeCommitsBound).found
    }
    #expect(try look() == .start(tip: tip))
    try "no object".write(toFile: object, atomically: true, encoding: .utf8)
    let refused = #expect(throws: Refused.self) { try look() }
    let text = refused?.description ?? ""
    #expect(text.contains("whether \(started.prefix(12))"), "\(text)")
    #expect(text.contains(" is a commit is not known in "), "\(text)")
    #expect(text.contains("ended with exit status 128: "), "\(text)")
  }
}

/// Git tells of some faults of a clone and answers all the same, as of a folder of objects it borrows from that is gone:
/// what it tells is no part of the commit it names.
@Test func aCloneOfWhichGitWarnsIsReadAsAnyOther() throws {
  try inRepository(["plans/a.md": "# A\n"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["update-ref", "refs/remotes/origin/main", tip], in: folder)
    try git(
      ["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main"], in: folder)
    try git(
      [
        "notes", "--ref", "\(reviewNotesFetched)one", "append", "-m", "one m start \(tip)", tip,
      ], in: folder)
    try write([".git/objects/info/alternates": "\(folder)/../gone\n"], in: folder)
    #expect(
      try rangeToReview(in: folder, by: "one", commitsAtMost: rangeCommitsBound).found
        == .reviewed(tip: tip))
  }
}

/// A commit that is there is found whatever git warns of the clone, and is named by its hash alone, by each command that is
/// given one: `one-gate review plan` here, `one-gate review close` and `one-gate trailers` in their own tests.
@Test func aPlansCommitIsFoundInACloneOfWhichGitWarns() throws {
  try inRepository(["README.md": "a\n"]) { folder in
    try write(["plans/a.md": "# A\n"], in: folder)
    try commit("Plan a", in: folder)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["update-ref", "refs/remotes/origin/main", tip], in: folder)
    try write([".git/objects/info/alternates": "\(folder)/../gone\n"], in: folder)
    #expect(try PlanToReview("HEAD", in: folder, of: "app").commit == tip)
  }
}

/// A git that warns of the clone where it is asked for a name of nothing, and ends with 1, does not say which of the two it
/// is: the name is not said to be none, and git's words are told with what to look at. Not every git warns there, so this
/// one is of the test. In a process of its own, as the folders in which a program is found (PATH) are the whole process's.
@Test func aNameOfNothingIsNotSaidToBeNoneWhereGitWarnsBesideIt() async {
  await #expect(processExitsWith: .success) {
    try inRepository(["README.md": "a\n"]) { folder in
      let programs = "\(folder)/../programs"
      let error = "error: unable to normalize alternate object path: /gone"
      let git = """
        #!/bin/sh
        case "$*" in *" nowhere^{commit}") echo "\(error)" >&2; exit 1 ;; esac
        exec /usr/bin/git "$@"

        """
      try write(["git": git], in: programs)
      try makeExecutable("\(programs)/git")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
      try #require(unsafe setenv("PATH", "\(programs):\(path)", 1) == 0)
      let refused = #expect(throws: Refused.self) {
        try commitNamed("nowhere", whichTells: "whether nowhere is a commit", in: folder)
      }
      let said = refused?.description ?? ""
      try #require(
        said
          == "whether nowhere is a commit is not known in \(folder), as git rev-parse ended with "
          + "\(End.exited(1).whatHappened): \(error)\n\(mendOfWhatNoOriginPromised)", "\(said)")
    }
  }
}

/// Git ends with one status for a name of nothing and for a commit it cannot read: whichever it is, a commit that may be
/// there is not said to be none, which its caller would say to push or to fetch, and the refusal has git's own words.
@Test(arguments: ["its object is empty", "its object is gone", "a borrowed folder is gone", "none"])
func aCommitThatMayBeThereIsNotSaidToBeNone(state: String) throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let object = "\(folder)/.git/objects/\(tip.prefix(2))/\(tip.dropFirst(2))"
    if state != "none" { try FileManager.default.removeItem(atPath: object) }
    var (named, said) = (
      ["HEAD", "main", "refs/heads/main"], "stands there and its commit does not"
    )
    switch state {
    case "its object is empty":
      try Data().write(to: URL(fileURLWithPath: object))
      (named, said) = (named + [tip, String(tip.prefix(12))], String(tip.dropFirst(2)))
    case "a borrowed folder is gone":
      try write([".git/objects/info/alternates": "\(folder)/../gone\n"], in: folder)
      (named, said) = (named + [tip, "abcdef1"], "/gone")
    case "none":
      #expect(try commitNamed("nowhere", whichTells: "it", in: folder) == nil)
      #expect(
        try commitNamed(String(repeating: "f", count: 40), whichTells: "it", in: folder) == nil)
      let refused = #expect(throws: NoPlanToReview.self) {
        try PlanToReview("nowhere", in: folder, of: "app")
      }
      #expect(refused?.description.hasPrefix("there is no commit nowhere in ") == true)
      return
    default: break
    }
    for name in named {
      for look in [
        { _ = try commitNamed(name, whichTells: "whether \(name) is a commit", in: folder) },
        { _ = try PlanToReview(name, in: folder, of: "app") },
        { _ = try refuseCommitsWithoutTheirTrailers([name], in: folder, say: { _ in }) },
        { _ = try refuseKeysAndPlaintextInTheCommit(of: name, repository: folder) },
        {
          let repository = try Repository(holding: folder)
          try refuseUnlessPassed(name, on: [.linux], in: repository, say: { _ in })
        },
      ] {
        let refused = #expect(throws: Refused.self) { try look() }
        let text = refused?.description ?? ""
        #expect(text.hasPrefix("whether \(name) is a commit is not known in "), "\(text)")
        #expect(text.contains(said), "\(text)")
      }
    }
  }
}

/// What a partial clone lacks it asks origin for, so git fsck finds no fault in it: the advice is of origin.
@Test func aPartialCloneThatLacksACommitIsSaidToAskOriginForIt() throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["remote", "add", "origin", "\(folder)/../gone.git"], in: folder)
    try git(["config", "remote.origin.promisor", "true"], in: folder)
    try git(["config", "remote.origin.partialclonefilter", "tree:0"], in: folder)
    try FileManager.default.removeItem(
      atPath: "\(folder)/.git/objects/\(tip.prefix(2))/\(tip.dropFirst(2))")
    let refused = #expect(throws: Refused.self) {
      try commitNamed("HEAD", whichTells: "whether HEAD is a commit", in: folder)
    }
    let text = refused?.description ?? ""
    #expect(text.contains("\nthis is a partial clone, "), "\(text)")
    #expect(text.contains("git fetch origin there says whether it answers"), "\(text)")
    #expect(!text.contains("git fsck"), "\(text)")
  }
}

/// As git itself takes a remote for one to ask: by a promisor that is true in any of git's words, though another says false.
@Test(
  arguments: [
    ([], false), (["remote.origin.promisor=false"], false), (["remote.origin.promisor=0"], false),
    (["remote.origin.promisor=true"], true), (["remote.origin.promisor=yes"], true),
    (["remote.origin.promisor=false", "remote.other.promisor=true"], true),
    (["remote.origin.promisor=true", "remote.origin.promisor=false"], true),
    (["remote.origin.partialclonefilter=blob:none"], true),
    (["remote.origin.promisor=false", "remote.origin.partialclonefilter=blob:none"], true),
    (["extensions.partialclone=origin"], true),
  ] as [([String], Bool)])
func aCloneIsPartialWhereGitAsksARemoteForWhatItLacks(settings: [String], isPartial: Bool) throws {
  try inRepository(["README.md": "a\n"]) { folder in
    for setting in settings {
      let words = setting.split(separator: "=").map(String.init)
      try git(["config", "--add", words[0], words[1]], in: folder)
    }
    #expect(try isAPartialClone(folder) == isPartial)
  }
}

/// A key written in the machine's file in place of a variable's name is not repeated by the refusal, on either side.
@Test(arguments: [["A_KEY": "sk-the-key"], ["sk-the-key": "A_KEY"], ["A_KEY=sk-the-key": "A_KEY"]])
func aKeyWrittenAmongTheVariablesIsNotRepeated(environment: [String: String]) throws {
  let refused = #expect(throws: Refused.self) {
    _ = try Reviewer(
      [
        "name": "fake", "model": "m", "program": "/x", "words": ["{prompt}"], "copied": [],
        "marks": [], "environment": environment, "plan-prompt": "/p", "range-prompt": "/r",
        "quota-spent": "q", "tell": ["{repository}", "{message}"], "at-once": 1,
      ], number: 1, in: "review.json")
  }
  #expect(refused?.description.contains("the-key") == false)
}

/// A reviewer with no name is named by its place in the list.
@Test func aReviewerWithNoNameIsRefusedByItsPlace() throws {
  let refused = #expect(throws: Refused.self) {
    _ = try Reviewer(["model": "m"], number: 2, in: "review.json")
  }
  #expect(refused?.description.hasPrefix("review.json's reviewer number 2 gives no name") == true)
}

/// The machine's file as `reviewers` gives it, or the refusal.
private func reviewersOf(_ file: String) throws -> Result<[String], Refused> {
  try inFolder { home in
    try write([".config/one-gate/review.json": file], in: home)
    do {
      return .success(try ReviewMachineFile(home: home).givenReviewers().map(\.name))
    } catch let refused as Refused {
      return .failure(refused)
    }
  }
}

/// A mistake in the machine's JSON is told with its line and why, as one of one-gate.json is, and is not taken for a file
/// that holds something else than an object.
@Test(arguments: [
  ("{\n  \"findings\": \"x\"\n  \"shown\": []\n}\n", 3), ("{\n  \"shown\": [],\n}\n", 2),
  ("{\n  \"findings\": \"x\",\n  \"findings\": \"y\"\n}\n", 3), ("", 1),
])
func aMistakeInTheMachinesFileIsToldWithItsLine(file: String, line: Int) throws {
  let refused = try #require(throws: Refused.self) { try reviewersOf(file).get() }
  let words = "\(refused)"
  #expect(words.contains("/\(reviewFileInHome):\(line): "), "\(words)")
  #expect(!words.contains("is no JSON object"), "\(words)")
}

@Test(arguments: ["[]", "\"a text\"", "3"])
func aMachinesFileThatHoldsNoObjectIsToldSo(file: String) throws {
  let refused = try #require(throws: Refused.self) { try reviewersOf(file).get() }
  #expect("\(refused)".contains("\(reviewFileInHome) is no JSON object: write "), "\(refused)")
}

private func reviewerNamed(_ name: String) -> String {
  "{\"name\": \"\(name)\", \"model\": \"m\", \"program\": \"/x\", \"words\": [\"{prompt}\"], \"copied\": [], "
    + "\"marks\": [], \"environment\": {}, \"plan-prompt\": \"/p\", \"range-prompt\": \"/r\", \"quota-spent\": \"q\", "
    + "\"tell\": [\"{repository}\", \"{message}\"], \"at-once\": 1}"
}

/// A machine's file gives its reviewers as a list, in whose order they review; one of the version before, an empty list,
/// none, and two of one name are each refused with what to write.
@Test func theMachinesFileGivesItsReviewersAsAList() throws {
  let two =
    "{\"reviewers\": [\(reviewerNamed("one")), \(reviewerNamed("two"))], \"shown\": [\"/x\"], \"memory\": \"24G\"}"
  #expect(try reviewersOf(two).get() == ["one", "two"])
  // what a review made here needs is asked for where one is
  let given =
    "{\"name\": \"sent\", \"model\": \"m\", \"at-once\": 1, \"given-to\": [\"send\"]}"
  #expect(try reviewersOf("{\"reviewers\": [\(given)]}").get() == ["sent"])
  let ofBothKinds = "\"reviewers\": [\(given), \(reviewerNamed("one"))]"
  #expect(
    try reviewersOf("{\(ofBothKinds), \"shown\": [], \"memory\": \"24G\"}").get() == [
      "sent", "one",
    ])
  for (file, said) in [
    (
      "{\"reviewer\": \(reviewerNamed("one"))}",
      "has the key reviewer, which is reviewers since OneGate 0.39.0"
    ),
    ("{\"reviewers\": []}", "reviewers is no list of one or more"),
    ("{\"reviewers\": \(reviewerNamed("one"))}", "reviewers is no list of one or more"),
    ("{\"reviewers\": [\(reviewerNamed("one"))]}", "gives reviewers and no shown"),
    ("{\(ofBothKinds)}", "gives reviewers and no shown"),
    ("{\(ofBothKinds), \"shown\": []}", "gives reviewers and no memory"),
    (
      "{\"reviewers\": [\(reviewerNamed("one"))], \"shown\": [\"x\"]}",
      "shown is no list of whole paths"
    ),
    ("{\"findings\": \"x\"}", "gives no reviewers, so this machine reviews nothing"),
    (
      "{\"reviewers\": [\(reviewerNamed("one"))], \"shown\": []}",
      "gives reviewers and no memory, the most that all reviews of the machine may take together: write \"memory\": \"<"
    ),
    (
      "{\"reviewers\": [\(reviewerNamed("one"))], \"shown\": [], \"memory\": \"infinity\"}",
      "has the memory infinity, which is none: write \"memory\": \"<"
    ),
    (
      "{\"reviewers\": [\(reviewerNamed("one"))], \"shown\": [], \"memory\": 24}",
      "has the memory 24, which is none"
    ),
    (
      "{\"reviewers\": [\(reviewerNamed("one")), \(reviewerNamed("one"))], \"shown\": [], \"memory\": \"24G\"}",
      "gives two reviewers the name one"
    ),
  ] {
    let refused = #expect(throws: Refused.self) { try reviewersOf(file).get() }
    #expect(refused?.description.contains(said) == true, "\(refused?.description ?? "none")")
  }
}

/// A review deletes the folders that reviews left whose program is gone, whoever reviewed there, and none of a program
/// that runs, as another reviewer's may; the answers stay.
@Test func onlyTheFoldersOfReviewsWhoseProgramIsGoneAreDeleted() throws {
  try inFolder { home in
    let reviews = "\(home)/\(reviewsFolderInHome)"
    // past the largest number a process of Linux or macOS has
    let gone = "\(Int32.max)-a1b2c3d4"
    try write(
      [".running/\(gone)/home/sign-in": "s\n", "kite/a1-plan-x.txt": "its answer\n"], in: reviews)
    try withAReviewsFolder(home: home, say: { _ in }) { running in
      try write(["home/sign-in": "s\n"], in: running)
      try removeFoldersOfEndedReviews(home: home, say: { _ in })
      let name = (running as NSString).lastPathComponent
      let left = try FileManager.default.contentsOfDirectory(atPath: "\(reviews)/.running")
      #expect(left == [name])
      #expect(FileManager.default.fileExists(atPath: "\(running)/home/sign-in"))
    }
    let after = try FileManager.default.contentsOfDirectory(atPath: "\(reviews)/.running")
    #expect(after.isEmpty)
    #expect(FileManager.default.fileExists(atPath: "\(reviews)/kite/a1-plan-x.txt"))
  }
}

/// A finished review of any reviewer releases a plan; a spent quota does where it is the newest word of each that
/// answered; a failure beside it does not.
@Test func aPlanIsReleasedByWhatItsNotesSay() {
  let one = "one m plan a^..a"
  let other = "other m plan a^..a"
  let spent = "\(one) failed: one's quota is spent"
  #expect(NotedOnAPlan(lines: [spent, "\(other) 3"]) == .finished)
  #expect(NotedOnAPlan(lines: [spent]) == .noQuota([spent]))
  let failed = "\(other) failed: the reviewer ended with status 1"
  #expect(NotedOnAPlan(lines: [spent, failed]) == .unfinished([spent, failed]))
  #expect(NotedOnAPlan(lines: ["one m range a..b 0"]) == .unfinished([]))
}
