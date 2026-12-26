import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A repository whose origin holds its first commit and `pushed`, each file committed alone and pushed in turn.
private func withOrigin(pushed: [String: String] = [:], _ work: (String) throws -> Void) throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    for (path, text) in pushed.sorted(by: { $0.key < $1.key }) {
      try write([path: text], in: folder)
      try commit("Add \(path)", in: folder)
    }
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try work(folder)
  }
}

/// The note line `line` on `commit` in origin's ref of the reviewer kind `kind`, and none in the checkout.
private func noteOnOrigin(_ line: String, kind: String, on commit: String, in folder: String) throws
{
  let ref = "refs/notes/commit-review/\(kind)"
  try git(["notes", "--ref", ref, "append", "-m", line, commit], in: folder)
  try git(["push", "--quiet", "origin", ref], in: folder)
  try git(["update-ref", "-d", ref], in: folder)
}

private func looked(_ folder: String) -> (said: [Line], refusal: String?) {
  var said: [Line] = []
  do {
    try refuseWorkOnPlansNotReviewed(repository: folder) { said.append($0) }
    return (said, nil)
  } catch {
    return (said, "\(error)")
  }
}

private func passed(_ folder: String) -> String? {
  let (said, refusal) = looked(folder)
  guard refusal == nil, said.count == 1, case .passed(let text) = said[0] else { return nil }
  return text
}

/// The commit that added `path`, whole.
private func adding(_ path: String, in folder: String) throws -> String {
  try gitAnswer(["log", "-1", "--format=%H", "--diff-filter=A", "--", path], in: folder)
}

@Test func withNoPlanNoReviewIsLookedFor() throws {
  try withOrigin { folder in
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    #expect(passed(folder)?.hasPrefix("gate: no plan stands in plans/") == true)
  }
}

/// The plan's own commit is what is reviewed, so it waits for nothing.
@Test func aChangeToPlansAloneIsNotHeld() throws {
  try withOrigin { folder in
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    #expect(
      passed(folder)?.hasPrefix(
        "gate: nothing a push would publish or the working tree holds is outside plans/")
        == true)
  }
}

/// The plan's commit, made and not yet pushed, with nothing else waiting.
@Test func aPlansCommitAloneIsNotHeld() throws {
  try withOrigin { folder in
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    try commit("Plan\n\nGate: none\nUntested: none", in: folder)
    #expect(
      passed(folder)?.hasPrefix(
        "gate: nothing a push would publish or the working tree holds is outside plans/") == true,
      "\(looked(folder))")
  }
}

/// A plan committed beside files that are no documents is reviewed as code and never as a plan, and one that is no
/// Markdown file is no plan to one-gate review, and one-gate review plan refuses either, so the refusal says what does work.
@Test func aPlanThatCanGetNoPlanReviewIsToldWhatWorks() throws {
  try withOrigin(pushed: ["plans/20261218-a.json": "{}\n"]) { folder in
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.hasPrefix(
        "plans/20261218-a.json is no Markdown file, so one-gate review reviews no plan in it: write the plan as "
          + "plans/<name>.md"), "\(refusal)")
  }
  try withOrigin { folder in
    try write(["plans/20261218-a.md": "# A\n", "src/b.swift": "let b = 1\n"], in: folder)
    try commit("Plan and \(madeUpToken)", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    let added = try adding("plans/20261218-a.md", in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = Line.failed(try #require(looked(folder).refusal)).asPrinted
    #expect(
      refusal.hasPrefix(
        "plans/20261218-a.md, added by commit \(added.prefix(7)) Plan and <a GitHub token>, has no finished plan review noted "
          + "on it in origin's refs/notes/commit-review/*. That commit also changes src/b.swift: one-gate review "
          + "reviews as a plan only a commit of documents alone, and one-gate review plan refuses any other, so where one of "
          + "those is no document, delete the plan in a commit, then add it again in a commit of its own and push "
          + "that"), "\(refusal)")
  }
}

/// A plan written again at the path of one that was reviewed, built and deleted is a plan of its own.
@Test func aPlanWrittenAgainAtAnOldPlansPathIsNotTheOldOne() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    let added = try adding("plans/20261218-a.md", in: folder)
    try noteOnOrigin("agy m plan \(added)^..\(added) 0", kind: "agy", on: added, in: folder)
    try git(["rm", "--quiet", "plans/20261218-a.md"], in: folder)
    try commit("Built\n\nGate: none\nUntested: none", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["plans/20261218-a.md": "# A again\n", "src/a.swift": "let a = 1\n"], in: folder)
    #expect(
      looked(folder).refusal?.hasPrefix("plans/20261218-a.md is not committed") == true,
      "\(looked(folder))")
  }
}

/// git reads a path it is given as a pattern, where it is not told otherwise.
@Test func aPlanNamedAsAPatternIsNotTheOneThatThePatternMatches() throws {
  try withOrigin { folder in
    try write(["plans/a[b].md": "one\n"], in: folder)
    try commit("The plan", in: folder)
    let added = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try write(["plans/ab.md": "another\n"], in: folder)
    try commit("Another", in: folder)
    #expect(try commitThatAdded("plans/a[b].md", inHistoryOf: "HEAD", repository: folder) == added)
  }
}

/// A merge that joins two sides' edits of a plan differs from both and adds nothing: the plan's commit is the one that
/// added it, though git log's filter for added files prints the merge too, with no file.
@Test func aPlanAMergeJoinedTheEditsOfIsFoundWhereItWasAdded() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "1\n2\n3\n4\n5\n6\n7\n"]) { folder in
    let added = try adding("plans/20261218-a.md", in: folder)
    try noteOnOrigin("agy m plan \(added)^..\(added) 0", kind: "agy", on: added, in: folder)
    try git(["checkout", "--quiet", "-b", "side"], in: folder)
    try write(["plans/20261218-a.md": "one\n2\n3\n4\n5\n6\n7\n"], in: folder)
    try commit("Side", in: folder)
    try git(["checkout", "--quiet", "-"], in: folder)
    try write(["plans/20261218-a.md": "1\n2\n3\n4\n5\n6\nseven\n"], in: folder)
    try commit("Main", in: folder)
    try git(["merge", "--quiet", "--no-edit", "side"], in: folder)
    let joined = try String(contentsOfFile: "\(folder)/plans/20261218-a.md", encoding: .utf8)
    #expect(joined == "one\n2\n3\n4\n5\n6\nseven\n")
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let reviewed =
      "gate: each plan in plans/ has a finished plan review noted on the commit that added it: "
      + "plans/20261218-a.md (\(added.prefix(7)))"
    // the merge is still to be pushed, then origin holds it
    #expect(passed(folder)?.hasPrefix(reviewed) == true, "\(looked(folder))")
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    #expect(passed(folder)?.hasPrefix(reviewed) == true, "\(looked(folder))")
  }
}

/// A plan a merge brought that neither parent held is added by the merge, which one-gate review reads no file of (git
/// diff-tree prints none for a merge): it reviews no plan there and one-gate review plan refuses it, so the refusal says what works.
@Test func aPlanAMergeAddedIsFoundOnTheMerge() throws {
  try withOrigin { folder in
    try git(["checkout", "--quiet", "-b", "side"], in: folder)
    try write(["side.txt": "a\n"], in: folder)
    try commit("Side", in: folder)
    try git(["checkout", "--quiet", "-"], in: folder)
    try git(["merge", "--quiet", "--no-commit", "--no-ff", "side"], in: folder)
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    try git(["add", "plans/20261218-a.md"], in: folder)
    try git(["commit", "--quiet", "--no-edit"], in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    let merge = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.hasPrefix("plans/20261218-a.md, added by commit \(merge.prefix(7)) "), "\(refusal)")
    #expect(
      refusal.contains(
        ", a merge: one-gate review reads no file of a merge, so it reviews no plan a merge adds, and one-gate review plan "
          + "refuses it: delete the plan in a commit, then add it again in a commit of its own and push that"
      ),
      "\(refusal)")
    // no command to run, as the review refuses a merge
    #expect(refusal.firstMatch(of: /one-gate review plan [0-9a-f]/) == nil, "\(refusal)")
  }
}

/// A plan a merge or a commit beside code adds, not yet pushed, is told the fix that works once it is pushed, not only
/// to push it: one-gate review would review no plan there.
@Test func aPlanThatCanGetNoPlanReviewIsToldWhatWorksBeforeItIsPushed() throws {
  try withOrigin { folder in
    try git(["checkout", "--quiet", "-b", "side"], in: folder)
    try write(["side.txt": "a\n"], in: folder)
    try commit("Side", in: folder)
    try git(["checkout", "--quiet", "-"], in: folder)
    try git(["merge", "--quiet", "--no-commit", "--no-ff", "side"], in: folder)
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    try git(["add", "plans/20261218-a.md"], in: folder)
    try git(["commit", "--quiet", "--no-edit"], in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(refusal.contains(", a merge: one-gate review reads no file of a merge"), "\(refusal)")
    // a commit that deletes the plan would leave the merge the commit that added it, so the fix takes it out of the
    // merge itself, which origin does not hold yet
    #expect(
      refusal.contains(
        "take the plan out of the merge before it is pushed (git rm --cached plans/20261218-a.md, then git commit "
          + "--amend --no-edit), so that it stands uncommitted, then commit it alone"
      ), "\(refusal)")
    try git(["rm", "--quiet", "--cached", "plans/20261218-a.md"], in: folder)
    try git(["commit", "--quiet", "--amend", "--no-edit"], in: folder)
    let followed = try #require(looked(folder).refusal)
    #expect(!followed.contains("a merge"), "\(followed)")
    #expect(
      followed.contains("plans/20261218-a.md is not committed: commit it alone"), "\(followed)")
  }
  // with a commit after the merge, which an amend would not reach, it is set aside and put back
  try withOrigin { folder in
    try git(["checkout", "--quiet", "-b", "side"], in: folder)
    try write(["side.txt": "a\n"], in: folder)
    try commit("Side", in: folder)
    try git(["checkout", "--quiet", "-"], in: folder)
    try git(["merge", "--quiet", "--no-commit", "--no-ff", "side"], in: folder)
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    try git(["add", "plans/20261218-a.md"], in: folder)
    try git(["commit", "--quiet", "--no-edit"], in: folder)
    let merge = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    try write(["later.txt": "b\n"], in: folder)
    try commit("Later", in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.contains(
        "take the plan out of the merge before it is pushed (git branch after-\(merge) HEAD, git reset --keep "
          + "\(merge), git rm --cached plans/20261218-a.md, git commit --amend --no-edit, then git cherry-pick "
          + "\(merge)..after-\(merge) and git branch -D after-\(merge)), so that it stands uncommitted"
      ),
      "\(refusal)")
    for words in [
      ["branch", "after-\(merge)", "HEAD"], ["reset", "--quiet", "--keep", merge],
      ["rm", "--quiet", "--cached", "plans/20261218-a.md"],
      ["commit", "--quiet", "--amend", "--no-edit"],
      ["cherry-pick", "\(merge)..after-\(merge)"], ["branch", "-D", "after-\(merge)"],
    ] {
      try git(words, in: folder)
    }
    let followed = try #require(looked(folder).refusal)
    #expect(!followed.contains("a merge"), "\(followed)")
    #expect(
      followed.contains("plans/20261218-a.md is not committed: commit it alone"), "\(followed)")
    #expect(try gitAnswer(["log", "-1", "--format=%s"], in: folder) == "Later")
  }
  try withOrigin { folder in
    try write(["plans/20261218-a.md": "# A\n", "src/b.swift": "let b = 1\n"], in: folder)
    try commit("Plan and code", in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.contains(
        "which origin does not hold: it also changes src/b.swift, and one-gate review reviews as a plan only a commit "
          + "of documents alone, so where one of those is no document, take it out of that commit"),
      "\(refusal)")
  }
}

/// A file that is no Markdown, moved out of plans/ as the refusal says, stands there no more once the move is pushed:
/// the move is not held for it.
@Test func aFileThatIsNoPlanMovedOutOfPlansIsNotHeld() throws {
  try withOrigin(pushed: ["plans/20261218-a.json": "{}\n"]) { folder in
    try git(["mv", "plans/20261218-a.json", "docs-a.json"], in: folder)
    #expect(
      passed(folder)?.hasPrefix("gate: no plan stands in plans/") == true, "\(looked(folder))")
    try commit("Move\n\nGate: none\nUntested: none", in: folder)
    #expect(
      passed(folder)?.hasPrefix("gate: no plan stands in plans/") == true, "\(looked(folder))")
  }
}

@Test func workBesideAPlanNotCommittedIsRefused() throws {
  try withOrigin { folder in
    try write(["plans/20261218-a.md": "# A\n", "src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.hasPrefix("plans/20261218-a.md is not committed: commit it alone and push it"),
      "\(refusal)")
    #expect(
      refusal.contains("src/a.swift and the rest of the work outside plans/ wait"), "\(refusal)")
  }
}

/// Notes are written for what origin holds alone.
@Test func workAfterAPlanOriginDoesNotHoldIsRefused() throws {
  try withOrigin { folder in
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    try commit("Plan\n\nGate: none\nUntested: none", in: folder)
    let short = try gitAnswer(["log", "-1", "--format=%h"], in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.hasPrefix(
        "plans/20261218-a.md is added by commit \(short) Plan, which origin does not hold: push it before the work"
      ),
      "\(refusal)")
  }
}

/// A finished plan review of any reviewer kind, read from origin's notes alone, lets the work pass; before it the
/// refusal names the plan, its commit and the command that reviews it again.
@Test(arguments: ["agy", "glm", "another"])
func aFinishedPlanReviewOnOriginLetsTheWorkPass(kind: String) throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    let added = try adding("plans/20261218-a.md", in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.hasPrefix(
        "plans/20261218-a.md, added by commit \(added.prefix(7)) Add plans/20261218-a.md, has no finished plan "
          + "review noted on it in origin's refs/notes/commit-review/*: review it with one-gate review plan "
          + "\(added) in a clone of it on the Linux machine that reviews plans"), "\(refusal)")
    #expect(refusal.contains("commit a plan alone, in a commit of documents alone"), "\(refusal)")
    try noteOnOrigin(
      "\(kind) a-model plan \(added)^..\(added) 0", kind: kind, on: added, in: folder)
    #expect(
      passed(folder)?.hasPrefix(
        "gate: each plan in plans/ has a finished plan review noted on the commit that added it: "
          + "plans/20261218-a.md (\(added.prefix(7)))") == true, "\(looked(folder))")
  }
}

/// A line that stands in the checkout alone was pushed by no review, so it is read as none, whatever it says.
@Test func aReviewNotedInTheCheckoutAloneReleasesNoPlan() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    let added = try adding("plans/20261218-a.md", in: folder)
    try git(
      [
        "notes", "--ref", "refs/notes/commit-review/agy", "append", "-m",
        "agy m plan \(added)^..\(added) 0", added,
      ], in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    #expect(
      looked(folder).refusal?.contains("has no finished plan review noted on it in origin's ")
        == true, "\(looked(folder))")
  }
}

/// A review's note whose object is gone says nothing of whether the plan is reviewed: one that is would be given out
/// again, and its work held back as if nobody had read it.
@Test func aNoteGitCannotReadIsNotNoReview() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    let added = try adding("plans/20261218-a.md", in: folder)
    #expect(try reviewLines(of: added, repository: folder) == [])
    try noteOnOrigin("agy m plan \(added)^..\(added) 0", kind: "agy", on: added, in: folder)
    try fetchReviewNotes(
      repository: folder, bound: .seconds(secondsUntilATestGivesUp), say: { _ in })
    // the commit before has none in a ref that is there
    #expect(try reviewLines(of: "HEAD^", repository: folder) == [])
    #expect(try reviewLines(of: added, repository: folder).count == 1)
    let ref = "refs/notes/one-gate-commit-review/agy"
    let note = try gitAnswer(["notes", "--ref", ref, "list", added], in: folder)
    try FileManager.default.removeItem(
      atPath: "\(folder)/.git/objects/\(note.prefix(2))/\(note.dropFirst(2))")
    let refused = #expect(throws: Refused.self) {
      try reviewLines(of: added, repository: folder)
    }
    #expect(
      refused?.description.hasPrefix(
        "the note on \(added) in \(ref) of \(folder) cannot be read, so whether it is reviewed is not known: "
      )
        == true, "\(refused?.description ?? "")")
  }
}

/// A failed review, and a review of the commit as code or in a range, is no finished plan review; a failed one's why
/// is said.
@Test func aFailedOrNoPlanReviewHoldsTheWork() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    let added = try adding("plans/20261218-a.md", in: folder)
    try noteOnOrigin(
      "agy m plan \(added)^..\(added) failed: the reviewer exited 3", kind: "agy", on: added,
      in: folder)
    try noteOnOrigin("glm m range none..\(added) 4", kind: "glm", on: added, in: folder)
    try noteOnOrigin("other m commit \(added)^..\(added) 2", kind: "other", on: added, in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.contains("(agy m plan \(added)^..\(added) failed: the reviewer exited 3)"),
      "\(refusal)")
    #expect(!refusal.contains("range"), "\(refusal)")
  }
}

/// A repository just made, whose origin has no branch and whose first commit is not made yet.
@Test func beforeTheFirstCommitAPlanIsAskedForAsInAnyRepository() throws {
  try inFolder { folder in
    try git(["init", "--quiet", "--bare", "origin"], in: folder)
    try git(["init", "--quiet", "--initial-branch=main", "new"], in: folder)
    let new = "\(folder)/new"
    try git(["remote", "add", "origin", "\(folder)/origin"], in: new)
    try write(["src/a.swift": "let a = 1\n"], in: new)
    #expect(passed(new)?.hasPrefix("gate: no plan stands in plans/") == true, "\(looked(new))")
    try write(["plans/20261218-a.md": "# A\n"], in: new)
    let refusal = try #require(looked(new).refusal)
    #expect(
      refusal.hasPrefix("plans/20261218-a.md is not committed: commit it alone"), "\(refusal)")
  }
}

/// A reviewer with no quota left reviews nothing for days, so its plan holds no work back, and the run says which plan
/// stands unreviewed. A failure after it of another kind, which can be mended, holds the work again.
@Test func aPlanWhoseReviewerHasNoQuotaHoldsNothingBack() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n", "plans/20261218-b.md": "# B\n"]) {
    folder in
    let spent = try adding("plans/20261218-a.md", in: folder)
    let finished = try adding("plans/20261218-b.md", in: folder)
    let line = "agy m plan \(spent)^..\(spent) failed: agy's quota is spent"
    try noteOnOrigin(line, kind: "agy", on: spent, in: folder)
    try noteOnOrigin(
      "glm m plan \(finished)^..\(finished) 2", kind: "glm", on: finished, in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let (said, refusal) = looked(folder)
    #expect(refusal == nil)
    try #require(said.count == 2, "\(said)")
    guard case .passed(let stands) = said[0] else {
      Issue.record("\(said[0])")
      return
    }
    #expect(
      stands.hasPrefix(
        "gate: a plan stands with no review, which holds nothing back as its reviewer's quota is spent: "
          + "plans/20261218-a.md (\(spent.prefix(7))): \(line); ask another reader about it before it is built"
      ),
      "\(stands)")
    guard case .passed(let other) = said[1] else {
      Issue.record("\(said[1])")
      return
    }
    #expect(
      other.hasPrefix(
        "gate: each other plan in plans/ has a finished plan review noted on the commit that added it: "
          + "plans/20261218-b.md (\(finished.prefix(7)))"), "\(other)")
    try git(
      ["fetch", "--quiet", "origin", "refs/notes/commit-review/agy:refs/notes/commit-review/agy"],
      in: folder)
    try noteOnOrigin(
      "agy m plan \(spent)^..\(spent) failed: the reviewer exited 3", kind: "agy", on: spent,
      in: folder)
    #expect(
      looked(folder).refusal?.hasPrefix("plans/20261218-a.md, added by commit ") == true,
      "\(looked(folder))")
  }
}

/// The refs are read in the order of their names, not of time: a reviewer whose quota is spent, read last, hides no
/// failure of another that can be mended.
@Test func anotherReviewersFailureHoldsThePlanOfOneWithNoQuota() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    let plan = try adding("plans/20261218-a.md", in: folder)
    try noteOnOrigin(
      "agy m plan \(plan)^..\(plan) failed: the reviewer exited 3", kind: "agy", on: plan,
      in: folder)
    try noteOnOrigin(
      "glm m plan \(plan)^..\(plan) failed: glm's quota is spent", kind: "glm", on: plan, in: folder
    )
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    #expect(
      looked(folder).refusal?.hasPrefix("plans/20261218-a.md, added by commit ") == true,
      "\(looked(folder))")
  }
}

/// The commit that builds a plan and deletes it is held as the work beside it is.
@Test func theWorkThatDeletesAPlanIsHeld() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    try FileManager.default.removeItem(atPath: "\(folder)/plans/20261218-a.md")
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    try commit("Build\n\nGate: none\nUntested: none", in: folder)
    #expect(looked(folder).refusal?.hasPrefix("plans/20261218-a.md, added by commit ") == true)
  }
}

/// Where origin's notes cannot be fetched, git's words say why beside the plan.
@Test func notesNotFetchedAreSaid() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    try git(["remote", "set-url", "origin", "\(folder)/../nowhere.git"], in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.contains(
        ", has no finished plan review noted on it in this clone, which holds none of origin's "
          + "refs/notes/commit-review/*; origin's notes were not fetched, git fetch ended with exit status 128: "
      ),
      "none were fetched last: \(refusal)")
  }
}

/// What mends the fetch and what the plan's own commit asks for are said one after the other, each whole.
@Test func aPlanWithCodeBesideItWhoseNotesAreNotFetchedIsToldBoth() throws {
  try withOrigin { folder in
    try write(["plans/20261218-a.md": "# A\n", "src/b.swift": "let b = 1\n"], in: folder)
    try commit("Plan", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try git(["remote", "set-url", "origin", "\(folder)/../nowhere.git"], in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let refusal = try #require(looked(folder).refusal)
    #expect(
      refusal.contains(
        "\nmend that and run the gate again, as origin may hold a finished review by now. Where origin holds none, the "
          + "plan is still to be reviewed. That commit also changes src/b.swift: one-gate review reviews as a plan only a "
          + "commit of documents alone, "), "\(refusal)")
  }
}

/// A folder whose origin's notes hold a review of its plan that ended as `end`, fetched once, and whose origin cannot be
/// reached since, with work that waits for the plan's review.
private func withOldNotes(ofAReview end: String, _ work: (_ folder: String) throws -> Void) throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    let added = try adding("plans/20261218-a.md", in: folder)
    try noteOnOrigin("agy m plan \(added)^..\(added) \(end)", kind: "agy", on: added, in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    try #require(looked(folder).refusal == nil, "\(looked(folder))")
    try git(["remote", "set-url", "origin", "\(folder)/../nowhere.git"], in: folder)
    try work(folder)
  }
}

/// A quota that was spent when the notes were fetched last may have been followed by a failure to mend, or by a finished
/// review: where origin cannot be asked it lets nothing through.
@Test func aSpentQuotaOfOldNotesLetsNothingThrough() throws {
  try withOldNotes(ofAReview: "failed: agy's quota is spent") { folder in
    let refusal = try #require(looked(folder).refusal)
    #expect(refusal.contains("failed: agy's quota is spent)"), "\(refusal)")
    #expect(
      refusal.contains("; origin's notes were not fetched, git fetch ended with exit status 128: "),
      "\(refusal)")
    // the review it asks for may be there
    #expect(
      refusal.contains(
        "\nmend that and run the gate again, as origin may hold a finished review by now. Where origin holds none, the plan "
          + "is still to be reviewed: review it "), "\(refusal)")
    #expect(
      refusal.contains(
        " in origin's refs/notes/commit-review/* as they were fetched last (agy m plan "),
      "\(refusal)")
  }
}

/// A finished review stays one whatever came after it, so the work passes by the notes fetched before, which is said.
@Test func aFinishedReviewOfOldNotesPassesAndSaysThatOriginWasNotAsked() throws {
  try withOldNotes(ofAReview: "0") { folder in
    let said = try #require(passed(folder), "\(looked(folder))")
    #expect(
      said.contains(
        "; origin was not asked for newer notes: origin's notes were not fetched, git fetch ended with exit status 128: "
      ), "\(said)")
  }
}

/// A fetch that does not end is stopped at its bound and said, as it would hold every one-gate test.
@Test func aFetchThatHangsIsStoppedAtItsBound() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    try git(["config", "protocol.ext.allow", "always"], in: folder)
    try git(["remote", "set-url", "origin", "ext::sleep 900"], in: folder)
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    var refusal: String?
    do {
      try refuseWorkOnPlansNotReviewed(repository: folder, fetchBound: .seconds(1)) { _ in }
    } catch {
      refusal = "\(error)"
    }
    // by the bound's end, and not with the status of a git whose program ended by itself
    #expect(
      refusal?.contains(
        "; origin's notes were not fetched, git fetch ended with \(End.pastItsBound(of: 1).whatHappened)"
      ) == true,
      "\(refusal ?? "")")
  }
}

/// A run with nothing a push would publish, as on GitHub or of a commit `one-gate due` named, passes before any fetch.
@Test func nothingUnpublishedFetchesNothing() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    try git(["remote", "set-url", "origin", "\(folder)/../nowhere.git"], in: folder)
    #expect(
      passed(folder)?.hasPrefix(
        "gate: nothing a push would publish or the working tree holds is outside plans/")
        == true)
  }
}

@Test(arguments: [
  ("agy m plan a^..a 0", true), ("glm m plan none..a 12", true),
  ("agy m plan a^..a failed: 3", false),
  ("agy m range a..b 3", false), ("agy m commit a^..a 3", false), ("agy m plan a^..a", false),
  ("agy m plan a^..a -1", false),
])
func aFinishedPlanReviewIsAPlansLineWithItsPoints(line: String, finished: Bool) {
  #expect(isAFinishedPlanReview(line) == finished)
}

@Test(arguments: [
  ("agy m plan a^..a failed: agy's quota is spent", true),
  ("agy m plan a^..a failed: the reviewer said its quota is spent", false),
  ("agy m range a..b failed: agy's quota is spent", false), ("agy m plan a^..a 0", false),
])
func aPlanReviewWithNoQuotaIsCommitReviewsOwnWords(line: String, spent: Bool) {
  #expect(isAPlanReviewWithNoQuota(line) == spent)
}

/// The one who asked for the look is told what it waits for, wherever that one's lines go. The line itself lets the lock go,
/// however long the look takes to come to it, and a look that waits and says nothing is ended by the net.
@Test func theWaitForTheLockOfTheReviewsRefsIsSaidToTheCaller() throws {
  try withOrigin(pushed: ["plans/20261218-a.md": "# A\n"]) { folder in
    try write(["src/a.swift": "let a = 1\n"], in: folder)
    let lock = try takeTheLock("\(folder)/.git/one-gate-review-refs.lock")
    let (lookHasEnded, netHasEnded) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
    let isLetGoByTheNet = Mutex(false)
    Thread.detachNewThread {
      if lookHasEnded.wait(timeout: .now() + .seconds(secondsUntilATestGivesUp)) == .timedOut {
        isLetGoByTheNet.withLock { $0 = true }
        flock(lock, LOCK_UN)
      }
      netHasEnded.signal()
    }
    let words = "waiting for the refs of the reviews in "
    var said: [Line] = []
    let refused = #expect(throws: Refused.self) {
      try refuseWorkOnPlansNotReviewed(repository: folder) { line in
        said.append(line)
        if "\(line)".contains(words) { flock(lock, LOCK_UN) }
      }
    }
    lookHasEnded.signal()
    netHasEnded.wait()
    close(lock)
    #expect(
      !isLetGoByTheNet.withLock { $0 },
      "the test's net let the lock go, as the look had not ended after \(secondsUntilATestGivesUp) s"
    )
    #expect("\(said)".contains(words), "\(said)")
    #expect("\(String(describing: refused))".contains("has no finished plan review"))
  }
}
