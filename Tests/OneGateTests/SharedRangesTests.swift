import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

// Where the ranges of a repository begin by the notes of several reviewers, each in a ref of its own: no commit that nobody
// read is hidden by a line of one of them.

/// What a clone gives `reviewer` to review: the commits before its range and those of it.
private func begins(_ clone: String, by reviewer: String = "fake") throws -> (
  after: [String], commits: [String]
) {
  let range = try theRange(foundIn: clone, by: reviewer)
  return (range.excluded, range.commits)
}

/// Origin's default branch as the clone knows it, set to `commit`.
private func setTheBranch(to commit: String, in clone: String) throws {
  try git(["update-ref", "refs/remotes/origin/main", commit], in: clone)
}

/// A reviewer that started later says nothing of the commits before its start, which the first has not reviewed: they are read
/// by whichever has the range, and its start counts for nothing by itself.
@Test func theStartOfALaterReviewerHidesNoCommit() throws {
  try cloneWithCommits(["two", "three", "four", "five"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted("fake m range \(commits[0])..\(commits[1]) 0", on: commits[1], in: clone)
    try noted("other m start \(commits[3])", on: commits[3], in: clone)
    for reviewer in ["fake", "other", "third"] {
      let (after, waiting) = try begins(clone, by: reviewer)
      #expect(after == [commits[1]], "\(reviewer)")
      #expect(waiting == Array(commits[2...]), "\(reviewer)")
    }
    // nor does the range that it reviewed from there on
    try noted("other m range \(commits[3])..\(commits[4]) 0", on: commits[4], in: clone)
    let (found, said) = try rangeToReview(in: clone, by: "other", commitsAtMost: 50)
    guard case .range(let range) = found else { throw Refused("no range but \(found)") }
    #expect(range.excluded == [commits[1]])
    #expect(range.commits == Array(commits[2...]))
    #expect(
      said == [
        "the range \(commits[3])..\(commits[4]) is finished and does not count, as commits before it stand that nobody "
          + "finished: they are in the next range"
      ])
  }
}

/// The range of another behind a gap counts once a range closes the gap, whoever reviewed that, and what it holds is then read
/// no more.
@Test func aRangeBehindAGapCountsOnceTheGapIsClosed() throws {
  try cloneWithCommits(["two", "three", "four", "five", "six"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted("fake m range \(commits[0])..\(commits[1]) 0", on: commits[1], in: clone)
    try noted("other m range \(commits[3])..\(commits[4]) 0", on: commits[4], in: clone)
    #expect(try begins(clone).after == [commits[1]])
    // a range that ends within what the other read: from its end on the other's counts
    try noted("third m range \(commits[1])..\(commits[3]) 0", on: commits[3], in: clone)
    let (after, waiting) = try begins(clone)
    #expect(after == [commits[4]])
    #expect(waiting == [commits[5]])
  }
}

/// A gap that a failed range stands in, or one whose quota was spent, is not closed by it.
@Test func aFailedRangeClosesNoGap() throws {
  try cloneWithCommits(["two", "three", "four"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted("other m range \(commits[2])..\(commits[3]) 0", on: commits[3], in: clone)
    let gap = "range \(commits[0])..\(commits[2]) failed at \(days.first):"
    try noted("fake m \(gap) it broke", on: commits[2], in: clone)
    try noted("other m \(gap) other's quota is spent", on: commits[2], in: clone)
    try noted(atTheBound(commits[0], commits[2], at: days.first), on: commits[2], in: clone)
    // each has the half of the one that came to its bound
    for reviewer in ["fake", "other"] {
      #expect(try begins(clone, by: reviewer).after == [commits[0]], "\(reviewer)")
      #expect(try begins(clone, by: reviewer).commits == [commits[1]], "\(reviewer)")
    }
  }
}

/// Of a merge each side counts by itself: what one reviewer read of one side says nothing of the other, and the next range
/// begins after both once each was read, and after the merge once a range that begins after both was.
@Test func eachSideOfAMergeCountsByItself() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    try git(["switch", "--quiet", "--create", "side", commits[0]], in: clone)
    try write(["side.txt": "side\n"], in: clone)
    try commit("side", in: clone)
    let side = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["switch", "--quiet", "main"], in: clone)
    try git(["merge", "--quiet", "--no-ff", "--message", "merge", "side"], in: clone)
    let merge = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try setTheBranch(to: merge, in: clone)
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted("other m start \(side)", on: side, in: clone)
    #expect(try begins(clone).after == [commits[0]])
    #expect(try Set(begins(clone).commits) == [commits[1], side, merge])
    // which begins after a commit that nobody read
    try noted("other m range \(commits[1]),\(side)..\(merge) 0", on: merge, in: clone)
    #expect(try begins(clone).after == [commits[0]])

    try noted("fake m range \(commits[0])..\(commits[1]) 0", on: commits[1], in: clone)
    #expect(try begins(clone).after == [commits[1]])
    #expect(try Set(begins(clone).commits) == [side, merge])

    try noted("fake m range \(commits[0])..\(side) 0", on: side, in: clone)
    #expect(
      try rangeToReview(in: clone, by: "fake", commitsAtMost: 50).found == .reviewed(tip: merge))
  }
}

/// One reviewer alone has the ranges it had when each read everything: each begins after the last it finished.
@Test func theRangesOfOneReviewerAloneFollowEachOther() throws {
  try cloneWithCommits(["two", "three", "four", "five"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    var had: [[String]] = []
    for _ in 1...2 {
      let range = try theRange(foundIn: clone, commitsAtMost: 2)
      had.append(range.excluded + range.commits)
      try noted("fake m range \(range.words) 0", on: range.tip, in: clone)
    }
    #expect(had == [Array(commits[0...2]), Array(commits[2...4])])
    #expect(
      try rangeToReview(in: clone, by: "fake", commitsAtMost: 2).found == .reviewed(tip: commits[4])
    )
  }
}

/// The old program noted ranges and no start: the first of them stands for one, as it did, and the start of a reviewer that
/// began later hides nothing that came after them.
@Test func theStartOfALaterReviewerHidesNothingAfterOldLinesWithNoStart() throws {
  try cloneWithCommits(["two", "three", "four", "five", "six"]) { clone, commits in
    let gone = "1234567890abcdef1234567890abcdef12345678"
    try noted("fake m range \(gone)..\(commits[1]) 0", on: commits[1], in: clone)
    try noted("fake m range \(commits[1])..\(commits[2]) 0", on: commits[2], in: clone)
    #expect(try begins(clone).after == [commits[2]])
    try noted("other m start \(commits[4])", on: commits[4], in: clone)
    #expect(try begins(clone).after == [commits[2]])
    #expect(try begins(clone, by: "other").commits == Array(commits[3...]))
  }
}

/// Which commits reach which is told of more than a machine's word has bits, on both sides of a merge, and of no commit that the
/// branch does not reach or the clone lacks.
@Test func oneLookAtTheHistoryTellsWhichCommitsReachWhich() throws {
  try cloneWithCommits((1...70).map { "c\($0)" }) { clone, commits in
    try git(["switch", "--quiet", "--create", "side", commits[2]], in: clone)
    try write(["side.txt": "side\n"], in: clone)
    try commit("side", in: clone)
    let side = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["switch", "--quiet", "--create", "not-merged"], in: clone)
    try write(["other.txt": "other\n"], in: clone)
    try commit("not merged", in: clone)
    let notMerged = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["switch", "--quiet", "main"], in: clone)
    try git(["merge", "--quiet", "--no-ff", "--message", "merge", "side"], in: clone)
    let merge = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    let gone = "1234567890abcdef1234567890abcdef12345678"
    let ancestry = try Ancestry(
      of: commits + [String(side.prefix(12)), side, notMerged, merge, gone], reachedBy: merge,
      called: "main", in: clone)
    let wrong = commits.indices.flatMap { one in
      commits.indices.filter {
        ancestry.reaches(commits[one], commits[$0]) != (one >= $0)
      }.map { "\(one) \($0)" }
    }
    #expect(wrong == [])
    #expect(commits.allSatisfy { ancestry.reaches(merge, $0) })
    #expect(commits.map { ancestry.reaches(side, $0) } == commits.indices.map { $0 <= 2 })
    #expect(!commits.contains { ancestry.reaches($0, side) })
    #expect(ancestry.commitOnTheBranch(String(side.prefix(12))) == side)
    #expect(ancestry.commit(notMerged) == notMerged)
    #expect(ancestry.commitOnTheBranch(notMerged) == nil)
    #expect(!ancestry.reaches(notMerged, side))
    #expect(ancestry.commit(gone) == nil)
  }
}

/// A commit that the branch does not reach, as of a branch that never landed as it was, has the look at the history go no
/// further back than the oldest that it reaches: with none of those nothing is looked at.
@Test func aCommitThatTheBranchDoesNotReachIsLookedForNoFurther() throws {
  try cloneWithCommits((1...30).map { "c\($0)" }) { clone, commits in
    try git(["switch", "--quiet", "--create", "side", commits[26]], in: clone)
    try write(["side.txt": "side\n"], in: clone)
    try commit("side", in: clone)
    let side = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    func ancestry(of names: [String]) throws -> Ancestry {
      try Ancestry(of: names, reachedBy: commits[30], called: "main", in: clone)
    }
    let both = try ancestry(of: [commits[28], side])
    #expect(both.looked == 3)
    #expect(both.commitOnTheBranch(commits[28]) == commits[28])
    #expect(both.commit(side) == side)
    #expect(both.commitOnTheBranch(side) == nil)
    let alone = try ancestry(of: [side])
    #expect(alone.looked == 0)
    #expect(alone.commit(side) == side)
  }
}

/// A commit that a machine committed by a clock that runs ahead is later than its descendants by its date, and git's walk
/// from the two, which stops by dates, takes it for one that the branch does not reach. No date decides that.
@Test func aStartThatIsDatedAfterItsDescendantsCounts() throws {
  try inRepository(["README.md": "a\n"]) { clone in
    func committed(_ name: String, at date: String) throws -> String {
      try write(["\(name).txt": "\(name)\n"], in: clone)
      try git(["add", "--all"], in: clone)
      try git(
        ["commit", "--quiet", "--message", name], in: clone,
        given: ["GIT_COMMITTER_DATE": date])
      return try gitAnswer(["rev-parse", "HEAD"], in: clone)
    }
    let start = try committed("start", at: "2030-01-01T00:00:00 +0000")
    let after = try (1...10).map {
      try committed("c\($0)", at: "2026-01-\(10 + $0)T00:00:00 +0000")
    }
    try originOfTheClone(clone)
    try noted("fake m start \(start)", on: start, in: clone)
    let range = try theRange(foundIn: clone)
    #expect(range.excluded == [start])
    #expect(range.commits == after)
  }
}

/// An old range of a side branch that was merged after the first start says nothing of the commits before it, whatever reviewer
/// starts after the merge: that one's start reaches the range's end, and the first does not.
@Test func theStartOfALaterReviewerHidesNothingOfASideBranch() throws {
  try cloneWithCommits(["start"]) { clone, commits in
    var side: [String] = []
    try git(["switch", "--quiet", "--create", "side", commits[0]], in: clone)
    for name in ["u", "x", "y"] {
      try write(["\(name).txt": "\(name)\n"], in: clone)
      try commit(name, in: clone)
      side.append(try gitAnswer(["rev-parse", "HEAD"], in: clone))
    }
    try git(["switch", "--quiet", "main"], in: clone)
    try git(["merge", "--quiet", "--no-ff", "--message", "merge", "side"], in: clone)
    let merge = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try setTheBranch(to: merge, in: clone)
    try noted("fake m start \(commits[1])", on: commits[1], in: clone)
    try noted("fake m range \(side[1])..\(side[2]) 0", on: side[2], in: clone)
    #expect(try begins(clone).after == [commits[1]])
    #expect(try Set(begins(clone).commits) == Set(side + [merge]))
    try noted("other m start \(merge)", on: merge, in: clone)
    for reviewer in ["fake", "other"] {
      #expect(try begins(clone, by: reviewer).after == [commits[1]])
      #expect(try Set(begins(clone, by: reviewer).commits) == Set(side + [merge]))
    }
  }
}

/// A range that begins after a commit which the clone lacks, or which the branch does not reach any more, says nothing of what
/// stands before it: a start that counts is gone back to.
@Test func aRangeThatBeginsAfterACommitTheBranchLacksDoesNotCount() throws {
  try cloneWithCommits(["two", "three", "four"]) { clone, commits in
    let gone = "1234567890abcdef1234567890abcdef12345678"
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted("other m range \(gone)..\(commits[2]) 0", on: commits[2], in: clone)
    #expect(try begins(clone).after == [commits[0]])
    #expect(try begins(clone).commits.count == 3)
  }
}

/// A line counts in its reviewer's own ref alone, and in one whose reviewer no machine names any more as in any other.
@Test func aLineIsReadOfEveryRefOfNotesAndOfItsReviewersAlone() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    try noted("long-gone m start \(commits[0])", on: commits[0], in: clone)
    try git(
      [
        "notes", "--ref", "\(reviewNotesFetched)long-gone", "append", "--message",
        "fake m range \(commits[0])..\(commits[1]) 0", commits[1],
      ], in: clone)
    #expect(try linesNoted(in: clone) == ["long-gone m start \(commits[0])"])
    #expect(try begins(clone).after == [commits[0]])
    #expect(try begins(clone).commits == [commits[1]])
  }
}

/// After one reviewer's failure on a tip the range is due at once for each that has none there, and for that one a day after its
/// line; once each has failed, a day after the first of the two.
@Test func aRangeThatOneReviewerFailedIsDueForAnotherAtOnce() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let untried = try theRange(foundIn: clone).due
    let range = "range \(commits[0])..\(commits[1]) failed at"
    try noted("fake m \(range) \(days.first): it broke", on: commits[1], in: clone)
    let first = try #require(rangeLineTime(days.first))
    #expect(try theRange(foundIn: clone).due == first + rangeWait)
    #expect(try theRange(foundIn: clone, by: "other").due == min(first, untried))
    try noted("other m \(range) \(days.second): it broke", on: commits[1], in: clone)
    let second = try #require(rangeLineTime(days.second))
    #expect(try theRange(foundIn: clone).due == first + rangeWait)
    #expect(try theRange(foundIn: clone, by: "other").due == second + rangeWait)
    #expect(
      try theRange(foundIn: clone, by: "third").failedOnTip == ["fake": first, "other": second])
  }
}

/// An end at the bound halves the ranges of every reviewer, whoever came to it. Two such ends of one range of many commits, of
/// two reviewers or of one on two machines, halve them no further and pass nothing over, as smaller ones are left; an end of
/// the half halves it for each again.
@Test func endsAtTheBoundOfARangeThatCanBeCutPassNothingOver() throws {
  try cloneWithCommits((1...8).map { "c\($0)" }) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted(atTheBound(commits[0], commits[8], at: days.first), on: commits[8], in: clone)
    func eachEndsAt(_ tip: String, _ comment: Comment) throws {
      for reviewer in ["fake", "other", "third"] {
        guard try theRange(foundIn: clone, by: reviewer).tip == tip else {
          throw Refused("\(comment): the range of \(reviewer) does not end at \(tip)")
        }
      }
    }
    try eachEndsAt(commits[4], "once with fake")
    let named = NamedRange(excluded: [commits[0]], tip: commits[8])
    #expect(
      try WhereRangesBegin(in: clone, for: .linux).whatFollowsTheBound(of: named) == .smallerRanges)
    try noted(atTheBound(commits[0], commits[8], at: days.second), on: commits[8], in: clone)
    try eachEndsAt(commits[4], "twice with fake")
    try noted(
      atTheBound(commits[0], commits[8], by: "other", at: days.second), on: commits[8], in: clone)
    try eachEndsAt(commits[4], "with other too")
    #expect(try WhereRangesBegin(in: clone, for: .linux).passedOver == [])
    try noted(
      atTheBound(commits[0], commits[4], by: "other", at: days.second), on: commits[4], in: clone)
    try eachEndsAt(commits[2], "the half with other")
    #expect(try WhereRangesBegin(in: clone, for: .linux).passedOver == [])
  }
}

/// Two ends at the bound of a range that cannot be cut smaller, one commit or a merge with all that it brought, pass it over,
/// also where a commit came on top meanwhile.
@Test(arguments: [false, true])
func endsAtTheBoundOfARangeThatCannotBeCutPassItOver(isAMerge: Bool) throws {
  try cloneWithCommits(["two"]) { clone, commits in
    let begin = commits[isAMerge ? 0 : 1]
    if isAMerge {
      try git(["switch", "--quiet", "--create", "side", begin], in: clone)
      for name in ["x", "y"] {
        try write(["\(name).txt": "x\n"], in: clone)
        try commit(name, in: clone)
      }
      try git(["switch", "--quiet", "--detach", begin], in: clone)
      try git(["merge", "--quiet", "--no-ff", "--message", "merge", "side"], in: clone)
    } else {
      try write(["x.txt": "x\n"], in: clone)
      try commit("x", in: clone)
    }
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try setTheBranch(to: tip, in: clone)
    try noted("fake m start \(begin)", on: begin, in: clone)
    let named = NamedRange(excluded: [begin], tip: tip)
    #expect(
      try WhereRangesBegin(in: clone, for: .linux).whatFollowsTheBound(of: named) == .theSameRange)
    try noted(atTheBound(begin, tip, at: days.first), on: tip, in: clone)
    #expect(try theRange(foundIn: clone).named == named)
    guard case .toBeMade = try rangeNamed(named, in: clone, by: "fake", for: .linux) else {
      throw Refused("the range that cannot be cut is not to be made once more")
    }
    #expect(try WhereRangesBegin(in: clone, for: .linux).whatFollowsTheBound(of: named) == .nobody)
    try noted(atTheBound(begin, tip, by: "other", at: days.second), on: tip, in: clone)
    let (found, said) = try rangeToReview(in: clone, by: "third", commitsAtMost: 50)
    #expect(found == .passedOver(tip: tip))
    let short = tip.prefix(12)
    #expect(
      said.last?.hasSuffix(
        "the finding failed-range-\(short)-fake or failed-range-\(short)-other names its commits")
        == true, "\(said)")
    try write(["on-top.txt": "x\n"], in: clone)
    try commit("on top", in: clone)
    let last = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try setTheBranch(to: last, in: clone)
    #expect(try theRange(foundIn: clone).named == NamedRange(excluded: [tip], tip: last))
  }
}

/// A range that is named again after a reviewer came to the bound with it is to be made no longer, by none, as a smaller one is
/// due in its place. A review of it that is made already is written.
@Test func aNamedRangeThatIsToBeHalvedIsToBeMadeNoLonger() throws {
  try cloneWithCommits(["two", "three", "four"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted(atTheBound(commits[0], commits[3], at: days.first), on: commits[3], in: clone)
    func named(_ last: Int, by reviewer: String) throws -> RangeNamed {
      try rangeNamed(
        NamedRange(excluded: [commits[0]], tip: commits[last]), in: clone, by: reviewer, for: .linux
      )
    }
    for (last, reviewer) in [(2, "fake"), (3, "fake"), (3, "other")] {
      guard case .noLonger(let why) = try named(last, by: reviewer) else {
        throw Refused("the range of \(last) commits is to be made as it is by \(reviewer)")
      }
      #expect(why.hasPrefix("it holds \(last) commits, and a range of 3 commits up to "), "\(why)")
      #expect(why.contains(" minutes with fake, "), "\(why)")
      #expect(why.hasSuffix("each range holds 1 at the most, whoever reviews it"), "\(why)")
      let range = NamedRange(excluded: [commits[0]], tip: commits[last])
      #expect(
        try whyNoLongerWritten(
          range, in: clone, by: reviewer, since: Set(linesNoted(in: clone)), for: .linux) == nil)
    }
    for reviewer in ["fake", "other"] {
      guard case .toBeMade = try named(1, by: reviewer) else {
        throw Refused("the range of one commit is not to be made by \(reviewer)")
      }
    }
  }
}

/// A range that is named is to be made while the ranges begin where it does by every reviewer's lines and nobody has reviewed
/// its last commit, and nothing of it is written once another noted it, whichever reviewer that was.
@Test func aNamedRangeIsToBeMadeWhileNoReviewerHasReviewedIt() throws {
  try cloneWithCommits(["two", "three"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let named = NamedRange(excluded: [commits[0]], tip: commits[1])
    let before = Set(try linesNoted(in: clone))
    guard case .toBeMade = try rangeNamed(named, in: clone, by: "other", for: .linux) else {
      throw Refused("the range is not to be made")
    }
    #expect(
      try whyNoLongerWritten(named, in: clone, by: "other", since: before, for: .linux) == nil)
    let failed = "fake m range \(named.words) failed at \(days.first): it broke"
    try noted(failed, on: commits[1], in: clone)
    #expect(
      try whyNoLongerWritten(named, in: clone, by: "other", since: before, for: .linux)
        == "another machine noted it meanwhile: \(failed)")
    // begun after that failure it is another try
    #expect(
      try whyNoLongerWritten(
        named, in: clone, by: "other", since: Set(linesNoted(in: clone)), for: .linux)
        == nil
    )
    try noted("fake m range \(named.words) 0", on: commits[1], in: clone)
    guard case .noLonger(let why) = try rangeNamed(named, in: clone, by: "other", for: .linux)
    else {
      throw Refused("the range is to be made")
    }
    #expect(
      why.hasPrefix(
        "its last commit, \(commits[1].prefix(12)), is reviewed: fake reviewed it, in the range \(named.words) of its "
          + "notes, with 0 points, noted at "), "\(why)")
  }
}

/// A shorter range of the same commits that ended while a review was made, as that of a branch that landed, leaves the rest
/// waiting: the review is written, and its line counts. Its last commit once reviewed, or what stands before it no more
/// counted, nothing of it is.
@Test func aReviewIsWrittenThoughTheRangesBeginLaterMeanwhile() throws {
  try cloneWithCommits(["two", "three", "four"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let named = NamedRange(excluded: [commits[0]], tip: commits[2])
    let before = Set(try linesNoted(in: clone))
    try noted("other m range \(commits[0])..\(commits[1]) 0", on: commits[1], in: clone)
    #expect(try whyNoLongerWritten(named, in: clone, by: "fake", since: before, for: .linux) == nil)
    // as one that is not begun yet it is another by now
    #expect(
      try rangeNamed(named, in: clone, by: "fake", for: .linux)
        == .noLonger(why: "the ranges begin after \(commits[1].prefix(12)) now"))
    let behindAGap = NamedRange(excluded: [commits[2]], tip: commits[3])
    #expect(
      try whyNoLongerWritten(behindAGap, in: clone, by: "fake", since: before, for: .linux)
        == "the ranges begin after \(commits[1].prefix(12)) now")
    try noted("fake m range \(named.words) 0", on: commits[2], in: clone)
    #expect(try theRange(foundIn: clone).excluded == [commits[2]])
    let why = try #require(
      try whyNoLongerWritten(named, in: clone, by: "other", since: before, for: .linux))
    #expect(
      why.hasPrefix(
        "its last commit, \(commits[2].prefix(12)), is reviewed: fake reviewed it, in the range \(named.words) of its "
          + "notes, with 0 points, noted at "), "\(why)")
  }
}

/// Where an old program's ranges alone count, two of them on two sides of a merge that nobody read, a branch's review notes a
/// start on the end of each: what counts, and what stands for the first of all, is what it was, and it is noted once.
@Test func theStartsNotedBeforeABranchsLineChangeNothingOfOldRanges() throws {
  try cloneWithCommits(["two", "three"]) { clone, commits in
    try git(["switch", "--quiet", "--create", "side", commits[0]], in: clone)
    try write(["side.txt": "side\n"], in: clone)
    try commit("side", in: clone)
    let side = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["switch", "--quiet", "main"], in: clone)
    try git(["merge", "--quiet", "--no-ff", "--message", "merge", "side"], in: clone)
    try git(["push", "--quiet", "origin", "main"], in: clone)
    let gone = "1234567890abcdef1234567890abcdef12345678"
    let ref = "refs/notes/commit-review/fake"
    for (line, commit) in [
      ("fake m range \(gone)..\(commits[1]) 0", commits[1]),
      ("fake m range \(commits[1])..\(commits[2]) 0", commits[2]),
      ("fake m range \(gone)..\(side) 0", side),
    ] {
      try git(["notes", "--ref", ref, "append", "--message", line, commit], in: clone)
    }
    try git(["push", "--quiet", "origin", ref], in: clone)
    func begins() throws -> WhereRangesBegin {
      try fetchReviewNotes(repository: clone, bound: .seconds(60)) { _ in }
      return try WhereRangesBegin(in: clone, for: .linux)
    }
    let before = try begins()
    try #require(Set(before.excluded) == [commits[2], side])
    let reviewer = Reviewer(
      name: "fake", model: "m", program: "/bin/true", words: ["{prompt}"], copied: [], marks: [],
      environment: [:], planPrompt: "/dev/null", rangePrompt: "/dev/null",
      quotaSpent: "QUOTA SPENT", tell: ["true"], atOnce: 1)
    for _ in 1...2 {
      try noteAStartWhereNoneStands(in: clone, among: [reviewer], again: "this") { _ in }
      let after = try begins()
      #expect(Set(after.counted.starts) == [commits[2], side])
      #expect(after.lines.count == 5)
      #expect(after.excluded == before.excluded)
      #expect(Set(after.counted.first) == Set(before.counted.first))
      #expect(Set(after.counted.all) == Set(before.counted.all))
    }
  }
}

/// Of a range that was read in parts the one that made each of them is named, with the points of all of them, and not one that
/// made a part of it alone, whose line stands first.
@Test(
  arguments: [
    (["other m range-part-1-of-2 RANGE 1", "other m range-part-2-of-2 RANGE 4"], "5 points"),
    // a part that was read twice counts once
    (
      [
        "other m range-part-2-of-2 RANGE 0", "other m range-part-1-of-2 RANGE 1",
        "other m range-part-1-of-2 RANGE 1",
      ], "1 point"
    ),
    (["other m range RANGE 2"], "2 points"),
  ])
func theOneThatFinishedARangeIsNamedWithThePointsOfAllItsParts(lines: [String], points: String)
  throws
{
  try cloneWithCommits(["two"]) { clone, commits in
    let range = "\(commits[0])..\(commits[1])"
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    for line in ["fake m range-part-1-of-2 RANGE 3"] + lines {
      try noted(line.replacing("RANGE", with: range), on: commits[1], in: clone)
    }
    let said = try #require(try WhereRangesBegin(in: clone, for: .linux).reviewThatRead(commits[1]))
    #expect(
      said.hasPrefix(
        "other reviewed it, in the range \(range) of its notes, with \(points), noted at "),
      "\(said)")
  }
}

/// The time told of a line is that of the line itself, and not of an earlier one that it is a part of, whatever signs of a
/// pattern stand in it.
@Test(
  arguments: [
    ("fake m range a..b 10", "fake m range a..b 1"),
    ("fake m range a..b failed: [x] (y|z)* 1+1? {2} ^$ \\d", "[x] (y|z)* 1+1? {2} ^$ \\d"),
  ])
func theTimeOfALineIsNotThatOfALongerOne(longer: String, line: String) throws {
  try cloneWithCommits([]) { clone, commits in
    let line = line.hasPrefix("fake ") ? line : "fake \(line)"
    for (day, noted) in [("21", longer), ("23", line)] {
      try git(
        ["notes", "--ref", "\(reviewNotesFetched)fake", "append", "--message", noted, commits[0]],
        in: clone, given: ["GIT_COMMITTER_DATE": "2026-12-\(day)T12:00:00Z"])
    }
    func time(_ day: Int) -> String {
      let noon = Date(timeIntervalSince1970: 1_797_854_400 + Double(day - 21) * 86400)
      return ", noted at \(reviewTimeFormat().string(from: noon))"
    }
    #expect(try notedAt(line, in: clone) == time(23))
    #expect(try notedAt(longer, in: clone) == time(21))
    #expect(try notedAt("\(line)0 more", in: clone) == "")
  }
}
