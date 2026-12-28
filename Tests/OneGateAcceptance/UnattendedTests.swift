import Foundation
import OneGate
import OneGateFixtures
import Testing

private let system = GateSystem.current.rawValue

/// A clone as another program makes it on the machine a whole gate is sent to: `origin` is where the notes go, and the
/// runs' outputs are kept in `home`.
private struct Sent {
  let origin: String
  let clone: String
  let home: String

  /// As in the container, which the whole gate on Linux is run in, as no test here has docker.
  func oneGate(_ words: String...) throws -> (end: End, log: String) {
    try attemptInOneLog(
      ["\(try folderOfOneGate())/one-gate"] + words, in: clone,
      // a gate that is killed leaves its folder, which goes with the test's
      environment: .ofThisProcess(adding: [
        "ONE_GATE_CONTAINER": "a test", "HOME": home, "TMPDIR": home,
      ]))
  }

  func unattended() throws -> (end: End, text: String, last: String) {
    let ran = try oneGate("test", "--all", "--note", "--unattended")
    return (ran.end, ran.log, String(ran.log.split(separator: "\n").last ?? ""))
  }

  /// With `programs`, each a shell's lines by its name, first on the PATH, out of the folder `bin` of the home. `isInside`
  /// says that it is as in the container.
  func oneGate(
    beside programs: [String: String], isInside: Bool = true, _ words: String...
  ) throws -> (end: End, log: String) {
    try running(
      "\(try folderOfOneGate())/one-gate", beside: programs, isInside: isInside, words)
  }

  func running(
    _ program: String, beside programs: [String: String], isInside: Bool = true, _ words: [String]
  ) throws -> (end: End, log: String) {
    for (name, script) in programs {
      try write(["bin/\(name)": "#!/bin/sh\nbeside=${0%/*}\n\(script)\n"], in: home)
      try makeExecutable("\(home)/bin/\(name)")
    }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    return try attemptInOneLog(
      ["env"] + (isInside ? ["ONE_GATE_CONTAINER=a test"] : onThisMachine())
        + [program] + words, in: clone,
      environment: .ofThisProcess(adding: ["HOME": home, "PATH": "\(home)/bin:\(path)"]),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
  }

  /// With nothing that names a committer to git but the clone's own configuration and `given`, variables as env takes
  /// them.
  func withNoNameOfGits(naming given: [String], _ words: String...) throws -> (
    end: End, log: String
  ) {
    try attemptInOneLog(
      ["env"]
        + ["GIT_COMMITTER_NAME", "GIT_COMMITTER_EMAIL", "EMAIL", "XDG_CONFIG_HOME"].flatMap {
          ["-u", $0]
        }
        + given + ["\(try folderOfOneGate())/one-gate"] + words, in: clone,
      environment: .ofThisProcess(adding: [
        "ONE_GATE_CONTAINER": "a test", "HOME": home, "GIT_CONFIG_NOSYSTEM": "1",
      ]))
  }

  #if os(Linux)
    /// As on a machine whose docker is the script `docker`, which has the whole gate begin outside its container.
    func oneGate(withDocker docker: String, _ words: String...) throws -> (
      end: End, log: String
    ) {
      try write(["bin/docker": "#!/bin/sh\n\(docker)\n"], in: home)
      try makeExecutable("\(home)/bin/docker")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      return try attemptInOneLog(
        ["env"] + onThisMachine() + ["\(try folderOfOneGate())/one-gate"] + words, in: clone,
        environment: .ofThisProcess(adding: ["HOME": home, "PATH": "\(home)/bin:\(path)"]))
    }

    /// Of a gate that begins a container for each of its tries, by a docker that runs the container's program here, in the
    /// folders the container is given as its home and its checkout, below a folder `containers`, by which a step tells that
    /// it is in one (`inAContainer`). The gate is the one beside the tests, as the program that is given to a container is
    /// refused where it reads Swift's libraries from the machine. A step that adds a line to the file `$RAN` each time it
    /// runs is counted by `timesRan`. A pass is recorded for the program that gave it, so where a run of every step in the
    /// container is to pass, that is the program that began it (`passesInside`).
    /// `afterwards` is run in the checkout the container was given, once its program has ended. `before` are lines of the
    /// docker's that come first, its words in `$*`.
    func unattendedInAContainer(
      passesInside: Bool = false, afterwards: String = "true", before: String = ""
    ) throws -> (end: End, log: String) {
      let inside =
        passesInside
        ? "'\(try besideTheTests("interrupted-gate"))' as-one-gate"
        : "'\(try folderOfOneGate())/one-gate'"
      let docker = """
        #!/bin/sh
        home=${0%/bin/*}
        \(before)
        case "$1 $2" in
          "info "*) echo systemd ;;
          "build "*)
            while [ "$1" != --iidfile ]; do shift; done
            echo sha256:made >"$2" ;;
          "run --rm")
            case "$*" in *" cat "*) echo "root:x:0:0" ;; *) swift --version ;; esac ;;
          "rm --force") echo "$4" ;;
          "run --name")
            for word; do [ "$before" != --workdir ] || root=$word; before=$word; done
            while [ "$1" != sha256:made ]; do
              case "$1 $2" in
                "--volume "*":$home") inner=${2%:*} ;;
                "--volume "*":$root") checkout=${2%:*} ;;
                "--env "*)
                  value=${2#*=}
                  case $value in "$home"*) value=$inner${value#"$home"} ;; esac
                  export "${2%%=*}=$value" ;;
              esac
              shift
            done
            shift 2
            cd "$checkout" || exit 1
            CFFIXED_USER_HOME=$inner \(inside) "$@"
            ended=$?
            \(afterwards)
            exit $ended ;;
        esac

        """
      try write(["bin/docker": docker], in: home)
      try makeExecutable("\(home)/bin/docker")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      return try attemptInOneLog(
        [try besideTheTests("interrupted-gate"), "unattended"], in: clone,
        environment: .ofThisProcess(adding: [
          "ONE_GATE_CONTAINER": "a test", "HOME": home, "CFFIXED_USER_HOME": home,
          // the program makes a folder of the run's own, which this one does not
          "TMPDIR": home,
          "PATH": "\(home)/bin:\(path)", "RAN": "\(home)/ran",
        ]))
    }
  #endif

  /// All that the second try printed of the unattended run that printed `text`.
  func outputOfTheSecondTry(in text: String) throws -> String {
    let files = try filesOfAllItPrinted(in: text)
    try #require(files.count == 2, "\(text)")
    return try String(contentsOfFile: files[1], encoding: .utf8)
  }

  /// The lines of the file `ran` of the home folder.
  func timesRan() -> Int {
    let lines = try? String(contentsOfFile: "\(home)/ran", encoding: .utf8)
    return (lines ?? "").split(separator: "\n").count
  }

  /// A commit of the files, checked out here and main on origin.
  func push(_ files: [String: String]) throws {
    try write(files, in: clone)
    try commit("a later commit", in: clone)
    try git(["checkout", "--quiet", "--detach"], in: origin)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: clone)
  }

  /// Why the commit failed, by the note's section of this system: its lines but the first, which holds a time.
  func failure() throws -> [String] {
    let note = try #require(note("gate-failed"))
    let lines = note.split(separator: "\n").map(String.init)
    try #require(lines.count > 2, "\(note)")
    try #require(lines[0] == "-- \(system)", "\(note)")
    try #require(
      lines[1].hasPrefix("one-gate test --all --note --unattended, OneGate "), "\(note)")
    return Array(lines.dropFirst(2))
  }

  func note(_ ref: String) -> String? {
    try? gitAnswer(["notes", "--ref=\(ref)", "show", "main"], in: origin)
  }
}

extension Sent {
  /// Beside the clone's own checkout, of the same commit and named `other`.
  fileprivate func anotherWorktree() throws -> Sent {
    let other = "\(URL(fileURLWithPath: clone).deletingLastPathComponent().path)/other"
    try git(["worktree", "add", "--quiet", "--detach", other], in: clone)
    return Sent(origin: origin, clone: other, home: home)
  }
}

/// `script` is the gate's one step, `src/unit`.
private func withAGate(
  _ script: String, checks: [String] = [], files: [String: String] = [:],
  _ work: (Sent) throws -> Void
) throws {
  let gate = describedGate(describedStep("unit", script), checks: checks)
  try inRepository(["src/a": "1", "one-gate.json": gate].merging(files) { $1 }) { origin in
    let folder = URL(fileURLWithPath: origin).deletingLastPathComponent().path
    let sent = Sent(origin: origin, clone: "\(folder)/clone", home: "\(folder)/home")
    try FileManager.default.createDirectory(atPath: sent.home, withIntermediateDirectories: true)
    try git(["clone", "--quiet", origin, sent.clone], in: folder)
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: sent.clone)
    }
    try work(sent)
  }
}

/// A note is built in a ref of the clone's own, which no signal leaves: one that comes as git has written it of what
/// origin's has, one in its push, whose git it then ends, or one in its deletion, whose git goes on to its end.
@Test(arguments: ["writing", "push", "deletion"])
func aSignalInTheMakingOfANoteLeavesNoRefOfIt(at: String) throws {
  try withAGate("true") { sent in
    try git(
      ["notes", "--ref=gate/\(system.lowercased())", "add", "--message", "of another run", "main"],
      in: sent.origin)
    let git = """
      now=
      case " $* " in
        *" push "*) now=push ;;
        *" update-ref -d refs/notes/gate-unpushed/"*) now=deletion; echo "$*" >>"$beside/deletions" ;;
        *" update-ref refs/notes/gate-unpushed/"*) now=writing ;;
      esac
      if [ "$now" = \(at) ] && [ ! -e "$beside/refs" ]; then
        [ $now != writing ] || /usr/bin/git "$@"
        /usr/bin/git for-each-ref "--format=%(refname)" >"$beside/refs"
        kill -TERM $PPID
        sleep \(at == "deletion" ? 1 : 900)
      fi
      exec /usr/bin/git "$@"
      """
    let ran = try sent.oneGate(beside: ["git": git], "test", "--all", "--note")
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.log)")
    #expect(
      ran.log.contains("\ngate: ended by SIGTERM, exit status 143, "),
      "\(ran.log)")
    #expect(!ran.log.contains("was not started"), "\(ran.log)")
    let own = "refs/notes/gate-unpushed/"
    let atTheSignal = try String(contentsOfFile: "\(sent.home)/bin/refs", encoding: .utf8)
    #expect(atTheSignal.contains(own), "\(atTheSignal)")
    let after = try gitAnswer(["for-each-ref", "--format=%(refname)"], in: sent.clone)
    #expect(!after.contains(own), "\(after)")
    let deletions = try String(contentsOfFile: "\(sent.home)/bin/deletions", encoding: .utf8)
    // each note's ref is of its own, and git is asked once for the deletion of each
    let asked = deletions.split(separator: "\n")
    #expect(!asked.isEmpty, "\(ran.log)")
    #expect(Set(asked).count == asked.count, "\(deletions)")
  }
}

/// Whose step `build` ships two files, tested by its step `uses`.
private let gateThatShips = [
  "one-gate.json": describedGate(
    describedStep("build", "mkdir -p out && echo 1 >out/one && echo 2 >out/two")
      .replacingOccurrences(
        of: #""fix""#,
        with: #""ships": { "files": ["out/one", "out/two"], "tested-by": ["uses"] },"#
          + "\n          \"fix\""), describedStep("uses", "cat out/one out/two")),
  ".gitignore": "/out/\n",
]

/// A question to git that a signal ended or kept from its start.
private struct QuestionAtASignal: CustomTestStringConvertible, Sendable {
  let testDescription: String
  var gate = ["one-gate.json": describedGate(describedStep("unit", "true"))]
  /// The runs of one-gate, no signal in them, before the one that is signalled, and what is written after them.
  var before: [[String]] = []
  /// How each of them ends.
  var endOfThoseBefore = End.exited(0)
  var written: [String: String] = [:]
  let words: [String]
  var isInside = true
  /// The shell's pattern of the question, among git's words.
  let question: String
  /// The shell's lines that git is in its place, where no signal comes.
  var answers = ""
  /// What is not to be said, as it would be the answer "there is none".
  let untrue: String
  /// It is true of each time that git answered before the signal, and said of it as it comes.
  var isSaidOfTheTimesBefore = false

  static let all = [
    QuestionAtASignal(
      testDescription: "of the commit that holds the files that shipped", gate: gateThatShips,
      before: [["test", "--all"]], words: ["test", "--all"],
      question: "* rev-parse --verify --quiet HEAD^{commit}*",
      untrue: "no commit holds the files, so it runs again"),
    QuestionAtASignal(
      testDescription: "of the files a step failed for at the last commit",
      gate: [
        "one-gate.json": describedGate(
          describedStep("unit", "exit 1").replacingOccurrences(
            of: #""fix""#, with: "\"only-in-all\": true,\n          \"fix\""))
      ], before: [["test", "--all"]], endOfThoseBefore: .exited(1), written: ["src/a": "2"],
      words: ["test"],
      question: "* rev-parse --verify --quiet HEAD^{commit}^{tree}",
      untrue: "it runs in one-gate test --all alone"),
    QuestionAtASignal(
      testDescription: "of the note a pass has, asked by a run that notes none",
      // by which a run on Linux finds the pass before it asks docker
      gate: [
        "one-gate.json": describedGate(describedStep("unit", "true")),
        "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n",
      ],
      before: [["test", "--all", "--note"]], words: ["test", "--all"], isInside: false,
      question: "* notes --ref=refs/notes/gate/* show *",
      untrue: "this clone knows no note of this pass"),
    // another run's note is there after each push, and this one's own ref never holds one, so it is pushed three times
    QuestionAtASignal(
      testDescription: "of the note that was pushed", words: ["test", "--all", "--note"],
      question: "* notes --ref=refs/notes/gate/* show *",
      answers: """
        case "$*" in
          *" notes --ref=refs/notes/gate/"*" show "*) echo another; exit 0 ;;
          *" notes --ref=refs/notes/gate-unpushed/"*" show "*) exit 1 ;;
        esac
        """,
      untrue: "origin does not give back the note pushed", isSaidOfTheTimesBefore: true),
  ]
}

/// Each time a run asks it is one the signal comes at in turn, until a run has asked no more often.
@Test(arguments: QuestionAtASignal.all)
private func whatASignalKeptGitFromAnsweringIsNotToldAsNone(_ asked: QuestionAtASignal) throws {
  try withAGate("true", files: asked.gate) { sent in
    for words in asked.before {
      let ran = try attemptInOneLog(
        ["\(try folderOfOneGate())/one-gate"] + words, in: sent.clone,
        environment: .ofThisProcess(adding: ["ONE_GATE_CONTAINER": "a test", "HOME": sent.home]))
      try #require(ran.end == asked.endOfThoseBefore, "\(ran.log)")
    }
    try write(asked.written, in: sent.clone)
    var time = 0
    while true {
      time += 1
      let git = """
        case "$*" in \(asked.question.replacingOccurrences(of: " ", with: "\\ ")))
          echo asked >>"$beside/asked-\(time)"
          if [ "$(wc -l <"$beside/asked-\(time)")" -eq \(time) ]; then
            : >"$beside/signalled-\(time)"
            kill -TERM $PPID
            sleep 900
          fi ;;
        esac
        \(asked.answers)
        exec /usr/bin/git "$@"
        """
      let ran = try sent.running(
        "\(try folderOfOneGate())/one-gate", beside: ["git": git], isInside: asked.isInside,
        asked.words)
      guard FileManager.default.fileExists(atPath: "\(sent.home)/bin/signalled-\(time)") else {
        break
      }
      #expect(ran.end == .exited(128 + SIGTERM), "\(ran.log)")
      let said = ran.log.components(separatedBy: asked.untrue).count - 1
      #expect(
        said == (asked.isSaidOfTheTimesBefore ? time - 1 : 0),
        "at the time \(time): \(ran.log)")
      #expect(
        !ran.log.contains("was not started"), "at the time \(time): \(ran.log)")
      try #require(time < 20, "\(ran.log)")
    }
    #expect(time > 1, "it was never asked")
  }
}

/// Git is asked for the folder of the records, which the line of each deletion names, before the first: asked after one,
/// a signal would have that deletion told as one that failed.
@Test func aSignalBeforeOlderShippedFilesAreDeletedTellsOfNoDeletionThatFailed() throws {
  try withAGate("true", files: gateThatShips) { sent in
    // of no worktree, one more than are kept
    let older = (1...4).map { "\(String(repeating: "\($0)", count: 40))-\(system)" }
    let kept = "\(sent.clone)/.git/gate-shipped"
    for name in older {
      try FileManager.default.createDirectory(
        atPath: "\(kept)/\(name)", withIntermediateDirectories: true)
    }
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: sent.clone)
    let git = """
      case "$*" in *" --git-common-dir")
        if [ -e "\(kept)/\(tree)-\(system)" ] && [ ! -e "$beside/signalled" ]; then
          : >"$beside/signalled"
          kill -TERM $PPID
          sleep 900
        fi ;;
      esac
      exec /usr/bin/git "$@"
      """
    let ran = try sent.oneGate(beside: ["git": git], "test", "--all")
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.log)")
    #expect(ran.log.contains("gate: kept out/one out/two "), "\(ran.log)")
    #expect(!ran.log.contains("is not deleted"), "\(ran.log)")
    let left = try FileManager.default.contentsOfDirectory(atPath: kept)
    #expect(left.count == older.count + 1, "\(left)")
  }
}

/// The commits since the last pass are asked for as a failure is told, which would be lost with an error: the text says
/// that a signal came first, and how they are listed.
@Test func aSignalAsTheCommitsAreListedIsSaidWithTheCommandThatListsThem() throws {
  try withAGate("true") { sent in
    let commit = try gitAnswer(["rev-parse", "HEAD"], in: sent.clone)
    let git =
      "case \"$*\" in *\" log \"*) kill -TERM $PPID; sleep 900 ;; esac; exec /usr/bin/git \"$@\""
    let ran = try sent.running(
      try besideTheTests("interrupted-gate"), beside: ["git": git], ["commits-said", commit])
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.log)")
    #expect(
      ran.log.contains(
        "a signal ended one-gate before git had listed them: git log --oneline \(commit)..\(commit) in "
      ),
      "\(ran.log)")
    #expect(!ran.log.contains("git cannot list them"), "\(ran.log)")
  }
}

/// What ships is hashed as its step passes, and again once its part's steps have ended: a hash that a signal ended or kept
/// from its start does not say that a step changed the file.
@Test func aSignalInAHashOfWhatShipsNamesNoStepThatFailed() throws {
  try withAGate("true", files: gateThatShips) { sent in
    let hash = """
      echo "$*" >>"$beside/hashed"
      if [ "$(grep -c clone/out/ "$beside/hashed")" = 3 ]; then kill -TERM $PPID; sleep 900; fi
      exec "/usr/bin/${0##*/}" "$@"
      """
    let ran = try sent.oneGate(beside: ["sha256sum": hash, "shasum": hash], "test", "--all")
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.log)")
    #expect(ran.log.contains("uses passed"), "\(ran.log)")
    #expect(
      ran.log.contains("\ngate: ended by SIGTERM, exit status 143, "),
      "\(ran.log)")
    #expect(!ran.log.contains("changed out/"), "\(ran.log)")
    #expect(!ran.log.contains("gate: failed at "), "\(ran.log)")
  }
}

private func refuseEachPush(to origin: String) throws {
  try write([".git/hooks/update": "#!/bin/sh\nexit 1\n"], in: origin)
  try makeExecutable("\(origin)/.git/hooks/update")
  try git(["config", "core.hooksPath", "\(origin)/.git/hooks"], in: origin)
}

@Test func anUnattendedPassIsNotedAndSaidLast() throws {
  try withAGate("true") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(0), "\(ran.text)")
    #expect(ran.last.contains(" on \(system) passed every step, and origin has the note"))
    #expect(sent.note("gate/\(system.lowercased())")?.hasPrefix("\(system), Swift ") == true)
    #expect(sent.note("gate-failed") == nil)
  }
}

@Test func anUnattendedFailureIsNotedAndItsLastLinesSayWhatFailed() throws {
  try withAGate("echo the cause; grep -q 1 src/a") { sent in
    #expect(try sent.unattended().end == .exited(0))
    let passed = try gitAnswer(["rev-parse", "--short=12", "HEAD"], in: sent.clone)
    try write(["src/a": "2"], in: sent.clone)
    try commit("the commit that breaks it", in: sent.clone)
    try git(["checkout", "--quiet", "--detach"], in: sent.origin)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: sent.clone)

    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.last.hasSuffix(" on \(system): failed at src/unit (exit status 1)"), "\(ran.last)")
    #expect(
      ran.text.contains(
        "did not pass: failed at src/unit; run once more, it ended so: failed at src/unit."),
      "\(ran.text)")
    // in their order
    var last = ran.text.startIndex
    for part in [
      "\nCommits since the last full pass, \(passed), the newest first:\n",
      " the commit that breaks it\n", "The first run printed last:\n", "the cause\n",
      " did not pass: ",
    ] {
      let found = try #require(
        ran.text.range(of: part, range: last..<ran.text.endIndex), "\(part): \(ran.text)")
      last = found.upperBound
    }
    #expect(sent.note("gate-failed")?.hasSuffix("\ngate: failed at src/unit") == true)

    let asked = try sent.oneGate("passed")
    #expect(asked.end == .exited(1))
    #expect(
      asked.log.contains(" failed on \(system): failed at src/unit: "),
      "\(asked.log)")
    // the system no run was noted of is named beside it
    #expect(
      asked.log.contains(" has no pass of every step on "), "\(asked.log)")
  }
}

/// A program that starts gates may keep the end of what they print alone: thousands of characters of the runs' output
/// stand before what its reader is to know, and none after.
@Test func theEndOfWhatAnUnattendedRunPrintsIsEnoughByItself() throws {
  for (script, told, wanted, status) in [
    (
      "printf '%0400d\\n' $(seq 25); exit 1", 10_000,
      "Mend it before new work: one-gate test runs those steps", 1
    ),
    // of a gate that is killed, what its step printed is lost
    ("kill -KILL $PPID; sleep 5", 0, "Nothing is wrong with the commit for all", 78),
  ] {
    try withAGate(script) { sent in
      let ran = try sent.unattended()
      #expect(ran.text.count > told, "what the runs printed is told: \(ran.text)")
      let lines = ran.text.split(separator: "\n").map(String.init)
      let begun = try #require(lines.lastIndex { $0.contains(" did not pass: ") }, "\(ran.text)")
      let end = lines[begun...].joined(separator: "\n")
      // the commits, or that none can be named, stand before what the runs printed
      let printed = try #require(lines.firstIndex { $0.contains(" printed last:") }, "\(ran.text)")
      #expect(
        lines[..<printed].last?.hasPrefix("None of the last 1000 commits that this") == true,
        "\(ran.text)")
      // whatever the length of the folder that the two paths in it are in
      #expect(end.replacing(sent.home, with: "~").count < 2500, "\(end)")
      var last = end.startIndex
      for part in [
        wanted, "noted on the commit, refs/notes/gate-", "\nAll it printed: ", "\ngate: ",
        "(exit status \(status))",
      ] {
        let found = try #require(
          end.range(of: part, range: last..<end.endIndex), "\(part), in its order: \(end)")
        last = found.upperBound
      }
      #expect(last == end.endIndex, "\(end)")
    }
  }
}

/// The words `All it printed: ` are not to change by themselves: a program that starts gates (fleet, for one) finds the
/// files with the whole output by the last line that begins with them, at every end of a run that has files.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ),
  arguments: [
    (script: "true", isNoteTaken: true, status: 0, files: 1), ("true", false, 75, 1),
    ("exit 1", true, 1, 2), ("[ -e ../again ] && exit 0; touch ../again; exit 1", true, 76, 2),
    ("kill -KILL $PPID; sleep 5", true, 78, 2),
    // the second run's file cannot be made
    ("chmod 555 \"$HOME\"/.cache/one-gate/unattended; exit 1", true, 77, 1),
  ])
func theFilesOfAnUnattendedRunAreALineThatBeginsWithAllItPrintedAtEachEnd(
  of run: (script: String, isNoteTaken: Bool, status: Int32, files: Int)
) throws {
  try withAGate(run.script) { sent in
    let logs = "\(sent.home)/.cache/one-gate/unattended"
    if !run.isNoteTaken { try refuseEachPush(to: sent.origin) }
    let ran = try sent.unattended()
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: logs)
    #expect(ran.end == .exited(run.status), "\(ran.text)")
    let files = try filesOfAllItPrinted(in: ran.text)
    #expect(files.count == run.files, "\(ran.text)")
    #expect(files.allSatisfy { $0.hasPrefix("\(logs)/") }, "\(files)")
  }
}

/// The files the one line that begins so names, which is not the last of `text`; none where one is not there.
private func filesOfAllItPrinted(in text: String) throws -> [String] {
  let begins = "All it printed: "
  let lines = text.split(separator: "\n")
  try #require(lines.count { $0.hasPrefix(begins) } == 1, "\(text)")
  let line = try #require(lines.dropLast().first { $0.hasPrefix(begins) }, "\(text)")
  let files = line.dropFirst(begins.count).components(separatedBy: " and ")
  return files.allSatisfy(FileManager.default.fileExists(atPath:)) ? files : []
}

/// It fails each first run, and passes as its step runs once more.
@Test func anUnattendedRunThatPassesTheSecondTimeIsNotedAsNeither() throws {
  let script = "[ -e ../again ] && { rm ../again; exit 0; }; touch ../again; exit 1"
  try withAGate(script) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(76), "\(ran.text)")
    #expect(
      ran.last.hasSuffix(": failed at src/unit, and passed when it ran once more (exit status 76)"),
      "\(ran.last)")
    #expect(sent.note("gate-failed") == nil)
    #expect(sent.note("gate/\(system.lowercased())") == nil)
    let once = " failed at src/unit; then passed when it ran once more"
    #expect(sent.note(undecided)?.hasSuffix(once) == true)
    let asked = try sent.oneGate("passed")
    #expect(
      asked.log.contains(
        " has no pass on \(system), and no failure that is surely its own: failed at src/unit; then passed"
      ),
      "\(asked.log)")
  }
}

/// The first try fails at the step, and the second passes and records nothing: the next run of the changed steps would skip
/// the step by a pass, and runs it. The second try is one of the step that the first named, or of every step where a signal
/// ended the first and it named none.
@Test(arguments: [("exit 1", Int32(76)), ("kill -KILL $PPID; sleep 5", 78)])
func aStepThatPassedAtTheSecondTryAloneRunsInTheNextRunOfTheChangedSteps(
  firstTryEndsBy end: String, status: Int32
) throws {
  try withAGate("echo ran >>\"$HOME\"/ran; [ -e ../again ] || { touch ../again; \(end); }") {
    sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(status), "\(ran.text)")
    #expect(sent.timesRan() == 2, "one in each try: \(ran.text)")
    let next = try sent.oneGate("test")
    #expect(next.end == .exited(0), "\(next.log)")
    #expect(sent.timesRan() == 3, "\(next.log)")
    let last = try sent.oneGate("test")
    #expect(sent.timesRan() == 3, "it has passed by then: \(last.log)")
  }
}

/// Another run comes during the first try, which fails: it waits for the second too, and is told which it is.
@Test func bothTriesOfAnUnattendedRunHaveTheCheckoutToThemselves() throws {
  let script = """
    echo $ROLE >>../began
    [ $ROLE = unattended ] || exit 0
    while test -d .. && ! grep -qs "waiting for the checkout" ../other; do sleep 0.05; done
    [ -e ../again ] || { touch ../again; exit 1; }
    """
  try withAGate(script) { sent in
    let beside = folderHolding(sent.clone)
    func begin(_ words: [String], as role: String) throws -> Running {
      try Running(
        ["\(try folderOfOneGate())/one-gate", "test"] + words, in: sent.clone,
        environment: .ofThisProcess(adding: [
          "ONE_GATE_CONTAINER": "a test", "HOME": sent.home, "ROLE": role,
        ]), output: .file("\(beside)/\(role)"), errors: .file("\(beside)/\(role)"))
    }
    let unattended = try begin(["--all", "--note", "--unattended"], as: "unattended")
    try wait { said(in: "\(beside)/began") == "unattended\n" }
    let other = try begin(["src"], as: "other")
    #expect(try unattended.wait() == .exited(76), "\(said(in: "\(beside)/unattended"))")
    #expect(try other.wait() == .exited(0), "\(said(in: "\(beside)/other"))")
    #expect(said(in: "\(beside)/began") == "unattended\nunattended\nother\n")
    #expect(
      said(in: "\(beside)/other").contains(
        /it has been in the first try of the gate \(there, in the step src\/unit\)/),
      "\(said(in: "\(beside)/other"))")
  }
}

/// The checkout is the next run's once the one that held it for both tries was killed, so the try under way ends.
@Test func theTryOfAnUnattendedRunEndsOnceThatRunWasKilled() throws {
  try withAGate("echo began >../began; while test -d ..; do sleep 0.05; done") { sent in
    let beside = folderHolding(sent.clone)
    let output = "\(beside)/unattended"
    let unattended = try Running(
      ["\(try folderOfOneGate())/one-gate", "test", "--all", "--note", "--unattended"],
      in: sent.clone,
      environment: .ofThisProcess(adding: ["ONE_GATE_CONTAINER": "a test", "HOME": sent.home]),
      output: .file(output), errors: .file(output))
    try wait { !said(in: "\(beside)/began").isEmpty }
    let log = try #require(
      said(in: output).firstMatch(of: /its output in ([^\n]+)\n/).map { String($0.output.1) })
    // its number is in the words it left beside the lock, and what it started is ended by nobody but itself
    let holder = said(in: "\(sent.clone)/.git/gate-run.holder").firstMatch(of: /"process":([0-9]+)/)
    kill(try #require(holder.flatMap { Int32($0.output.1) }), SIGKILL)
    try wait { said(in: log).contains("gate: ended by SIGTERM, exit status 143") }
    #expect(try unattended.wait() == .signaled(SIGKILL))
    #expect(
      said(in: log).contains(
        /gate: process [0-9]+, which held the checkout [^\n]* for this run, has ended, so this one ends/
      ),
      "\(said(in: log))")
  }
}

/// The run is killed as another waits for its checkout. Its try's step ends only once that one is seen to wait for the
/// try, and the other's step begins after it.
@Test func aRunBeginsOnceTheTryOfAnUnattendedRunThatWasKilledHasEnded() throws {
  let script = """
    [ $ROLE = unattended ] || { echo other >>../began; exit 0; }
    trap 'until grep -qs "a try of a run that was killed goes on (/" ../other; do sleep 0.05; done
      echo ended >>../began; exit 1' TERM
    echo unattended >>../began
    while test -d ..; do sleep 0.05; done
    """
  try withAGate(script) { sent in
    let beside = folderHolding(sent.clone)
    func begin(_ words: [String], as role: String) throws -> Running {
      try Running(
        ["\(try folderOfOneGate())/one-gate", "test"] + words, in: sent.clone,
        environment: .ofThisProcess(adding: [
          "ONE_GATE_CONTAINER": "a test", "HOME": sent.home, "ROLE": role,
        ]), output: .file("\(beside)/\(role)"), errors: .file("\(beside)/\(role)"))
    }
    let unattended = try begin(["--all", "--note", "--unattended"], as: "unattended")
    try wait { said(in: "\(beside)/began") == "unattended\n" }
    let other = try begin(["src"], as: "other")
    try wait { said(in: "\(beside)/other").contains("one-gate: waiting for the checkout /") }
    let holder = said(in: "\(sent.clone)/.git/gate-run.holder").firstMatch(of: /"process":([0-9]+)/)
    kill(try #require(holder.flatMap { Int32($0.output.1) }), SIGKILL)
    #expect(try unattended.wait() == .signaled(SIGKILL))
    #expect(try other.wait() == .exited(0), "\(said(in: "\(beside)/other"))")
    #expect(said(in: "\(beside)/began") == "unattended\nended\nother\n")
    // the try is started by the whole path of the program, at which its command may be cut before its other words
    #expect(
      said(in: "\(beside)/other").contains(
        #/goes on \(\/[^\n]*\/gate-run\.try\.lock\): held since [^\n]*, by [^\n]* in \/[^\n]*\/clone, process [^\n]*it has been in the step src\/unit/#
      ), "\(said(in: "\(beside)/other"))")
  }
}

/// The first try was ended by a signal, which says nothing sure of the commit, and the second passed: there is no test left
/// to chance to be looked for, and the last lines say both.
@Test func aRunThatPassesOnceASignalEndedItIsNotTheCommitsToMend() throws {
  let script =
    "[ -e ../again ] && { rm ../again; exit 0; }; touch ../again; kill -KILL $PPID; sleep 5"
  try withAGate(script) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(78), "\(ran.text)")
    #expect(
      ran.last.hasSuffix(", and passed when it ran once more (exit status 78)"), "\(ran.last)")
    #expect(
      ran.text.contains(
        "\nNothing is wrong with the commit for all that is known, as the machine, the network or the crash of another "
          + "repository's test program may have ended the first run, and the second passed: mend nothing of it. The commit has no note of a pass"
      ),
      "\(ran.text)")
    #expect(!ran.text.contains("left to chance"), "\(ran.text)")
    #expect(sent.note("gate-failed") == nil)
    #expect(sent.note("gate/\(system.lowercased())") == nil)
    let note = sent.note(undecided)
    #expect(note?.hasSuffix("; then passed when it ran once more") == true, "\(note ?? "")")
  }
}

private let undecided = "gate-undecided/\(system.lowercased())"

/// Another worktree of the clone runs the whole gate of the same files while this one's second try is under way, and
/// passes: its pass is its own, and stays, so that its `--note` runs no step again. The check that fails first begins that
/// run itself, so the order is the same each time.
@Test func aPassThatAnotherWorktreeRecordsDuringTheSecondTryStays() throws {
  let flaky = describedCheck(
    "build",
    """
    case $PWD in */other) exit 0 ;; esac
    [ -e ../again ] || { touch ../again; exit 1; }
    cd ../other && one-gate test --all
    """)
  try withAGate("echo ran >>\"$HOME\"/ran", checks: [flaky]) { sent in
    let other = try sent.anotherWorktree()
    let ran = try sent.oneGate(
      beside: ["one-gate": "exec '\(try folderOfOneGate())/one-gate' \"$@\""], "test", "--all",
      "--note", "--unattended")
    #expect(ran.end == .exited(76), "\(ran.log)")
    #expect(
      ran.log.hasSuffix(", and passed when it ran once more (exit status 76)"),
      "\(ran.log)")
    let second = try sent.outputOfTheSecondTry(in: ran.log)
    #expect(
      second.contains("gate: no pass is recorded, as this run is the second try of a gate that"),
      "\(second)")
    #expect(sent.timesRan() == 2, "one by each: \(ran.log)")
    let noted = try other.oneGate("test", "--all", "--note")
    #expect(noted.end == .exited(0), "\(noted.log)")
    #expect(noted.log.contains(" already passed on "), "\(noted.log)")
    #expect(sent.timesRan() == 2, "\(noted.log)")
    #expect(sent.note("gate/\(system.lowercased())")?.hasPrefix("\(system), Swift ") == true)
  }
}

/// The other run passes between the two tries: the second finds its pass and runs nothing, which is said and noted as
/// that. A step failed here all the same, so the run gives the commit no pass, and the next `--note` finds the other's.
@Test(arguments: [true, false])
func aSecondTryThatFindsAnotherRunsPassSaysThatNothingRanOnceMore(afterACheck: Bool) throws {
  let begins = """
    case $PWD in */other) exit 0 ;; esac
    cd ../other && one-gate test --all && exit 1
    """
  let check = describedCheck("build", afterACheck ? begins : "true")
  let step = afterACheck ? "true" : begins
  try withAGate("echo ran >>\"$HOME\"/ran\n\(step)", checks: [check]) { sent in
    _ = try sent.anotherWorktree()
    let ran = try sent.oneGate(
      beside: ["one-gate": "exec '\(try folderOfOneGate())/one-gate' \"$@\""], "test", "--all",
      "--note", "--unattended")
    let failed = afterACheck ? "stopped at src/build" : "failed at src/unit"
    #expect(ran.end == .exited(76), "\(ran.log)")
    #expect(
      ran.log.hasSuffix(
        ": \(failed), and another run passed every step (exit status 76)"),
      "\(ran.log)")
    #expect(!ran.log.contains("when it ran once more"), "\(ran.log)")
    #expect(
      ran.log.contains(
        " did not pass: \(failed), and nothing ran once more, as another run passed every step.\n"),
      "\(ran.log)")
    let note = try #require(sent.note(undecided), "\(ran.log)")
    #expect(note.hasSuffix(" \(failed); then another run passed every step"), "\(note)")
    #expect(sent.note("gate-failed") == nil)
    #expect(sent.note("gate/\(system.lowercased())") == nil)
    let times = sent.timesRan()
    #expect(times == (afterACheck ? 1 : 2), "\(ran.log)")
    let next = try sent.unattended()
    #expect(next.end == .exited(0), "\(next.text)")
    #expect(sent.timesRan() == times, "\(next.text)")
    #expect(sent.note("gate/\(system.lowercased())")?.hasPrefix("\(system), Swift ") == true)
  }
}

/// The files passed as another commit's, whose files that ship are not this one's, so the first try runs every step all the
/// same, and one fails: the pass from before it is no reason to run nothing once more, at each run of the commit.
@Test func aPassFromBeforeTheFirstTryDoesNotKeepAStepThatFailedFromRunningOnceMore() throws {
  let gate = describedGate(
    describedStep(
      "build", "echo ran >>\"$HOME\"/ran; mkdir -p out; echo 1 >out/one; [ ! -e ../broken ]"
    )
    .replacingOccurrences(
      of: #""fix""#,
      with: #""ships": { "files": ["out/one"], "tested-by": ["uses"] },"# + "\n          \"fix\""),
    describedStep("uses", "true"))
  try withAGate("true", files: ["one-gate.json": gate, ".gitignore": "/out/\n"]) { sent in
    let passed = try sent.oneGate("test", "--all")
    #expect(passed.end == .exited(0), "\(passed.log)")
    try git(["commit", "--quiet", "--allow-empty", "--message", "the same files"], in: sent.clone)
    try git(["checkout", "--quiet", "--detach"], in: sent.origin)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: sent.clone)
    try write(["broken": ""], in: "\(sent.clone)/..")
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(sent.timesRan() == 3, "\(ran.text)")
    #expect(try sent.failure().first?.hasPrefix("gate: failed at src/build") == true, "\(ran.text)")
    #expect(sent.note(undecided) == nil)
  }
}

/// The step that failed writes the description anew, so the second try has no such step and passes each it has: that says
/// nothing of the commit, whose note says that the try stopped at no step it names.
@Test func aSecondTryWithoutTheStepThatFailedIsNotedAsUndecided() throws {
  try withAGate("cp \"$HOME\"/next one-gate.json; exit 1") { sent in
    try write(["next": describedGate(describedStep("other", "true"))], in: sent.home)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(78), "\(ran.text)")
    let second = try sent.outputOfTheSecondTry(in: ran.text)
    #expect(
      second.contains("gate: src/unit failed in the first try and did not run in this one, "),
      "\(second)")
    #expect(sent.note("gate-failed") == nil)
    let note = try #require(sent.note(undecided), "\(ran.text)")
    #expect(note.contains(" failed at src/unit"), "\(note)")
    #expect(note.contains(" stopped at no step it names, with exit status 1"), "\(note)")
  }
}

/// The gate records its pass and ends by a signal before it has noted it: the second try finds that pass, which is told
/// as its own, and not as another run's.
@Test func aPassThatTheFirstTryRecordedBeforeItWasEndedIsNotToldAsAnotherRuns() throws {
  // the push of the notes comes after the record; its git ends the gate that began it, once
  let git = """
    case " $* " in *" push "*) [ -e "$HOME"/ended ] || { touch "$HOME"/ended; kill -KILL $PPID; } ;; esac
    PATH=${PATH#*:} exec git "$@"
    """
  try withAGate("echo ran >>\"$HOME\"/ran") { sent in
    let ran = try sent.oneGate(beside: ["git": git], "test", "--all", "--note", "--unattended")
    #expect(ran.end == .exited(78), "\(ran.log)")
    #expect(sent.timesRan() == 1, "\(ran.log)")
    let note = try #require(sent.note(undecided), "\(ran.log)")
    let whose = "every step had passed before that, by the pass recorded"
    #expect(note.hasSuffix("; then \(whose)"), "\(note)")
    #expect(ran.log.hasSuffix(", and \(whose) (exit status 78)"), "\(ran.log)")
    #expect(!ran.log.contains("another run"), "\(ran.log)")
  }
}

/// One step fails by chance and another leaves a folder that cannot be removed, each time, though it passes itself: the
/// second try is of every step, as one of the step that failed would skip the other.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func aFolderLeftBesideAStepThatFailedByChanceIsMetOnceMore() throws {
  let gate = describedGate(
    describedStep("flaky", "[ -e ../again ] || { touch ../again; exit 1; }"),
    describedStep("leaves", "mkdir -p {folder}/locked/inside && chmod 555 {folder}/locked"))
  try withAGate("true", files: ["one-gate.json": gate]) { sent in
    let ran = try sent.unattended()
    try run(
      ["chmod", "-R", "u+rwX", sent.home], output: .ofThisProcess, errors: .ofThisProcess)
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      try sent.failure()
        == ["gate: failed at src/flaky"]
        + atTheEnd(as: "a step left a folder that cannot be removed"),
      "\(ran.text)")
    #expect(sent.note(undecided) == nil)
  }
}

/// A suite that failed itself is a step that failed, and with it the step it tests: those two run once more, and no other.
@Test func aSuiteThatFailsRunsOnceMoreWithTheStepItTestsAlone() throws {
  let gate = describedGate(
    describedStep("build", "mkdir -p out; echo 1 >out/one").replacingOccurrences(
      of: #""fix""#,
      with: #""ships": { "files": ["out/one"], "tested-by": ["uses"] },"# + "\n          \"fix\""),
    describedStep("uses", "exit 1"), describedStep("other", "echo ran >>\"$HOME\"/ran"))
  try withAGate("true", files: ["one-gate.json": gate, ".gitignore": "/out/\n"]) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    let second = try sent.outputOfTheSecondTry(in: ran.text)
    #expect(
      second.contains(
        "these steps failed in the first try and run in this one, whatever their reads say: src/uses src/build; "
      ),
      "\(second)")
    #expect(second.contains("src: other skipped: "), "\(second)")
    #expect(sent.timesRan() == 1, "the other, in the first try alone: \(ran.text)")
  }
}

/// What ships is looked at in a run of every step alone: the build passes by itself at each try, and leaves no file where
/// it ships one, or a later step writes the file, so a second try of the steps that failed would pass.
@Test(arguments: [
  ("rm -f out/one", "true"), ("mkdir -p out && echo 1 >out/one", "echo 3 >out/one"),
  // a suite that failed by chance hides no change of what ships, met each time
  (
    "mkdir -p out && echo 1 >out/one",
    "echo 3 >out/one; [ -e ../again ] || { touch ../again; exit 1; }"
  ),
])
func aStepThatFailsForWhatItShipsIsNotedAsTheCommitsFailure(build: String, uses: String) throws {
  let gate = describedGate(
    describedStep("build", "echo ran >>\"$HOME\"/ran; \(build)").replacingOccurrences(
      of: #""fix""#,
      with: #""ships": { "files": ["out/one"], "tested-by": ["uses"] },"# + "\n          \"fix\""),
    describedStep("uses", uses))
  try withAGate("true", files: ["one-gate.json": gate, ".gitignore": "/out/\n"]) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(try sent.failure().last == "gate: failed at src/build", "\(ran.text)")
    #expect(ran.text.contains("one-gate test --all alone is sure to show it again"), "\(ran.text)")
    #expect(sent.note(undecided) == nil)
    #expect(sent.timesRan() == 2, "\(ran.text)")
  }
}

/// After a check the second run is of every step, whose pass is none to be noted by the next run in the clone.
@Test func aCheckThatPassesTheSecondTimeLeavesNoPassForTheNextRun() throws {
  let flaky = describedCheck(
    "build", "[ -e ../again ] && { rm ../again; exit 0; }; touch ../again; exit 1")
  try withAGate("true", checks: [flaky]) { sent in
    for _ in 1...2 {
      let ran = try sent.unattended()
      #expect(ran.end == .exited(76), "\(ran.text)")
      #expect(sent.note("gate/\(system.lowercased())") == nil)
    }
    let lines = sent.note("gate-undecided/\(system.lowercased())")?.split(separator: "\n").count
    #expect(lines == 2)
  }
}

/// Outside a container, as on macOS, the second try is in the checkout that the first left. Here a build fails from nothing
/// and passes on top of what failed, as one of Swift's did: it builds from nothing again, so the commit is noted as failed.
/// What else lies in the package's `.build` stays, and a check that builds by a shell runs on what is there.
@Test func aSwiftBuildThatFailedBuildsFromNothingAtTheSecondTryOutsideAContainer() throws {
  let swift = """
    case "$*" in
      "build --show-bin-path") echo "$PWD/.build/out/Products/Debug"; exit 0 ;;
      build)
        echo ran >>"$HOME"/ran
        [ ! -e .build/out/left ] || exit 0
        mkdir -p .build/out/Products/Debug; touch .build/out/left .build/kept
        echo "a.swift:1:1: error: planted"; exit 1 ;;
    esac
    PATH=${PATH#*:} exec swift "$@"
    """
  for (inAShell, status) in [(false, Int32(1)), (true, 76)] {
    let check = describedCheck("build", "swift build")
      .replacing(inAShell ? "none" : #"["sh", "-c", "swift build"]"#, with: #"["swift", "build"]"#)
    let files = [
      "one-gate.json": describedGate(describedStep("unit", "true"), checks: [check]),
      ".gitignore": "/.build/\n",
    ]
    try withAGate("true", files: files) { sent in
      let ran = try sent.oneGate(
        beside: ["swift": swift], "test", "--all", "--note", "--unattended")
      let text = ran.log
      #expect(ran.end == .exited(status), "\(text)")
      #expect(sent.timesRan() == 2, "\(text)")
      let second = try sent.outputOfTheSecondTry(in: text)
      let build = "\(sent.clone)/.build"
      #expect(
        second.contains("gate: deleted \(build)/out, as src/build failed in") == !inAShell,
        "\(second)")
      #expect(second.contains("src/build failed in the first try and runs on") == inAShell)
      #expect(FileManager.default.fileExists(atPath: "\(build)/kept"), "\(second)")
    }
  }
}

/// A refusal before the first part, at both tries, is the commit's failure as GitHub's run notes it: by OneGate's own
/// words for the look that refused, and no word of the refusal, which may name what a public repository is not to say.
@Test func anUnattendedRunTheStandardRefusesIsNotedAsTheCommitsFailureWithNoWordOfTheRefusal()
  throws
{
  try withAGate("true", files: ["src/a-customers-name.swift": "let  a=1\n"]) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.text.contains("a-customers-name"), "\(ran.text)")
    #expect(ran.text.contains("what it printed last, above, says what to mend"), "\(ran.text)")
    #expect(
      try sent.failure() == [
        "gate: stopped at the standard, before its first part, with exit status 1"
      ])
    #expect(sent.note("gate-undecided/\(system.lowercased())") == nil)
    let asked = try sent.oneGate("passed")
    #expect(
      asked.log.contains(
        " failed on \(system): stopped at the standard, before its first part"),
      "\(asked.log)")
  }
}

/// A line of a step's program may read like the gate's own last one: here it stands in all the run printed, and the gate
/// ends after its parts, as it cannot keep the run's times, and names none. The note is the gate's word alone, and an
/// error of OneGate's own asks for no mend of the commit.
@Test func aStepsLineThatReadsLikeTheGatesLastIsNotNoted() throws {
  let script = """
    for line in 'gate: failed at planted/word' 'All it printed: planted'; do
      echo "$line" | tee -a "$HOME"/.cache/one-gate/unattended/*
    done
    rm -rf .git/gate-records/times
    mkdir -p .git/gate-records/times
    echo another tree, so that no pass is recorded for the second run >>changed
    """
  try withAGate(script) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(78), "\(ran.text)")
    #expect(ran.last.hasSuffix(" (exit status 78)"), "\(ran.last)")
    #expect(ran.text.contains("\ngate: failed at planted/word\n"), "\(ran.text)")
    #expect(!ran.last.contains("planted/word"), "\(ran.last)")
    let files = ran.text.split(separator: "\n").filter { $0.hasPrefix("All it printed: ") }
    #expect(files.contains("All it printed: planted"), "\(files)")
    #expect(files.last?.hasPrefix("All it printed: \(sent.home)/") == true, "\(files)")
    let note = try #require(sent.note("gate-undecided/\(system.lowercased())"), "\(ran.text)")
    #expect(
      note.hasSuffix(
        " stopped at no step it names, with exit status 1, and why is in the run's output alone, on the machine that ran it"
      ), "\(note)")
    #expect(!note.contains("planted"), "\(note)")
    #expect(sent.note("gate-failed") == nil)
  }
}

/// Once the steps have ended git answers for the files and no more for its own folder, where the times are kept.
@Test func aRunThatPassedEndsSoThoughGitNamesItsFolderNoMore() throws {
  let git = """
    [ ! -e ../ended ] || case " $* " in *" --git-common-dir "*) echo planted >&2; exit 128 ;; esac
    PATH=${PATH#*:} exec git "$@"
    """
  try withAGate("touch ../ended") { sent in
    let ran = try sent.oneGate(beside: ["git": git], "test", "--all")
    #expect(ran.end == .exited(0), "\(ran.log)")
    #expect(ran.log.contains("gate: recorded for the tree "), "\(ran.log)")
    let times = try String(
      contentsOfFile: "\(sent.clone)/.git/gate-records/times", encoding: .utf8)
    #expect(times.contains("src/unit"), "\(times)")
  }
}

/// The check of the standard has swift read a file that is off the standard, whose refusal is the last to be said: here
/// that swift deletes another, after the first look at the files.
@Test(arguments: ["standard", "test"])
func aRefusedStandardSaysWhichFilesChangedWhileItRan(command: String) throws {
  let git = """
    PATH=${PATH#*:}
    git "$@"; ended=$?
    case " $* " in *" add --all "*) : >"$beside/looked" ;; esac
    exit $ended
    """
  try withAGate("true", files: ["src/off.swift": "let  a=1\n", "Package.resolved": "{}\n"]) {
    sent in
    let swift = """
      [ ! -e "$beside/looked" ] || rm -f '\(sent.clone)/Package.resolved'
      PATH=${PATH#*:} exec swift "$@"
      """
    let ran = try sent.oneGate(beside: ["git": git, "swift": swift], command)
    #expect(ran.end == .exited(1), "\(ran.log)")
    let named =
      "gate: files changed while it ran, so what it says is of no one tree: deleted Package.resolved\n"
    let last = try #require(ran.log.components(separatedBy: named).last)
    #expect(last != ran.log, "\(ran.log)")
    #expect(last.contains("src/off.swift"), "\(ran.log)")
  }
}

/// GitHub and swift are asked before the look at the files that the check of the standard goes by: a file that changes while
/// one of them answers is checked, though the files as they were had met the standard. Both take a while to answer.
@Test(arguments: [("gh", "test"), ("swift", "test"), ("swift", "standard")])
func aFileThatChangedBeforeTheCheckOfTheStandardIsHeldToIt(asked: String, command: String) throws {
  try withAGate("true") { sent in
    // GitHub is asked for a repository of its own alone
    try setOriginOnGitHub("git@github.com:owner/app.git", in: sent.clone)
    let off = "\(sent.clone)/src/off.swift"
    let answers = [
      // the repository is a private one, so that no name is looked for in it and no workflow asked of it
      "gh": """
      [ -z "$changes" ] || printf 'let  a=1\\n' >'\(off)'
      printf 'owner/app\\t\\n'
      """,
      "swift": """
      [ -z "$changes" ] || [ "$1" != --version ] || printf 'let  a=1\\n' >'\(off)'
      PATH=${PATH#*:} exec swift "$@"
      """,
    ]
    func ran(changing: Bool, _ command: String) throws -> (end: End, log: String) {
      let programs = answers.map { name, script in
        (name, "changes=\(changing && name == asked ? "1" : "")\n\(script)")
      }
      return try sent.oneGate(
        beside: Dictionary(uniqueKeysWithValues: programs), isInside: false, command)
    }
    let before = try ran(changing: false, "standard")
    #expect(before.end == .exited(0), "\(before.log)")
    let after = try ran(changing: true, command)
    #expect(after.end == .exited(1), "\(after.log)")
    #expect(after.log.contains("src/off.swift"), "\(after.log)")
    #expect(
      !after.log.contains("the files met the standard as they are"),
      "\(after.log)")
  }
}

/// gh ends with 4 where a command needs a login and there is none, and with that alone: a run that goes on says so in
/// words of its own, as gh's are an order, cut off after its first line. Any other end is told by gh's words.
@Test(arguments: [
  (true, 4, "gh is not signed in here (gh auth status tells of it)"),
  (false, 4, "gh is not signed in here (gh auth status tells of it)"),
  (false, 1, "gh: set the GH_TOKEN environment variable. Example:"),
])
func aRunWhereGhIsNotSignedInSaysSoAndQuotesNoAdvice(
  hasAWorkflow: Bool, status: Int, why: String
) throws {
  let workflow = """
    name: gate
    on:
      push:
        branches: [main]
    permissions:
      contents: write
    jobs:
      gate:
        uses: at-least/one-gate/.github/workflows/gate-on-github.yml@released
        with:
          systems: '["Linux"]'

    """
  try withAGate("true", files: hasAWorkflow ? [".github/workflows/gate.yml": workflow] : [:]) {
    sent in
    try setOriginOnGitHub("git@github.com:owner/app.git", in: sent.clone)
    let gh = """
      cat >&2 <<'EOF'
      gh: set the GH_TOKEN environment variable. Example:
        env:
          GH_TOKEN: ${{ github.token }}
      EOF
      exit \(status)
      """
    let ran = try sent.oneGate(beside: ["gh": gh], isInside: false, "test")
    let ofTheWorkflow =
      hasAWorkflow
      ? "gate: whether owner/app, whose .github/workflows/gate.yml stands, is private is not known, as GitHub did not say: "
      : "gate: no .github/workflows/gate.yml stands, and whether owner/app is public, so that it is to have one, is not "
        + "known, as GitHub did not say: "
    // the line's seconds stand after gh's last line
    let after = status == 4 ? " (" : "\n"
    #expect(ran.log.contains("\(ofTheWorkflow)\(why)\(after)"), "\(ran.log)")
    #expect(
      ran.log.contains(
        " kinds of key OneGate knows; no private repository's name was looked for, as GitHub did not give them: \(why)\(after)"
      ),
      "\(ran.log)")
    #expect(ran.log.contains("GH_TOKEN") == (status != 4), "\(ran.log)")
  }
}

/// A git the kernel ended as it looked at the files for the last time tells of no tree that they are still its, so what was
/// checked is recorded for none and the next run checks it again.
@Test func aStandardWhoseLastLookWasKilledIsRecordedForNoTree() throws {
  let git = """
    case " $* " in *" add --all "*)
      echo look >>"$beside/looks"
      [ "$(wc -l <"$beside/looks")" -ne 2 ] || kill -KILL $$ ;;
    esac
    PATH=${PATH#*:} exec git "$@"
    """
  try withAGate("true") { sent in
    func ran() throws -> (end: End, log: String) {
      try sent.oneGate(beside: ["git": git], "standard")
    }
    let killed = try ran()
    #expect(killed.end == .exited(0), "\(killed.log)")
    #expect(
      killed.log.contains("git add ended with signal 9 (SIGKILL) since it began"),
      "\(killed.log)")
    let next = try ran()
    #expect(
      next.log.contains("gate: the files meet the standard ("), "\(next.log)")
    let third = try ran()
    #expect(
      third.log.contains("the files met the standard as they are"),
      "\(third.log)")
  }
}

/// A git older than `show-ref --exists` ends with 129 for it, which says nothing of the ref: the version that is wanted is
/// told, and the one that answered.
@Test func aGitThatCannotSayWhetherARefIsThereIsToldByTheVersionThatCan() throws {
  let git = """
    case " $* " in
      *" show-ref --exists "*) echo "error: unknown option" >&2; exit 129 ;;
      *" --version "*) echo "git version 2.39.5"; exit 0 ;;
    esac
    PATH=${PATH#*:} exec git "$@"
    """
  try withAGate("true") { sent in
    // origin's HEAD links to its main, which is gone
    try OneGateFixtures.git(["update-ref", "-d", "refs/remotes/origin/main"], in: sent.clone)
    let ran = try sent.oneGate(beside: ["git": git], isInside: false, "test")
    #expect(ran.end == .exited(1), "\(ran.log)")
    #expect(
      ran.log.contains(
        " is not known, as git show-ref --exists is of git 2.43 or later, and git version 2.39.5 answered: install git "
          + "2.43 or later here"), "\(ran.log)")
  }
}

/// A look reads each file that git does not know whole, so a run takes no two beside each other.
@Test(arguments: [("standard", 2), ("test", 4)])
func aRunLooksAtTheFilesNoOftenerThanItNeeds(command: String, looks: Int) throws {
  let git = """
    case " $* " in *" add --all "*) echo look >>"$beside/looks" ;; esac
    PATH=${PATH#*:} exec git "$@"
    """
  try withAGate("true") { sent in
    let ran = try sent.oneGate(beside: ["git": git], command)
    #expect(ran.end == .exited(0), "\(ran.log)")
    let taken = try String(contentsOfFile: "\(sent.home)/bin/looks", encoding: .utf8)
    #expect(taken.split(separator: "\n").count == looks, "\(ran.log)")
  }
}

/// The one line of a note that says that the gate stopped after its last part, by OneGate's own words for `why`: no path,
/// which what the run printed names.
private func atTheEnd(as why: String) -> [String] {
  ["gate: stopped at the end, after its last part, as \(why), with exit status 1"]
}

/// The parts of two gates, of one.
private func gate(ofThePartsOf first: String, and second: String) throws -> String {
  let (begins, ends) = ("\"parts\": [\n", "\n  ]\n}\n")
  let after = try #require(second.components(separatedBy: begins).last)
  let part = try #require(after.components(separatedBy: ends).first)
  return first.replacing(ends, with: ",\n\(part)\(ends)")
}

/// Every step passed, and yet the gate gives no pass, at every run of the commit: each is its failure, as a step's is.
@Test(arguments: ["echo 3 >out/one", "rm out/one"])
func aFileThatShipsWhichALaterPartWroteOrDeletedIsNotedAsTheCommitsFailure(later: String) throws {
  let ships = try #require(gateThatShips["one-gate.json"])
  let both = try gate(
    ofThePartsOf: ships, and: describedGate(describedStep("late", later), part: "later"))
  try withAGate("true", files: gateThatShips.merging(["one-gate.json": both]) { $1 }) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.text.contains("out/one out/two cannot be kept for one-gate shipped"), "\(ran.text)")
    #expect(
      try sent.failure()
        == atTheEnd(as: "a file a step ships was written or deleted after its part had ended"),
      "\(ran.text)")
  }
}

/// The files are as they passed, so what keeps them from being kept is the machine's.
@Test func filesThatShipWhichTheMachineCannotKeepAreNotTheCommitsFailure() throws {
  let gate = try #require(gateThatShips["one-gate.json"]).replacing(
    "cat out/one out/two",
    with: "cat out/one out/two; rm -rf .git/gate-shipped; touch .git/gate-shipped")
  try withAGate("true", files: gateThatShips.merging(["one-gate.json": gate]) { $1 }) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(78), "\(ran.text)")
    #expect(ran.text.contains("out/one out/two cannot be kept for one-gate shipped"), "\(ran.text)")
    #expect(sent.note("gate-failed") == nil)
  }
}

@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func aFolderAStepLeftThatCannotBeRemovedIsNotedAsTheCommitsFailure() throws {
  try withAGate("mkdir -p {folder}/locked/inside && chmod 555 {folder}/locked") { sent in
    let ran = try sent.unattended()
    try run(
      ["chmod", "-R", "u+rwX", sent.home], output: .ofThisProcess, errors: .ofThisProcess)
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      ran.text.contains(", which cannot be removed, for what its line above says\n"), "\(ran.text)")
    #expect(
      try sent.failure() == atTheEnd(as: "a step left a folder that cannot be removed"),
      "\(ran.text)")
  }
}

/// Outside a container the second run is of the files as the first left them, and notes nothing, so it passes.
@Test func filesAStepChangedOutsideAContainerAreToldAndDecideNothing() throws {
  try withAGate("echo 1 >>src/made") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(76), "\(ran.text)")
    #expect(ran.text.contains("as files changed while it ran: src/made"), "\(ran.text)")
    let note = try #require(sent.note("gate-undecided/\(system.lowercased())"), "\(ran.text)")
    #expect(note.contains("as files of the checkout changed while the steps ran"), "\(note)")
    #expect(!note.contains("src/made"), "\(note)")
    #expect(
      ran.text.contains(
        "\nA step writes files of the checkout, which what the first run printed, above, names, and a run in which it "
          + "does is given no pass: it is to write them elsewhere, "), "\(ran.text)")
    #expect(!ran.text.contains("the same files passed"), "\(ran.text)")
    #expect(!ran.text.contains("left to chance"), "\(ran.text)")
  }
}

/// A git the kernel ended as it looked at the files says nothing of what a step did to them. Here each look of the first
/// run's end is ended so, and none of the second's: the pass of the first could not be recorded, which is the machine's.
@Test func aLookAtTheFilesThatWasKilledTellsOfNoChange() throws {
  let git = """
    [ ! -e ../killed ] || case " $* " in *" add --all "*) kill -KILL $$ ;; esac
    PATH=${PATH#*:} exec git "$@"
    """
  try withAGate("if [ -e ../killed ]; then rm ../killed; else : >../killed; fi") { sent in
    let ran = try sent.oneGate(
      beside: ["git": git], "test", "--all", "--note", "--unattended")
    #expect(ran.end == .exited(78), "\(ran.log)")
    #expect(
      ran.log.contains(
        "git cannot add every file to the tree: git add ended with signal 9 (SIGKILL)"),
      "\(ran.log)")
    let note = try #require(
      sent.note("gate-undecided/\(system.lowercased())"), "\(ran.log)")
    #expect(note.contains(" stopped at no step it names"), "\(note)")
    #expect(
      !ran.log.contains("A step writes files of the checkout"), "\(ran.log)")
  }
}

#if os(Linux)
  private let ofAnImage = ["one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n"]

  /// Whether the shell is in the container that `unattendedInAContainer` makes.
  private let inAContainer = "case $PWD in */containers/*) true ;; *) false ;; esac"

  /// A step that needs what the machine has by chance and the container lacks passes by `one-gate test` here and fails in
  /// each container: its second try is in one too, so the commit is noted as failed. This clone knows of its failure, and
  /// runs the step again, which has a pass here for the same files.
  @Test func aStepThatOnlyTheMachineCanPassFailsAtBothTriesInAContainer() throws {
    let script = "echo ran >>\"${RAN:-$HOME/ran}\"; ! \(inAContainer)"
    try withAGate(script, files: ofAnImage) { sent in
      let here = try sent.oneGate("test")
      #expect(here.end == .exited(0), "\(here.log)")
      let ran = try sent.unattendedInAContainer()
      let text = ran.log
      #expect(ran.end == .exited(1), "\(text)")
      #expect(sent.timesRan() == 3, "here, and in each try: \(text)")
      #expect(try sent.failure() == ["gate: failed at src/unit"], "\(text)")
      #expect(sent.note(undecided) == nil)
      #expect(
        text.contains("they need what the machine has and that file does not install"), "\(text)")
      let second = try sent.outputOfTheSecondTry(in: text)
      #expect(
        second.contains("gate: the steps that failed run in a container of its own, "), "\(second)")
      #expect(second.contains("gate: recorded in this clone that src/unit failed, "), "\(second)")
      let next = try sent.oneGate("test")
      #expect(next.end == .exited(0), "\(next.log)")
      #expect(sent.timesRan() == 4, "\(next.log)")
    }
  }

  /// The second try is of the step that failed, with each check of its part and the step it needs, and of no other. Its
  /// container holds nothing that the first one built, and this clone learns nothing of what passed there.
  @Test func theSecondTryInAContainerBuildsFromNothingAndRunsWhatFailedAlone() throws {
    let build = describedCheck(
      "build", "[ ! -e made ] || { echo built on; exit 1; }; touch made; echo build >>\"$RAN\"")
    let fails = describedStep(
      "fails", "echo fails >>\"$RAN\"; [ -e needed ] && [ \"$(grep -c fails \"$RAN\")\" = 2 ]"
    ).replacingOccurrences(of: #""fix""#, with: "\"needs\": [\"needed\"],\n          \"fix\"")
    let gate = describedGate(
      describedStep("needed", "touch needed; echo needed >>\"$RAN\""),
      describedStep("other", "echo other >>\"$RAN\""), fails, checks: [build])
    let files = ofAnImage.merging(["one-gate.json": gate, ".gitignore": "/made\n/needed\n"]) { $1 }
    try withAGate("true", files: files) { sent in
      let ran = try sent.unattendedInAContainer()
      let text = ran.log
      #expect(ran.end == .exited(76), "\(text)")
      let second = try sent.outputOfTheSecondTry(in: text)
      let counted = try String(contentsOfFile: "\(sent.home)/ran", encoding: .utf8)
      #expect(
        counted.split(separator: "\n") == [
          "build", "needed", "other", "fails", "build", "needed", "fails",
        ], "\(counted)\n\(second)")
      #expect(
        second.contains("src: other skipped: it did not fail in the first try"), "\(second)")
      #expect(
        second.contains(
          "gate: each step that failed in the first try passed in the container, and that is not recorded in this clone, "
        ),
        "\(second)")
      #expect(sent.note(undecided)?.hasSuffix("; then passed when it ran once more") == true)
      let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: sent.clone)
      for record in [tree, "steps"] {
        let path = "\(sent.clone)/.git/gate-records/\(record)"
        #expect(!FileManager.default.fileExists(atPath: path), "\(path)")
      }
    }
  }

  /// A step of a run of all alone may need what the image alone has, which no run of the changed steps would meet: it
  /// failed by chance, and passes at the second try.
  @Test func aStepOfARunOfAllAloneThatOnlyTheImageCanPassPassesAtTheSecondTry() throws {
    let script =
      "\(inAContainer) || exit 1; [ ! -e \"$RAN\" ] || exit 0; echo ran >>\"$RAN\"; exit 1"
    let step = describedStep("slow", script).replacingOccurrences(
      of: #""fix""#, with: "\"only-in-all\": true,\n          \"fix\"")
    try withAGate(
      "true", files: ofAnImage.merging(["one-gate.json": describedGate(step)]) { $1 }
    ) { sent in
      let ran = try sent.unattendedInAContainer()
      #expect(ran.end == .exited(76), "\(ran.log)")
      #expect(sent.note("gate-failed") == nil)
      let note = sent.note(undecided)
      #expect(
        note?.hasSuffix(" failed at src/slow; then passed when it ran once more") == true,
        "\(note ?? "")")
    }
  }

  /// The service that a step asks is away at both tries, and there again as a later whole run passes. The step passes in the
  /// container alone, so its failure would else have each `one-gate test` here run it and fail.
  @Test func aFailureInTheContainerIsOverHereOnceAWholeRunPassedThere() throws {
    let step = describedStep(
      "slow", "echo ran >>\"${RAN:-$HOME/ran}\"; \(inAContainer) && [ ! -e \"$RAN.away\" ]"
    ).replacingOccurrences(of: #""fix""#, with: "\"only-in-all\": true,\n          \"fix\"")
    try withAGate(
      "true", files: ofAnImage.merging(["one-gate.json": describedGate(step)]) { $1 }
    ) { sent in
      try write(["ran.away": ""], in: sent.home)
      let failed = try sent.unattendedInAContainer()
      #expect(failed.end == .exited(1), "\(failed.log)")
      let held = try sent.oneGate("test")
      #expect(held.end == .exited(1), "\(held.log)")
      #expect(sent.timesRan() == 3, "in each try, and here: \(held.log)")

      try FileManager.default.removeItem(atPath: "\(sent.home)/ran.away")
      try sent.push(["other": "1"])
      let passed = try sent.unattendedInAContainer(passesInside: true)
      let text = passed.log
      #expect(passed.end == .exited(0), "\(text)")
      #expect(sent.timesRan() == 4, "\(text)")
      let record = try String(
        contentsOfFile: "\(sent.clone)/.git/gate-records/steps/src/slow", encoding: .utf8)
      #expect(record.split(separator: "\n").last?.hasPrefix("passed by ") == true, "\(record)")

      // of other files than that run's, for which nothing at all would run
      try sent.push(["other": "2"])
      let next = try sent.oneGate("test")
      #expect(next.end == .exited(0), "\(next.log)")
      #expect(sent.timesRan() == 4, "\(next.log)")
    }
  }

  /// Where the first try could make no container the second asks docker the same way again, and no step runs on the
  /// machine.
  @Test(arguments: [("info", "docker does not answer"), ("build", "is not built from")])
  func aContainerThatCouldNotBeMadeIsAskedForAgainAndNoStepRunsOnTheMachine(
    failing: String, said: String
  ) throws {
    try withAGate("echo ran >>\"$RAN\"", files: ofAnImage) { sent in
      let ran = try sent.unattendedInAContainer(
        before: "[ \"$1\" != \(failing) ] || { echo asked >>\"$home/asked\"; exit 1; }")
      let text = ran.log
      #expect(ran.end == .exited(78), "\(text)")
      #expect(text.contains(said), "\(text)")
      let asked = try String(contentsOfFile: "\(sent.home)/asked", encoding: .utf8)
      #expect(asked == "asked\nasked\n", "once by each try: \(text)")
      #expect(sent.timesRan() == 0, "\(text)")
    }
  }

  /// The first try runs in a container, on a copy, and the clone knows nothing of its steps: each that failed there runs
  /// once more all the same, where `one-gate test` by itself would skip it, as it is of a run of all alone. It fails at
  /// every run of the commit, which is noted as that.
  @Test func aStepOfARunOfAllAloneThatFailsInTheContainerRunsOnceMore() throws {
    let step = describedStep("slow", "echo ran >>\"$RAN\"; exit 1").replacingOccurrences(
      of: #""fix""#, with: "\"only-in-all\": true,\n          \"fix\"")
    try withAGate(
      "true", files: ofAnImage.merging(["one-gate.json": describedGate(step)]) { $1 }
    ) { sent in
      let ran = try sent.unattendedInAContainer()
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(sent.timesRan() == 2, "\(ran.log)")
      #expect(try sent.failure() == ["gate: failed at src/slow"], "\(ran.log)")
      #expect(sent.note(undecided) == nil)
    }
  }

  /// A file that no step's reads name breaks the step, and the clone has a pass of the commit before: `one-gate test` by
  /// itself would skip the step, as nothing it reads changed since.
  @Test func aStepWhoseReadsMissWhatBrokeItRunsOnceMoreAfterItFailedInTheContainer() throws {
    try withAGate("echo ran >>\"${RAN:-/dev/null}\"; [ ! -e other ]", files: ofAnImage) { sent in
      // it is given no RAN, so it is not counted
      let passed = try sent.oneGate("test", "--all")
      #expect(passed.end == .exited(0), "\(passed.log)")
      try sent.push(["other": "1"])
      let ran = try sent.unattendedInAContainer()
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(sent.timesRan() == 2, "one in each try of the later commit: \(ran.log)")
      #expect(try sent.failure() == ["gate: failed at src/unit"], "\(ran.log)")
      #expect(sent.note(undecided) == nil)
    }
  }

  /// Whoever waits for the checkout sees by the step whether the longest run there is moves, and so does whoever reads the
  /// lines of the signal that ended it. Its step goes on until the other run is told of it.
  @Test(arguments: [false, true])
  func theStepInTheContainerOfAnUnattendedRunIsNamed(isSignalled: Bool) throws {
    let script =
      "echo ran >>\"$RAN\"; while [ -e \"$RAN\" ] && [ ! -e \"$RAN.go\" ]; do sleep 0.05; done"
    try withAGate(script, files: ofAnImage) { sent in
      let other = try Running(
        [
          "sh", "-c",
          #"""
          until [ -s "$RAN" ]; do [ -d "$HOME" ] || exit 9; sleep 0.05; done
          "$1" test src >"$2" 2>&1 &
          until grep -q "waiting for the checkout" "$2"; do [ -d "$HOME" ] || exit 9; sleep 0.05; done
          if [ "$3" = true ]; then
            kill -TERM "$(sed 's/.*"process":\([0-9]*\).*/\1/' .git/gate-run.holder)"
          fi
          : >"$RAN.go"; wait $!
          """#, "sh", "\(try folderOfOneGate())/one-gate", "\(sent.home)/other", "\(isSignalled)",
        ], in: sent.clone,
        environment: .ofThisProcess(adding: [
          "ONE_GATE_CONTAINER": "a test", "HOME": sent.home, "RAN": "\(sent.home)/ran",
        ]), output: .file("\(sent.home)/watcher"), errors: .file("\(sent.home)/watcher"))
      let ran = try sent.unattendedInAContainer(passesInside: true)
      #expect(ran.end == .exited(isSignalled ? 128 + SIGTERM : 0), "\(ran.log)")
      let ofTheOther = said(in: "\(sent.home)/other")
      #expect(try other.wait() == .exited(0), "\(said(in: "\(sent.home)/watcher"))")
      #expect(
        ofTheOther.contains(
          #/it has been in the first try of the gate \(there, in the run in the container gate-[^ ]+ \(there, in the step src\/unit\)\)/#
        ), "\(ofTheOther)")
      guard isSignalled else { return }
      #expect(
        ran.log.contains(
          #/s into the first try of the gate \(which was in the run in the container gate-[^ ]+ \(which was in the step src\/unit\)\)/#
        ), "\(ran.log)")
    }
  }

  /// The gate outside records the pass of its container in this clone and is killed as it deletes that container: the second
  /// try finds that pass, which is told as its own, and not as another run's. The Dockerfile fixes no Swift, so it is
  /// looked for once the image is built.
  @Test func aPassOfAContainerThatTheFirstTryRecordedBeforeItWasKilledIsNotToldAsAnotherRuns()
    throws
  {
    let killed = """
      if [ "$1 $2" = "rm --force" ] && [ ! -e "$home/killed" ]; then
        touch "$home/killed"; kill -KILL $PPID
      fi
      """
    try withAGate("echo ran >>\"$RAN\"", files: ["one-gate.Dockerfile": "FROM debian:13\n"]) {
      sent in
      let ran = try sent.unattendedInAContainer(passesInside: true, before: killed)
      let text = ran.log
      #expect(ran.end == .exited(78), "\(text)")
      #expect(sent.timesRan() == 1, "\(text)")
      let note = try #require(sent.note(undecided), "\(text)")
      let whose = "every step had passed before that, by the pass recorded"
      #expect(note.hasSuffix("; then \(whose)"), "\(note)")
      #expect(text.hasSuffix(", and \(whose) (exit status 78)"), "\(text)")
      #expect(!text.contains("another run"), "\(text)")
    }
  }

  /// A second try of every step is in a container too, whose pass this clone does not record.
  @Test func aCheckThatPassesTheSecondTimeInAContainerLeavesNoPass() throws {
    let flaky = describedCheck(
      "build", "[ -e \"$RAN\" ] && exit 0; echo ran >>\"$RAN\"; exit 1")
    try withAGate("true", checks: [flaky], files: ofAnImage) { sent in
      let ran = try sent.unattendedInAContainer(passesInside: true)
      #expect(ran.end == .exited(76), "\(ran.log)")
      let second = try sent.outputOfTheSecondTry(in: ran.log)
      #expect(
        second.contains("and the pass is not recorded in this clone, nor what its steps shipped"),
        "\(second)")
      let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: sent.clone)
      let record = try? String(
        contentsOfFile: "\(sent.clone)/.git/gate-records/\(tree)", encoding: .utf8)
      #expect(record == nil, "\(record ?? "")")
    }
  }

  /// Neither a pass nor times of a traced run may stand on the commit, nor an end that decides nothing of it: so no step
  /// runs, and the pass that the clone holds of an untraced run is noted by none.
  @Test(.startsAStrace, arguments: [["--note"], ["--note", "--unattended"]])
  func aRunThatIsTracedIsAskedForNoNote(words: [String]) throws {
    try withAGate("echo ran >>\"$HOME\"/ran") { sent in
      for ran in 0...1 {
        let traced = try attemptInOneLog(
          [
            "strace", "-f", "-o", "/dev/null", "\(try folderOfOneGate())/one-gate", "test", "--all",
          ] + words, in: sent.clone,
          environment: .ofThisProcess(adding: ["ONE_GATE_CONTAINER": "a test", "HOME": sent.home]))
        let text = traced.log
        #expect(traced.end == .exited(77), "\(text)")
        #expect(
          text.contains(
            /ran nothing and noted nothing: this process is traced by process [0-9]+ \(strace\), [^\n]*: run it where nothing traces it/
          ),
          "\(text)")
        #expect(sent.timesRan() == ran, "\(text)")
        #expect(try gitAnswer(["for-each-ref", "refs/notes"], in: sent.origin).isEmpty, "\(text)")
        // a pass of the tree and its times stand in the clone at the second
        let untraced = try sent.oneGate("test", "--all")
        #expect(untraced.end == .exited(0), "\(untraced.log)")
      }
    }
  }

  /// The gate in the container ends with 0 and records no pass, and the one outside then refuses: a repository a step left
  /// among the files is no tree's, and so is such a change too.
  @Test(arguments: ["echo 1 >src/made", "git init --quiet src/made"])
  func filesAStepChangedInAContainerAreNotedAsTheCommitsFailure(script: String) throws {
    try withAGate(script, files: ofAnImage) { sent in
      let ran = try sent.unattendedInAContainer()
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(ran.log.contains("and it recorded no pass of "), "\(ran.log)")
      #expect(ran.log.contains("src/made"), "\(ran.log)")
      #expect(
        try sent.failure() == atTheEnd(as: "files of the checkout changed while the steps ran"),
        "\(ran.log)")
      #expect(sent.note("gate-undecided/linux") == nil)
    }
  }

  /// Where git does not answer in the container's copy once its gate has ended with 0, what that gate said of its end holds:
  /// a step that changed files is the commit's failure, and else the silence is no fault of the commit's.
  @Test(arguments: [("echo 1 >src/made", true), ("true", false)])
  func aCopyGitCannotReadAfterAPassIsTheCommitsFailureOnlyWhereAStepChangedFiles(
    script: String, isTheCommits: Bool
  ) throws {
    try withAGate(script, files: ofAnImage) { sent in
      let ran = try sent.unattendedInAContainer(afterwards: "rm -rf .git")
      #expect(ran.end == .exited(isTheCommits ? 1 : 78), "\(ran.log)")
      #expect(
        ran.log.contains("the record of that cannot be read there"),
        "\(ran.log)")
      if isTheCommits {
        #expect(
          try sent.failure() == atTheEnd(as: "files of the checkout changed while the steps ran"),
          "\(ran.log)")
      } else {
        #expect(sent.note("gate-failed") == nil)
      }
    }
  }

  /// The gate knows by itself that the commit lacks the file, whatever docker answers: a mend is asked for, and no run of
  /// the commit is named again.
  @Test func aCommitWithNoContainerFileIsNotedAsTheCommitsFailure() throws {
    try withAGate("true") { sent in
      let ran = try sent.unattendedInAContainer()
      let text = ran.log
      #expect(ran.end == .exited(1), "\(text)")
      #expect(text.contains("gate: one-gate.Dockerfile is not there, and "), "\(text)")
      #expect(text.contains("\nMend it before new work: "), "\(text)")
      #expect(!text.contains("mend nothing of it"), "\(text)")
      #expect(
        try sent.failure() == [
          "gate: stopped at the look for one-gate.Dockerfile, before its first part, with exit status 1"
        ], "\(text)")
      #expect(sent.note(undecided) == nil, "\(text)")
    }
  }

  /// Here too the gate in the container ends with 0 and records no pass, by no fault of the commit's.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
    ))
  func aPassThatCannotBeRecordedIsNotTheCommitsFailure() throws {
    let script = "chmod 444 .git/gate-records/$(git rev-parse HEAD^{tree})"
    try withAGate(script, files: ofAnImage) { sent in
      let ran = try sent.unattendedInAContainer()
      #expect(ran.end == .exited(78), "\(ran.log)")
      #expect(
        ran.log.contains("recorded for no tree, as recording it failed"),
        "\(ran.log)")
      #expect(
        ran.log.contains(
          ": a fault of one-gate.Dockerfile that keeps its image from being built or its container from starting ends so "
            + "too.\n"), "\(ran.log)")
      #expect(ran.log.contains("and it recorded no pass of "), "\(ran.log)")
      #expect(sent.note("gate-failed") == nil)
      let note = try #require(sent.note("gate-undecided/linux"), "\(ran.log)")
      #expect(note.contains(" stopped at no step it names, with exit status 1"), "\(note)")
    }
  }
#endif

/// The description is read before the run begins, and by each of its tries: what a step made of it ends the second, which
/// is told as any refusal of the gate's.
@Test func aTryThatRefusesTheDescriptionIsNotedByThatLook() throws {
  try withAGate("echo x >>one-gate.json; exit 1") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      try sent.failure() == [
        "gate: failed at src/unit",
        "gate: stopped at the description, one-gate.json, before its first part, with exit status 1",
      ])
  }
}

/// As the kernel ends it for memory: whose fault it is nobody knows, so the commit is run once more on another night.
@Test func anUnattendedRunASignalEndsIsNotedAsUndecided() throws {
  try withAGate("kill -KILL $PPID; sleep 5") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(78), "\(ran.text)")
    #expect(sent.note("gate-failed") == nil)
    let note = try #require(sent.note("gate-undecided/\(system.lowercased())"))
    #expect(
      note.hasSuffix(" no step it names, as it ended with \(End.signaled(SIGKILL))"), "\(note)")
    #expect(ran.text.contains("as neither its pass nor surely its failure"), "\(ran.text)")
    #expect(
      ran.text.contains("Nothing is wrong with the commit for all that is known"), "\(ran.text)")
    #expect(!ran.text.contains("Mend it before new work"), "\(ran.text)")
  }
}

/// The gate itself ended by itself then, whatever killed the program.
@Test func aStepWhoseProgramIsKilledIsTheCommitsFailure() throws {
  try withAGate("kill -KILL $$") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(try sent.failure() == ["gate: failed at src/unit"], "\(ran.text)")
  }
}

/// At a signal to the run that nobody watches its gate is asked to end, and that says nothing of the commit.
@Test func anUnattendedRunThatIsSignalledEndsWithTheSignalsStatusAndNotesNothing() throws {
  try withAGate("touch ../held; exec sleep 900") { sent in
    let (_, text) = try attemptInOneLog(
      [
        "sh", "-c",
        """
        "$0" test --all --note --unattended & run=$!
        until [ -e ../held ] || ! kill -0 $run; do sleep 0.05; done
        kill -TERM $run; wait $run; echo "status $?"
        """, "\(try folderOfOneGate())/one-gate",
      ], in: sent.clone,
      environment: .ofThisProcess(adding: ["ONE_GATE_CONTAINER": "a test", "HOME": sent.home]))
    #expect(text.hasSuffix("\nstatus \(128 + SIGTERM)"), "\(text)")
    #expect(
      text.contains("gate: ended by SIGTERM, exit status \(128 + SIGTERM)"),
      "\(text)")
    #expect(try filesOfAllItPrinted(in: text).count == 1, "\(text)")
    #expect(try gitAnswer(["for-each-ref", "refs/notes"], in: sent.origin).isEmpty)
  }
}

/// The note of how it ended is a commit of git's, which it makes for nobody it has no name of: asked before the run.
@Test func aCheckoutWhoseGitHasNoNameIsToldBeforeAnythingRuns() throws {
  try withAGate("touch ../ran") { sent in
    for key in ["user.name", "user.email"] {
      try git(["config", "--unset", key], in: sent.clone)
    }
    // else git makes a name of the machine's user
    try git(["config", "user.useConfigOnly", "true"], in: sent.clone)
    // a note has an author beside its committer, and a variable names one alone
    let committer = ["GIT_COMMITTER_NAME=gate", "GIT_COMMITTER_EMAIL=gate@example.com"]
    for named in [[], committer] {
      let ran = try sent.withNoNameOfGits(naming: named, "test", "--all", "--note", "--unattended")
      #expect(ran.end == .exited(77), "\(ran.log)")
      #expect(ran.log.contains("\ngit config user.name \""), "\(ran.log)")
      #expect(ran.log.contains("\ngit config user.email \""), "\(ran.log)")
      #expect(!FileManager.default.fileExists(atPath: "\(sent.clone)/../ran"))
    }
  }
}

/// The look for the last pass goes back so many commits and no further, so an older one is there all the same.
@Test func aPassOlderThanTheCommitsLookedAtIsNotSaidToBeNone() throws {
  try withAGate("grep -q 1 src/a") { sent in
    #expect(try sent.unattended().end == .exited(0))
    let commits = (1...1000).map { number in
      "commit refs/heads/main\ncommitter gate <gate@example.com> 1700000000 +0000\ndata 1\nx\n"
        + (number == 1 ? "from refs/heads/main^0\n" : "")
    }
    try write(["commits": commits.joined()], in: sent.home)
    try run(
      [
        "sh", "-c", "git -C \"$1\" fast-import --quiet <\"$2\"", "sh", sent.clone,
        "\(sent.home)/commits",
      ], output: .ofThisProcess, errors: .ofThisProcess)
    try write(["src/a": "2"], in: sent.clone)
    try commit("the commit that breaks it", in: sent.clone)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      ran.text.contains(
        "None of the last 1000 commits that this clone holds, the most that are looked at, has a full pass noted on "
          + "\(system), so none can be named, and whether an older one has is not known: git log "
          + "--notes=refs/notes/gate/\(system.lowercased()) shows the note of each."
      ), "\(ran.text)")
  }
}

/// The commits named may then be too many, as a newer pass is not known of.
@Test func commitsNamedByNotesThatCouldNotBeFetchedAreSaidToBe() throws {
  try withAGate("exit 1") { sent in
    try FileManager.default.moveItem(atPath: sent.origin, toPath: "\(sent.origin)-away")
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      ran.text.contains(
        "Origin's notes of passes could not be fetched, so the last full pass below is by those this clone had"
      ), "\(ran.text)")
  }
}

/// Told as one of a run that printed nothing, it would hide why nobody can read what the run said.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"))
func anOutputThatCannotBeReadIsToldAsThatWithItsPathAndTheError() throws {
  try withAGate("chmod 000 \"$HOME\"/.cache/one-gate/unattended/*.txt; exit 1") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    for run in ["first", "second"] {
      #expect(
        ran.text.contains(
          "The \(run) run printed last:\n(what it printed could not be read: cannot open what one-gate test printed, "
            + "\(sent.home)/.cache/one-gate/unattended/"), "\(ran.text)")
    }
    #expect(ran.text.contains(".txt: Permission denied)\n"), "\(ran.text)")
  }
}

@Test func anUnattendedRunWhoseNoteIsRefusedSaysSo() throws {
  try withAGate("true") { sent in
    try refuseEachPush(to: sent.origin)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(75), "\(ran.text)")
    #expect(ran.last.contains("passed every step, and origin has no note of it"))
    // by the file that ran, as no one-gate on the PATH here is it
    #expect(
      ran.last.contains(
        ": once that is mended, \(try folderOfOneGate())/one-gate test --all --note here notes it, and runs no step "
      ),
      "\(ran.last)")
  }
  let image = "FROM swiftlang/swift:nightly-main-trixie"
  try withAGate("true", files: ["one-gate.Dockerfile": "\(image)\n"]) { sent in
    try refuseEachPush(to: sent.origin)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(75), "\(ran.text)")
    // a whole run on macOS is in no container
    let does =
      system == "Linux"
      ? "builds the image to ask its Swift, as one-gate.Dockerfile:1: \(image) fixes none, and notes this pass with no step "
        + "run again where that is the Swift that passed, and else runs every step"
      : "notes it, and runs no step where the pass is recorded"
    #expect(ran.last.contains(" test --all --note here \(does) (exit status 75)"), "\(ran.last)")
  }
  try withAGate("false") { sent in
    try refuseEachPush(to: sent.origin)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.text.contains("How it ended is NOT noted on the commit"), "\(ran.text)")
    #expect(sent.note("gate-failed") == nil)
  }
}

#if os(Linux)
  /// What tells of the end asks more of the checkout, once the gate has ended: here the container's file cannot be read
  /// since origin refused the note.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root may read a file whatever its rights, so none is refused: run this test as another user")
  )
  func aRunWhoseEndCannotBeToldWholeEndsWithItsStatusAndSaysWhatItCameTo() throws {
    let files = ["one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n"]
    try withAGate("true", files: files) { sent in
      try refuseEachPush(to: sent.origin)
      try write(
        [
          ".git/hooks/update":
            "#!/bin/sh\ncase $1 in refs/notes/gate/*) chmod 000 '\(sent.clone)/one-gate.Dockerfile' ;; esac\nexit 1\n"
        ], in: sent.origin)
      try makeExecutable("\(sent.origin)/.git/hooks/update")
      let ran = try sent.unattended()
      #expect(ran.end == .exited(75), "\(ran.text)")
      #expect(ran.last.contains(" passed every step, and origin has no note of it"), "\(ran.last)")
      #expect(ran.last.hasSuffix("(exit status 75)"), "\(ran.last)")
      #expect(ran.text.contains("one-gate.Dockerfile"), "\(ran.text)")
      #expect(!ran.text.contains("nothing is known of the commit"), "\(ran.text)")
      #expect(try filesOfAllItPrinted(in: ran.text).count == 1, "\(ran.text)")
    }
  }
#endif

/// None of these is the commit's failure, so none is noted: another machine may run it.
@Test func aRunThatCannotBeginIsToldByAStatusOfItsOwnAndNotNoted() throws {
  try withAGate("true") { sent in
    let without = try sent.oneGate("test", "--all", "--unattended")
    #expect(without.end == .exited(77), "\(without.log)")
    #expect(
      without.log.contains("one-gate test --all --note --unattended"),
      "\(without.log)")
    let noSwift = try attemptInOneLog(
      ["\(try folderOfOneGate())/one-gate", "test", "--all", "--note", "--unattended"],
      in: sent.clone,
      environment: .ofThisProcess(adding: ["HOME": sent.home, "PATH": "\(sent.home)/empty"]))
    #expect(noSwift.end == .exited(77), "\(noSwift.log)")

    #if os(Linux)
      // a docker that does not answer is the machine's, not the commit's, and so is one that ends with 0 all the same
      for docker in ["echo no daemon; exit 1", "echo no daemon >&2"] {
        let noDocker = try sent.oneGate(
          withDocker: docker, "test", "--all", "--note", "--unattended")
        #expect(noDocker.end == .exited(77), "\(noDocker.log)")
        #expect(
          noDocker.log.contains("docker does not answer"), "\(noDocker.log)")
        #expect(sent.note("gate-failed") == nil, "\(noDocker.log)")
      }
      // the program beside the tests is built without Swift's libraries in it, so no container can run it
      let notStatic = try sent.oneGate(
        withDocker: "[ \"$1\" != info ] || echo systemd", "test", "--all", "--note", "--unattended")
      #expect(notStatic.end == .exited(77), "\(notStatic.log)")
      #expect(
        notStatic.log.contains(" reads Swift's libraries from this machine ("),
        "\(notStatic.log)")
    #endif

    // a description of a later OneGate's, which this one refuses, and then a checkout with no description at all
    try write(["one-gate.json": "{\"a-key-of-a-later-version\": 1}\n"], in: sent.clone)
    try commit("a later version's", in: sent.clone)
    let refused = try sent.unattended()
    #expect(refused.end == .exited(77), "\(refused.text)")
    #expect(refused.text.contains("needs that version installed here"), "\(refused.text)")
    try FileManager.default.removeItem(atPath: "\(sent.clone)/one-gate.json")
    try commit("none", in: sent.clone)
    let missing = try sent.unattended()
    #expect(missing.end == .exited(77), "\(missing.text)")
    #expect(missing.text.contains(" holds no one-gate.json, "), "\(missing.text)")

    try write(["src/a": "not committed"], in: sent.clone)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(77), "\(ran.text)")
    #expect(ran.last.hasSuffix("the lines above say why (exit status 77)"), "\(ran.last)")
    #expect(try gitAnswer(["for-each-ref", "refs/notes"], in: sent.origin).isEmpty)
  }
}

#if os(Linux)
  /// The look is noted on the commit, whatever it found, and changes nothing of how it ended.
  @Test(.startsAStrace) func aLookAtTheReadsIsNotedOnItsCommitWhereItIsAsked() throws {
    try withAGate("cat other") { sent in
      try write(["other": "1"], in: sent.clone)
      try commit("other", in: sent.clone)
      try git(["checkout", "--quiet", "--detach"], in: sent.origin)
      try git(["push", "--quiet", "origin", "HEAD:main"], in: sent.clone)
      let unasked = try sent.oneGate("reads")
      #expect(unasked.end == .exited(1), "\(unasked.log)")
      #expect(sent.note("gate-reads") == nil)
      let look = try sent.oneGate("reads", "--note")
      #expect(look.end == .exited(1), "\(look.log)")
      #expect(
        look.log.contains("reads files its reads do not name"), "\(look.log)")
      #expect(sent.note("gate-reads")?.contains(#""judged":true"#) == true)
    }
    try withAGate("cat src/a") { sent in
      // what a machine lacks is no look, so another may do it
      try write(["strace": "#!/bin/sh\nexit 1\n"], in: sent.home)
      try makeExecutable("\(sent.home)/strace")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      let without = try attemptInOneLog(
        ["\(try folderOfOneGate())/one-gate", "reads", "--note"], in: sent.clone,
        environment: .ofThisProcess(adding: [
          "ONE_GATE_CONTAINER": "a test", "HOME": sent.home, "PATH": "\(sent.home):\(path)",
        ]))
      #expect(without.end == .exited(69), "\(without.log)")
      #expect(sent.note("gate-reads") == nil)
      try FileManager.default.removeItem(atPath: "\(sent.home)/strace")
      let traced = try attemptInOneLog(
        [
          "strace", "-f", "-o", "/dev/null", "\(try folderOfOneGate())/one-gate", "reads", "--note",
        ], in: sent.clone,
        environment: .ofThisProcess(adding: ["ONE_GATE_CONTAINER": "a test", "HOME": sent.home]))
      #expect(traced.end == .exited(69), "\(traced.log)")
      #expect(
        traced.log.contains("this process is traced by process "),
        "\(traced.log)")
      #expect(sent.note("gate-reads") == nil)
      try refuseEachPush(to: sent.origin)
      let look = try sent.oneGate("reads", "--note")
      #expect(look.end == .exited(75), "\(look.log)")
      #expect(sent.note("gate-reads") == nil)

      try FileManager.default.removeItem(atPath: "\(sent.origin)/.git/hooks/update")
      let taken = try sent.oneGate("reads", "--note")
      #expect(taken.end == .exited(0), "\(taken.log)")
      let commit = try gitAnswer(["rev-parse", "--short=12", "HEAD"], in: sent.clone)
      #expect(
        taken.log.hasSuffix(
          "this look at the reads is noted on \(commit) and pushed, refs/notes/gate-reads"),
        "\(taken.log)")
      #expect(sent.note("gate-reads")?.contains(#""judged":true"#) == true)
    }
  }

  /// `one-gate due` names the newest commit that passed, which main may have left behind.
  @Test(.startsAStrace) func aLookAtTheReadsIsOfTheCommitCheckedOutThoughMainMovedOn() throws {
    try withAGate("cat src/a") { sent in
      let passed = try gitAnswer(["rev-parse", "HEAD"], in: sent.clone)
      try write(["src/a": "2"], in: sent.origin)
      try commit("main moves on", in: sent.origin)
      try git(["pull", "--quiet"], in: sent.clone)
      try git(["checkout", "--quiet", passed], in: sent.clone)
      let look = try sent.oneGate("reads", "--note")
      #expect(look.end == .exited(0), "\(look.log)")
      #expect(sent.note("gate-reads") == nil, "main's tip has none")
      let note = try gitAnswer(["notes", "--ref=gate-reads", "show", passed], in: sent.origin)
      #expect(note.contains(#""judged":true"#), "\(note)")
    }
  }

  /// The time of one step is not noted, here as a folder stands in the place of the steps' file while that one runs: what the
  /// step opened is told apart from nothing, so the look is noted as one that judged none, and names it.
  @Test(.startsAStrace) func aLookThatCouldNotNoteWhenAStepRanJudgesNoneAndNamesTheStep() throws {
    let file = #"f=$(tr '\0' '\n' </proc/$PPID/cmdline | sed -n 's/^--steps-to=//p')"#
    let gate = describedGate(
      describedStep("lost", #"\#(file); mv "$f" "$f.away"; mkdir "$f"; cat src/a"#),
      describedStep("after", #"\#(file); rmdir "$f"; mv "$f.away" "$f"; cat src/a"#))
    try withAGate("true", files: ["one-gate.json": gate]) { sent in
      let look = try sent.oneGate("reads", "--note")
      #expect(look.end == .exited(69), "\(look.log)")
      #expect(
        look.log.contains("the traced run could not note when src/lost ran, "),
        "\(look.log)")
      #expect(
        sent.note("gate-reads")?.contains(#""judged":false"#) == true, "\(look.log)")
    }
  }

  /// A look that came to no step judged none, which is noted too: it is due again sooner than one that did.
  @Test(.startsAStrace) func aLookAtTheReadsThatJudgedNoneIsNotedAsThat() throws {
    try withAGate("cat src/a", checks: [describedCheck("build", "exit 1")]) { sent in
      let look = try sent.oneGate("reads", "--note")
      #expect(look.end == .exited(69), "\(look.log)")
      #expect(
        sent.note("gate-reads")?.contains(#""judged":false"#) == true, "\(look.log)")
    }
  }
#else
  /// strace is Linux's, so nothing to install is named, and nothing is noted.
  @Test func aLookAtTheReadsIsSentToLinux() throws {
    try withAGate("cat src/a") { sent in
      for words in [["reads"], ["reads", "--note"]] {
        let look = try attemptInOneLog(
          ["\(try folderOfOneGate())/one-gate"] + words, in: sent.clone,
          environment: .ofThisProcess(adding: ["ONE_GATE_CONTAINER": "a test", "HOME": sent.home]))
        #expect(look.end == .exited(1), "\(look.log)")
        #expect(
          look.log.contains("strace, which macOS has not: run it on Linux"),
          "\(look.log)")
      }
      #expect(sent.note("gate-reads") == nil)
    }
  }
#endif
