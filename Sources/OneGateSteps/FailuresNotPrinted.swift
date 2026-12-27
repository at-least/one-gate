import Foundation

extension XcodeTestsRan {
  /// By the run's record: of tests that run in worker processes (`parallelizable` YES) xcodebuild prints how each ended and
  /// no more. None is told of a failure the record has no text of.
  func failuresNotPrinted(in output: String) -> String {
    OneGateSteps.failuresNotPrinted(
      failed.flatMap { test in
        (failures[test] ?? []).filter { !$0.hasSuffix(failedWithNoTextOfWhy) }
          .map { (test: test, text: $0) }
      }, in: output)
  }
}

/// What failed each test that failed, as `recorded` holds it, which the runner of the tests wrote for programs, where
/// `output`, which is what was printed, holds it less often: of several tests that failed by one text it is not told which
/// was printed, so all are. Each is laid out as Swift Testing prints an issue, so that `why` shows as many lines of it as of
/// one that was printed.
func failuresNotPrinted(_ recorded: [(test: String, text: String)], in output: String) -> String {
  issuesNotPrinted(recorded, in: output).map(\.line).joined(separator: "\n")
}

/// Each of `recorded` that is not in `output`, with the line that tells of it, one for each line that is told.
func issuesNotPrinted(
  _ recorded: [(test: String, text: String)], in output: String
) -> [(test: String, line: String)] {
  let recorded = recorded.map { (test: $0.test, text: $0.text, pieces: pieces(of: $0.text)) }
  var left = TextsNotPrinted(recorded.map(\.pieces))
  var issue: Set<Substring> = []
  for line in output.split(whereSeparator: \.isNewline) {
    if beginsAnother(line) {
      left.take(issue)
      issue = []
    }
    issue.formUnion(pieces(of: line).intersection(left.piecesOfAll))
    if let place = placeOfAnIssue(line), left.piecesOfAll.contains(place) { issue.insert(place) }
  }
  left.take(issue)
  var told: Set<String> = []
  return recorded.filter { left.holds($0.pieces) }
    .map { (test: $0.test, line: "✘ Test \($0.test) recorded an issue: \($0.text)") }
    .filter { told.insert($0.line).inserted }
}

/// `A.swift:6:24` of the line an issue begins with, where a record that names the place has it as a piece of its own.
private func placeOfAnIssue(_ line: Substring) -> Substring? {
  guard line.contains(" recorded an issue") else { return nil }
  return line.firstMatch(of: /\ at\ ([^\/:]+\.swift:[0-9]+:[0-9]+):\ /)?.1
}

/// How often each text that the record holds is still to be found in what was printed, a text known by its pieces.
private struct TextsNotPrinted {
  let piecesOfAll: Set<Substring>
  private var left: [Set<Substring>: Int]
  /// The texts by that piece of each which the fewest of them have, so that few are looked at for an issue.
  private let byRarestPiece: [Substring: [Set<Substring>]]

  init(_ recorded: [Set<Substring>]) {
    let texts = recorded.filter { !$0.isEmpty }
    left = texts.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    let holders = left.keys.reduce(into: [Substring: Int]()) { counts, text in
      for piece in text { counts[piece, default: 0] += 1 }
    }
    piecesOfAll = Set(holders.keys)
    byRarestPiece = left.keys.reduce(into: [:]) { texts, text in
      let rarest = text.min { (holders[$0] ?? 0, $0) < (holders[$1] ?? 0, $1) }
      if let rarest { texts[rarest, default: []].append(text) }
    }
  }

  func holds(_ text: Set<Substring>) -> Bool { left[text, default: 0] > 0 }

  /// `issue` is what was printed of one failure: it is of the one text it holds the most of, as a failure with a comment
  /// holds all of the same one without.
  mutating func take(_ issue: Set<Substring>) {
    let printed = issue.flatMap { byRarestPiece[$0] ?? [] }.filter { $0.isSubset(of: issue) }
    let its = printed.max {
      ($0.count, left[$0, default: 0]) < ($1.count, left[$1, default: 0])
    }
    if let its { left[its, default: 0] -= 1 }
  }
}

/// Whether what was printed of a failure ends before the line: it is Swift Testing's and tells no more of the issue before
/// it, or tells of a failure of XCTest's.
private func beginsAnother(_ line: Substring) -> Bool {
  guard beginsWithAMark(line) else { return line.contains(": error: -[") }
  return line.first { $0 != spaceOfNoWidth }.map(marksOfMoreOfAnIssue.contains) == false
}

/// What this program itself says of a failure that the record has no text of.
let failedWithNoTextOfWhy = " failed, and the run's record says nothing of why"

/// The record joins by ": " and " → " what Swift Testing prints on lines of their own, and in another order, so a text and
/// what was printed of it are held together by these alone.
private func pieces(of text: some StringProtocol) -> Set<Substring> {
  Set(
    text.split(whereSeparator: \.isNewline).flatMap { line in
      String(line).split(separator: ": ").flatMap { $0.split(separator: " → ") }
        .map { $0.drop { $0 == " " || $0 == spaceOfNoWidth || marksOfMoreOfAnIssue.contains($0) } }
    }.filter { !$0.isEmpty })
}
