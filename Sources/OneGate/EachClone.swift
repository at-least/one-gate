import Foundation

let eachClone = "--each"
private let cloneElsewhere = "--repository"
let wordsOfEachClone =
  "\(eachClone) <folder of clones> [\(cloneElsewhere) <folder of one elsewhere>]…"

/// A worktree's .git is a file, and its clone is looked at itself.
func isClone(_ path: String) -> Bool { isFolder("\(path)/.git") }

/// A clone with no checkout, whose folder is git's own (`git clone --bare`, `--mirror`).
func isBareClone(_ path: String) -> Bool {
  FileManager.default.fileExists(atPath: "\(path)/HEAD") && isFolder("\(path)/objects")
    && isFolder("\(path)/refs")
}

/// Has `one-gate standard` look for what the rules that are coming find too.
let andWhatIsComing = "--coming"

/// The paths of the clones that `words`, what stands after `--each`, name: those of the folder given first, in the order
/// of their names, then each given by itself. A folder there whose name begins with a dot is none: the .git of one that
/// is itself a repository would be read as a bare clone. A path is read from `folder`; `command` is what is refused, and
/// `isClone` says which folder is a clone it can look at.
func clones(
  named words: [String], from folder: String, command: String = "one-gate standard",
  where isClone: (String) -> Bool = isClone
) throws -> [String] {
  func path(_ word: String) -> String {
    URL(fileURLWithPath: word, relativeTo: URL(fileURLWithPath: folder, isDirectory: true)).path
  }
  let usage = "\(command) \(wordsOfEachClone)"
  var left = words[...]
  guard let first = left.popFirst(), !first.isEmpty, !first.hasPrefix("--") else {
    throw Refused("\(command) \(eachClone) is given no folder of clones: \(usage)")
  }
  let together = path(first)
  guard let names = try namesIfThere(inFolder: together) else {
    throw Refused(
      "\(together) is no folder: \(command) \(eachClone) takes the folder that holds the clones, each in a folder of its "
        + "own there: \(usage)")
  }
  var clones = names.sorted()
    .filter { !$0.hasPrefix(".") }.map { "\(together)/\($0)" }.filter(isClone)
  guard !clones.isEmpty else {
    throw Refused(
      "\(together) holds no clone: give \(command) \(eachClone) the folder they are in")
  }
  while let word = left.popFirst() {
    guard word == cloneElsewhere, let named = left.popFirst(), !named.isEmpty else {
      throw Refused(
        "\(command) \(eachClone) takes one folder of clones and after it each clone elsewhere by "
          + "\(cloneElsewhere), and was given \(words.joined(separator: " ")): \(usage)")
    }
    let clone = path(named)
    guard isClone(clone) else {
      throw Refused("\(cloneElsewhere) takes a clone's folder, and \(clone) is none: \(usage)")
    }
    // each is told of by its name alone
    guard !clones.contains(where: { nameOfClone($0) == nameOfClone(clone) }) else {
      throw Refused(
        "\(cloneElsewhere) \(clone) has the name of another clone given, \(nameOfClone(clone)): give one of them alone"
      )
    }
    clones.append(clone)
  }
  return clones
}

/// A bare clone's folder is named app.git by git, and a clone of app by its checkout's folder, app.
func nameOfClone(_ path: String) -> String {
  let folder = (path as NSString).lastPathComponent
  return folder.hasSuffix(".git") && isBareClone(path) ? String(folder.dropLast(4)) : folder
}

/// `one-gate standard --each <folder> [--repository <folder>]…`: the tip of origin's main of each clone held to this
/// version's standard, a private repository's to having no workflow and a public one's to having one, so that what an
/// upgrade refuses of the files is met before it is installed. Each is looked at in a copy made here, so no clone is
/// written into; `program` is the file that holds them. 0 where every one that has a `one-gate.json` and no longer
/// the former program's description (`whyLeftOutForTheFormerDescription`) meets it. `coming`, where it is given, are the
/// rules that are coming (`one-gate standard --coming --each`), to which each is held then as well.
func holdEachCloneToTheStandard(
  _ words: [String], from folder: String, program: String, coming: OwnRules? = nil,
  say: (Line) -> Void
) throws -> Int32 {
  let clones = try clones(
    named: words, from: folder,
    command: "one-gate standard\(coming == nil ? "" : " \(andWhatIsComing)")")
  let isHeldToMore = coming?.isEmpty == false
  if let coming, coming.isEmpty { say(.passed("gate: \(noRuleIsComing)")) }
  // for all of them, and only where one on GitHub needs the answer
  let privateRepositories = askedOnce(privateRepositoriesGitHubGives)
  var met: [String] = []
  var found: [String] = []
  for clone in clones {
    let name = nameOfClone(clone)
    let began = ContinuousClock.now
    // what a check says of the repository it is in names no clone
    func sayOfTheClone(_ line: Line) {
      func ofTheClone(_ text: String) -> String {
        "gate: \(name): \(text.hasPrefix("gate: ") ? String(text.dropFirst(6)) : text)"
      }
      switch line {
      case .passed(let text): say(.passed(ofTheClone(text)))
      case .failed(let text): say(.failed(ofTheClone(text)))
      }
    }
    do {
      switch try inFolder({ copy in
        try endOfTheStandard(
          ofTheTipOf: clone, copiedTo: copy,
          by: [program, "standard"] + (isHeldToMore ? [andWhatIsComing] : []), say: sayOfTheClone,
          privateRepositories: privateRepositories)
      }) {
      case .leftOut(let why): say(.passed("gate: \(name): left out, as \(why)"))
      case .met(let tip):
        met.append(name)
        say(
          .passed(
            "gate: \(name): main at \(tip) meets the standard"
              + (isHeldToMore ? ", and \(noPlaceIsLeft(for: coming ?? OwnRules()))" : "")
              + " (\(seconds(since: began))s)"))
      case .refused(let tip, let text):
        found.append(name)
        say(
          .failed(
            "gate: \(name): main at \(tip) does not meet the standard"
              + (isHeldToMore ? ", or has a place that a later version refuses" : "") + ":\n\(text)"
          ))
      }
    } catch {
      try refuseIfInterrupted()
      found.append(name)
      let why = saidOfAnEnd(by: error, in: "the look at \(name)")
      say(.failed("gate: \(name): not looked at: \(why)"))
    }
  }
  guard found.isEmpty else {
    say(
      .failed(
        "gate: OneGate \(oneGateVersion) refuses \(isHeldToMore ? "now, or a later version does, " : "")"
          + "\(found.joined(separator: " ")), for what each says above"
      ))
    return 1
  }
  say(
    .passed(
      met.isEmpty
        ? "gate: none of \(clones.map(nameOfClone).joined(separator: " ")) was held to the standard, as each was left out "
          + "for what is said of it above"
        : "gate: \(met.joined(separator: " ")) meet the standard of OneGate \(oneGateVersion)"
          + (isHeldToMore ? ", and \(noPlaceIsLeft(for: coming ?? OwnRules()))" : "")))
  return 0
}

private enum EndOfTheStandard {
  case leftOut(String)
  case met(tip: String)
  case refused(tip: String, String)
}

private func endOfTheStandard(
  ofTheTipOf clone: String, copiedTo copy: String, by command: [String], say: (Line) -> Void,
  privateRepositories: () throws -> [PrivateRepository]
) throws -> EndOfTheStandard {
  guard let origin = try configuredOrigin(of: clone)
  else {
    return .leftOut("it has no origin")
  }
  // the clone's objects are read where they are, and what origin has beyond them goes into the copy
  _ = try answer(
    gitThatMakesARepository(.cloned, ["--shared", "--no-checkout", "--no-tags", clone, copy]))
  _ = try answer(git(["remote", "set-url", "origin", origin]), in: copy)
  _ = try answer(
    git([
      "fetch", "--quiet", "--no-tags", "origin", "+refs/heads/main:refs/remotes/origin/main",
    ]), in: copy, stoppingAfter: .seconds(120))
  let tip = try answer(git(["rev-parse", "--short=12", "refs/remotes/origin/main"]), in: copy)
  func has(_ path: String) throws -> Bool {
    try answerWhereItPasses(git(["cat-file", "-e", "\(tip):\(path)"]), in: copy) != nil
  }
  if let why = try whyLeftOutForTheFormerDescription(where: has) { return .leftOut("\(why)") }
  guard try has(descriptionFile) else {
    return .leftOut("its main has no \(descriptionFile)")
  }
  _ = try answer(git(["checkout", "--quiet", "--detach", tip]), in: copy)
  do {
    try refuseAWorkflowOfAPrivateRepository(
      repository: copy, say: say, privateRepositories: privateRepositories)
  } catch {
    try refuseIfInterrupted()
    return .refused(tip: tip, saidOfAnEnd(by: error, in: "the look for \(gateWorkflow)"))
  }
  let noWorkflow = try refusalOfNoWorkflow(
    in: copy, say: say, privateRepositories: privateRepositories)
  let (end, text) = try attemptInOneLog(command, in: copy)
  // a signal ended it too, which says nothing of the clone
  try refuseIfInterrupted()
  // both, so that one look shows all there is to mend
  let refused = [noWorkflow, end == .exited(0) ? nil : "\(text)"].compactMap(\.self)
  return refused.isEmpty ? .met(tip: tip) : .refused(tip: tip, refused.joined(separator: "\n"))
}

/// What `refuseAPublicRepositoryWithNoWorkflow` says of a repository, nil where it refuses nothing. One whose
/// description does not read is refused for that by `one-gate standard`.
func refusalOfNoWorkflow(
  in copy: String, say: (Line) -> Void, privateRepositories: () throws -> [PrivateRepository]
) throws -> String? {
  let systems: [GateSystem]
  do {
    systems = try descriptionOfTheGate(in: copy, asked: ["standard"]).systems
  } catch {
    try refuseIfInterrupted()
    say(
      .passed(
        "gate: whether it is to have \(gateWorkflow) is not known, as \(descriptionFile) does not read"
      ))
    return nil
  }
  do {
    try refuseAPublicRepositoryWithNoWorkflow(
      repository: copy, systems: systems, say: say, privateRepositories: privateRepositories)
    return nil
  } catch {
    try refuseIfInterrupted()
    return saidOfAnEnd(by: error, in: "the look for \(gateWorkflow)")
  }
}
