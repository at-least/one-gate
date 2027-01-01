import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func oneGateAloneNamesItsSubcommandsWhereverItIs() throws {
  try inFolder { empty in
    let alone = try oneGate(in: empty)
    #expect(alone.end == .exited(1))
    #expect(
      alone.log.hasPrefix("one-gate: its subcommands are one-gate test [--all "),
      "\(alone.log)")
    // the one whose name does not tell that it takes as long as the whole gate
    #expect(
      alone.log.contains(
        ", one-gate reads [--give-way] [--note] (runs every check and step of the gate, under strace), "
      ),
      "\(alone.log)")
    let version = try oneGate("version", in: empty)
    #expect(version.end == .exited(0), "\(version.log)")
    #expect(
      version.log.wholeMatch(of: /\d+\.\d+\.\d+/) != nil, "\(version.log)")
    let word = try oneGate("version", "x", in: empty)
    #expect(word.log == "one-gate: one-gate version takes no x: one-gate version")
  }
}

/// A whole gate ended in a step by another program, its output in a file.
@Test func aSignalInAStepIsSaidWithItsSenderAndWhatPassed() throws {
  try inRepository([
    "src/a": "2",
    "one-gate.json": describedGate(
      describedStep("unit", "true"),
      describedStep("held", "grep -q 1 src/a || { : >../held; sleep 900; }")),
  ]) { folder in
    let sender = try attemptInOneLog(
      [
        "bash", "-c",
        // job control, as a background job of a script that has none starts with SIGINT ignored, which it keeps
        """
        set -m
        "$0" test >../said 2>&1 & gate=$!
        until [ -e ../held ] || ! kill -0 $gate; do sleep 0.05; done
        kill -INT $gate
        status=0; wait $gate || status=$?
        echo "process $$: $status"
        """, try besideTheTests("one-gate"),
      ], in: folder)
    let said = try String(contentsOfFile: "\(folder)/../said", encoding: .utf8)
    // its last line, as macOS's bash may say before it that its child's own setpgid was refused
    let sent = try #require(
      sender.log.firstMatch(of: /(?:^|\n)(process \d+): 130$/), "\(sender)\n\(said)")
    #expect(said.contains("gate: SIGINT, sent by \(sent.output.1) (bash -c "), "\(said)")
    let last = try #require(said.split(separator: "\n").last)
    #expect(last.hasPrefix("gate: ended by SIGINT, exit status 130, "), "\(last)")
    #expect(last.contains(" s into the step src/held. "), "\(last)")
    // the step unit passed before it, and runs again
    let recorded = " Recorded as passed: no step and no part, but before the signal the standard."
    #expect(last.hasSuffix(recorded), "\(last)")
  }
}

/// A subcommand of the checkout needs Swift, as what passed is recorded with its version; the others run without it.
@Test func aMachineWithNoSwiftIsToldToInstallItWhereSwiftIsNeeded() throws {
  try inFolder { home in
    let none = ["HOME": home, "PATH": "\(home)/empty"]
    let program = try besideTheTests("one-gate")
    let (end, text) = try attemptInOneLog(
      [program, "test"], in: home, environment: .ofThisProcess(adding: none))
    #expect(end == .exited(1))
    #expect(
      text
        == "one-gate: no swift on the PATH: install a Swift toolchain (swiftly on Linux, Xcode on macOS)",
      "\(text)")
    for name in ["private-names", "running", "version"] {
      let without = try attemptInOneLog(
        [program, name], in: home, environment: .ofThisProcess(adding: none))
      #expect(
        !without.log.contains("no swift on the PATH"), "\(name): \(without.log)"
      )
      #expect(
        !without.log.contains("no git repository"), "\(name): \(without.log)")
    }
    let version = try attemptInOneLog(
      [program, "version"], in: home, environment: .ofThisProcess(adding: none))
    #expect(version.end == .exited(0), "\(version.log)")
  }
}

#if os(macOS)
  /// What makes a sandbox that refuses nothing but what macOS refuses in each.
  private let sandboxOfItsOwn = ["sandbox-exec", "-p", "(version 1)(allow default)"]

  /// Whether this process is in a sandbox already, in which macOS makes no other. Any other end of the look is an error, as
  /// the test would else ask from no sandbox and pass.
  private func isInASandbox() throws -> Bool {
    let (end, text) = try attemptInOneLog(sandboxOfItsOwn + ["true"])
    if end == .exited(0) { return false }
    guard text.contains("sandbox_apply: Operation not permitted") else {
      throw Refused("sandbox-exec makes no sandbox, \(end): \(text)")
    }
    return true
  }
#endif

/// A program that waits for the machine's gates may ask from a sandbox, where macOS starts no setuid program: from the one
/// that these tests are in, or from one made here. The gate that runs here is the one whose step asks.
@Test func oneGateRunningNamesTheGatesThatRunFromInsideASandboxToo() throws {
  let program = try besideTheTests("one-gate")
  var words = "'\(program)' running"
  #if os(macOS)
    if try !isInASandbox() {
      words = "\(sandboxOfItsOwn.map(quotedForTheShell).joined(separator: " ")) \(words)"
    }
  #endif
  let gate = describedGate(describedStep("asks", "\(words) >../said"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    // the step by its name, as no other gate of the machine has it
    let (end, text) = try oneGate("test", "--step", "src/asks", in: folder)
    #expect(end == .exited(0), "\(text)")
    let said = try String(contentsOfFile: "\(folder)/../said", encoding: .utf8)
    #expect(
      said.split(separator: "\n").contains { $0.hasSuffix("one-gate test --step src/asks") },
      "\(said)")
  }
}

/// A git hook gives its own repository's variables, and a shell of no login may lack swiftly's folder.
@Test func aStepIsGivenSwiftlysSwiftAndNoVariableThatChangesGitsAnswers() throws {
  let variables = gitVariablesThatChangeItsAnswers
  let script =
    "{ command -v swift; for v in \(variables.joined(separator: " ")); do eval \"echo $v=\\${$v-UNSET}\"; done; } "
    + ">../said"
  try inRepository([
    "src/a": "1", "sub/a": "1", "one-gate.json": describedGate(describedStep("says", script)),
  ]) { folder in
    try inFolder { home in
      let swiftly = "\(home)/.local/share/swiftly/bin"
      try FileManager.default.createDirectory(atPath: swiftly, withIntermediateDirectories: true)
      try write(["swift": "#!/bin/sh\necho Swift version 6.4.3\n"], in: swiftly)
      try makeExecutable("\(swiftly)/swift")
      // these alone on the PATH, as /bin holds swift on Linux images
      let bin = "\(home)/bin"
      try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
      var programs = ["cat", "env", "git", "sh", "uname"]
      #if os(macOS)
        programs.append("memory_pressure")
      #endif
      for program in programs {
        try FileManager.default.createSymbolicLink(
          atPath: "\(bin)/\(program)", withDestinationPath: try programOnPath(program))
      }
      var environment = ["HOME": home, "PATH": bin]
      for variable in variables { environment[variable] = "/bogus/\(variable)" }
      let (end, text) = try attemptInOneLog(
        [try besideTheTests("one-gate"), "test", "src"], in: "\(folder)/sub",
        environment: .ofThisProcess(adding: environment))
      #expect(end == .exited(0), "\(text)")
      let expected = ["\(swiftly)/swift"] + variables.map { "\($0)=UNSET" }
      let said = try String(contentsOfFile: "\(folder)/../said", encoding: .utf8)
      #expect(said == expected.joined(separator: "\n") + "\n", "\(text)")
    }
  }
}

/// git's own words say why, as a worktree whose main checkout moved is a checkout git cannot read. They are asked of git
/// here, as they are not the same in every version of it.
@Test func aCheckoutGitCannotReadIsRefusedInGitsWords() throws {
  try inRepository(["a": "a"]) { folder in
    try write(["moved/.git": "gitdir: /nowhere/x\n"], in: folder)
    let (end, _, words) = try attempt(["git", "rev-parse", "--git-dir"], in: "\(folder)/moved")
    try #require(end == .exited(128), "\(words)")
    try #require(words.hasPrefix("fatal: "), "\(words)")
    let refused = try oneGateOnAMachineOfItsOwn("test", in: "\(folder)/moved")
    #expect(refused.end == .exited(1))
    #expect(
      refused.log.hasPrefix("one-gate: no git repository holds "),
      "\(refused.log)")
    #expect(refused.log.contains(words), "\(words): \(refused.log)")
  }
}

@Test func aRunUnderWayIsNamedByRunningAndAnotherProgramIsNot() throws {
  try inRepository([
    "src/a": "1", "one-gate.json": describedGate(describedStep("held", ": >../held; sleep 900")),
  ]) { folder in
    let program = try besideTheTests("one-gate")
    let (_, text) = try attemptInOneLog(
      [
        "bash", "-c",
        """
        "$0" test src >../said 2>&1 & gate=$!
        until [ -e ../held ] || ! kill -0 $gate; do sleep 0.05; done
        "$0" running >../running; echo "status $?"
        kill -TERM $gate; wait $gate
        "$0" running >../after
        echo "process $gate"
        """, program,
      ], in: folder)
    let found = try #require(
      text.firstMatch(of: /^status 0\nprocess (\d+)$/), "\(text)")
    let line = "\(found.output.1) \(program) test src"
    let running = try String(contentsOfFile: "\(folder)/../running", encoding: .utf8)
    #expect(running.split(separator: "\n").contains(line[...]), "\(running)")
    let after = try String(contentsOfFile: "\(folder)/../after", encoding: .utf8)
    #expect(!after.contains(line), "\(after)")
  }
}

/// An older git takes neither --attr-source nor check-attr's --source, by which the attributes of a commit are read, and ends
/// as for any wrong word: the look at a commit is refused, as a key in a file that other attributes call binary, or a secret
/// in plaintext, would pass by it.
@Test(arguments: [("--attr-source", "2.41"), ("check-attr --source", "2.40")])
func aGitThatReadsNoAttributesOfACommitIsRefused(words: String, since: String) throws {
  try inFolder { home in
    let files = [".gitattributes": "s/** filter=git-crypt\n", "s/a": "PASSWORD=hunter2\n"]
    try inRepository(files) { folder in
      let real = try programOnPath("git")
      try write(
        [
          "bin/git": """
          #!/bin/sh
          case " $* " in
            *" \(words)="*) echo "error: unknown option \\`source'" >&2; exit 129 ;;
            *" --version "*) echo "git version 2.39.5"; exit 0 ;;
          esac
          exec \(real) "$@"

          """
        ], in: home)
      try makeExecutable("\(home)/bin/git")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      func look(_ path: String) throws -> (end: End, said: String) {
        let ran = try oneGate(
          "private-names", "--commit", "HEAD", in: folder, environment: ["PATH": path])
        return (ran.end, ran.log)
      }
      let old = try look("\(home)/bin:\(path)")
      #expect(old.end == .exited(1), "\(old.said)")
      #expect(
        old.said.contains(
          "git \(words) is of git \(since) or later, and git version 2.39.5 answered: install git \(since) or later here"
        ),
        "\(old.said)")
      let new = try look(path)
      #expect(new.end == .exited(66), "\(new.said)")
      #expect(new.said.contains(", s/a: in plaintext\n"), "\(new.said)")
    }
  }
}

/// Another program reads what `one-gate due` prints: it is on standard output with nothing beside it, on a machine that has
/// git and nothing of Swift. A look asks for each list of notes once, as it has one for each of a few refs.
@Test func dueIsAnsweredWithGitAloneAndItsLinesApartFromWhatItSays() throws {
  try inFolder { home in
    let gate = describedGate(describedStep("unit", "true"), systems: ["linux"])
    try inRepository(["src/a": "1", "one-gate.json": gate]) { origin in
      try git(["clone", "--quiet", "--bare", origin, "\(home)/origins/app"], in: home)
    }
    try git(["clone", "--quiet", "\(home)/origins/app", "\(home)/clones/app"], in: home)
    let real = try programOnPath("git")
    try write(
      ["bin/git": "#!/bin/sh\necho \"$*\" >>'\(home)/asked'\nexec \(real) \"$@\"\n"], in: home)
    try makeExecutable("\(home)/bin/git")
    for program in ["env", "sh"] {
      try FileManager.default.createSymbolicLink(
        atPath: "\(home)/bin/\(program)", withDestinationPath: try programOnPath(program))
    }
    func due(_ words: String...) throws -> (end: End, lines: String, said: String) {
      let (lines, said) = ("\(home)/lines", "\(home)/said")
      let end = try Running(
        [try besideTheTests("one-gate"), "due"] + words, in: home,
        environment: .ofThisProcess(adding: [
          "PATH": "\(home)/bin", "HOME": "\(home)/nobody", "TMPDIR": home,
        ]),
        output: .file(lines), errors: .file(said)
      ).wait()
      return (
        end, try String(contentsOfFile: lines, encoding: .utf8),
        try String(contentsOfFile: said, encoding: .utf8)
      )
    }
    let tip = try gitAnswer(["rev-parse", "main"], in: "\(home)/origins/app")
    let line =
      #"{"commit":"\#(tip)","lastPassed":"none","origin":"\#(home)/origins/app","repository":"app","run":"one-gate test --all --note --unattended","system":"Linux"}"#
    let look = try due("--each", "clones")
    #expect(look.end == .exited(0), "\(look.said)")
    #expect(look.lines == "\(line)\n")
    #expect(
      look.said.hasPrefix("one-gate due: app: main is at \(tip.prefix(12)); "), "\(look.said)")
    let lists = try String(contentsOfFile: "\(home)/asked", encoding: .utf8).split(separator: "\n")
      .filter { $0.hasSuffix(" list") }
    #expect(!lists.isEmpty)
    #expect(Set(lists).count == lists.count, "\(lists)")

    try git(["init", "--quiet", "\(home)/clones/no-origin"], in: home)
    let without = try due("--each", "clones")
    #expect(without.end == .exited(75), "\(without.said)")
    #expect(without.lines == "\(line)\n")
    #expect(
      without.said.contains("one-gate due: no-origin: could not be looked at: it has no origin"))

    let refused = try due()
    #expect(refused.end == .exited(1))
    #expect(refused.lines == "")
    #expect(refused.said.contains("one-gate due takes --each and the folder"), "\(refused.said)")
  }
}

/// What an upgrade refuses is met in every clone before it is installed, and no clone is written into.
@Test func standardEachHoldsTheTipOfEachClonesMainAndWritesInNoClone() throws {
  try inFolder { home in
    let clones = "\(home)/clones"
    let good = describedGate(describedStep("unit", "true"))
    for (name, files) in [
      ("good", ["src/a": "1", "one-gate.json": good]),
      ("bad", ["src/a": "1", "one-gate.json": good, "old.sh": "echo  'laid out otherwise'\n"]),
      ("plain", ["a": "1"]), ("former", ["onegate.json": good]),
      ("both", ["one-gate.json": good, "onegate.json": good]),
    ] {
      try inRepository(files) { origin in
        try git(["clone", "--quiet", "--bare", origin, "\(home)/origins/\(name)"], in: home)
      }
      try git(["clone", "--quiet", "\(home)/origins/\(name)", "\(clones)/\(name)"], in: home)
    }
    try git(["clone", "--quiet", "\(home)/origins/plain", "\(clones)/unpublished"], in: home)
    try git(["remote", "remove", "origin"], in: "\(clones)/unpublished")
    try write(["good/old.sh": "echo  'an agent is at work'\n"], in: clones)
    let seen = try gitAnswer(["status", "--porcelain"], in: "\(clones)/good")
    let (end, text) = try oneGate("standard", "--each", "clones", in: home)
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains(
        "gate: good: no .github/workflows/gate.yml stands, and none is asked for, as origin is no"),
      "\(text)")
    #expect(
      text.contains(/gate: good: main at [0-9a-f]{12} meets the standard/),
      "\(text)")
    #expect(
      text.contains(/gate: bad: main at [0-9a-f]{12} does not meet the standard:/),
      "\(text)")
    #expect(text.contains("old.sh"), "\(text)")
    #expect(
      text.contains("gate: plain: left out, as its main has no one-gate.json"),
      "\(text)")
    #expect(
      text.contains(
        "gate: former: left out, as it has not moved to one-gate yet: its main has onegate.json\n"),
      "\(text)")
    #expect(
      text.contains(
        "gate: both: left out, as it has moved to one-gate: its main has one-gate.json, and onegate.json still: put"
      ),
      "\(text)")
    #expect(
      text.contains("gate: unpublished: left out, as it has no origin"), "\(text)"
    )
    #expect(text.contains(" refuses bad, for what each says above"), "\(text)")
    #expect(try gitAnswer(["status", "--porcelain"], in: "\(clones)/good") == seen)

    try FileManager.default.removeItem(atPath: "\(clones)/bad")
    let met = try oneGate("standard", "--each", clones, in: home)
    #expect(met.end == .exited(0), "\(met.log)")
    // one that cannot be looked at is no clone that meets it
    try FileManager.default.removeItem(atPath: "\(home)/origins/good")
    let unseen = try oneGate("standard", "--each", clones, in: home)
    #expect(unseen.end == .exited(1), "\(unseen.log)")
    #expect(unseen.log.contains("gate: good: not looked at: "), "\(unseen.log)")
    for left in ["good", "unpublished"] {
      try FileManager.default.removeItem(atPath: "\(clones)/\(left)")
    }
    let noneHeld = try oneGate("standard", "--each", clones, in: home)
    #expect(noneHeld.end == .exited(0), "\(noneHeld.log)")
    #expect(
      noneHeld.log.hasSuffix(
        "gate: none of both former plain was held to the standard, as each was left out for what is said of it above"
      ),
      "\(noneHeld.log)")
    let none = try oneGate("standard", "--each", in: home)
    #expect(none.end == .exited(1))
    #expect(none.log.contains("is given no folder of clones"), "\(none.log)")
  }
}

/// The program itself: a lock is told of here and in each clone's main, and one under an exception is not. What one-gate
/// test and the standard say of it, and the words of the last line, are held where the rules' stages are seen.
@Test func standardComingTellsOfThePlacesHereAndInEachClonesMain() throws {
  try inFolder { home in
    let good = describedGate(describedStep("unit", "true"))
    let mended = "// one-owner: signal-handler: SIGINT's writes it\nprivate let state = Atomic(0)\n"
    let lock = "let state = Mutex(0)\n"
    for (place, text) in [("clones/kite", lock), ("clones/lark", mended), ("wing", lock)] {
      let origin = "\(home)/origins/\((place as NSString).lastPathComponent)"
      try inRepository(["Sources/A.swift": text, "src/a": "1", "one-gate.json": good]) { made in
        try git(["clone", "--quiet", "--bare", made, origin], in: home)
      }
      try git(["clone", "--quiet", origin, "\(home)/\(place)"], in: home)
    }
    let found = "Sources/A.swift:1: the declaration of state names Mutex"
    let here = try oneGate("standard", "--coming", in: "\(home)/clones/kite")
    #expect(here.end == .exited(1), "\(here.log)")
    #expect(here.log.contains(found), "\(here.log)")
    let none = try oneGate("standard", "--coming", in: "\(home)/clones/lark")
    #expect(none.end == .exited(0), "\(none.log)")

    let each = try oneGate(
      "standard", "--coming", "--each", "clones", "--repository", "wing", in: home)
    #expect(each.end == .exited(1), "\(each.log)")
    for name in ["kite", "wing"] {
      let refused = try Regex("gate: \(name): main at [0-9a-f]{12} does not meet the standard")
      #expect(each.log.contains(refused), "\(each.log)")
    }
    #expect(each.log.contains(found), "\(each.log)")
    #expect(
      each.log.contains(/gate: lark: main at [0-9a-f]{12} meets the standard/),
      "\(each.log)")
    let noFolder = try oneGate("standard", "--coming", "--each", in: home)
    #expect(noFolder.end == .exited(1))
    #expect(
      noFolder.log.contains(
        "one-gate standard --coming --each is given no folder of clones"),
      "\(noFolder.log)")
  }
}

/// A clone in no such folder is held too, and a private repository to having no workflow and a public one to having one,
/// as one-gate test holds them.
@Test func standardEachHoldsACloneElsewhereAndWhetherOneIsToHaveAWorkflow() throws {
  try inFolder { home in
    let program = try besideTheTests("one-gate")
    try FileManager.default.createDirectory(
      atPath: "\(home)/clones", withIntermediateDirectories: true)
    let files = [
      "src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true")),
      ".github/workflows/gate.yml": "a: 1\n",
    ]
    // a public one with no workflow, which the standard refuses too
    let open = [
      "src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true")),
      "old.sh": "echo  'laid out otherwise'\n",
    ]
    for place in ["clones/in", "clones/open", "elsewhere/out", "elsewhere/in"] {
      let name = (place as NSString).lastPathComponent
      let origin = "\(home)/origins/o/\(name).git"
      if !FileManager.default.fileExists(atPath: origin) {
        try inRepository(name == "open" ? open : files) { made in
          try git(["clone", "--quiet", "--bare", made, origin], in: home)
        }
      }
      try git(["clone", "--quiet", origin, "\(home)/\(place)"], in: home)
      try setOriginOnGitHub("git@github.com:o/\(name).git", in: "\(home)/\(place)")
    }
    // GitHub's list, and its ssh, which is given the host and git-upload-pack '<owner>/<name>.git'
    let tools = "\(home)/tools"
    try write(
      [
        "gh":
          "#!/bin/sh\necho asked >>\(home)/asked\nprintf 'o/in\\t\\no/out\\t\\n'\n",
        "ssh": "#!/bin/sh\nfor last; do :; done\ncd \(home)/origins && eval \"$last\"\n",
      ], in: tools)
    for tool in ["gh", "ssh"] {
      try makeExecutable("\(tools)/\(tool)")
    }
    let path = try #require(ProcessInfo.processInfo.environment["PATH"])
    func each(_ words: String...) throws -> (end: End, log: String) {
      try attemptInOneLog(
        [program, "standard", "--each", "clones"] + words, in: home,
        environment: .ofThisProcess(adding: [
          "PATH": "\(tools):\(path)", "GIT_SSH_COMMAND": "\(tools)/ssh",
        ]))
    }
    let (end, text) = try each("--repository", "elsewhere/out")
    #expect(end == .exited(1), "\(text)")
    for name in ["in", "out"] {
      #expect(
        text.contains(".github/workflows/gate.yml is of o/\(name), a private repository"),
        "\(text)")
    }
    #expect(
      text.contains("o/open is not among the private repositories GitHub lists"),
      "\(text)")
    #expect(
      text.contains("write .github/workflows/gate.yml, as\nname: gate\n"),
      "\(text)")
    #expect(text.contains("old.sh"), "\(text)")
    #expect(
      text.contains(" refuses in open out, for what each says above"), "\(text)")
    #expect(try String(contentsOfFile: "\(home)/asked", encoding: .utf8) == "asked\n")

    // as the program names it: on macOS a temporary folder's path is a link's, and its folder's own begins with /private
    let real = try answer(["realpath", home])
    for (words, refusal) in [
      (["--repository", "elsewhere"], "takes a clone's folder, and \(real)/elsewhere is none"),
      (["--repository", "elsewhere/in"], "has the name of another clone given, in"),
      (["--repository"], "takes one folder of clones and after it each clone elsewhere"),
      (["elsewhere"], "takes one folder of clones and after it each clone elsewhere"),
    ] {
      let refused = try attemptInOneLog(
        [program, "standard", "--each", "clones"] + words, in: home)
      #expect(refused.end == .exited(1), "\(refused.log)")
      #expect(refused.log.contains(refusal), "\(refused.log)")
    }
  }
}

/// Runs `work` with a repository whose origin is `origin`, and a PATH whose gh fails and writes what it was asked, and gives
/// whether it was asked anything.
private func gitHubIsAsked(
  origin: String, _ files: [String: String] = ["README.md": "a tool\n"],
  _ work: (_ folder: String, _ path: String) throws -> Void
) throws -> Bool {
  try inRepository(files) { folder in
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let beside = "\(folder)/../beside"
    try write(["gh": "#!/bin/sh\necho \"$*\" >>'\(beside)/asked'\nexit 1\n"], in: beside)
    try makeExecutable("\(beside)/gh")
    let path = try #require(ProcessInfo.processInfo.environment["PATH"])
    try work(folder, "\(beside):\(path)")
    return FileManager.default.fileExists(atPath: "\(beside)/asked")
  }
}

/// The program itself: the text stands alone on standard output, as what reads it publishes it, and the JSON line keeps the
/// fields of the names, of which there are none.
@Test func aTextWithItsKeysReplacedStandsAloneOnStandardOutput() throws {
  let program = try besideTheTests("one-gate")
  let asked = try gitHubIsAsked(origin: "git@github.com:o/tool.git") { folder, path in
    try write(["../beside/report.md": "heron, \(madeUpToken), lark and plover\n"], in: folder)
    let (end, text) = try attemptInOneLog(
      [
        "sh", "-c",
        "\"$0\" private-names --text ../beside/report.md --replaced-by X >../beside/out 2>../beside/err",
        program,
      ], in: folder, environment: .ofThisProcess(adding: ["PATH": path]))
    #expect(end == .exited(0), "\(text)")
    #expect(
      try String(contentsOfFile: "\(folder)/../beside/out", encoding: .utf8)
        == "heron, X, lark and plover\n")
    let told = try String(contentsOfFile: "\(folder)/../beside/err", encoding: .utf8)
    let fields = try #require(
      try JSONSerialization.jsonObject(with: Data(told.utf8)) as? [String: Any], "\(told)")
    #expect(
      Set(fields.keys) == ["replaced", "names", "keys", "said", "file", "bytes", "seconds"])
    #expect(fields["keys"] as? [String: Int] == ["a GitHub token": 1])
    #expect(told.contains(#""names":{}"#), "\(told)")
    #expect(told.contains(#""replaced":0,"#), "\(told)")
  }
  #expect(!asked)
}

/// A word that may be a repository's name, with its owner or alone, is no refusal, and GitHub is asked for no list of them,
/// whatever form the look has.
@Test func wordsThatMayNameARepositoryPassAndGitHubIsNotAsked() throws {
  let asked = try gitHubIsAsked(origin: "git@github.com:o/tool.git") { folder, path in
    let words = "o/heron, a lark and https://github.com/o/plover.git\n"
    for file in ["heron/lark.md", "plover.md"] {
      try write([file: words], in: folder)
      try commit("Of o/heron and lark", in: folder)
    }
    try write(["../text.md": words, "../ids": "HEAD~1\nHEAD\n"], in: folder)
    for given in [
      "--commit HEAD", "--commit HEAD~1 HEAD", "--commit --stdin <../ids", "--text ../text.md",
      "--text ../text.md --replaced-by X",
    ] {
      let ran = try attemptInOneLog(
        ["sh", "-c", "\"$0\" private-names \(given)", try besideTheTests("one-gate")], in: folder,
        environment: .ofThisProcess(adding: ["PATH": path]))
      #expect(ran.end == .exited(0), "\(given): \(ran.log)")
      #expect(
        ran.log.contains("private repositories' names are not looked for"), "\(given): \(ran.log)")
    }
  }
  #expect(!asked)
}

/// Nor does the gate ask for one, committed or not, where its question of the workflow does not arise: off GitHub.
@Test func aGateOffGitHubPassesWordsThatMayNameARepositoryAndDoesNotAskGitHub() throws {
  let gate = describedGate(describedStep("unit", "true"))
  let asked = try gitHubIsAsked(
    origin: "/srv/tool.git", ["src/a": "1", "one-gate.json": gate]
  ) { folder, path in
    try write(["src/b": "of o/heron\n"], in: folder)
    try commit("Of o/heron\n\nGate: none\nUntested: none", in: folder)
    try write(["src/c": "of a lark\n"], in: folder)
    let ran = try oneGate("test", in: folder, environment: ["PATH": path])
    #expect(ran.end == .exited(0), "\(ran.log)")
    #expect(
      ran.log.contains(
        "a file of git-crypt's in plaintext; private repositories' names are not looked for"),
      "\(ran.log)")
    #expect(!ran.log.contains("not committed: "), "\(ran.log)")
  }
  #expect(!asked)
}

/// On GitHub the gate asks for the private repositories once, for its question of the workflow alone, and what a public
/// repository commits or is about to may hold the names that GitHub lists. The stand-in for gh writes each argument on
/// a line of its own, as another --jq would have GitHub answer in columns that are read for others.
@Test func aPublicRepositorysGatePassesPrivateNamesAndAsksGitHubOnceForItsWorkflow() throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository([
    "src/a": "1", "one-gate.json": gate, ".github/workflows/gate.yml": workflowOfAPublicGate,
  ]) { folder in
    try setOriginOnGitHub("https://github.com/o/pub.git", in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["src/heron": "of o/heron and a lark\n"], in: folder)
    try commit("Of o/heron and lark\n\nGate: none\nUntested: none", in: folder)
    try write(["src/lark": "of o/lark and a heron\n"], in: folder)
    let beside = "\(folder)/../beside"
    try write(
      [
        "gh": """
        #!/bin/sh
        printf '%s\\n' "$@" >>'\(beside)/asked'
        printf 'o/heron\\tOf birds\\no/lark\\t\\n'

        """
      ], in: beside)
    try makeExecutable("\(beside)/gh")
    let path = try #require(ProcessInfo.processInfo.environment["PATH"])
    let ran = try oneGate("test", in: folder, environment: ["PATH": "\(beside):\(path)"])
    #expect(ran.end == .exited(0), "\(ran.log)")
    #expect(
      ran.log.contains(
        "gate: o/pub, whose .github/workflows/gate.yml stands, is not among the private repositories GitHub listed"
      ),
      "\(ran.log)")
    #expect(
      ran.log.contains(
        "a file of git-crypt's in plaintext; private repositories' names are not looked for"),
      "\(ran.log)")
    #expect(!ran.log.contains("not committed: "), "\(ran.log)")
    // the arguments of one call: a second would have them here twice
    #expect(
      try String(contentsOfFile: "\(beside)/asked", encoding: .utf8) == """
        api
        --paginate
        user/repos?visibility=private&per_page=100
        --jq
        .[] | [.full_name, .description] | @tsv

        """)
  }
}

@Test func privateNamesIsRunInARepositoryWithNoDescription() throws {
  try inRepository(["a": "1"]) { folder in
    let refused = try oneGate("private-names", in: folder)
    #expect(refused.end != .exited(0))
    #expect(
      refused.log.hasPrefix(
        "one-gate private-names: takes --commit <commit>…, --commit --stdin alone, or --text <file> [--replaced-by <words>]"
      ),
      "\(refused.log)")
  }
}

/// Whatever the program prints goes through one place, which tells a key by its kind.
@Test func aKeyInAWordTheProgramRefusesIsToldByItsKind() throws {
  try inRepository(["a": "1"]) { folder in
    let refused = try oneGate(madeUpToken, in: folder)
    #expect(refused.end != .exited(0))
    #expect(refused.log.contains("<a GitHub token>"), "\(refused.end)")
    #expect(!showsAnyOfTheToken(refused.log))
  }
}

#if os(Linux)
  /// In a folder whose name strace escapes and a shell would end a word at. Of the steps, `left` leaves a program
  /// running that opens a file once the last step runs, and `made`, the last, waits for that and reads what it wrote
  /// itself.
  @Test(.startsAStrace) func readsNamesTheFileAStepOpensAndItsReadsDoNot() throws {
    // each ends by itself where the other never comes to it
    func waits(for file: String, upTo seconds: Int) -> String {
      "n=0; until [ -e \(file) ]; do n=$((n + 1)); [ $n -lt \(20 * seconds) ] || exit 3; sleep 0.05; done"
    }
    // nobody waits for the program of `left` any more by then: a traced run is ended after three times that bound
    let pastEveryRun = 6 * Int(programTimeBound / .seconds(1))
    let steps = [
      ("whole", "cat a"), ("misses", "cat a b"),
      (
        "left",
        "setsid sh -c '\(waits(for: ".build/last", upTo: pastEveryRun)); cat late; : >.build/read; sleep 900; "
          + "echo 1 >.build/outlived' >/dev/null 2>&1 &"
      ),
      ("native", "cd kit && swift test --build-system native"),
      (
        "made",
        ": >.build/last; echo 1 >made; cat made; echo 1 >c; \(waits(for: ".build/read", upTo: 300))"
      ),
    ].map { describedStep($0.0, $0.1, reads: "a") }
    try inRepository([
      ".gitignore": ".build/\n", ".build/a": "", "a": "1", "b": "1", "c": "1", "late": "1",
      "kit/Package.swift": """
      // swift-tools-version: 6.2
      import PackageDescription

      let package = Package(name: "kit", targets: [.testTarget(name: "KitTests")])

      """,
      "kit/Tests/KitTests/KitTests.swift": "import Testing\n\n@Test func checks() {}\n",
      "one-gate.json": describedGate(steps.joined(separator: ",\n"), part: "p", systems: ["linux"]),
    ]) { made in
      let folder = "\(made)-é 'q"
      try FileManager.default.moveItem(atPath: made, toPath: folder)
      defer { try? FileManager.default.moveItem(atPath: folder, toPath: made) }
      let (end, text) = try oneGate("reads", in: folder)
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains(
          "p/misses reads files its reads do not name:\n  b, which it opened\n"),
        "\(text)")
      #expect(
        text.contains(
          "p/left reads files its reads do not name:\n  late, which it opened\n"),
        "\(text)")
      let native = try #require(
        text.range(of: "p/native reads files its reads do not name:\n"))
      #expect(
        text[native.upperBound...].contains("  kit/Tests/KitTests/KitTests.swift, "),
        "\(text)")
      #expect(!text.contains("p/whole reads"))
      #expect(!text.contains("p/made reads"))
      // the program left running is not waited for
      #expect(!FileManager.default.fileExists(atPath: "\(folder)/.build/outlived"))
      let records = try gitAnswer(
        ["rev-parse", "--path-format=absolute", "--git-path", "gate-records"], in: folder)
      #expect(!FileManager.default.fileExists(atPath: records))
    }
  }

  /// Git opens a file whole where the index does not tell by its times that it is as it was: one written no earlier than the
  /// index, and one whose times are others. No change of it changes what such a step does, so git is to have nothing to open;
  /// what a step reads beside it, by itself or through git, is told.
  @Test(.startsAStrace, arguments: [true, false])
  func aFileThatGitAloneOpenedForItsIndexIsNotInWhatAStepReads(isWrittenAsTheIndexWas: Bool) throws
  {
    let steps = [
      ("asks", "git status -s"), ("reads", "git status -s; cat b"),
      ("through", "git status -s; git hash-object b"),
    ].map { describedStep($0.0, $0.1, reads: "a") }
    try inRepository([
      "a": "1", "b": "1",
      "one-gate.json": describedGate(steps.joined(separator: ",\n"), part: "p", systems: ["linux"]),
    ]) { folder in
      func write(_ path: String, at seconds: TimeInterval) throws {
        try FileManager.default.setAttributes(
          [.modificationDate: Date(timeIntervalSince1970: seconds)],
          ofItemAtPath: "\(folder)/\(path)")
      }
      let files = ["a", "b", "one-gate.json"]
      for file in files { try write(file, at: 1_500_000_000) }
      try git(["update-index", "--refresh"], in: folder)
      if isWrittenAsTheIndexWas {
        try write(".git/index", at: 1_500_000_000)
      } else {
        for file in files { try write(file, at: 1_400_000_000) }
      }
      let (end, text) = try oneGate("reads", in: folder)
      #expect(end == .exited(1), "\(text)")
      #expect(!text.contains("p/asks reads files"), "\(text)")
      for step in ["reads", "through"] {
        #expect(
          text.contains(
            "p/\(step) reads files its reads do not name:\n  b, which it opened\n"),
          "\(text)")
      }
    }
  }

  /// The first line tells that the whole gate runs, and how long it took where the clone holds the time of a run, with whose
  /// machine that ran on. The run is given the variable that tells GitHub's, empty for a machine of one's own, as the tests
  /// themselves run on both.
  @Test(.startsAStrace, arguments: [("true", "GitHub's"), ("", "own")])
  func readsSaysFirstThatTheWholeGateRunsAndHowLongItTook(onGitHub: String, machine: String) throws
  {
    try inRepository([
      "a": "1",
      "one-gate.json": describedGate(
        describedStep("s", "cat a", reads: "a"), part: "p", systems: ["linux"]),
    ]) { folder in
      func firstLine() throws -> String {
        let (end, text) = try oneGate("reads", in: folder)
        #expect(end == .exited(0), "\(text)")
        return String(text.split(separator: "\n").first ?? "")
      }
      let runs =
        "gate: every check and step of the gate that Linux runs is run now, under strace, whatever passed; "
      let none = try firstLine()
      #expect(
        none
          == runs
          + "how long that takes is not known, as this clone holds the time of no run of them all that passed (one-gate "
          + "times fetches origin's)")
      let all = try oneGate(
        "test", "--all", in: folder,
        environment: ["ONE_GATE_CONTAINER": "a test", "GITHUB_ACTIONS": onGitHub])
      #expect(all.end == .exited(0), "\(all.log)")
      let known = try firstLine()
      #expect(
        known.hasPrefix("\(runs)untraced, the last run of them all that passed took "), "\(known)")
      #expect(
        known.wholeMatch(of: /.* took \d+ s, begun at [^ ]+Z \(Linux, .*; [^;]+, \d+ cores\)/)
          != nil,
        "\(known)")
      #expect(known.contains("; \(machine), "), "\(known)")
    }
  }

  /// A traced run that ran no test step is told by its own end on the last line of one-gate reads, which a program that
  /// keeps the end alone has of it: a check that stopped its part, or a refusal before any part, here of a worktree's link
  /// that git would not ignore.
  @Test(.startsAStrace) func readsThatJudgedNothingNamesTheEndOfTheTracedRun() throws {
    func lastLine(in folder: String) throws -> String {
      let (end, text) = try oneGate("reads", in: folder)
      #expect(end == .exited(69), "\(text)")
      return String(text.split(separator: "\n").last ?? "")
    }
    try inRepository([
      ".gitignore": "/data/\n", "a": "1",
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\nLABEL one-gate.reads=\"data\"\n",
      "one-gate.json": describedGate(
        describedStep("s", "true", reads: "a"), part: "p", systems: ["linux"],
        checks: [describedCheck("c", "echo the check fails; exit 1")]),
    ]) { folder in
      let stopped = try lastLine(in: folder)
      #expect(
        stopped.hasPrefix(
          "gate: the run ended with exit status 1 (stopped at p/c) before any test step"),
        "\(stopped)")
      try write(["data/x": "1"], in: folder)
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      let refused = try lastLine(in: worktree)
      #expect(
        refused.hasPrefix("gate: the run ended with exit status 1 (refused: "), "\(refused)")
      #expect(refused.contains("write /data in .gitignore"), "\(refused)")
    }
  }

  @Test(.startsAStrace) func readsInAProcessThatIsTracedRunsNoStepAndSaysWhatTracesIt() throws {
    try inRepository([
      "a": "1",
      "one-gate.json": describedGate(
        describedStep("s", ": >../ran", reads: "a"), part: "p", systems: ["linux"]),
    ]) { folder in
      let (end, text) = try attemptInOneLog(
        ["strace", "-f", "-o", "/dev/null", "env"] + onThisMachine() + [
          try besideTheTests("one-gate"), "reads",
        ], in: folder)
      #expect(end == .exited(69), "\(text)")
      #expect(
        text.wholeMatch(
          of:
            /gate: one-gate reads ran no step: this process is traced by process [0-9]+ \(strace\), and a process has one tracer only, so the strace it runs the steps under cannot start\. Run one-gate reads outside of that, .*/
        ) != nil, "\(text)")
      #expect(!FileManager.default.fileExists(atPath: "\(folder)/../ran"), "\(text)")
    }
  }

  /// A test that starts a strace skips in a traced gate, so a pass there would have the next run skip its step. A gate that
  /// a step of a traced one starts in another repository, as the tests of a gate do, records its own as ever.
  @Test(.startsAStrace) func aGateThatIsTracedRecordsNoPassAndOneItsStepStartsElsewhereDoes() throws
  {
    let program = try besideTheTests("one-gate")
    func gate(_ script: String) -> [String: String] {
      [
        "a": "1",
        "one-gate.json": describedGate(
          describedStep("s", script, reads: "a"), part: "p", systems: ["linux"]),
      ]
    }
    try inRepository(gate("echo ran >>../inner-ran")) { inner in
      try inRepository(
        gate("echo ran >>../ran; cd '\(inner)' && env -u ONE_GATE_CONTAINER '\(program)' test")
      ) { folder in
        func ran(_ file: String) -> Int {
          ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n").count
        }
        // the changed steps, and as in the container the whole, which records a pass of the tree
        for (count, words) in [(1, ["test"]), (2, ["test", "--all"])] {
          let (end, text) = try attemptInOneLog(
            ["strace", "-f", "-o", "/dev/null", "env"]
              + (words.count > 1 ? ["ONE_GATE_CONTAINER=a test"] : onThisMachine())
              + [program] + words, in: folder)
          #expect(end == .exited(0), "\(text)")
          let said = text.matches(
            of:
              /gate: no .*, as this process is traced by process [0-9]+ \(strace\), and tests .* under a tracer.*; run it where nothing traces it to have its passes recorded\n/
          )
          #expect(said.count == 1, "\(text)")
          #expect(ran("\(folder)/../ran") == count, "\(text)")
          // they are not those of the steps, which a tracer slows
          let times = "\(folder)/.git/gate-records/times"
          #expect(!FileManager.default.fileExists(atPath: times), "\(text)")
          #expect(
            text.contains("gate: how long each step took is kept nowhere, as ")
              == words.contains("--all"), "\(text)")
        }
        // a shell that a gate of another tracer left running holds that one's name
        let (end, text) = try attemptInOneLog(
          ["strace", "-f", "-o", "/dev/null", "env"] + onThisMachine()
            + ["ONE_GATE_TRACED_GATE=1 1", program, "test"], in: folder)
        #expect(end == .exited(0), "\(text)")
        #expect(
          text.contains(", as this process is traced by process "), "\(text)")
        // the gate inside passed once for its files, in the first
        #expect(ran("\(inner)/../inner-ran") == 1)
        let untraced = try oneGate("test", in: folder)
        #expect(untraced.end == .exited(0), "\(untraced.log)")
        #expect(ran("\(folder)/../ran") == 4, "\(untraced.log)")
        let again = try oneGate("test", in: folder)
        #expect(ran("\(folder)/../ran") == 4, "\(again.log)")
      }
    }
  }

  /// A worktree git added holds none of the main checkout's ignored files: they are linked there for a run on the
  /// machine, are no file of the repository its reads could miss, and stay after it.
  @Test(.startsAStrace) func readsInAWorktreeReadsTheMainCheckoutsIgnoredFiles() throws {
    try inRepository([
      ".gitignore": "/data\n*.bin\n", "a": "1",
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\nLABEL one-gate.reads=\"data rom.bin\"\n",
      "one-gate.json": describedGate(
        describedStep("data", "ls data && cat data/x rom.bin", reads: "a"), part: "p",
        systems: ["linux"]),
    ]) { folder in
      try write(["data/x": "1", "rom.bin": "1"], in: folder)
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      let (end, text) = try oneGate("reads", in: worktree)
      #expect(end == .exited(0), "\(text)")
      let here = try answer(["realpath", worktree])
      #expect(
        text.contains(
          "gate: \(here)/data \(here)/rom.bin linked to the clone's main checkout "),
        "\(text)")
      #expect(
        text.contains("gate: 1 test steps opened no file that their reads do not name"),
        "\(text)")
      // the links stay, for the later runs here
      let main = try answer(["realpath", folder])
      #expect(
        try FileManager.default.destinationOfSymbolicLink(atPath: "\(worktree)/data")
          == "\(main)/data")
      // and a run of the changed steps there, on the machine itself
      let tested = try oneGate("test", in: worktree)
      #expect(tested.end == .exited(0), "\(tested.log)")
      #expect(tested.log.contains("p: data passed"), "\(tested.log)")
      #expect(try gitAnswer(["status", "--porcelain"], in: worktree) == "")
      #expect(
        !tested.log.contains(" linked to the clone's main checkout "),
        "\(tested.log)")
    }
  }

  private func withFakeDocker(
    _ script: String, _ work: (_ folder: String, _ environment: [String: String]) throws -> Void
  ) throws {
    try inRepository([
      ".gitignore": "/fakebin/\n", "src/a": "1",
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n",
      "one-gate.json": describedGate(describedStep("unit", "true"), systems: ["linux"]),
      "fakebin/docker": "#!/bin/sh\n\(script)\n",
    ]) { folder in
      try makeExecutable("\(folder)/fakebin/docker")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
      try work(folder, ["PATH": "\(folder)/fakebin:\(path)"])
    }
  }

  @Test func aRefusedDockerNamesTheDockerGroupFix() throws {
    try withFakeDocker(
      "echo 'permission denied while trying to connect to the Docker daemon socket' >&2; exit 1"
    ) { folder, environment in
      let (end, text) = try oneGate("test", "--all", in: folder, environment: environment)
      #expect(end == .exited(1))
      #expect(
        text.contains("this user needs to be in the group docker"), "\(text)")
    }
  }

  /// Some of docker's command lines end with 0 where its service refuses them, and answer nothing: no container of
  /// a run is begun on that, and what docker wrote is told.
  @Test func aDockerThatAnswersNothingAndEndsWithNoughtIsRefusedWithItsError() throws {
    try withFakeDocker(
      """
      echo "$1" >>"${0%/*}/calls"
      [ "$1" != info ] || echo 'ERROR: the planted service is away' >&2
      """
    ) { folder, environment in
      let (end, text) = try oneGate("test", "--all", in: folder, environment: environment)
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("ERROR: the planted service is away"), "\(text)")
      #expect(
        text.contains(
          "ended with exit status 0 and answered nothing: docker does not answer"),
        "\(text)")
      let calls = try String(contentsOfFile: "\(folder)/fakebin/calls", encoding: .utf8)
      #expect(calls == "info\n")
    }
  }

  /// One that is there and hangs is stopped at the bound of the question, and the refusal says what mends that.
  @Test func aDockerThatHangsIsRefusedAtTheBoundOfTheQuestion() throws {
    try withFakeDocker("exec sleep 900") { folder, environment in
      let (end, text) = try attemptInOneLog(
        [try besideTheTests("interrupted-gate"), "asks-docker", "1"], in: folder,
        environment: .ofThisProcess(adding: environment))
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains("gave no answer in 1 s and was stopped: docker does not answer"),
        "\(text)")
      #expect(text.contains("start it anew where it is there"), "\(text)")
      #expect(!text.contains("answered nothing"), "\(text)")
    }
  }

  /// Two runs that begin at once find the same container of a dead one, and one of them deletes it first. The run goes on
  /// all the same, to the copy of its own program for the container, where the one beside these tests is refused, as it
  /// has none of Swift's libraries in it.
  @Test func whatCannotBeDeletedOfADeadRunIsSaidAndStopsNoRun() throws {
    let dead = try answer(["sh", "-c", "echo $$"])
    let script = """
      case "$1" in
        info) echo systemd ;;
        ps) echo "gate-\(dead)-aaaaaaaa \(dead)" ;;
        rm) echo "No such container" >&2; exit 1 ;;
        images) echo "sha256:dead0000" ;;
        image) echo "\(dead)" ;;
        rmi) echo "image is being used" >&2; exit 1 ;;
      esac
      """
    try withFakeDocker(script) { folder, environment in
      let (_, text) = try oneGate("test", "--all", in: folder, environment: environment)
      #expect(
        text.contains(" reads Swift's libraries from this machine ("), "\(text)")
      #expect(text.contains("is not deleted: No such container"), "\(text)")
      #expect(text.contains("is not deleted: image is being used"), "\(text)")
      // not of a folder: those are the machine's own, where a run that was killed may have left one for this to delete
      #expect(!text.contains("gate: deleted the "), "\(text)")
    }
  }
#endif

#if os(Linux)
  /// A strace that is there and does not run is not told as one to install.
  @Test(.startsAStrace) func aStraceThatDoesNotRunIsToldWithItsOwnWords() throws {
    try inRepository(["src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true"))])
    { folder in
      let programs = "\(folder)/.git/programs"
      try write(["strace": "#!/bin/sh\necho 'cannot load a library' >&2\nexit 3\n"], in: programs)
      try makeExecutable("\(programs)/strace")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      let (end, text) = try oneGate(
        "reads", in: folder, environment: ["PATH": "\(programs):\(path)"])
      #expect(end == .exited(69), "\(text)")
      #expect(
        text.contains("strace --version ended with exit status 3, so it ran no step: "),
        "\(text)")
      #expect(text.contains("cannot load a library"), "\(text)")
    }
  }
#endif
