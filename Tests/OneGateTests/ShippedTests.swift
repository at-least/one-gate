import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A part whose build step ships `path`, made with `text` and runnable, and whose suite reads it after: or before,
/// where `suiteFirst`.
private func shipping(
  _ root: String, part: String = "p", path: String = "out/app", text: String = "app 1",
  suiteFirst: Bool = false, makes: Bool = true
)
  -> Part
{
  Part(part) { (steps) throws(PartStopped) in
    func suite() throws(PartStopped) {
      try steps.step("uses") {
        _ = try String(contentsOfFile: "\(root)/\(path)", encoding: .utf8)
      }
    }
    if suiteFirst {
      try steps.step("old") {
        try write([path: "old"], in: root)
      }
      try suite()
    }
    try steps.step("build", ships: Shipped([path], testedBy: ["uses"])) {
      try FileManager.default.createDirectory(
        atPath: "\(root)/\((path as NSString).deletingLastPathComponent)",
        withIntermediateDirectories: true)
      if makes {
        try write([path: text], in: root)
        try makeExecutable("\(root)/\(path)")
      }
    }
    if !suiteFirst { try suite() }
  }
}

/// The clone's git folder as git names it, and so the gate: on macOS a temporary folder's path starts with /private.
private func gitFolder(of folder: String) throws -> String {
  try gitAnswer(["rev-parse", "--path-format=absolute", "--git-common-dir"], in: folder)
}

private func refusal(_ work: () throws -> Void) -> String {
  do {
    try work()
    return ""
  } catch {
    return "\(error)"
  }
}

private func text(_ lines: [Line]) -> [String] {
  lines.map {
    switch $0 {
    case .passed(let text), .failed(let text): text
    }
  }
}

/// What ships is built once by the full run, tested there, kept for the tree, and given to a deploy as it was.
@Test func aShippedFileIsKeptOnceItsSuitePassedAfterItAndGivenToADeployAsItWas() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    try inFolder { target in
      // nothing ran yet
      #expect(
        refusal { try giveShipped(into: target, repository: folder) { _ in } }.hasPrefix(
          "no run of one-gate test --all passed on this machine for the tree "))
      var said: [Line] = []
      #expect(runGate([shipping(folder)], repository: folder, run: .all) { said.append($0) } == 0)
      #expect(said.contains(.passed("p: passed build uses")), "\(said)")
      let commit = try gitAnswer(["rev-parse", "HEAD"], in: folder)
      let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
      #expect(
        text(said).contains { $0.hasPrefix("gate: kept out/app for the tree \(tree) in ") },
        "\(said)")
      // kept before the pass is recorded
      #expect(
        text(said).firstIndex { $0.hasPrefix("gate: kept out/app") }
          ?? .max < text(said).firstIndex { $0.hasPrefix("gate: recorded for the tree") } ?? .min)
      // the checkout's own is not what is given
      try "changed after".write(toFile: "\(folder)/out/app", atomically: true, encoding: .utf8)
      var given: [Line] = []
      try giveShipped(into: target, repository: folder) { given.append($0) }
      #expect(try String(contentsOfFile: "\(target)/out/app", encoding: .utf8) == "app 1")
      #expect(FileManager.default.isExecutableFile(atPath: "\(target)/out/app"))
      // the file's own line, then what was given
      #expect(given.count == 2)
      #expect("\(given)".contains("of the tree \(tree) of \(commit.prefix(12))"), "\(given)")

      // a file changed where it is kept is not given
      let place = "\(folder)/.git/gate-shipped/\(tree)-\(GateSystem.current.rawValue)"
      try "tampered".write(
        toFile: "\(place)/files/out/app", atomically: true, encoding: .utf8)
      #expect(
        refusal { try giveShipped(into: target, repository: folder) { _ in } }.contains(
          "is not the file its run kept, as its sha256 differs"))

      // nor one whose run's pass is not recorded
      try FileManager.default.removeItem(atPath: "\(folder)/.git/gate-records/\(tree)")
      let unrecorded = refusal { try giveShipped(into: target, repository: folder) { _ in } }
      #expect(
        unrecorded.hasSuffix(
          "records no pass of it: delete \(try gitFolder(of: folder))/gate-shipped/\(tree)-"
            + "\(GateSystem.current.rawValue), then run one-gate test --all"),
        "\(unrecorded)")
    }
  }
}

/// A suite that ran before the build tested something else, so the run fails and keeps nothing.
@Test func aShippedFileWhoseSuiteDidNotPassAfterItFailsTheRun() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    var said: [Line] = []
    #expect(
      runGate([shipping(folder, suiteFirst: true)], repository: folder, run: .all) {
        said.append($0)
      } == 1)
    #expect(
      said.contains(
        .failed(
          "p: build ships out/app tested by uses, which did not pass after it in this run: name the steps of "
            + "p that run on them after it")), "\(said)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/.git/gate-shipped"))
  }
}

/// A suite misspelled is refused by one-gate test too, which keeps nothing.
@Test func aSuiteThatIsNoStepOfThePartIsRefusedInEachRun() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("build", ships: Shipped(["out/app"], testedBy: ["usse"])) {
        try write(["out/app": "app"], in: folder)
      }
      try steps.step("uses") {}
    }
    var said: [Line] = []
    let ran = try runParts(
      [part], running: .changed(sinceLastPass: []), files: [], root: folder
    ) { said.append($0) }
    #expect(ran.ends == ["failed at p/build"])
    #expect(ran.shipped.isEmpty)
    #expect(
      said.contains(
        .failed(
          "p: build ships files tested by usse, which is no test step of p: name the steps of p that run on them"
        )
      ), "\(said)")
  }
}

/// one-gate test runs a step that ships as any other and keeps nothing: the full run alone ships.
@Test func gateTestKeepsNothing() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    var said: [Line] = []
    let ran = try runParts(
      [shipping(folder)], running: .changed(sinceLastPass: []), files: [], root: folder
    ) { said.append($0) }
    #expect(ran.ends.isEmpty, "\(said)")
    #expect(ran.shipped.isEmpty)
  }
}

@Test(arguments: [
  (false, "it ships out/app, which it did not make: name the files its build leaves"),
  (true, "it ships out/app, which is a folder: name each file in it that a deploy takes"),
])
func aBuildThatLeavesNoFileWhereItShipsOneFails(folderThere: Bool, says: String) throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    if folderThere {
      try FileManager.default.createDirectory(
        atPath: "\(folder)/out/app", withIntermediateDirectories: true)
    }
    var said: [Line] = []
    #expect(
      runGate([shipping(folder, makes: false)], repository: folder, run: .all) {
        said.append($0)
      } == 1)
    #expect("\(said)".contains(says), "\(said)")
  }
}

/// What the suite tested is what ships: a later step of the part that writes it fails the part.
@Test func aShippedFileALaterStepOfItsPartChangesFailsThePart() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("build", ships: Shipped(["out/app"], testedBy: ["uses"])) {
        try write(["out/app": "release"], in: folder)
      }
      try steps.step("uses") { try write(["out/app": "rebuilt for the tests"], in: folder) }
    }
    var said: [Line] = []
    #expect(runGate([part], repository: folder, run: .all) { said.append($0) } == 1)
    #expect(
      said.contains(
        .failed(
          "p: build ships out/app and a later step of p changed out/app after it passed: let no step after it "
            + "write what it ships")), "\(said)")
  }
}

/// A later part that writes a shipped file leaves it unkept and the tree unrecorded, so the next run runs again.
@Test func aShippedFileALaterPartChangesIsNotKeptAndThePassIsNotRecorded() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
    let later = Part("q") { (steps) throws(PartStopped) in
      try steps.step("overwrites") { try write(["out/app": "another"], in: folder) }
    }
    var said: [Line] = []
    #expect(
      runGate([shipping(folder), later], repository: folder, run: .all) { said.append($0) } == 1)
    #expect(
      text(said).contains {
        $0.hasPrefix(
          "gate: every part passed, and the pass is not recorded, as out/app cannot be kept for one-gate shipped: "
            + "\(root)/out/app is not the file that passed")
      }, "\(said)")
    // the copy refused leaves no half-made folder behind, whatever such a one is named
    let left = try FileManager.default.contentsOfDirectory(atPath: "\(folder)/.git/gate-shipped")
    #expect(left == [], "\(left)")
    var again: [Line] = []
    _ = runGate([shipping(folder), later], repository: folder, run: .all) { again.append($0) }
    #expect(!text(again).contains { $0.contains("already passed") }, "\(again)")
  }
}

/// A folder a killed gate left half made is deleted by the next run that keeps shipped files; one of a running gate is
/// left.
@Test func aShippedFolderAKilledGateLeftHalfMadeIsDeleted() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let ended = Process()
    ended.executableURL = URL(fileURLWithPath: "/bin/sh")
    ended.arguments = ["-c", "exit 0"]
    try ended.run()
    ended.waitUntilExit()
    let system = GateSystem.current.rawValue
    let shipped = "\(folder)/.git/gate-shipped"
    let killed = "\(shipped)/0000-\(system).making-\(ended.processIdentifier)"
    // by a OneGate that wrote the number alone, and by one of this version
    let running = "\(shipped)/1111-\(system).making-\(ProcessInfo.processInfo.processIdentifier)"
    let runningToo = "\(shipped)/2222-\(system).making-\(try MakerOfAThing.thisProcess().text)"
    // whose number this process has now
    let killedBefore = "\(running)_1b00000000"
    for each in [killed, running, runningToo, killedBefore] {
      try FileManager.default.createDirectory(atPath: each, withIntermediateDirectories: true)
    }
    var said: [Line] = []
    #expect(
      runGate([shipping(folder)], repository: folder, run: .all) { said.append($0) } == 0, "\(said)"
    )
    #expect(!FileManager.default.fileExists(atPath: killed), "\(said)")
    #expect(!FileManager.default.fileExists(atPath: killedBefore), "\(said)")
    #expect(FileManager.default.fileExists(atPath: running))
    #expect(FileManager.default.fileExists(atPath: runningToo))
    // by git's path of the folder, which on macOS is the temporary folder's real one (/private/var)
    let name = (killed as NSString).lastPathComponent
    #expect(
      text(said).contains {
        $0.hasPrefix("gate: deleted ")
          && $0.hasSuffix("/\(name), half made by a gate that was killed")
      }, "\(said)")
  }
}

/// A shipped path the tree holds changes the tree when it is built, so the run is refused before it builds.
@Test func aShippedPathGitDoesNotIgnoreIsRefusedBeforeTheBuild() throws {
  try inRepository(["a": "1"]) { folder in
    var said: [Line] = []
    #expect(runGate([shipping(folder)], repository: folder, run: .all) { said.append($0) } == 1)
    #expect(
      "\(said)".contains(
        "the test step build ships out/app, which git does not ignore: a file the tree holds changes the tree when "
          + "the build writes it, so add /out/app to .gitignore"), "\(said)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/out/app"))
  }
}

/// What a run reads of the files git ignores is named by no tree, so a step that ships is refused before it builds.
@Test func aRunGivenFilesGitIgnoresShipsNothing() throws {
  try inRepository(
    [
      ".gitignore": "/out/\n/kept/\n", "a": "1",
      "one-gate.Dockerfile": "FROM swift\nLABEL one-gate.reads=\"kept/file\"\n",
    ]
  ) { folder in
    var said: [Line] = []
    #expect(runGate([shipping(folder)], repository: folder, run: .all) { said.append($0) } == 1)
    #expect(
      "\(said)".contains(
        "the test step build ships files, and one-gate.Dockerfile gives the run kept/file by LABEL one-gate.reads, "
          + "which git ignores"), "\(said)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/out/app"))
  }
}

@Test func twoStepsThatShipOneFileFail() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    var said: [Line] = []
    #expect(
      runGate([shipping(folder), shipping(folder, part: "q")], repository: folder, run: .all) {
        said.append($0)
      } == 1)
    #expect(
      said.contains(
        .failed(
          "q: build ships out/app and an earlier step ships out/app too: let one step ship each file"
        )),
      "\(said)")
  }
}

/// A run of some parts adds what it ships to what a run of the others kept for the tree, and both are given.
@Test func aRunOfSomePartsAddsToWhatARunOfAllKeptForTheTree() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    try inFolder { target in
      let parts = [
        shipping(folder, path: "out/a", text: "a 1"),
        shipping(folder, part: "q", path: "out/b", text: "b 1"),
      ]
      #expect(runGate(parts, repository: folder, run: .all) { _ in } == 0)
      var said: [Line] = []
      #expect(
        runGate([shipping(folder, path: "out/a", text: "a 2")], repository: folder, run: .all) {
          said.append($0)
        } == 0)
      #expect(
        text(said).contains { $0.contains(", beside what the runs of other parts kept for it") },
        "\(said)")
      try giveShipped(into: target, repository: folder) { _ in }
      #expect(try String(contentsOfFile: "\(target)/out/a", encoding: .utf8) == "a 2")
      #expect(try String(contentsOfFile: "\(target)/out/b", encoding: .utf8) == "b 1")
    }
  }
}

/// A product may name the commit it was built from, as a server that says its version does: one built from files no
/// commit held is not given once a commit holds them, and the full run of that commit builds it again.
@Test func filesNoCommitHeldAreBuiltAgainOnceACommitHoldsThem() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    try inFolder { target in
      try "2".write(toFile: "\(folder)/a", atomically: true, encoding: .utf8)
      #expect(runGate([shipping(folder)], repository: folder, run: .all) { _ in } == 0)
      #expect(
        refusal { try giveShipped(into: target, repository: folder) { _ in } }.hasPrefix(
          "the checkout's files are not HEAD's commit's"))
      try commit("second", in: folder)
      let head = try gitAnswer(["rev-parse", "HEAD"], in: folder)
      let refused = refusal { try giveShipped(into: target, repository: folder) { _ in } }
      #expect(
        refused.contains("were built from files no commit held, and HEAD is \(head.prefix(12))"),
        "\(refused)")
      var said: [Line] = []
      #expect(
        runGate([shipping(folder, text: "app 2")], repository: folder, run: .all) {
          said.append($0)
        } == 0)
      #expect(!text(said).contains { $0.contains("already passed") }, "\(said)")
      try giveShipped(into: target, repository: folder) { _ in }
      #expect(try String(contentsOfFile: "\(target)/out/app", encoding: .utf8) == "app 2")
    }
  }
}

/// A reword or a rebase to the same tree makes another commit: what the tree's run built names the old one, so
/// one-gate shipped refuses it, naming both, and the full run of the new commit runs again, saying why, with no record deleted.
@Test func aRewordedCommitOfAPassedTreeRunsAgainAndIsGivenItsOwnBuild() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    try inFolder { target in
      // the build writes the commit it was built from into what ships
      let naming = Part("p") { (steps) throws(PartStopped) in
        try steps.step("build", ships: Shipped(["out/app"], testedBy: ["uses"])) {
          try write(["out/app": try gitAnswer(["rev-parse", "HEAD"], in: folder)], in: folder)
        }
        try steps.step("uses") {
          _ = try String(contentsOfFile: "\(folder)/out/app", encoding: .utf8)
        }
      }
      #expect(runGate([naming], repository: folder, run: .all) { _ in } == 0)
      let first = try gitAnswer(["rev-parse", "HEAD"], in: folder)
      try git(["commit", "--quiet", "--amend", "--message", "reworded"], in: folder)
      let second = try gitAnswer(["rev-parse", "HEAD"], in: folder)
      let refused = refusal { try giveShipped(into: target, repository: folder) { _ in } }
      #expect(
        refused.contains(
          "were built from commit \(first.prefix(12)), and HEAD is \(second.prefix(12))"),
        "\(refused)")
      var said: [Line] = []
      #expect(runGate([naming], repository: folder, run: .all) { said.append($0) } == 0)
      #expect(
        text(said).contains {
          $0.hasSuffix(
            "what its run shipped was built from commit \(first.prefix(12)), and the files are commit "
              + "\(second.prefix(12))'s, so it runs again to build them from it")
        }, "\(said)")
      try giveShipped(into: target, repository: folder) { _ in }
      #expect(try String(contentsOfFile: "\(target)/out/app", encoding: .utf8) == second)
      // and a third run has nothing to build again
      var third: [Line] = []
      #expect(runGate([naming], repository: folder, run: .all) { third.append($0) } == 0)
      #expect(text(third).contains { $0.contains("already passed") }, "\(third)")
    }
  }
}

/// On Linux the image of the container is built first, which takes minutes: a run by hand says before it why the tree
/// that passed runs again, whether its Dockerfile fixes the Swift or not. The run is refused after it, by a docker that
/// does not answer, in a process of its own, as that docker is put on the PATH of the whole process.
@Test func whyWhatShipsIsBuiltAgainIsSaidBeforeAContainerIsBegun() async {
  await #expect(processExitsWith: .success) {
    for image in ["swift:6.4.3-trixie", "debian:13"] {
      try inRepository([".gitignore": "/out/\n", "a": "1", containerFile: "FROM \(image)\n"]) {
        folder in
        try putOnThePath("docker", "exit 1", in: "\(folder)/../bin")
        let shipping = Part("p") { (steps) throws(PartStopped) in
          try steps.step("build", ships: Shipped(["out/app"], testedBy: ["uses"])) {
            try write(["out/app": "1"], in: folder)
          }
          try steps.step("uses") {}
        }
        try #require(runGate([shipping], repository: folder, run: .all) { _ in } == 0)
        try git(["commit", "--quiet", "--amend", "--message", "reworded"], in: folder)
        var said: [Line] = []
        _ = gateRun(
          ["test", "--all"], on: [.current], repository: folder, inAContainer: false,
          say: { said.append($0) }, privateRepositories: { [] }
        ) { [shipping] }
        let why = text(said).filter { $0.hasSuffix(", so it runs again to build them from it") }
        try #require(why.count == 1, "\(said)")
        try #require(!"\(said)".contains("fixes no Swift"), "\(said)")
      }
    }
  }
}

/// A tree that passed with no shipped file kept is told how to run again, as a second run would run nothing.
@Test func aTreeThatPassedWithNothingKeptIsToldHowToRunAgain() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let plain = Part("p") { (steps) throws(PartStopped) in try steps.step("unit") {} }
    #expect(runGate([plain], repository: folder, run: .all) { _ in } == 0)
    let said = refusal { try giveShipped(into: "/nowhere", repository: folder) { _ in } }
    #expect(said.contains("has a pass recorded here"), "\(said)")
    #expect(said.hasSuffix(", then run one-gate test --all"), "\(said)")
  }
}

/// What is kept and cannot be deleted is said with the command that deletes it, which a shell reads as that one folder in a
/// clone whose path has a space, and not as the folder named by the words before the space: one a killed gate left half
/// made, and an older tree's.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func theCommandToDeleteWhatWasKeptNamesThatFolderAlone() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let files = FileManager.default
    let beside = "\(folder)/../my"
    try write(["file": "another's"], in: beside)
    let clone = "\(folder)/../my work"
    try git(["clone", "--quiet", folder, clone], in: folder)
    let ended = Process()
    ended.executableURL = URL(fileURLWithPath: "/bin/sh")
    ended.arguments = ["-c", "exit 0"]
    try ended.run()
    ended.waitUntilExit()
    let system = GateSystem.current.rawValue
    let shipped = "\(clone)/.git/gate-shipped"
    let halfMade = "0000-\(system).making-\(ended.processIdentifier)"
    // with no manifest they are of one worktree, and as old as each other: whichever is the fourth cannot be deleted
    let trees = ["t1", "t2", "t3", "t4"].map { "\($0)-\(system)" }
    let locked = ([halfMade] + trees).map { "\(shipped)/\($0)/locked" }
    for each in locked {
      try write(["file": "x"], in: each)
      try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: each)
    }
    func unlock() {
      for each in locked {
        try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: each)
      }
    }
    defer { unlock() }
    try write(["out/app": "x"], in: clone)
    let file = ShippedFile(path: "out/app", sha256: try sha256(of: "\(clone)/out/app"))
    var said: [Line] = []
    try keepShipped(
      [ShippedFiles(step: "build", files: [file])], of: Repository(holding: clone), tree: "t5",
      entry: "e"
    ) { said.append($0) }
    unlock()
    let commands = text(said).compactMap { line in
      line.range(of: ": delete it, ").map { String(line[$0.upperBound...]) }
    }
    #expect(commands.count == 2, "\(said)")
    for command in commands { _ = try answer(["/bin/sh", "-c", command], in: folder) }
    let left = try files.contentsOfDirectory(atPath: shipped)
    #expect(!left.contains(halfMade), "\(commands)")
    #expect(trees.filter(left.contains).count == 3, "\(commands)")
    #expect(files.fileExists(atPath: "\(beside)/file"), "\(commands)")
  }
}

/// The newest three trees' are kept on this system, by when they were kept, an older one deleted and said with the way
/// to keep it again; another system's are left.
@Test func theNewestThreeTreesShippedFilesOfThisSystemAreKept() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    try write(["out/app": "x"], in: folder)
    let file = ShippedFile(path: "out/app", sha256: try sha256(of: "\(folder)/out/app"))
    let system = GateSystem.current.rawValue
    let other = GateSystem.allCases.first { $0 != .current }?.rawValue ?? ""
    let shipped = "\(folder)/.git/gate-shipped"
    let records = "\(try gitFolder(of: folder))/gate-records"
    try FileManager.default.createDirectory(
      atPath: "\(shipped)/t0-\(other)", withIntermediateDirectories: true)
    var said: [Line] = []
    // kept in the order their names sort the other way, each a second apart
    for (second, tree) in ["t4", "t3", "t2", "t1"].enumerated() {
      try keepShipped(
        [ShippedFiles(step: "build", files: [file])], of: repository, tree: tree, entry: "e"
      ) { said.append($0) }
      try FileManager.default.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: 1_000_000 + Double(second))],
        ofItemAtPath: "\(shipped)/\(tree)-\(system)/manifest")
    }
    let left = try FileManager.default.contentsOfDirectory(atPath: shipped)
    #expect(left.sorted() == ["t0-\(other)", "t1-\(system)", "t2-\(system)", "t3-\(system)"])
    let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
    #expect(
      text(said).contains {
        $0.hasSuffix(
          "gate-shipped/t4-\(system), the shipped files of the tree t4, older than the newest 3 trees' that "
            + "\(root) kept: to deploy that tree, delete "
            + "\(records)/t4 and run one-gate test --all on a commit of it"
        )
      }, "\(said)")
  }
}

@Test(arguments: [
  (Shipped([], testedBy: ["uses"]), "the test step build ships no file"),
  (
    Shipped(["/abs/app"], testedBy: ["uses"]),
    "the test step build ships /abs/app, which is no path"
  ),
  (Shipped(["../app"], testedBy: ["uses"]), "the test step build ships ../app, which is no path"),
  (Shipped(["app"], testedBy: ["build"]), "the test step build ships files tested by itself"),
])
func whatShipsIsAPathOfTheRepositoryTestedByAnotherStep(ships: Shipped, says: String) throws {
  var said: [Line] = []
  let part = Part("p") { (steps) throws(PartStopped) in
    try steps.step("build", ships: ships) {}
  }
  let ran = try runParts([part], running: .all(sinceLastPass: []), files: []) { said.append($0) }
  #expect(ran.ends == ["stopped at p/build"])
  #expect("\(said)".contains(says), "\(said)")
}

/// A manifest is read as it is written, a path with two spaces in it too, and a line of neither kind is refused.
@Test func aManifestIsReadAsItIsWritten() throws {
  let hash = String(repeating: "a", count: 64)
  let manifest = ShippedManifest(
    worktree: "/w/the checkout", builtFrom: String(repeating: "b", count: 40),
    entries: ["6.4.3: p q"],
    files: [ShippedFile(path: "out/two  spaces", sha256: hash)])
  #expect(try ShippedManifest(parsing: manifest.text, of: "/k/manifest") == manifest)
  let said = refusal {
    _ = try ShippedManifest(parsing: "entry e\nnot a file\n", of: "/k/manifest")
  }
  #expect(
    said
      == "/k/manifest has the line not a file, which is none of worktree <folder>, commit <commit>, entry <entry> "
      + "and <sha256>  <path>: delete /k and the record of its tree, then run one-gate test --all")
}

/// Which commit the files were built from, and whose they are, decides what is given and what is deleted: a manifest that
/// does not say either is refused as one with no entry is.
@Test(arguments: [["worktree"], ["commit"], ["entry"], ["file"], ["worktree", "commit"]])
func aManifestThatLacksALineIsRefused(_ lacking: [String]) throws {
  let hash = String(repeating: "a", count: 64)
  let lines = [
    ("worktree", "worktree /w"), ("commit", "commit none"), ("entry", "entry e"),
    ("file", "\(hash)  out/app"),
  ]
  let text = lines.filter { !lacking.contains($0.0) }.map { "\($0.1)\n" }.joined()
  #expect(
    refusal { _ = try ShippedManifest(parsing: text, of: "/k/manifest") }
      == "/k/manifest names no \(lacking.joined(separator: " and no ")): delete /k and the record of its tree, then run one-gate test --all"
  )
}

/// Whose files they are is not known, so those whose manifest cannot be read go together, the newest three of them kept.
@Test func theNewestThreeOfTheTreesWhoseManifestCannotBeReadAreKept() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let system = GateSystem.current.rawValue
    let shipped = "\(folder)/.git/gate-shipped"
    let hash = String(repeating: "a", count: 64)
    // in the order their names sort the other way, each a second apart
    for (second, tree) in ["t4", "t3", "t2", "t1"].enumerated() {
      let manifest = "\(shipped)/\(tree)-\(system)/manifest"
      try write([manifest: "entry e\n\(hash)  out/app\n"], in: "")
      try FileManager.default.setAttributes(
        [.modificationDate: Date(timeIntervalSince1970: 1_000_000 + Double(second))],
        ofItemAtPath: manifest)
    }
    var said: [Line] = []
    #expect(runGate([shipping(folder)], repository: folder, run: .all) { said.append($0) } == 0)
    let left = try FileManager.default.contentsOfDirectory(atPath: shipped)
    #expect(
      left.filter { $0.hasPrefix("t") && $0.count < 12 }.sorted()
        == ["t1", "t2", "t3"].map { "\($0)-\(system)" })
    #expect(
      text(said).contains {
        $0.contains(
          "gate-shipped/t4-\(system), the shipped files of the tree t4, older than the newest 3 trees' whose "
            + "manifests do not say who kept them: to deploy that tree, ")
      }, "\(said)")
  }
}

/// A manifest that is there and is not read now, here as it is a folder, says nothing against its tree: the tree stays,
/// though it is the oldest of more than are kept, and that is said.
@Test func aTreeWhoseManifestIsThereAndIsNotReadStays() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let system = GateSystem.current.rawValue
    let shipped = "\(folder)/.git/gate-shipped"
    for tree in ["t1", "t2", "t3"] {
      try write(["\(tree)-\(system)/manifest": "entry e\n"], in: shipped)
    }
    let manifest = "\(shipped)/t0-\(system)/manifest"
    try write(["file": ""], in: manifest)
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: manifest)
    var said: [Line] = []
    #expect(runGate([shipping(folder)], repository: folder, run: .all) { said.append($0) } == 0)
    #expect(FileManager.default.fileExists(atPath: "\(manifest)/file"), "\(said)")
    #expect(
      text(said).contains {
        $0.contains("gate-shipped/t0-\(system) stays, whatever its age, ")
          && $0.contains("Is a directory")
      }, "\(said)")
  }
}

/// SwiftPM's .build/release is a link to the folder of the target's triple, and git asks about no path past a link:
/// a product under it ships, as its folder is ignored.
@Test func aFileUnderALinkedFolderGitIgnoresShips() throws {
  try inRepository([".gitignore": "/.build/\n", "a": "1"]) { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/.build/x86_64/release", withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/.build/release", withDestinationPath: "x86_64/release")
    var said: [Line] = []
    #expect(
      runGate([shipping(folder, path: ".build/release/server")], repository: folder, run: .all) {
        said.append($0)
      } == 0, "\(said)")
    #expect(text(said).contains { $0.hasPrefix("gate: kept .build/release/server for the tree ") })
  }
}

/// A tree whose record holds the standard's pass alone had no run of all, so it is told to run one, and no record is
/// to be deleted.
@Test func aTreeThatMetTheStandardAloneIsToldThatNoFullRunPassed() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    let record = "\(try gitFolder(of: folder))/gate-records/\(tree)"
    try FileManager.default.createDirectory(
      atPath: (record as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try "\(standardEntry(on: try toolchain()))\n".write(
      toFile: record, atomically: true, encoding: .utf8)
    let said = refusal { try giveShipped(into: "/nowhere", repository: folder) { _ in } }
    #expect(
      said.hasPrefix("no run of one-gate test --all passed on this machine for the tree "),
      "\(said)"
    )
  }
}

/// A deploy reads the files given from the lines that name them whole, and is told what the run left to the other
/// system, which did not pass here.
@Test func gateShippedNamesEachFileGivenAndWhatTheRunLeftToTheOtherSystem() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    try inFolder { target in
      let other = try #require(GateSystem.allCases.first { $0 != .current })
      let app = Part("app", on: other) { _ in }
      #expect(runGate([shipping(folder), app], repository: folder, run: .all) { _ in } == 0)
      var said: [Line] = []
      let given = try giveShipped(into: target, repository: folder) { said.append($0) }
      #expect(given == ["\(target)/out/app"])
      #expect(said.first == .passed("\(target)/out/app"), "\(said)")
      #expect(
        text(said).last?.hasSuffix(
          "; the run left app to \(other.rawValue), which did not pass here: one-gate passed tells whether it passed "
            + "there") == true, "\(said)")
    }
  }
}

/// Each worktree keeps its own newest trees, so another's runs do not delete a stack's tree before its deploy; the
/// trees of a worktree that is gone are deleted.
@Test func eachWorktreeKeepsItsOwnNewestTrees() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let other = "\(folder)-other"
    try git(["worktree", "add", "--quiet", other], in: folder)
    let system = GateSystem.current.rawValue
    func keep(_ trees: [String], in checkout: String) throws {
      let repository = try Repository(holding: checkout)
      try write(["out/app": "x"], in: checkout)
      let file = ShippedFile(path: "out/app", sha256: try sha256(of: "\(checkout)/out/app"))
      for tree in trees {
        try keepShipped(
          [ShippedFiles(step: "build", files: [file])], of: repository, tree: tree, entry: "e"
        ) { _ in }
      }
    }
    try keep(["o1", "o2"], in: other)
    try keep(["m1", "m2", "m3", "m4"], in: folder)
    let shipped = "\(folder)/.git/gate-shipped"
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: shipped).sorted()
        == ["m2", "m3", "m4", "o1", "o2"].map { "\($0)-\(system)" })
    try git(["worktree", "remove", "--force", other], in: folder)
    try keep(["m5"], in: folder)
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: shipped).sorted()
        == ["m3", "m4", "m5"].map { "\($0)-\(system)" })
  }
}

/// The words a deploy relays where the run passed and shipped nothing.
@Test func aPassThatShippedNothingGivesADeployNothing() throws {
  try inRepository(["a": "1"]) { folder in
    #expect(runGate([Part("unit") { _ in }], repository: folder, run: .all) { _ in } == 0)
    let said = refusal { try giveShipped(into: "\(folder)/../deploy", repository: folder) { _ in } }
    #expect(said.contains("no shipped file is kept for it"), "\(said)")
  }
}

/// Two worktrees of a clone keep the files of one tree at once. The first's file is a pipe, so its copy stops between
/// what it read of the place and its move there, and the second begins then. It waits for the first and adds to what that
/// one kept: else the later move would replace the other's files, though the pass of their run is recorded.
@Test func twoWorktreesThatKeepOneTreeAtOnceKeepBothRunsFiles() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let other = "\(folder)-other"
    try git(["worktree", "add", "--quiet", other], in: folder)
    try write(["out/first": "first"], in: folder)
    let first = ShippedFile(path: "out/first", sha256: try sha256(of: "\(folder)/out/first"))
    let pipe = "\(folder)/out/first"
    try FileManager.default.removeItem(atPath: pipe)
    try run(["mkfifo", pipe], output: .ofThisProcess, errors: .ofThisProcess)
    try write(["out/second": "second"], in: other)
    let second = ShippedFile(path: "out/second", sha256: try sha256(of: "\(other)/out/second"))
    let lines = Mutex<[String: [String]]>([:])
    func keep(_ file: ShippedFile, in checkout: String, as entry: String) {
      Thread.detachNewThread {
        var end = "ended"
        do {
          try keepShipped(
            [ShippedFiles(step: "build", files: [file])], of: Repository(holding: checkout),
            tree: "t", entry: entry
          ) { line in lines.withLock { $0[entry, default: []] += text([line]) } }
        } catch { end = "failed: \(error)" }
        lines.withLock { $0[entry, default: []].append(end) }
      }
    }
    func saidBy(_ entry: String) -> [String] { lines.withLock { $0[entry] ?? [] } }
    func hasEnded(_ entry: String) -> Bool {
      saidBy(entry).contains { $0 == "ended" || $0.hasPrefix("failed: ") }
    }

    keep(first, in: folder, as: "first")
    // opened for writing only once the first run's copy has opened it to read
    var writing: Int32 = -1
    try wait {
      writing = unsafe open(pipe, O_WRONLY | O_NONBLOCK | O_CLOEXEC)
      return writing >= 0
    }
    // two runs of one process name the folder they fill the same, where two processes never do: the first's is moved
    // aside while the second begins, once the first's copy has made its file in it
    let shipped = "\(folder)/.git/gate-shipped"
    var making = ""
    try wait {
      making =
        try FileManager.default.contentsOfDirectory(atPath: shipped)
        .first { $0.contains(".making-") } ?? ""
      return FileManager.default.fileExists(atPath: "\(shipped)/\(making)/files/out/first")
    }
    let aside = "\(folder)/../aside"
    try FileManager.default.moveItem(atPath: "\(shipped)/\(making)", toPath: aside)
    keep(second, in: other, as: "second")
    try wait { hasEnded("second") || saidBy("second").contains { $0.contains("waiting for ") } }
    try FileManager.default.moveItem(atPath: aside, toPath: "\(shipped)/\(making)")
    try FileHandle(fileDescriptor: writing, closeOnDealloc: true).write(
      contentsOf: Data("first".utf8))
    try wait { hasEnded("first") && hasEnded("second") }

    #expect(
      saidBy("second").contains { $0.contains("waiting for the shipped files kept in ") },
      "\(saidBy("second"))")
    #expect(saidBy("first").last == "ended", "\(saidBy("first"))")
    #expect(saidBy("second").last == "ended", "\(saidBy("second"))")
    let place = "\(shipped)/t-\(GateSystem.current.rawValue)"
    let manifest = try ShippedManifest(
      parsing: try String(contentsOfFile: "\(place)/manifest", encoding: .utf8), of: "manifest")
    #expect(manifest.entries == ["first", "second"], "\(saidBy("second"))")
    #expect(manifest.files.map(\.path) == ["out/first", "out/second"])
    #expect(said(in: "\(place)/files/out/first") == "first")
    #expect(said(in: "\(place)/files/out/second") == "second")
  }
}

/// What a deletion looked at is what it deletes. The other worktree is gone, so both of its trees are to be deleted, and
/// as the first is said to be, this one keeps the second anew. That keep waits for the turn of the deletions: else the
/// tree it kept, whose run's pass is recorded, would be deleted by what was looked at before it came.
@Test func aTreeKeptAnewWhileOlderTreesAreDeletedStays() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let other = "\(folder)-other"
    try git(["worktree", "add", "--quiet", other], in: folder)
    try write(["out/app": "x"], in: folder)
    try write(["out/app": "x"], in: other)
    let file = ShippedFile(path: "out/app", sha256: try sha256(of: "\(folder)/out/app"))
    let shipped = [ShippedFiles(step: "build", files: [file])]
    for tree in ["o1", "o2"] {
      try keepShipped(shipped, of: Repository(holding: other), tree: tree, entry: "e") { _ in }
    }
    try git(["worktree", "remove", "--force", other], in: folder)

    let lines = Mutex<[String]>([])
    func saidAnew() -> [String] { lines.withLock { $0 } }
    func hasEnded() -> Bool { saidAnew().contains { $0 == "ended" || $0.hasPrefix("failed: ") } }
    var isBegun = false
    try keepShipped(shipped, of: Repository(holding: folder), tree: "m", entry: "e") { line in
      guard !isBegun, text([line]).contains(where: { $0.contains("gate-shipped/o1-") }) else {
        return
      }
      isBegun = true
      Thread.detachNewThread {
        var end = "ended"
        do {
          try keepShipped(shipped, of: Repository(holding: folder), tree: "o2", entry: "anew") {
            line in lines.withLock { $0 += text([line]) }
          }
        } catch { end = "failed: \(error)" }
        lines.withLock { $0.append(end) }
      }
      #expect(throws: Never.self) {
        try wait { hasEnded() || saidAnew().contains { $0.contains("waiting for ") } }
      }
    }
    try wait { hasEnded() }

    #expect(saidAnew().last == "ended", "\(saidAnew())")
    let place = "\(folder)/.git/gate-shipped/o2-\(GateSystem.current.rawValue)"
    #expect(said(in: "\(place)/manifest").contains("entry anew"), "\(saidAnew())")
    #expect(said(in: "\(place)/files/out/app") == "x", "\(saidAnew())")
  }
}

/// A run that keeps a tree's files anew removes the place and moves its own there, in its turn. A deploy that comes
/// between the two, here while the test holds that turn and has the place moved aside, waits for it: else it would say
/// that nothing is kept for a tree whose files are.
@Test func aDeployWaitsForTheRunThatIsKeepingTheTreesFiles() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    try inFolder { target in
      #expect(runGate([shipping(folder)], repository: folder, run: .all) { _ in } == 0)
      let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
      let place = "\(folder)/.git/gate-shipped/\(tree)-\(GateSystem.current.rawValue)"
      let held = try takeTheLock("\(try gitFolder(of: folder))/one-gate-shipped.lock")
      let aside = "\(folder)/../aside"
      try FileManager.default.moveItem(atPath: place, toPath: aside)

      let lines = Mutex<[String]>([])
      func saidByIt() -> [String] { lines.withLock { $0 } }
      func hasEnded() -> Bool { saidByIt().contains { $0 == "ended" || $0.hasPrefix("failed: ") } }
      Thread.detachNewThread {
        var end = "ended"
        do {
          try giveShipped(into: target, repository: folder) { line in
            lines.withLock { $0 += text([line]) }
          }
        } catch { end = "failed: \(error)" }
        lines.withLock { $0.append(end) }
      }
      try wait { hasEnded() || saidByIt().contains { $0.contains("waiting for ") } }
      try FileManager.default.moveItem(atPath: aside, toPath: place)
      close(held)
      try wait { hasEnded() }

      #expect(
        saidByIt().contains { $0.contains("waiting for the shipped files kept in ") },
        "\(saidByIt())")
      #expect(saidByIt().last == "ended", "\(saidByIt())")
      #expect(said(in: "\(target)/out/app") == "app 1")
    }
  }
}

/// The same turn is waited for by a run of another worktree that is on another commit of the tree: else it would find
/// nothing kept between the two, take the recorded pass, and not build what ships from its own commit.
@Test func aRunOfAnotherCommitWaitsForTheRunThatIsKeepingTheTreesFiles() throws {
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    #expect(runGate([shipping(folder)], repository: folder, run: .all) { _ in } == 0)
    let other = "\(folder)-other"
    try git(["worktree", "add", "--quiet", "--detach", other], in: folder)
    try git(["commit", "--quiet", "--amend", "--message", "reworded"], in: other)
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    let place = "\(folder)/.git/gate-shipped/\(tree)-\(GateSystem.current.rawValue)"
    let held = try takeTheLock("\(try gitFolder(of: folder))/one-gate-shipped.lock")
    let aside = "\(folder)/../aside"
    try FileManager.default.moveItem(atPath: place, toPath: aside)

    let lines = Mutex<[String]>([])
    func saidByIt() -> [String] { lines.withLock { $0 } }
    func hasEnded() -> Bool { saidByIt().contains { $0.hasPrefix("ended ") } }
    let parts = [shipping(other, text: "app 2")]
    Thread.detachNewThread {
      let end = runGate(parts, repository: other, run: .all) { line in
        lines.withLock { $0 += text([line]) }
      }
      lines.withLock { $0.append("ended \(end)") }
    }
    try wait { hasEnded() || saidByIt().contains { $0.contains("waiting for ") } }
    try FileManager.default.moveItem(atPath: aside, toPath: place)
    close(held)
    try wait { hasEnded() }

    #expect(
      saidByIt().contains { $0.contains("waiting for the shipped files kept in ") },
      "\(saidByIt())")
    #expect(
      saidByIt().contains { $0.hasSuffix(", so it runs again to build them from it") },
      "\(saidByIt())")
    #expect(saidByIt().last == "ended 0", "\(saidByIt())")
    #expect(said(in: "\(place)/files/out/app") == "app 2")
  }
}

/// A clone that keeps no shipped files has nothing to take turns for, so its runs leave no file of a turn in git's folder:
/// neither the one that passes nor the one that finds that pass recorded.
@Test func aRunInACloneThatKeepsNoShippedFilesTakesNoTurn() throws {
  try inRepository(["a": "1"]) { folder in
    for isTheFirst in [true, false] {
      var said: [Line] = []
      #expect(
        runGate([Part("unit") { _ in }], repository: folder, run: .all) { said.append($0) } == 0)
      #expect(text(said).contains { $0.contains("already passed") } != isTheFirst, "\(said)")
      let left = try FileManager.default.contentsOfDirectory(atPath: "\(folder)/.git")
      #expect(left.filter { $0.contains("shipped") } == [], "\(said)")
    }
  }
}
