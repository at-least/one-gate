import Foundation
import OneGate
import OneGateFixtures
import Testing

/// A machine's temporary folder of the test's own, in which the runs have theirs.
private struct Machine {
  let folder: String

  var environment: [String: String] { ["TMPDIR": folder] }

  /// The folder that tells what runs there are.
  var ofTheFiles: String {
    #if os(macOS)
      "\(folder)/one-gate-runs"
    #else
      "\(folder)/one-gate-runs-\(getuid())"
    #endif
  }

  func names() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
  }

  /// The runs' folders, each of which has its file, and no file has none.
  func runs() throws -> [String] {
    let folders = try names().filter { $0.hasPrefix("og-") }
    let files = try FileManager.default.contentsOfDirectory(atPath: ofTheFiles).sorted()
    guard files == folders else { throw Refused("the folders \(folders) have the files \(files)") }
    return folders
  }

  /// A run's folder with its file, which nobody holds, as after a run that was killed. `made` is another folder than the
  /// one that stands there now.
  func plant(_ files: [String: String], inTheRun name: String, made: String? = nil) throws {
    try write(files, in: "\(folder)/\(name)")
    let its = try FileManager.default.attributesOfItem(atPath: made ?? "\(folder)/\(name)")
    let numbers = [its[.systemNumber], its[.systemFileNumber]].map { "\($0 ?? "none")" }
    try plant(fileOfTheRun: name, holding: numbers.joined(separator: " ") + "\n")
  }

  func plant(fileOfTheRun name: String, holding text: String) throws {
    try write([name: text], in: ofTheFiles)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ofTheFiles)
  }
}

private func onAMachine(
  _ gate: String, _ work: (_ machine: Machine, _ repository: String) throws -> Void
) throws {
  try inFolder { machine in
    try inRepository(["src/a": "1", "one-gate.json": gate]) { repository in
      try work(Machine(folder: machine), repository)
    }
  }
}

private func isThere(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

private func said(_ file: String, beside repository: String) throws -> String {
  try String(contentsOfFile: "\(repository)/../\(file)", encoding: .utf8)
    .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// All a step starts has it, by TMPDIR and on Linux by what mktemp asks, and it is gone however the step ended. macOS's
/// mktemp asks the system, which answers with no folder of the test's machine: it would make its own in the user's
/// temporary folder and leave it there. `aRunHasBothFoldersOfTheSystemsByOneName` holds what macOS answers.
@Test(arguments: ["true", "false"])
func aRunHasATemporaryFolderOfItsOwnThatGoesWithIt(ends: String) throws {
  #if os(Linux)
    let mktemp = "mktemp -d >../made; "
  #else
    let mktemp = ""
  #endif
  let step = describedStep(
    "makes", "echo $TMPDIR >../its; \(mktemp)mkdir $TMPDIR/left; \(ends)")
  try onAMachine(describedGate(step)) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(ends == "true" ? 0 : 1), "\(run.log)")
    let its = try said("its", beside: repository)
    #expect(its.wholeMatch(of: /.*\/og-[A-Za-z0-9]{6}\/?/) != nil, "\(its)")
    #if os(Linux)
      #expect(try said("made", beside: repository).contains(its), "\(its)")
    #endif
    #expect(try machine.runs() == [])
    #expect(try machine.names().count == 1, "\(run.log)")
  }
}

/// `swift package` leaves a folder of its compiler's and lock files at each call.
@Test func whatSwiftPMLeavesGoesWithTheRun() throws {
  let step = describedStep(
    "describes", "swift package dump-package >../dump && ls -A $TMPDIR >../left")
  try onAMachine(describedGate(step)) { machine, repository in
    try write(
      [
        "Package.swift": """
        // swift-tools-version: 6.2
        import PackageDescription

        let package = Package(name: "Kite")

        """
      ], in: repository)
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.log)")
    #expect(try said("left", beside: repository).contains("TemporaryDirectory."))
    #expect(try machine.runs() == [])
    #expect(try machine.names().count == 1)
  }
}

/// A gate that a step starts, of a clone as the outer run holds its own checkout, whose folder goes first. One that a step gives a temporary folder has its own in that.
@Test(arguments: ["", "TMPDIR=$TMPDIR/own "])
func aRunInsideARunHasItsOwnBesideTheOuters(given: String) throws {
  let outer = describedStep(
    "outer",
    "echo $TMPDIR >../outer; mkdir $TMPDIR/own; git clone --quiet . ../clone; "
      + "(cd ../clone && \(given)one-gate test --step src/inner); ls -A $TMPDIR/own >../left"
  )
  let inner = describedStep("inner", "echo $TMPDIR >../inner")
  try onAMachine(describedGate(outer, inner)) { machine, repository in
    let run = try oneGate(
      "test", "--step", "src/outer", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.log)")
    let (outer, inner) = (
      URL(fileURLWithPath: try said("outer", beside: repository)),
      URL(fileURLWithPath: try said("inner", beside: repository))
    )
    // TMPDIR ends with a slash on macOS, so a path made of it has two
    let holding = URL(fileURLWithPath: given.isEmpty ? machine.folder : "\(outer.path)/own")
    #expect(
      inner.deletingLastPathComponent().standardizedFileURL.path
        == holding.standardizedFileURL.path, "\(inner)")
    #expect(inner.lastPathComponent != outer.lastPathComponent)
    let left = try said("left", beside: repository)
    #expect(!left.contains("og-"), "\(left)")
    #expect(try machine.runs() == [])
  }
}

/// Each program leads a process group of its own, so the inner gate goes on for as long as it has work, and its folder is
/// in no folder that the next command of any repository removes. It is of a clone, as the outer one holds its checkout.
@Test func aRunInsideAKilledOneKeepsItsFolder() throws {
  let outer = describedStep(
    "outer",
    "echo $TMPDIR >../outer; git clone --quiet . ../clone; cd ../clone && one-gate test --step src/inner"
  )
  let inner = describedStep(
    "inner",
    "echo $TMPDIR >../inner; mkfifo ../goes-on; : >$TMPDIR/file; : >../begun; read line <../goes-on; ls $TMPDIR >../then; : >../ended"
  )
  try onAMachine(describedGate(outer, inner)) { machine, repository in
    // the outer one is killed once the inner one's step is at work, and the next command is another program's
    let run = try attemptInOneLog(
      [
        "sh", "-c",
        #"""
        "$1" test --step src/outer >../outers 2>&1 &
        until [ -e ../begun ]; do sleep 0.05; done
        kill -KILL $!; wait $!
        "$1" systems >../next 2>&1
        [ -e "$(cat ../outer)" ] || echo "the outer's is gone"
        echo >../goes-on
        until [ -e ../ended ]; do sleep 0.05; done
        while ls -d "$TMPDIR"/og-* >../left 2>&1; do sleep 0.05; done
        """#, "sh", try besideTheTests("one-gate"),
      ], in: repository,
      environment: .ofThisProcess(adding: [
        "TMPDIR": machine.folder,
        "PATH":
          "\(try folderOfOneGate()):\(ProcessInfo.processInfo.environment["PATH"] ?? "")",
      ]), stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(run.log.hasSuffix("the outer's is gone"), "\(run.log)")
    #expect(try said("then", beside: repository).contains("file"))
    #expect(try machine.runs() == [], "the inner's goes as it ends")
  }
}

/// It would be made anew under its path by the next call, and nothing would remove that. The step that removed it says so
/// itself, whether it passed otherwise or not, and each after it names that one, in a later part too.
@Test(arguments: ["", "; false", "; mkdir $TMPDIR"])
func aStepThatRemovesTheRunsFolderFailsAndIsNamedByEachAfterIt(and: String) throws {
  let next = "echo a >>../ran"
  let gate = describedGate(
    describedStep("tidies", "rm -rf \"$TMPDIR\"\(and)"), describedStep("next", next))
  let other = describedGate(describedStep("later", next), part: "other")
  let begins = try #require(other.range(of: "\"parts\": [\n")).upperBound
  let ends = try #require(gate.range(of: "\n  ]\n}", options: .backwards)).lowerBound
  try onAMachine("\(gate[..<ends]),\n\(other[begins...])") { machine, repository in
    let run = try oneGate("test", in: repository, environment: machine.environment)
    #expect(run.end == .exited(1), "\(run.log)")
    let failed = run.log.split(separator: "\n").filter { $0.contains(" failed after ") }
    try #require(failed.count == 3, "\(run.log)")
    for (line, beginning) in zip(failed, ["src: tidies", "src: next", "other: later"]) {
      #expect(line.hasPrefix(beginning), "\(line)")
      #expect(
        line.contains(" is gone after src/tidies, and is not made again: let a step "), "\(line)")
    }
    #expect(!isThere("\(repository)/../ran"))
    if and.contains("mkdir") {
      #expect(try machine.runs().count == 1, "another folder than the run's is not removed")
      #expect(
        run.log.contains(#/gate: left \/[^ ]*\/og-[^ ]*, which is another folder than /#),
        "\(run.log)")
    } else {
      #expect(try machine.runs() == [], "\(run.log)")
    }
  }
}

/// The step beside it has the run's.
@Test func aStepThatNamesTMPDIRKeepsItsOwn() throws {
  let script = "echo $TMPDIR >>../its"
  let names = describedStep("names", script).replacing(
    #""fix""#, with: #""environment": { "TMPDIR": "/kite" }, "fix""#)
  try onAMachine(describedGate(describedStep("has", script), names)) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.log)")
    let its = try said("its", beside: repository).split(separator: "\n").sorted()
    try #require(its.count == 2, "\(its)")
    #expect(its[0] == "/kite")
    #expect(its[1].contains("/og-"), "\(its)")
  }
}

/// Its daemon goes on after the run, and would have the run's folder for its own by what the system answers on macOS. On
/// Linux the variable says nothing to anyone, and is given here. The Java that the start looks for is a stand-in as the
/// wrapper is, so that this holds on a Mac with none.
@Test func gradleIsStartedWithoutTheSystemsVariable() throws {
  try inRepository([
    "src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true")),
    "sdk/gradlew": "#!/bin/sh\necho \"its variable: ${DIRHELPER_USER_DIR_SUFFIX:-none}\"\n",
    "jdk/bin/java": "#!/bin/sh\n",
  ]) { repository in
    try makeExecutable("\(repository)/sdk/gradlew")
    try makeExecutable("\(repository)/jdk/bin/java")
    let run = try oneGate(
      "gradle", "sdk", "tasks", in: repository,
      environment: [
        "DIRHELPER_USER_DIR_SUFFIX": "kite", "JAVA_HOME": "\(repository)/jdk",
      ])
    #expect(run.end == .exited(0), "\(run.log)")
    #expect(run.log.contains("its variable: none"), "\(run.log)")
  }
}

/// What SwiftPM leaves at each run is nothing that a step's writer can mend.
@Test func whatAStepLeftInTheRunsFolderIsToldButWhatIsTheToolchains() throws {
  let makes = "i=0; while [ $i -lt 120 ]; do i=$((i + 1)); mkdir "
  let gate = describedGate(
    describedStep("swiftpms", "\(makes) $TMPDIR/TemporaryDirectory.k$i $TMPDIR/_a_$i.lock; done"),
    describedStep("its-own", "\(makes) $TMPDIR/kite-$i; done"))
  try onAMachine(gate) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.log)")
    let told = run.log.split(separator: "\n").filter {
      $0.contains(" entries in the run's ")
    }
    try #require(told.count == 1, "\(run.log)")
    #expect(told[0].contains(": its-own left 120 entries "), "\(told[0])")
    #expect(told[0].hasSuffix(": 120 of kite-…: what makes one is to delete it"), "\(told[0])")
  }
}

/// The lock of a killed run is let go by the kernel. The next run, of any repository, removes that one's folder, with a
/// link in it and not what the link names, and neither one whose run goes on nor anything else of the machine's folder.
@Test func whatAKilledRunLeftGoesWithTheNextAndNothingElse() throws {
  let step = describedStep(
    "dies",
    "mkdir $TMPDIR/made && ln -s / $TMPDIR/made/root && ln -s $PWD/.. $TMPDIR/link; kill -KILL $PPID"
  )
  try onAMachine(describedGate(step)) { machine, repository in
    let killed = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(killed.end == .signaled(SIGKILL), "\(killed.log)")
    let left = try machine.runs()
    try #require(left.count == 1, "\(left)")
    try machine.plant(["a": "a"], inTheRun: "og-aliveA")
    let others = ["gate-kite-1-aaaaaa/a", "og-aaaaaa/a", "og-a/a"]
    try write(Dictionary(uniqueKeysWithValues: others.map { ($0, "a") }), in: machine.folder)
    let held = unsafe open("\(machine.ofTheFiles)/og-aliveA", O_RDONLY | O_CLOEXEC)
    defer { close(held) }
    #expect(flock(held, LOCK_EX | LOCK_NB) == 0)

    // a part there is none of, so that no step is run
    let next = try oneGate("test", "kite", in: repository, environment: machine.environment)
    for said in ["removing the temporary folders", "removed 1 temporary folder"] {
      #expect(
        next.log.contains("one-gate: \(said) of runs that have ended, in "),
        "\(next.log)")
    }
    for name in others + ["og-aliveA/a"] {
      #expect(isThere("\(machine.folder)/\(name)"), "\(name): \(next.log)")
    }
    #expect(isThere("\(machine.ofTheFiles)/og-aliveA"))
    #expect(!isThere("\(machine.folder)/\(left[0])"), "\(next.log)")
    #expect(isThere("\(repository)/src/a"))
    let last = try oneGate("test", "kite", in: repository, environment: machine.environment)
    #expect(!last.log.contains("one-gate: remov"), "\(last.log)")
  }
}

/// Another program's folder may have the name of a run's that is gone, or stand among the files that tell what runs there
/// are. The run's own is told by its device and its inode, which may be another's after a restart too: so what has the name
/// stands, and `one-gate test` tells of it, as nothing else would remove it, until somebody has.
@Test func aFolderOfAnotherProgramUnderARunsNameStandsAndIsToldOf() throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    try machine.plant(["a": "a"], inTheRun: "og-others", made: repository)
    try write(["og-images/a": "a", "images/a": "a", "abcdef/a": "a"], in: machine.ofTheFiles)
    let run = try oneGate("systems", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.log)")
    #expect(isThere("\(machine.folder)/og-others/a"))
    #expect(!run.log.contains("one-gate: left "), "\(run.log)")
    let command = try Regex(
      "one-gate: left /[^ ]*/og-others, which is another folder .*: look into it, and rm -rf '/[^ ]*/og-others' removes it"
    )
    for _ in 1...2 {
      // a part there is none of, so that no step is run
      let told = try oneGate("test", "kite", in: repository, environment: machine.environment)
      #expect(told.log.contains(command), "\(told.log)")
      #expect(isThere("\(machine.folder)/og-others/a"))
    }
    try FileManager.default.removeItem(atPath: "\(machine.folder)/og-others")
    let last = try oneGate("test", "kite", in: repository, environment: machine.environment)
    #expect(!last.log.contains("one-gate: left "), "\(last.log)")
    #expect(
      !isThere("\(machine.ofTheFiles)/og-others"), "what has its name is gone, so its file goes")
    for name in ["og-images/a", "images/a", "abcdef/a"] {
      #expect(isThere("\(machine.ofTheFiles)/\(name)"), "\(name)")
    }
  }
}

/// Its file says no folder yet: what it made is empty, and a folder that holds something is another program's.
@Test func aRunKilledBeforeItsFileSaysItsFolderLeavesNothing() throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    for name in ["og-empty1", "og-gone11", "og-others"] {
      try machine.plant(fileOfTheRun: name, holding: "")
    }
    try machine.plant(fileOfTheRun: "og-halfAA", holding: "66306 12")
    for made in ["og-empty1", "og-halfAA"] {
      try FileManager.default.createDirectory(
        atPath: "\(machine.folder)/\(made)", withIntermediateDirectories: false)
    }
    try write(["og-others/a": "a"], in: machine.folder)
    let run = try oneGate("systems", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.log)")
    #expect(try machine.names().filter { $0.hasPrefix("og-") } == ["og-others"])
    #expect(isThere("\(machine.folder)/og-others/a"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: machine.ofTheFiles) == [])
  }
}

/// Another program compares a command's output, or reads its errors. None waits for another, and each that meets another
/// at the file of a killed run goes on without a word, as does the one that removes it.
@Test func manyRunsThatBeginAtOnceSayNothingOfTheirFolders() throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    for at in 100..<140 { try machine.plant(["a/b": "a"], inTheRun: "og-end\(at)") }
    let run = try attemptInOneLog(
      [
        "sh", "-c",
        #"i=0; while [ $i -lt 60 ]; do "$1" systems >>../said 2>>../wrong & i=$((i + 1)); done; wait"#,
        "sh", try besideTheTests("one-gate"),
      ], in: repository, environment: .ofThisProcess(adding: machine.environment))
    #expect(run.end == .exited(0), "\(run.log)")
    #expect(try said("wrong", beside: repository) == "")
    let lines = try said("said", beside: repository).split(separator: "\n")
    #expect(lines.count == 60)
    #expect(Set(lines).count == 1, "\(lines)")
    #expect(try machine.runs() == [])
  }
}

/// The next run removes the rest.
@Test func noFolderOfAKilledRunIsBegunAfterASignal() throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    for name in ["og-ended1", "og-ended2"] { try machine.plant(["a": "a"], inTheRun: name) }
    let run = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "deletes-folders-of-ended-runs"], in: repository,
      environment: .ofThisProcess(adding: machine.environment))
    #expect(run.end == .exited(128 + SIGTERM), "\(run.log)")
    #expect(!run.log.contains("began the work"), "\(run.log)")
    #expect(try machine.runs().count == 1, "\(run.log)")
  }
}

@Test(arguments: [(["version"], false), (["systems"], true)])
func aSubcommandThatStartsNothingItselfMakesNoFolder(words: [String], makesOne: Bool) throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    let run = try attemptInOneLog(
      [try besideTheTests("one-gate")] + words, in: repository,
      environment: .ofThisProcess(adding: machine.environment), stoppingAfter: .seconds(60))
    #expect(isThere(machine.ofTheFiles) == makesOne, "\(run.log)")
  }
}

/// The lines of the end tell of it, the last of them once it is gone.
@Test func aSignalEndsTheRunWithItsFolderRemoved() throws {
  let step = describedStep("waits", "mkdir $TMPDIR/left; kill -TERM $PPID; sleep 900")
  try onAMachine(describedGate(step)) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(128 + SIGTERM), "\(run.log)")
    let last = String(run.log.split(separator: "\n").last ?? "")
    #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(last)")
    #expect(last.contains("the run's temporary folder "), "\(last)")
    #expect(last.contains(" Left: nothing it knows of."), "\(last)")
    #expect(run.log.components(separatedBy: "gate: ended by ").count == 2)
    #expect(try machine.runs() == [])
  }
}

@Test func aStepThatLeavesManyFoldersIsToldOfAndPasses() throws {
  let step = describedStep(
    "leaves", "i=0; while [ $i -lt 130 ]; do mkdir $TMPDIR/Kite.$i; i=$((i + 1)); done")
  try onAMachine(describedGate(step, describedStep("tidy", "true"))) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.log)")
    let told = run.log.split(separator: "\n").filter { $0.contains(" entries in ") }
    #expect(told.count == 1, "\(run.log)")
    #expect(
      told.first?.hasPrefix("src: leaves left 130 entries in the run's temporary folder ") == true)
    #expect(told.first?.contains(": 130 of Kite.…: ") == true, "\(told)")
  }
}

/// Programs have a folder `og` or `og<number>` of their own, open to others, by the name of a package or of a project.
@Test func aFolderOfAnotherProgramByAShortNameIsNoneOfTheRuns() throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    for name in ["og", "og\(getuid())"] {
      try write(["\(name)/a": "a"], in: machine.folder)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: "\(machine.folder)/\(name)")
    }
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.log)")
    #expect(isThere("\(machine.folder)/og/a"))
  }
}

/// Whoever may write there says what the next run removes.
@Test(arguments: [0o777, 0o755, 0o770])
func aFolderOfTheirFilesThatIsNotItsUsersAloneIsRefused(rights: Int) throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    try FileManager.default.createDirectory(
      atPath: machine.ofTheFiles, withIntermediateDirectories: false)
    try FileManager.default.setAttributes(
      [.posixPermissions: rights], ofItemAtPath: machine.ofTheFiles)
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(1), "\(run.log)")
    #expect(
      run.log.contains(
        "is not open to its user alone (\(String(rights, radix: 8))): chmod 700 "),
      "\(run.log)")
    #expect(!run.log.contains("src: "), "\(run.log)")
  }
}

@Test func aLinkInThePlaceOfTheFolderOfTheirFilesIsRefused() throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    try FileManager.default.createSymbolicLink(
      atPath: machine.ofTheFiles, withDestinationPath: repository)
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(1), "\(run.log)")
    #expect(
      run.log.contains("for which it makes \(machine.ofTheFiles): "),
      "\(run.log)")
  }
}

#if os(Linux)
  /// The library leaves the folder that a program printed into where it cannot remove it, and tells how it is read. What the
  /// failure names is there after the run and after the next, and nothing beside it is.
  /// The path of the machine's temporary folder may hold a blank and a `'`.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
    ), arguments: ["tmpdir", "tmp dir", "one's tmp"])
  func theFolderThatAFailureNamesStaysPastTheRunsEnd(name: String) throws {
    let step = describedStep(
      "hides", #"mkdir "$TMPDIR/left"; chmod 500 "$(dirname "$(readlink /proc/$$/fd/1)")""#)
    try onAMachine(describedGate(step)) { around, repository in
      let machine = Machine(folder: "\(around.folder)/\(name)")
      try FileManager.default.createDirectory(
        atPath: machine.folder, withIntermediateDirectories: false)
      let run = try oneGate("test", "src", in: repository, environment: machine.environment)
      #expect(run.end == .exited(1), "\(run.log)")
      let named = try #require(
        run.log.firstMatch(of: #/; and (\/.+?) cannot be removed: /#), "\(run.log)")
      let folder = String(named.output.1)
      #expect(run.log.contains("gate: left the folder \(folder), which holds "), "\(run.log)")
      #expect(folder.hasPrefix("\(try realPath(machine.folder))/"), "\(folder)")
      #expect(isThere(folder), "\(run.log)")
      #expect(!isThere("\(folder)/../left"), "\(run.log)")
      let next = try oneGate("systems", in: repository, environment: machine.environment)
      #expect(isThere(folder), "\(next.log)")
      let told = try oneGate("test", "kite", in: repository, environment: machine.environment)
      #expect(isThere(folder), "\(told.log)")
      #expect(!told.log.contains("temporary folder"), "\(told.log)")
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
      try FileManager.default.removeItem(atPath: folder)
      _ = try oneGate("systems", in: repository, environment: machine.environment)
      #expect(try machine.runs() == [])
    }
  }
#endif

/// By which a test of what macOS guards asks whether macOS refuses a program such a folder: a folder that is not there is no
/// refusal, and the question fails.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may list a folder whatever its rights, so none is refused: run this test as another user")
)
func whetherAProgramMayListAFolderIsAnsweredWhereItCanBeAsked() throws {
  try inFolder { folder in
    try write(["open/a": "a", "closed/a": "a"], in: folder)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: "\(folder)/closed")
    let words = [try besideTheTests("interrupted-gate"), "lists-a-folder"]
    #expect(try answer(words + ["\(folder)/open"]) == "listed")
    #expect(try answer(words + ["\(folder)/closed"]) == "refused")
    let (end, said) = try attemptInOneLog(words + ["\(folder)/none"], in: folder)
    #expect(end == .exited(1), "\(said)")
    #expect(said.contains("\(folder)/none"), "\(said)")
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o700], ofItemAtPath: "\(folder)/closed")
  }
}

/// A swift-test held to the silence of its tests has the run's temporary folder for its own, as every step has, and the variable
/// by which macOS's system answers with it: a folder of the step's own, by `TMPDIR`, had a gate that the step started make its
/// folder within the step's, took the variable from swift test, so the system answered it with the user's own folder, and hid what
/// its tests left, which went with the step's folder unsaid. The test of the step writes what it was given and leaves 130 folders
/// in `$TMPDIR`, which the part then says of. On macOS a run sets the variable where its folder is in the system's, to its
/// folder's name, which is `TMPDIR`'s; Linux's run sets none, so the test gives the gate one to be kept.
@Test func aSwiftTestHeldToTheSilenceHasTheRunsTemporaryFolderAsEveryStep() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
    """,
    "Tests/KiteTests/KiteTests.swift": #"""
    import Foundation
    import Testing

    @Test func leaves() throws {
      let environment = ProcessInfo.processInfo.environment
      let temporary = environment["TMPDIR"]!
      let system = environment["DIRHELPER_USER_DIR_SUFFIX"] ?? "none"
      try "TMPDIR=\(temporary)\nDIRHELPER_USER_DIR_SUFFIX=\(system)\n"
        .write(toFile: "../said", atomically: true, encoding: .utf8)
      for n in 0..<130 {
        try FileManager.default.createDirectory(
          atPath: "\(temporary)/Kite-left-\(n)", withIntermediateDirectories: false)
      }
    }
    """#,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "stops-after": 600, "stops-when-silent": 60, "swift-test": {"package": "."},
        "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    #if os(macOS)
      let given: [String: String] = [:]
    #else
      let given = ["DIRHELPER_USER_DIR_SUFFIX": "og-outer"]
    #endif
    let ended = try oneGate("test", "p", in: folder, environment: given)
    #expect(ended.end == .exited(0), "\(ended.log)")
    // written beside the repository, as `swift test` runs in the package
    let said = try String(contentsOfFile: "\(folder)/../said", encoding: .utf8)
    let temporary = try #require(said.split(separator: "\n").first { $0.hasPrefix("TMPDIR=") })
    let name = URL(fileURLWithPath: String(temporary.dropFirst("TMPDIR=".count))).lastPathComponent
    #expect(name.wholeMatch(of: /og-[A-Za-z0-9]{6}/) != nil, "\(said)")
    #if os(macOS)
      let system = haveTheSystemsTemporaryFolder() ? name : "none"
    #else
      let system = "og-outer"
    #endif
    #expect(said.contains("DIRHELPER_USER_DIR_SUFFIX=\(system)\n"), "\(said)")
    #expect(ended.log.contains("left 130 entries in the run's temporary folder"), "\(ended.log)")
  }
}

#if os(macOS)
  /// The temporary folder that the system answers these tests with. Foundation asks the system before it reads TMPDIR.
  private func systemsTemporaryFolder() -> String {
    FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
  }

  /// Whether these tests have the system's temporary folder for theirs. A run that is given another by TMPDIR makes no
  /// folder in the system's, which then answers with the user's own.
  private func haveTheSystemsTemporaryFolder() -> Bool {
    guard let given = ProcessInfo.processInfo.environment["TMPDIR"], !given.isEmpty else {
      return true
    }
    return URL(fileURLWithPath: given).resolvingSymlinksInPath().path == systemsTemporaryFolder()
  }

  /// A gate gives its steps the system's folders by this variable, so there the test after this one runs: a skip in every
  /// gate would pass unseen.
  @Test(
    .enabled(
      if: ProcessInfo.processInfo.environment["DIRHELPER_USER_DIR_SUFFIX"] != nil,
      "no run of one-gate gave these tests folders of the system's, as each gate that is in no sandbox does"
    ))
  func theTestsOfAGateHaveTheSystemsTemporaryFolder() {
    #expect(haveTheSystemsTemporaryFolder())
  }

  /// The system answers a program of a step with the run's folder in the user's temporary folder and with one of the same
  /// name in the user's cache folder, each made before it can ask, as root alone could remove one that the system made. Both
  /// go as the run ends, and with the next run where it was killed. The run these tests are in has its own beside them.
  @Test(
    .enabled(
      if: haveTheSystemsTemporaryFolder(),
      """
      TMPDIR gives these tests another temporary folder than the system's, \(systemsTemporaryFolder()), as a sandbox with \
      folders of its own does, so a run makes none in the system's: a run outside such a sandbox runs this test
      """), arguments: ["true", "kill -KILL $PPID"])
  func aRunHasBothFoldersOfTheSystemsByOneName(ends: String) throws {
    let program = quotedForTheShell(try besideTheTests("interrupted-gate"))
    let step = describedStep(
      "asks",
      "\(program) says-the-systems-folders >../said && echo a >\"${TMPDIR}made\" && ls $TMPDIR >../left; \(ends)"
    )
    try inRepository(["src/a": "1", "one-gate.json": describedGate(step)]) { repository in
      let run = try oneGate("test", "src", in: repository)
      #expect(run.end == (ends == "true" ? .exited(0) : .signaled(SIGKILL)), "\(run.log)")
      let folders = try said("said", beside: repository).split(separator: "\n").map(String.init)
      try #require(folders.count == 4, "\(folders)")
      let names = Set(folders.map { URL(fileURLWithPath: $0).lastPathComponent })
      #expect(names.count == 1, "\(folders)")
      #expect(names.first?.wholeMatch(of: /og-[A-Za-z0-9]{6}/) != nil, "\(folders)")
      #expect(folders[0].contains("/C/"), "\(folders)")
      #expect(folders[1].contains("/T/"), "\(folders)")
      #expect(folders[3].hasSuffix("/"), "\(folders)")
      #expect(try said("left", beside: repository).contains("made"))
      if ends != "true" { _ = try oneGate("systems", in: repository) }
      for folder in folders { #expect(!isThere(folder), "\(folder)") }
    }
  }

  /// The system answers a step's programs with the user's own then, and what the step named stays theirs.
  @Test func aStepThatNamesTMPDIRIsStartedWithoutTheSystemsVariable() throws {
    let step = describedStep(
      "asks", "echo $TMPDIR ${DIRHELPER_USER_DIR_SUFFIX:-none} >../said"
    ).replacing(#""fix""#, with: #""environment": { "TMPDIR": "/kite" }, "fix""#)
    try inRepository(["src/a": "1", "one-gate.json": describedGate(step)]) { repository in
      let run = try oneGate("test", "src", in: repository)
      #expect(run.end == .exited(0), "\(run.log)")
      #expect(try said("said", beside: repository) == "/kite none")
    }
  }

  /// The user's own temporary folder, whatever run these tests are in, as macOS guards what is one folder below it alone.
  private func usersTemporaryFolder() throws -> String {
    // getconf goes by no variable that a run sets
    let asked = try answeredInTime(["getconf", "DARWIN_USER_TEMP_DIR"])
    guard asked.end == .exited(0) else {
      throw Refused("getconf ended with \(asked.end.whatHappened): \(asked.log)")
    }
    return URL(fileURLWithPath: asked.log).path
  }

  /// Runs `work` with a new folder on the user's own temporary folder, which goes after it with all in it.
  private func inAFolderOfTheUsers<Made>(_ work: (String) throws -> Made) throws -> Made {
    let folder = "\(try usersTemporaryFolder())/one-gate-asks-\(UUID().uuidString)"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
    let made = Result { try work(folder) }
    do {
      try FileManager.default.removeItem(atPath: folder)
    } catch {
      guard case .failure(let its) = made else { throw error }
      throw Refused("\(its), and \(folder) is not removed: \(error)")
    }
    return try made.get()
  }

  /// The words that start `program`, one of these tests', with `words`, so that it answers for itself, and by that has none
  /// of the rights of what started the tests. Each program is a copy in `folder`, with its signature: macOS asks on the
  /// screen before it starts such a program from a removable volume, on which a checkout and its build may lie, and holds
  /// it until someone answers. Start them there, with `environmentAwayFromTheCheckout`.
  private func answeringForItself(
    _ program: String, _ words: [String], copiedInto folder: String
  ) throws -> [String] {
    func copied(_ name: String) throws -> String {
      let copy = "\(folder)/\(name)"
      if !isThere(copy) {
        try FileManager.default.copyItem(atPath: try besideTheTests(name), toPath: copy)
      }
      return copy
    }
    let gate = try copied("interrupted-gate")
    return [gate, "answers-for-itself", try copied(program)] + words
  }

  /// The environment of a program that answers for itself: `given`, the user's names, which Xcode's git is started, and a
  /// home and git's settings that name no file of the checkout, on whose volume the tests' own may lie.
  private func environmentAwayFromTheCheckout(
    home folder: String, _ given: [String: String] = [:]
  ) -> ProgramEnvironment {
    let kept = ProcessInfo.processInfo.environment.filter { name, _ in
      ["USER", "LOGNAME", "DEVELOPER_DIR"].contains(name)
    }
    let set = [
      "HOME": folder, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "GIT_CONFIG_GLOBAL": "/dev/null",
      "GIT_CONFIG_NOSYSTEM": "1",
    ]
    return .only(kept.merging(set) { $1 }.merging(given) { $1 })
  }

  /// A program of a checkout on a removable volume that answers for itself is started by macOS only once someone answers on
  /// the screen, so no word or variable it is started with may lead back there.
  @Test func aProgramThatAnswersForItselfIsStartedWithNothingOfTheCheckout() throws {
    let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().path
    let build = URL(fileURLWithPath: try besideTheTests("interrupted-gate"))
      .deletingLastPathComponent().path
    try inAFolderOfTheUsers { folder in
      let words = try answeringForItself("one-gate", [], copiedInto: folder)
      #expect(words == ["\(folder)/interrupted-gate", "answers-for-itself", "\(folder)/one-gate"])
      let environment = environmentAwayFromTheCheckout(home: folder)
      guard case .only(let variables) = environment else {
        Issue.record(
          "environmentAwayFromTheCheckout(home: \(folder)) returned \(environment), wanted .only(_)"
        )
        return
      }
      #expect(
        !variables.values.contains { $0.contains(checkout) || $0.contains(build) }, "\(variables)")
      #expect(variables["HOME"] == folder)
    }
  }

  /// Whether macOS lets these tests list the user's own `TemporaryItems`, as it does a program with Full Disk Access.
  private func mayListWhatMacOSGuards() throws -> Bool {
    let folder = try usersTemporaryFolder()
    let its = unsafe open("\(folder)/TemporaryItems", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard its >= 0 else { return errno == ENOENT }
    close(its)
    return true
  }

  /// Whether macOS refuses a program that answers for itself to list a `TemporaryItems` one folder below the user's temporary
  /// folder, asked of one that is made there and deleted after. Where that cannot be asked it throws, which fails the test.
  private func aProgramIsRefusedWhatMacOSGuards() throws -> Bool {
    try inAFolderOfTheUsers { folder in
      let guarded = "\(folder)/TemporaryItems"
      try FileManager.default.createDirectory(atPath: guarded, withIntermediateDirectories: false)
      let asked = try answeredInTime(
        try answeringForItself(
          "interrupted-gate", ["lists-a-folder", guarded], copiedInto: folder),
        in: folder, environment: environmentAwayFromTheCheckout(home: folder))
      guard asked.end == .exited(0), ["listed", "refused"].contains(asked.log) else {
        throw Refused(
          "whether macOS refuses \(guarded) was not told, as the program ended with \(asked.end.whatHappened): \(asked.log)"
        )
      }
      return asked.log == "refused"
    }
  }

  /// macOS lets no program without Full Disk Access list or remove a `TemporaryItems` one folder below the user's temporary
  /// folder, the run that has it in its own folder neither. That is told once, by the run as it ends or, where it was killed,
  /// by the next, and a run that has the right removes the folder. Another run on the machine may do so at
  /// any time here. One case after the other, as a run of the one would tell of what the other's killed run left.
  @Test(
    .enabled(
      if: try mayListWhatMacOSGuards(),
      "macOS lets these tests remove no TemporaryItems, so what they made would stay: run them from a program with Full Disk Access"
    ),
    .enabled(
      if: try aProgramIsRefusedWhatMacOSGuards(),
      "macOS lets a program that answers for itself list a TemporaryItems one folder below the user's temporary folder on this machine, so a run removes it and has none to tell of"
    ), .serialized, arguments: ["true", "kill -KILL $PPID"])
  func whatMacOSGuardsIsToldOnceAndGoesWithARunThatMayRemoveIt(ends: String) throws {
    let step = describedStep(
      "makes",
      "mkdir $TMPDIR/TemporaryItems && echo a >$TMPDIR/made && echo ${TMPDIR%/} >../its; \(ends)")
    // the repository too, as the programs that answer for themselves stand in it
    try inAFolderOfTheUsers { folder in
      let repository = "\(folder)/repository"
      try write(["src/a": "1", "one-gate.json": describedGate(step)], in: repository)
      try git(["init", "--quiet", "--initial-branch=main"], in: repository)
      try commit("first", in: repository)
      let machine = ["TMPDIR": try usersTemporaryFolder()]
      func withoutTheRight(_ part: String) throws -> (end: End, log: String) {
        try answeredInTime(
          try answeringForItself("one-gate", ["test", part], copiedInto: folder), in: repository,
          environment: environmentAwayFromTheCheckout(home: folder, machine),
          stoppingAfter: .seconds(120))
      }
      let run = try withoutTheRight("src")
      // a program that macOS did not start made nothing, and what it said is in the log
      try #require(isThere("\(folder)/its"), "\(run.end.whatHappened): \(run.log)")
      let its = try said("its", beside: repository)
      try #require(its.contains("/T/og-"), "\(its): \(run.log)")
      let told = "\(its)/TemporaryItems: Operation not permitted, as macOS lets only a program with"
      if ends == "true" {
        #expect(run.end == .exited(0), "\(run.log)")
        #expect(run.log.contains(told), "\(run.log)")
        #expect(run.log.contains("this is told once"), "\(run.log)")
      } else {
        #expect(run.end == .signaled(SIGKILL), "\(run.log)")
        // a part there is none of, so that no step is run
        let next = try withoutTheRight("kite")
        if isThere(its) { #expect(next.log.contains(told), "\(next.log)") }
      }
      #expect(!isThere("\(its)/made"), "all but what macOS guards is gone")
      let later = try withoutTheRight("kite")
      #expect(!later.log.contains(its), "\(later.log)")
      let last = try oneGate("test", "kite", in: repository, environment: machine)
      #expect(!isThere(its), "\(last.log)")
      let name = URL(fileURLWithPath: its).lastPathComponent
      #expect(!isThere("\(machine["TMPDIR"] ?? "")/one-gate-runs/\(name)"))
    }
  }
#endif
