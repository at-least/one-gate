import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What `foundAnswer` gave: its answer, or its refusal's words.
private enum Read: Equatable {
  case answer(FoundAnswer)
  case refused(String)

  func get() throws -> FoundAnswer {
    guard case .answer(let answer) = self else {
      throw Refused("an answer was wanted, and found/ was refused: \(self)")
    }
    return answer
  }
}

/// A found/ of points written as `files`, with a link to a file of the machine among the proofs: what is read of it.
private func read(
  _ files: [String: String], raised count: Int?, more: (String) throws -> Void = { _ in }
) throws -> Read {
  try inFolder { folder in
    let found = "\(folder)/found"
    try FileManager.default.createDirectory(atPath: found, withIntermediateDirectories: true)
    try write(files, in: found)
    try more(found)
    do {
      return .answer(
        try foundAnswer(
          in: found, takingProofsTo: "\(folder)/taken", raised: count, withoutValuesOf: [:]))
    } catch let refused as Refused {
      return .refused("\(refused)")
    }
  }
}

/// The points are the files 1.md to n.md with their regular proofs; a link, a name of no point, and a folder of no point
/// are left out and named.
@Test func foundIsReadForItsPointsAndItsRegularProofs() throws {
  let got = try read(
    [
      "1.md": "\n# One\n\nWhere: a.swift\n\n", "2.md": "# Two\nwhat\n", "2/proof.txt": "p\n",
      "2/sub/run.sh": "true\n", "notes.txt": "n\n", "3/x.txt": "x\n",
    ], raised: 2
  ) { found in
    try FileManager.default.createDirectory(atPath: "\(found)/1", withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: "\(found)/1/passwd", withDestinationPath: "/etc/passwd")
  }
  let answer = try got.get()
  #expect(
    answer.points == [
      FoundPoint(number: 1, title: "One", text: "Where: a.swift", proofs: []),
      FoundPoint(number: 2, title: "Two", text: "what", proofs: ["proof.txt", "sub/run.sh"]),
    ])
  #expect(
    answer.leftOut == [
      "found/3/, of no point",
      "found/notes.txt, which is no point's file <n>.md or folder <n>/",
      "found/1/passwd, which is no regular file, or a repository of its own",
    ])
}

/// What the system does not give of one point's proofs is left out by its name, and every point is kept with its other proofs,
/// whether the review finished or was cut short. A point's file that it does not give is left out of one that was cut short,
/// and is no point of a finished one, whose last line it contradicts.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is kept from it: run this test as another user"
  ))
func whatCannotBeReadOfOnePointLeavesTheOthers() throws {
  try inFolder { folder in
    let found = "\(folder)/found"
    try write(
      [
        "1.md": "# One\n", "1/a.sh": "a\n", "1/closed.sh": "c\n", "1/shut/b.sh": "b\n",
        "2.md": "# Two\n", "2/c.sh": "c\n", "3.md": "# Three\n", "3/d.sh": "d\n",
      ], in: found)
    func setRights(_ rights: Int, of paths: [String]) throws {
      for path in paths {
        try FileManager.default.setAttributes(
          [.posixPermissions: rights], ofItemAtPath: "\(found)/\(path)")
      }
    }
    func answer(raised count: Int?) throws -> FoundAnswer {
      try foundAnswer(
        in: found, takingProofsTo: "\(folder)/taken", raised: count, withoutValuesOf: [:])
    }
    let closed = ["1/closed.sh", "1/shut", "2"]
    try setRights(0, of: closed)
    // or the folder of the call could not be removed
    defer { try? setRights(0o700, of: closed + ["2.md"]) }
    let why = "which cannot be read: Permission denied"
    for count in [3, nil] {
      let given = try answer(raised: count)
      #expect(given.points.map(\.title) == ["One", "Two", "Three"])
      #expect(given.points.map(\.proofs) == [["a.sh"], [], ["d.sh"]])
      #expect(
        given.leftOut
          == ["found/2/, \(why)", "found/1/closed.sh, \(why)", "found/1/shut, \(why)"])
    }
    try setRights(0, of: ["2.md"])
    let cutShort = try answer(raised: nil)
    #expect(cutShort.points.map(\.title) == ["One", "Three"])
    #expect(cutShort.leftOut.contains("found/2.md, \(why)"), "\(cutShort.leftOut)")
    let refused = #expect(throws: Refused.self) { _ = try answer(raised: 3) }
    #expect(refused.map { "\($0)" } == "found/2.md, \(why)")
  }
}

/// An answer whose last line's count is not its point files, or a point with no title line, is refused with why; a
/// folder of proofs past the bound is left out whole.
@Test func aWrongCountOrTitleIsRefusedAndTooManyProofsAreLeftOut() throws {
  let files = ["1.md": "# One\n", "2.md": "# Two\n"]
  #expect(
    try read(files, raised: 3)
      == .refused("its last line says 3 points, and found/ holds the point files 1.md, 2.md"))
  #expect(
    try read([:], raised: 1)
      == .refused("its last line says 1 points, and found/ holds the point files of none"))
  // of which no list is made, as it would take all the memory there is
  #expect(
    try read(files, raised: .max)
      == .refused(
        "its last line says 9223372036854775807 points, and found/ holds the point files 1.md, 2.md"
      ))
  #expect(
    try read(["1.md": "One\n"], raised: 1)
      == .refused("found/1.md begins with no title line # <title>"))
  let long = "# One\n" + String(repeating: "x", count: proofsBound)
  #expect(
    try read(["1.md": long], raised: 1)
      == .refused("found/1.md is past the 1048576 bytes a point may hold"))
  let big = try read(
    ["1.md": "# One\n", "1/big": String(repeating: "x", count: proofsBound + 1)], raised: 1
  )
  .get()
  #expect(big.points.first?.proofs == [])
  #expect(big.leftOut == [pastTheBytes])
}

/// Lines that count each of them that is read and each place that is gone to, and can have nothing removed.
private struct CountedLines: BidirectionalCollection {
  final class Steps { var count = 0 }

  let lines: [String]
  let steps = Steps()

  var startIndex: Int { lines.startIndex }
  var endIndex: Int { lines.endIndex }

  subscript(place: Int) -> String {
    steps.count += 1
    return lines[place]
  }

  func index(after place: Int) -> Int {
    steps.count += 1
    return place + 1
  }

  func index(before place: Int) -> Int {
    steps.count += 1
    return place - 1
  }
}

/// The blank lines around a point's text are no part of it, and they are left out in one pass: each line is read once and
/// gone past once, but for those where the text begins and ends, which the 4 more steps are for. A second pass over the
/// blank lines would be past that.
@Test func theBlankLinesAroundAPointsTextAreLeftOutInOnePass() {
  let blank = Array(repeating: " \t", count: 1000)
  let text = ["  the text", "", "and more"]
  for (lines, left) in [(blank + text + blank, text), (blank, []), ([], [])] {
    let counted = CountedLines(lines: lines)
    let kept = withoutBlankLinesAround(counted)
    let steps = counted.steps.count
    #expect(Array(kept) == left)
    #expect(steps <= 2 * lines.count + 4, "\(steps) steps for \(lines.count) lines")
  }
}

private let pastTheBytes =
  "found/1/, which holds more than the 1048576 bytes that a point's proofs may, so none of it is taken"

/// Nothing of the folder is taken then, so nothing after that is copied or gone into, and what else is amiss in it is no
/// news. The next point has its proofs.
@Test func nothingIsLookedAtInAFolderOfProofsOnceItIsPastItsBound() throws {
  try inFolder { folder in
    let (found, taken) = ("\(folder)/found", "\(folder)/taken")
    try write(
      [
        "1.md": "# One\n", "1/a.sh": "a\n", "1/big": String(repeating: "x", count: proofsBound),
        "1/c.sh": "c\n", "1/deep/d.sh": "d\n", "2.md": "# Two\n", "2/e.sh": "e\n",
      ], in: found)
    for link in ["1/another", "1/last"] {
      try FileManager.default.createSymbolicLink(
        atPath: "\(found)/\(link)", withDestinationPath: "/etc/passwd")
    }
    let answer = try foundAnswer(
      in: found, takingProofsTo: taken, raised: 2, withoutValuesOf: [:])
    #expect(answer.points.map(\.proofs) == [[], ["e.sh"]])
    #expect(answer.leftOut == [pastTheBytes])
    for path in ["1/c.sh", "1/deep"] {
      #expect(!FileManager.default.fileExists(atPath: "\(taken)/\(path)"), "\(path)")
    }
  }
}

/// Each finding of the review names what is left out, so the first are named and the others counted.
@Test func ofWhatIsLeftOutTheFirstAreNamedAndTheOthersCounted() throws {
  let strays = (100..<250).map { "n\($0)" }
  let files = Dictionary(uniqueKeysWithValues: strays.map { ($0, "") })
  let answer = try read(files.merging(["1.md": "# One\n"]) { $1 }, raised: 1).get()
  #expect(answer.points.count == 1)
  #expect(
    answer.leftOut
      == strays.prefix(100).map { "found/\($0), which is no point's file <n>.md or folder <n>/" }
      + ["50 things more of found/, which are not named here"])
}

/// What a point lost is told whatever stands beside it: before the strays and the single proofs, which share the hundred.
@Test func whatAPointLostIsToldBeforeAHundredStrays() throws {
  let strays = (100..<200).map { "a\($0)" }
  var files = Dictionary(uniqueKeysWithValues: strays.map { ($0, "") })
  files["1.md"] = "# One\n"
  files["2.md"] = "no title\n"
  files["3.md"] = "# Three\n"
  files["3/big"] = String(repeating: "x", count: proofsBound + 1)
  files["4/run.sh"] = "true\n"
  let answer = try read(files, raised: nil) { found in
    try FileManager.default.createSymbolicLink(
      atPath: "\(found)/5.md", withDestinationPath: "/etc/passwd")
    try write(["1/.git": "a repository's\n"], in: found)
  }.get()
  #expect(answer.points.map(\.number) == [1, 3])
  #expect(
    answer.leftOut
      == [
        "found/2.md begins with no title line # <title>",
        pastTheBytes.replacing("found/1/", with: "found/3/"), "found/4/, of no point",
        "found/5.md, which is no regular file or folder",
      ] + strays.map { "found/\($0), which is no point's file <n>.md or folder <n>/" }
      + ["1 thing more of found/, which is not named here"])
}

/// No number of strays loses a point, of a finished review or of one that was cut short.
@Test(arguments: [1, nil])
func aPointBesideAnyNumberOfStraysIsKept(raised count: Int?) throws {
  let strays = (0..<1500).map { "stray\(10_000 + $0)" }
  let files = Dictionary(uniqueKeysWithValues: strays.map { ($0, "") })
  let answer = try read(
    files.merging(["1.md": "# One\n", "1/a.sh": "a\n"]) { $1 }, raised: count
  ).get()
  #expect(answer.points.map(\.proofs) == [["a.sh"]])
  #expect(answer.leftOut.count == 101)
  #expect(
    answer.leftOut.first == "found/stray10000, which is no point's file <n>.md or folder <n>/")
  #expect(answer.leftOut.last == "1400 things more of found/, which are not named here")
}

/// How many points are read has a bound, by the numbers that a file or a folder has: at it all are read, and past it nothing
/// is.
@Test func aFoundOfMorePointsThanTheBoundIsRefused() throws {
  let points = (1...pointsOfFoundBound).map { ("\($0).md", "# A point\n") }
  let files = Dictionary(uniqueKeysWithValues: points + [("1/a.sh", "a\n")])
  #expect(
    try read(files, raised: points.count).get().points.map(\.number)
      == Array(1...pointsOfFoundBound))
  for one in ["\(pointsOfFoundBound + 1).md", "\(pointsOfFoundBound + 1)/a.sh"] {
    #expect(
      try read(files.merging([one: "# One more\n"]) { $1 }, raised: nil)
        == .refused(
          "found/ names more than the 100 points that are read of one review, so nothing of it is read"
        ))
  }
}

/// The files of all points share a bound: what came before one that is past it stands, as does a later one that fits, and
/// each that is lost is named. A review that gave its number of points failed then, by the same words.
@Test func thePointsPastTheBoundOfAllTextsAreLostAndNamed() throws {
  let large = "# Large\n" + String(repeating: "x", count: textsOfPointsBound / 5)
  var files = Dictionary(uniqueKeysWithValues: (1...6).map { ("\($0).md", large) })
  files["7.md"] = "# Small\n"
  let lost = [5, 6].map {
    "found/\($0).md, with which the files of all points would be more than the 4194304 bytes that are read of them"
  }
  let cutShort = try read(files, raised: nil).get()
  #expect(cutShort.points.map(\.number) == [1, 2, 3, 4, 7])
  #expect(cutShort.leftOut == lost)
  #expect(try read(files, raised: 7) == .refused(lost.joined(separator: "; ")))
}

/// Makes `count` empty files of the proofs of `point` in `files`, in its `folder`.
private func addProofs(
  _ count: Int, to point: Int, in folder: String = "", of files: inout [String: String]
) {
  for number in 0..<count { files["\(point)/\(folder)p\(10_000 + number)"] = "" }
}

/// The files and folders of all proofs share a bound: a point's folder past what is left of it is left out whole and named,
/// whatever the review's end, and takes nothing from the next one.
@Test(arguments: [3, nil])
func theProofsPastTheBoundOfAllNamesAreLeftOutAndNamed(raised count: Int?) throws {
  var files = Dictionary(uniqueKeysWithValues: (1...3).map { ("\($0).md", "# A point\n") })
  addProofs(400, to: 1, of: &files)
  // with the folder itself one more than what is left
  addProofs(600, to: 2, in: "deep/", of: &files)
  // all that is left, as the folder before it took nothing
  addProofs(600, to: 3, of: &files)
  let answer = try read(files, raised: count).get()
  #expect(answer.points.map(\.proofs.count) == [400, 0, 600])
  #expect(
    answer.leftOut == [
      "found/2/, with which the proofs of all points would be more than the 1000 files and folders that are taken, so none of it "
        + "is taken"
    ])
}

/// The paths of those files and folders share a bound of their own, at which a folder is left out in the same way.
@Test(.makesPathsOfProofsPastTheirBound, arguments: [3, nil])
func theProofsPastTheBoundOfAllPathsAreLeftOutAndNamed(raised count: Int?) throws {
  var files = Dictionary(uniqueKeysWithValues: (1...3).map { ("\($0).md", "# A point\n") })
  // of 3 kB each, which come to 600 kB, and then to more than is left of a megabyte
  let deep = Array(repeating: String(repeating: "d", count: 200), count: 15).joined(separator: "/")
  addProofs(200, to: 1, in: "\(deep)/", of: &files)
  addProofs(200, to: 2, in: "\(deep)/", of: &files)
  // within what is left of the files only where the folder before it took none of them
  addProofs(700, to: 3, of: &files)
  let answer = try read(files, raised: count).get()
  #expect(answer.points.map(\.proofs.count) == [200, 0, 700])
  #expect(
    answer.leftOut == [
      "found/2/, with which the paths of all points' proofs would be more than the 1048576 bytes that are taken, so none of it is "
        + "taken"
    ])
}

/// Each finding repeats what is left out, so that is held to the bound of the paths by how many findings there are: the
/// others are counted.
@Test func whatTheFindingsRepeatOfWhatIsLeftOutIsWithinTheBoundOfThePaths() throws {
  let folder = String(repeating: "d", count: 200) + "/" + String(repeating: "e", count: 200)
  var files: [String: String] = [:]
  for number in 1...pointsOfFoundBound {
    files["\(number).md"] = "# A point\n"
    // a repository of its own is no proof
    files["\(number)/\(folder)/.git"] = ""
  }
  let answer = try read(files, raised: pointsOfFoundBound).get()
  #expect(answer.points.count == pointsOfFoundBound)
  let named = answer.leftOut.filter { $0.hasSuffix(", or a repository of its own") }
  #expect(!named.isEmpty)
  #expect(
    named.reduce(0) { $0 + $1.utf8.count } * (pointsOfFoundBound + 1) <= pathsOfProofsBound)
  #expect(
    answer.leftOut.last
      == "\(pointsOfFoundBound - named.count) things more of found/, which are not named here")
}

/// An answer that raised no point beside a file in found/ is refused with the file's name, as any other answer its files
/// contradict: what the reviewer wrote there would be read by nobody.
@Test(arguments: [
  (["notes.txt": "n\n"], "found/notes.txt, which is no point's file <n>.md or folder <n>/"),
  (["01.md": "# One\n"], "found/01.md, which is no point's file <n>.md or folder <n>/"),
  (["1/run.sh": "true\n"], "found/1/, of no point"),
])
func whatIsFoundBesideNoPointIsRefused(files: [String: String], named: String) throws {
  #expect(
    try read(files, raised: 0)
      == .refused("its last line says 0 points, and found/ holds \(named)"))
  #expect(try read([:], raised: 0) == .answer(FoundAnswer(points: [], leftOut: [])))
}

private let range = ReviewRange(
  branch: "refs/remotes/origin/main", tip: "3ed36bb0bf64470f4d70035c627361ee76b38ff2",
  excluded: ["244223365163da12f8783f36063c0f72a01228f6"],
  commits: ["3ed36bb0bf64470f4d70035c627361ee76b38ff2"], due: Date(timeIntervalSince1970: 0),
  failedOnTip: [:],
  behind: CommitsBehind(commits: 1, since: Date(timeIntervalSince1970: 0)))

/// A review on `system`, whichever this machine runs, as what is written of one names its system.
private func aReview(
  ofCommits commits: [String],
  stands: WhereARangeStands = .onTheDefaultBranch(followsTheBound: .theSameRange),
  on system: GateSystem = .linux
)
  -> RangeReviewed
{
  RangeReviewed(
    repository: "tool", range: range,
    reviewer: Reviewer(
      name: "fake", model: "a-model", program: "/x", words: ["{prompt}"], copied: [], marks: [],
      environment: [:],
      planPrompt: "/p", rangePrompt: "/r", quotaSpent: "q",
      tell: ["t", "{repository}", "{message}"], atOnce: 1),
    form: .history, commits: commits, machine: "a-machine",
    answer: "/home/u/.cache/one-gate/reviews/tool/3ed36bb0bf64-range-fake.txt",
    raised: "2026-12-22T07:00:00+0800",
    stands: stands, system: system)
}
private let reviewed = aReview(ofCommits: ["3ed36bb0bf64 Add a thing"])

/// A range's point is a finding the reader of findings reads, with the fields a session is shown, its proofs by
/// their paths in the findings' repository, what was left out, and how to close it.
@Test func aRangesPointIsAFindingWithItsProofsAndHowToCloseIt() throws {
  let point = FoundPoint(number: 1, title: "A fault", text: "Where: a.swift", proofs: ["run.sh"])
  let finding = try rangeFinding(
    "tool/range-3ed36bb0bf64-fake-1", of: point, .finished(points: 2), reviewed,
    leftOut: ["found/1/link, which is no regular file"])
  #expect(finding.id == "tool/range-3ed36bb0bf64-fake-1")
  #expect(finding.title == "A fault")
  #expect(finding.isOpen)
  #expect(finding["kind"] == "range")
  #expect(finding["point"] == "1 of 2")
  #expect(finding["reviewed"] == "\(range.excluded[0])..\(range.tip)")
  #expect(finding.file.contains("- `tool/range-3ed36bb0bf64-fake-1/run.sh`"))
  #expect(finding.file.contains("Left out of the answer: found/1/link, which is no regular file."))
  #expect(finding.file.contains(closingCommands(finding.id)))
}

/// The points of a review that came to its bound say that the range was not read whole, to a program and to a reader, and hold
/// the line that is to be noted. Their ids are none of a finished review's, and two tries keep theirs apart.
@Test func thePointsOfAReviewAtItsBoundSayThatItWasNotReadWhole() throws {
  let given = FoundAnswer(
    points: [
      FoundPoint(number: 1, title: "A fault", text: "Where: a.swift", proofs: ["run.sh"]),
      FoundPoint(number: 3, title: "Another", text: "Where: b.swift", proofs: []),
    ], leftOut: ["found/2.md begins with no title line # <title>"])
  let end = RangeReviewEnd.atTheBound(at: "2026-12-22T07:00:00+0800", minutes: 90)
  let first = try findingsOfARange(
    reviewed, end: end, why: "", given: given, isOnTheDefaultBranch: true, standing: [])
  let ids = [1, 2, 3, 4].map { "tool/bound-range-3ed36bb0bf64-fake-\($0)" }
  let failed = "tool/failed-range-3ed36bb0bf64-fake"
  #expect(first.map(\.id) == [ids[0], ids[1], failed])
  let line =
    "fake a-model range \(range.words) failed at 2026-12-22T07:00:00+0800: OneGate ended the review at its bound of 90 "
    + "minutes, before the range was read whole"
  for finding in first {
    #expect(finding["bound-minutes"] == "90")
    #expect(finding["note"] == line)
    #expect(finding.isOpen)
  }
  let point = first[1]
  #expect(point["kind"] == "range")
  #expect(point["point"] == "3")
  #expect(point.file.contains("\nPoint 3 of the review by fake (a-model) of the range "))
  #expect(
    point.file.contains(
      "\n**The review was ended at its bound of 90 minutes, so the range was not read whole: more points may be in it, and "
        + "the last file that the reviewer wrote may not have been finished.**\n"), "\(point.file)")
  #expect(first[0].file.contains("- `\(ids[0])/run.sh`"), "\(first[0].file)")
  #expect(
    point.file.contains("Left out of the answer: found/2.md begins with no title line # <title>."))
  #expect(
    first[2].file.contains("`\(ids[0])`, `\(ids[1])`. Left out of what it had"), "\(first[2])")
  for told in [
    "none that begins where it does is smaller: fake is given it once more, a day after 2026-12-22T07:00:00+0800",
    "It holds, newest first:\n\n- 3ed36bb0bf64 Add a thing\n",
  ] {
    #expect(first[2].file.contains(told), "\(first[2].file)")
  }
  let cut = try findingsOfARange(
    aReview(
      ofCommits: ["3ed36bb0bf64 Add a thing"],
      stands: .onTheDefaultBranch(followsTheBound: .smallerRanges)), end: end,
    why: "", given: given, isOnTheDefaultBranch: true, standing: [])
  #expect(cut[2].file.contains("each range holds 1 at the most, whoever reviews it"), "\(cut[2])")
  #expect(!cut[2].file.contains("given to nobody"), "\(cut[2].file)")

  let second = try findingsOfARange(
    aReview(
      ofCommits: ["3ed36bb0bf64 Add a thing"], stands: .onTheDefaultBranch(followsTheBound: .nobody)
    ), end: end, why: "",
    given: given, isOnTheDefaultBranch: true, standing: first)
  #expect(second.map(\.id) == [ids[2], ids[3], failed])
  #expect(second[2]["failures"] == "2")
  for told in [
    "this range was given to a reviewer 2 times and read whole neither time",
    "It is not given to one again: the ranges begin after 3ed36bb0bf64.",
    "The range is not reviewed, and no later review closes this finding.",
    "for whoever handles the finding to read:\n\n- 3ed36bb0bf64 Add a thing\n",
  ] {
    #expect(second[2].file.contains(told), "\(second[2].file)")
  }
}

/// A failed review is one finding of its range, which says why and when it is tried again, and is closed as reviewed
/// by the range that holds its tip.
@Test func aFailedRangeIsAFindingClosedAsReviewed() throws {
  let failed = try failedRangeFinding(
    reviewed, why: "the reviewer ended with exited(3)", failures: 2)
  #expect(failed.id == "tool/failed-range-3ed36bb0bf64-fake")
  #expect(failed["kind"] == "failed")
  #expect(failed["failures"] == "2")
  #expect(failed.file.contains("**Why:** the reviewer ended with exited(3)"))
  let closed = failed.closed(.reviewed(range: "a..b"), at: "2026-12-23T07:00:00+0800")
  #expect(closed["outcome"] == "reviewed a..b")
  #expect(!closed.isOpen)
}

/// Each finding of a range names the system its reviewer ran on, by which who handles it knows what was built.
@Test func aFindingOfARangeNamesItsSystem() throws {
  for (system, name) in [(GateSystem.linux, "linux"), (.macOS, "macos")] {
    var review = reviewed
    review.system = system
    let given = FoundAnswer(
      points: [FoundPoint(number: 1, title: "A fault", text: "Where: a.swift", proofs: [])],
      leftOut: [])
    let atTheBound = try findingsOfARange(
      review, end: .atTheBound(at: "2026-12-22T07:00:00+0800", minutes: 90), why: "", given: given,
      isOnTheDefaultBranch: true, standing: [])
    let finished = try findingsOfARange(
      review, end: .points(1), why: "", given: given, isOnTheDefaultBranch: true, standing: [])
    let failed = try failedRangeFinding(review, why: "the reviewer ended", failures: 1)
    #expect(atTheBound.count == 2)
    #expect(finished.count == 1)
    for finding in atTheBound + finished + [failed] {
      #expect(finding["system"] == name, "\(finding.file)")
    }
  }
}

/// A point's file that is a link is no point, so no file of the machine it names is read, and one that is no text is
/// refused.
@Test func aPointThatIsALinkOrNoTextIsRefused() throws {
  let linked = try read([:], raised: 1) { found in
    try write(["outside.md": "# Of the machine\n"], in: "\(found)/..")
    try FileManager.default.createSymbolicLink(
      atPath: "\(found)/1.md", withDestinationPath: "../outside.md")
  }
  #expect(
    linked == .refused("its last line says 1 points, and found/ holds the point files of none"))
  let noText = try read([:], raised: 1) { found in
    try Data([0x23, 0x20, 0xff, 0xfe]).write(to: URL(fileURLWithPath: "\(found)/1.md"))
  }
  #expect(noText == .refused("found/1.md is no UTF-8 text"))
}

/// A finished review writes its points and closes the open failures whose tip it holds, whoever failed, and those of no other
/// tip; a failed one counts on from the failure of the same tip; a spent quota writes nothing.
@Test func aRangesEndDecidesWhatIsWrittenAndClosed() throws {
  func failure(tip: String, by reviewer: String, failures: Int = 1, state: String = "open") throws
    -> Finding
  {
    try #require(
      Finding(
        id: "tool/failed-range-\(tip)-\(reviewer)",
        file:
          "---\nstate: \(state)\nkind: failed\nreviewer: \(reviewer)\nfailures: \(failures)\n---\n"
          + "# Failed\n\nIt did.\n"))
  }
  let standing = [
    try failure(tip: "3ed36bb0bf64", by: "fake", failures: 2),
    try failure(tip: "3ed36bb0bf64", by: "other"),
    try failure(tip: "111111111111", by: "fake"),
  ]
  let point = FoundPoint(number: 1, title: "A fault", text: "It is.", proofs: [])
  let finished = try findingsOfARange(
    reviewed, end: .points(1), why: "", given: FoundAnswer(points: [point], leftOut: []),
    isOnTheDefaultBranch: true, standing: standing)
  #expect(
    finished.map(\.id) == [
      "tool/range-3ed36bb0bf64-fake-1", "tool/failed-range-3ed36bb0bf64-fake",
      "tool/failed-range-3ed36bb0bf64-other",
    ])
  #expect(finished.map(\.isOpen) == [true, false, false])
  // of a branch that did not land yet, whose commits the daily ranges are still to read
  let ofABranch = try findingsOfARange(
    aReview(ofCommits: [], stands: .onBranches(["kites"])), end: .points(1), why: "",
    given: FoundAnswer(points: [point], leftOut: []), isOnTheDefaultBranch: false,
    standing: standing)
  #expect(ofABranch.map(\.id) == ["tool/range-3ed36bb0bf64-fake-1"])
  let closedAlready = try findingsOfARange(
    reviewed, end: .points(0), why: "", given: FoundAnswer(points: [], leftOut: []),
    isOnTheDefaultBranch: true,
    standing: [try failure(tip: "3ed36bb0bf64", by: "fake", state: "closed")])
  #expect(closedAlready == [])
  let failed = try findingsOfARange(
    reviewed, end: .failed(at: "t", why: "of the note"), why: "in full",
    given: FoundAnswer(points: [], leftOut: []), isOnTheDefaultBranch: true, standing: standing)
  #expect(failed.map(\.id) == ["tool/failed-range-3ed36bb0bf64-fake"])
  #expect(failed.first?["failures"] == "3")
  #expect(failed.first?.file.contains("**Why:** in full") == true)
  let spent = try findingsOfARange(
    reviewed, end: .quotaSpent, why: "", given: FoundAnswer(points: [], leftOut: []),
    isOnTheDefaultBranch: true, standing: standing)
  #expect(spent == [])
}

/// Two ranges of one reviewer may end at one tip, where a gap before the second was closed after it: the points of the one keep
/// their files, and those of the other are numbered on.
@Test func thePointsOfAnotherRangeOfTheSameTipAreKept() throws {
  let point = FoundPoint(number: 1, title: "A fault", text: "It is.", proofs: [])
  let given = FoundAnswer(points: [point], leftOut: [])
  let own = try findingsOfARange(
    reviewed, end: .points(1), why: "", given: given, isOnTheDefaultBranch: true, standing: [])
  let file = own[0].file.replacing(range.words, with: "\(range.tip)..\(range.tip)")
  let standing = [try #require(Finding(id: own[0].id, file: file))]
  let after = try findingsOfARange(
    reviewed, end: .points(1), why: "", given: given, isOnTheDefaultBranch: true, standing: standing
  )
  #expect(after.map(\.id) == ["tool/range-3ed36bb0bf64-fake-2"])
}

/// What would be written to the findings' repository, a point's words, its proofs or their names, holds no value of a
/// variable the reviewer was given; an answer without one is taken.
@Test func aPointThatHoldsAValueTheReviewerWasGivenIsRefused() throws {
  let values = ["A_KEY": "the-key"]
  for (files, raised, held) in [
    (["1.md": "# A kite\n\nthe key\n"], 1, false),
    (["1.md": "# A kite\n\nit is the-key\n"], 1, true),
    (["1.md": "# the-key\n"], 1, true),
    (["1.md": "# A kite\n", "1/env.txt": "A_KEY=the-key\n"], 1, true),
    (["1.md": "# A kite\n", "1/the-key": "\n"], 1, true),
    (["1.md": "# A kite\n", "the-key": "\n"], 1, true),
    // of which the refusal of what stands beside no point would name the file
    (["the-key": "\n"], 0, true),
  ] {
    try inFolder { folder in
      let found = "\(folder)/found"
      try write(files, in: found)
      var said = ""
      do {
        _ = try foundAnswer(
          in: found, takingProofsTo: "\(folder)/taken", raised: raised, withoutValuesOf: values)
      } catch { said = "\(error)" }
      #expect(said.contains("held the value of A_KEY") == held, "\(files)")
      #expect(!said.contains("the-key"))
    }
  }
}

/// A proof is a program, pushed as it is, so one that holds a key, or whose path does, is left out with the kind of key, and
/// every point is kept with its other proofs.
@Test func aProofThatHoldsAKeyIsLeftOutAndEachPointKept() throws {
  let answer = try read(
    [
      "1.md": "# A kite\n\nit flies\n", "1/a.sh": "echo a\n",
      "1/lib/run.sh": "KEY=\(madeUpToken)\n",
      "1/\(madeUpToken)/b.sh": "b\n", "2.md": "# A string\n\nof \(madeUpToken)\n", "2/c.sh": "c\n",
    ], raised: 2
  ).get()
  #expect(answer.points.map(\.title) == ["A kite", "A string"])
  #expect(answer.points.map(\.proofs) == [["a.sh"], ["c.sh"]])
  let why =
    "and a proof is pushed as it is, so none with a key is taken: it is kept nowhere, and the point's own words are what is "
    + "left of it"
  #expect(
    answer.leftOut == [
      "a proof of found/1/, whose path holds a GitHub token, \(why)",
      "found/1/lib/run.sh, which holds a GitHub token, \(why)",
    ])
  let findings = try findingsOfARange(
    reviewed, end: .points(2), why: "", given: answer, isOnTheDefaultBranch: true, standing: [])
  #expect(findings.map(\.title) == ["A kite", "A string"])
  let first = try #require(findings.first?.file)
  #expect(first.contains("- `tool/range-3ed36bb0bf64-fake-1/a.sh`\n"), "\(first)")
  for left in answer.leftOut {
    #expect(first.contains("Left out of the answer: \(left).\n"), "\(first)")
  }
  #expect(!showsAnyOfTheToken(findings.map(\.file).joined()))
}

/// The findings are pushed, so a key in a commit's subject or in what the reviewer quotes is told by its kind in them.
@Test func aKeyInARangesFindingIsToldByItsKind() throws {
  let review = aReview(ofCommits: ["3ed36bb0bf64 Take \(madeUpToken)"])
  let point = FoundPoint(
    number: 1, title: "\(madeUpToken) is a key", text: "a.swift: \(madeUpToken)", proofs: [])
  let finding = try rangeFinding(
    "tool/range-3ed36bb0bf64-fake-1", of: point, .finished(points: 1), review, leftOut: [])
  #expect(finding.title == "<a GitHub token> is a key")
  #expect(finding.file.contains("\n- 3ed36bb0bf64 Take <a GitHub token>\n"))
  #expect(finding.file.contains("\na.swift: <a GitHub token>\n"))
  let failed = try failedRangeFinding(review, why: "it said \(madeUpToken)", failures: 1)
  let closed = finding.closed(.noFault(why: "\(madeUpToken) is made up"), at: "2026-12-24")
  #expect(!showsAnyOfTheToken(failed.file + closed.file))
}

/// What a reviewer said of its quota is told once it was looked through for what the reviewer was given, as a failure's words
/// are, the whole line and not what is left of it after the cut.
@Test func whatAReviewerSaidOfItsQuotaIsToldWithoutItsValues() {
  let values = ["A_KEY": "a-value-of-its-own"]
  func said(_ answer: String) -> String {
    saidOfTheQuota(in: answer, by: "QUOTA SPENT", withoutValuesOf: values)
  }
  #expect(said("QUOTA SPENT\nQUOTA SPENT until noon\nbye") == "QUOTA SPENT until noon")
  #expect(said("the QUOTA\nSPENT") == "")
  #expect(said("QUOTA SPENT " + String(repeating: "x", count: 900)).count == 400)
  let held =
    "the reviewer's words on its quota held the value of A_KEY, which the reviewer was given, so they are kept nowhere"
  #expect(said("QUOTA SPENT for a-value-of-its-own") == held)
  let atTheCut = "QUOTA SPENT " + String(repeating: "x", count: 380) + "a-value-of-its-own"
  #expect(said(atTheCut) == held)
}

/// The review of one range on `system`, as `reviewed` is that of Linux's.
private func reviewed(on system: GateSystem) -> RangeReviewed {
  var review = aReview(ofCommits: reviewed.commits, on: system)
  review.notedSystem = system
  return review
}

private let onePoint = FoundAnswer(
  points: [FoundPoint(number: 1, title: "A fault", text: "Where: a.swift", proofs: [])], leftOut: []
)

/// Both systems review one range by one reviewer: neither review writes over the points or the failure of the other, nor
/// closes that.
@Test func theFindingsOfTheTwoSystemsOfOneRangeAreKeptApart() throws {
  func written(
    _ end: RangeReviewEnd, on system: GateSystem, over standing: [Finding] = []
  ) throws -> [Finding] {
    try findingsOfARange(
      reviewed(on: system), end: end, why: "it broke", given: onePoint, isOnTheDefaultBranch: true,
      standing: standing)
  }
  let ofLinux = try written(.points(1), on: .linux)
  #expect(ofLinux.map(\.id) == ["tool/range-3ed36bb0bf64-fake-1"])
  let ofMacOS = try written(.points(1), on: .macOS, over: ofLinux)
  #expect(ofMacOS.map(\.id) == ["tool/range-3ed36bb0bf64-fake-2"])
  // what the same review writes again is the same finding
  #expect(
    try written(.points(1), on: .macOS, over: ofLinux + ofMacOS).map(\.id) == ofMacOS.map(\.id))

  let failed = try GateSystem.allCases.map {
    try written(.failed(at: days.first, why: "it broke"), on: $0)[0]
  }
  #expect(
    failed.map(\.id)
      == ["tool/failed-range-3ed36bb0bf64-fake", "tool/failed-range-3ed36bb0bf64-fake-macos"])
  #expect(
    failed.map(\.id)
      == GateSystem.allCases.map {
        failedRangeFindingId(
          repository: "tool", tip: range.tip, reviewer: "fake", system: $0)
      })
  let closed = try written(.points(1), on: .macOS, over: failed).filter { !$0.isOpen }
  #expect(closed.map(\.id) == [failed[1].id])
  let again = try written(.failed(at: days.second, why: "it broke"), on: .macOS, over: failed)
  #expect(again.map(\.id) == [failed[1].id])
  #expect(again[0]["failures"] == "2")
}

/// A failure is closed by a later range of its own system alone, which is asked for only where a failure of it stands.
@Test func aFailureOfOneSystemIsClosedByARangeOfThatSystem() throws {
  try cloneWithCommits(["two", "three"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    try noted("fake m range-linux \(commits[0])..\(commits[2]) 0", on: commits[2], in: clone)
    func failure(on system: GateSystem) throws -> Finding {
      let id = failedRangeFindingId(
        repository: "tool", tip: commits[1], reviewer: "fake", system: system)
      return try #require(
        Finding(
          id: id,
          file: "---\nstate: open\nkind: failed\nreviewer: fake\nsystem: \(system.reviewName)\n"
            + "reviewed: \(commits[0])..\(commits[1])\n---\n# Failed\n\nIt did.\n"))
    }
    let standing = try GateSystem.allCases.map(failure)
    func closed() throws -> (ids: [String], asked: [GateSystem]) {
      var asked: [GateSystem] = []
      let change = try withTheFailuresRead(
        ChangeOfFindings([], message: "m"), over: standing,
        by: {
          asked.append($0)
          return try WhereRangesBegin(in: clone, for: $0)
        }, at: days.second
      ).change
      return (change.findings.map(\.id), asked)
    }
    let first = try closed()
    #expect(first.ids == [standing[0].id])
    #expect(first.asked == GateSystem.allCases)
    try noted("fake m range-macos \(commits[0])..\(commits[2]) 0", on: commits[2], in: clone)
    #expect(try closed().ids == standing.map(\.id))
  }
}

/// A run that ended between its two pushes left findings with no line: each system's are noted as that system's review.
@Test func anEndThatStandsIsNotedForTheSystemOfItsFindings() throws {
  let agent = reviewed.reviewer
  let found = try GateSystem.allCases.flatMap {
    try findingsOfARange(
      reviewed(on: $0), end: .points(1), why: "", given: onePoint, isOnTheDefaultBranch: true,
      standing: [])
  }
  func lines(of system: GateSystem, noted: [String] = [], as named: GateSystem?) -> [String] {
    endsThatStand(
      of: "tool", by: agent, among: found, lines: noted, for: system, notedSystem: named
    ).map(\.line)
  }
  let (linux, macOS) = (
    "fake a-model range-linux \(range.words) 1", "fake a-model range-macos \(range.words) 1"
  )
  #expect(lines(of: .linux, as: .linux) == [linux])
  #expect(lines(of: .macOS, as: .macOS) == [macOS])
  #expect(lines(of: .macOS, noted: [linux], as: .macOS) == [macOS])
  #expect(lines(of: .macOS, noted: [macOS], as: .macOS) == [])
  #expect(lines(of: .linux, noted: ["fake a-model range \(range.words) 1"], as: .linux) == [])
}

/// Whoever handles a point of a range that Linux had whole, as nothing told macOS's files apart, reads why.
@Test func aPointOfARangeThatWasNotDividedSaysWhy() throws {
  var review = reviewed
  let why = "one-gate.json of 0123 does not read"
  func file() throws -> String {
    try findingsOfARange(
      review, end: .points(1), why: "", given: onePoint, isOnTheDefaultBranch: true, standing: []
    )[0].file
  }
  #expect(try !file().contains("was not divided"))
  review.whyNotDivided = why
  #expect(try file().contains(saidOfARangeNotDivided(why: why)))
}

/// A reviewer is told the points kept of reviews on its own system alone: what the other's raised is no point of its files.
@Test func theTitlesKeptOfAReviewAtItsBoundAreThoseOfItsSystem() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    try noted("fake m start \(commits[0])", on: commits[0], in: clone)
    let range = try theRange(foundIn: clone)
    func kept(_ number: Int, _ title: String, _ header: String) throws -> Finding {
      try #require(
        Finding(
          id: "tool/bound-range-\(range.tip.prefix(12))-fake-\(number)",
          file: "---\nstate: open\nkind: range\nreviewer: fake\n\(header)"
            + "reviewed: \(range.named.words)\n---\n# \(title)\n\nIt does.\n"))
    }
    let bound = "bound-minutes: 90\n"
    let written = [
      try kept(1, "Of no system's line", bound),
      try kept(2, "Of Linux", "\(bound)system: linux\n"),
      try kept(3, "Of macOS", "\(bound)system: macos\n"),
      try kept(4, "Of a review that was finished", "system: macos\n"),
    ]
    func titles(for system: GateSystem) throws -> [String] {
      try titlesKept(ofReviewsOfCommitsIn: range, among: written, in: clone, for: system)
    }
    #expect(try titles(for: .linux) == ["Of no system's line", "Of Linux"])
    #expect(try titles(for: .macOS) == ["Of macOS"])
  }
}
