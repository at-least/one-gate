import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let a = "244223365163da12f8783f36063c0f72a01228f6"
private let b = "3ed36bb0bf64470f4d70035c627361ee76b38ff2"
private let c = "0b0f9de0b0f9de0b0f9de0b0f9de0b0f9de0b0f9"
private let reviewer = Reviewer(
  name: "fake", model: "a-model", program: "/x", words: ["{prompt}"], copied: [], marks: [],
  environment: [:],
  planPrompt: "/p", rangePrompt: "/r", quotaSpent: "q", tell: ["t", "{repository}", "{message}"],
  atOnce: 1)

/// Each shape of a range's line that the old program or R2 writes is read for what it covers, and a plan's line, or
/// one of no such shape, is none.
@Test func eachShapeOfARangesLineIsRead() throws {
  let whole = try #require(RangeLine("fake m range \(a)..\(b) 3"))
  #expect(whole.reviewer == "fake")
  #expect(whole.model == "m")
  #expect(whole.excluded == [a])
  #expect(whole.tip == b)
  #expect(whole.part == nil)
  #expect(whole.end == .points(3))
  let part = RangeLine("fake m range-part-2-of-5 \(a),\(c)..\(b) 0")
  #expect(part?.excluded == [a, c])
  #expect(part?.part == RangePart(index: 2, of: 5))
  #expect(
    RangeLine("fake m range \(a)..\(b) failed: the reviewer exited 1")?.end
      == .failed(at: nil, why: "the reviewer exited 1"))
  #expect(
    RangeLine("fake m range \(a)..\(b) failed at 2026-12-22T07:00:00+0800: it broke")?.end
      == .failed(at: "2026-12-22T07:00:00+0800", why: "it broke"))
  #expect(RangeLine("fake m start \(b)")?.end == .start)
  for none in [
    "fake m plan \(b)^..\(b) 2", "fake m range \(a)..\(b)", "fake m range \(a)..\(b) -1",
    "fake m range-part-6-of-5 \(a)..\(b) 1", "fake m range HEAD..\(b) 1", "fake m start \(b) 1",
    "", "fake m range \(a)...\(b) 1",
  ] {
    #expect(RangeLine(none) == nil, "\(none)")
  }
}

/// Nobody is to read a range again that any reviewer finished, whole or in each of its parts; a failed range is none, nor one
/// of whose parts one is missing, failed or another reviewer's, nor is a start.
@Test func whatAnyReviewerFinishedIsFinished() {
  let d = "1111111111111111111111111111111111111111"
  let e = "2222222222222222222222222222222222222222"
  let f = "3333333333333333333333333333333333333333"
  let lines = [
    "fake m range \(a)..\(b) 2",
    "fake m range-part-1-of-2 \(a)..\(c) 0", "fake m range-part-2-of-2 \(a)..\(c) 1",
    "fake m range-part-1-of-2 \(a)..\(d) 0", "fake m range-part-2-of-2 \(a)..\(d) failed: it broke",
    "fake m range-part-1-of-3 \(a)..\(e) 0", "fake m range-part-3-of-3 \(a)..\(e) 0",
    "other m range-part-2-of-3 \(a)..\(e) 0",
    "fake m range \(a)..\(f) failed at 2026-12-22T07:00:00+0800: it broke",
    "other m range \(b)..\(f) 4", "other m range \(a)..\(b) 1",
    "fake m start \(a)",
    "fake m plan \(b)^..\(b) 3",
  ]
  #expect(
    rangesFinished(lines: lines, for: .linux, passedOver: [])
      == [
        NamedRange(excluded: [a], tip: b), NamedRange(excluded: [a], tip: c),
        NamedRange(excluded: [b], tip: f),
      ])
}

/// The end of a review at OneGate's own bound is told from every other failure by words that no reviewer's failure has: how a
/// program ended is told by its end, which an older OneGate noted for the bound too.
@Test func anEndAtTheBoundIsReadBackAndNoOtherFailureIsTakenForOne() throws {
  let time = "2026-12-22T07:00:00+0800"
  let line = try #require(
    rangeNoteLine(reviewer, excluded: [a], tip: b, end: .atTheBound(at: time, minutes: 90)))
  #expect(
    line
      == "fake a-model range \(a)..\(b) failed at \(time): OneGate ended the review at its bound of 90 minutes, before the "
      + "range was read whole")
  #expect(RangeLine(line)?.end == .atTheBound(at: time, minutes: 90))
  #expect(!isAFinishedPlanReview(line))
  #expect(!isAPlanReviewWithNoQuota(line))
  #expect(!isOfAPlan(line))
  for ended in [
    End.pastItsBound(of: 5400), .signaled(SIGKILL), .signaled(SIGTERM), .exited(124), .exited(137),
    .exited(143), .exited(255),
  ] {
    let end = try reviewEnd(
      ended, answer: "bound of 90 minutes", errors: "", quotaSpent: "q", notSignedIn: nil,
      pointsAre: .files)
    guard case .failed(let why) = end else {
      Issue.record("\(ended) is no failure but \(end)")
      continue
    }
    let noted = try #require(
      rangeNoteLine(reviewer, excluded: [a], tip: b, end: .failed(at: time, why: why)))
    #expect(RangeLine(noted)?.end == .failed(at: time, why: why), "\(noted)")
    let answer = try ReviewersAnswer(
      ended, output: "", errors: "", quotaSpent: "q", notSignedIn: nil, pointsAre: .files)
    #expect(answer.isAtTheBound == (ended == .pastItsBound(of: 5400)), "\(ended)")
  }
}

/// The line of a range of `reviewer` that OneGate ended at its bound at the given `time`.
func atTheBound(_ excluded: String, _ tip: String, by reviewer: String = "fake", at time: String)
  -> String
{
  "\(reviewer) m range \(excluded)..\(tip) failed at \(time): OneGate ended the review at its bound of 90 minutes, before the range "
    + "was read whole"
}

let days = (first: "2026-12-22T07:00:00+0800", second: "2026-12-23T08:00:00+0800")

/// A range that came to its bound once covers nothing, and twice its commits are passed over, by whichever reviewers: the same
/// range alone, each end counted once, though two machines noted it. One that can be cut is not, however often.
@Test func aRangeThatCameToItsBoundTwiceAndCannotBeCutIsPassedOver() {
  let first = atTheBound(a, b, at: days.first)
  func passedOver(_ lines: [String], canBeCut: Bool = false) -> [RangePassedOver] {
    rangesPassedOver(lines: lines, for: .linux) { _ in canBeCut }
  }
  for once in [
    [first], [first, first], [first, atTheBound(c, b, at: days.second)],
    [first, atTheBound(a, c, at: days.second)],
    [first, "fake m range \(a)..\(b) failed at \(days.second): it broke"],
  ] {
    #expect(passedOver(once) == [], "\(once)")
    #expect(rangesFinished(lines: once, for: .linux, passedOver: []) == [], "\(once)")
  }
  for (second, reviewers) in [("fake", ["fake"]), ("other", ["fake", "other"])] {
    let twice = [first, atTheBound(a, b, by: second, at: days.second)]
    let range = NamedRange(excluded: [a], tip: b)
    let given = [RangePassedOver(range: range, reviewers: reviewers)]
    #expect(passedOver(twice) == given)
    #expect(rangesFinished(lines: twice, for: .linux, passedOver: given) == [range])
    #expect(passedOver(twice + twice, canBeCut: true) == [])
  }
}

/// What R2 notes is read back as it was noted, a spent quota being noted nowhere, and no line of a range or a start is a plan's, so none releases a plan
/// in the gate.
@Test func whatARangeNotesIsReadBackAndReleasesNoPlan() throws {
  #expect(rangeNoteLine(reviewer, excluded: [a], tip: b, end: .quotaSpent) == nil)
  let noted = [
    try #require(rangeNoteLine(reviewer, excluded: [a, c], tip: b, end: .points(4))),
    // as an earlier version noted it, which the notes still hold
    "fake a-model range \(a)..\(b) failed at 2026-12-22T07:00:00+0800: fake's quota is spent",
    try #require(
      rangeNoteLine(
        reviewer, excluded: [a], tip: b,
        end: .failed(at: "2026-12-22T07:00:00+0800", why: "it broke\nthere"))),
    rangeStartLine(reviewer, tip: b),
  ]
  #expect(noted[0] == "fake a-model range \(a),\(c)..\(b) 4")
  #expect(RangeLine(noted[0])?.end == .points(4))
  #expect(RangeLine(noted[1])?.end == .quotaSpent)
  #expect(
    RangeLine(noted[2])?.end == .failed(at: "2026-12-22T07:00:00+0800", why: "it broke there"))
  #expect(RangeLine(noted[3])?.end == .start)
  for line in noted {
    #expect(!isOfAPlan(line), "\(line)")
    #expect(!isAFinishedPlanReview(line), "\(line)")
    #expect(!isAPlanReviewWithNoQuota(line), "\(line)")
  }
}

/// An older OneGate reads the notes by `RangeLine` and by the forms of a plan's line, as this one does: what stands beside a
/// range's end is none of either, so its ranges begin where they did, whatever words the path holds.
@Test func theLinesBesideARangesEndAreNoRangesAndNoPlans() {
  let beside = [
    "fake m not-reviewed \(a)..\(b) 3 port/", "fake m not-reviewed-came \(a)..\(b) port/",
    "fake m not-reviewed-went \(a)..\(b) a range \(a)..\(c) 0",
  ]
  for line in beside {
    #expect(RangeLine(line) == nil, "\(line)")
    #expect(!isOfAPlan(line), "\(line)")
  }
  let range = "fake m range \(a)..\(b) 0"
  #expect(
    rangesFinished(lines: [range] + beside, for: .linux, passedOver: []) == [
      NamedRange(excluded: [a], tip: b)
    ])
}

/// A range is due a day after the older of its first commit's and its tip's committer times, and one whose tip has a
/// failed review noted is due a day after the time noted, whatever its commits' times.
@Test func aRangeIsDueADayAfterItsOlderCommitOrItsFailure() throws {
  let older = Date(timeIntervalSince1970: 1_000_000)
  let newer = older.addingTimeInterval(5_000)
  func due(
    _ first: Date, _ tip: Date, failed: Date? = nil, another: Date? = nil, isFull: Bool = false
  ) -> Date {
    rangeDue(
      firstCommitted: first, tipCommitted: tip, failedOnTipAt: failed,
      anotherFailedOnTipAt: another,
      isFull: isFull)
  }
  #expect(due(newer, older) == older + rangeWait)
  #expect(due(older, newer) == older + rangeWait)
  let failed = try #require(rangeLineTime("2026-12-22T07:00:00+0800"))
  #expect(failed == Date(timeIntervalSince1970: 1_797_894_000))
  #expect(due(older, older, failed: failed) == failed + rangeWait)
  #expect(due(older, older, failed: failed, isFull: true) == failed + rangeWait)
  // for one that has not failed the failure of another says that the range had its turn, and has it wait for nothing
  #expect(due(older, older, failed: failed, another: older) == failed + rangeWait)
  #expect(due(older, older, another: failed) == older + rangeWait)
  #expect(due(failed, failed, another: failed) == failed)
}

/// A clone whose origin's default branch has the commits `messages` on its first, each changing a file, with origin's
/// HEAD set: the commits, the first first.
func cloneWithCommits(
  _ messages: [String], _ work: (_ clone: String, _ commits: [String]) throws -> Void
) throws {
  try inRepository(["README.md": "a\n"]) { folder in
    var commits = [try gitAnswer(["rev-parse", "HEAD"], in: folder)]
    for message in messages {
      try write(["\(message).txt": "\(message)\n"], in: folder)
      try commit(message, in: folder)
      commits.append(try gitAnswer(["rev-parse", "HEAD"], in: folder))
    }
    try originOfTheClone(folder)
    try work(folder, commits)
  }
}

/// Gives `folder` an origin of what it holds now.
func originOfTheClone(_ folder: String) throws {
  let origin = "\(folder)/../origin.git"
  try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
  try git(["remote", "add", "origin", origin], in: folder)
  try git(["fetch", "--quiet", "origin"], in: folder)
  try git(["remote", "set-head", "origin", "main"], in: folder)
}

/// Notes `line` on `commit` in the ref of the reviewer that it names, as `one-gate test` fetches it from origin.
func noted(_ line: String, on commit: String, in clone: String) throws {
  let reviewer = line.prefix { $0 != " " }
  try git(
    ["notes", "--ref", "\(reviewNotesFetched)\(reviewer)", "append", "--message", line, commit],
    in: clone)
}

/// The range of `clone` that is to be reviewed, as `reviewer` has it, or an error with what `rangeToReview` gave in its place and what
/// it said beside that.
func theRange(
  foundIn clone: String, by reviewer: String = "fake", commitsAtMost bound: Int = rangeCommitsBound
) throws -> ReviewRange {
  let (found, said) = try rangeToReview(in: clone, by: reviewer, commitsAtMost: bound)
  guard case .range(let range) = found else {
    throw Refused(
      "rangeToReview(in: \(clone), by: \(reviewer), commitsAtMost: \(bound)) gave no range but \(found), and said \(said)"
    )
  }
  return range
}

/// A ref of notes stays once its last note is taken away, and `git grep` ends with 1 over it, as over blank notes alone: no
/// line stands there, so the reviewer's ranges have not begun.
@Test(arguments: [false, true])
func aRefWithNoLineOfNotesHoldsNoLine(holdsABlankNote: Bool) throws {
  try cloneWithCommits(["two"]) { clone, commits in
    let ref = "\(reviewNotesFetched)fake"
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try git(["notes", "--ref", ref, "remove", commits[0]], in: clone)
    if holdsABlankNote {
      try git(
        ["notes", "--ref", ref, "add", "--allow-empty", "--message", "", commits[0]], in: clone)
    }
    try #require(!gitAnswer(["for-each-ref", ref], in: clone).isEmpty)
    #expect(try linesNoted(in: clone) == [])
    #expect(
      try rangeToReview(in: clone, by: "fake", commitsAtMost: rangeCommitsBound).found
        == .start(tip: commits[1]))
  }
}

/// A reviewer with no line is one whose ranges begin at the tip, past every commit that waits: so its lines are read whatever
/// a user has set for `git grep`, and whatever is binary by the attributes.
@Test(arguments: [
  "grep.lineNumber true", "grep.column true", "grep.patternType fixed", "core.attributesFile",
])
func aReviewersLinesAreReadWhateverTheUserHasSet(setting: String) throws {
  try cloneWithCommits(["two"]) { clone, commits in
    let line = "fake m start \(commits[0])"
    try noted(line, on: commits[0], in: clone)
    try write([".git/of-the-user": "* -diff\n"], in: clone)
    let words = setting.split(separator: " ").map(String.init)
    try git(
      ["config", words[0], words.count > 1 ? words[1] : "\(clone)/.git/of-the-user"], in: clone)
    #expect(try linesNoted(in: clone) == [line])
  }
}

/// `git grep` ends with 1 too where a note's own object is not in the clone, and says so: whether a line stands there is not
/// known then.
@Test func aNoteWhoseObjectIsNotThereIsRefusedAndNotTakenForNoLine() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let note = try gitAnswer(
      ["notes", "--ref", "\(reviewNotesFetched)fake", "list", commits[0]], in: clone)
    try FileManager.default.removeItem(
      atPath: "\(clone)/.git/objects/\(note.prefix(2))/\(note.dropFirst(2))")
    let refused = try #require(throws: Refused.self) { try linesNoted(in: clone) }
    #expect(refused.description.contains(note), "\(refused)")
  }
}

/// A reviewer with no finished line has its ranges begin at the tip; with one, its range is the commits after its B,
/// and is reviewed once a finished line stands on the tip.
@Test func aClonesRangeBeginsAtTheTipOrAfterTheFinishedLine() throws {
  try cloneWithCommits(["two", "three", "four"]) { clone, commits in
    #expect(
      try rangeToReview(in: clone, by: "fake", commitsAtMost: rangeCommitsBound).found
        == .start(tip: commits[3]))
    try noted("fake m start \(commits[1])", on: commits[1], in: clone)
    let range = try theRange(foundIn: clone)
    #expect(range.branch == "refs/remotes/origin/main")
    #expect(range.tip == commits[3])
    #expect(range.excluded == [commits[1]])
    #expect(range.commits == [commits[2], commits[3]])
    try noted("fake m range \(commits[1])..\(commits[3]) 2", on: commits[3], in: clone)
    #expect(
      try rangeToReview(in: clone, by: "fake", commitsAtMost: rangeCommitsBound).found
        == .reviewed(tip: commits[3]))
  }
}

/// A finished line whose B is gone, or stands only on another branch, is passed over, and one line says how many, so its commits are in
/// the default branch's range; of two that count, the one the other reaches is left out of the A's.
@Test func aFinishedLineOffTheDefaultBranchIsPassedOver() throws {
  try cloneWithCommits(["two", "three"]) { clone, commits in
    try git(["switch", "--quiet", "--create", "side", commits[1]], in: clone)
    try write(["side.txt": "side\n"], in: clone)
    try commit("side", in: clone)
    let side = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    let gone = "1234567890abcdef1234567890abcdef12345678"
    try noted("fake m range \(commits[0])..\(gone) 0", on: commits[0], in: clone)
    try noted("fake m range \(commits[0])..\(side) 1", on: side, in: clone)
    let (alone, said) = try rangeToReview(in: clone, by: "fake", commitsAtMost: rangeCommitsBound)
    #expect(alone == .start(tip: commits[2]))
    #expect(
      said == [
        "2 commits on which reviewers noted a start or a finished range count for nothing, as refs/remotes/origin/main does not "
          + "reach them, as after a rebase or of a branch that did not land: 1 of them is in this clone no more"
      ])
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted("fake m range \(commits[0])..\(commits[1]) 0", on: commits[1], in: clone)
    let range = try theRange(foundIn: clone)
    #expect(range.excluded == [commits[1]])
    #expect(range.commits == [commits[2]])
  }
}

/// A range whose tip has a failed review of R2 noted is due a day after the time noted there.
@Test func aRangeThatFailedOnItsTipIsDueADayAfterTheFailure() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted(
      "fake m range \(commits[0])..\(commits[1]) failed at 2026-12-22T07:00:00+0800: it broke",
      on: commits[1], in: clone)
    let range = try theRange(foundIn: clone)
    #expect(range.due == Date(timeIntervalSince1970: 1_797_894_000) + rangeWait)
  }
}

/// A line that notes a spent quota, as an earlier version wrote one, says nothing of the commits: a range with it on its tip
/// is due as one never tried, and one whose review failed too waits its day from that failure, whichever line is last.
@Test(
  arguments: [
    (["fake's quota is spent"], nil),
    (["it broke", "fake's quota is spent"], 0),
    (["fake's quota is spent", "it broke"], 1),
    // of no reviewer's quota that the line is not of
    (["other's quota is spent"], 0),
  ] as [([String], Int?)])
func aSpentQuotaNotedOnTheTipDelaysNoRange(whys: [String], failure: Int?) throws {
  try cloneWithCommits(["two"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let untried = try theRange(foundIn: clone)
    let times = ["2100-12-22T07:00:00+0800", "2100-12-22T09:00:00+0800"]
    for (why, time) in zip(whys, times) {
      try noted(
        "fake m range \(commits[0])..\(commits[1]) failed at \(time): \(why)", on: commits[1],
        in: clone)
    }
    let range = try theRange(foundIn: clone)
    #expect(range.commits == [commits[1]])
    let failed = try failure.map { try #require(rangeLineTime(times[$0])) }
    #expect(range.due == failed?.addingTimeInterval(rangeWait) ?? untried.due)
  }
}

/// What is left of a range that was due: none, as another run reviewed it or no noted line is reached any more, or one that
/// is not due any more, as one that failed waits for a day.
@Test func aRangeLeftToNoReviewIsSaidToBeReviewedOrNotDueYet() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    let home = "\(clone)/../home"
    let ref = "refs/notes/commit-review/fake"
    let reviewer = Reviewer(
      name: "fake", model: "m", program: "/bin/true", words: ["{prompt}"], copied: [], marks: [],
      environment: [:], planPrompt: "/dev/null", rangePrompt: "/dev/null", quotaSpent: "q",
      tell: ["true", "{repository}", "{message}"], atOnce: 1)
    func said(after line: String?, on commit: String) throws -> String {
      if let line {
        try git(["notes", "--ref", ref, "append", "--message", line, commit], in: clone)
        try git(["push", "--quiet", "origin", ref], in: clone)
      }
      var said: [String] = []
      let end = try reviewRange(
        of: clone, by: reviewer, among: [reviewer], as: reviewer.agent, shown: [], findings: "none",
        home: home,
        .next(dueAt: Date(timeIntervalSince1970: 0)), for: .linux
      ) { said.append("\($0)") }
      #expect(end == nil)
      return said.joined(separator: "\n")
    }
    let unknown = try said(after: nil, on: commits[0])
    #expect(
      unknown.contains(
        "has no range to review now, as no line of a reviewer is noted that \(commits[1].prefix(12)) reaches any more"
      ), "\(unknown)")
    _ = try said(after: "fake m start \(commits[0])", on: commits[0])
    let failed = try said(
      after:
        "fake m range \(commits[0])..\(commits[1]) failed at 2026-12-22T07:00:00+0000: it broke",
      on: commits[1])
    let due = reviewTimeFormat().string(
      from: try #require(rangeLineTime("2026-12-23T07:00:00+0000")))
    #expect(
      failed.contains(
        "has no range to review now, as the one up to \(commits[1].prefix(12)) is not due before \(due)"
      ), "\(failed)")
    #expect(!failed.contains("another run"), "\(failed)")
    let reviewed = try said(
      after: "fake m range \(commits[0])..\(commits[1]) 0", on: commits[1])
    #expect(
      reviewed.contains("has no range to review now, as another run reviewed it meanwhile"),
      "\(reviewed)")
  }
}

/// Every byte the reviewer is given of a copy: each object of its repository, and each file under `folders`, its
/// repository's folder among them.
private func everythingGiven(copy: String, folders: [String]) throws -> String {
  var given = try gitAnswer(["cat-file", "--batch-all-objects", "--batch"], in: copy)
  for folder in folders where FileManager.default.fileExists(atPath: folder) {
    for path in try FileManager.default.subpathsOfDirectory(atPath: folder) {
      let whole = "\(folder)/\(path)"
      guard !isFolder(whole) else { continue }
      given += String(decoding: try Data(contentsOf: URL(fileURLWithPath: whole)), as: UTF8.self)
    }
  }
  return given
}

/// The range of a clone whose first commit holds a file deleted at A, after which `changes` are committed in turn, each
/// a set of files to write (an empty text deletes the file): the clone, the range, and the copy's two folders. A holds
/// `ofA`, `ids` is the kind of its ids, and `before` is run in the clone before the copy is made.
private func copied(
  _ changes: [[String: String]], ofA: [String: String] = [:], ids: String = "sha1",
  before: (_ clone: String) throws -> Void = { _ in },
  _ check: (
    _ clone: String, _ range: ReviewRange, _ copy: String, _ beside: String, _ form: RangeCopyForm
  )
    throws -> Void
) throws {
  try inRepository(["README.md": "a\n", "old.txt": "ONLY-BEFORE-A\n"], ids: ids) { folder in
    try FileManager.default.removeItem(atPath: "\(folder)/old.txt")
    try write(["a.txt": "a\n"].merging(ofA) { $1 }, in: folder)
    try commit("A", in: folder)
    let a = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    for (index, files) in changes.enumerated() {
      for (path, text) in files where text.isEmpty {
        try FileManager.default.removeItem(atPath: "\(folder)/\(path)")
      }
      try write(files.filter { !$0.value.isEmpty }, in: folder)
      try commit("change \(index)", in: folder)
    }
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try git(["remote", "set-head", "origin", "main"], in: folder)
    try noted("fake m start \(a)", on: a, in: folder)
    let range = try theRange(foundIn: folder)
    let copy = "\(folder)/../copy/repository"
    let beside = "\(folder)/../copy/range"
    try before(folder)
    let form = try copyOfARange(range, of: folder, into: copy, beside: beside)
    try check(folder, range, copy, beside, form)
  }
}

/// A range of single commits on from A, with no path left out in any tree, is given as its history cut at A: its
/// commits and A, and no object of a file that stood only before A.
@Test func aRangeIsGivenAsItsHistoryCutAtA() throws {
  try copied([["b.txt": "b\n"], ["c.txt": "c\n"]]) { _, range, copy, beside, form in
    #expect(form == .history)
    #expect(!FileManager.default.fileExists(atPath: "\(copy)/.git/objects/info/alternates"))
    #expect(try gitAnswer(["remote"], in: copy).isEmpty)
    // it would name the clone's folder on the machine
    #expect(!FileManager.default.fileExists(atPath: "\(copy)/.git/FETCH_HEAD"))
    let commits = try gitAnswer(["rev-list", "HEAD"], in: copy).split(separator: "\n")
    #expect(commits.count == 3)
    #expect(commits.first.map(String.init) == range.tip)
    #expect(FileManager.default.fileExists(atPath: "\(copy)/c.txt"))
    #expect(!FileManager.default.fileExists(atPath: beside))
    let given = try everythingGiven(copy: copy, folders: [copy])
    #expect(given.contains("c.txt"))
    #expect(!given.contains("ONLY-BEFORE-A"))
  }
}

/// A range one of whose commits adds a secret's file that a later one removes is given as the tip's tree alone,
/// with the differences and each commit's patch beside it, none of which holds the secret's file or what stood before
/// A.
@Test func aRangeThatHeldASecretsPathIsGivenAsItsLastTree() throws {
  try copied([
    ["secrets/key": "SECRET-MID\n", "b.txt": "b\n"], ["secrets/key": "", "c.txt": "c\n"],
  ]) {
    _, range, copy, beside, form in
    guard case .lastTree(let why) = form else {
      Issue.record("the last tree's form was wanted: \(form)")
      return
    }
    #expect(why.hasSuffix("holds secrets/key, a path left out of a review"), "\(why)")
    #expect(!FileManager.default.fileExists(atPath: "\(copy)/.git/objects/info/alternates"))
    #expect(try gitAnswer(["remote"], in: copy).isEmpty)
    let commits = try gitAnswer(["rev-list", "HEAD"], in: copy).split(separator: "\n")
    #expect(commits.count == 1)
    #expect(FileManager.default.fileExists(atPath: "\(copy)/c.txt"))
    let patches = try FileManager.default.contentsOfDirectory(atPath: "\(beside)/commits").sorted()
    #expect(
      patches
        == range.commits.enumerated().map { "000\($0.offset + 1)-\($0.element.prefix(12)).patch" })
    #expect(
      FileManager.default.fileExists(
        atPath: "\(beside)/whole-from-\(range.excluded[0].prefix(12)).diff"))
    let given = try everythingGiven(copy: copy, folders: [copy, beside])
    #expect(given.contains("b.txt"))
    #expect(!given.contains("SECRET-MID"))
    #expect(!given.contains("ONLY-BEFORE-A"))
  }
}

/// The differences and the patches are git's to the byte: a byte that is no UTF-8 and the CR of a last line that ends in
/// CR LF, both of which a text of this program's would lose.
@Test func aRangesDifferencesAreGivenToTheByte() throws {
  try inRepository(["README.md": "a\n", "secrets/key": "k\n"]) { folder in
    let a = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let line = Data([UInt8(ascii: "k"), 0xE9, UInt8(ascii: "\r"), UInt8(ascii: "\n")])
    try line.write(to: URL(fileURLWithPath: "\(folder)/latin.txt"))
    try commit("A line of Latin 1", in: folder)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let range = ReviewRange(
      branch: "refs/remotes/origin/main", tip: tip, excluded: [a], commits: [tip], due: Date(),
      failedOnTip: [:], behind: CommitsBehind(commits: 1, since: Date(timeIntervalSince1970: 0)))
    let beside = "\(folder)/../range"
    let form = try copyOfARange(range, of: folder, into: "\(folder)/../copy", beside: beside)
    try #require(form != .history)
    for given in [
      "whole-from-\(a.prefix(12)).diff", "commits/0001-\(tip.prefix(12)).patch",
    ] {
      let written = try Data(contentsOf: URL(fileURLWithPath: "\(beside)/\(given)"))
      #expect(
        written.suffix(line.count + 1) == Data("+".utf8) + line,
        "\(given): \(String(decoding: written, as: UTF8.self).debugDescription)")
    }
  }
}

#if os(Linux)
  /// A difference or a patch that is not written whole is refused, as a full disk leaves it: a reviewer of a part of a range
  /// would be noted as one of the whole. /dev/full takes no byte, which macOS has no file for.
  @Test(arguments: ["whole-from-<A>.diff", "commits/0001-<tip>.patch"])
  func aRangesDifferenceThatIsNotWrittenWholeIsRefused(file: String) throws {
    try inRepository(["README.md": "a\n", "secrets/key": "k\n"]) { folder in
      let a = try gitAnswer(["rev-parse", "HEAD"], in: folder)
      try write(["kite.txt": "a kite\n"], in: folder)
      try commit("Add a kite", in: folder)
      let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
      let range = ReviewRange(
        branch: "refs/remotes/origin/main", tip: tip, excluded: [a], commits: [tip], due: Date(),
        failedOnTip: [:], behind: CommitsBehind(commits: 1, since: Date(timeIntervalSince1970: 0)))
      let beside = "\(folder)/../range"
      try FileManager.default.createDirectory(
        atPath: "\(beside)/commits", withIntermediateDirectories: true)
      try FileManager.default.createSymbolicLink(
        atPath: "\(beside)/"
          + file.replacing("<A>", with: a.prefix(12)).replacing("<tip>", with: tip.prefix(12)),
        withDestinationPath: "/dev/full")
      let refused = #expect(throws: Refused.self) {
        try copyOfARange(range, of: folder, into: "\(folder)/../copy", beside: beside)
      }
      #expect(refused?.end == .exited(128), "\(refused?.description ?? "")")
    }
  }
#endif

/// The path that keeps a range from being given as its history is said as the file is named, not as git quotes it.
@Test func aSecretsPathOutsideASCIIIsSaidAsItIsNamed() throws {
  try copied([["secrets/é": "SECRET\n"]]) { _, range, _, _, form in
    #expect(
      form
        == .lastTree(
          why: "the tree of \(range.tip.prefix(12)) holds secrets/é, a path left out of a review"))
  }
}

/// A clone whose ids are SHA-256's is copied in each form: a repository of the other ids reads none of its objects.
@Test(arguments: [false, true]) func aCloneOfSHA256IdsIsCopied(lastTree: Bool) throws {
  let first = ["b.txt": "b\n"].merging(lastTree ? ["secrets/key": "SECRET\n"] : [:]) { $1 }
  try copied([first], ids: "sha256") { _, range, copy, beside, form in
    #expect(range.tip.count == 64)
    #expect((form != .history) == lastTree)
    #expect(try String(contentsOfFile: "\(copy)/b.txt", encoding: .utf8) == "b\n")
    let given = try everythingGiven(copy: copy, folders: [copy, beside])
    #expect(!given.contains("SECRET"))
    #expect(given.contains("\n+b\n") == lastTree, "the difference and the patch")
  }
}

/// A shallow clone lacks the parents of its first commit, and git shows that one as all it holds.
@Test func aCommitWhoseParentsAShallowCloneLacksIsWrittenAsItsPatch() throws {
  try inRepository(["a.txt": "one\n"]) { folder in
    try write(["b.txt": "two\n"], in: folder)
    try commit("Two", in: folder)
    let clone = "\(folder)/../clone"
    try git(["clone", "--quiet", "--depth=1", "file://\(folder)", clone], in: folder)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    let patches = "\(folder)/../patches"
    try writePatches(of: [tip], in: clone, into: patches, words: [])
    let patch = try String(
      contentsOfFile: "\(patches)/0001-\(tip.prefix(12)).patch", encoding: .utf8)
    #expect(patch.contains("\n+one\n"), "\(patch)")
    #expect(patch.contains("\n+two\n"), "\(patch)")
  }
}

/// By a graft of the clone's a commit has another parent, which no look at the range has seen: the copy holds none of that
/// parent's files, one of a path left out of a review least of all.
@Test func noParentThatAGraftOfTheCloneGivesACommitIsGiven() throws {
  try copied([["b.txt": "b\n"]]) { clone in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    let a = try gitAnswer(["rev-parse", "HEAD~1"], in: clone)
    try git(["checkout", "--quiet", "-b", "side", a], in: clone)
    try write(["secrets/key": "SECRET-OF-ANOTHER\n"], in: clone)
    try commit("Of another", in: clone)
    let side = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try write([".git/info/grafts": "\(tip) \(a) \(side)\n"], in: clone)
  } _: { _, _, copy, _, form in
    #expect(form == .history)
    let given = try everythingGiven(copy: copy, folders: [copy])
    #expect(given.contains("b.txt"))
    #expect(!given.contains("SECRET-OF-ANOTHER"))
  }
}

/// A secret's path that A alone holds sends the range to its last tree too, as its history would give A's whole tree.
@Test func aSecretsPathInAAloneIsNotGiven() throws {
  try copied([["secrets/key": ""]], ofA: ["secrets/key": "SECRET-OF-A\n"]) {
    _, range, copy, beside, form in
    #expect(
      form
        == .lastTree(
          why:
            "the tree of \(range.excluded[0].prefix(12)) holds secrets/key, a path left out of a review"
        ))
    let given = try everythingGiven(copy: copy, folders: [copy, beside])
    #expect(!given.contains("SECRET-OF-A"))
  }
}

/// Whichever its form, the copy holds each file as committed: no program that the clone's config names is run on it,
/// as git-crypt's would give a secret in plain text, and no attribute leaves a file out.
@Test(arguments: [false, true]) func theCopyHoldsFilesAsCommitted(lastTree: Bool) throws {
  let first =
    [
      ".gitattributes": "*.enc filter=fake diff=fake\nquiet.txt export-ignore\n",
      "a.enc": "CIPHER-1\n", "quiet.txt": "QUIET\n",
    ].merging(lastTree ? ["secrets/key": "k\n"] : [:]) { $1 }
  try copied([first, ["a.enc": "CIPHER-2\n"]]) { clone in
    for (key, value) in [
      "filter.fake.smudge": "sed s/CIPHER/PLAIN/", "filter.fake.required": "true",
      "diff.fake.textconv": "sed s/CIPHER/PLAIN/",
    ] { try git(["config", key, value], in: clone) }
  } _: { _, _, copy, beside, form in
    #expect((form != .history) == lastTree)
    let written = try String(contentsOfFile: "\(copy)/a.enc", encoding: .utf8)
    #expect(written == "CIPHER-2\n")
    #expect(FileManager.default.fileExists(atPath: "\(copy)/quiet.txt"))
    let given = try everythingGiven(copy: copy, folders: [copy, beside])
    #expect(!given.contains("PLAIN-"))
    #expect(given.contains("+CIPHER-2") == lastTree)
  }
}

/// A range with a merge, or one that begins after several commits, is no line of commits, so it is given as its last
/// tree, with a difference from each commit it begins after.
@Test func aRangeThatIsNoLineIsGivenAsItsLastTree() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    try git(["switch", "--quiet", "--create", "side", commits[0]], in: clone)
    try write(["side.txt": "side\n"], in: clone)
    try commit("side", in: clone)
    let side = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["switch", "--quiet", "main"], in: clone)
    try git(["merge", "--quiet", "--no-ff", "--message", "merge", "side"], in: clone)
    let merge = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["update-ref", "refs/remotes/origin/main", merge], in: clone)
    func form(_ name: String) throws -> (ReviewRange?, RangeCopyForm?, [String]) {
      guard
        case .range(let range) = try rangeToReview(
          in: clone, by: "fake", commitsAtMost: rangeCommitsBound
        ).found
      else {
        return (nil, nil, [])
      }
      let beside = "\(clone)/../\(name)-range"
      let form = try copyOfARange(
        range, of: clone, into: "\(clone)/../\(name)", beside: beside)
      return (range, form, try FileManager.default.contentsOfDirectory(atPath: beside).sorted())
    }
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let (_, ofAMerge, _) = try form("merged")
    #expect(ofAMerge == .lastTree(why: "its commit \(merge.prefix(12)) has 2 parents"))
    try noted("fake m range \(commits[0])..\(commits[1]) 0", on: commits[1], in: clone)
    try noted("fake m range \(commits[0])..\(side) 0", on: side, in: clone)
    let (range, ofSeveral, beside) = try form("several")
    #expect(range?.excluded == [commits[1], side].sorted())
    #expect(
      ofSeveral
        == .lastTree(
          why: "the range begins after 2 commits, so it is no line of commits on from one"))
    #expect(
      beside
        == ["commits"] + [commits[1], side].sorted().map { "whole-from-\($0.prefix(12)).diff" })
  }
}

/// Where more commits wait than one review is given, the range ends at the last commit of the branch's own line they
/// lead to, and the rest are the next range's; a merge that brings more than that alone is still taken.
@Test func aRangeIsCutAtTheMostCommitsOfAReview() throws {
  try cloneWithCommits(["two", "three", "four"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let range = try theRange(foundIn: clone, commitsAtMost: 2)
    #expect(range.tip == commits[2])
    #expect(range.commits == [commits[1], commits[2]])
    #expect(
      try rangeToReview(in: clone, by: "fake", commitsAtMost: 2).said == [
        "3 commits wait, so the range ends at \(commits[2].prefix(12)), 2 of them, and the rest are the next range"
      ])
    try git(["switch", "--quiet", "--create", "side", commits[0]], in: clone)
    try git(["merge", "--quiet", "--no-ff", "--message", "merge", commits[3]], in: clone)
    let merge = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["update-ref", "refs/remotes/origin/main", merge], in: clone)
    let merged = try theRange(foundIn: clone, commitsAtMost: 2)
    #expect(merged.tip == merge)
    #expect(merged.commits.count == 4)
  }
}

/// Where more commits wait than one review takes, no commit is waited for: the range is due from its first commit's time on,
/// and only the rest, once it is what one review takes, waits its day. A failure on its tip has it wait a day all the same.
@Test func aFullRangeIsDueAtOnceAndOnlyTheRestWaitsADay() throws {
  try cloneWithCommits(["two", "three", "four"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    func range() throws -> ReviewRange { try theRange(foundIn: clone, commitsAtMost: 2) }
    let full = try range()
    #expect(full.tip == commits[2])
    #expect(try full.due == timeCommitted(commits[1], in: clone))
    #expect(
      try full.behind == CommitsBehind(commits: 3, since: timeCommitted(commits[1], in: clone)))
    let failedAt = "2100-12-22T07:00:00+0800"
    try noted(
      "fake m range \(commits[0])..\(commits[2]) failed at \(failedAt): it broke", on: commits[2],
      in: clone)
    #expect(try range().due == rangeLineTime(failedAt)?.addingTimeInterval(rangeWait))
    try noted("fake m range \(commits[0])..\(commits[2]) 0", on: commits[2], in: clone)
    let rest = try range()
    #expect(rest.commits == [commits[3]])
    #expect(try rest.due == timeCommitted(commits[3], in: clone) + rangeWait)
  }
}

/// `count` messages, each the name of a file.
private func numbered(_ count: Int) -> [String] { (1...count).map { "c\($0)" } }

/// Fifteen commits that came to the bound are reviewed in ranges of seven, seven, and the rest with what came after, each due
/// at once as a full one is; once the ranges have passed the last of them, a range is as long as ever.
@Test func aRangeThatCameToItsBoundIsReviewedInHalves() throws {
  try cloneWithCommits(numbered(40)) { clone, commits in
    func setTheBranch(to commit: Int) throws {
      try git(["update-ref", "refs/remotes/origin/main", commits[commit]], in: clone)
    }
    try setTheBranch(to: 15)
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    #expect(try theRange(foundIn: clone, commitsAtMost: 15).tip == commits[15])
    try noted(
      atTheBound(commits[0], commits[15], at: "2100-12-22T07:00:00+0800"), on: commits[15],
      in: clone)
    let half = try theRange(foundIn: clone, commitsAtMost: 15)
    #expect(half.tip == commits[7])
    #expect(half.commits.count == 7)
    #expect(try half.due == timeCommitted(commits[1], in: clone))
    #expect(
      try rangeToReview(in: clone, by: "fake", commitsAtMost: 15).said.first
        == "a range of 15 commits up to \(commits[15].prefix(12)) came to its bound of 90 minutes with fake, so until "
        + "that commit is reviewed each range holds 7 at the most, whoever reviews it")
    // a reviewer whose own number is less is given that
    #expect(try theRange(foundIn: clone, commitsAtMost: 3).tip == commits[3])
    try noted("fake m range \(commits[0])..\(commits[7]) 0", on: commits[7], in: clone)
    try setTheBranch(to: 40)
    #expect(try theRange(foundIn: clone, commitsAtMost: 15).tip == commits[14])
    try noted("fake m range \(commits[7])..\(commits[14]) 0", on: commits[14], in: clone)
    #expect(try theRange(foundIn: clone, commitsAtMost: 15).tip == commits[21])
    try noted("fake m range \(commits[14])..\(commits[21]) 0", on: commits[21], in: clone)
    #expect(try theRange(foundIn: clone, commitsAtMost: 15).tip == commits[36])
  }
}

/// A half that comes to its bound too is halved in its turn, until its own last commit is passed; then the first half's number
/// holds again.
@Test func aHalfThatComesToItsBoundIsHalved() throws {
  try cloneWithCommits(numbered(20)) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted(atTheBound(commits[0], commits[15], at: days.first), on: commits[15], in: clone)
    try noted(atTheBound(commits[0], commits[7], at: days.second), on: commits[7], in: clone)
    var tips: [String] = []
    for _ in 1...5 {
      let range = try theRange(foundIn: clone, commitsAtMost: 15)
      tips.append(range.tip)
      try noted("fake m range \(range.words) 0", on: range.tip, in: clone)
    }
    #expect(tips == [3, 6, 9, 16, 20].map { commits[$0] })
  }
}

/// One commit that merges twenty cannot be parted from them: the range is the same again and waits its day, as a failed one
/// does, and after the second time the ranges begin after it. Its commits are not said to be reviewed.
@Test func aRangeThatCannotBeSmallerIsTriedTwiceAndThenPassedOver() throws {
  try cloneWithCommits(numbered(20)) { clone, commits in
    try git(["switch", "--quiet", "--create", "trunk", commits[0]], in: clone)
    try git(["merge", "--quiet", "--no-ff", "--message", "merge", commits[20]], in: clone)
    let merge = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["update-ref", "refs/remotes/origin/main", merge], in: clone)
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let whole = try theRange(foundIn: clone)
    #expect(whole.commits.count == 21)
    try noted(atTheBound(commits[0], merge, at: days.first), on: merge, in: clone)
    let again = try theRange(foundIn: clone)
    #expect(again.named == whole.named)
    #expect(again.due == rangeLineTime(days.first)?.addingTimeInterval(rangeWait))
    // a commit on top is no part of it
    try write(["next.txt": "next\n"], in: clone)
    try commit("next", in: clone)
    let next = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["update-ref", "refs/remotes/origin/main", next], in: clone)
    #expect(try theRange(foundIn: clone).named == whole.named)

    try noted(atTheBound(commits[0], merge, at: days.second), on: merge, in: clone)
    let after = try theRange(foundIn: clone)
    #expect(after.excluded == [merge])
    #expect(after.commits == [next])
    try git(["update-ref", "refs/remotes/origin/main", merge], in: clone)
    let (found, said) = try rangeToReview(in: clone, by: "fake", commitsAtMost: rangeCommitsBound)
    #expect(found == .passedOver(tip: merge))
    #expect(
      said == [
        "the range \(commits[0])..\(merge) came to its bound 2 times, so the ranges begin after it, and it is reviewed "
          + "by nobody: the finding failed-range-\(merge.prefix(12))-fake names its commits"
      ])
  }
}

/// A line whose commits the branch does not reach any more, or the clone does not hold, makes no range smaller and passes
/// nothing over.
@Test func aRangeAtItsBoundOfABranchThatWasRewrittenCountsForNothing() throws {
  try cloneWithCommits(numbered(6)) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let gone = "1234567890abcdef1234567890abcdef12345678"
    for time in [days.first, days.second] {
      try noted(atTheBound(commits[0], commits[6], at: time), on: commits[6], in: clone)
      try noted(atTheBound(commits[0], gone, at: time), on: commits[0], in: clone)
    }
    try git(["switch", "--quiet", "--create", "rewritten", commits[4]], in: clone)
    try write(["other.txt": "other\n"], in: clone)
    try commit("other", in: clone)
    let other = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["update-ref", "refs/remotes/origin/main", other], in: clone)
    let range = try theRange(foundIn: clone)
    #expect(range.excluded == [commits[0]])
    #expect(range.commits.count == 5)
    #expect(range.tip == other)
  }
}

/// How an older OneGate noted the same end is a failure like any other: the same range, a day later, as often as it fails.
@Test func anOlderLineOfAStoppedReviewerIsAPlainFailure() throws {
  try cloneWithCommits(["two", "three"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    for time in [days.first, days.second] {
      try noted(
        "fake m range \(commits[0])..\(commits[2]) failed at \(time): the reviewer ended with "
          + "\(End.pastItsBound(of: 5400))", on: commits[2], in: clone)
    }
    let range = try theRange(foundIn: clone)
    #expect(range.commits.count == 2)
    #expect(range.due == rangeLineTime(days.second)?.addingTimeInterval(rangeWait))
  }
}

/// A review's folder is deleted though the reviewer took away the rights to read a folder in it.
@Test func aReviewsFolderWithNoRightsIsDeleted() throws {
  try inFolder { folder in
    let review = "\(folder)/review"
    try write(["found/1/deep/a.txt": "a\n"], in: review)
    try run(["chmod", "000", "\(review)/found/1"], output: .ofThisProcess, errors: .ofThisProcess)
    try removeFolderWithRightsTaken(review)
    #expect(!FileManager.default.fileExists(atPath: review))
  }
}

private let onLinux = ReviewSandboxLayout(of: "app", in: "/a/run", on: .linux)
private let onMacOS = ReviewSandboxLayout(of: "app", in: "/a/run", on: .macOS)

/// A reviewer who is told of a program that refuses the repository runs no test of it. One with both descriptions is
/// `one-gate`'s, whose refusal says what to do with the old one.
@Test(arguments: [
  ([:], "one-gate"), (["one-gate.json": "{}"], "one-gate"), (["onegate.json": "{}"], "onegate"),
  (["one-gate.json": "{}", "onegate.json": "{}"], "one-gate"),
])
func thePromptOfARangeNamesTheProgramThatRunsTheTipsTests(
  descriptions: [String: String], program: String
) throws {
  try inRepository(["a": "1"].merging(descriptions) { $1 }) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    // what the checkout holds is not what is reviewed
    try write(["one-gate.json": "{}"], in: folder)
    let prompt = try rangePrompt(
      own: "Review.", repository: "app", in: folder, layout: onLinux, on: .linux,
      range: ReviewRange(
        branch: "refs/remotes/origin/main", tip: tip, excluded: [a], commits: [tip], due: Date(),
        failedOnTip: [:], behind: CommitsBehind(commits: 1, since: Date(timeIntervalSince1970: 0))),
      stands: .onTheDefaultBranch(followsTheBound: .theSameRange), form: .history, notReviewed: [],
      closed: nil, bound: rangeReviewBound,
      isBegunBefore: false)
    #expect(
      prompt.contains(
        " A repository with a \(program).json runs its tests by `\(program) test --step <part>/<step> --filter <text>`, and "
          + "`\(program) test <part>` runs every check and step of a part, which may take longer than you have; "
          + "`\(program) test --all` does not run here, as it needs docker."), "\(prompt)")
  }
}

/// A reviewer that writes its points at the end loses them at the bound, and cannot know the bound but by its prompt; and it
/// raises again what it is not told of.
@Test(arguments: [true, false])
func thePromptOfARangeSaysHowLongItHasAndWhatIsKept(isBegunBefore: Bool) throws {
  try inRepository(["a": "1"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let prompt = try rangePrompt(
      own: "Review.", repository: "app", in: folder, layout: onLinux, on: .linux,
      range: ReviewRange(
        branch: "refs/remotes/origin/main", tip: tip, excluded: [a], commits: [tip], due: Date(),
        failedOnTip: [:], behind: CommitsBehind(commits: 1, since: Date(timeIntervalSince1970: 0))),
      stands: .onTheDefaultBranch(followsTheBound: .theSameRange), form: .history, notReviewed: [],
      closed: nil, bound: 90 * 60, isBegunBefore: isBegunBefore)
    #expect(
      prompt.contains(
        " You have 90 minutes, and are ended then: write each point's file as soon as you have checked that point, and not "
          + "at the end. What stands in /review/found by then is kept, and all else is lost. "),
      "\(prompt)")
    #expect(prompt.contains("/review/range/raised.txt") == isBegunBefore, "\(prompt)")
  }
}

/// A proof that holds a key is left out, and 0 points beside anything in found/ are a failed review (`foundAnswer`), so the
/// reviewer is told how to write a proof that needs a key, and to leave nothing where it found nothing.
@Test func thePromptOfARangeSaysWhatIsLeftOutAndWhatFails() throws {
  try inRepository(["a": "1"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let prompt = try rangePrompt(
      own: "Review.", repository: "app", in: folder, layout: onLinux, on: .linux,
      range: ReviewRange(
        branch: "refs/remotes/origin/main", tip: tip, excluded: [a], commits: [tip], due: Date(),
        failedOnTip: [:], behind: CommitsBehind(commits: 1, since: Date(timeIntervalSince1970: 0))),
      stands: .onTheDefaultBranch(followsTheBound: .theSameRange), form: .history, notReviewed: [],
      closed: nil, bound: rangeReviewBound,
      isBegunBefore: false)
    #expect(
      prompt.contains(
        " It is pushed as it is, so a made-up key in it (an API key, a token, a private key) is put together from two "
          + "pieces as the proof runs, and a proof that holds a whole one is left out. "),
      "\(prompt)")
    #expect(
      prompt.contains(
        " Nothing found is a normal answer, which leaves nothing in /review/found: 0 points beside anything there, as the "
          + "folder of a point that did not hold, is a failed review. "), "\(prompt)")
  }
}

/// A reviewer can keep to the bounds of what is read of found/ only where it is told of them (`foundAnswer`).
@Test func thePromptOfARangeSaysTheBoundsOfWhatIsRead() throws {
  try inRepository(["a": "1"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let prompt = try howToReviewInACopy(
      of: tip, in: folder, layout: onLinux, on: .linux, closed: nil, bound: rangeReviewBound)
    for told in [
      " more than \(pointsOfFoundBound) points, by the numbers of the files <n>.md and the folders <n>/, fail the review. ",
      " A point is lost whose file is more than \(proofsBound) bytes, or with which the files of all points, in the order of "
        + "their numbers, are more than \(textsOfPointsBound). ",
      " A point's folder is left out whole where its files are more than \(proofsBound) bytes, or where with it the proofs of "
        + "all points are more than \(namesOfProofsBound) files and folders, or their paths more than \(pathsOfProofsBound) "
        + "bytes. ",
    ] { #expect(prompt.contains(told), "\(prompt)") }
  }
}

/// On macOS nothing is mounted, so a prompt that named a folder of Linux's sandbox would send the reviewer to one that is not
/// there: each is named where it is, in every form of a range.
@Test(arguments: [
  RangeCopyForm.history, .lastTree(why: "the range holds a merge"),
])
func thePromptOfARangeNamesTheFoldersWhereItsSystemHasThem(form: RangeCopyForm) throws {
  try inRepository(["a": "1"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    func prompt(_ layout: ReviewSandboxLayout, _ system: GateSystem) throws -> String {
      try rangePrompt(
        own: "Review.", repository: "app", in: folder, layout: layout, on: system,
        range: ReviewRange(
          branch: "refs/remotes/origin/work", tip: tip, excluded: [a], commits: [tip], due: Date(),
          failedOnTip: [:],
          behind: CommitsBehind(commits: 1, since: Date(timeIntervalSince1970: 0))),
        stands: .onBranches(["work"]), form: form, notReviewed: [], closed: nil,
        bound: rangeReviewBound, isBegunBefore: true)
    }
    for (layout, system) in [(onLinux, GateSystem.linux), (onMacOS, .macOS)] {
      let text = try prompt(layout, system)
      var named = [
        "Your working folder, \(layout.repository), is ", " \(layout.range)/raised.txt holds ",
        " \(layout.range)/\(taskOfTheRange) is the task ", " \(layout.found)/<n>.md, ",
        " in the folder \(layout.found)/<n>/ as regular files",
      ]
      if form != .history { named.append(" \(layout.range) holds whole-from-<A>.diff, ") }
      for words in named { #expect(text.contains(words), "\(words) is not in \(text)") }
    }
    let text = try prompt(onMacOS, .macOS)
    #expect(!text.contains("/review/"), "\(text)")
  }
}

/// What a reviewer may run is its system's: a whole gate needs docker on Linux alone, and a reviewer on macOS that was told so
/// would leave it out.
@Test func thePromptSaysWhatRunsInTheSandboxOfItsSystem() throws {
  try inRepository(["a": "1"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let linux = try howToReviewInACopy(
      of: tip, in: folder, layout: onLinux, on: .linux, closed: nil, bound: rangeReviewBound)
    #expect(
      linux.contains(
        "; `one-gate test --all` does not run here, as it needs docker. You are in a sandbox with the internet and without "
          + "docker, keys and the services of this machine: a test that fails for want of those is no fault of what you "
          + "review.\n"), "\(linux)")
    let macOS = try howToReviewInACopy(
      of: tip, in: folder, layout: onMacOS, on: .macOS, closed: nil, bound: rangeReviewBound)
    #expect(
      macOS.contains(
        "; `one-gate test --all` runs the whole gate, which may take longer still. You are in a sandbox of macOS with the "
          + "internet, Swift, Xcode and the simulators, and without Docker, keys and the other files of this machine: a "
          + "test that fails for want of those is no fault of what you review.\n"), "\(macOS)")
    #expect(!macOS.contains("needs docker"), "\(macOS)")
    #expect(!macOS.contains("/review/"), "\(macOS)")
  }
}

/// A full disk leaves a ref's file empty. Told as one that names no branch, its reader would run git remote set-head, which
/// stops at the same ref; what the refusal says instead is run here as it stands.
@Test(arguments: ["HEAD", "main"])
func aRefOfOriginsDefaultBranchThatGitCannotReadIsToldWithWhatMendsIt(emptied: String) throws {
  try cloneWithCommits(["two"]) { clone, commits in
    let tip = try #require(commits.last)
    let ref = "refs/remotes/origin/\(emptied)"
    let known = try defaultBranch(of: clone)
    #expect(known == ("refs/remotes/origin/main", tip))
    try write([".git/\(ref)": ""], in: clone)
    let refused = #expect(throws: Refused.self) { try defaultBranch(of: clone) }
    let said = refused?.description ?? ""
    let link = emptied == "HEAD" ? "" : ", to which refs/remotes/origin/HEAD links"
    #expect(
      said.hasPrefix(
        "origin's default branch in \(clone) is not known, as git cannot read \(ref)\(link): "),
      "\(said)")
    let begins = "\nits file holds only what origin has too, so delete it and fetch it again: "
    let mend = try #require(said.components(separatedBy: begins).dropFirst().first, "\(said)")
    try run(["sh", "-c", mend], output: .ofThisProcess, errors: .ofThisProcess)
    let mended = try defaultBranch(of: clone)
    #expect(mended == known)
  }
}

@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user")
)
func aHeadOfOriginsThatMayNotBeReadIsNotTakenForNone() throws {
  try cloneWithCommits(["two"]) { clone, _ in
    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: "\(clone)/.git/refs/remotes/origin/HEAD")
    let refused = #expect(throws: Refused.self) { try defaultBranch(of: clone) }
    let said = refused?.description ?? ""
    #expect(said.contains("git cannot read refs/remotes/origin/HEAD: "), "\(said)")
    #expect(said.contains("Permission denied"), "\(said)")
    #expect(!said.contains("names none"), "\(said)")
  }
}

/// `git remote set-head` mends the one that is not there.
@Test func aHeadOfOriginsThatIsNotThereIsToldWithTheCommandThatSetsIt() throws {
  try cloneWithCommits(["two"]) { clone, _ in
    try git(["remote", "set-head", "origin", "--delete"], in: clone)
    let refused = #expect(throws: Refused.self) { try defaultBranch(of: clone) }
    #expect(
      refused?.description
        == "\(clone) does not know origin's default branch, as refs/remotes/origin/HEAD names none: set it with git remote "
        + "set-head origin --auto, then run the command again")
  }
}

/// A line names no system, and is then of each, or the one whose files were reviewed: both are read back as they were noted,
/// and no one of them is a plan's.
@Test(
  arguments: [(nil, "range"), (.linux, "range-linux"), (.macOS, "range-macos")]
    as [(GateSystem?, String)])
func aRangesLineNamesTheSystemOfItsReview(system: GateSystem?, word: String) throws {
  let ends: [(RangeReviewEnd, RangeLineEnd, String)] = [
    (.points(4), .points(4), "4"),
    (
      .failed(at: days.first, why: "it broke"), .failed(at: days.first, why: "it broke"),
      "failed at \(days.first): it broke"
    ),
    (
      .atTheBound(at: days.first, minutes: 90), .atTheBound(at: days.first, minutes: 90),
      "failed at \(days.first): OneGate ended the review at its bound of 90 minutes, before the range was read whole"
    ),
  ]
  for (end, read, words) in ends {
    let noted = try #require(
      rangeNoteLine(reviewer, excluded: [a, c], tip: b, end: end, for: system))
    #expect(noted == "fake a-model \(word) \(a),\(c)..\(b) \(words)")
    let line = try #require(RangeLine(noted), "\(noted)")
    #expect(line.system == system)
    #expect(line.end == read)
    #expect(line.range == NamedRange(excluded: [a, c], tip: b))
    #expect(!isOfAPlan(noted), "\(noted)")
    #expect(!isAFinishedPlanReview(noted), "\(noted)")
    #expect(
      GateSystem.allCases.filter(line.applies(to:)) == system.map { [$0] } ?? GateSystem.allCases,
      "\(noted)")
  }
  for none in ["range-macOS", "range-windows", "range-", "range-linux-part-1-of-2"] {
    #expect(RangeLine("fake m \(none) \(a)..\(b) 0") == nil, "\(none)")
  }
}

/// What was noted before a repository's ranges were divided counts for both of its systems, and what one of them reviewed
/// since is still to be reviewed by the other.
@Test func whatOneSystemReviewedIsStillTheOthersToReview() throws {
  try cloneWithCommits(["two", "three", "four"]) { clone, commits in
    func excluded(_ system: GateSystem) throws -> [String] {
      try WhereRangesBegin(in: clone, for: system).excluded
    }
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted("fake m range \(commits[0])..\(commits[1]) 0", on: commits[1], in: clone)
    #expect(try excluded(.linux) == [commits[1]])
    #expect(try excluded(.macOS) == [commits[1]])
    try noted("fake m range-linux \(commits[1])..\(commits[3]) 0", on: commits[3], in: clone)
    #expect(try excluded(.linux) == [commits[3]])
    #expect(try excluded(.macOS) == [commits[1]])
    try noted("fake m range-macos \(commits[1])..\(commits[2]) 0", on: commits[2], in: clone)
    #expect(try excluded(.linux) == [commits[3]])
    #expect(try excluded(.macOS) == [commits[2]])
  }
}

/// A failure, and an end at the bound, neither delay the other system's range nor make it smaller.
@Test(arguments: GateSystem.allCases)
func whatOneSystemFailedAtDelaysAndHalvesItsOwnRangesAlone(system: GateSystem) throws {
  let own = "range-\(system.reviewName)"
  try cloneWithCommits(numbered(6)) { clone, commits in
    let fake = Reviewer(
      name: "fake", model: "m", atOnce: 1, rangeCommits: 6, madeBy: .command(["true"]))
    func range(for system: GateSystem) throws -> ReviewRange {
      let found = try rangeToReview(in: clone, by: fake, for: system).found
      guard case .range(let range) = found else { throw Refused("no range, but \(found)") }
      return range
    }
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let untried = try range(for: system.other)
    try noted(
      "fake m \(own) \(commits[0])..\(commits[6]) failed at 2100-12-22T07:00:00+0800: it broke",
      on: commits[6], in: clone)
    let failed = try #require(rangeLineTime("2100-12-22T07:00:00+0800"))
    #expect(try range(for: system).due == failed + rangeWait)
    #expect(try range(for: system.other) == untried)
    try noted(
      atTheBound(commits[0], commits[6], at: "2100-12-23T07:00:00+0800").replacing(
        " range ", with: " \(own) ", maxReplacements: 1), on: commits[6], in: clone)
    #expect(try range(for: system).tip == commits[3])
    #expect(try range(for: system.other) == untried)
  }
}

/// Origin has the end of a review where its very line stands, or that of another finished one of the range on the same system.
@Test func anEndOfOneSystemEndsNoReviewOfTheOther() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    let range = "\(commits[0])..\(commits[1])"
    let ofLinux = "other m range-linux \(range) 1"
    try noted(ofLinux, on: commits[1], in: clone)
    func ends(_ line: String) throws -> String? {
      try lineThatEnds(line, on: commits[1], in: clone)
    }
    #expect(try ends("fake m range-linux \(range) 3") == ofLinux)
    #expect(try ends("fake m range \(range) 3") == ofLinux)
    #expect(try ends("fake m range-macos \(range) 3") == nil)
    let ofMacOS = "other m range-macos \(range) 2"
    try noted(ofMacOS, on: commits[1], in: clone)
    #expect(try ends("fake m range-macos \(range) 3") == ofMacOS)
    #expect(try ends("fake m range-linux \(range) 3") == ofLinux)
  }
}

/// The prompt of a review on `system` of the range of one commit, as the files of the range are divided.
private func prompt(
  on system: GateSystem, filesToReview: [String]? = nil, whyNotDivided: String? = nil
) throws -> String {
  try inRepository(["a": "1"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    return try rangePrompt(
      own: "Review.", repository: "app", in: folder, layout: onLinux, on: system,
      range: ReviewRange(
        branch: "refs/remotes/origin/main", tip: tip, excluded: [a], commits: [tip], due: Date(),
        failedOnTip: [:], behind: CommitsBehind(commits: 1, since: Date(timeIntervalSince1970: 0))),
      stands: .onTheDefaultBranch(followsTheBound: .theSameRange), form: .history, notReviewed: [],
      closed: nil, bound: rangeReviewBound, isBegunBefore: false, filesToReview: filesToReview,
      whyNotDivided: whyNotDivided)
  }
}

/// A reviewer sees the whole tree, so what it is to judge, and what of the other system's is a point all the same, its
/// prompt says.
@Test func thePromptOfADividedRangeNamesTheFilesOfItsSystem() throws {
  let list = "/review/range/files-to-review.txt"
  let whole = try prompt(on: .linux)
  #expect(!whole.contains("files-to-review.txt"), "\(whole)")
  #expect(!whole.contains("could not be divided"), "\(whole)")
  let ofMacOS = try prompt(on: .macOS, filesToReview: ["ios/a", "ios/b"])
  for told in [
    "This one, on macOS, judges macOS's files: the 2 files that \(list) names",
    "is judged by the review on Linux",
    "Raise a point about a file of Linux's only where a fault in it breaks a file that files-to-review.txt names",
  ] { #expect(ofMacOS.contains(told), "\(told)\n\(ofMacOS)") }
  let ofLinux = try prompt(on: .linux, filesToReview: ["server/a"])
  #expect(ofLinux.contains("judges Linux's files: the 1 file that \(list) names"), "\(ofLinux)")
  #expect(ofLinux.contains("is judged by the review on macOS"), "\(ofLinux)")
}

/// A reviewer on Linux that has macOS's files too, as nothing told them apart, says so of a point about one.
@Test func thePromptOfARangeThatWasNotDividedSaysWhy() throws {
  let told = try prompt(
    on: .linux, whyNotDivided: "one-gate.json of 0123 does not read: no \"parts\"")
  #expect(
    told.contains(
      " The range could not be divided among the systems of the repository's gate, as one-gate.json of 0123 does not read: no "
        + "\"parts\": all of it is yours to review, on Linux, "), "\(told)")
}
