import Foundation
import OneGate
import OneGateFixtures
import Testing

/// A repository of `files` beside a gate, and a PATH on which `program` is a script of the tests' own.
private func with(
  _ program: String, saying script: String, in files: [String: String],
  _ work: (_ folder: String, _ environment: [String: String]) throws -> Void
) throws {
  let gate = ["src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true"))]
  try inRepository(files.merging(gate) { $1 }) { folder in
    let programs = "\(folder)/../programs"
    try write([program: "#!/bin/sh\n\(script)\n"], in: programs)
    try makeExecutable("\(programs)/\(program)")
    let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
    try work(folder, ["PATH": "\(programs):\(path)"])
  }
}

/// A repository of one Python project: `sync` is what its `uv` does when it is to install, and `lock` the status `uv lock
/// --check` ends with.
private func withUv(
  sync: String, lock: Int = 0,
  _ work: (_ folder: String, _ environment: [String: String]) throws -> Void
) throws {
  let uv = """
    case "$*" in
      "lock --check") echo "uv says why"; exit \(lock) ;;
      *--check*) echo "Would install 1 package"; exit 1 ;;
    esac
    \(sync)
    """
  let files = [
    "a/a.py": "print(1)\n", "a/pyproject.toml": "[project]\nname = \"a\"\n",
    "a/uv.lock": "version = 1\n", ".gitignore": ".venv/\n",
  ]
  try with("uv", saying: uv, in: files, work)
}

/// One half made would be taken by the next run for the writer's own, and refused.
@Test func whatAnInstallLeftUnfinishedIsDeletedAndSaid() throws {
  func stopped(_ made: String, _ folder: String, _ environment: [String: String]) throws {
    let stopped = try oneGate("standard", in: folder, environment: environment)
    #expect(stopped.end == .exited(128 + SIGTERM), "\(stopped.log)")
    #expect(
      stopped.log.contains(
        "Deleted: \(made), whose install did not finish; the run's temporary folder "),
      "\(stopped.log)")
    #expect(stopped.log.contains(" Left: nothing"), "\(stopped.log)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/\(made)"))
  }
  func failed(_ made: String, _ folder: String, _ environment: [String: String]) throws {
    let failed = try oneGate("standard", in: folder, environment: environment)
    #expect(failed.end == .exited(1), "\(failed.log)")
    #expect(
      failed.log.contains("gate: deleted \(made), whose install did not finish"),
      "\(failed.log)")
    #expect(failed.log.contains("no network"), "\(failed.log)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/\(made)"))
  }
  let signal = "kill -TERM $PPID; while :; do :; done"
  let fault = "echo no network; exit 2"
  try withUv(sync: "mkdir -p .venv/lib; \(signal)") { try stopped("a/.venv", $0, $1) }
  try withUv(sync: "mkdir -p .venv/lib; \(fault)") { try failed("a/.venv", $0, $1) }
  let web = [
    "web/package.json": "{ \"type\": \"module\" }\n",
    "web/package-lock.json": "{ \"lockfileVersion\": 3, \"packages\": {} }\n",
    "web/a.js": "globalThis.a = 1;\n", ".gitignore": "node_modules/\n",
  ]
  let npm = "[ \"$1\" = ci ] || exit 1; mkdir -p node_modules/a"
  try with("npm", saying: "\(npm); \(signal)", in: web) { try stopped("web/node_modules", $0, $1) }
  try with("npm", saying: "\(npm); \(fault)", in: web) { try failed("web/node_modules", $0, $1) }
}

/// The standard asks for no packages where no file of the tree is read with their types, and its pass asks for none either.
@Test func aTreeWithNoScriptHasNoPackagesInstalledByAnyRun() throws {
  let files = [
    "package.json": "{}\n",
    "package-lock.json": "{ \"lockfileVersion\": 3, \"packages\": {} }\n",
  ]
  try with("npm", saying: "mkdir node_modules", in: files) { folder, environment in
    for isTheFirst in [true, false] {
      let ran = try oneGate("test", in: folder, environment: environment)
      #expect(ran.end == .exited(0), "\(ran.log)")
      #expect(
        ran.log.contains("so it was not checked again") != isTheFirst,
        "\(ran.log)")
      #expect(!FileManager.default.fileExists(atPath: "\(folder)/node_modules"))
    }
  }
}

/// A shell script is read with no package's types, so a lock above no other checked file is none that a run installs
/// from: a run by hand as little as a plain one.
@Test func aLockAboveAShellScriptAloneHasNoPackagesInstalledByAnyRun() throws {
  let files = [
    "tool/a.sh": "#!/bin/sh\nset -eu\necho a\n",
    "tool/package.json": "{}\n",
    "tool/package-lock.json": "{ \"lockfileVersion\": 3, \"packages\": {} }\n",
    ".gitignore": "node_modules/\n",
  ]
  try with("npm", saying: "mkdir node_modules", in: files) { folder, environment in
    try makeExecutable("\(folder)/tool/a.sh")
    let plain = try oneGate("test", in: folder, environment: environment)
    #expect(plain.end == .exited(0), "\(plain.log)")
    let byHand = try oneGate("test", "src", in: folder, environment: environment)
    #expect(byHand.end == .exited(0), "\(byHand.log)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/tool/node_modules"))
  }
}

/// The record of a pass is the tree's, which each worktree of the clone reads, and the packages are the checkout's.
@Test func aTreeThatMetTheStandardHasItsPackagesInstalledWhereTheyAreNot() throws {
  let lock = "{ \"lockfileVersion\": 3, \"packages\": {} }\n"
  let web = [
    "web/package.json": "{ \"type\": \"module\" }\n", "web/package-lock.json": lock,
    "web/a.js": "globalThis.a = 1;\n", ".gitignore": "node_modules/\n",
  ]
  let npm =
    "[ \"$1\" = ci ] || exit 1; mkdir node_modules; cp package-lock.json node_modules/.package-lock.json"
  try with("npm", saying: npm, in: web) { folder, environment in
    let first = try oneGate("test", in: folder, environment: environment)
    #expect(first.end == .exited(0), "\(first.log)")
    try FileManager.default.removeItem(atPath: "\(folder)/web/node_modules")
    let again = try oneGate("test", in: folder, environment: environment)
    #expect(again.end == .exited(0), "\(again.log)")
    #expect(again.log.contains("so it was not checked again"), "\(again.log)")
    #expect(
      again.log.contains("gate: installed web/node_modules, which was not there"),
      "\(again.log)")
    #expect(FileManager.default.fileExists(atPath: "\(folder)/web/node_modules"))

    // and one that is not the lock's is refused there too
    try write(
      [
        "web/node_modules/.package-lock.json": lock.replacing(
          "{}", with: "{ \"node_modules/p\": { \"version\": \"1.0.0\" } }")
      ],
      in: folder)
    let other = try oneGate("test", in: folder, environment: environment)
    #expect(other.end == .exited(1), "\(other.log)")
    #expect(
      other.log.contains("node_modules/p is there, and the lock names none"),
      "\(other.log)")
  }
}

/// A run by hand looks at no standard, and what it runs takes the packages that a plain run installs, which a clone that
/// no run was made in lacks.
@Test(arguments: [["--step", "src/unit"], ["--check", "src/rule"], ["src"]])
func aRunByHandInstallsThePackagesThatThePlainRunInstalls(words: [String]) throws {
  let web = [
    "web/package.json": "{ \"type\": \"module\" }\n",
    "web/package-lock.json": "{ \"lockfileVersion\": 3, \"packages\": {} }\n",
    "web/a.js": "globalThis.a = 1;\n", ".gitignore": "node_modules/\n",
  ]
  let npm = """
    [ "$1" = ci ] || exit 1
    echo ci >>../../installs
    mkdir node_modules
    [ ! -e ../../no-network ] || { echo no network; exit 2; }
    cp package-lock.json node_modules/.package-lock.json
    """
  let needs = "cat web/node_modules/.package-lock.json && echo ran >>../ran"
  let gate = describedGate(describedStep("unit", needs), checks: [describedCheck("rule", needs)])
  try with("npm", saying: npm, in: web) { folder, environment in
    try write(["one-gate.json": gate], in: folder)
    try write(["no-network": ""], in: "\(folder)/..")
    let why = "the packages of web/package-lock.json were not installed"
    let plain = try oneGate("test", in: folder, environment: environment)
    func byHand() throws -> (end: End, log: String) {
      try attemptInOneLog(
        try oneGateByItsName(givenBeside: environment) + ["test"] + words, in: folder,
        environment: .ofThisProcess(adding: environment))
    }
    let failed = try byHand()
    for refused in [plain, failed] {
      #expect(refused.end == .exited(1), "\(refused.log)")
      #expect(refused.log.contains("no network"), "\(refused.log)")
      #expect(refused.log.contains(why), "\(refused.log)")
      #expect(
        refused.log.contains("gate: deleted web/node_modules, whose install did not finish"),
        "\(refused.log)")
    }
    #expect(said(in: "\(folder)/../ran") == "", "\(failed.log)")
    try FileManager.default.removeItem(atPath: "\(folder)/../no-network")
    try FileManager.default.removeItem(atPath: "\(folder)/../installs")

    let installed = "gate: installed web/node_modules, which was not there"
    let first = try byHand()
    #expect(first.end == .exited(0), "\(first.log)")
    #expect(first.log.contains(installed), "\(first.log)")
    // the second finds them, and starts no npm
    let second = try byHand()
    #expect(second.end == .exited(0), "\(second.log)")
    #expect(!second.log.contains(installed), "\(second.log)")
    #expect(said(in: "\(folder)/../installs") == "ci\n", "\(second.log)")
  }
}

#if os(Linux)
  /// A step runs what a package brings, which a clone without it lacks: it is there under strace as in every other run, and
  /// npm, whose own files are no step's, is started outside of the trace. One that fails leaves nothing judged.
  @Test(.startsAStrace) func aLookAtTheReadsInstallsThePackagesBeforeItTraces() throws {
    let web = [
      "web/package.json": "{ \"type\": \"module\" }\n",
      "web/package-lock.json": "{ \"lockfileVersion\": 3, \"packages\": {} }\n",
      "web/a.js": "globalThis.a = 1;\n", ".gitignore": "node_modules/\n",
    ]
    let npm = """
      [ "$1" = ci ] || exit 1
      [ ! -e ../../no-network ] || { echo no network; exit 2; }
      sed -n 's/^TracerPid:[[:space:]]*//p' /proc/self/status >>../../tracers
      mkdir node_modules; cp package-lock.json node_modules/.package-lock.json
      """
    let gate = describedGate(describedStep("unit", "cat web/node_modules/.package-lock.json"))
    try with("npm", saying: npm, in: web) { folder, environment in
      try write(["one-gate.json": gate], in: folder)
      try write(["no-network": ""], in: "\(folder)/..")
      let failed = try oneGate("reads", in: folder, environment: environment)
      #expect(failed.end == .exited(69), "\(failed.log)")
      #expect(failed.log.contains("no network"), "\(failed.log)")
      #expect(!failed.log.contains("src: unit"), "\(failed.log)")
      try FileManager.default.removeItem(atPath: "\(folder)/../no-network")

      let look = try oneGate("reads", in: folder, environment: environment)
      #expect(look.end == .exited(0), "\(look.log)")
      #expect(
        look.log.contains("gate: installed web/node_modules, which was not there"),
        "\(look.log)")
      #expect(
        said(in: "\(folder)/../tracers") == "0\n", "once, untraced: \(look.log)")
    }
  }
#endif

/// The members of a workspace share one .venv: an install of it that ended is begun again for none of them, after a signal
/// least of all.
@Test func anInstallThatEndedIsNotBegunAgainForAnotherMemberOfItsWorkspace() throws {
  let files = [
    "pyproject.toml": "[tool.uv.workspace]\nmembers = [\"a\", \"b\"]\n", "uv.lock": "version = 1\n",
    "a/a.py": "print(1)\n", "a/pyproject.toml": "[project]\nname = \"a\"\n",
    "b/b.py": "print(1)\n", "b/pyproject.toml": "[project]\nname = \"b\"\n",
    ".gitignore": ".venv/\nsyncs\n",
  ]
  for end in ["kill -TERM $PPID; while :; do :; done", "echo no network; exit 2"] {
    let uv = "echo sync >> syncs; mkdir -p .venv/lib; [ $(wc -l < syncs) = 1 ] || exit 0; \(end)"
    try with("uv", saying: uv, in: files) { folder, environment in
      let refused = try oneGate("standard", in: folder, environment: environment)
      #expect(refused.end != .exited(0), "\(refused.log)")
      #expect(
        try String(contentsOfFile: "\(folder)/syncs", encoding: .utf8) == "sync\n",
        "\(refused.log)")
      #expect(
        !FileManager.default.fileExists(atPath: "\(folder)/.venv"), "\(refused.log)")
    }
  }
}

private let install =
  "uv sync --locked --all-packages --all-groups --no-install-workspace --inexact in a"

/// The lock is the writer's to make again only where it is not what pyproject.toml asks for, which uv ends with 1 for.
/// One that is right stands beside a `.venv` that lacks a package, as a run killed while it installed one leaves it. Where
/// uv cannot tell, as with no Python the project takes, its own words do.
@Test(arguments: [
  (
    0,
    "a/.venv lacks what a/uv.lock names, which is what its pyproject.toml asks for: run \(install)"
  ),
  (1, "a/uv.lock is not what its pyproject.toml asks for: run uv lock and then \(install)"),
  (
    2,
    "uv says why\nwhether a/.venv is what a/uv.lock names is not known, as uv lock --check ended with exit status 2: mend "
      + "what uv says above, in a"
  ),
])
func aVenvThatLacksAPackageIsToldByWhetherTheLockIsRight(lock: Int, why: String) throws {
  try withUv(sync: "exit 3", lock: lock) { folder, uv in
    try write(["a/.venv/pyvenv.cfg": "\n"], in: folder)
    let refused = try oneGate("standard", in: folder, environment: uv)
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(refused.log.contains(why), "\(refused.log)")
    #expect(FileManager.default.fileExists(atPath: "\(folder)/a/.venv/pyvenv.cfg"))
  }
}

/// The program of a stand-in that installs: it says in ../../installs that it was started. The first that was waits,
/// before it makes `folder` or, where `halfMade`, with that folder half made, until ../../go is there, and then ends as
/// `end` says where one is given. `whole` makes the folder whole.
private func installing(_ folder: String, halfMade: Bool, whole: String, end: String?) -> String {
  let half = halfMade ? "mkdir -p \(folder)/half" : ":"
  return """
    echo install >>../../installs
    if [ "$(wc -l <../../installs)" -eq 1 ]; then
      \(half)
      : >../../filling
      while [ ! -e ../../go ]; do sleep 0.01; done
      \(end ?? ":")
    fi
    mkdir -p \(folder)
    \(whole)
    """
}

private enum Ecosystem: CaseIterable {
  case npm, uv

  var folder: String { self == .npm ? "web/node_modules" : "a/.venv" }

  /// A repository with a lock of this ecosystem, and the stand-in that installs from it.
  func repository(
    halfMade: Bool, end: String?,
    _ work: (_ folder: String, _ environment: [String: String]) throws -> Void
  ) throws {
    switch self {
    case .npm:
      let files = [
        "web/package.json": "{ \"type\": \"module\" }\n",
        "web/package-lock.json": "{ \"lockfileVersion\": 3, \"packages\": {} }\n",
        "web/a.js": "globalThis.a = 1;\n", ".gitignore": "node_modules/\n",
      ]
      let npm = installing(
        "node_modules", halfMade: halfMade,
        whole: "cp package-lock.json node_modules/.package-lock.json", end: end)
      try with("npm", saying: "[ \"$1\" = ci ] || exit 1\n\(npm)", in: files, work)
    case .uv:
      let sync = installing(".venv", halfMade: halfMade, whole: ": >.venv/whole", end: end)
      let uv = """
        case "$*" in
          "lock --check") exit 0 ;;
          *--check*) [ -e .venv/whole ] && exit 0; echo "Would install 1 package"; exit 1 ;;
        esac
        \(sync)
        """
      let files = [
        "a/a.py": "print(1)\n", "a/pyproject.toml": "[project]\nname = \"a\"\n",
        "a/uv.lock": "version = 1\n", ".gitignore": ".venv/\n",
      ]
      try with("uv", saying: uv, in: files, work)
    }
  }
}

/// Starts `one-gate standard`, which goes on by itself: what it says is in `log`, and then how it ended.
private func startStandard(
  in folder: String, _ environment: [String: String], log: String
) throws {
  let words = try oneGateByItsName(givenBeside: environment) + ["standard"]
  Thread.detachNewThread {
    // one that did not start says no end, and the test waits for that and says so
    _ = try? attemptInOneLog(
      ["sh", "-c", "\"$@\" >'\(log)' 2>&1; echo \"ended $?\" >>'\(log)'", "sh"] + words,
      in: folder, environment: .ofThisProcess(adding: environment))
  }
}

/// Two runs that hold no lock of the checkout: the second begins while the first installs. It waits, says for whom, and
/// then finds the whole folder, or, where the first failed and deleted its own, installs it.
@Test(arguments: Ecosystem.allCases, [(true, String?.none), (false, "echo no network; exit 2")])
private func aSecondRunWaitsForTheInstallOfTheFirst(
  ecosystem: Ecosystem, first: (halfMade: Bool, end: String?)
) throws {
  try ecosystem.repository(halfMade: first.halfMade, end: first.end) { folder, environment in
    let beside = "\(folder)/.."
    let logs = ["\(beside)/first", "\(beside)/second"]
    try startStandard(in: folder, environment, log: logs[0])
    // whatever happens, the first is let go
    defer { try? write(["go": ""], in: beside) }
    try wait { FileManager.default.fileExists(atPath: "\(beside)/filling") }
    try startStandard(in: folder, environment, log: logs[1])
    try wait {
      said(in: logs[1]).contains("ended ") || said(in: logs[1]).contains("waiting for ")
    }
    try write(["go": ""], in: beside)
    try wait { logs.allSatisfy { said(in: $0).contains("ended ") } }

    let second = said(in: logs[1])
    #expect(second.contains("waiting for the install of packages in "), "\(second)")
    #expect(second.contains("one-gate standard"), "\(second)")
    #expect(!second.contains("npm did not write it"), "\(second)")
    #expect(!second.contains("run uv sync"), "\(second)")
    #expect(!second.contains("run npm ci"), "\(second)")
    let installs = first.end == nil ? 1 : 2
    #expect(said(in: "\(beside)/installs").split(separator: "\n").count == installs, "\(second)")
    let whole = ecosystem == .npm ? ".package-lock.json" : "whole"
    #expect(
      FileManager.default.fileExists(atPath: "\(folder)/\(ecosystem.folder)/\(whole)"),
      "\(said(in: logs[0]))\n\(second)")
  }
}

/// A signal that comes as the packages are looked at ends the run by what the look ended with: no program is started for
/// a turn that nobody will take.
@Test func aSignalAsThePackagesAreLookedAtEndsTheRunThere() throws {
  try inRepository(["a": "1"]) { folder in
    let (end, said) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "signalled-as-packages-are-looked-at", folder],
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(128 + SIGTERM), "\(said)")
    #expect(said.contains("ended with: the look was cut short"), "\(said)")
  }
}

/// Why it is not known whether the packages are whole is told beside the refusal of a turn that cannot be taken, as in git's
/// folder where this user may not write: that alone would send the reader to the rights, and not to the package-lock.json.
/// Where the turn is taken, the look in it tells the same, once.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so no turn is refused: run this test as another user"
  ), arguments: [true, false])
func whyPackagesCannotBeLookedAtIsToldWhereNoTurnCanBeTaken(turnIsTaken: Bool) throws {
  let web = [
    "web/package.json": "{ \"type\": \"module\" }\n",
    "web/package-lock.json": "{ \"lockfileVersion\": 3, \"packages\": {} }\n",
    "web/a.js": "globalThis.a = 1;\n", ".gitignore": "node_modules/\n",
  ]
  try with("npm", saying: "exit 1", in: web) { folder, environment in
    try write(
      [
        "web/package-lock.json": "no JSON\n",
        "web/node_modules/.package-lock.json": "{ \"packages\": {} }\n",
      ],
      in: folder)
    let files = FileManager.default
    if !turnIsTaken {
      try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: "\(folder)/.git")
    }
    defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: "\(folder)/.git") }
    let refused = try oneGate("standard", in: folder, environment: environment)
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(refused.log.contains("one-gate-install.lock") != turnIsTaken, "\(refused.log)")
    let told = "web/package-lock.json cannot be read as a lock of npm's ("
    #expect(refused.log.components(separatedBy: told).count == 2, "\(refused.log)")
    #expect(
      refused.log.contains("): run npm install --package-lock-only in web"), "\(refused.log)")
  }
}

/// What reads components needs node and npm, which a repository of TypeScript alone may have none of, and asks for things a
/// repository with no component has no use for.
@Test func aRepositoryWithNoComponentStartsNeitherNodeNorNpmAndMeetsNoRefusalOfThem() throws {
  let options = standardCompilerOptions.map { ", \"\($0.key)\": \($0.value)" }.joined()
  let files = [
    "a.ts": "export const a = 1;\n", "svelte.config.js": "export default {};\n",
    "tsconfig.json":
      "{ \"compilerOptions\": { \"module\": \"nodenext\", \"target\": \"es2024\", \"types\": []\(options) } }\n",
    "package.json": "{ \"type\": \"module\" }\n",
  ]
  try with("node", saying: "echo node >> \"$STARTED\"; exit 1", in: files) { folder, environment in
    let programs = "\(folder)/../programs"
    // Foundation finds the home by CFFIXED_USER_HOME and by no HOME, and so does swiftly, whose own home is this machine's
    let path = quotedForTheShell(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
    try write(
      [
        "npm": "#!/bin/sh\necho npm >> \"$STARTED\"\nexit 1\n",
        "swift": "#!/bin/sh\nunset CFFIXED_USER_HOME\nPATH=\(path)\nexec swift \"$@\"\n",
      ], in: programs)
    for program in ["npm", "swift"] { try makeExecutable("\(programs)/\(program)") }
    let started = "\(folder)/../started"
    // the tools this machine has, but what reads components, which an earlier run may have left there
    let tools = "\(folder)/../home/.cache/one-gate/tools"
    try FileManager.default.createDirectory(atPath: tools, withIntermediateDirectories: true)
    let there = "\(NSHomeDirectory())/.cache/one-gate/tools"
    let kept = try isFolder(there) ? FileManager.default.contentsOfDirectory(atPath: there) : []
    for name in kept where !name.hasPrefix("svelte-check") {
      try FileManager.default.createSymbolicLink(
        atPath: "\(tools)/\(name)", withDestinationPath: "\(there)/\(name)")
    }
    let settings = environment.merging([
      "STARTED": started, "CFFIXED_USER_HOME": "\(folder)/../home",
    ]) { $1 }
    let run = try oneGate("standard", in: folder, environment: settings)
    #expect(run.end == .exited(0), "\(run.log)")
    #expect(!FileManager.default.fileExists(atPath: started))
    // a second run, of a changed file as the first left a pass, whose oxlint tells how it was started: over the files where
    // they stand, by their paths there
    try write(["a.ts": "export const a = 2;\n"], in: folder)
    let name = try #require(
      try FileManager.default.contentsOfDirectory(atPath: tools).first { $0.hasPrefix("oxlint-") })
    let oxlint = try #require(
      try FileManager.default.contentsOfDirectory(atPath: "\(tools)/\(name)/unpacked").first)
    try FileManager.default.moveItem(atPath: "\(tools)/\(name)", toPath: "\(tools)/the-true-one")
    try write(
      [
        oxlint:
          "#!/bin/sh\necho \"$PWD $*\" >> \"$STARTED\"\nexec '\(tools)/the-true-one/unpacked/\(oxlint)' \"$@\"\n"
      ], in: "\(tools)/\(name)/unpacked")
    try makeExecutable("\(tools)/\(name)/unpacked/\(oxlint)")
    let second = try oneGate("standard", in: folder, environment: settings)
    #expect(second.end == .exited(0), "\(second.log)")
    let words = try String(contentsOf: URL(fileURLWithPath: started), encoding: .utf8)
    #expect(
      words.contains(
        /^\S+\/repository --config \S+\/oxlint\.json --disable-nested-config --type-aware --no-ignore --format=json \.\/a\.ts \.\/svelte\.config\.js\n$/
      ), "\(words)")
    let after = try FileManager.default.contentsOfDirectory(atPath: tools)
    #expect(!after.contains { $0.hasPrefix("svelte-check") }, "\(after)")
  }
}
