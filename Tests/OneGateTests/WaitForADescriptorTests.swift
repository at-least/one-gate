import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

/// Far longer than a wait that ends takes: one that does not end by itself is an error by it, and hangs no run.
private let limit = Duration.seconds(30)

/// `end` moved to standard input, as the program gives a wait a standard stream alone: macOS's select refuses a descriptor
/// of 1024 or more, and the tests that run beside may hold so many that the next one opened is past that. Only in a process
/// of its own (`processExitsWith`), whose standard input no other test has.
func movedToStandardInput(_ end: Int32) throws -> Int32 {
  // by a name, as #require cannot take apart a comparison of ExitTest, which is not copied
  let isOfItsOwn = ExitTest.current != nil
  try #require(isOfItsOwn, "call it in a process of its own, by processExitsWith")
  // standard input is open, so `end` is another descriptor, and closing it leaves the one that was moved
  try #require(end != STDIN_FILENO)
  try #require(dup2(end, STDIN_FILENO) == STDIN_FILENO)
  close(end)
  return STDIN_FILENO
}

/// The two ends of a pipe that waits for nothing, with a name in `folder` or with none. The end that is waited at, to read
/// its bytes or to find room in it, is standard input.
private func pipe(
  withAName: Bool, in folder: String, for awaited: WaitedFor
) throws -> (reader: Int32, writer: Int32) {
  func ends(_ reader: Int32, _ writer: Int32) throws -> (reader: Int32, writer: Int32) {
    switch awaited {
    case .bytes: (try movedToStandardInput(reader), writer)
    case .room: (reader, try movedToStandardInput(writer))
    }
  }
  if withAName {
    let path = "\(folder)/pipe"
    try #require(unsafe mkfifo(path, 0o600) == 0)
    let reader = unsafe open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
    let writer = unsafe open(path, O_WRONLY | O_NONBLOCK | O_CLOEXEC)
    try #require(reader >= 0)
    try #require(writer >= 0)
    return try ends(reader, writer)
  }
  var both: [Int32] = [0, 0]
  try #require(unsafe Foundation.pipe(&both) == 0)
  for end in both {
    try #require(fcntl(end, F_SETFL, O_NONBLOCK) == 0)
    try #require(fcntl(end, F_SETFD, FD_CLOEXEC) == 0)
  }
  return try ends(both[0], both[1])
}

@Test(arguments: [true, false])
func aWaitForBytesEndsAsTheyComeAndAsTheWriterIsGone(withAName: Bool) async {
  await #expect(processExitsWith: .success) { [withAName] in
    try inFolder { folder in
      let (reader, writer) = try pipe(withAName: withAName, in: folder, for: .bytes)
      defer { close(reader) }
      #expect(wait(for: .bytes, at: reader, upTo: .milliseconds(1)) == .notYet)
      try #require(unsafe write(writer, "a", 1) == 1)
      #expect(wait(for: .bytes, at: reader, upTo: limit) == .ready)
      var byte: UInt8 = 0
      try #require(unsafe read(reader, &byte, 1) == 1)
      #expect(wait(for: .bytes, at: reader, upTo: .milliseconds(1)) == .notYet)
      close(writer)
      #expect(wait(for: .bytes, at: reader, upTo: limit) == .ready)
      #expect(unsafe read(reader, &byte, 1) == 0)
    }
  }
}

/// A line of the gate's waits so for whoever reads it, with no limit: one that was gone held the run for ever on macOS.
@Test(arguments: [true, false])
func aWaitForRoomEndsAsItComesAndAsTheReaderIsGone(withAName: Bool) async {
  await #expect(processExitsWith: .success) { [withAName] in
    try inFolder { folder in
      let (reader, writer) = try pipe(withAName: withAName, in: folder, for: .room)
      defer { close(writer) }
      #expect(wait(for: .room, at: writer, upTo: limit) == .ready)
      var block = [UInt8](repeating: 0, count: 4096)
      while unsafe write(writer, block, block.count) > 0 {}
      #expect(wait(for: .room, at: writer, upTo: .milliseconds(1)) == .notYet)
      while unsafe read(reader, &block, block.count) > 0 {}
      #expect(wait(for: .room, at: writer, upTo: limit) == .ready)
      while unsafe write(writer, block, block.count) > 0 {}
      close(reader)
      #expect(wait(for: .room, at: writer, upTo: limit) == .ready)
    }
  }
}

@Test func aDescriptorThatIsNoneIsRefusedAndNotWaitedFor() {
  #expect(wait(for: .bytes, at: -1, upTo: limit) == .refused(EBADF))
}

/// As what is left of a time that has passed may be: select takes no such time.
@Test func aWaitForATimeThatIsBelowNoneIsOverAndNotRefused() async {
  await #expect(processExitsWith: .success) {
    try inFolder { folder in
      let (reader, writer) = try pipe(withAName: false, in: folder, for: .bytes)
      defer {
        close(reader)
        close(writer)
      }
      #expect(wait(for: .bytes, at: reader, upTo: .milliseconds(-1)) == .notYet)
      try #require(unsafe write(writer, "a", 1) == 1)
      #expect(wait(for: .bytes, at: reader, upTo: .seconds(-1)) == .ready)
    }
  }
}
