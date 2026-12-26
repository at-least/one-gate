import Foundation
import OneGateFixtures
import OneGateSteps
import Testing

@testable import OneGate

/// Each status of the command says one end of the turn, and no two that it may end with are the same.
@Test func eachStatusOfTheCommandSaysHowTheTurnEnds() {
  func turn(_ end: End) -> EndOfATurn {
    EndOfAGivenReview(end).ofTheTurn(of: .plan(commit: "a"))
  }
  // whoever waits for a branch's is told that its end did not come, by each status that says nothing of it
  let branch = NamedReview.Kind.branch(NamedRange(excluded: ["a"], tip: "b"))
  for end in [End.exited(128 + SIGTERM), .exited(2), .exited(255), .signaled(SIGKILL)] {
    #expect(EndOfAGivenReview(end).ofTheTurn(of: branch) == .noEndCame, "\(end)")
  }
  for status: Int32 in [77, 1] {
    #expect(EndOfAGivenReview(.exited(status)).ofTheTurn(of: branch) == .notBegun, "\(status)")
  }
  for (statuses, end) in [
    ([0, 79], .done), ([80], .quotaSpent), ([81], .failed), ([82], .failedOnceNoted),
    ([75], .notNoted), ([77, 1], .notBegun), ([3], .nothingStarted), ([5], .noEndCame),
    ([128 + SIGTERM, 128 + SIGKILL, 2, 4, 128, 255], .notBegun),
  ] as [([Int32], EndOfATurn)] {
    for status in statuses { #expect(turn(.exited(status)) == end, "\(status)") }
  }
  #expect(turn(.pastItsBound(of: 1)) == .noEndCame)
  #expect(turn(.signaled(SIGKILL)) == .notBegun)
  #expect(EndOfAGivenReview(.exited(128 + SIGTERM)) == .endedThere(by: SIGTERM))
  #expect(EndOfAGivenReview(.exited(255)) == .failed(.exited(255)))
  let all = EndOfOneReview.allCases.map(\.status) + EndOfTheCommand.allCases.map(\.status)
  #expect(Set(all).count == all.count)
}

/// Of a line that is longer than what is held each piece is a line, none of which cuts a character, however the bytes come.
@Test(arguments: 1...7)
func aLongLineIsGivenInPiecesThatCutNoCharacter(blockOf size: Int) {
  let text = "ab\n\naé漢🙂é漢🙂xyz\nabcdefgh\nend"
  var lines = LinesOfBlocks(ofAtMost: 8)
  var given: [String] = []
  let bytes = Array(text.utf8)
  for start in stride(from: 0, to: bytes.count, by: size) {
    lines.take(bytes[start..<min(start + size, bytes.count)]) { given.append($0) }
  }
  lines.end { given.append($0) }
  #expect(given == ["ab", "", "aé漢", "🙂é", "漢🙂x", "yz", "abcdefgh", "end"])
}
