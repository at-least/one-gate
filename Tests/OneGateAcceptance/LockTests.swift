import Foundation
import OneGate
import OneGateFixtures
import Testing

/// A program that holds the lock of a gate until it is told to let go.
private struct Holder: ~Copyable {
  let program: Running
  let process: Int32
  /// The file that tells it.
  let letGo: String
}

/// Given once it holds the lock of the gate `name`. Its command is `holding(name)` and then `words`, wherever the checkout and
/// `folder` lie, as the command that a line tells is cut: its first word and the two files it is given are no paths.
private func aHolder(of name: String, in folder: String, words: [String] = []) throws -> Holder {
  let program = try Running(
    [
      "bash", "-c", #"exec -a interrupted-gate "$0" "$@""#, try besideTheTests("interrupted-gate"),
      "holds-lock", name, "ready", "let-go",
    ] + words, in: folder, output: .ofThisProcess, errors: .ofThisProcess)
  let ready = "\(folder)/ready"
  try wait { FileManager.default.fileExists(atPath: ready) }
  return Holder(
    program: program, process: try #require(Int32(said(in: ready))), letGo: "\(folder)/let-go")
}

private func holding(_ name: String) -> String {
  "interrupted-gate holds-lock \(name) ready let-go"
}

private func text(_ line: Line) -> String {
  switch line {
  case .passed(let text), .failed(let text): text
  }
}

private let notSaid = "what holds it has not said who it is, "

/// The holder lets go once it was named a second time, and the minute between two lines is a moment here.
@Test func whoeverWaitsIsToldWhoHoldsTheLockAtOnceAndAsTheWaitGoesOn() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { folder in
    let holder = try aHolder(of: name, in: folder)
    let (letGo, process) = (holder.letGo, holder.process)
    var lines: [String] = []
    try holdTheGateLock(named: name, givingWay: false, sayingEach: .milliseconds(1)) {
      lines.append(text($0))
      if lines.count == 2 {
        _ = FileManager.default.createFile(atPath: letGo, contents: nil)
      }
    }
    #expect(try holder.program.wait() == .exited(0))
    let (first, later) = (try #require(lines.first), try #require(lines.dropFirst().first))
    #expect(first.hasPrefix("one-gate: waiting for the lock of the gate \(name) (/"), "\(first)")
    #expect(first.contains("/\(name).lock): held since 2"), "\(first)")
    #expect(
      first.contains(
        ". A bound that this run's caller set for it goes on meanwhile, this wait counted in it"),
      "\(first)")
    #expect(later.hasPrefix("one-gate: still waiting, for "), "\(later)")
    for line in [first, later] {
      // the folder is as the program has it, where links lead
      #expect(line.contains("s ago, by \(holding(name)) in /"), "\(line)")
      #expect(line.contains(", process \(process)"), "\(line)")
    }
    #expect(
      lines.last?.contains(#/^one-gate: waited [0-9]+s for the lock of the gate /#) == true,
      "\(lines)")
  }
}

@Test func aKeyInTheCommandOrTheFolderOfWhatHoldsALockIsToldByItsKind() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { beside in
    let folder = "\(beside)/\(madeUpToken)"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
    let holder = try aHolder(of: name, in: folder, words: ["KEY=\(madeUpToken)"])
    let process = holder.process
    var lines: [String] = []
    try holdTheGateLock(named: name, givingWay: false) {
      if lines.isEmpty { kill(process, SIGKILL) }
      lines.append(text($0))
    }
    #expect(try holder.program.wait() == .signaled(SIGKILL))
    let line = try #require(lines.first)
    #expect(line.contains(" by \(holding(name)) KEY=<a GitHub token> in /"), "\(line)")
    #expect(line.contains("/<a GitHub token>, process "), "\(line)")
    #expect(!lines.joined().contains(madeUpToken), "\(lines)")
  }
}

/// The key stands across the place where the command is cut: its kind, which is shorter, ends before that place, or is
/// itself cut there.
@Test(arguments: [(charactersBeforeTheCut: 20, isKindWhole: true), (6, false)])
func noPartOfAKeyIsToldWhereTheCommandOfWhatHoldsALockIsCut(
  charactersBeforeTheCut: Int, isKindWhole: Bool
) throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { folder in
    let filled =
      charactersOfAHoldersCommand - charactersBeforeTheCut
      - "\(holding(name))  KEY=".count
    let filler = String(repeating: "x", count: filled)
    let holder = try aHolder(of: name, in: folder, words: [filler, "KEY=\(madeUpToken)", "last"])
    let process = holder.process
    var lines: [String] = []
    try holdTheGateLock(named: name, givingWay: false) {
      if lines.isEmpty { kill(process, SIGKILL) }
      lines.append(text($0))
    }
    #expect(try holder.program.wait() == .signaled(SIGKILL))
    let line = try #require(lines.first)
    let before = " by \(holding(name)) \(filler) KEY="
    #expect(line.contains("\(before)<a GitHub token>") == isKindWhole, "\(line)")
    #expect(line.contains("\(before)<a Gi"), "\(line)")
    #expect(line.contains(" … in /"), "the command is not cut: \(line)")
    #expect(!showsAnyOfTheToken(line), "\(line)")
    #expect(!line.contains(madeUpToken.prefix(4)), "\(line)")
  }
}

/// The path is opened by whoever waits, and told to nobody: cut, or with a key in it told by its kind, it would name no
/// file, and the step that the gate inside is in would not be told.
@Test func theFileOfAGateInsideTheHolderIsNamedWhole() throws {
  let file = "/\(madeUpToken)" + String(repeating: "/a-long-name", count: 100)
  #expect(
    try answer([try besideTheTests("interrupted-gate"), "tells-of-a-gate-inside", file]) == file)
}

/// The first holder is killed as it is waited for, by what says the first line.
@Test func theLockOfAHolderThatWasKilledGoesToTheOneThatWaits() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { folder in
    let holder = try aHolder(of: name, in: folder)
    let process = holder.process
    var lines: [String] = []
    try holdTheGateLock(named: name, givingWay: false) {
      if lines.isEmpty { kill(process, SIGKILL) }
      lines.append(text($0))
    }
    #expect(try holder.program.wait() == .signaled(SIGKILL))
    #expect(lines.first?.contains(", process \(process)") == true, "\(lines)")
    #expect(lines.last?.contains(" for the lock of the gate \(name), and holds it now") == true)
  }
}

/// As `onegate` and an older `one-gate` take it: the words that the one before left are there still.
@Test func oneThatTakesTheLockWithNoWordIsNotGivenTheNameOfAHolderThatWasKilled() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { folder in
    let holder = try aHolder(of: name, in: folder)
    let process = holder.process
    kill(process, SIGKILL)
    #expect(try holder.program.wait() == .signaled(SIGKILL))
    let left = lockPath(ofTheGate: name).replacing(".lock", with: ".holder")
    #expect(said(in: left).contains("\(process)"), "the killed one left no words")

    let other = try takeTheLock(lockPath(ofTheGate: name))
    defer { close(other) }
    var lines: [String] = []
    try holdTheGateLock(named: name, givingWay: false, sayingEach: .milliseconds(1)) {
      lines.append(text($0))
      if lines.count == 2 { flock(other, LOCK_UN) }
    }
    for line in lines.prefix(2) {
      #expect(line.contains(notSaid), "\(line)")
      #expect(line.contains(#/ never does: lsof [^ ]+\.lock names it/#), "\(line)")
      #expect(!line.contains("process \(process)"), "\(line)")
    }
  }
}

/// Three begin to wait in a known order behind the lock that this test holds, after one that is killed as it waits.
@Test func theLockGoesToWhoeverBeganToWaitFirst() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { folder in
    let held = try takeTheLock(lockPath(ofTheGate: name))
    defer { close(held) }
    func begin(_ word: String) throws -> Running {
      let program = try Running(
        [
          try besideTheTests("interrupted-gate"), "takes-its-turn", name, word, "\(folder)/took",
        ], output: .file("\(folder)/\(word)"), errors: .file("\(folder)/\(word)"))
      try wait { said(in: "\(folder)/\(word)").contains("one-gate: waiting for ") }
      return program
    }
    let killed = try begin("killed")
    let first = try begin("first")
    let second = try begin("second")
    let third = try begin("third")
    #expect(
      said(in: "\(folder)/third").contains("; 3 others wait before this run. "),
      "\(said(in: "\(folder)/third"))")
    _ = try killed.stopByAKill()
    #expect(flock(held, LOCK_UN) == 0)
    #expect(try first.wait(stoppingAfter: .seconds(secondsUntilATestGivesUp)) == .exited(0))
    #expect(try second.wait(stoppingAfter: .seconds(secondsUntilATestGivesUp)) == .exited(0))
    #expect(try third.wait(stoppingAfter: .seconds(secondsUntilATestGivesUp)) == .exited(0))
    #expect(said(in: "\(folder)/took") == "first\nsecond\nthird\n")
  }
}

/// The first of three is stopped, as by Ctrl-Z, and keeps its lock on its place, so ten seconds go by before the second is
/// given the lock. Once it goes on, it has its turn.
@Test func aWaitThatWasStoppedHoldsNobodyUp() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { folder in
    let held = try takeTheLock(lockPath(ofTheGate: name))
    defer { close(held) }
    func begin(_ word: String) throws -> Running {
      let output = "\(folder)/\(word)"
      let program = try Running(
        [try besideTheTests("interrupted-gate"), "takes-its-turn", name, word, "\(folder)/took"],
        output: .file(output), errors: .file(output))
      try wait { said(in: output).contains("one-gate: waiting for ") }
      return program
    }
    let first = try begin("first")
    let line = lockPath(ofTheGate: name).replacing(".lock", with: ".line")
    let place = try #require(
      try FileManager.default.contentsOfDirectory(atPath: line).sorted().first)
    let process = try #require(Int32(place.split(separator: "-")[1]))
    #expect(kill(process, SIGSTOP) == 0)
    // else it is left stopped where the test fails
    defer { kill(process, SIGCONT) }
    let second = try begin("second")
    let third = try begin("third")
    #expect(flock(held, LOCK_UN) == 0)
    #expect(try second.wait(stoppingAfter: .seconds(secondsUntilATestGivesUp)) == .exited(0))
    #expect(said(in: "\(folder)/took").hasPrefix("second\n"))
    #expect(
      said(in: "\(folder)/second").contains(
        "one that began to wait before this run is passed over"),
      "\(said(in: "\(folder)/second"))")
    #expect(kill(process, SIGCONT) == 0)
    #expect(try first.wait(stoppingAfter: .seconds(secondsUntilATestGivesUp)) == .exited(0))
    #expect(try third.wait(stoppingAfter: .seconds(secondsUntilATestGivesUp)) == .exited(0))
    #expect(
      Set(said(in: "\(folder)/took").split(separator: "\n")) == ["first", "second", "third"])
  }
}

/// As by one who clears git's folder of each `*.lock` while a gate runs: the file that is made anew is held by nobody, and
/// the lock is.
@Test func aLockWhoseFileWasRemovedIsStillItsHolders() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { folder in
    let holder = try aHolder(of: name, in: folder)
    let (letGo, process) = (holder.letGo, holder.process)
    try FileManager.default.removeItem(atPath: lockPath(ofTheGate: name))
    var lines: [String] = []
    try holdTheGateLock(named: name, givingWay: false, sayingEach: .milliseconds(1)) {
      lines.append(text($0))
      if lines.count == 2 {
        _ = FileManager.default.createFile(atPath: letGo, contents: nil)
      }
    }
    #expect(try holder.program.wait() == .exited(0))
    try #require(lines.count > 2, "\(lines)")
    for line in lines.prefix(2) {
      #expect(line.contains(", process \(process)"), "\(line)")
    }
  }
}

/// The file is removed while a run waits for it, and another holds the new one by then: what the run waited for first is no
/// lock any more, though it could hold that.
@Test func aRunThatWaitsGoesOverToTheFileThatWasMadeAnew() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  let path = lockPath(ofTheGate: name)
  let first = try takeTheLock(path)
  defer { close(first) }
  var second: Int32?
  defer { if let second { close(second) } }
  var lines: [String] = []
  try holdTheGateLock(named: name, givingWay: false, sayingEach: .milliseconds(1)) {
    lines.append(text($0))
    if lines.count == 1 {
      try? FileManager.default.removeItem(atPath: path)
      second = try? takeTheLock(path)
      flock(first, LOCK_UN)
    }
    if lines.count == 3, let second { flock(second, LOCK_UN) }
  }
  #expect(lines.count > 3, "\(lines)")
  #expect(flock(try #require(second), LOCK_EX | LOCK_NB) != 0, "the run does not hold the new file")
}

/// The signal comes from within what says the first line, so in the worst moment each time.
@Test func aSignalAsTheFirstLineIsSaidEndsTheWaitAsOneInIt() throws {
  try inFolder { folder in
    let held = try takeTheLock("\(folder)/kite.lock")
    defer { close(held) }
    let (end, said) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "signalled-as-it-waits", "\(folder)/kite.lock"],
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(128 + SIGTERM), "\(said)")
    let last = try #require(said.split(separator: "\n").last)
    #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(last)")
    #expect(last.contains(" s into the wait for the kite. "), "\(last)")
  }
}

/// So an agent's one-gate test never waits for a run of every step that gives way.
@Test func aRunThatGivesWayEndsOnceAnotherWaits() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inRepository(["a": "1"]) { folder in
    let ready = "\(folder)/../ready"
    let output = "\(folder)/../output"
    let givingWay = try Running(
      [try besideTheTests("interrupted-gate"), "gives-way", name, ready], in: folder,
      output: .file(output), errors: .ofThisProcess
    )
    while !FileManager.default.fileExists(atPath: ready) { usleep(10_000) }
    // a run that waited for its program, which sleeps for 900 s, in place of ending it would say the same and end with
    // 143 too, so only the clock tells that the program was ended with it
    let began = ContinuousClock.now
    try holdTheGateLock(named: name, givingWay: false) { _ in }
    #expect(try givingWay.wait() == .exited(143))
    #expect(ContinuousClock.now - began < .seconds(secondsUntilATestGivesUp))
    let said = try String(contentsOfFile: output, encoding: .utf8)
    #expect(
      said.contains(
        "another run waits for the lock of the gate \(name), so this one gives way and ends"))
  }
}

@Test func aSignalEndsTheWaitForAGatesLockWhateverThreadIsGivenIt() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try inFolder { folder in
    let held = try takeTheLock(lockPath(ofTheGate: name))
    defer { close(held) }
    let script = """
      "$1" waits-for-lock "$2" >"$3" 2>&1 &
      pid=$!
      until grep -qs "waiting for the lock of the gate" "$3"; do sleep 0.05; done
      sleep 0.5
      kill -TERM $pid
      wait $pid
      """
    let said = "\(folder)/said"
    let (end, _) = try attemptInOneLog(
      ["bash", "-c", script, "bash", try besideTheTests("interrupted-gate"), name, said],
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(
      end == .exited(128 + SIGTERM),
      "\((try? String(contentsOfFile: said, encoding: .utf8)) ?? "")")
  }
}

@Test func aLockNameThatHoldsASlashIsRefused() {
  #expect(throws: Refused.self) { try holdTheGateLock(named: "a/b", givingWay: false) { _ in } }
}
