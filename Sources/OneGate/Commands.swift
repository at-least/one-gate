import Foundation

/// A subcommand of `one-gate`: its name, the words it takes as its usage says them, and where it is run.
package struct Subcommand: Sendable {
  package enum Place: Sendable {
    /// The checkout whose `one-gate.json` it goes by.
    case checkout
    /// Any folder, as it goes by no description.
    case anywhere
  }

  package let name: String
  let usages: [String]
  package let place: Place

  init(_ name: String, _ usages: String..., at place: Place = .checkout) {
    self.init(name, usages: usages, at: place)
  }

  init(_ name: String, usages: [String], at place: Place) {
    self.name = name
    self.usages = usages.isEmpty ? [""] : usages
    self.place = place
  }
}

/// How a point is raised for another repository, with what no program can tell of its text.
let usageOfRaise =
  "raise <library> \"<title>\" [--new-repository <address>] [--after <id>|--same-as <id>|--again <id>] < <a file of the lines "
  + PartOfARaisedText.allCases.map { "\($0.rawValue):" }.joined(separator: " ")
  + ", with nothing of a customer and no fact of an account in it>"

/// Every subcommand, in the order the usage lists them. A name that is not here is refused with them all.
package let subcommands: [Subcommand] = [
  Subcommand(
    "test", "[--all [--give-way] [--note]]", "--all --note \(Run.unattended)", RunByHand.ofParts,
    RunByHand.ofAStep, RunByHand.ofACheck),
  Subcommand("due", wordsOfEachClone, at: .anywhere),
  Subcommand("format"),
  Subcommand("gradle", "<folder> <Gradle's words>"),
  Subcommand(lookBeforeTest, "[--all]"),
  Subcommand("passed", "[<commit>|\(RunByHand.here)]"),
  Subcommand(
    "private-names", "--commit <commit>…", "--commit --stdin",
    "--text <file> [--replaced-by <words>]", at: .anywhere),
  // its name does not tell that it takes as long as the whole gate
  Subcommand(
    "reads", "[--give-way] [--note] (runs every check and step of the gate, under strace)"),
  Subcommand("running", at: .anywhere),
  Subcommand(
    "review",
    usages: [
      "findings [\(listsNotReviewed)|\(listsNotTakenUp)] [--newest <n>]", "findings \(listsRaised)",
      usageOfRaise, "close <id> [<id>…] mended <commit>",
      "close <id> [<id>…] no-fault \"<why>\"", "close <id> [<id>…] not-taken-up \"<why>\"",
      "plan <commit> [\(byAReviewer) <name>]", "range [\(byAReviewer) <name>] \(usageOfTheSystem)",
      "send <folder>",
      usageOfABranchsReview, "baseline \(byAReviewer) <name> [<commit>]",
      "waiting \(wordsOfEachClone)",
    ] + usagesOfOneReview, at: .anywhere),
  Subcommand("shipped", "<folder>"),
  Subcommand("simulator", simulatorWords),
  Subcommand(
    "standard", "", wordsOfEachClone, andWhatIsComing, "\(andWhatIsComing) \(wordsOfEachClone)"),
  Subcommand("systems"),
  Subcommand("times"),
  Subcommand("trailers", "<commit>…", at: .anywhere),
  Subcommand("version", at: .anywhere),
]

/// Each way one subcommand is called, or every one of them.
package func usages(of name: String? = nil) -> [String] {
  subcommands.filter { name == nil || $0.name == name }.flatMap { command in
    command.usages.map {
      $0.isEmpty ? "one-gate \(command.name)" : "one-gate \(command.name) \($0)"
    }
  }
}

package func usage(of name: String? = nil) -> String { usages(of: name).joined(separator: ", ") }

/// Runs a subcommand that goes by the checkout's description, of which the rest are the parts. `beforeATest` is called for
/// a `test` whose words are in order, before all else it does, and is where it holds its checkout; `parts` makes the parts
/// once the run may begin, so what holds the machine for it (a lock) goes there too. `repository` is the root
/// by its whole path, so that an error names a file by its own.
func gateRun(
  _ arguments: [String], on systems: [GateSystem], frozen: [String: String] = [:],
  simulatorKeepers: [String] = [], repository: String,
  inAContainer: Bool = isInTheContainer, say: @escaping (Line) -> Void = say,
  privateRepositories: @escaping () throws -> [PrivateRepository] = privateRepositoriesGitHubGives,
  beforeATest: @escaping () throws -> Void = {},
  parts: @escaping () throws -> [Part]
) -> Int32 {
  saidWhenSignalled(say: say) {
    gateAnswer(
      arguments, on: systems, frozen: frozen, simulatorKeepers: simulatorKeepers,
      repository: repository, inAContainer: inAContainer,
      privateRepositories: askedOnce(privateRepositories), beforeATest: beforeATest, parts: parts,
      say: say)
  }
}

private func gateAnswer(
  _ arguments: [String], on systems: [GateSystem], frozen: [String: String],
  simulatorKeepers: [String], repository: String, inAContainer: Bool,
  privateRepositories: @escaping () throws -> [PrivateRepository],
  beforeATest: @escaping () throws -> Void, parts: @escaping () throws -> [Part],
  say: @escaping (Line) -> Void
) -> Int32 {
  do {
    let name = arguments.first ?? ""
    let usage = usage(of: name)
    let rest = Array(arguments.dropFirst())
    // a program's own words come after --, and Gradle's after the folder
    let ownWords =
      name == "simulator"
      ? Array(rest.prefix { $0 != "--" }) : name == "gradle" ? Array(rest.prefix(1)) : rest
    if ownWords.contains("") {
      throw Refused("one-gate \(name) takes no empty word: \(usage)")
    }
    if name == "test" {
      let systemsSaid = systems.map(\.described).joined(separator: " and ")
      guard systems.contains(.current) else {
        throw Refused(
          "the gate runs on \(systemsSaid) alone, as \(said(.systems)) says, and this is "
            + "\(GateSystem.current.rawValue): run one-gate test there")
      }
      let asked = try Run.asked(by: rest)
      if asked.notes { try refuseANoteWhereTraced() }
      let secondTry = try SecondTry.ofThisRun(asked)
      try beforeATest()
      try during("the wait for memory") { try waitForMemory(say: say) }
      let parts = try parts()
      let looks = LooksWithNoTool(
        repository: repository, systems: systems, parts: parts,
        areOfAWholeRun: asked.run == .all || secondTry != nil,
        privateRepositories: privateRepositories, say: say)
      if case .traced = asked.run {
        try looks.make(.description)
        say(
          .passed(
            "gate: the standard is not checked, as this run is for the steps' reads alone"
          ))
        try linkReadsTheWorktreeLacks(repository: repository, say: say)
        return runGate(parts, repository: repository, run: asked.run, say: say)
      }
      // before the standard, which would have the workflow mended first, and before a container is begun
      if inAContainer {
        try looks.make(.description)
        say(
          .passed(
            "gate: keys, secrets in plaintext, whether the repository is to have GitHub's workflow, the plans' "
              + "reviews and the commits' trailers were looked at by the gate that started this container"
          ))
      } else {
        try looks.makeAll()
      }
      func filesLookedAt(on toolchain: String, asOf look: LookAtTheFiles? = nil) throws {
        try looking(at: .standard) {
          try during("the check of the standard") {
            _ = try refuseWhatIsNotTheStandardOnce(
              repository: repository, systems: systems, frozen: frozen,
              simulatorKeepers: simulatorKeepers, on: toolchain, asOf: look, say: say)
          }
        }
        try linkReadsTheWorktreeLacks(repository: repository, say: say)
      }
      // a second try is made as the first was, though it is of some steps alone
      let beginsAContainer =
        GateSystem.current == .linux && !inAContainer && (asked.run == .all || secondTry != nil)
      // a run of all says it of the tree its pass is recorded for
      guard asked.run == .all || beginsAContainer else {
        // the look at the files comes after what may take seconds, as a file that changed in them would be held to nothing
        // where the files had met the standard before
        let on = try during("the check of the standard") { try toolchain() }
        let began = try FilesAsARunBegan(in: repository)
        do { try filesLookedAt(on: on, asOf: began.look) } catch {
          began.sayWhichChanged(say)
          throw error
        }
        return runGate(
          parts, repository: repository, run: asked.run, secondTry: secondTry, since: began,
          say: say)
      }
      let holding = try Repository(holding: repository)
      // asked before the run, as a git that gives no answer once it has passed is to fail it no more
      let timesFile = try RunTimes.file(in: holding)
      let status: Int32
      let on: String
      let times: RunTimes?
      if beginsAContainer {
        let names = parts.map(\.name)
        if let earlier = try passedInAnEarlierRun(
          names, in: holding, secondTry: secondTry, say: say)
        {
          (status, on, times) = (0, earlier, nil)
        } else {
          // the container's gate holds them too, but only once the image is built, which takes minutes, and once the packages
          // read with a key are fetched by these files: a file SwiftPM cannot read fails that fetch, whose refusal asks for
          // the user's key
          try looking(at: .standard) {
            try during("the look at the Package.resolved files") {
              try refusePinsOfNoManifest(
                repository: repository, frozen: Set(frozen.keys), say: say)
            }
          }
          (status, on, times) = try runInAContainer(
            repository: holding, names: names, secondTry: secondTry, say: say)
        }
      } else {
        let timer = RunTimer()
        let tracer = try tracerOfThisGate()
        let commit = try holding.commitOfTheFiles()
        // before the steps, as it is a question to a program whose failure would else be taken for theirs
        on = try toolchain()
        status = try RunTimer.$current.withValue(timer) {
          try filesLookedAt(on: on)
          if let checks = secondTry?.checks, !checks.isEmpty {
            try during("the deletion of what failed to build") {
              try deleteWhatFailedToBuild(
                checks, of: try descriptionOfTheGate(in: repository, asked: arguments).parts,
                in: repository, say: say)
            }
          }
          return runGate(
            parts, repository: repository, run: asked.run, secondTry: secondTry, say: say)
        }
        // of no commit when a file changed meanwhile, as the pass then is of none
        let held: Result<String?, any Error> =
          interruptingSignal != nil ? .success(nil) : Result { try holding.commitOfTheFiles() }
        switch held {
        case .success(let held):
          if let tracer, interruptingSignal == nil {
            times = nil
            say(
              .passed(
                "gate: how long each step took is kept nowhere, as this process is traced by \(tracer), under which a step "
                  + "takes longer than it does"))
          } else {
            times =
              interruptingSignal != nil
              ? nil
              : timer.times(commit: commit == held ? commit : nil, on: on, passed: status == 0)
          }
        case .failure(let error):
          try refuseIfInterrupted()
          times = nil
          say(
            .failed(
              "gate: how long each step took is kept nowhere, which changes nothing of how the run ended: \(error)"
            ))
        }
      }
      if let interruptedStatus { return interruptedStatus }
      if let times { try afterTheParts(endedWith: status) { try times.keep(in: timesFile) } }
      guard asked.notes else {
        // a run in a container is told of by the gate that started it
        if status == 0, !inAContainer {
          try afterTheParts(endedWith: status) {
            try sayWhereThePassHasNoNote(parts.map(\.name), on: on, in: holding, say: say)
          }
        }
        return status
      }
      if let times {
        try afterTheParts(endedWith: status) { try noteTimes(times, in: holding, say: say) }
      }
      return status == 0 ? try noted(parts, on: on, for: systems, in: holding, say: say) : status
    }
    if name == lookBeforeTest {
      // whatever system this is, as the run they are made before may go to a machine of another
      try lookBeforeATest(rest, usage: usage, say: say) { areOfAWholeRun in
        LooksWithNoTool(
          repository: repository, systems: systems, parts: try parts(),
          areOfAWholeRun: areOfAWholeRun, privateRepositories: privateRepositories, say: say)
      }
      return 0
    }
    if name == "passed" {
      guard rest.count <= 1 else {
        throw Refused("one-gate passed takes one commit, HEAD when none is given: \(usage)")
      }
      try refuseUnlessPassed(
        rest.first ?? "HEAD", on: systems, in: try Repository(holding: repository), say: say)
      return 0
    }
    if name == "reads" {
      guard systems.contains(.linux) else {
        throw Refused(
          "one-gate reads runs the steps under strace on Linux, and \(said(.systems)) names \(systems.map(\.described).joined(separator: " and ")) alone"
        )
      }
      if let word = rest.first(where: { !["--give-way", "--note"].contains($0) }) {
        throw Refused("one-gate reads takes no \(word): \(usage)")
      }
      let look = {
        try refuseReadsThatMissAFile(
          words: rest.filter { $0 != "--note" }, program: try ownProgram(), repository: repository,
          frozen: Set(frozen.keys), say: say)
      }
      return rest.contains("--note")
        ? try notingTheLook(in: try Repository(holding: repository), say: say, look) : try look()
    }
    if name == "shipped" {
      guard rest.count == 1, let target = rest.first else {
        throw Refused("one-gate shipped takes the folder to copy the shipped files into: \(usage)")
      }
      guard target.hasPrefix("/") else {
        throw Refused(
          "one-gate shipped takes the folder as an absolute path, as the gate runs from the repository's root: "
            + "one-gate shipped \"$PWD/\(target)\"")
      }
      try giveShipped(into: target, repository: repository, say: say)
      return 0
    }
    if name == "times" {
      if let word = rest.first { throw Refused("one-gate times takes no \(word): \(usage)") }
      try sayTimes(on: systems, in: try Repository(holding: repository), say: say)
      return 0
    }
    if name == "systems" {
      if let word = rest.first { throw Refused("one-gate systems takes no \(word): \(usage)") }
      say(.passed(systems.map(\.rawValue).joined(separator: " ")))
      return 0
    }
    if name == "standard" {
      let isHeldToWhatIsComing = rest.first == andWhatIsComing
      if let word = rest.dropFirst(isHeldToWhatIsComing ? 1 : 0).first {
        throw Refused("one-gate standard takes no \(word): \(usage)")
      }
      let on = try during("the check of the standard") { try toolchain() }
      var left: String?
      // said once the files that changed are, as it is the last line
      defer { if let left { say(.passed("gate: \(left)")) } }
      let began = try FilesAsARunBegan(in: repository)
      // before the words of a refusal too, which the caller says
      var last: LookAtTheFiles?
      defer { began.sayWhichChanged(asOf: last, say) }
      let packages = PackagesDescribed()
      var refusal: Refused?
      do {
        last = try during("the check of the standard") {
          try refuseWhatIsNotTheStandardOnce(
            repository: repository, systems: systems, frozen: frozen,
            simulatorKeepers: simulatorKeepers, on: on, asOf: began.look, describedBy: packages,
            say: say)
        }
      } catch let refused as Refused where isHeldToWhatIsComing {
        // one look shows all there is to mend, but after a signal, which says nothing of the files
        try refuseIfInterrupted()
        refusal = refused
      }
      if isHeldToWhatIsComing {
        // the files are read once more, so what is said of them is of a later look
        last = nil
        left = try during("the look for what the rules that are coming find") {
          try placesLeft(
            by: OwnRules.of(.coming), afterTheStandard: refusal, repository: repository,
            systems: systems, frozen: Set(frozen.keys), describedBy: packages)
        }
      }
      return 0
    }
    if name == "format" {
      if let word = rest.first { throw Refused("one-gate format takes no \(word): \(usage)") }
      let changed = try clearingWhatAKilledRunLeft(in: repository, say: say) {
        try rewriteToTheStandard(repository: repository, frozen: Set(frozen.keys), say: say)
      }
      say(
        .passed(
          changed.isEmpty
            ? "gate: the layout changed no file, as every one was laid out as the standard has it already"
            : whatChanged(changed)))
      return 0
    }
    if name == "gradle" {
      return try gradleByHand(rest, repository: repository, usage: usage)
    }
    if name == "simulator" {
      // to the errors, as the program's output is the command's
      return try runOnASimulator(rest, usage: usage) { line in
        switch line {
        case .passed(let text), .failed(let text): say(.failed(text))
        }
      }
    }
    fatalError(
      "oneGate(_:in:home:) refuses a word that is no subcommand, and runs \(name) itself")
  } catch {
    if let status = interruptedStatus { return status }
    say(.failed("gate: \(saidOfAnEnd(by: error))"))
    if arguments.first == "test", let flag = arguments.first(where: { $0.hasPrefix(Run.stepsTo) }) {
      TracedEnd.write(refusal: error, beside: String(flag.dropFirst(Run.stepsTo.count)), say: say)
    }
    if error is NotBegun { return couldNotRun }
    return error is NotJudged ? notJudged : 1
  }
}

/// The exit status of a run that passed, once its pass is told of on origin.
private func noted(
  _ parts: [Part], on toolchain: String, for systems: [GateSystem], in repository: Repository,
  say: (Line) -> Void
) throws -> Int32 {
  do {
    try notePass(
      of: parts.map(\.name), on: toolchain, for: systems, in: repository, say: say)
    tellOfTheRecord("the commit's pass, noted on origin")
    return 0
  } catch let error as NotNoted {
    say(.failed("gate: \(error)"))
    return doneWithNoNote
  }
}

/// The standard is met by the whole tree, so its pass is recorded for the tree, and a run on a tree that met it checks
/// nothing again. `look` is the one at the files that the caller has just taken, if any, with nothing between that takes
/// time: a file that changes after it is not seen where the files had met the standard, which is why swift is asked for its
/// version (`toolchain`) before it. It answers the look it ended with, nil where it took none then.
private func refuseWhatIsNotTheStandardOnce(
  repository folder: String, systems: [GateSystem], frozen: [String: String],
  simulatorKeepers: [String], on toolchain: String, asOf look: LookAtTheFiles?,
  describedBy packages: PackagesDescribed = PackagesDescribed(), say: @escaping (Line) -> Void
) throws -> LookAtTheFiles? {
  let began = ContinuousClock.now
  let repository = try Repository(holding: folder)
  let entry = standardEntry(on: toolchain)
  let (tree, untrusted) = try look ?? repository.writeTree()
  if untrusted == nil, try recordHolds(try repository.recordFile(of: tree), entry: entry) {
    say(.passed("gate: the files met the standard as they are, so it was not checked again"))
    try installPackagesOfTheLocks(repository: folder, frozen: Set(frozen.keys))
    return nil
  }
  try refuseWhatIsNotTheStandard(
    repository: folder, systems: systems, frozen: frozen, simulatorKeepers: simulatorKeepers,
    describedBy: packages, say: say)
  #if !os(macOS)
    if !(try xcodeSpecs(repository: folder, frozen: Set(frozen.keys))).isEmpty {
      say(
        .passed(
          "gate: the Xcode projects' settings are left to a one-gate test on macOS, where Xcode is")
      )
    }
  #endif
  say(.passed("gate: the files meet the standard (\(seconds(since: began))s)"))
  RunTimer.current?.step("\(ofTheGateItself)standard", since: began, passed: true)
  if untrusted != nil { return nil }
  do {
    let last = try repository.writeTree()
    if last.untrustedBecause != nil || last.id != tree { return last }
    try add(entry, toRecord: try repository.recordFile(of: tree))
    tellOfTheRecord("the standard", isOfTheGateItself: true)
    return last
  } catch {
    try refuseIfInterrupted()
    say(
      .passed(
        "gate: that the files meet the standard is not recorded, so it is checked again: \(error)"))
    return nil
  }
}

/// `one-gate gradle android testDebugUnitTest`: a Gradle task run by hand as `gradle-test` and `gradle-detekt` run it, OneGate's init
/// script first, so it holds what one-gate test holds; there is no other way to give a hand run that script. The words
/// after the folder are Gradle's. Its output is the command's, and it ends with Gradle's status, or 128 and the
/// number of the signal that ended it.
private func gradleByHand(_ words: [String], repository: String, usage: String) throws -> Int32 {
  let wanted =
    "one-gate gradle takes the folder of a Gradle project, one that holds gradlew, and the words for it"
  guard let folder = words.first else { throw Refused("\(wanted), and was given none: \(usage)") }
  // a folder from the root, as the root's words name it, or a whole path
  let project = folder.hasPrefix("/") ? folder : "\(repository)/\(folder)"
  guard FileManager.default.isExecutableFile(atPath: "\(project)/gradlew") else {
    throw Refused("\(wanted), and \(folder) holds no gradlew that runs: \(usage)")
  }
  let started = gradle(Array(words.dropFirst()))
  let end = try during("the program \(named(started)) in \(folder)") {
    try Running(
      started, in: project, output: .ofThisProcess, errors: .ofThisProcess
    ).wait()
  }
  switch end {
  case .exited(let status): return status
  case .signaled(let signal): return 128 + signal
  case .stoppedByThisProcess(let stop):
    throw Refused(
      "\(named(started)) ended with \(stop.whatHappened): one-gate gradle gives a program no "
        + "longer, so run fewer tasks at once")
  }
}
