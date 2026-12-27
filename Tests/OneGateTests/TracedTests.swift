import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func status(tracedBy process: String) -> String {
  "Name:\tcat\nPid:\t12\nPPid:\t7\nTracerPid:\t\(process)\nUid:\t1000\t1000\t1000\t1000\n"
}

@Test func theKernelsStatusOfAProcessTellsWhatTracesIt() throws {
  #expect(try tracer(inStatus: status(tracedBy: "0")) == nil)
  #expect(try tracer(inStatus: status(tracedBy: "4711")) == 4711)
  // one that says neither is no process that nothing traces
  #expect {
    try tracer(inStatus: "Name:\tcat\nPid:\t12\n")
  } throws: {
    "\($0)".hasPrefix(
      "whether this process is traced is not known, as /proc/self/status has no line \"TracerPid: ")
  }
  #expect("\(Tracer(process: 4711, name: .success("strace")))" == "process 4711 (strace)")
  let unread = NotRead(path: "/proc/4711/comm", why: "No such process", isGone: false)
  #expect(
    "\(Tracer(process: 4711, name: .failure(unread)))"
      == "process 4711 (/proc/4711/comm, which has its name, cannot be read: No such process)")
}

/// A gate that finds there the name of another one, traced by the same tracer, records its passes though it is traced, as
/// one that a test of that other gate starts does.
@Test func onlyAGateThatRunsStepsIsNamedAsTracedAndByItsTracer() {
  let tracer = Tracer(process: 4711, name: .success("strace"))
  func named(_ words: [String], by tracer: Tracer? = tracer, given: String? = nil) -> String? {
    tracedGateToName(running: words, as: 12, tracedBy: tracer, given: given)
  }
  #expect(named(["test"]) == "12 4711")
  #expect(named(["test", "--all", "--note"]) == "12 4711")
  #expect(named(["test"], by: nil) == nil)
  // a gate that a test of a traced one starts
  #expect(named(["test"], given: "7 4711") == nil)
  // what a gate of another tracer left running started it
  #expect(named(["test"], given: "7 99") == "12 4711")
  // it starts gates of the same checkout
  #expect(named(["test", "--all", "--note", Run.unattended]) == nil)
}

#if os(Linux)
  @Test func whyTheNameOfATracerIsNotReadIsSaid() throws {
    try inFolder { proc in
      let said = "\(tracer(4711, namedIn: proc))"
      #expect(
        said.hasPrefix("process 4711 (\(proc)/4711/comm, which has its name, cannot be read: "),
        "\(said)")
      #expect(said.contains("No such file or directory"), "\(said)")
    }
  }

  @Test(.startsAStrace) func theStatusOfAProcessThatStraceRunsTellsThatItIsTraced() throws {
    let own = ["cat", "/proc/self/status"]
    #expect(try tracer(inStatus: answer(own)) == nil)
    #expect(try tracer(inStatus: answer(["strace", "-f", "-o", "/dev/null"] + own)) != nil)
  }

  /// In a gate nothing traces the tests, so each that starts a strace runs there: a skip in every gate would pass
  /// unseen.
  @Test func aTestThatStartsAStraceIsSkippedInAProcessThatIsTracedAlone() async throws {
    let trait: ConditionTrait = .startsAStrace
    let isTraced =
      try tracer(inStatus: String(contentsOfFile: "/proc/self/status", encoding: .utf8)) != nil
    #expect(try await trait.evaluate() == !isTraced)
  }

  /// One without it fails, or passes for another cause, in the traced run of `one-gate reads` alone, which no gate of a
  /// commit is. A test that starts one through a function outside of it is not seen here.
  @Test func eachTestThatStartsAStraceIsSkippedWhereItIsTraced() throws {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
    let files = try #require(FileManager.default.enumerator(atPath: tests.path))
      .compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") }
    var starting = 0
    for file in files {
      let text = try String(contentsOf: tests.appending(path: file), encoding: .utf8)
      // from each line that begins with @Test to the next, which holds the whole of one: a fixture's text may hold the
      // word further in; the pattern is written so that it does not match itself
      for test in text.split(separator: /\n *@Test/).dropFirst()
      where test.contains(/oneGate\(\s*"reads"|one-gate"\)?,\s*"reads"|[\["]strace",\s*"-/) {
        starting += 1
        #expect(
          test.hasPrefix("(.startsAStrace"),
          "\(file): write @Test(.startsAStrace), of Tests/Fixtures/Traced.swift: \(test.prefix(90))"
        )
      }
    }
    #expect(
      starting > 1, "of the tests that start a strace, only \(starting) was found: mend the pattern"
    )
  }
#endif
