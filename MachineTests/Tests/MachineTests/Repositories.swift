import Foundation
import ProcessRunner
import Testing

/// The program under test: the one `make test` built.
func programUnderTest() throws -> String {
  guard let program = ProcessInfo.processInfo.environment["ONE_GATE"], program.hasPrefix("/"),
    FileManager.default.isExecutableFile(atPath: program)
  else {
    throw Refused(
      "ONE_GATE names no program by its whole path: run make test, which builds one-gate and gives it"
    )
  }
  return program
}

func oneGate(
  _ words: String..., in folder: String, environment: ProgramEnvironment = .ofThisProcess()
) throws -> (end: End, log: String) {
  try attemptInOneLog([try programUnderTest()] + words, in: folder, environment: environment)
}

/// A run that what the test judges after it rests on, as one that notes a reviewer's start: where it did not end with 0 the
/// test ends there, with all that the run printed, and not at what is lacking later.
func requirePassed(
  _ run: (end: End, log: String), sourceLocation: SourceLocation = #_sourceLocation
) throws {
  try #require(run.end == .exited(0), "\(run.log)", sourceLocation: sourceLocation)
}

/// Its work is given a repository of its own, a folder deep, so a worktree can go beside it.
func inRepository<Result>(
  _ files: [String: String], _ work: (String) throws -> Result
) throws -> Result {
  let made = FileManager.default.temporaryDirectory.appending(path: "one-gate-\(UUID().uuidString)")
  let folder = made.appending(path: "repository")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: made) }
  // the path git and docker say
  let repository = try answer(["pwd", "-P"], in: folder.path)
  try git(["init", "--quiet", "--initial-branch=main"], in: repository)
  try write(files, in: repository)
  try commit("first", in: repository)
  return try work(repository)
}

func git(_ words: [String], in folder: String) throws {
  try run(
    ["git", "-C", folder, "-c", "user.name=gate", "-c", "user.email=gate@example.com"]
      + ["-c", "commit.gpgsign=false"] + words, output: .ofThisProcess, errors: .ofThisProcess)
}

func commit(_ message: String, in folder: String) throws {
  try git(["add", "--all"], in: folder)
  try git(["commit", "--quiet", "--message", message], in: folder)
}

func write(_ files: [String: String], in folder: String) throws {
  for (path, text) in files {
    let file = URL(fileURLWithPath: "\(folder)/\(path)")
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
  }
}

/// Makes the file at `path`, a program a test wrote, one that can be started: a copy of it that another process wrote
/// takes its place. A file this process wrote may be open for writing still, in a child that another test's start of a
/// program has forked and that has not begun its own program yet, and Linux starts no file that is open for writing
/// ("Text file busy", a shell's status 126).
func makeExecutable(_ path: String) throws {
  try run(
    [
      "sh", "-c", #"cp "$1" "$1.made" && chmod 755 "$1.made" && mv -f "$1.made" "$1""#, "sh", path,
    ], output: .ofThisProcess, errors: .ofThisProcess)
}

/// A `one-gate.json` of one part, `src`, whose steps `step` writes; `one-gate format` lays it out.
func describedGate(_ steps: [String], systems: String = "\"linux\"") -> String {
  "{\"systems\": [\(systems)], \"parts\": [{\"part\": \"src\", \"steps\": [\(steps.joined(separator: ", "))]}]}\n"
}

/// `more` is keys of the step beside its words.
func step(_ name: String, _ words: [String], _ more: String = "") throws -> String {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .withoutEscapingSlashes
  let run = String(decoding: try encoder.encode(words), as: UTF8.self)
  return
    "{\"step\": \"\(name)\", \"run\": \(run), \"reads\": [\"src\"], \"fix\": \"mend \(name)\"\(more)}"
}

func step(_ name: String, _ script: String, _ more: String = "") throws -> String {
  try step(name, ["sh", "-c", script], more)
}
