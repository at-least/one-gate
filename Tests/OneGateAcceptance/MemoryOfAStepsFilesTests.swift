import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The most memory held, in bytes, by a `one-gate test` of the repository at `folder`, which ends as `end` says, and what
/// it said.
private func memoryHeld(in folder: String, ending end: End) throws -> (bytes: Int, said: String) {
  let ran = try attemptInOneLog(
    ["env"] + onThisMachine() + [
      try besideTheTests("interrupted-gate"), "memory-of-one-gate", "test",
    ], in: folder)
  let text = ran.log
  try #require(ran.end == end, "\(text)")
  let held = try #require(text.components(separatedBy: "held at most ").last)
  return (try #require(Int(held.trimmingCharacters(in: .newlines)), "\(text)"), text)
}

/// What a program writes again is as long as it is: of two such files, the one of 256 MB more is to cost less than a
/// twentieth of that.
@Test func theMemoryOfWhatIsToBeLeftUnchangedDoesNotFollowItsLength() throws {
  let step = """
            {
              "step": "generated",
              "run": ["true"],
              "leaves-unchanged": ["made"],
              "always-runs": true,
              "fix": "mend it"
            }
    """
  func held(ofAFileOf bytes: UInt64) throws -> Int {
    try inRepository([
      ".gitignore": "made/long\n", "made/a": "", "one-gate.json": describedGate(step),
    ]) { folder in
      try write(["made/long": ""], in: folder)
      // a sparse one, which takes no room on the disk
      let file = try FileHandle(forWritingTo: URL(fileURLWithPath: "\(folder)/made/long"))
      try file.truncate(atOffset: bytes)
      try file.close()
      return try memoryHeld(in: folder, ending: .exited(0)).bytes
    }
  }
  let (short, long) = (try held(ofAFileOf: 1 << 20), try held(ofAFileOf: 257 << 20))
  #expect(long - short < 12_000_000, "\(short) bytes, then \(long)")
}

/// How many lines of a repository a `"refuse-lines"` takes, nothing bounds: of two, the one with 200 000 such lines more,
/// 40 MB of them, is to cost less than half of that, and tells how many it did not print.
@Test func theMemoryOfARefuseLinesDoesNotFollowHowManyLinesItTakes() throws {
  let check = """
            {
              "check": "no-kites",
              "refuse-lines": { "pattern": "kite", "among": ["lines"] },
              "fix": "delete the kites"
            }
    """
  func held(ofFiles count: Int) throws -> Int {
    let lines = String(repeating: "kite \(String(repeating: "a ", count: 100))\n", count: 1000)
    var files = [
      "src/a": "1",
      "one-gate.json": describedGate(describedStep("unit", "true"), checks: [check]),
    ]
    for number in 0..<count { files["lines/\(number)"] = lines }
    return try inRepository(files) { folder in
      let (bytes, said) = try memoryHeld(in: folder, ending: .exited(1))
      try #require(said.contains("(and \(count * 1000 - 60) lines more)\n"), "\(said)")
      return bytes
    }
  }
  let (short, long) = (try held(ofFiles: 1), try held(ofFiles: 201))
  #expect(long - short < 20_000_000, "\(short) bytes, then \(long)")
}
