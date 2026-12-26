import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The most memory the reading of strace's log held, in bytes, of a log whose lines, each of a kind that a step of
/// thousands of programs writes again and again, are there `times` times.
private func memoryHeld(ofALogOf times: Int) throws -> Int {
  try inFolder { folder in
    let lines = #"""
      12 5.1 openat(AT_FDCWD</r>, "a", O_RDONLY|O_CLOEXEC) = 3</r/a>
      13 5.2 openat(AT_FDCWD</r/src>, "b", O_RDONLY|O_CLOEXEC) = 3</r/src/b>
      13 5.3 openat(AT_FDCWD</r/src>, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC) = 3</etc/ld.so.cache>
      13 5.4 openat(AT_FDCWD</r>, ".build/product", O_RDWR|O_CREAT|O_CLOEXEC, 0644) = 4</r/.build/product>
      13 5.5 openat(AT_FDCWD</r>, ".build/written", O_WRONLY|O_CREAT|O_CLOEXEC, 0644) = 4</r/.build/written>
      13 5.6 execve("/r/.build/cat", ["cat", "a", "src/b"], 0x7ffd84ce7c80 /* 46 vars */) = 0

      """#
    let log = "\(folder)/log"
    // by the disk, as a log made here whole would be this process's memory
    let block = String(repeating: lines, count: 1000)
    try Data("11 1.0 vfork() = 12\n12 1.1 vfork() = 13\n".utf8).write(to: URL(fileURLWithPath: log))
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: log))
    try file.seekToEnd()
    for _ in 0..<(times / 1000) { try file.write(contentsOf: Data(block.utf8)) }
    try file.close()
    let ran = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "log-of-strace", log, "a", "none", "src/b"],
      in: folder)
    let text = ran.log
    try #require(ran.end == .exited(0), "\(text)")
    let parts = text.components(separatedBy: "held at most ")
    try #require(parts.count == 2, "\(text)")
    try #require(parts[0] == "a\nsrc/b\n")
    return try #require(Int(parts[1].trimmingCharacters(in: .newlines)), "\(text)")
  }
}

/// How long the log of a step is, nothing bounds: of two, the one of 100 MB more is to cost less than a tenth of that.
@Test func theMemoryOfReadingStracesLogDoesNotFollowItsLength() throws {
  let short = try memoryHeld(ofALogOf: 1000)
  let long = try memoryHeld(ofALogOf: 180_000)
  #expect(long - short < 10_000_000, "\(short) bytes, then \(long)")
}
