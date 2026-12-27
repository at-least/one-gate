import Foundation

/// The process that traces another, as strace does each one it started. The kernel lets one process trace another at a
/// time, so what is traced can start no strace of its own.
package struct Tracer: CustomStringConvertible {
  let process: Int32
  /// Or why it is not read, as of a process that ended meanwhile.
  let name: Result<String, NotRead>

  package var description: String {
    switch name {
    case .success(let name): "process \(process) (\(name))"
    case .failure(let unread):
      "process \(process) (\(unread.path), which has its name, cannot be read: \(unread.why))"
    }
  }
}

/// The number of the process that traces the one whose /proc/<n>/status `text` is, nil where none does.
func tracer(inStatus text: String) throws -> Int32? {
  guard let said = text.firstMatch(of: /(?:^|\n)TracerPid:\s*([0-9]+)(?:\n|$)/),
    let process = Int32(said.1)
  else {
    throw Refused(
      "whether this process is traced is not known, as /proc/self/status has no line \"TracerPid: <number>\". The kernel "
        + "writes that line, so look at what stands in the place of /proc here, as a sandbox's may; it reads: \(text)"
    )
  }
  return process == 0 ? nil : process
}

/// `proc` is Linux's folder of the processes, and a test's in its place.
func tracer(_ process: Int32, namedIn proc: String) -> Tracer {
  // that it traces this one is known all the same, and its description says that the name was not read
  let name = Result { () throws(NotRead) in
    String(decoding: try bytes(ofFile: "\(proc)/\(process)/comm"), as: UTF8.self)
      .trimmingCharacters(in: .newlines)
  }
  return Tracer(process: process, name: name)
}

/// What traces this process, nil where nothing does, and on macOS, which has no strace.
package func tracerOfThisProcess() throws -> Tracer? {
  #if os(Linux)
    let status = try textOfAll(ofFile: "/proc/self/status")
    return try tracer(inStatus: status).map { process in
      tracer(process, namedIn: "/proc")
    }
  #else
    return nil
  #endif
}

/// Names a gate that something traces to all it starts, which are traced with it: its process number and its tracer's.
package let tracedGateVariable = "ONE_GATE_TRACED_GATE"

/// What the process `process`, run with `words` and traced by `tracer`, writes into `tracedGateVariable`, which holds
/// `given`; nil where that stays as it is. A gate that runs steps names itself, and one whose tracer an outer gate has
/// named leaves that. What starts gates of the same checkout (`one-gate test --all --note --unattended`) names none, or
/// they would take themselves for a test's and record passes under the tracer: whoever writes a new form of `test` that
/// starts such gates adds it to `asksForAnUnattendedRun`, by which alone the guard below tells such a form from one that
/// runs steps.
package func tracedGateToName(
  running words: [String], as process: Int32, tracedBy tracer: Tracer?, given: String?
) -> String? {
  guard let tracer, words.first == "test", !asksForAnUnattendedRun(words),
    !isNamed(by: given, tracer)
  else { return nil }
  return "\(process) \(tracer.process)"
}

/// Whether `given`, of `tracedGateVariable`, names a gate that `tracer` traces. One of another tracer is not the gate that
/// started this one under this tracer: a shell or a daemon that it left running still holds its name.
private func isNamed(by given: String?, _ tracer: Tracer) -> Bool {
  given?.split(separator: " ").last.map { $0 == "\(tracer.process)" } ?? false
}

/// What traces this gate, nil where nothing does, and where a gate that the same tracer traces started it, however many
/// programs stand between: it is then one that a test of that gate runs, in a repository of the test's own, whose record
/// the test asks about and no other run reads. So the tests of a gate pass in the traced run of `one-gate reads` too.
func tracerOfThisGate() throws -> Tracer? {
  guard let tracer = try tracerOfThisProcess() else { return nil }
  let given = environmentOfTheGate[tracedGateVariable]
  let isOfAnother = given?.split(separator: " ").first.map { $0 != "\(getpid())" } ?? false
  return isOfAnother && isNamed(by: given, tracer) ? nil : tracer
}

/// What was asked for could not be begun here, for what the machine or the process lacks: it ends with `couldNotRun`, which
/// says nothing of the commit.
struct NotBegun: Error, CustomStringConvertible {
  let description: String
}

/// A note tells others of a commit by a run, and one that is traced tells nothing sure of it. So it is asked before
/// anything runs, whether the steps would run in this process or in a container that docker's daemon starts.
func refuseANoteWhereTraced() throws {
  guard let tracer = try tracerOfThisGate() else { return }
  throw NotBegun(
    description:
      "one-gate test --all --note ran nothing and noted nothing: this process is traced by \(tracer), and what is noted on "
      + "a commit is to come from a run that nothing traces, as tests may skip or end otherwise under a tracer and a "
      + "step's time there is not its own: run it where nothing traces it")
}
