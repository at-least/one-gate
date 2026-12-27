import Foundation

/// A run of some of the gate, for work under way: `one-gate test <part>...` of the parts named,
/// `one-gate test --step <part>/<step> [--filter <text>]` of one step, of a `swift-test` or an `xcodebuild-test` the tests
/// alone whose names hold the text, and `one-gate test --check <part>/<check>` of one check, none of those before it. Each
/// runs whatever passed, on this machine and in no container, and no pass is recorded. The packages of the locks are
/// installed before it, as before a plain run's steps.
struct RunByHand {
  static let step = "--step"
  static let check = "--check"
  static let here = "--here"
  static let ofParts = "<part>..."
  static let ofAStep = "\(step) <part>/<step> [\(filterOfARunByHand) <text>]"
  static let ofACheck = "\(check) <part>/<check>"

  let described: Description
  private let whole: Description
  let what: String
  private let words: [String]
  /// The entries left out that test the program the step or the check runs.
  private var testers: [String] = []
  /// Of a run of one check: its name, and the checks of its part that stand before it and run on this system.
  private var checkAlone: (name: String, after: [String])?
  /// The other parts that run on this system, whose checks may build what a step here takes.
  private var partsLeftOut: [String] {
    whole.parts.filter { part in
      (part.onlyOn ?? .current) == .current && !described.parts.contains { $0.name == part.name }
    }.map(\.name)
  }
  /// What the run leaves out that may build what it takes; none where it has every part of this system.
  private var saidOfWhatIsLeftOut: [String] {
    var said: [String] = []
    if let (name, after) = checkAlone, !after.isEmpty {
      let (checks, stand) = after.count == 1 ? ("the check", "stands") : ("the checks", "stand")
      said.append(
        "not run: \(checks) \(after.joined(separator: ", ")), which \(stand) before \(name) and may build what it takes"
      )
    }
    if !partsLeftOut.isEmpty {
      let (parts, its) = partsLeftOut.count == 1 ? ("the part", "its") : ("the parts", "their")
      said.append(
        "not run: \(parts) \(partsLeftOut.joined(separator: ", ")), with \(its) checks")
    }
    return said
  }

  /// Nil where the words ask for the gate's own run.
  init?(asked words: [String], of description: Description) throws(Refused) {
    guard words.first == "test" else { return nil }
    let rest = Array(words.dropFirst())
    guard
      rest.contains(where: { !$0.hasPrefix("--") || Self.flags.contains($0) })
    else { return nil }
    self.words = words
    let systems = "\(GateSystem.current.described)"
    guard description.systems.contains(.current) else {
      throw Refused(
        "\(descriptionFile) has no \(systems) among its \"\(DescriptionKey.systems.rawValue)\", so nothing of it runs here"
      )
    }
    var described = description
    whole = description
    guard rest.contains(where: { $0.hasPrefix("--") }) else {
      for name in rest {
        guard let part = description.parts.first(where: { $0.name == name }) else {
          throw Refused(
            "\(descriptionFile) has no part \(name): name one of "
              + description.parts.map(\.name).joined(separator: ", "))
        }
        if let only = part.onlyOn, only != .current {
          throw Refused("the part \(name) runs on \(only.described) alone, and this is \(systems)")
        }
      }
      described.parts = description.parts.filter { rest.contains($0.name) }
      (self.described, what) = (described, rest.joined(separator: " "))
      return
    }
    guard rest.count == 2 || rest.count == 4, [Self.step, Self.check].contains(rest[0]),
      rest.count == 2 || rest[2] == filterOfARunByHand, !rest[rest.count - 1].isEmpty
    else {
      throw Refused(
        "one-gate test takes the parts to run, or \(Self.step) <part>/<step> and after it \(filterOfARunByHand) <text>, or "
          + "\(Self.ofACheck), or --all and its own, and was given \(rest.joined(separator: " "))")
    }
    let (name, filter) = (rest[1], rest.count == 4 ? rest[3] : nil)
    let named = try Self.named(name, by: rest[0], filter: filter, in: description)
    var part = named.part
    func refuseOnAnotherSystem(_ kind: String, _ only: GateSystem?) throws(Refused) {
      if let only = only ?? part.onlyOn, only != .current {
        throw Refused("the \(kind) \(name) runs on \(only.described) alone, and this is \(systems)")
      }
    }
    var asked: DescribedEntry
    switch named.entry {
    case .step(let step):
      try refuseOnAnotherSystem("step", step.onlyOn)
      asked = step
    case .check(let check):
      try refuseOnAnotherSystem("check", check.onlyOn)
      let before = part.checks.prefix { $0.name != check.name }
      checkAlone = (name, before.filter(\.isHere).map(\.name))
      testers = check.testedBy
      (part.checks, part.steps) = ([check], [])
      described.parts = [part]
      (self.described, what) = (described, name)
      return
    case .testList(let list):
      try refuseOnAnotherSystem("check", list.onlyOn)
      checkAlone = (name, list.after)
      (part.checks, part.steps, part.testListsAlone) = ([], [], [list.tests])
      described.parts = [part]
      (self.described, what) = (described, name)
      return
    }
    if let filter {
      switch asked.kind {
      case .swiftTest(var tests):
        tests.filter = filter
        asked.kind = .swiftTest(tests)
      case .xcodebuildTest(var tests):
        tests.filter = filter
        asked.kind = .xcodebuildTest(tests)
      default:
        throw Refused(
          "\(filterOfARunByHand) picks among the tests of a \"\(DescriptionKey.swiftTest.rawValue)\" or an "
            + "\"\(DescriptionKey.xcodebuildTest.rawValue)\", and \(name) is none: leave it out")
      }
    }
    var needed: Set<String> = []
    func need(_ step: DescribedEntry) {
      for name in step.needs where needed.insert(name).inserted {
        part.steps.first { $0.name == name }.map(need)
      }
    }
    need(asked)
    testers = asked.testedBy.filter { name in
      !needed.contains(name) && part.steps.contains { $0.name == name }
    }
    // its ships' files are kept by a run of all alone, and their suites do not run here
    asked.ships = nil
    part.steps =
      part.steps.filter { needed.contains($0.name) }.map { step in
        var step = step
        step.ships = nil
        return step
      } + [asked]
    described.parts = [part]
    (self.described, what) = (described, rest.dropFirst().joined(separator: " "))
  }

  private static let flags = [step, check, filterOfARunByHand]

  private enum Named {
    case step(DescribedEntry)
    case check(DescribedEntry)
    /// The one OneGate runs before the first `swift-test` of a package.
    case testList(TestListOfAPart)
  }

  /// What `name` names, given after `flag`. One of the other kind is refused with the command to type, and one of neither
  /// with the names there are.
  private static func named(
    _ name: String, by flag: String, filter: String?, in description: Description
  ) throws(Refused) -> (part: DescribedPart, entry: Named) {
    let wanted = flag == check ? "check" : "step"
    // which rule of the standard refuses a line is asked by the same word
    let ofTheStandard =
      flag == check
      ? "; a rule of the standard is no check of a part: \(whatLooksAtTheStandard)" : ""
    let names = name.split(separator: "/", maxSplits: 1).map(String.init)
    guard let part = description.parts.first(where: { $0.name == names.first }) else {
      throw Refused(
        "\(descriptionFile) has no \(wanted) \(name): write it as <part>/<\(wanted)>, of one of the parts "
          + description.parts.map(\.name).joined(separator: ", ") + ofTheStandard)
    }
    let entry = names.count == 2 ? names[1] : ""
    let itsCheck: Named? =
      part.checks.first { $0.name == entry }.map { .check($0) }
      ?? part.testLists.first { $0.name == entry }.map { .testList($0) }
    if let itsCheck {
      let noFilter =
        filter == nil
        ? "" : ", with no \(filterOfARunByHand), which picks among the tests of a step alone"
      if flag != check || filter != nil {
        throw Refused(
          "\(name) is a check\(flag == check ? "" : " and no step"): run "
            + typedInAShell(["one-gate", "test", check, name]) + noFilter)
      }
      return (part, itsCheck)
    }
    if let itsStep = part.steps.first(where: { $0.name == entry }) {
      if flag != step {
        throw Refused(
          "\(name) is a step and no check: run "
            + typedInAShell(
              ["one-gate", "test", step, name] + (filter.map { [filterOfARunByHand, $0] } ?? [])))
      }
      return (part, .step(itsStep))
    }
    func listed(_ kind: String, _ names: [String]) -> String {
      names.isEmpty
        ? "no \(kind)"
        : "the \(kind)\(names.count == 1 ? "" : "s") "
          + names.map { "\(part.name)/\($0)" }.joined(separator: ", ")
    }
    throw Refused(
      "\(descriptionFile) has no \(wanted) \(name): the part \(part.name) has "
        + listed("check", part.checks.map(\.name) + part.testLists.map(\.name)) + ", and "
        + listed("step", part.steps.map(\.name)) + ofTheStandard)
  }

  /// `first` is called before all else, and is where the run holds its checkout.
  func run(
    in root: String, lock: String?, say: @escaping (Line) -> Void = say,
    first: () throws -> Void = {}
  ) -> Int32 {
    say(
      .passed(
        "gate: \(what) alone, on this machine and in no container: \(checkAlone == nil ? "each step" : "it") runs whatever passed, no pass is recorded, and "
          + "the standard is not looked at: \(whatLooksAtTheStandard)"))
    let began = ContinuousClock.now
    do {
      try first()
      try during("the wait for memory") { try waitForMemory(say: say) }
      if let lock { try holdTheGateLock(named: lock, givingWay: false, say: say) }
      guard try descriptionOfTheGate(in: root, asked: words) == whole else {
        throw Refused(
          "\(descriptionFile) was changed while this run waited for its turn: run it again, one-gate "
            + words.joined(separator: " "))
      }
      // which the plain run installs as it looks at the standard, and this run does not look
      try during("the install of the packages") {
        try installPackagesOfTheLocks(repository: root, frozen: Set(whole.frozen.keys))
      }
      try linkReadsTheWorktreeLacks(repository: root, say: say)
      for said in saidOfWhatIsLeftOut {
        say(
          .passed(
            "gate: \(said), so what \(checkAlone == nil ? "a step here takes from one of them" : "the check takes from there") "
              + "is what an earlier run left"))
      }
      if !testers.isEmpty {
        say(
          .passed(
            "gate: not run, though it tests the program this \(checkAlone == nil ? "step" : "check") runs: \(testers.joined(separator: ", "))"
          ))
      }
      let files = try Repository(holding: root).files()
      let ran = try runParts(
        described.gateParts(of: whole), running: .byHand, files: files, root: root, say: say)
      if ran.ends.isEmpty {
        // the standard and what is left out once more, as the last line alone may be read
        say(
          .passed(
            "gate: \(what) passed, by hand, in \(seconds(since: began))s: no pass is recorded, and the standard was not "
              + "looked at: \(whatLooksAtTheStandard)"
              + saidOfWhatIsLeftOut.map { "; \($0)" }.joined()))
        return 0
      }
      say(.failed("gate: \(ran.ends.joined(separator: "; "))"))
      return 1
    } catch {
      if let status = interruptedStatus { return status }
      say(.failed("gate: \(saidOfAnEnd(by: error))"))
      return 1
    }
  }
}

let whatLooksAtTheStandard = "one-gate standard looks at it"

/// `one-gate passed --here`: 0 where this machine recorded a pass of every part for the files as they are.
func refuseUnlessPassedHere(
  _ parts: [String], in root: String, say: (Line) -> Void = say
) throws -> Int32 {
  guard let pass = try recordedPass(of: parts, repository: root) else {
    throw Refused(
      "this machine recorded no pass of every step for the files as they are (\(ofAWholeRunHere(try toolchain()))): "
        + "one-gate test --all runs them")
  }
  let left = pass.leftToTheOtherSystem
  let open = try whatLeavesTheSwiftOpenHere(repository: root)
  say(
    .passed(
      "gate: this machine recorded a pass of every step for the files as they are (\(pass.on))"
        + (left.isEmpty
          ? "" : ", but for what it left to the other system: \(left.joined(separator: " "))")
        + (open.map {
          "; \($0) fixes no Swift, so the image may have another by now: one-gate test --all builds it "
            + "to ask its Swift, and runs every step where no pass of that one is recorded"
        } ?? "")))
  return 0
}
