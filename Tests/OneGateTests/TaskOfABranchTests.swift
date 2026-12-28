import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Gives `work` the two ends of a pipe with a name, the one it reads from as standard input, and closes that one once it
/// is done. Only in a process of its own, as `movedToStandardInput` says.
private func withANamedPipe(_ work: (_ reader: Int32, _ writer: FileHandle) throws -> Void) throws {
  try inFolder { folder in
    let path = "\(folder)/pipe"
    try #require(unsafe mkfifo(path, 0o600) == 0)
    // without a wait for the writer, which is opened after it
    let opened = unsafe open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
    try #require(opened >= 0)
    let reader = try movedToStandardInput(opened)
    defer { close(reader) }
    let writer = unsafe open(path, O_WRONLY | O_CLOEXEC)
    try #require(writer >= 0)
    // recorded here, as an error thrown out of a process of its own ends it, and its words are lost
    do {
      try work(reader, FileHandle(fileDescriptor: writer, closeOnDealloc: true))
    } catch { Issue.record("\(String(describing: error))") }
  }
}

/// macOS's poll tells nothing of the end of such a pipe, so the command waited for ever for a task that had come whole. One
/// that waits again hangs the run, which the step's own bound ends and names.
@Test func aTaskFromAPipeWithANameIsReadToItsEnd() async {
  await #expect(processExitsWith: .success) {
    try withANamedPipe { reader, writer in
      try writer.write(contentsOf: Data("Add a kite.\n".utf8))
      try writer.close()
      let task = try taskOfABranch(from: reader) { Issue.record("\($0)") }
      #expect(task == Data("Add a kite.\n".utf8))
    }
  }
}

@Test func aPipeWithANameThatIsClosedWithNoByteIsAnEmptyTask() async {
  await #expect(processExitsWith: .success) {
    try withANamedPipe { reader, writer in
      try writer.close()
      let refused = #expect(throws: Refused.self) {
        try taskOfABranch(from: reader) { Issue.record("\($0)") }
      }
      #expect(
        refused?.description.hasPrefix("the task on standard input is empty") == true,
        "\(String(describing: refused))")
    }
  }
}

#if os(Linux)
  private let openFiles = __rlimit_resource_t(RLIMIT_NOFILE.rawValue)
#else
  private let openFiles = RLIMIT_NOFILE
#endif

/// The tests that run beside this one may hold some 2000 descriptors for a moment, and macOS's select refuses one of 1024
/// or more. In a process of its own, as the limit is the whole process's, and so are the descriptors that are held.
@Test func aTaskIsReadThoughTheNextDescriptorOpenedIsPast1023() async {
  await #expect(processExitsWith: .success) {
    var limit = rlimit()
    try #require(unsafe getrlimit(openFiles, &limit) == 0)
    limit.rlim_cur = 4096
    try #require(unsafe setrlimit(openFiles, &limit) == 0)
    let held = (0..<1024).map { _ in unsafe open("/dev/null", O_RDONLY | O_CLOEXEC) }
    try #require(!held.contains(-1))
    let last = try #require(held.last)
    try #require(last > 1023)
    try withANamedPipe { reader, writer in
      try writer.write(contentsOf: Data("Add a kite.\n".utf8))
      try writer.close()
      let task = try taskOfABranch(from: reader) { Issue.record("\($0)") }
      #expect(task == Data("Add a kite.\n".utf8))
    }
  }
}

/// The writer writes and closes only once that was said, so the end comes while it is waited for.
@Test func whatIsWaitedForIsSaidOnceWhereNothingComesAndTheTaskIsTakenThen() async {
  await #expect(processExitsWith: .success) {
    try withANamedPipe { reader, writer in
      var said: [Line] = []
      let task = try taskOfABranch(from: reader) { line in
        said.append(line)
        do {
          try writer.write(contentsOf: Data("Add a kite.\n".utf8))
          try writer.close()
        } catch { Issue.record("\(error)") }
      }
      #expect(task == Data("Add a kite.\n".utf8))
      #expect(
        said == [
          .passed(
            "one-gate review: waiting for the task on standard input, of which nothing came yet")
        ])
    }
  }
}
