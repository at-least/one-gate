import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

@Test func theRunIsAllWhenAskedForAndAnotherWordIsRefused() throws {
  #expect(try Run.asked(by: []) == Asked(run: .changed))
  #expect(try Run.asked(by: ["--all"]) == Asked(run: .all))
  #expect(try Run.asked(by: ["--all", "--give-way"]).givesWay)
  #expect(try Run.asked(by: ["--note", "--all"]).notes)
  // a run of the changed steps is an agent's, who waits for it
  #expect(throws: Refused.self) { try Run.asked(by: ["--give-way"]) }
  #expect(
    try Run.asked(by: ["--all", "--note", "--unattended"]) == Asked(run: .all, notes: true))
  for words in [["--all"], ["--note"], ["--all", "--note", "--give-way"]] {
    let refused = #expect(throws: Refused.self) { try Run.asked(by: words + ["--unattended"]) }
    #expect(refused?.description.hasSuffix(": one-gate test --all --note --unattended") == true)
  }
  let refused = #expect(throws: Refused.self) { try Run.asked(by: ["--al"]) }
  #expect(
    refused?.description
      == "one-gate test takes no --al: --all runs every step (one-gate test --all), and with none the steps that read a "
      + "change run (one-gate test): \(usage(of: "test"))")
}

private final class Said {
  var lines: [Line] = []
}

private func gate(
  _ arguments: [String], on systems: [GateSystem] = [.linux, .macOS], _ said: Said,
  parts: @escaping () throws -> [Part] = { [] }
) -> Int32 {
  gateRun(
    arguments, on: systems, repository: FileManager.default.currentDirectoryPath,
    say: { said.lines.append($0) }, parts: parts)
}

/// Each subcommand stands in the usage once at least, with the words it takes, and a word it does not take is refused
/// with its own usage alone.
@Test func aWordASubcommandDoesNotTakeIsRefusedWithItsUsage() {
  for command in subcommands {
    #expect(usage().contains("one-gate \(command.name)"), "\(command.name)")
    #expect(usage(of: command.name).hasPrefix("one-gate \(command.name)"))
  }
  #expect(Set(subcommands.map(\.name)).count == subcommands.count)
  let shipped = "one-gate shipped <folder>"
  for (words, refusal) in [
    (["format", "x"], "one-gate format takes no x: one-gate format"),
    (["times", "x"], "one-gate times takes no x: one-gate times"),
    (["systems", "x"], "one-gate systems takes no x: one-gate systems"),
    (["reads", "x"], "one-gate reads takes no x: \(usage(of: "reads"))"),
    (["shipped", ""], "one-gate shipped takes no empty word: \(shipped)"),
    (["shipped"], "one-gate shipped takes the folder to copy the shipped files into: \(shipped)"),
    (
      // the gate runs from the repository's root, so a folder of the caller's is written whole
      ["shipped", "out"],
      "one-gate shipped takes the folder as an absolute path, as the gate runs from the repository's root: "
        + "one-gate shipped \"$PWD/out\""
    ),
  ] {
    let said = Said()
    #expect(gate(words, said) == 1)
    #expect(said.lines == [.failed("gate: \(refusal)")])
  }
}

private let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux

@Test func aTestOnASystemTheGateDoesNotNameIsRefused() {
  for (systems, part, says) in [
    (
      [other], Part("p") { _ in },
      "the gate runs on \(other.described) alone, as "
    ),
    // else a commit would pass with the part run nowhere
    ([.current], Part("p", on: other) { _ in }, "the part p is left to \(other.rawValue), where"),
  ] as [([GateSystem], Part, String)] {
    let said = Said()
    #expect(gate(["test"], on: systems, said) { [part] } == 1)
    #expect(said.lines.last.map { "\($0)".contains(says) } == true, "\(said.lines)")
  }
}

/// What a run looks at before its parts, in each way it is asked for.
@Test func oneGateTestLooksAtTheStandardTheCommitsAndThePlansBeforeItsParts() throws {
  try inRepository(["src": "1\n", ".gitignore": ".build/\n"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in try steps.step("a", reads: ["src"]) {} }
    func gate(
      _ words: [String], on systems: [GateSystem] = [.linux, .macOS], inAContainer: Bool = true
    ) -> (status: Int32, lines: [Line]) {
      var lines: [Line] = []
      let status = gateRun(
        words, on: systems, repository: folder, inAContainer: inAContainer,
        say: { lines.append($0) }
      ) { [part] }
      return (status, lines)
    }
    for words in [["test"], ["test", "--all"], ["test", "--all"]] {
      let (status, lines) = gate(words)
      #expect(status == 0, "\(words): \(lines)")
    }
    let again = gate(["test", "--all"]).lines
    #expect(again.last.map { "\($0)".contains("so nothing ran") } == true)
    // before the parts, which a line that is only there would not say
    #expect(
      withoutTheWaitForMemory(again).dropFirst().first
        == .passed("gate: the files met the standard as they are, so it was not checked again"),
      "\(again)")

    // noted on origin, which one-gate passed asks
    let origin = "\(folder)/../origin"
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    // the commit stands on origin: a first push would publish it, and its message has no trailers
    try git(["push", "--quiet", "origin", "main"], in: folder)
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: folder)
    }
    #expect(gate(["passed"], on: [.current]).status == 1)
    let noted = gate(["test", "--all", "--note"], on: [.current])
    #expect(noted.status == 0, "\(noted.lines)")
    #expect(gate(["passed"], on: [.current]).status == 0)
    #expect(gate(["passed", "HEAD"]).status == 1)
    #expect(gate(["systems"]).lines == [.passed("Linux macOS")])
    try FileManager.default.removeItem(atPath: origin)
    #expect(gate(["test", "--all", "--note"], on: [.current]).status == doneWithNoNote)

    // a commit a push would publish is refused a message whose trailers git does not read
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["notes.md": "a\n"], in: folder)
    try commit("Notes\n\nA body run into them.\nGate: none\nUntested: none", in: folder)
    // whatever the record holds of the tree, and before a container is begun, so the gate that starts one looks
    let untrailed = gate(["test"], inAContainer: false)
    #expect(untrailed.status == 1)
    #expect(gate(["test"]).status == 0, "a run in a container reads no message")
    #expect(
      untrailed.lines.contains {
        guard case .failed(let said) = $0 else { return false }
        return said.contains("Notes: git reads no Gate: and Untested: trailer in its message")
      }, "\(untrailed.lines)")
    try git(["reset", "--quiet", "--hard", "HEAD~1"], in: folder)

    // work beside a plan not reviewed is refused outside a container, and looked for by the gate that starts one
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    try commit("Plan\n\nGate: none\nUntested: none", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["src.txt": "a\n"], in: folder)
    let held = gate(["test"], inAContainer: false)
    #expect(held.status == 1)
    #expect(
      held.lines.contains {
        guard case .failed(let said) = $0 else { return false }
        return said.contains("plans/20261218-a.md, added by commit ")
      }, "\(held.lines)")
    #expect(
      gate(["test"]).lines.contains(
        .passed(
          "gate: keys, secrets in plaintext, whether the repository is to have GitHub's workflow, the plans' reviews and "
            + "the commits' trailers were looked at by the gate that started this container"))
    )
    try FileManager.default.removeItem(atPath: "\(folder)/src.txt")
    try git(["rm", "--quiet", "plans/20261218-a.md"], in: folder)
    try commit("Done\n\nGate: none\nUntested: none", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["update-ref", "-d", "refs/remotes/origin/main"], in: folder)
    try FileManager.default.removeItem(atPath: origin)
  }
}

/// The files held to the standard with the gate's own settings, and nothing else run: a mend's next look in seconds.
@Test func gateStandardHoldsTheFilesToTheStandardAloneWithTheGatesSettings() throws {
  try inRepository(["old.sh": "echo  'laid out otherwise'\n"]) { folder in
    let kept = try sha256(of: "\(folder)/old.sh")
    var partsMade = 0
    func gate(_ words: [String], frozen: [String: String]) -> (status: Int32, lines: [Line]) {
      var lines: [Line] = []
      let status = gateRun(
        words, on: [.linux, .macOS], frozen: frozen, repository: folder,
        say: { lines.append($0) }
      ) {
        partsMade += 1
        return []
      }
      return (status, lines)
    }
    let off = gate(["standard"], frozen: [:])
    #expect(off.status == 1)
    guard case .failed(let refusal)? = off.lines.last else {
      Issue.record("one-gate standard refused nothing: \(off.lines)")
      return
    }
    #expect(refusal.contains("old.sh"), "\(refusal)")
    // the file frozen, as one-gate.json gives it, the standard holds it to nothing else
    let met = gate(["standard"], frozen: ["old.sh": kept])
    #expect(met.status == 0, "\(met.lines)")
    // a check that took long, as on a busy machine, is said with its time before the pass
    let said = met.lines.filter { line in
      if case .passed(let text) = line { !text.hasPrefix("gate: the standard: ") } else { true }
    }
    guard said.count == 1, case .passed(let passed)? = said.first else {
      Issue.record("one-gate standard said other than its pass: \(met.lines)")
      return
    }
    #expect(passed.hasPrefix("gate: the files meet the standard ("), "\(passed)")
    #expect(partsMade == 0)
    let word = gate(["standard", "old.sh"], frozen: [:])
    #expect(word.status == 1)
    guard case .failed(let usage)? = word.lines.first else {
      Issue.record("one-gate standard took a word: \(word.lines)")
      return
    }
    #expect(
      usage.hasPrefix(
        "gate: one-gate standard takes no old.sh: one-gate standard, one-gate standard --each "),
      "\(usage)")
  }
}

/// An error of the system that no refusal was made for says where the run was and that no fix is known; a refusal's own
/// words stand alone, as they hold the fix.
@Test func anErrorNoRefusalWasMadeForIsSaidWithWhereTheRunWas() {
  let path = "/a/repository/src/kite.txt"
  let error = CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: path])
  let said = saidOfAnEnd(by: error, in: "the check of the standard")
  #expect(said.hasPrefix("in the check of the standard, the system gave an error"), "\(said)")
  #expect(said.contains("it knows no fix: "), "\(said)")
  #expect(said.contains(path), "\(said)")
  #expect(saidOfAnEnd(by: Refused("mend it"), in: "the check of the standard") == "mend it")
}

/// What a run says is of the files it began with, so it names those that changed meanwhile, before its last line, and
/// ends as it did: here a step passes or fails after it, or the standard passes or is refused, by a program of its own.
@Test(arguments: [true, false])
func aRunOfTheChangedStepsSaysWhichFilesChangedWhileItRan(passes: Bool) throws {
  try inRepository(["a/x": "1\n", "a/y": "1\n", "src/unit": "1\n"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("unit") {
        try write(["a/x": "2\n", "b new": "1\n"], in: folder)
        try FileManager.default.removeItem(atPath: "\(folder)/a/y")
        if !passes { throw Refused("broke") }
      }
    }
    func run(_ parts: [Part]) -> (status: Int32, said: [Line]) {
      var said: [Line] = []
      let status = gateRun(
        ["test"], on: [.current], repository: folder, inAContainer: true,
        say: { said.append($0) }
      ) { parts }
      return (status, said)
    }
    let ran = run([part])
    #expect(ran.status == (passes ? 0 : 1), "\(ran.said)")
    #expect(
      ran.said.dropLast().last
        == .passed(
          "gate: files changed while it ran, so what it says is of no one tree: changed a/x, deleted a/y, added b new"
        ),
      "\(ran.said)")
    let last = "\(try #require(ran.said.last))"
    #expect(last.contains(passes ? "gate: passed, " : "gate: failed at p/unit"), "\(last)")
    // no file changes in the next, and nothing is said of any
    let next = run([Part("p") { (steps) throws(PartStopped) in try steps.step("unit") {} }])
    #expect(next.status == 0, "\(next.said)")
    #expect(!"\(next.said)".contains("while it ran"), "\(next.said)")
  }
}

/// The file changes as the standard says that it is met.
@Test(arguments: ["test", "standard"])
func theStandardSaysWhichFilesChangedWhileItRan(command: String) throws {
  try inRepository(["a": "1\n", "Package.resolved": "{}\n"]) { folder in
    var said: [Line] = []
    let status = gateRun(
      [command], on: [.current], repository: folder, inAContainer: true,
      say: {
        said.append($0)
        if "\($0)".contains("gate: the files meet the standard") {
          try? FileManager.default.removeItem(atPath: "\(folder)/Package.resolved")
        }
      }
    ) { [] }
    #expect(status == 0, "\(said)")
    #expect(
      said.contains(
        .passed(
          "gate: files changed while it ran, so what it says is of no one tree: deleted Package.resolved"
        )), "\(said)")
  }
}

/// Where git cannot be trusted with the files, from the start or as a repository was put among them meanwhile, or does not
/// answer at the end, no two trees are compared, and that is said with git's reason: it is no failure of the run.
@Test func filesGitCannotTellOfAreSaidNotToBeCompared() throws {
  func said(of begins: (String) throws -> Void, _ changes: (String) throws -> Void) throws -> String
  {
    try inRepository(["b": "1\n"]) { folder in
      try begins(folder)
      let began = try FilesAsARunBegan(in: folder)
      try write(["b": "2\n", "c": "1\n"], in: folder)
      try changes(folder)
      var said: [Line] = []
      began.sayWhichChanged { said.append($0) }
      try #require(said.count == 1, "\(said)")
      return "\(said)"
    }
  }
  let notKnown = "gate: whether files changed while it ran is not known, as "
  let fromTheStart = try said(
    of: { try git(["update-index", "--assume-unchanged", "b"], in: $0) }, { _ in })
  #expect(fromTheStart.contains("\(notKnown)git is told to take b as unchanged "))
  #expect(!fromTheStart.contains("since it began"))
  let meanwhile = try said(
    of: { _ in },
    { folder in
      try git(["init", "--quiet", "inner"], in: folder)
      try git(["commit", "--quiet", "--allow-empty", "-m", "a"], in: "\(folder)/inner")
    })
  #expect(meanwhile.contains("\(notKnown)inner is a repository inside the files, "))
  #expect(meanwhile.contains(" since it began"))
  let noAnswer = try said(
    of: { _ in }, { try FileManager.default.removeItem(atPath: "\($0)/.git") })
  #expect(noAnswer.contains("\(notKnown)git gives no answer: "))
}
