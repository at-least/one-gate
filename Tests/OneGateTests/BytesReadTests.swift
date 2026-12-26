import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What `reading` makes of the lines that a git of the shell's lines `script` prints, each given to `isRead` first.
private func lines(
  of script: String, stoppingAfter bound: Duration = .seconds(600),
  clock: @escaping ClockOfBounds = { .now },
  isRead: (String) throws -> Void = { _ in }
) throws -> [String] {
  try inFolder { folder in
    let git = "\(folder)/git"
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: URL(fileURLWithPath: git))
    try makeExecutable(git)
    return try reading(whatIsPrintedBy: [git], in: folder, stoppingAfter: bound, clock: clock) {
      bytes in
      var lines: [String] = []
      while let line = try bytes.part(endedBy: UInt8(ascii: "\n")) {
        lines.append(String(decoding: line, as: UTF8.self))
        try isRead(lines.last ?? "")
      }
      return lines
    }
  }
}

/// As the git of a partial clone does whose origin takes the connection and then says nothing.
@Test(arguments: ["", "echo a line; "])
func aProgramThatSaysNothingMoreIsStoppedAtItsBoundWhileItsOutputIsRead(first: String) throws {
  let refused = try #require(throws: Refused.self) {
    try lines(of: "\(first)exec sleep 900", stoppingAfter: .seconds(1))
  }
  #expect(refused.end == .pastItsBound(of: 1), "\(refused)")
}

/// What it prints is read to the bound, whether its reader takes it or gave up at the first line.
@Test(arguments: [false, true])
func aProgramThatPrintsOnAndOnIsStoppedAtItsBound(readerGivesUp: Bool) throws {
  let refused = try #require(throws: Refused.self) {
    try inFolder { folder in
      try reading(whatIsPrintedBy: ["yes"], in: folder, stoppingAfter: .seconds(1)) { bytes in
        while let line = try bytes.part(endedBy: UInt8(ascii: "\n")) {
          if readerGivesUp { throw Refused("not to be read: \(line)") }
        }
      }
    }
  }
  #expect(refused.end == .pastItsBound(of: 1), "\(refused)")
}

/// The pipe stands open until the program has ended: closed at the bound, before that, a program that writes then is ended by
/// SIGPIPE, and the refusal may name that signal and no bound. The program here writes as it is asked to end, and its bound
/// runs out once it says that it is set to do so, however long the machine takes to come there.
@Test func aProgramCanWriteUntilItHasEndedAtItsBound() throws {
  try inFolder { folder in
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let start = ContinuousClock.now
    let refused = try #require(throws: Refused.self) {
      try lines(
        of: "trap 'echo b && echo went >\(folder)/written; exit 0' TERM\n"
          + ": >\(folder)/set; echo a; while :; do sleep 0.1; done", stoppingAfter: .seconds(60),
        clock: {
          FileManager.default.fileExists(atPath: "\(folder)/set") ? start + .seconds(120) : start
        })
    }
    #expect(refused.end == .pastItsBound(of: 60), "\(refused)")
    #expect(FileManager.default.fileExists(atPath: "\(folder)/written"))
  }
}

/// A line that its reader cannot read may be half of one, as the program was ended within it: what ended it is told then, and
/// the reader's own words only of a program that ended well. The bytes past the line are more than a pipe holds.
@Test(
  arguments: [
    ("printf 'half a li'; kill -9 $$", .signaled(SIGKILL)),
    ("echo a line; head -c 1000000 /dev/zero; exit 3", .exited(3)),
    ("echo a line; head -c 1000000 /dev/zero", nil),
  ] as [(String, End?)])
func theEndOfAProgramIsToldInPlaceOfWhatItsReaderSays(script: String, end: End?) throws {
  let refused = try #require(throws: Refused.self) {
    try lines(of: script, isRead: { line in throw Refused("not to be read: \(line)") })
  }
  #expect(refused.end == end, "\(refused)")
  #expect(refused.description.hasPrefix("not to be read: ") == (end == nil), "\(refused)")
}
