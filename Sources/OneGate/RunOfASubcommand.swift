import Foundation

/// What `one-gate` takes in a subcommand's place, for each one's usage and for its own version.
let helpWords = ["help", "--help"]
let versionFlag = "--version"

/// Whether the words are a subcommand and `--help` alone: after a subcommand's own first word it may be another
/// program's, as Gradle's in `one-gate gradle android --help`.
package func asksForItsUsage(_ words: [String]) -> Bool { words.dropFirst() == ["--help"] }

/// `work`'s status, which runs the subcommand `words` name, with a temporary folder of the run's own (`inAFolderOfTheRun`)
/// but for `version`, which starts no program.
package func inAFolderOfItsOwn(_ words: [String], _ work: () -> Int32) -> Int32 {
  guard !asksForItsUsage(words),
    subcommands.contains(where: { $0.name == words.first && $0.name != "version" })
  else { return work() }
  return saidWhenSignalled {
    do {
      // a gate alone tells of the folders of others, as the errors of another subcommand may be a program's to read too
      return try inAFolderOfTheRun(
        say: words.first == "test" ? { say(.failed($0)) } : nil, work)
    } catch {
      if let status = interruptedStatus { return status }
      say(.failed("one-gate: \(saidOfAnEnd(by: error))"))
      if asksForOneReview(words) {
        return EndOfOneReview.noReviewerStarted.told(of: "one review", say: { say($0) })
      }
      return statusWhereNothingRan(words)
    }
  }
}

/// The program `one-gate`: `words` are its subcommand and that one's own. One that goes by a description is run for the
/// checkout that holds `folder`, whose root becomes this process's folder; the environment is to have `swift` on its
/// PATH then. `home` is the user's home folder, HOME where it is set, which `review` reads its machine's file in.
package func oneGate(_ words: [String], in folder: String, home: String) -> Int32 {
  // what is asked of a program first: --version is the subcommand version
  let words = words == [versionFlag] ? ["version"] : words
  guard let name = words.first else {
    say(.failed("one-gate: its subcommands are \(usage())"))
    return 1
  }
  if helpWords.contains(name) {
    // one-gate help test, as one-gate test --help
    let one = words.dropFirst().first
    let isKnown = one == nil || subcommands.contains { $0.name == one }
    guard isKnown, words.count <= 2 else {
      say(
        .failed(
          "one-gate: one-gate \(name) takes no \(isKnown ? words[2] : words[1]): it takes one subcommand, or none for all "
            + "of them: \(usage())"))
      return 1
    }
    return sayUsages(of: one)
  }
  if name == versionFlag {
    say(
      .failed(
        "one-gate: one-gate \(name) takes no \(words[1]): one-gate \(name) alone says the version"))
    return 1
  }
  guard subcommands.contains(where: { $0.name == name }) else {
    say(.failed("one-gate: OneGate \(oneGateVersion) has no subcommand \(name): \(usage())"))
    return 1
  }
  let rest = Array(words.dropFirst())
  if asksForItsUsage(words) { return sayUsages(of: name) }
  switch name {
  case "test" where asksForAnUnattendedRun(words):
    do {
      return runUnattended(rest, in: folder, home: home, program: try ownProgram(), say: say)
    } catch {
      say(.failed("one-gate: \(saidOfAnEnd(by: error))"))
      return couldNotRun
    }
  case "due":
    return saidWhenSignalled { ending { try sayWhatIsDue(rest, from: folder, say: say) } }
  case "private-names": return privateNamesMain(rest, in: folder, say: say)
  case "review" where asksForOneReview(words):
    return saidWhenSignalled {
      reviewOne(Array(rest.dropFirst()), in: folder, home: home, say: { say($0) })
    }
  case "review" where asksForABranchsReview(words):
    return saidWhenSignalled {
      reviewABranch(Array(rest.dropFirst()), in: folder, home: home, say: { say($0) })
    }
  case "review":
    return saidWhenSignalled {
      ending {
        try review(rest, in: folder, home: home, say: say)
        return 0
      }
    }
  case "trailers":
    return saidWhenSignalled {
      ending {
        try refuseCommitsWithoutTheirTrailers(rest, in: folder, say: say)
        return 0
      }
    }
  case "version", "running":
    guard rest.isEmpty else {
      say(.failed("one-gate: one-gate \(name) takes no \(rest[0]): \(usage(of: name))"))
      return 1
    }
    return saidWhenSignalled {
      ending {
        let lines = name == "version" ? [oneGateVersion] : try gatesRunning()
        for line in lines { say(.passed(line)) }
        return 0
      }
    }
  case "standard" where rest.first == eachClone || rest.starts(with: [andWhatIsComing, eachClone]):
    return saidWhenSignalled {
      ending {
        let isComing = rest.first == andWhatIsComing
        return try holdEachCloneToTheStandard(
          Array(rest.dropFirst(isComing ? 2 : 1)), from: folder, program: try ownProgram(),
          coming: isComing ? OwnRules.of(.coming) : nil, say: say)
      }
    }
  default: return oneGateOfTheCheckout(words, in: folder)
  }
}

/// Each way one subcommand is called, or every one of them, a line each, and where to read what they do.
private func sayUsages(of name: String?) -> Int32 {
  for line in usages(of: name) { say(.passed(line)) }
  say(
    .passed(
      "what \(name == nil ? "each" : "it") does: https://github.com/at-least/one-gate#the-subcommands"
    ))
  return 0
}

/// The status `work` answers; an error it throws is said, unless a signal ended it, and ends with 1.
private func ending(_ work: () throws -> Int32) -> Int32 {
  do {
    return try work()
  } catch {
    if let status = interruptedStatus { return status }
    say(.failed("one-gate: \(saidOfAnEnd(by: error))"))
    return 1
  }
}

private func oneGateOfTheCheckout(_ words: [String], in folder: String) -> Int32 {
  // whether the move left anything, once it is made
  var leftByTheMove: Bool?
  // as they were before one-gate format wrote anything, by the move or by the layout
  var pins: PinsBeforeALayout?
  // a move that was stopped lays out nothing
  var hasBegunTheLayout = false
  let status = ending {
    let root = try Repository(holding: folder).root
    guard FileManager.default.changeCurrentDirectoryPath(root) else {
      throw Refused("cannot enter \(root), the checkout's root")
    }
    let moves =
      words == ["format"]
      && hasNotMoved { FileManager.default.fileExists(atPath: "\(root)/\($0)") }
    if moves {
      let status = saidWhenSignalled {
        ending {
          pins = try PinsBeforeALayout(
            in: root, frozen: Set(try frozenByTheFormerDescription(in: root).keys))
          leftByTheMove = try clearingWhatAKilledRunLeft(in: root, say: say) {
            try moveFromTheFormerProgram(repository: root, say: say)
          }
          return 0
        }
      }
      if status != 0 { return status }
    }
    let began = ContinuousClock.now
    let described = try looking(at: .description) {
      try descriptionOfTheGate(in: root, asked: words)
    }
    if words == ["format"] {
      if pins == nil {
        pins = try PinsBeforeALayout(in: root, frozen: Set(described.frozen.keys))
      }
      hasBegunTheLayout = true
    }
    if words.first == "test" {
      say(.passed("gate: one-gate \(oneGateVersion) runs what \(root)/\(descriptionFile) says"))
    }
    if words.first == lookBeforeTest {
      say(
        .passed(
          "gate: one-gate \(oneGateVersion) looks at what one-gate test looks at first, by what \(root)/\(descriptionFile) "
            + "says (\(seconds(since: began))s)"))
    }
    if let byHand = try RunByHand(asked: words, of: described) {
      return saidWhenSignalled {
        byHand.run(
          in: root, lock: described.lock,
          first: { try holdTheCheckout(root, givingWay: false, say: say) })
      }
    }
    if words == ["passed", RunByHand.here] {
      return saidWhenSignalled {
        ending { try refuseUnlessPassedHere(described.parts.map(\.name), in: root) }
      }
    }
    // of a one-gate test alone, whose words are in order by the time either lock is asked for
    func givesWay() throws -> Bool { try Run.asked(by: Array(words.dropFirst())).givesWay }
    return gateRun(
      words, on: described.systems, frozen: described.frozen,
      simulatorKeepers: described.simulatorKeepers, repository: root,
      beforeATest: { try holdTheCheckout(root, givingWay: try givesWay(), say: say) }
    ) {
      // the looks alone share the machine with whatever runs
      if words.first == lookBeforeTest { return described.gateParts() }
      // before the first part, as each shares the machine with another run of it
      if let lock = described.lock {
        try holdTheGateLock(named: lock, givingWay: try givesWay(), say: say)
      }
      // the pass is recorded for the files as they stand after the waits for the checkout, for memory and for that lock
      let now = try looking(at: .description) { try descriptionOfTheGate(in: root, asked: words) }
      guard now == described else {
        throw Refused(
          "\(descriptionFile) was changed while this run waited for its turn: run it again, one-gate "
            + words.joined(separator: " "))
      }
      return described.gateParts()
    }
  }
  var arePinsStale = false
  let ofThePins =
    interruptingSignal != nil
    ? 0
    : ending {
      // whether the layout came to its end or not, as a manifest may be written by then
      if let pins { arePinsStale = try pins.sayWhichAreStaleNow(say: say) }
      return 0
    }
  if let leftByTheMove {
    say(
      whatIsNextAfterTheMove(
        isFormatPassed: status == 0, leftAnything: leftByTheMove, arePinsStale: arePinsStale))
  } else if hasBegunTheLayout, interruptingSignal == nil {
    say(
      .passed(
        "gate: one-gate format asks the formatters and the linters of the layout alone, and the rest of the standard was "
          + "not looked at: \(whatLooksAtTheStandard)"))
  }
  return status == 0 ? ofThePins : status
}

/// What the description says under a key, as a refusal names it.
func said(_ key: DescriptionKey) -> String { "\"\(key.rawValue)\" of \(descriptionFile)" }

/// What `one-gate.json` at `root` says; `words` are those this program was given.
func descriptionOfTheGate(in root: String, asked words: [String]) throws -> Description {
  try refuseTheFormerDescription(in: root, asked: words) {
    FileManager.default.fileExists(atPath: "\(root)/\($0)")
  }
  let text: Data
  do throws(NotRead) { text = try bytes(ofFile: "\(root)/\(descriptionFile)") } catch {
    // one that is there is not to be written anew for its rights or its volume
    guard error.isGone else { throw error }
    throw Refused(
      "\(root) holds no \(descriptionFile), which says what its gate runs: write it at the root, as\n"
        + exampleOfADescription)
  }
  return try description(reading: text, files: try Repository(holding: root).files())
}

/// What a repository with no description is told to write: a test holds that it is read, and laid out.
let exampleOfADescription = """
  {
    "systems": ["linux"],
    "parts": [
      {
        "part": "server",
        "checks": [
          {
            "check": "build",
            "run": ["swift", "build", "--build-tests"],
            "in": "server",
            "fix": "mend what the compiler says above"
          }
        ],
        "steps": [
          {
            "step": "unit",
            "run": ["swift", "test", "--skip-build"],
            "in": "server",
            "reads": ["server"],
            "fix": "mend the test, or what it tests"
          }
        ]
      }
    ]
  }

  """
