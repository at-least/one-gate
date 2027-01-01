import Foundation

/// What a whole gate looks at before its first part begins, by the words a note of a gate refused there says it with:
/// OneGate's own, as the refusal's may name what the readers of a public repository are not to be told. The cases stand
/// in the order the looks are made in.
enum LookBeforeTheParts: String, CaseIterable, Codable {
  case description = "the description, one-gate.json"
  case workflow = "the look at GitHub's workflow"
  case keysAndPlaintext = "the look for keys and secrets in plaintext"
  case planReviews = "the look for the plans' reviews"
  case trailers = "the look at the commits' trailers"
  /// Whether the commit has the file, which no machine and no network has a part in.
  case containerFile = "the look for one-gate.Dockerfile"
  case standard = "the standard"
  /// Docker's answer, the build of the image and what the Dockerfile asks of the machine.
  case image = "the container's image"
  /// Of the Swift packages this machine reads with a key, for a container that has none.
  case packages = "the fetch of the packages read with a key"

  /// Whether a run stopped there is taken for stopped by the machine or the network, and so decides nothing of the commit
  /// (`isOfTheCommit`). They may stop the look at the standard too, which downloads its pinned tools and jars and has npm
  /// install a project's packages, as they may a step: a download that fails there at both tries is taken for the
  /// commit's failure all the same, as nothing tells it from a file of the commit's that is refused.
  var mayStopForTheMachine: Bool {
    switch self {
    case .image, .packages: true
    case .description, .workflow, .standard, .keysAndPlaintext, .planReviews, .trailers,
      .containerFile:
      false
    }
  }

  /// The look, for one that `one-gate look-before-test` makes too: it reads the checkout and its commits, and asks GitHub
  /// and origin at the most. Nil for one that needs a tool, an image or packages, which `one-gate test` makes alone.
  var madeWithNoTool: ((LooksWithNoTool) throws -> Void)? {
    switch self {
    case .description: { try $0.refuseAPartOfASystemNotNamed() }
    case .workflow: { try $0.refuseTheWorkflow() }
    case .keysAndPlaintext:
      { try refuseKeysAndPlaintext(repository: $0.repository, say: $0.say) }
    case .planReviews: { try refuseWorkOnPlansNotReviewed(repository: $0.repository, say: $0.say) }
    case .trailers:
      { try refuseMessagesWithoutTheirTrailers(repository: $0.repository, say: $0.say) }
    case .containerFile: { try $0.refuseNoContainerFile() }
    case .standard, .image, .packages: nil
    }
  }
}

/// The looks that need no tool, no image and no packages (`LookBeforeTheParts.madeWithNoTool`), as `one-gate test` makes
/// them before all others and `one-gate look-before-test` makes them alone. They ask with the machine's keys, which no
/// container is given, and no record of the tree holds what they find: so each is made on each run, by the gate that
/// starts a container and not by the one inside.
struct LooksWithNoTool {
  let repository: String
  let systems: [GateSystem]
  let parts: [Part]
  /// `one-gate test --all`, or a second try of one, though that is of some steps alone. It runs in a container on Linux
  /// and so needs `containerFile`, which is looked for on macOS too, as the commit's whole gate is to pass on each system.
  let areOfAWholeRun: Bool
  let privateRepositories: () throws -> [PrivateRepository]
  var say: (Line) -> Void

  /// Every one, in the order of the cases, up to the first that refuses.
  func makeAll() throws {
    for look in LookBeforeTheParts.allCases { try make(look) }
  }

  /// One of them, whose lines end with the seconds it took; nothing for a look that needs a tool.
  func make(_ look: LookBeforeTheParts) throws {
    guard let made = look.madeWithNoTool else { return }
    let began = ContinuousClock.now
    var its = self
    its.say = { line in
      switch line {
      case .passed(let text): say(.passed("\(text) (\(seconds(since: began))s)"))
      case .failed(let text): say(.failed("\(text) (\(seconds(since: began))s)"))
      }
    }
    try looking(at: look) { try during(look.rawValue) { try made(its) } }
  }

  fileprivate func refuseAPartOfASystemNotNamed() throws {
    guard let part = parts.first(where: { $0.system.map(systems.contains) == false }) else {
      return
    }
    throw Refused(
      "the part \(part.name) is left to \(part.system?.rawValue ?? ""), where the gate does not say that it runs: "
        + "add that system to \(said(.systems)), which names "
        + systems.map(\.described).joined(separator: " and "))
  }

  fileprivate func refuseTheWorkflow() throws {
    try refuseAWorkflowOfAPrivateRepository(
      repository: repository, say: say, privateRepositories: privateRepositories)
    try refuseAPublicRepositoryWithNoWorkflow(
      repository: repository, systems: systems, say: say, privateRepositories: privateRepositories)
  }

  fileprivate func refuseNoContainerFile() throws {
    guard areOfAWholeRun, systems.contains(.linux) else { return }
    guard FileManager.default.fileExists(atPath: "\(repository)/\(containerFile)") else {
      let python = try Repository(holding: repository).files().contains(where: isPython)
      throw Refused(missingContainerFile(swift: try toolchain(), python: python))
    }
    say(
      .passed(
        "gate: \(containerFile) is there, from which a whole run on Linux makes its container"))
  }
}

/// The subcommand that makes the looks of `LooksWithNoTool` alone.
let lookBeforeTest = "look-before-test"

/// `one-gate look-before-test`, whose words `rest` are: it holds no lock, runs nothing and records nothing. `looks` makes
/// them for a whole run or for one of the changed steps.
func lookBeforeATest(
  _ rest: [String], usage: String, say: (Line) -> Void,
  looks: (_ areOfAWholeRun: Bool) throws -> LooksWithNoTool
) throws {
  if let word = rest.first(where: { $0 != "--all" }) {
    throw Refused("one-gate \(lookBeforeTest) takes no \(word): \(usage)")
  }
  let began = ContinuousClock.now
  try looks(!rest.isEmpty).makeAll()
  let test = (["one-gate test"] + rest.prefix(1)).joined(separator: " ")
  say(
    .passed(
      "gate: the looks that \(test) makes first passed, and nothing else was looked at: this is no pass, as the standard "
        + "and the steps are left to \(test) (\(seconds(since: began))s)"))
}
