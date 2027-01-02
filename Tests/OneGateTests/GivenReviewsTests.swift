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

private let (one, other) = (String(repeating: "1", count: 40), String(repeating: "2", count: 40))

/// The words that name a review's system are read back as they were written, and every spelling but the two is refused, with
/// both named.
@Test func aNamedReviewKeepsTheSystemThatItsWordsName() throws {
  for kind in ["range", "branch"] {
    for system in [nil, GateSystem.linux, .macOS] {
      let words =
        ["--reviewer", "fake", kind, "\(one)..\(other)"]
        + (system.map { ["--system", $0.reviewName] } ?? [])
      let named = try NamedReview(words)
      #expect(named.system == system)
      #expect(named.words == ["one-gate", "review", "one"] + words)
    }
    for bogus in [["macOS"], ["Linux"], ["bogus"], [""], []] {
      let refused = #expect(throws: Refused.self) {
        try NamedReview(
          ["--reviewer", "fake", kind, "\(one)..\(other)", "--system"] + bogus)
      }
      #expect(
        "\(String(describing: refused))".contains("--system takes linux or macos"), "\(bogus)")
    }
  }
  // neither a plan nor a part is one system's
  for words in [["plan", one], ["part", "a", one, "1-of-2"]] {
    #expect(throws: Refused.self) {
      try NamedReview(["--reviewer", "fake"] + words + ["--system", "linux"])
    }
  }
}

@Test func theUsagesOfOneReviewNameTheSystemOfARangeAndABranch() {
  #expect(
    usagesOfOneReview == [
      "one --reviewer <name> range <A>[,<A>…]..<B> [--system linux|macos]",
      "one --reviewer <name> plan <commit>",
      "one --reviewer <name> part <path> <commit> <i>-of-<k>",
      "one --reviewer <name> branch <A>..<B> [--system linux|macos] < <the task>",
    ])
}

/// A command that says nothing of a system was written for Linux, and a reviewer here builds what this machine can.
@Test func whoCanReviewOnASystemIsToldByTheEntry() {
  func reviewer(_ command: [String]) -> Reviewer {
    Reviewer(name: "fake", model: "m", atOnce: 1, rangeCommits: 1, madeBy: .command(command))
  }
  let legacy = reviewer(["send", "{repository}"])
  #expect(legacy.canReview(on: .linux))
  #expect(!legacy.canReview(on: .macOS))
  // a word that only holds it is no place for a system
  #expect(!reviewer(["send", "--on={system}"]).canReview(on: .macOS))
  let either = reviewer(["send", "{system}", "{repository}"])
  #expect(either.canReview(on: .linux))
  #expect(either.canReview(on: .macOS))
  let here = Reviewer(
    name: "here", model: "m", program: "/x", words: ["{prompt}"], copied: [], marks: [],
    environment: [:], planPrompt: "/p", rangePrompt: "/r", quotaSpent: "q", tell: ["t"], atOnce: 1)
  #expect(here.canReview(on: .current))
  #expect(!here.canReview(on: GateSystem.current.other))
}

/// The two flags of a review by hand are read in either order, each once: anything else beside them is no such words.
@Test func theReviewerAndTheSystemAreReadInEitherOrder() throws {
  func read(_ words: String...) throws -> [String?]? {
    try ReviewerAndSystem(words).map { [$0.reviewer, $0.system?.reviewName] }
  }
  #expect(try read() == [nil, nil])
  #expect(try read("--reviewer", "fake") == ["fake", nil])
  #expect(try read("--system", "linux") == [nil, "linux"])
  #expect(try read("--reviewer", "fake", "--system", "macos") == ["fake", "macos"])
  #expect(try read("--system", "macos", "--reviewer", "fake") == ["fake", "macos"])
  #expect(try read("--reviewer", "fake", "--reviewer", "other") == nil)
  #expect(try read("--system", "linux", "--system", "macos") == nil)
  #expect(try read("--reviewer") == nil)
  #expect(try read("--system", "linux", "--reviewer") == nil)
  #expect(try read("fake") == nil)
  #expect(try read("--reviewer", "fake", "--system", "linux", "more") == nil)
}

@Test(arguments: [
  (["--system"], "nothing"), (["--reviewer", "fake", "--system"], "nothing"),
  (["--system", ""], "an empty word"), (["--system", "macOS"], "macOS"),
  (["--system", "windows", "--reviewer", "fake"], "windows"),
])
func aSystemThatIsNoneIsSaidToBeNone(words: [String], given: String) {
  let refused = #expect(throws: Refused.self) { try ReviewerAndSystem(words) }
  #expect(
    "\(String(describing: refused))".contains(
      "--system takes linux or macos, and was given \(given)"),
    "\(String(describing: refused))")
}
