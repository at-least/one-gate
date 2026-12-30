import Foundation
import OneGate
import OneGateFixtures
import Testing

/// How a run of the one part ended, what it said, and all the program of its step printed, by the file its refusal names.
private func refusedAndKept(in folder: String) throws -> (end: End, said: String, kept: String) {
  let ran = try attemptInOneLog([try besideTheTests("one-gate"), "test", "p"], in: folder)
  let said = ran.log
  let file = try #require(said.firstMatch(of: /all it printed: (\S+)/), "\(said)").output.1
  defer { try? FileManager.default.removeItem(atPath: String(file)) }
  return (ran.end, said, try String(contentsOfFile: String(file), encoding: .utf8))
}

/// A program of many threads and of children that hold its output, which writes issues of several lines on both of its
/// streams in pieces of odd lengths, and ends with 1 while a last child, which began once they were done, writes on. It takes turns by a lock's file, as a
/// line that two writers tear is torn before anyone reads it.
private let writesOnBothStreams = """
  import fcntl, os, sys, threading, time

  def write_messages(process, thread):
      lock = os.open("lock", os.O_CREAT | os.O_RDWR)
      for n in range(40):
          name = f"{process}-{thread}-{n}"
          message = (f"✘ Test t{name}() recorded an issue at 界.swift:1:1: Issue recorded\\n"
                     f"↳ words of {name}\\n  more of {name} {'界' * (n % 7)}\\n✘ Test t{name}() failed\\n").encode()
          fcntl.flock(lock, fcntl.LOCK_EX)
          at, length = 0, 1 + 2 * ((process + thread + n) % 40)
          while at < len(message):
              at += os.write(1 + n % 2, message[at:at + length])
          fcntl.flock(lock, fcntl.LOCK_UN)

  def write_by_threads(process):
      threads = [threading.Thread(target=write_messages, args=(process, t)) for t in range(4)]
      for thread in threads: thread.start()
      for thread in threads: thread.join()

  if os.fork() == 0:
      while not os.path.exists("written"): time.sleep(0.01)
      for n in range(100000):
          os.write(2, f"late {n}\\n".encode())
          open("late", "w").close()
          time.sleep(0.001)
      os._exit(0)
  children = []
  for process in range(1, 4):
      child = os.fork()
      if child == 0:
          write_by_threads(process)
          os._exit(0)
      children.append(child)
  write_by_threads(0)
  for child in children: os.waitpid(child, 0)
  open("written", "w").close()
  while not os.path.exists("late"): time.sleep(0.01)
  os._exit(1)
  """

/// What a step's program printed is kept whole: read once the program and all it started have ended, and not cut, folded or
/// masked in the file, as it is in the refusal.
@Test func eachLineOfAStepsProgramIsKeptOnceWhoeverWroteIt() throws {
  try inRepository([
    ".gitignore": "/late\n/lock\n/written\n", "writes.py": writesOnBothStreams,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p", "steps": [{"step": "writes",
      "run": ["python3", "writes.py"], "stops-when-silent": 600, "reads": ["writes.py"], "fix": "f"}]}]}
    """,
  ]) { folder in
    let (end, said, kept) = try refusedAndKept(in: folder)
    #expect(end == .exited(1), "\(said)")
    let lines = kept.split(separator: "\n").map(String.init)
    let late = lines.filter { $0.hasPrefix("late ") }
    #expect(!late.isEmpty)
    #expect(late == late.indices.map { "late \($0)" })
    let ofMessages = lines.dropLast(late.count)
    var wanted: Set<String> = []
    for process in 0..<4 {
      for thread in 0..<4 {
        for n in 0..<40 {
          let name = "\(process)-\(thread)-\(n)"
          wanted.formUnion([
            "✘ Test t\(name)() recorded an issue at 界.swift:1:1: Issue recorded",
            "↳ words of \(name)", "  more of \(name) \(String(repeating: "界", count: n % 7))",
            "✘ Test t\(name)() failed",
          ])
        }
      }
    }
    #expect(ofMessages.count == wanted.count)
    #expect(Set(ofMessages) == wanted)
  }
}

/// The two ways by which `swift test` loses words of its tests, each made to happen: it drops a piece it reads that ends
/// within a character, as one of these does whatever stands before them, since 4096 bytes are no multiple of three; and a
/// program that a test starts sets O_NONBLOCK on the errors of the tests' process, whose writes then fail while the pipe
/// is full, as it is once swift test stands still.
@Test func theWordsThatSwiftTestLosesAreToldOfTheTestThatFailed() throws {
  let long = String(repeating: "界", count: 6000)
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "Kite", targets: [.testTarget(name: "KiteTests"), .testTarget(name: "OtherTests")])
    """,
    "Tests/OtherTests/OtherTests.swift": """
    import Testing

    @Test(arguments: [1, 2]) func cut(n: Int) {
      if n == 2 { Issue.record(Comment(rawValue: "all of " + String(repeating: "界", count: 6000))) }
    }
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Foundation
    import Testing

    @Test func isNotWritten() throws {
      let perl = Process()
      perl.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
      perl.arguments = [
        "-MFcntl", "-e", "fcntl(STDERR, F_SETFL, O_NONBLOCK | fcntl(STDERR, F_GETFL, 0)) or die",
      ]
      try perl.run()
      perl.waitUntilExit()
      kill(getppid(), SIGSTOP)
      defer { kill(getppid(), SIGCONT) }
      let filler = Array("filler\\n".utf8)
      // again after a while, as swift test may read once more before it stands still
      for _ in 1...5 {
        while write(2, filler, filler.count) > 0 {}
        Thread.sleep(forTimeInterval: 0.05)
      }
      Issue.record("the kite is no bird")
    }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "swift-test": {"package": "."}, "stops-after-each-test": 60, "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let (end, said, kept) = try refusedAndKept(in: folder)
    #expect(end == .exited(1), "\(said)")
    // the plants hold: where a later Swift prints these, what stands here is to be looked at anew
    #expect(!kept.contains("the kite is no bird"))
    #expect(!kept.contains(long))
    #expect(
      said.contains(
        /✘ Test KiteTests\.isNotWritten\(\) recorded an issue: KiteTests\.swift:\d+:\d+: Issue recorded\nthe kite is no bird\n/
      ), "\(said)")
    #expect(
      said.contains("✘ Test OtherTests.cut(n:) recorded an issue: OtherTests.swift:4:"), "\(said)")
    #expect(said.contains("all of \(long)"), "\(said)")
  }
}

/// A run that passed, of which swift test drops the last piece, with the end of a test that left itself out and the run's
/// last line: it stands still until the process of the tests has ended, and reads 4096 bytes at once then. Both of its
/// pieces hold bytes of what is planted, each of which is a character's inner byte alone, wherever the piece begins.
@Test func aRunThatPassedPassesThoughSwiftTestDropsItsLastLines() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Foundation
    import Testing

    /// Closed as this process ends, and not before.
    private let untilTheEnd = Pipe()

    /// The state ps shows of each thread of the process; macOS stops them as one.
    private func states(of process: pid_t) throws -> [Substring] {
      #if os(Linux)
        let ofThreads = ["-L"]
      #else
        let ofThreads: [String] = []
      #endif
      let ps = Process()
      ps.executableURL = URL(fileURLWithPath: "/bin/ps")
      ps.arguments = ofThreads + ["-o", "stat=", "-p", "\\(process)"]
      let printed = Pipe()
      ps.standardOutput = printed
      try ps.run()
      let shown = String(decoding: printed.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      ps.waitUntilExit()
      return shown.split(separator: "\\n")
    }

    /// A thread that is stopped is `t` where it is traced, and `T` else.
    private func standStill(_ states: [Substring]) -> Bool {
      !states.isEmpty && states.allSatisfy { $0.hasPrefix("T") || $0.hasPrefix("t") }
    }

    @Suite(.serialized) struct InTurn {
      @Test func flies() {}
      @Test func leavesItselfOut() throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "cat >/dev/null; kill -CONT \\(getppid())"]
        shell.standardInput = untilTheEnd
        shell.standardOutput = FileHandle.nullDevice
        shell.standardError = FileHandle.nullDevice
        try shell.run()
        kill(getppid(), SIGSTOP)
        // kill returns before each of its threads stands still, and one that does not would read what is planted
        let limit = ContinuousClock.now + .seconds(\(secondsUntilATestGivesUp))
        var seen = try states(of: getppid())
        while !standStill(seen), ContinuousClock.now < limit { seen = try states(of: getppid()) }
        try #require(standStill(seen), "swift test did not stand still, its threads in the states \\(seen)")
        let text = [UInt8](repeating: 0x95, count: 4200) + Array("\\n".utf8)
        #expect(write(2, text, text.count) == text.count)
        try Test.cancel("no server")
      }
    }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "swift-test": {"package": "."}, "stops-after-each-test": 60, "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let ran = try attemptInOneLog([try besideTheTests("one-gate"), "test", "p"], in: folder)
    let said = ran.log
    #expect(ran.end == .exited(0), "\(said)")
    #expect(
      said.contains(
        "p: unit: 2 tests ran, as swift test list lists them, 1 of them skipped: "
          + "KiteTests.InTurn/leavesItselfOut() (the reason given: no server)"), "\(said)")
    // the plant holds: where a later Swift prints these, what stands here is to be looked at anew
    let alone = try attemptInOneLog(["swift", "test", "--skip-build"], in: folder)
    #expect(alone.end == .exited(0))
    #expect(!alone.log.contains("Test run with"), "\(alone.log)")
    #expect(!alone.log.contains("no server"), "\(alone.log)")
  }
}
