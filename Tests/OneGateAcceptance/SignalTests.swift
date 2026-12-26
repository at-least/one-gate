import Foundation
import OneGate
import OneGateFixtures
import Testing

private struct Ended {
  let end: End
  let text: String
  /// The files of the passes recorded: a pass is of the program that gave it, so this one would not find it as its own.
  let records: [String]
}

/// A gate whose step `held/waits` is under way when the signal comes, its lines and its errors in one file.
private func ended(
  by word: String, first: [String] = [], stoppingAfter bound: Duration = programTimeBound
)
  throws -> Ended
{
  try inRepository(["a": "a"]) { folder in
    let (end, text) = try attemptInOneLog(
      first + [try besideTheTests("interrupted-gate"), "ended-by", word], in: folder,
      stoppingAfter: bound)
    return Ended(
      end: end, text: text, records: try recordsOfPasses(in: folder))
  }
}

@Test(arguments: [("INT", SIGINT), ("TERM", SIGTERM), ("HUP", SIGHUP)])
func aGateEndedByASignalSaysWhichWhoSentItWhereItWasAndWhatItDid(name: String, signal: Int32)
  throws
{
  let ran = try ended(by: name)
  #expect(ran.end == .exited(128 + signal))
  let lines = ran.text.split(separator: "\n").map(String.init)
  let came = try #require(lines.first { $0.hasPrefix("gate: SIG\(name), sent by ") }, "\(ran.text)")
  let sent = try #require(
    came.firstMatch(
      of: #/sent by process (\d+) \((.*)\), \d+ s into the step held/waits:/#), "\(came)")
  let script = "sh -c kill -\(name) $PPID; while :; do :; done"
  #expect(sent.output.2 == script)
  let last = try #require(lines.last)
  #expect(
    last.hasPrefix("gate: ended by SIG\(name), exit status \(128 + signal), "), "\(last)")
  #expect(
    last.contains(" s into the step held/waits. Ended: \(script) (process \(sent.output.1))."),
    "\(last)")
  let folder = try #require(lines.first { $0.hasPrefix("folder ") }).dropFirst("folder ".count)
  #expect(last.contains("Deleted: the folder \(folder)."), "\(last)")
  #expect(last.contains("Left: nothing it knows of."), "\(last)")
  #expect(last.hasSuffix("Recorded as passed: no step and no part."), "\(last)")
  #expect(!FileManager.default.fileExists(atPath: String(folder)))
  #expect(ran.records == [])
}

/// A script starts what it runs by `&` with SIGINT ignored, and nohup with SIGHUP, and a test run started so hands that on:
/// its gate takes the signal all the same, as else the program that sent it would spin until its bound.
@Test(arguments: [("INT", SIGINT), ("HUP", SIGHUP)])
func aGateOfARunThatWasStartedWithASignalIgnoredIsEndedByItAllTheSame(name: String, signal: Int32)
  throws
{
  let ran = try ended(
    by: name, first: ["sh", "-c", "trap '' \(name); exec \"$@\"", "sh"],
    stoppingAfter: .seconds(secondsUntilATestGivesUp))
  #expect(ran.end == .exited(128 + signal), "\(ran.text)")
  #expect(
    ran.text.contains("gate: ended by SIG\(name), exit status \(128 + signal), "), "\(ran.text)")
}

#if os(Linux)
  /// Each file asks for a hash by a program of its own, so the look takes time, and a whole run looks before its container.
  @Test func aSignalInTheLookAtThePinsBeforeTheContainerIsSaidWithIt() throws {
    try inRepository([
      "src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true")),
      "Package.swift": "// swift-tools-version: 6.2\n",
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n",
      "Package.resolved": #"{"originHash": "00", "pins": [], "version": 3}"#,
    ]) { folder in
      let bin = "\(folder)/../bin"
      try write(
        [
          "sha256sum": """
          #!/bin/sh
          case "$*" in *Package.swift) kill -TERM $PPID; sleep 900 ;; esac
          exec /usr/bin/sha256sum "$@"

          """
        ], in: bin)
      try makeExecutable("\(bin)/sha256sum")
      let path = "\(bin):\(ProcessInfo.processInfo.environment["PATH"] ?? "")"
      let ran = try oneGate("test", "--all", in: folder, environment: ["PATH": path])
      #expect(ran.end == .exited(128 + SIGTERM), "\(ran.log)")
      #expect(
        ran.log.contains(" s into the look at the Package.resolved files"),
        "\(ran.log)")
    }
  }
#endif

@Test func aGateThatEndsItselfSaysThatItSentTheSignal() throws {
  let ran = try ended(by: "itself")
  #expect(ran.end == .exited(128 + SIGTERM))
  #expect(
    ran.text.contains(
      #/gate: SIGTERM, which this gate sent itself, \d+ s into the step held/waits: /#),
    "\(ran.text)")
  #expect(ran.text.contains(" Ended: no program, as none ran. "), "\(ran.text)")
}

/// The gate outside a container reads the place of the one inside from the file, which a step's own gate would write over.
@Test func aGateInAContainerAloneSaysItsPlaceInTheFileGivenForIt() throws {
  try inRepository(["a": "a"]) { folder in
    let place = "\(folder)/../place"
    let (end, text) = try attemptInOneLog(
      [
        "env", "ONE_GATE_PLACE=\(place)", try besideTheTests("interrupted-gate"), "ended-by",
        "told",
      ],
      in: folder)
    #expect(end == .exited(128 + SIGTERM))
    #expect(text.contains("a program is given no place\n"), "\(text)")
    #expect(try String(contentsOfFile: place, encoding: .utf8) == "in the step held/waits")
  }
}

@Test func aSecondSignalIsSaidWithWhatItLeavesUndone() throws {
  let ran = try ended(by: "twice")
  #expect(ran.end == .signaled(SIGTERM))
  #expect(ran.text.contains("gate: SIGINT, sent by process "), "\(ran.text)")
  #expect(ran.text.contains(#/\ngate: SIGTERM after another signal, sent by process \d+ \(.*\),/#))
  #expect(ran.text.hasSuffix("its cleanup undone: what its steps made may be left"), "\(ran.text)")
  let lines = ran.text.split(separator: "\n")
  let left = try #require(lines.first { $0.hasPrefix("folder ") }).dropFirst("folder ".count)
  try FileManager.default.removeItem(atPath: String(left))
}

/// A program that ignores SIGPIPE, as one that reads the error of its writes does, still cleans up once the reader of the
/// gate's lines is gone: it is asked to end by a SIGTERM.
@Test func aProgramThatIgnoresSIGPIPECleansUpOnceTheGatesReaderIsGone() throws {
  try inRepository(["a": "a"]) { folder in
    // a short path for the program, as the last line tells its words, and cuts them where they are long
    let cleaned = "../cleaned"
    // the gate starts once the reader is gone
    let script = """
      {
        (trap '' PIPE; while echo x 2>/dev/null; do sleep 0.01; done)
        exec "$0" reader-gone "$1"
      } | true
      echo "${PIPESTATUS[0]}"
      """
    let (_, text) = try attemptInOneLog(
      ["bash", "-c", script, try besideTheTests("interrupted-gate"), cleaned], in: folder)
    #expect(text.hasSuffix("\n\(128 + SIGPIPE)"), "\(text)")
    #expect(text.contains("gate: ended by SIGPIPE, exit status 141, "), "\(text)")
    #expect(
      text.contains(#/ Ended: sh -c .* \(process \d+\)\. Deleted: /#), "\(text)")
    #expect(
      FileManager.default.fileExists(atPath: "\(folder)/\(cleaned)"), "\(text)")
  }
}

/// A signal that ends the git that reads origin's address is no answer that origin is elsewhere: the reading ends with
/// the signal's status, and says no pass, though the reader of its lines is gone.
@Test(arguments: [("PIPE", SIGPIPE), ("TERM", SIGTERM)])
func aSignalWhileOriginIsReadEndsThePrivateNameCheckWithNoPass(name: String, signal: Int32) throws {
  try inRepository(["a": "a"]) { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/.stand-ins", withIntermediateDirectories: true)
    let standIn = """
      #!/bin/sh
      case " $* " in *" remote.origin.url "*) kill -\(name) $PPID; while :; do :; done ;; esac
      exec /usr/bin/git "$@"

      """
    try write([".stand-ins/git": standIn], in: folder)
    try makeExecutable("\(folder)/.stand-ins/git")
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "private-names", "--commit", "HEAD"], in: folder,
      environment: .ofThisProcess(adding: ["PATH": "\(folder)/.stand-ins:/usr/bin:/bin"]))
    #expect(end == .exited(128 + signal), "\(text)")
    #expect(!text.contains("was looked for"), "\(text)")
  }
}

/// The place that a signal's line names, and those that wait for the run are told: a thread that ends takes no other's away.
@Test func threadsSideBySideAreEachInAPlaceOfTheirOwn() throws {
  let (end, text) = try attemptInOneLog([
    try besideTheTests("interrupted-gate"), "places-side-by-side",
  ])
  #expect(end == .exited(0), "\(text)")
  #expect(
    text.split(separator: "\n") == [
      "in the wait 2 in the check", "in the wait 2 in the check", "in the check", "after the check",
    ], "\(text)")
}

#if os(Linux)
  /// macOS has no /dev/full, to which a write ends as on a full disk.
  @Test func aRunWhoseLineIsLostToAFullDiskEndsAndRecordsNoPass() throws {
    try inRepository([
      "src/a": "1", "one-gate.json": describedGate(describedStep("unit", "cat src/a")),
    ]) { folder in
      let lost = try oneGate("test", in: folder, first: "exec >/dev/full")
      #expect(lost.end == .exited(128 + SIGTERM), "\(lost.log)")
      #expect(
        lost.log.contains(
          "gate: a line could not be written to standard output: No space left on device. The run ends here, "
        ),
        "\(lost.log)")
      let next = try oneGate("test", in: folder)
      #expect(next.end == .exited(0), "\(next.log)")
      #expect(!next.log.contains("src: unit skipped"), "\(next.log)")
    }
  }

  /// The step that failed is told on standard error, and why that line is lost on the other stream.
  @Test func aFailuresLineThatIsLostIsToldOnTheOtherStream() throws {
    try inRepository(["a": "a"]) { folder in
      let (end, text) = try attemptInOneLog(
        ["sh", "-c", "exec \"$0\" says 2>/dev/full", try besideTheTests("interrupted-gate")],
        in: folder)
      #expect(end == .exited(128 + SIGTERM), "\(text)")
      #expect(
        text.contains(
          #/standard error: No space left on device\. .* The line: said: fails failed/#),
        "\(text)")
    }
  }
#endif

/// The file tells the program that started the gate where it is: where that cannot be written it is said, and the run goes on.
@Test func aPlaceThatCannotBeWrittenForTheStarterIsSaid() throws {
  try inRepository(["a": "a"]) { folder in
    let file = "\(folder)/none/place"
    let (end, text) = try attemptInOneLog(
      // by env, as no program that this one starts is given the variable
      ["env", "ONE_GATE_PLACE=\(file)", try besideTheTests("interrupted-gate"), "says"], in: folder)
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains(#/gate: .*\/none\/place, by which .* No such file or directory/#),
      "\(text)")
  }
}
