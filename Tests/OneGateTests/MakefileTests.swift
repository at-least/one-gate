import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

// This repository's Makefile run in a folder of the test's own, by make itself; `mac` is refused or printed (-n), so
// nothing reaches a Mac.

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(
  path: "../..")
private let makefile = root.appending(path: "Makefile")

/// make, run by make test, gives the make it starts its level and flags, which then says each folder it enters
/// before the recipe's lines and shares its parent's jobs: a run of its own takes none.
let outsideAnyMake = ["MAKELEVEL": "", "MAKEFLAGS": "", "MFLAGS": ""]
private let withAMac = outsideAnyMake.merging(["ONE_GATE_MAC": "a-mac"]) { $1 }

private func withMakefile(in name: String, _ work: (String) throws -> Void) throws {
  try inFolder { scratch in
    let folder = "\(scratch)/\(name)"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try FileManager.default.copyItem(atPath: makefile.path, toPath: "\(folder)/Makefile")
    try work(folder)
  }
}

/// A worktree's .git is a file naming a folder of this machine, and with no .git the Mac's copy is no repository:
/// either is refused before anything is copied.
@Test(arguments: [".git file", "no .git"])
func makeMacRefusesACheckoutWhoseGitIsNoFolder(kind: String) throws {
  try withMakefile(in: "checkout") { folder in
    if kind == ".git file" {
      try "gitdir: /elsewhere/.git/worktrees/w\n".write(
        toFile: "\(folder)/.git", atomically: true, encoding: .utf8)
    }
    // an ssh and an rsync that reach no machine, should the refusal not come first
    try FileManager.default.createDirectory(
      atPath: "\(folder)/stand-ins", withIntermediateDirectories: true)
    for program in ["ssh", "rsync"] {
      try write([program: "#!/bin/sh\necho \"$0 $*\"\nexit 9\n"], in: "\(folder)/stand-ins")
      try makeExecutable("\(folder)/stand-ins/\(program)")
    }
    let (end, text) = try attemptInOneLog(
      ["/usr/bin/make", "mac"], in: folder,
      environment: .ofThisProcess(
        adding: withAMac.merging(["PATH": "\(folder)/stand-ins:/usr/bin:/bin"]) { $1 }))
    #expect(end == .exited(2))
    #expect(text.hasPrefix("make mac: .git here is no folder, "), "\(text)")
    #expect(!text.contains("ssh"), "\(text)")
  }
}

/// This repository is public, so the Mac's name is in none of its files: the caller's environment has it.
@Test func makeMacAsksForTheNameOfTheMac() throws {
  try withMakefile(in: "checkout") { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/.git", withIntermediateDirectories: true)
    let (end, text) = try attemptInOneLog(
      ["/usr/bin/make", "mac"], in: folder,
      environment: .ofThisProcess(adding: outsideAnyMake.merging(["ONE_GATE_MAC": ""]) { $1 }))
    #expect(end == .exited(2))
    #expect(
      text.hasPrefix(
        "make mac: ONE_GATE_MAC is not set, which names the Mac as ssh takes it: run ONE_GATE_MAC=<the Mac's ssh name> "
          + "make mac\n"), "\(text)")
  }
}

/// A space in the checkout's path is a hyphen in the copy's, as a slash is, so ssh and rsync take it as one word.
@Test func makeMacsCopyIsOneWordWhereThePathHasASpace() throws {
  try withMakefile(in: "a checkout") { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/.git", withIntermediateDirectories: true)
    let text = try answer(
      ["/usr/bin/make", "-n", "mac"], in: folder, environment: .ofThisProcess(adding: withAMac))
    let host = try answer(["hostname", "-s"])
    let real = try answer(["pwd", "-P"], in: folder)
    let copy =
      ".cache/one-gate-gate/\(host)" + real.replacing("/", with: "-").replacing(" ", with: "-")
    #expect(text.contains(" ./ a-mac:\(copy)/\n"), "\(text)")
  }
}

/// Stand-ins of swift and of the program it builds, for the Makefile in `folder`: `swift build` writes the program where
/// it is told to, and the program, as `one-gate` does, ends a run of all by the command that notes the pass, by its own
/// file. That run writes another build where the package's own `swift build` puts one, as the gate's check `build` does.
private func writeStandInsOfTheBuild(in folder: String) throws {
  let program = """
    #!/bin/sh
    echo "the program make built: $*"
    if [ "$*" = "test --all" ]; then
      mkdir -p .build/debug
      printf '#!/bin/sh\\necho another build\\n' >.build/debug/new
      chmod +x .build/debug/new
      mv .build/debug/new .build/debug/one-gate
      echo "'$0' test --all --note"
    fi

    """
  let swift = """
    #!/bin/sh
    [ "$1" = build ] || exit 0
    scratch=.build
    while [ $# -gt 0 ]; do
      if [ "$1" = --scratch-path ]; then scratch=$2; fi
      shift
    done
    mkdir -p "$scratch/debug"
    cp program "$scratch/debug/one-gate"
    chmod +x "$scratch/debug/one-gate"

    """
  try write(["program": program, "bin/swift": swift], in: folder)
  try makeExecutable("\(folder)/bin/swift")
}

/// A pass is recorded for the program that gave it, by its bytes, and the gate's own check `build` writes the package's
/// programs once more, by another build system, where `swift build` puts them. The last line of `make test` is the
/// program's own, the command that notes the pass, and it runs the program the gate was run by.
@Test func theLastLineOfMakeTestNotesThePassByTheProgramThatGaveIt() throws {
  try withMakefile(in: "a checkout") { folder in
    try writeStandInsOfTheBuild(in: folder)
    let ran = try answer(
      ["/usr/bin/make", "test"], in: folder,
      environment: .ofThisProcess(
        adding: outsideAnyMake.merging(["PATH": "\(folder)/bin:/usr/bin:/bin"]) { $1 }))
    #expect(ran.contains("\nthe program make built: test --all\n"), "\(ran)")
    let command = try #require(ran.split(separator: "\n").last)
    #expect(
      try answer(["sh", "-c", String(command)], in: "/")
        == "the program make built: test --all --note", "\(ran)")
  }
}

/// What the Mac's gate prints last is a command for the Mac, which runs no step again while the Mac's record of the pass
/// stands: so the next copy leaves the records there, and puts none of this machine's in their place. A folder of the
/// test's own is the Mac's home here, which a stand-in of ssh runs the commands in. The copy's folder has the checkout's path
/// for its name, and a name has less room than a path, so make is given a short path as the checkout's: that it takes the
/// true one `makeMacsCopyIsOneWordWhereThePathHasASpace` holds.
@Test func makeMacLeavesTheMacsRecordsAndSaysWhereItsCommandsRun() throws {
  try withMakefile(in: "checkout") { folder in
    let mac = "\(folder)/../mac"
    let ssh = """
      #!/bin/sh
      unset MAKELEVEL MAKEFLAGS MFLAGS
      shift
      cd "$MAC" && exec sh -c "$*"

      """
    try writeStandInsOfTheBuild(in: folder)
    try write(
      [
        "bin/ssh": ssh, ".git/HEAD": "ref: refs/heads/main\n", ".git/gate-records/ours": "",
        ".git/gate-shipped/ours": "", ".git/gate-run.lock/ours": "",
      ], in: folder)
    try makeExecutable("\(folder)/bin/ssh")
    let host = try answer(["hostname", "-s"])
    let copy = ".cache/one-gate-gate/\(host)-a-checkout"
    try write(
      [
        "\(copy)/.git/gate-records/theirs": "", "\(copy)/.git/gate-shipped/theirs": "",
        "\(copy)/.git/gate-run.lock/theirs": "", "\(copy)/.git/refs/heads/gone": "",
        "\(copy)/gone": "",
      ], in: mac)
    let environment = withAMac.merging([
      "PATH": "\(folder)/bin:/usr/bin:/bin", "MAC": mac,
    ]) { $1 }
    let ran = try answer(
      ["/usr/bin/make", "mac", "CURDIR=/a/checkout"], in: folder,
      environment: .ofThisProcess(adding: environment))
    let there = Set(
      try FileManager.default.subpathsOfDirectory(atPath: "\(mac)/\(copy)"))
    #expect(
      there.filter { $0.hasSuffix("/ours") || $0.hasSuffix("/theirs") || $0.hasSuffix("gone") }
        .sorted() == [
          ".git/gate-records/theirs", ".git/gate-run.lock/theirs", ".git/gate-shipped/theirs",
        ], "\(ran)")
    #expect(there.isSuperset(of: ["Makefile", ".git/HEAD"]), "\(there)")
    #expect(
      ran.hasSuffix(
        " test --all --note\nmake mac: passed. The paths and commands above are those of a-mac, in its folder ~/\(copy): "
          + "one is run from here as ssh \"a-mac\" \"cd \(copy) && …\"; a commit made here since is in it only after "
          + "the next make mac"), "\(ran)")
  }
}

/// What an agent is told to run here is the program the Makefile builds.
@Test func theInstructionsOfThisRepositoryNameTheProgramWhereMakePutsIt() throws {
  try withMakefile(in: "checkout") { folder in
    let lines = try answer(
      ["/usr/bin/make", "-n", "format"], in: folder,
      environment: .ofThisProcess(adding: outsideAnyMake)
    ).split(separator: "\n")
    let real = try answer(["pwd", "-P"], in: folder)
    let program = try #require(
      lines.last?.wholeMatch(of: /"(.+)" format/).map { String($0.output.1) }, "\(lines)")
    try #require(program.hasPrefix("\(real)/"), "\(program)")
    let instructions = try String(contentsOf: root.appending(path: "AGENTS.md"), encoding: .utf8)
    #expect(instructions.contains("`\(program.dropFirst(real.count + 1)) test`"), "\(program)")
  }
}

/// swiftly's folder goes first on the PATH only where no swift is found, as swiftly's proxy refuses to start inside a
/// toolchain swiftly started.
@Test(arguments: [true, false])
func theMakefileAddsSwiftlysFolderOnlyWhereNoSwiftIs(swiftFound: Bool) throws {
  try withMakefile(in: "checkout") { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/bin", withIntermediateDirectories: true)
    if swiftFound {
      try write(["bin/swift": "#!/bin/sh\n"], in: folder)
      try makeExecutable("\(folder)/bin/swift")
    }
    let path = "\(folder)/bin"
    let text = try answer(
      ["/usr/bin/make", "-p", "-n", "format"], in: folder,
      environment: .ofThisProcess(
        adding: outsideAnyMake.merging(["PATH": path, "HOME": "\(folder)/home"]) { $1 }))
    let line = text.split(separator: "\n").first { $0.hasPrefix("PATH := ") }
    #expect(
      line.map(String.init)
        == "PATH := \(swiftFound ? "" : "\(folder)/home/.local/share/swiftly/bin:")\(path)")
  }
}

/// `one-gate`, run by a gate's user, and this repository's Makefile look for swiftly's toolchain in one folder.
@Test func oneGateAndTheMakefileNameOneFolderOfSwiftly() throws {
  let make = try String(contentsOf: makefile, encoding: .utf8)
  let ofMake = make.components(separatedBy: "$(HOME)/").dropFirst().compactMap {
    $0.components(separatedBy: ":$(PATH)").first.flatMap { $0.contains("swiftly") ? $0 : nil }
  }
  #expect(ofMake == [swiftlyBinInHome], "one-gate: \(swiftlyBinInHome), Makefile: \(ofMake)")
}

/// The tests that make test starts itself have git's settings from no user, by the words that one-gate.json gives its steps
/// of tests: the two files cannot share them.
@Test func makeTestGivesTheMachinesTestsTheSettingsOfGitThatTheStepsHave() throws {
  let description = try JSONSerialization.jsonObject(
    with: Data(contentsOf: root.appending(path: "one-gate.json")))
  let parts = try #require((description as? [String: Any])?["parts"] as? [[String: Any]])
  let steps = parts.flatMap { $0["steps"] as? [[String: Any]] ?? [] }
  let lines = try answer(
    ["/usr/bin/make", "--dry-run", "--old-file=build", "test"], in: root.path,
    environment: .ofThisProcess(adding: outsideAnyMake))
  let words = lines.split(whereSeparator: \.isWhitespace).filter { $0.hasPrefix("GIT_") }
  for name in ["unit", "acceptance"] {
    let step = try #require(steps.first { $0["step"] as? String == name }, "\(name)")
    let given = try #require(step["environment"] as? [String: String], "\(name)")
    let ofTheStep = given.filter { $0.key.hasPrefix("GIT_") }.map { "\($0.key)=\($0.value)" }
    #expect(
      words.map(String.init).sorted() == ofTheStep.sorted(),
      "the Makefile's line of MachineTests, and one-gate.json's step \(name)")
  }
}
