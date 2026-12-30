import Foundation
package import OneGate

/// How long a test lets what it starts or waits for go on before it gives up, where nothing but the clock could tell that
/// it hangs: ten minutes, which no machine is busy enough to need. What a test holds to be ended would else go on for
/// longer (`sleep 900`), so that its own end is never taken for the one that is held.
public let secondsUntilATestGivesUp = 600

/// How long the program that a condition of a test starts is given: seconds, as such a program answers in under one, and
/// until it has, the test and all that waits for the whole run of the tests stand still.
public let secondsForAConditionOfATest = 30

/// How the program that a test waits for ended, and what it printed, where macOS may hold it, or what it asks for, until
/// someone answers a question on the screen. One that gave no answer in `bound` fails the test.
package func answeredInTime(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter bound: Duration = .seconds(secondsForAConditionOfATest)
) throws -> (end: End, log: String) {
  let asked = try attemptInOneLog(
    words, in: folder, environment: environment, stoppingAfter: bound)
  guard case .stoppedByThisProcess(let stop) = asked.end, stop.after != nil else { return asked }
  #if os(macOS)
    let why =
      "macOS may ask on this Mac's screen for a permission, and goes on only once someone answers there: answer it, or "
      + "where nothing is asked, look into why it hangs (log show --last 5m --predicate 'subsystem == \"com.apple.TCC\"' "
      + "tells what was asked)"
  #else
    let why = "look into why it hangs, by running it by hand"
  #endif
  let printed = asked.log.isEmpty ? "it printed nothing" : "it printed:\n\(asked.log)"
  throw Refused(
    "\(words.joined(separator: " ")), which a test waits for, gave no answer: \(asked.end.whatHappened); \(why); \(printed)"
  )
}

/// A class of this test image, by which Foundation finds its bundle.
private final class Marker {}

public func besideTheTests(_ program: String) throws -> String {
  var folder = Bundle(for: Marker.self).bundleURL
  while folder.path != "/" {
    let path = folder.appending(path: program).path
    if FileManager.default.isExecutableFile(atPath: path) { return path }
    folder.deleteLastPathComponent()
  }
  throw Refused("\(program) is in no folder that holds the tests: swift test builds it")
}

/// The folders in which a program is found (PATH) for a run whose files a test bounds (`ulimit -f`), with those of git
/// itself first on macOS: `/usr/bin/git` there is a program of Xcode's that looks up which git to start, and may write
/// what it found, for every program it was ever asked for, into a file of megabytes, at which the bound would end it.
public func pathWithGitItself() throws -> String {
  let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
  #if os(macOS)
    let git = URL(fileURLWithPath: try answer(["xcrun", "--find", "git"], in: "/"))
    return "\(git.deletingLastPathComponent().path):\(path)"
  #else
    return path
  #endif
}

/// Makes the file at `path`, a program a test wrote, one that can be started: a copy of it that another process wrote
/// takes its place. A file this process wrote may be open for writing still, in a child that another test's start of a
/// program has forked and that has not begun its own program yet, and Linux starts no file that is open for writing
/// ("Text file busy", a shell's status 126).
public func makeExecutable(_ path: String) throws {
  try run(
    [
      "sh", "-c", #"cp "$1" "$1.made" && chmod 755 "$1.made" && mv -f "$1.made" "$1""#, "sh", path,
    ], output: .ofThisProcess, errors: .ofThisProcess)
}

/// The file by which the gates of the lock `name` wait for each other on this machine.
public func lockPath(ofTheGate name: String) -> String {
  "\(NSHomeDirectory())/\(locksFolderInHome)/\(name).lock"
}

/// Takes the lock of the file at `path`, as another run would, until the descriptor it answers is closed or lets it go. The
/// folder and the file are made where they are not there, as a run makes them: on a machine that ran no gate yet neither is.
/// Where the file is not opened, or another holds it, it throws the system's words, as nothing would wait for the test then,
/// and what it waits for next would never come.
public func takeTheLock(_ path: String) throws -> Int32 {
  try FileManager.default.createDirectory(
    atPath: folderHolding(path), withIntermediateDirectories: true)
  let held = unsafe open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
  guard held >= 0 else {
    throw Refused(
      "the test cannot open the lock \(path): \(systemsWords())")
  }
  guard flock(held, LOCK_EX | LOCK_NB) == 0 else {
    let why = systemsWords()
    close(held)
    throw Refused("the test does not get the lock \(path): \(why)")
  }
  return held
}

/// Removes the files that a gate's lock of a test's own leaves among this machine's.
public func removeTheLock(ofTheGate name: String) {
  let lock = lockPath(ofTheGate: name)
  for end in ["lock", "waiting", "holder", "line"] {
    try? FileManager.default.removeItem(atPath: lock.replacing(/lock$/, with: end))
  }
}

/// Removes a folder that was told of as one that stays, `locked` in it too, which a test made one that cannot be
/// removed, and the mark beside it by which it stayed.
public func removeWhatWasKept(_ folder: String) throws {
  let locked = "\(folder)/locked"
  if FileManager.default.fileExists(atPath: locked) {
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked)
  }
  for path in [folder, folder + markOfWhatStays] {
    try FileManager.default.removeItem(atPath: path)
  }
}

/// Waits until `isSo`, which other processes bring about.
public func wait(until isSo: () throws -> Bool) throws {
  let began = ContinuousClock.now
  while try !isSo() {
    guard ContinuousClock.now - began < .seconds(secondsUntilATestGivesUp) else {
      throw Refused("what the test waits for did not come in \(secondsUntilATestGivesUp) s")
    }
    usleep(10_000)
  }
}

/// A clock for the bounds of a program: it stands still until `file` is there, which the program makes once it has come as
/// far as the test means, however long the machine takes to bring it there, and goes on a minute later.
public func clockThatStands(untilThereIs file: String) -> @Sendable () -> ContinuousClock.Instant {
  let start = ContinuousClock.now
  return { FileManager.default.fileExists(atPath: file) ? .now + .seconds(60) : start }
}

/// What a program has written to `file` by now.
public func said(in file: String) -> String {
  (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
}
