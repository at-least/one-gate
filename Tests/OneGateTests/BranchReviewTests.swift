import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

@Test func aRangesWordsAreReadBack() {
  let (a, b, c) = (hash("a"), hash("b"), hash("c"))
  let range = NamedRange(excluded: [a, b], tip: c)
  #expect(NamedRange(words: range.words) == range)
  for words in ["", "\(a)", "\(a)..", "\(a)..\(b) 0", "..\(b)", "x..\(b)"] {
    #expect(NamedRange(words: words) == nil, "\(words)")
  }
}

private func hash(_ digit: Character) -> String { String(repeating: digit, count: 40) }

/// A clone with the branch `side` of origin, one commit on the first of main, and what `work` is told of it.
private func withASide(_ work: (_ clone: String, _ base: String, _ tip: String) throws -> Void)
  throws
{
  try cloneWithCommits(["two"]) { clone, commits in
    try git(["switch", "--quiet", "--create", "side", commits[0]], in: clone)
    try write(["side.txt": "side\n"], in: clone)
    try commit("side", in: clone)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["push", "--quiet", "origin", "side", "side:also"], in: clone)
    try git(["switch", "--quiet", "main"], in: clone)
    try work(clone, commits[0], tip)
  }
}

/// The range of a branch is to be made as it was named while origin's branches are as they were then, and a finished line of
/// the same range by whomever ends that, though not a failed one or one of another range.
@Test func aBranchIsToBeMadeUntilAReviewerFinishedThatVeryRange() throws {
  try withASide { clone, base, tip in
    let named = try rangeOfTheBranch("side", in: clone)
    #expect(named == NamedRange(excluded: [base], tip: tip))
    func isToBeMade() throws -> Bool {
      guard case .toBeMade(let range, let branches) = try branchNamed(named, in: clone, for: .linux)
      else {
        return false
      }
      #expect(range.commits == [tip])
      #expect(branches == ["also", "side"])
      return true
    }
    #expect(try isToBeMade())
    try noted("fake m range \(named.words) failed at \(timestamp()): it broke", on: tip, in: clone)
    try noted("fake m range \(hash("a"))..\(tip) 0", on: tip, in: clone)
    #expect(try isToBeMade())
    let line = "other m range \(named.words) 3"
    try noted(line, on: tip, in: clone)
    #expect(try branchNamed(named, in: clone, for: .linux) == .reviewed(line: line))
  }
}

/// Two branches that each merged the other's commits have two newest commits in common: the review is held to either.
@Test func aBranchWithTwoNewestCommitsInCommonIsReviewedFromEither() throws {
  try withASide { clone, _, side in
    let main = try gitAnswer(["rev-parse", "main"], in: clone)
    for (branch, other) in [("side", main), ("main", side)] {
      try git(["switch", "--quiet", branch], in: clone)
      try git(["merge", "--quiet", "--no-ff", "--message", "merge", other], in: clone)
    }
    try git(["push", "--quiet", "origin", "main", "side"], in: clone)
    let tip = try gitAnswer(["rev-parse", "side"], in: clone)
    let range = try rangeOfTheBranch("side", in: clone)
    #expect([main, side].contains(range.excluded[0]))
    for base in [main, side] {
      guard
        case .toBeMade = try branchNamed(
          NamedRange(excluded: [base], tip: tip), in: clone, for: .linux)
      else { throw Refused("the range from \(base) is not to be made") }
    }
  }
}

/// A branch that changes files of both systems is two reviews of one range: the line of the one leaves the other to be made,
/// and a line that names no system, as of a branch that was reviewed before there were two, ends both.
@Test func aBranchIsToBeMadeForEachSystemByItself() throws {
  try withASide { clone, base, tip in
    let named = NamedRange(excluded: [base], tip: tip)
    func reviewed(for system: GateSystem) throws -> String? {
      guard case .reviewed(let line) = try branchNamed(named, in: clone, for: system) else {
        return nil
      }
      return line
    }
    let ofLinux = "fake m range-linux \(named.words) 0"
    try noted(ofLinux, on: tip, in: clone)
    #expect(try reviewed(for: .linux) == ofLinux)
    #expect(try reviewed(for: .macOS) == nil)
    let ofMacOS = "fake m range-macos \(named.words) 1"
    try noted(ofMacOS, on: tip, in: clone)
    #expect(try reviewed(for: .macOS) == ofMacOS)
  }
  try withASide { clone, base, tip in
    let named = NamedRange(excluded: [base], tip: tip)
    let line = "fake m range \(named.words) 0"
    try noted(line, on: tip, in: clone)
    for system in GateSystem.allCases {
      #expect(try branchNamed(named, in: clone, for: system) == .reviewed(line: line))
    }
  }
}
