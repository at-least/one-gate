import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The most memory held, in bytes, by what tells the end of a run whose log has `blocks` of a megabyte between the first
/// line of an early failure and its last lines.
private func memoryHeld(ofALogOf blocks: Int) throws -> Int {
  try inFolder { folder in
    let log = "\(folder)/log"
    let early = "p: early failed after 3s: all it printed: /a/file"
    try Data("\(early)\n".utf8).write(to: URL(fileURLWithPath: log))
    // by the disk, as a log made here whole would be this process's memory
    let block = Data(
      String(repeating: String(repeating: "a", count: 1023) + "\n", count: 1024).utf8)
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: log))
    try file.seekToEnd()
    for _ in 0..<blocks { try file.write(contentsOf: block) }
    try file.write(contentsOf: Data("the cause\ngate: the last line\n".utf8))
    try file.close()
    let ran = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "output-told", log], in: folder)
    let text = ran.log
    try #require(ran.end == .exited(0), "\(ran.end)")
    try #require(
      text.contains("\n\(early)\n(what it printed before this is left out)\n"), "\(text)")
    try #require(text.contains("\nthe cause\ngate: the last line\n"), "\(text)")
    try #require(text.contains("no step it names"), "\(text)")
    let held = try #require(text.components(separatedBy: "held at most ").last)
    return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(text)")
  }
}

/// A run prints for hours, and nothing bounds that: of two logs, the one of 100 MB more is to cost less than a tenth of
/// that.
@Test func theMemoryOfTellingARunsEndDoesNotFollowItsLog() throws {
  let short = try memoryHeld(ofALogOf: 1)
  let long = try memoryHeld(ofALogOf: 101)
  #expect(long - short < 10_000_000, "\(short) bytes, then \(long)")
}

/// What a reviewer writes in found/ is bounded by nothing but the disk. A point's file is read up to its bound and no
/// further: of two files past it, the one of 256 MB more costs less than a twentieth of that.
@Test func theMemoryOfAPointsFileDoesNotFollowWhatItsReviewerWrote() throws {
  func held(ofAFileOf bytes: UInt64) throws -> Int {
    try inFolder { folder in
      try write(["1.md": "# One\n"], in: folder)
      // a sparse one, which takes no room on the disk
      let file = try FileHandle(forWritingTo: URL(fileURLWithPath: "\(folder)/1.md"))
      try file.truncate(atOffset: bytes)
      try file.close()
      let text = try answer([
        try besideTheTests("interrupted-gate"), "found-by-a-reviewer", folder, "1",
      ])
      try #require(
        text.contains(" past the 1048576 "), "\(text)")
      let held = try #require(text.components(separatedBy: "held at most ").last)
      return try #require(Int(held), "\(text)")
    }
  }
  let (short, long) = (try held(ofAFileOf: 2 << 20), try held(ofAFileOf: 258 << 20))
  #expect(long - short < 12_000_000, "\(short) bytes, then \(long)")
}

/// Two sparse files take no room on the disk, and the sum of their sizes is past the largest Int, which ends a program. The
/// folder of their point is left out as any other past its bound is.
@Test(
  .enabled(
    if: isLinux,
    "APFS takes no file past 2^55 - 1 bytes, so two have no such sum, and more of them would show nothing, as the reader stops at the first file past its bound and adds up no sizes; the gate on Linux runs it"
  ))
func twoProofsWhoseSizesHaveNoSumEndNoProgram() throws {
  // of the file systems of a Linux machine the one in memory takes a file so large
  let found = "/dev/shm/found-\(UUID().uuidString)"
  try write(["1.md": "# One\n", "1/a": "", "1/b": ""], in: found)
  defer { try? FileManager.default.removeItem(atPath: found) }
  for name in ["a", "b"] {
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: "\(found)/1/\(name)"))
    try file.truncate(atOffset: 5_000_000_000_000_000_000)
    try file.close()
  }
  let (end, text) = try attemptInOneLog([
    try besideTheTests("interrupted-gate"), "found-by-a-reviewer", found, "1",
  ])
  #expect(end == .exited(0), "\(text)")
  #expect(
    text.hasPrefix(
      "1 points, 0 proofs\nfound/1/, which holds more than the 1048576 bytes "),
    "\(text)")
}

/// Makes `count` empty files in `folder`, which stands, by names of 200 bytes.
private func makeFiles(_ count: Int, in folder: String) throws {
  let long = String(repeating: "n", count: 190)
  for number in 0..<count {
    let file = unsafe open(
      "\(folder)/\(long)\(1_000_000 + number)", O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
    guard file >= 0 else { throw Refused("no file \(number) could be made: \(errno)") }
    close(file)
  }
}

/// The most memory held, in bytes, by what reads `found`, whose reviewer raised so many points or was cut short, and what it
/// said before that.
private func memoryHeld(byReading found: String, raised: Int?) throws -> (bytes: Int, said: String)
{
  let text = try answer(
    [try besideTheTests("interrupted-gate"), "found-by-a-reviewer", found]
      + (raised.map { ["\($0)"] } ?? []))
  let parts = text.components(separatedBy: "held at most ")
  let held = try #require(parts.last)
  return (try #require(Int(held), "\(text.suffix(2000))"), parts[0])
}

/// Nor does anything bound how many files a reviewer makes, in found/ or beside a point: of two folders the one of 100,000
/// names more, each of 200 bytes, costs less than half of what its names are.
@Test(arguments: [
  ("", " things more of found/, "), ("1/", " files and folders "),
  ("1/deep/", " files and folders "),
])
func theMemoryOfAnAnswerDoesNotFollowHowManyFilesItsReviewerMade(in place: String, said: String)
  throws
{
  func held(files count: Int) throws -> Int {
    try inFolder { folder in
      try write(["1.md": "# One\n", "\(place)first": ""], in: folder)
      try makeFiles(count, in: "\(folder)/\(place)")
      let held = try memoryHeld(byReading: folder, raised: 1)
      // the point stands, whatever is beside it
      try #require(held.said.hasPrefix("1 points, 0 proofs\n"), "\(held.said.prefix(2000))")
      try #require(held.said.contains(said), "\(held.said.suffix(2000))")
      return held.bytes
    }
  }
  let (few, many) = (try held(files: 2_000), try held(files: 102_000))
  #expect(many - few < 10_000_000, "\(few) bytes, then \(many)")
}

/// The most memory held by what reads a found/ of `count` points, each of which `making` writes there, and what it said.
private func memoryHeld(
  ofPoints count: Int, making: (_ folder: String, _ number: Int) throws -> Void
) throws -> (bytes: Int, said: String) {
  try inFolder { folder in
    for number in 1...count { try making(folder, number) }
    return try memoryHeld(byReading: folder, raised: nil)
  }
}

/// The bounds are of all points together: of two reviews the one of more points, each with a file of a megabyte or with many
/// proofs, costs little more, and what is lost by a bound is named by its point.
@Test(arguments: [true, false])
func theMemoryOfAnAnswerDoesNotFollowHowManyPointsItsReviewerWrote(byTexts: Bool) throws {
  func held(points count: Int) throws -> Int {
    let large = "# A point\n" + String(repeating: "x", count: 1_000_000)
    let nested = Array(repeating: String(repeating: "d", count: 200), count: 2).joined(
      separator: "/")
    let held = try memoryHeld(ofPoints: count) { folder, number in
      try write(["\(number).md": byTexts ? large : "# A point\n"], in: folder)
      if byTexts { return }
      // nearly all the files that are taken, at paths of 600 bytes: what is kept of them for each point would show
      try FileManager.default.createDirectory(
        atPath: "\(folder)/\(number)/\(nested)", withIntermediateDirectories: true)
      try makeFiles(990, in: "\(folder)/\(number)/\(nested)")
    }
    #expect(
      held.said.hasPrefix(byTexts ? "4 points, " : "\(count) points, 990 proofs\n"), "\(held.said)"
    )
    let lost =
      byTexts
      ? "found/\(count).md, with which the files of all points "
      : "found/\(count)/, with which the proofs of all points would be more than the 1000 files and folders "
    #expect(held.said.contains(lost), "\(held.said)")
    return held.bytes
  }
  let (few, many) = (try held(points: 5), try held(points: 60))
  #expect(many - few < 20_000_000, "\(few) bytes, then \(many)")
}

/// The memory of an answer does not follow how many points have proofs at long paths either: each point here is past the
/// bound of all proofs' paths by itself.
@Test(.makesPathsOfProofsPastTheirBound)
func theMemoryOfAnAnswerDoesNotFollowHowManyPointsHaveProofsAtLongPaths() throws {
  // a path of 3.2 kB below the point's folder
  let deep = Array(repeating: String(repeating: "d", count: 200), count: 15).joined(separator: "/")
  func held(points count: Int) throws -> Int {
    let held = try memoryHeld(ofPoints: count) { folder, number in
      try write(["\(number).md": "# A point\n"], in: folder)
      try FileManager.default.createDirectory(
        atPath: "\(folder)/\(number)/\(deep)", withIntermediateDirectories: true)
      try makeFiles(500, in: "\(folder)/\(number)/\(deep)")
    }
    #expect(held.said.hasPrefix("\(count) points, 0 proofs\n"), "\(held.said)")
    #expect(
      held.said.contains("found/\(count)/, with which the paths of all points' proofs "),
      "\(held.said)")
    return held.bytes
  }
  let (few, many) = (try held(points: 5), try held(points: 60))
  #expect(many - few < 20_000_000, "\(few) bytes, then \(many)")
}
