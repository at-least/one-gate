import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The most memory held, in bytes, by a `one-gate test` in a repository with one text of `blocks` of a megabyte, which
/// holds a key at its end: not committed, or in a commit that is not pushed.
private func memoryHeld(ofATextOf blocks: Int, isCommitted: Bool, isOnOneLine: Bool) throws -> Int {
  let gate = describedGate(describedStep("unit", "true"))
  return try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    // by the disk, as a text made here whole would be this process's memory
    let end = isOnOneLine ? ";" : "\n"
    let block = Data(
      String(repeating: String(repeating: "one two ", count: 127) + "a, b, c\(end)", count: 1024)
        .utf8)
    let path = "\(folder)/data.txt"
    try Data().write(to: URL(fileURLWithPath: path))
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
    for _ in 0..<blocks { try file.write(contentsOf: block) }
    try file.write(contentsOf: Data(" \(madeUpToken)\n".utf8))
    try file.close()
    if isCommitted { try commit("Data\n\nGate: none\nUntested: none", in: folder) }
    let ran = try attemptInOneLog(
      ["env"] + onThisMachine() + [
        try besideTheTests("interrupted-gate"), "memory-of-one-gate", "test",
      ], in: folder)
    let text = ran.log
    try #require(ran.end == .exited(1), "\(text)")
    let line = isOnOneLine ? 1 : blocks * 1024 + 1
    let place = isCommitted ? ", data.txt:\(line): " : "data.txt:\(line), not committed: "
    try #require(text.contains("\(place)a GitHub token\n"), "\(text)")
    let held = try #require(text.components(separatedBy: "held at most ").last)
    return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(text)")
  }
}

/// Nothing bounds a file that is not pushed yet: of two texts, the one of 40 MB more is to cost less than a quarter of
/// that in each `one-gate test`.
@Test(arguments: [(false, false), (true, false), (true, true)])
func theMemoryOfAGateDoesNotFollowATextThatIsNotPushed(isCommitted: Bool, isOnOneLine: Bool) throws
{
  let short = try memoryHeld(ofATextOf: 1, isCommitted: isCommitted, isOnOneLine: isOnOneLine)
  let long = try memoryHeld(ofATextOf: 41, isCommitted: isCommitted, isOnOneLine: isOnOneLine)
  #expect(long - short < 10_000_000, "\(short) bytes, then \(long)")
}

/// Nor does it follow how many keys such a text holds: past the first places of a commit, or of what is not committed, they
/// are counted, and the refusal says how many there are.
@Test(arguments: [false, true])
func theMemoryOfAGateDoesNotFollowHowManyKeysAreNotPushed(isCommitted: Bool) throws {
  func held(thousands: Int) throws -> Int {
    let gate = describedGate(describedStep("unit", "true"))
    return try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
      try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
      let block = String(repeating: "\(madeUpToken)\n", count: 1000)
      try write(["data.txt": String(repeating: block, count: thousands)], in: folder)
      if isCommitted { try commit("Data\n\nGate: none\nUntested: none", in: folder) }
      let ran = try attemptInOneLog(
        ["env"] + onThisMachine() + [
          try besideTheTests("interrupted-gate"), "memory-of-one-gate", "test",
        ], in: folder)
      let text = ran.log
      try #require(ran.end == .exited(1), "\(text.prefix(5000))")
      let more = "\(thousands * 1000 - 20) places more"
      try #require(
        text.contains(
          isCommitted ? ", \(more): a GitHub token\n" : "\n\(more), not committed: a GitHub token\n"
        ),
        "\(text.prefix(5000))")
      #expect(
        text.components(separatedBy: ": a GitHub token\n").count == 22, "the first 20, and that")
      let held = try #require(text.components(separatedBy: "held at most ").last)
      return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(text.suffix(500))")
    }
  }
  let (few, many) = (try held(thousands: 1), try held(thousands: 300))
  #expect(many - few < 10_000_000, "\(few) bytes, then \(many)")
}

/// The most memory that `one-gate private-names --text … --replaced-by …` held of a text of `bytes`, which `block` makes up
/// by standing in it again and again, and what it said.
private func memoryHeld(ofATextOf bytes: Int, madeOf block: String) throws -> (
  held: Int, said: String
) {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let text = "\(folder)/../text.md"
    try write(["../text.md": ""], in: folder)
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: text))
    let blocks = Data(String(repeating: block, count: (1 << 20) / block.utf8.count).utf8)
    for _ in 0..<(bytes / blocks.count) { try file.write(contentsOf: blocks) }
    try file.close()
    let said = try attemptInOneLog(
      [
        try besideTheTests("interrupted-gate"), "memory-of-private-names", "--text", "../text.md",
        "--replaced-by", "an app",
      ], in: folder
    ).log
    let held = try #require(said.components(separatedBy: "held at most ").last)
    return (
      try #require(Int(held.trimmingCharacters(in: .newlines)), "\(said.suffix(500))"), said
    )
  }
}

/// It is held whole, so one past the bound is refused by its length, and no more of it is read.
@Test func aTextPastItsBoundIsRefusedAndNotHeld() throws {
  let short = try memoryHeld(ofATextOf: 17 << 20, madeOf: "of kite\n")
  let long = try memoryHeld(ofATextOf: 300 << 20, madeOf: "of kite\n")
  for text in [short, long] {
    #expect(
      text.said.contains("holds more than the 16777216 bytes that --text reads"), "\(text.said)")
    #expect(text.said.contains("ended with 1 after 0 bytes\n"), "\(text.said)")
  }
  #expect(long.held - short.held < 10_000_000, "\(short.held) bytes, then \(long.held)")
}

/// Below the bound it holds the text some times over, and nothing of each find, nor of each word of those joined by dots.
@Test(arguments: ["kite ", "kite."])
func theMemoryOfATextDoesNotFollowItsFinds(block: String) throws {
  let bytes = 4 << 20
  let none = try memoryHeld(ofATextOf: bytes, madeOf: "of none\n")
  let text = try memoryHeld(ofATextOf: bytes, madeOf: block)
  #expect(text.said.contains("ended with 0 after "), "\(text.said.suffix(500))")
  // some 800 000 finds, at less than 32 bytes each: what is written of each is longer than what is read, by the words given
  #expect(text.held - none.held < 25_000_000, "\(none.held) bytes, then \(text.held)")
}
