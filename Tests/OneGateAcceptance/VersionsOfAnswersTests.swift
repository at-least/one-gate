import Foundation
import OneGate
import OneGateFixtures
import Testing

/// `work` is given kite, which has an open answer to a point that heron mended by the commit, pushed.
private func withAMendedPoint(
  servedBy scheme: String = "",
  _ work: (_ kite: ReviewedRepository, _ heron: ReviewedRepository, _ mend: String) throws -> Void
) throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    let origin = "\(kite.folder)/heron.git"
    try git(["config", "uploadpack.allowFilter", "true"], in: origin)
    try git(["remote", "set-url", "origin", "\(scheme)\(origin)"], in: heron.checkout)
    let mend = try heron.pushed(["Sources/Wire.swift": "mended\n"], "An empty frame is read")
    let (end, text) = try heron.review("close", id, "mended", mend)
    try #require(end == .exited(0), "\(text)")
    try work(kite, heron, mend)
  }
}

extension ReviewedRepository {
  /// The tags of `names` on `commit`, pushed.
  fileprivate func tag(_ commit: String, _ names: String...) throws {
    for name in names { try git(["tag", name, commit], in: checkout) }
    try git(["push", "--quiet", "--tags", "origin"], in: checkout)
  }

  fileprivate func answer() throws -> String {
    try written(try #require(try ids(of: "kite", "answer").first))
  }
}

/// An open answer to a point of `library`, mended by a commit that nobody has, whose origin is at `address`.
private func openAnswer(of library: String, at address: String) -> String {
  """
  ---
  state: open
  kind: answer
  repository: kite
  library: \(library)
  library-origin: \(address)
  answers: \(library)/feedback-kite-1
  answered: mended 1111111111111111111111111111111111111111
  workaround: nowhere
  raised: 2026-12-20T10:00:00+0800
  ---
  # It hangs

  Its words.

  """
}

/// The work is told with the version to take, and what was found is written, so that the origin is asked once.
@Test func anAnswerNamesTheOldestVersionThatHoldsTheCommit() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag("\(mend)~1", "0.29.0")
    try heron.tag(mend, "0.100.0", "0.30.0", "released")
    let said =
      "[mended in 0.30.0, by \(mend.prefix(12)): take away the workaround at Sources/Wire.swift:3]"
    let (end, first) = try kite.review("findings")
    #expect(end == .exited(0), "\(first)")
    #expect(first.contains(said), "\(first)")
    let answer = try kite.answer()
    #expect(answer.contains("\nversion: 0.30.0\n"), "\(answer)")
    #expect(answer.contains("## Its version\n\nThe fault is mended in 0.30.0, by "), "\(answer)")
    try FileManager.default.removeItem(atPath: "\(kite.folder)/heron.git")
    let second = try kite.review("findings").text
    #expect(second.contains(said), "\(second)")
    #expect(!second.contains("is not known"), "\(second)")
  }
}

/// It is no work yet, so it takes one line of the list and none of the findings' count. The origin is one that leaves out what a
/// clone asks it to, as GitHub's do: the clone has no files, and finds what comes later all the same.
@Test func anAnswerMendedInNoVersionYetIsCountedAndNotListed() throws {
  try withAMendedPoint(servedBy: "file://") { kite, heron, mend in
    try heron.tag("\(mend)~1", "v0.29.0")
    let (end, none) = try kite.review("findings")
    #expect(end == .exited(0), "\(none)")
    #expect(none.contains("no open finding of kite"), "\(none)")
    #expect(none.contains("\n1 answer is mended and in no version yet"), "\(none)")
    #expect(!none.contains("- kite/answer-"), "\(none)")
    #expect(!(try kite.answer().contains("\nversion: ")))
    try heron.tag(mend, "v0.30.0")
    let listed = try kite.review("findings").text
    #expect(listed.contains("[mended in v0.30.0, by "), "\(listed)")
    let clone = "\(kite.home)/.cache/one-gate/libraries/file\(kite.folder)/heron.git"
    let objects = try gitAnswer(
      ["cat-file", "--batch-all-objects", "--batch-check=%(objecttype)"], in: clone)
    #expect(Set(objects.split(separator: "\n")) == ["commit"])
  }
}

@Test func anAnswerOfALibraryWithNoVersionsIsListedAtOnceWithTheCommit() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag(mend, "released")
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(
      text.contains(
        "[mended by \(mend.prefix(12)), and heron has no versions: take away the workaround at "),
      "\(text)")
    #expect(try kite.answer().contains("\nversion: none\n"))
  }
}

/// A commit that origin has no more, as of a branch that was rebased, is in no version ever: that is said.
@Test func aCommitThatTheLibraryNoLongerHasIsSaid() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag("\(mend)~1", "0.29.0")
    try git(["push", "--quiet", "--force", "origin", "\(mend)~1:main"], in: heron.checkout)
    try git(
      ["--git-dir", "\(kite.folder)/heron.git", "reflog", "expire", "--expire=now", "--all"],
      in: kite.folder)
    try git(
      ["--git-dir", "\(kite.folder)/heron.git", "gc", "--quiet", "--prune=now"], in: kite.folder)
    let text = try kite.review("findings").text
    #expect(text.contains("Of 1 mended answer it is not known"), "\(text)")
    #expect(text.contains("has no commit \(mend.prefix(12)) any more (1)"), "\(text)")
  }
}

/// A session waits for the list at its start: the bound is of all answers together, however many origins do not answer, and the
/// list is there with what it knows.
@Test func theListWaitsForOriginsThatNeverAnswerNoLongerThanItsOneBound() throws {
  let count = 40
  var findings = ["kite/range-a-fake-1.md": findingOfAReview("Of a review", of: "kite")]
  for n in 1...count {
    findings["kite/answer-heron\(n)-1.md"] = openAnswer(
      of: "heron\(n)", at: "git@example.com:owner/heron\(n).git")
  }
  try withAReviewedRepository(filesOfARaiser, findings: findings) { kite in
    let ssh = "\(kite.home)/bin/never-answers"
    try write(["bin/never-answers": "#!/bin/sh\nexec sleep 900\n"], in: kite.home)
    try makeExecutable(ssh)
    let waiting = ReviewedRepository(
      checkout: kite.checkout, home: kite.home,
      environment: kite.environment.merging(["GIT_SSH_COMMAND": ssh]) { $1 })
    let began = ContinuousClock.now
    let (end, text) = try waiting.review("findings")
    let took = ContinuousClock.now - began
    #expect(end == .exited(0), "\(text)")
    // 8 at once with a bound for each would take 50 s, and one after another 400
    #expect(took < .seconds(40), "\(took)")
    #expect(text.contains("1 open finding of kite, all shown here"), "\(text)")
    #expect(text.contains("- kite/range-a-fake-1 ("), "\(text)")
    #expect(
      text.contains(
        "\nOf \(count) mended answers it is not known whether a version holds the commit"),
      "\(text)")
    #expect(text.contains("within 10s"), "\(text)")
  }
}

/// Another machine's push came before the one that writes the version: that is written over it, but not where the other closed
/// the answer.
@Test(arguments: [false, true])
func aVersionThatAnotherPushCameBeforeIsWrittenByWhatThenStands(theOtherClosedIt: Bool) throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag(mend, "0.30.0")
    let id = try #require(try kite.ids(of: "kite", "answer").first)
    let other =
      theOtherClosedIt
      ? "sed 's/^state: open$/state: closed/' \(id).md >x && mv x \(id).md" : "echo x >another.txt"
    try kite.others(before: .findings, [kite.anotherClone(other, as: "another")])
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(text.contains("came first, so what is written there is worked out anew"), "\(text)")
    #expect(try kite.answer().contains("\nversion: 0.30.0\n") == !theOtherClosedIt)
    #expect(try kite.pushes(of: .findings) == (theOtherClosedIt ? 1 : 2))
  }
}

/// What the findings hold as a library's origin is anybody's words to git.
@Test func anAnswersOriginThatStartsAnotherProgramIsNotAsked() throws {
  try withAReviewedRepository(
    filesOfARaiser,
    findings: ["kite/answer-heron-1.md": openAnswer(of: "heron", at: "marker::x/heron")]
  ) { kite in
    try kite.withAMarker()
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(!FileManager.default.fileExists(atPath: "\(kite.home)/started"), "\(text)")
    #expect(text.contains("transport 'marker' not allowed"), "\(text)")
  }
}

/// The version is added to the answer as it then stands: what another push wrote into its text stays.
@Test func whatAnotherPushWroteIntoAnAnswerStandsBesideItsVersion() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag(mend, "0.30.0")
    let id = try #require(try kite.ids(of: "kite", "answer").first)
    try kite.others(
      before: .findings, [kite.anotherClone("echo 'Written meanwhile.' >>\(id).md", as: "another")])
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    let answer = try kite.answer()
    #expect(answer.contains("\nversion: 0.30.0\n"), "\(answer)")
    #expect(answer.contains("\nWritten meanwhile.\n"), "\(answer)")
  }
}
