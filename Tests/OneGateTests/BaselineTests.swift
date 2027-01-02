import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let port = #"{ "path": "port/", "why": "the port stands still" }"#

/// Bytes of which one file is most of a part and no two fit in one.
private let large = String(repeating: "a line of the port\n", count: 9000)

/// A clone whose origin's default branch is what was committed last, with the notes that `noted` gives it.
private struct Clone {
  let folder: String

  func made(_ files: [String: String], notReviewing entries: String...) throws -> String {
    let gate = "{ \"not-reviewed\": [\(entries.joined(separator: ", "))], \"parts\": [] }\n"
    try write(files.merging(["one-gate.json": gate]) { given, _ in given }, in: folder)
    try git(["add", "--all"], in: folder)
    try git(["commit", "--quiet", "--allow-empty", "--message", "x"], in: folder)
    let made = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let branch = "refs/remotes/origin/main"
    try git(["update-ref", branch, made], in: folder)
    try git(["symbolic-ref", "refs/remotes/origin/HEAD", branch], in: folder)
    return made
  }

  func note(_ line: String, on commit: String) throws { try noted(line, on: commit, in: folder) }

  /// A finished range in which the entry of port/ went.
  func note(thatThePortWentIn range: (after: String, tip: String)) throws {
    let words = "\(range.after)..\(range.tip)"
    try note("fake m range \(words) 0", on: range.tip)
    try note("fake m not-reviewed-went \(words) port/", on: range.tip)
  }

  func reads() throws -> [PathBeingRead] { try pathsBeingRead(in: folder).reads }

  /// The files that are still to be read, by the commit they are read at.
  func open() throws -> [String: [String]] {
    Dictionary(try reads().map { ($0.commit, $0.open.flatMap(\.files)) }, uniquingKeysWith: +)
      .filter { !$0.value.isEmpty }
  }
}

private func inAClone(_ work: (Clone) throws -> Void) throws {
  try inRepository(["app": "0\n"]) { try work(Clone(folder: $0)) }
}

/// The numbers of a baseline's parts are those of the path ./ at its commit, whatever it leaves out of them, so that a line
/// that stands there counts, of whichever reviewer. A part with nothing left is given to nobody and is neither open nor read,
/// a line or none.
@Test func thePartsOfABaselineAreThoseOfTheWholePathWithoutWhatItLeavesOut() throws {
  try inAClone { clone in
    let binary = "\u{0}" + large
    let commit = try clone.made([
      ".gitattributes":
        "made/** linguist-generated\nmade/by-hand linguist-generated=false\nvendor/** linguist-vendored=true\n",
      "a": large, "b.png": binary, "c": large, "d.png": binary, "e": large, "f.png": "\u{0}",
      "made/by-hand": "x\n", "made/x": "x\n", "vendor/y": "y\n",
    ])
    let whole = try FilesToRead(of: "./", at: commit, in: clone.folder)
    let parts = partsOfAPath(whole.files)
    try #require(
      parts == [
        [".gitattributes", "a", "app"], ["b.png"], ["c"], ["d.png"],
        ["e", "f.png", "made/by-hand", "made/x", "vendor/y"],
      ])
    try clone.note("fake m baseline \(commit)", on: commit)
    try clone.note("other m read-part-1-of-5 ./ \(commit) 2", on: commit)
    try clone.note("other m read-part-2-of-5 ./ \(commit) 0", on: commit)
    let read = try #require(try clone.reads().first)
    #expect(read.onlyBy == "fake")
    #expect(read.parts == parts)
    #expect(read.open.map(\.part) == [3, 5].map { RangePart(index: $0, of: 5) })
    #expect(read.open.map(\.files) == [["c"], ["e", "made/by-hand"]])
    #expect(read.finished == 1)
    #expect(read.leftOutWhole == 2)
    #expect(read.ended == 0)
    #expect(
      saidOfTheParts(of: [read], for: ["other"]).first?.contains(
        "the baseline of fake at \(commit.prefix(12)) reads the repository whole as it stood there: 2 of 3 parts open, "
          + "each fake's alone, the next due for fake at ") == true)
    // a turn that left nothing but what a baseline leaves out has read its part
    try clone.note(
      "other m read-part-5-of-5 ./ \(commit) failed at 2026-12-21T00:44:05+0800: x; not read: [\"f.png\"]",
      on: commit)
    #expect(try clone.reads().first?.open.map(\.files) == [["c"]])
    try clone.note("fake m read-part-3-of-5 ./ \(commit) 0", on: commit)
    #expect(try clone.reads() == [])
    #expect(try pathsBeingRead(in: clone.folder).baseline?.commit == commit)
  }
}

/// .gitattributes counts as the commit has it, not as the files checked out or the clone's own do.
@Test func whatABaselineLeavesOutIsToldByItsCommitAlone() throws {
  try inAClone { clone in
    let commit = try clone.made([".gitattributes": "app linguist-vendored\n", "b": "b\n"])
    try clone.note("fake m baseline \(commit)", on: commit)
    try write([".gitattributes": "b linguist-vendored\n"], in: clone.folder)
    try write([".git/info/attributes": "b linguist-generated\n"], in: clone.folder)
    #expect(try clone.open() == [commit: [".gitattributes", "b"]])
  }
}

/// A baseline is due at once, a failed turn waits a day as a path's does, and no other reviewer is given a part.
@Test func aBaselinesPartsAreDueAtOnceAndItsReviewersAlone() throws {
  try inAClone { clone in
    let commit = try clone.made(["a": "a\n"])
    try clone.note("fake m baseline \(commit)", on: commit)
    let reads = try clone.reads()
    #expect(partDueLongest(reads, .due(at: Date()), for: "fake") != nil)
    #expect(partDueLongest(reads, .anyNow(named: false), for: "other") == nil)
    let named = PartsAsked.named(
      NamedPart(path: "./", commit: commit, part: RangePart(index: 1, of: 1)))
    #expect(partDueLongest(reads, named, for: "other") == nil)
    #expect(
      try whyNoTurn(reads, named, for: "other", in: clone.folder)?.contains("the baseline of fake")
        == true)
    let failed = timestamp()
    try clone.note(
      "fake m read-part-1-of-1 ./ \(commit) failed at \(failed): x; not read: all", on: commit)
    let after = try clone.reads()
    #expect(partDueLongest(after, .due(at: Date()), for: "fake") == nil)
    let later = Date().addingTimeInterval(rangeWait + 1)
    #expect(partDueLongest(after, .due(at: later), for: "fake") != nil)
  }
}

/// Its line is no line of a range and no start.
@Test func aBaselineChangesNothingOfWhatIsDueAsARange() throws {
  try inAClone { clone in
    let start = try clone.made([:])
    try clone.note("fake m start \(start)", on: start)
    let commit = try clone.made(["a": "a\n"])
    _ = try clone.made(["a": "b\n"])
    let before = try theRange(foundIn: clone.folder)
    try clone.note("fake m baseline \(commit)", on: commit)
    try clone.note("fake m read-part-1-of-1 ./ \(commit) 0", on: commit)
    #expect(try theRange(foundIn: clone.folder) == before)
    #expect(before.excluded == [start])
    #expect(before.commits.count == 2)
  }
}

/// What an entry names at the commit of the baseline is not in it, so once that entry goes the path is read by itself, though
/// the baseline is finished, with the commits that were passed over before the baseline too.
@Test func aPathThatStandsClosedAtTheBaselineIsReadByItselfOnceItGoes() throws {
  try inAClone { clone in
    let start = try clone.made(["port/a": "0\n"], notReviewing: port)
    try clone.note("fake m start \(start)", on: start)
    let commit = try clone.made(["port/a": "1\n"], notReviewing: port)
    try clone.note("fake m range \(start)..\(commit) 0", on: commit)
    try clone.note("fake m not-reviewed \(start)..\(commit) 1 port/", on: commit)
    try clone.note("fake m baseline \(commit)", on: commit)
    #expect(try clone.open() == [commit: ["app"]])
    try clone.note("fake m read-part-1-of-1 ./ \(commit) 0", on: commit)
    #expect(try clone.reads() == [])
    let opened = try clone.made([:])
    try clone.note(thatThePortWentIn: (commit, opened))
    #expect(try clone.open() == [opened: ["port/a"]])
    let read = try #require(try clone.reads().first)
    #expect(read.onlyBy == nil)
    #expect(try CommitsPassedOver(of: ["port/a"], in: read, in: clone.folder).commits == [commit])
  }
}

/// A path that went before it is read there and not by itself, one being read by then too, but for the files that a baseline does
/// not read and those that an entry names at its commit.
@Test func aPathThatWentBeforeTheBaselineIsReadThereAlone() throws {
  try inAClone { clone in
    let closed = try clone.made(
      [
        "port/a": large, "port/b.png": "\u{0}", "port/c": large, "port/gone": "x\n",
        "port/x/y": "y\n",
      ],
      notReviewing: port)
    try clone.note("fake m start \(closed)", on: closed)
    let opened = try clone.made([:])
    try clone.note(thatThePortWentIn: (closed, opened))
    #expect(try clone.reads().first?.open.count == 2)
    try clone.note("other m read-part-1-of-2 port/ \(opened) 0", on: opened)
    try FileManager.default.removeItem(atPath: "\(clone.folder)/port/gone")
    let commit = try clone.made(
      ["port/new": "n\n"], notReviewing: #"{ "path": "port/x/", "why": "it is made" }"#)
    let tip = try clone.made([:])
    try clone.note("fake m baseline \(commit)", on: commit)
    // of port/ itself: [a, b.png] is read already, and of [c, gone, x/y] the entry's file is in no baseline
    #expect(
      try clone.open() == [
        opened: ["port/x/y"], commit: ["app", "port/a", "port/c", "port/new"],
      ])
    #expect(tip != commit)
  }
}

/// The picture of a path that went is read with the path still, as the baseline has none, and a path whose every file the
/// baseline has is said to be read there.
@Test func whatABaselineLeavesOutStaysWithThePathThatWent() throws {
  try inAClone { clone in
    let closed = try clone.made(["port/a": "a\n", "port/b.png": "\u{0}"], notReviewing: port)
    let opened = try clone.made([:])
    try clone.note("fake m start \(closed)", on: closed)
    try clone.note(thatThePortWentIn: (closed, opened))
    try clone.note("fake m baseline \(opened)", on: opened)
    #expect(try clone.open()[opened]?.sorted() == ["app", "port/a", "port/b.png"])
    #expect(
      try clone.reads().first { $0.onlyBy == nil }?.open.map(\.files) == [["port/b.png"]])
  }
  try inAClone { clone in
    let closed = try clone.made(["port/a": "a\n"], notReviewing: port)
    let opened = try clone.made([:])
    try clone.note("fake m start \(closed)", on: closed)
    try clone.note(thatThePortWentIn: (closed, opened))
    try clone.note("fake m baseline \(opened)", on: opened)
    #expect(try clone.open() == [opened: ["app", "port/a"]])
    #expect(
      saidOfTheParts(of: try clone.reads(), for: ["fake"]).first?.hasSuffix(
        "and 1 of its 1 part is read here no more, as the baseline has the files of it that were left to read"
      ) == true)
  }
}

/// The range in which an entry went may end after the baseline whose commit has it gone: all that nobody was asked about stands
/// in the baseline, so each file is read in one place, and that is the baseline. Where the entry stood after the baseline's
/// commit, it is with the path.
@Test func aRangeThatEndsAfterTheBaselineLeavesAPathThatWentBeforeItThere() throws {
  try inAClone { clone in
    let closed = try clone.made(["port/a": "a\n"], notReviewing: port)
    try clone.note("fake m start \(closed)", on: closed)
    let opened = try clone.made([:])
    try clone.note("fake m baseline \(opened)", on: opened)
    let after = try clone.made(["app": "1\n"])
    try clone.note(thatThePortWentIn: (closed, after))
    #expect(try clone.open() == [opened: ["app", "port/a"]])
    let again = try clone.made(["port/a": "b\n"], notReviewing: port)
    try clone.note("fake m range \(after)..\(again) 0", on: again)
    #expect(try clone.open() == [opened: ["app"]])
    let last = try clone.made([:])
    try clone.note(thatThePortWentIn: (again, last))
    #expect(try clone.open() == [opened: ["app"], last: ["port/a"]])
  }
}

/// Where the whole repository went from "not-reviewed" at the very commit, the two reads have the same lines, and are one.
@Test func aBaselineTakesOverTheReadOfTheWholePathAtItsCommit() throws {
  try inAClone { clone in
    let closed = try clone.made([:], notReviewing: #"{ "path": "./", "why": "it stands still" }"#)
    let opened = try clone.made(["a": large, "b": large])
    try clone.note("other m start \(closed)", on: closed)
    try clone.note("other m range \(closed)..\(opened) 0", on: opened)
    try clone.note("other m not-reviewed-went \(closed)..\(opened) ./", on: opened)
    try clone.note("other m read-part-1-of-2 ./ \(opened) 0", on: opened)
    try clone.note("fake m baseline \(opened)", on: opened)
    let reads = try clone.reads()
    #expect(reads.map(\.onlyBy) == ["fake"])
    #expect(reads.first?.open.map(\.files) == [["b"]])
  }
}

/// Two that were written at the same time are told apart by the notes alone, in whichever order the pushes came, and one of a
/// commit that the default branch does not hold is none.
@Test func ofTwoBaselinesEveryMachineTakesTheSame() throws {
  for order in [[0, 1, 2], [2, 1, 0]] {
    try inAClone { clone in
      let first = try clone.made(["a": "a\n"])
      let second = try clone.made(["a": "b\n"])
      let gone = String(repeating: "a", count: 40)
      try clone.note("other m baseline \(gone)", on: first)
      let lines = [
        ("another m baseline \(second)", second), ("other m baseline \(first)", first),
        ("fake m baseline \(first)", first),
      ]
      for place in order { try clone.note(lines[place].0, on: lines[place].1) }
      let (reads, baseline, said) = try pathsBeingRead(in: clone.folder)
      #expect(baseline == BaselineLine("fake m baseline \(first)"))
      #expect(reads.map(\.onlyBy) == ["fake"])
      #expect(said.count == 2)
      #expect(said.allSatisfy { $0.contains("counts for nothing, as the baseline of fake") })
    }
  }
}

/// No line says that the entry went, as it went between two reviewers' ranges, and it went twice: the baseline has what nobody
/// was asked about before its commit alone, so by the first time the path would be the baseline's, and by the last it is not.
@Test func aPathWhoseLastTimeIsAfterTheBaselineIsNotTheBaselinesByItsFirst() throws {
  try inAClone { clone in
    let start = try clone.made(["port/a": "0\n"], notReviewing: port)
    try clone.note("fake m start \(start)", on: start)
    let first = try clone.made(["port/a": "1\n"], notReviewing: port)
    let opened = try clone.made([:])
    let second = try clone.made(["port/a": "2\n"], notReviewing: port)
    let last = try clone.made([:])
    try clone.note("fake m baseline \(opened)", on: opened)
    #expect(try clone.open() == [opened: ["app", "port/a"]])
    for (after, tip) in [(start, first), (first, second)] {
      try clone.note("fake m range \(after)..\(tip) 0", on: tip)
      // on one commit, so that the first of the two is read first
      try clone.note("fake m not-reviewed \(after)..\(tip) 1 port/", on: last)
    }
    try clone.note("other m range \(opened)..\(last) 0", on: last)
    #expect(try clone.open() == [opened: ["app"], last: ["port/a"]])
  }
}

/// The first time, which no line tells of, is the baseline's too, and was read before it: it is known still once the path went
/// again after the baseline, which has nothing of that second time, and what it covered is given no second time.
@Test func aPathThatWentBeforeTheBaselineAndAgainAfterItIsReadForItsSecondTimeAlone() throws {
  try inAClone { clone in
    let start = try clone.made(["port/a": "0\n"], notReviewing: port)
    try clone.note("fake m start \(start)", on: start)
    let first = try clone.made(["port/a": "1\n"], notReviewing: port)
    let opened = try clone.made([:])
    let closed = try clone.made([:], notReviewing: port)
    let after = try clone.made([:])
    try clone.note("fake m range \(start)..\(closed) 0", on: closed)
    try clone.note("fake m not-reviewed \(start)..\(closed) 1 port/", on: closed)
    try clone.note("other m range \(opened)..\(after) 0", on: after)
    let once = try #require(try clone.reads().first)
    #expect(try CommitsPassedOver(of: ["port/a"], in: once, in: clone.folder).commits == [first])
    try clone.note("other m read-part-1-of-1 port/ \(after) 0", on: after)
    let commit = try clone.made(["app": "1\n"])
    try clone.note("fake m baseline \(commit)", on: commit)
    #expect(try clone.open() == [commit: ["app", "port/a"]])

    let second = try clone.made(["port/a": "2\n"], notReviewing: port)
    try clone.note("fake m range \(after)..\(second) 0", on: second)
    try clone.note("fake m not-reviewed \(after)..\(second) 1 port/", on: second)
    let last = try clone.made([:])
    try clone.note(thatThePortWentIn: (second, last))
    #expect(try clone.open() == [commit: ["app"], last: ["port/a"]])
    let again = try #require(try clone.reads().first { $0.commit == last })
    #expect(try CommitsPassedOver(of: ["port/a"], in: again, in: clone.folder).commits == [second])
  }
}

/// Of the parts of a path that went before the baseline, one has a file that an entry names again beside one that the baseline
/// has, one such a file alone, and one a file that went again later: each is told once, by what became of what was left of it.
@Test func aPartOfWhichTheBaselineHasTheRestIsToldOnce() throws {
  try inAClone { clone in
    func entry(_ path: String) -> String {
      "{ \"path\": \"\(path)\", \"why\": \"it stands still\" }"
    }
    let closed = try clone.made(
      ["port/a": "a\n", "port/b": large, "port/c": large, "port/d": large], notReviewing: port)
    try clone.note("fake m start \(closed)", on: closed)
    let opened = try clone.made([:])
    try clone.note(thatThePortWentIn: (closed, opened))
    let commit = try clone.made(["app": "1\n"])
    try clone.note("fake m baseline \(commit)", on: commit)
    let named = try clone.made(
      [:], notReviewing: entry("port/a"), entry("port/c"), entry("port/d"))
    try clone.note("fake m range \(opened)..\(named) 0", on: named)
    let last = try clone.made([:], notReviewing: entry("port/a"), entry("port/c"))
    try clone.note("fake m range \(named)..\(last) 0", on: last)
    try clone.note("fake m not-reviewed-went \(named)..\(last) port/d", on: last)

    let reads = try clone.reads()
    let path = try #require(reads.first { $0.path == "port/" })
    try #require(path.parts == [["port/a", "port/b"], ["port/c"], ["port/d"]])
    #expect(path.open == [])
    #expect(path.ended == 1)
    #expect(path.takenByTheBaseline == 1)
    #expect(
      saidOfTheParts(of: [path], for: ["fake"]).first?.hasSuffix(
        ", and 1 of its 3 parts is read by nobody, as \"not-reviewed\" names its files again, and 1 of its 3 parts is read "
          + "here no more, as the baseline has the files of it that were left to read") == true)
    let baseline = try #require(reads.first { $0.onlyBy != nil })
    try #require(baseline.parts == [["app", "port/a", "port/b"], ["port/c"], ["port/d"]])
    #expect(baseline.open.map(\.files) == [["app", "port/b"]])
    #expect(baseline.ended == 1)
    #expect(baseline.leftOutWhole == 0)
    #expect(try clone.open()[last] == ["port/d"])
  }
}

/// Another reviewer may have a failed part of a path at once, and is told when. Of a baseline there is none, so the time of its
/// own reviewer is all that is told.
@Test func theLineOfABaselineTellsNoTimeOfAnotherReviewer() throws {
  try inAClone { clone in
    let closed = try clone.made(["port/a": "a\n", "port/b.png": "\u{0}"], notReviewing: port)
    let opened = try clone.made([:])
    try clone.note("fake m start \(closed)", on: closed)
    try clone.note(thatThePortWentIn: (closed, opened))
    try clone.note("fake m baseline \(opened)", on: opened)
    let failed = "2026-12-21T00:44:05+0800"
    for path in ["./", "port/"] {
      try clone.note(
        "fake m read-part-1-of-1 \(path) \(opened) failed at \(failed): x; not read: all",
        on: opened)
    }
    let late = reviewTimeFormat().string(
      from: try #require(rangeLineTime(failed)).addingTimeInterval(rangeWait))
    let reads = try clone.reads()
    let ofTheBaseline = try #require(
      saidOfTheParts(of: reads.filter { $0.onlyBy != nil }, for: ["fake", "other"]).first)
    #expect(ofTheBaseline.hasSuffix("each fake's alone, the next due for fake at \(late)"))
    let ofThePath = try #require(
      saidOfTheParts(of: reads.filter { $0.onlyBy == nil }, for: ["fake"]).first)
    #expect(
      ofThePath.contains(
        "the next due for fake at \(late), and for a reviewer that failed no turn of it at "))
  }
}

/// Where the whole repository went from "not-reviewed" at the commit of the baseline, the lines of ./ there are the baseline's
/// too, which leaves out a picture: what changed that is given with the next read of it, as nobody looked at it before.
@Test func whatABaselineLeftOutIsNotTakenAsReadBefore() throws {
  try inAClone { clone in
    let all = #"{ "path": "./", "why": "it stands still" }"#
    let start = try clone.made(["port/b.png": "\u{0}"], notReviewing: all)
    try clone.note("fake m start \(start)", on: start)
    let first = try clone.made(["port/b.png": "\u{0}1"], notReviewing: all)
    try clone.note("fake m range \(start)..\(first) 0", on: first)
    try clone.note("fake m not-reviewed \(start)..\(first) 1 ./", on: first)
    let opened = try clone.made([:])
    try clone.note("fake m range \(first)..\(opened) 0", on: opened)
    try clone.note("fake m not-reviewed-went \(first)..\(opened) ./", on: opened)
    try clone.note("fake m baseline \(opened)", on: opened)
    try clone.note("fake m read-part-1-of-1 ./ \(opened) 0", on: opened)
    let second = try clone.made(["port/b.png": "\u{0}2"], notReviewing: port)
    try clone.note("fake m range \(opened)..\(second) 0", on: second)
    try clone.note("fake m not-reviewed \(opened)..\(second) 1 port/", on: second)
    let last = try clone.made([:])
    try clone.note(thatThePortWentIn: (second, last))
    let read = try #require(try clone.reads().first { $0.commit == last })
    #expect(
      // of two ranges that end in one second, either may be told first
      Set(try CommitsPassedOver(of: ["port/b.png"], in: read, in: clone.folder).commits)
        == [first, second])
  }
}
