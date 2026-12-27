import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What became of each point is seen in one list, also of those whose answers are closed.
@Test func allThatAProjectRaisedIsListedByLibraryWithWhatBecameOfIt() throws {
  try besideALibrary { kite in
    #expect(
      try kite.review("findings", "--raised").text.contains("kite raised no point of another"))
    let heron = try kite.repository("heron")
    let osprey = try kite.repository("osprey")
    let refused = try kite.raised("heron", "It hangs")
    #expect(try heron.review("close", refused, "no-fault", "a frame has a byte").end == .exited(0))
    let mended = try kite.raised("heron", "It leaks")
    let mend = try heron.pushed(["Sources/Wire.swift": "mended\n"], "Nothing leaks")
    #expect(try heron.review("close", mended, "mended", mend).end == .exited(0))
    let open = try kite.raised("heron", "It is slow")
    let its = try kite.raised("osprey", "It ends", "--new-repository", "\(kite.folder)/osprey.git")
    _ = try osprey.raised("heron", "Not of kite", "--after", open)
    try git(["tag", "0.29.0", "\(mend)~1"], in: heron.checkout)
    try git(["push", "--quiet", "--tags", "origin"], in: heron.checkout)
    let before = try kite.review("findings", "--raised").text
    #expect(
      before.contains("- \(mended) (mended \(mend), in no version known yet, closed "), "\(before)")
    try git(["tag", "0.30.0", mend], in: heron.checkout)
    try git(["push", "--quiet", "--tags", "origin"], in: heron.checkout)
    let (end, text) = try kite.review("findings", "--raised")
    #expect(end == .exited(0), "\(text)")
    #expect(text.contains("one-gate review: kite raised 4 points, in "), "\(text)")
    let lines = text.split(separator: "\n").dropFirst().map(String.init)
    #expect(lines.count == 6, "\(text)")
    for (line, begins) in zip(
      lines,
      [
        "Of heron:", "- \(open) (open, raised ", "- \(mended) (mended \(mend) in 0.30.0, closed ",
        "- \(refused) (no-fault: Did not hold: a frame has a byte, closed ", "Of osprey:",
        "- \(its) (open, raised ",
      ])
    { #expect(line.hasPrefix(begins), "\(begins): \(line)") }
    // what was found then stands in the answer, and is told once that is closed too
    let answer = try #require(
      try kite.ids(of: "kite", "answer").first { try kite.written($0).contains(mended) })
    #expect(try kite.review("close", answer, "no-fault", "it had none").end == .exited(0))
    let after = try kite.review("findings", "--raised").text
    #expect(after.contains("- \(mended) (mended \(mend) in 0.30.0, closed "), "\(after)")
    let more = try kite.review("findings", "--raised", "--newest", "1")
    #expect(more.end == .exited(1), "\(more.text)")
    #expect(more.text.contains("takes no --raised"), "\(more.text)")
  }
}
