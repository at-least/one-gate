import Foundation
import OneGate
import OneGateFixtures
import Testing

/// Makes `count` commits behind HEAD, each writing the one file anew, by one program of git's, and answers all but HEAD's, the
/// oldest first. The first holds `first` and the last `last`.
private func addCommits(
  _ count: Int, first: String = "a", last: String = "a", in folder: String
) throws -> [String] {
  var told = ""
  for at in 1...count {
    let text = at == 1 ? first : at == count ? last : "line \(at)"
    told += "commit refs/heads/main\ncommitter a <a@example.com> \(1_700_000_000 + at) +0000\n"
    told += "data 5\nnext\n" + (at == 1 ? "from refs/heads/main^0\n" : "")
    told += "M 100644 inline src/a.txt\ndata \(text.utf8.count)\n\(text)\n"
  }
  try write(["../told": told], in: folder)
  let ran = try attemptInOneLog(
    ["sh", "-c", "git fast-import --quiet --force <../told && git reset --quiet --hard main"],
    in: folder)
  try #require(ran.end == .exited(0), "\(ran.log)")
  return try gitAnswer(["rev-list", "--reverse", "-\(count)", "main"], in: folder)
    .split(separator: "\n").map(String.init)
}

/// What a hook does: `one-gate private-names --commit --stdin` with the commits on its standard input, its two outputs
/// apart, gh a program that counts its calls and gives two private repositories, and git one that counts them too.
private func looked(
  at commits: [String], in folder: String
) throws -> (end: End, output: [String], errors: String, calls: (gh: Int, git: Int)) {
  let beside = "\(folder)/../beside"
  try write(
    [
      "ids": commits.map { "\($0)\n" }.joined(), "gh-calls": "", "git-calls": "",
      "bin/gh": """
      #!/bin/sh
      echo "$*" >>'\(beside)/gh-calls'
      printf 'owner/kite\\t\\nowner/reed\\t\\n'

      """,
      "bin/git": """
      #!/bin/sh
      echo "$*" >>'\(beside)/git-calls'
      exec \(try programOnPath("git")) "$@"

      """,
    ], in: beside)
  try makeExecutable("\(beside)/bin/gh")
  try makeExecutable("\(beside)/bin/git")
  let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
  let ran = try attempt(
    [
      "sh", "-c", "exec \"$@\" <'\(beside)/ids'", "sh", "env", "PATH=\(beside)/bin:\(path)",
      "\(try folderOfOneGate())/one-gate", "private-names", "--commit", "--stdin",
    ], in: folder)
  func calls(_ file: String) throws -> Int {
    try String(contentsOfFile: "\(beside)/\(file)", encoding: .utf8).split(separator: "\n").count
  }
  return (
    ran.end, ran.output.split(separator: "\n").map(String.init), ran.errors,
    (try calls("gh-calls"), try calls("git-calls"))
  )
}

/// A push of many commits is one call, which asks GitHub once and starts as many programs of git's as for two, but for
/// the four that ask of each further 500 whether a .gitattributes names git-crypt.
@Test func aPushOfManyCommitsIsReadInOneCallThatAsksGitHubOnce() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try setOriginOnGitHub(in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let commits = try addCommits(
      600, first: "let key = \"\(madeUpToken)\"", last: "a\nas kite says", in: folder)
    let short = { (at: Int) in try gitAnswer(["rev-parse", "--short", commits[at]], in: folder) }

    let read = try looked(at: commits, in: folder)
    #expect(read.end == .exited(66), "\(read)")
    #expect(read.calls.gh == 1)
    #expect(
      read.output.dropLast() == [
        "\(try short(0)) key: src/a.txt:1: a GitHub token",
        "\(try short(599)) name: src/a.txt:2: kite",
      ])
    #expect(
      read.output.last?.hasPrefix(
        "one-gate private-names: each of the 598 commits left holds none of the ") == true)
    #expect(read.output.last?.contains(" names none of the 2 private repositories") == true)
    #expect(
      read.errors.hasPrefix("one-gate private-names: 2 of the 600 commits given are refused, "),
      "\(read.errors)")
    #expect(read.errors.contains("\nkey: each place above holds a key"), "\(read.errors)")
    #expect(read.errors.contains("\nname: each place above names a private"), "\(read.errors)")
    #expect(!showsAnyOfTheToken("\(read)"))

    let two = try looked(at: [commits[0], commits[599]], in: folder)
    #expect(two.end == .exited(66), "\(two)")
    #expect(two.calls.gh == 1)
    #expect(
      (two.calls.git...two.calls.git + 4).contains(read.calls.git), "\(two.calls), \(read.calls)")
    let none = try looked(at: Array(commits[1..<599]), in: folder)
    #expect(none.end == .exited(0), "\(none)")
    #expect(none.output.count == 1)
    #expect(none.errors == "")
  }
}

/// The look of `one-gate test` at what is not pushed is the same one.
@Test func theGateReadsTheCommitsOfAPushByAsManyProgramsHoweverManyTheyAre() throws {
  let gate = describedGate(describedStep("unit", "true"))
  func gitCalls(_ count: Int) throws -> Int {
    try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
      try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
      _ = try addCommits(count, last: madeUpToken, in: folder)
      let bin = "\(folder)/../bin"
      try write(
        [
          "git": """
          #!/bin/sh
          echo "$*" >>'\(bin)/calls'
          exec \(try programOnPath("git")) "$@"

          """
        ], in: bin)
      try makeExecutable("\(bin)/git")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      let ran = try oneGate("test", in: folder, environment: ["PATH": "\(bin):\(path)"])
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(
        ran.log.contains(", src/a.txt:1: a GitHub token\n"),
        "\(ran.log)")
      return try String(contentsOfFile: "\(bin)/calls", encoding: .utf8)
        .split(separator: "\n").count
    }
  }
  #expect(try gitCalls(40) == gitCalls(2))
}

/// What the last commit of a look adds, `times` over, and then its end. With `names`, origin is on GitHub, so that private
/// names are looked for, which a stand-in for gh gives.
private struct LastText {
  var block = String(
    repeating: String(repeating: "one two ", count: 127) + "a, b, c\n", count: 1024)
  var times = 1
  var end = "\(madeUpToken)\n"
  var names = false
}

/// The most memory held, in bytes, by a look at `count` commits and one that adds `text`, which ends with `status`, the
/// commit's line being `<short id> <told>`.
private func memoryHeld(
  by count: Int, endingIn text: LastText, status: Int32, told: String
) throws -> Int {
  try inRepository(["README.md": "a tool\n"]) { folder in
    var commits = try addCommits(count, in: folder)
    let path = "\(folder)/data.txt"
    try Data().write(to: URL(fileURLWithPath: path))
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
    for _ in 0..<text.times { try file.write(contentsOf: Data(text.block.utf8)) }
    try file.write(contentsOf: Data(text.end.utf8))
    try file.close()
    try commit("Data", in: folder)
    commits.append(try gitAnswer(["rev-parse", "HEAD"], in: folder))
    try write(
      [
        "../ids": commits.map { "\($0)\n" }.joined(),
        "../bin/gh": "#!/bin/sh\nprintf 'owner/kite\\t\\nowner/reed\\t\\n'\n",
      ], in: folder)
    try makeExecutable("\(folder)/../bin/gh")
    if text.names {
      try setOriginOnGitHub(in: folder)
      try git(["update-ref", "refs/remotes/origin/main", "HEAD~1"], in: folder)
    }
    let programs = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let ran = try attemptInOneLog(
      [
        "sh", "-c", "exec \"$@\" <../ids", "sh", "env", "PATH=\(folder)/../bin:\(programs)",
        try besideTheTests("interrupted-gate"), "memory-of-one-gate", "private-names", "--commit",
        "--stdin",
      ], in: folder)
    let said = ran.log
    try #require(ran.end == .exited(status), "\(said.prefix(5000))")
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    try #require(said.contains("\(short) \(told)\n"), "\(said.prefix(5000))")
    let held = try #require(said.components(separatedBy: "held at most ").last)
    return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(said.suffix(500))")
  }
}

/// Of each commit its id is held, and of what it adds nothing: 24 MB more in one, or 9000 commits more, cost less than
/// 10 MB. The 25 MB is far past that bound, and no more than the debug build of the tests reads in seconds, where a
/// release build takes a fraction of one.
@Test func theMemoryOfALookAtManyCommitsFollowsNeitherTheirNumberNorTheirSize() throws {
  func held(by count: Int, megabytes: Int) throws -> Int {
    try memoryHeld(
      by: count, endingIn: LastText(times: megabytes), status: 66,
      told: "key: data.txt:\(megabytes * 1024 + 1): a GitHub token")
  }
  let few = try held(by: 1000, megabytes: 1)
  let long = try held(by: 1000, megabytes: 25)
  let many = try held(by: 10_000, megabytes: 1)
  #expect(long - few < 10_000_000, "\(few) bytes, then \(long)")
  #expect(many - few < 10_000_000, "\(few) bytes, then \(many)")
}

/// The look for names holds no more of a line than that for keys: of one of 25 MB, at whose end a name stands, no more
/// than of one of 1 MB. The bound is 10 MB, which 25 passes with room; the look is one pass over the bytes, which a release
/// build makes in half a second and the debug build of the tests in some seconds, where 41 MB took minutes alone on a Mac.
@Test func theMemoryOfTheLookForNamesDoesNotFollowALine() throws {
  func held(megabytes: Int) throws -> Int {
    let block = String(
      repeating: String(repeating: "one two ", count: 127) + "a, b, c;", count: 1024)
    return try memoryHeld(
      by: 1, endingIn: LastText(block: block, times: megabytes, end: " kite\n", names: true),
      status: 65, told: "name: data.txt:1: kite")
  }
  let (short, long) = (try held(megabytes: 1), try held(megabytes: 25))
  #expect(long - short < 10_000_000, "\(short) bytes, then \(long)")
}

/// Of what a commit holds its first places are held, and the rest counted: 300 times as many names and keys, which as
/// places of their own would be some 60 MB, cost less than 10 MB.
@Test func theMemoryOfALookDoesNotFollowHowMuchIsFound() throws {
  func held(thousands: Int) throws -> Int {
    let (count, kept) = (thousands * 1000, 20)
    let places =
      (1...kept).map { "data.txt:\(2 * $0): a GitHub token" }
      + (1...kept).map { "data.txt:\(2 * $0 - 1): kite" }
    return try memoryHeld(
      by: 1,
      endingIn: LastText(
        block: String(repeating: "kite\n\(madeUpToken)\n", count: 1000), times: thousands, end: "",
        names: true),
      status: 66,
      told: "key,name: " + places.joined(separator: "; ")
        + "; \(count - kept) places more: a GitHub token; \(count - kept) places more: kite")
  }
  let (few, many) = (try held(thousands: 1), try held(thousands: 300))
  #expect(many - few < 10_000_000, "\(few) bytes, then \(many)")
}

/// `count` commits behind HEAD, each of which makes text of `files` files that were binary, by one program of git's, the last
/// of them with a token in it.
private func addCommitsOfTextThatWasBinary(
  _ count: Int, files: Int, in folder: String
) throws -> [String] {
  var told = ""
  func add(_ message: String, _ file: (Int) -> (path: String, text: String), files: Int) {
    told += "commit refs/heads/main\ncommitter a <a@example.com> 1700000000 +0000\n"
    told +=
      "data \(message.utf8.count)\n\(message)\n"
      + (message == "binary" ? "from refs/heads/main^0\n" : "")
    for (path, text) in (1...files).map(file) {
      told += "M 100644 inline \(path)\ndata \(text.utf8.count)\n\(text)\n"
    }
  }
  add("binary", { ("\($0 % 100)/\($0).txt", "\u{0}\($0)") }, files: count * files)
  for commit in 0..<count {
    add(
      "text",
      { at in
        let number = commit * files + at
        return (
          "\(number % 100)/\(number).txt", number == count * files ? madeUpToken : "line \(number)"
        )
      }, files: files)
  }
  try write(["../told": told], in: folder)
  let ran = try attemptInOneLog(
    ["sh", "-c", "git fast-import --quiet --force <../told"], in: folder)
  try #require(ran.end == .exited(0), "\(ran.log)")
  return try gitAnswer(["rev-list", "--reverse", "-\(count)", "main"], in: folder)
    .split(separator: "\n").map(String.init)
}

/// Whether a file that was binary is text now is asked of git by two programs for all of them, of however many commits.
@Test func filesThatWereBinaryAreReadByAsManyProgramsHoweverManyTheyAre() throws {
  func gitCalls(commits: Int, files: Int) throws -> Int {
    try inRepository(["README.md": "a tool\n"]) { folder in
      let commits = try addCommitsOfTextThatWasBinary(commits, files: files, in: folder)
      let read = try looked(at: commits, in: folder)
      #expect(read.end == .exited(66), "\(read)")
      #expect(read.output.first?.contains(" key: ") == true, "\(read)")
      return read.calls.git
    }
  }
  #expect(try gitCalls(commits: 1, files: 1) == gitCalls(commits: 30, files: 50))
}

/// Nor is there anything held of each: 100 times as many of them cost less than 10 MB.
@Test func theMemoryOfALookDoesNotFollowHowManyFilesWereBinary() throws {
  func held(files: Int) throws -> Int {
    try inRepository(["README.md": "a tool\n"]) { folder in
      let commits = try addCommitsOfTextThatWasBinary(1, files: files, in: folder)
      try write(["../ids": "\(commits[0])\n"], in: folder)
      let ran = try attemptInOneLog(
        [
          "sh", "-c", "exec \"$@\" <../ids", "sh", try besideTheTests("interrupted-gate"),
          "memory-of-one-gate", "private-names", "--commit", "--stdin",
        ], in: folder)
      let said = ran.log
      try #require(ran.end == .exited(66), "\(said.prefix(5000))")
      #expect(
        said.contains("\(files % 100)/\(files).txt:1: a GitHub token"), "\(said.prefix(5000))")
      let held = try #require(said.components(separatedBy: "held at most ").last)
      return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(said.suffix(500))")
    }
  }
  let (few, many) = (try held(files: 300), try held(files: 30_000))
  #expect(many - few < 10_000_000, "\(few) bytes, then \(many)")
}
