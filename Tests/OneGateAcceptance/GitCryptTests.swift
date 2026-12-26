import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What the look for secrets in plaintext says of the commit HEAD, and the most memory it held, in bytes. `first` is a
/// command of the shell that starts it, run before it, and `path` the folders in which its programs are found.
private func look(
  in folder: String, first: String = "true",
  path: String = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
) throws -> (said: String, held: Int) {
  let commit = try gitAnswer(["rev-parse", "HEAD"], in: folder)
  let ran = try attemptInOneLog(
    [
      "sh", "-c", "\(first) && exec \"$@\"", "sh", try besideTheTests("interrupted-gate"),
      "git-crypt", commit,
    ], in: folder, environment: .ofThisProcess(adding: ["PATH": path]))
  let text = ran.log
  try #require(ran.end == .exited(0), "\(text)")
  let parts = text.components(separatedBy: "\nheld at most ")
  try #require(parts.count == 2, "\(text)")
  return (parts[0], try #require(Int(parts[1].trimmingCharacters(in: .newlines)), "\(text)"))
}

/// git prints a file whole for its first ten bytes to be read. The shell's bound is on what any program of the run may write
/// to a file, 1 MB, or 2 MB by macOS's sh, and the encrypted file is of 8 MB.
@Test func aFileOfGitCryptsIsReadWithNoCopyOfItOnTheDisk() throws {
  try inRepository([".gitattributes": "s/** filter=git-crypt\n"]) { folder in
    try write(["s/plain": "PASSWORD=hunter2\n"], in: folder)
    let encrypted = Data("\0GITCRYPT\0".utf8) + Data(repeating: 7, count: 8 * 1024 * 1024)
    try encrypted.write(to: URL(fileURLWithPath: "\(folder)/s/long"))
    try commit("Of secrets", in: folder)
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let said = try look(in: folder, first: "ulimit -Sf 2048", path: try pathWithGitItself()).said
    #expect(said == "commit \(short), s/plain: in plaintext\nasked for 2")
  }
}

/// How many files a commit holds is bounded by nothing, and a program that held their list would hold the bytes git prints
/// of it at the least: of two commits the one of more files is to cost it less than those of the files it has more.
@Test func theMemoryOfALookForSecretsDoesNotFollowTheFilesOfTheCommit() throws {
  func held(of files: Int) throws -> Int {
    try inRepository(["a": "\0GITCRYPT\0 and more"]) { folder in
      try write(["attributes": "s/** filter=git-crypt\n"], in: folder)
      // each with one content, as the files are what is counted
      let script = """
        locked=$(git rev-parse HEAD:a); attributes=$(git hash-object -w attributes)
        { printf '100644 %s\\t.gitattributes\\n' "$attributes"
          awk -v id="$locked" -v n=\(files) \
            'BEGIN { for (i = 0; i < n; i++) printf "100644 %s\\ts/of-a-folder-with-a-name-that-is-long/%d\\n", id, i }'
        } | git update-index --index-info
        git update-ref HEAD "$(git -c user.name=a -c user.email=a@localhost commit-tree -p HEAD -m many "$(git write-tree)")"
        """
      _ = try answer(["sh", "-ec", script], in: folder)
      let (said, held) = try look(in: folder)
      #expect(said == "asked for \(files)")
      return held
    }
  }
  let (few, many) = (10_000, 200_000)
  let listed =
    "100644 blob ".utf8.count + 40 + "\ts/of-a-folder-with-a-name-that-is-long/100000\0".utf8.count
  let (ofTheFew, ofTheMany) = (try held(of: few), try held(of: many))
  #expect(
    ofTheMany - ofTheFew < (many - few) * listed, "of \(few): \(ofTheFew), of \(many): \(ofTheMany)"
  )
}

/// git is asked to end by the signal, and one that goes on all the same is killed, though it says nothing more to its reader.
@Test func aProgramThatIgnoresTheSignalIsKilledWhileItsOutputIsRead() throws {
  try inRepository([
    "git": "#!/bin/sh\ntrap '' TERM\necho $$ >pid\necho a line\nexec sleep 900\n"
  ]) { folder in
    try makeExecutable("\(folder)/git")
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "reads", "\(folder)/git"], in: folder,
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(128 + SIGTERM), "\(text)")
    let written = try String(contentsOfFile: "\(folder)/pid", encoding: .utf8)
    let pid = try #require(Int32(written.trimmingCharacters(in: .newlines)))
    // a busy system may take its time to end and take away one that was killed
    let limit = ContinuousClock.now + .seconds(secondsUntilATestGivesUp)
    while kill(pid, 0) == 0, ContinuousClock.now < limit { usleep(10_000) }
    #expect(kill(pid, 0) == -1, "the program \(pid) still runs")
  }
}
