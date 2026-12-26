/// `one-gate running`: a line for each run of a gate on this machine, its process's number and its words, and nothing
/// where none runs, so that a program that waits for them looks for no process by a name of its own. A run of every step
/// on Linux has a second line, of the program in its container. One that is `--unattended` is the run it starts, whose lines
/// stand for both.
func gatesRunning() throws -> [String] {
  // not ps, which on macOS no program in a sandbox may start, as it is setuid root; -a takes in on macOS what started
  // this program, which a gate may be
  let words = ["pgrep", "-afl", " (test|reads)( |$)"]
  let (end, processes, errors) = try attempt(words)
  // what pgrep ends with where it finds none
  if end == .exited(1) { return [] }
  guard end == .exited(0) else {
    throw Refused(
      "the gates that run are not known, as \(named(words)) ended with \(end.whatHappened): \(why(errors)): run \(typedInAShell(words)) by "
        + "hand, which ends with 0 or 1 where it could look at the processes")
  }
  return gatesRunning(among: processes)
}

/// `processes` is a line for each, its number and its words. What starts a gate (a shell, strace, `one-gate test --all
/// --note --unattended`) is none; the former program's gates, whose words are the same, are, as both programs run on a
/// machine while its repositories move.
func gatesRunning(among processes: String) -> [String] {
  processes.split(separator: "\n").map { String($0.drop(while: \.isWhitespace)) }.filter { line in
    let words = line.split(separator: " ")
    guard words.count > 2, let program = words[1].split(separator: "/").last else { return false }
    return ["one-gate", formerProgram].contains(String(program))
      && ["test", "reads"].contains(words[2]) && !words.contains(Run.unattended[...])
  }
}
