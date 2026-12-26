import Foundation

let ownerLabel = "one-gate.gate"

/// How long a run in the container may take before it is ended as hung.
private let containerBound: Duration = .seconds(6 * 3600)

private var containersFolder: String { "\(NSHomeDirectory())/.cache/one-gate/containers" }
/// Where the container has this program: a folder of the PATH docker gives, as a step may run a subcommand of it.
private let gateInTheContainer = "/usr/local/bin/one-gate"

/// Runs `one-gate test --all`, or a second try of the steps it names, in a container made for this run alone from the
/// repository's `containerFile`, which the caller has looked for (`LookBeforeTheParts.containerFile`), and answers how it ended, its container gone, the system and the Swift it ran on, and its times, the image's among them. So a package the repository does not name is missing in every full run,
/// whatever the machine has.
///
/// It holds a copy of the checkout's files as they are, with the history of its clone and origin's branches, the files
/// git ignores that `LABEL one-gate.reads` names (`placesOfReads`), and nothing else of the machine: no other file of the
/// home folder, no key, no service. Both stand at the paths they have on the machine,
/// so a path printed there is one here. What it downloads of Swift packages and what a failed step printed stay on the
/// machine. A pass is recorded in this clone, as that of a run on the machine is. Where the files fix no Swift
/// (`whatFixesNoSwift`), a pass recorded of the Swift in the image it built ends the run with no container and no times.
/// `program` is the file the container is given as this program. Of a first try, a step's pass is recorded in this clone too
/// where it ends a failure recorded here (`takePassesThatEndAFailure`). Of a second try no pass is recorded in this clone, and each
/// step that failed is (`takeFailures`): one of every step records its pass in the container's copy, by which it is known
/// that every part passed, and which is gone with it, and one of the steps it names ends with 0 once each of them passed.
/// Nothing the first try built is there, as a build that goes on from a failed one may pass with nothing changed.
func runInAContainer(
  repository: Repository, names: [String], secondTry: SecondTry? = nil,
  program: () throws -> String = { try ownProgramForTheContainer() }, say: @escaping (Line) -> Void
) throws -> (status: Int32, on: String, times: RunTimes?) {
  let began = ContinuousClock.now
  let (tree, untrusted) = try repository.writeTree()
  if let untrusted {
    throw Refused("a full run is of files git can hold, and \(untrusted)")
  }
  let standing = try looking(at: .image) {
    standingOfAContainer(cgroupDriver: try dockersCgroupDriver(), user: getuid())
  }
  // before the image is built, as one that cannot be read ends the run
  let memory = try memoryLimit()
  try removeWhatEndedRunsLeft(say: say)
  let name =
    "gate-\(try MakerOfAThing.thisProcess().text)-\(UUID().uuidString.prefix(8).lowercased())"
  let folder = "\(containersFolder)/\(name)"
  defer { removeRunsFolder(folder, say: say) }
  let inside = try Inside(of: repository, tree: tree, program: program, in: folder)
  // its container is gone by then, as what is deferred last is done first
  defer {
    do { if let made = try imageMade(in: folder) { removeImage(made, say: say) } } catch {
      left("the image of this run, whose id is not known: \(error)", say: say)
    }
  }
  let building = ContinuousClock.now
  // it goes where no program failed; rmdir takes none that holds a file
  defer { _ = unsafe rmdir(inside.failures) }
  try WhereAGateStopped.look(.image).writeForTheStarter()
  let image = try during("the build of the container's image") {
    try builtImage(of: inside.checkout, in: folder, say: say)
  }
  let imageStep = RunTimes.Step(
    name: "\(ofTheGateItself)image", seconds: seconds(since: building), passed: true)
  // the Swift the steps are built with, which may be another than this machine's
  let on = try toolchain(printedBy: ["docker", "run", "--rm", image, "swift", "--version"])
  let wanted = entry(of: names, on: on)
  let record = try repository.recordFile(of: tree)
  // where the files fix the Swift, their record was asked before the image was built, and where the steps run again for
  // what they ship, that was said then
  if try whatFixesNoSwift(repository: inside.checkout) != nil,
    try shippedFromAnotherCommit(in: repository, tree: tree) == nil,
    try alreadyPassed(
      names.joined(separator: " "), on: on, tree: tree, record: record, entry: wanted, again: nil,
      secondTry: secondTry, say: say)
  {
    return (0, on, nil)
  }
  // one that names steps is said by the gate in the container, which is told them
  let failedBefore = secondTry?.steps
  if failedBefore == nil { secondTry?.sayWhatItIs(say) }
  let asked = try ContainerLabels(of: image, repository: repository)
  try inside.writeUsers(of: image, devices: asked.devices)
  try looking(at: .packages) { try inside.fetchPackagesReadWithAKey(say: say) }
  // ended docker's way, as ending docker run ends nothing in the container when it is killed
  defer { removeContainer(name, say: say) }
  say(
    .passed(
      "gate: \(failedBefore == nil ? "every step runs" : "the steps that failed run") in a container of its own, \(name), made from \(containerFile) and gone once it ends"
        + (memory.map { "; it has \(gigabytes($0)) of memory, as this session has" } ?? "")
        + (asked.boots ? "; it is booted by systemd, with the rights that needs" : "")
        + (asked.devices.isEmpty
          ? "" : "; it is given this machine's \(asked.devices.map(\.path).joined(separator: " "))")
        + (asked.reads.isEmpty
          ? ""
          : "; it reads this machine's "
            + asked.reads.map {
              $0.from == repository.root
                ? $0.path
                : "\($0.path) of the clone's main checkout \($0.from), as this worktree has none"
            }.joined(separator: "; "))
    ))
  say(.passed("gate: \(standing.said)"))
  let end = try during("the run in the container \(name)", inside: inside.place) {
    try started(
      [gateInTheContainer] + (secondTry?.words ?? ["test", "--all"]),
      told: try failedBefore.map {
        [
          secondTryVariable: try SecondTry(
            steps: $0, checks: [], notCounted: nil, isInANewContainer: true
          )
          .value()
        ]
      } ?? [:], in: name, of: image, heldTo: memory, inside: inside, standing: standing.words,
      asked: asked,
      repository: repository
    ).wait(stoppingAfter: containerBound)
  }
  // git is asked for what the run recorded alone, so where it gives no answer a run that failed still ends as it did
  let copyRead = Result { try Repository(holding: inside.checkout) }
  var times: RunTimes?
  do {
    let file = try RunTimes.file(in: copyRead.get())
    times = RunTimes.read(try textIfThere(ofFile: file) ?? "").runs.last
  } catch {
    // no failure of the run, whose steps are judged by how it ended
    say(.failed("gate: how long the steps in the container took is not known: \(error)"))
  }
  times?.steps.insert(imageStep, at: 0)
  times?.seconds = seconds(since: began)
  if secondTry == nil { recordPassesThatEndAFailure(of: copyRead, in: repository, say: say) }
  guard end == .exited(0) else {
    if secondTry != nil { recordFailures(of: copyRead, in: repository, say: say) }
    if case .exited(let status) = end {
      try WhereAGateStopped.read(from: inside.stopped).writeForTheStarter()
      return (status, on, times)
    }
    throw Refused(
      "the container \(name) ended with \(end.whatHappened)\(saidOfThePlace(in: inside.place)): where that is a step that ran for too "
        + "long, give its entry in \(descriptionFile) a \"\(DescriptionKey.stopsAfter.rawValue)\", which ends its program "
        + "alone and tells what it printed; where it is not, look at docker events and at the kernel's log (journalctl -k) for what "
        + "ended it, as no fix is known")
  }
  if failedBefore != nil {
    say(
      .passed(
        "gate: each step that failed in the first try passed in the container, and that is not recorded in this clone, as "
          + SecondTry.whyNoPassIsRecorded))
    return (0, on, times)
  }
  let copy: Repository
  let recorded: String?
  do {
    copy = try copyRead.get()
    recorded = try passRecorded(in: try copy.recordFile(of: tree), for: wanted)
  } catch {
    try refuseIfInterrupted()
    // the gate's own word, which git's silence does not make another: a step that changed files is the commit's failure
    try WhereAGateStopped.read(from: inside.stopped).writeForTheStarter()
    throw Refused(
      "every part passed in the container, and the record of that cannot be read there, so the pass is not recorded in "
        + "this clone: \(error)")
  }
  guard let line = recorded else {
    try WhereAGateStopped.read(from: inside.stopped).writeForTheStarter()
    throw Refused(
      "the run in the container passed, and it recorded no pass of \(wanted) for the tree \(tree): its lines above say why"
    )
  }
  if secondTry != nil {
    say(
      .passed(
        "gate: every part passed in the container, and the pass is not recorded in this clone, nor what its steps shipped "
          + "kept, as \(SecondTry.whyNoPassIsRecorded)"))
    return (0, on, times)
  }
  // before the record, so that a take that fails leaves the tree to run again
  do {
    try takeShipped(from: copy, into: repository, tree: tree, entry: wanted, say: say)
  } catch {
    throw Refused(
      "every part passed in the container, and what its steps shipped is not kept in this clone, so the pass is not "
        + "recorded and one-gate shipped gives none: \(error)")
  }
  try add(line, toRecord: record)
  try WhereAGateStopped.onceItsPassWasRecorded.writeForTheStarter()
  tellOfTheRecord("every part, for the tree \(tree)")
  say(.passed("gate: recorded for the tree \(tree) in this clone too"))
  return (0, on, times)
}

/// Has the steps that failed in the copy of a second try's container fail in this clone's records too. Where that cannot be
/// done it is said, and the run ends as it did.
private func recordFailures(
  of copy: Result<Repository, any Error>, in repository: Repository, say: (Line) -> Void
) {
  do {
    let failed = try takeFailures(from: try copy.get(), into: repository)
    if failed.isEmpty { return }
    say(
      .passed(
        "gate: recorded in this clone that \(failed.joined(separator: " ")) failed, so that one-gate test runs "
          + "\(failed.count == 1 ? "it" : "each") until it passed here, or in the container of a later one-gate test --all"
      ))
  } catch {
    if interruptingSignal != nil { return }
    say(
      .failed(
        "gate: which steps failed in the container is not recorded in this clone, so one-gate test may skip one by a pass "
          + "of before: \(error)"))
  }
}

/// Has a step's pass in the copy of a first try's container end the failure that this clone's records hold of it, whether or
/// not another step failed beside it. Where that cannot be done it is said, and the run ends as it did.
private func recordPassesThatEndAFailure(
  of copy: Result<Repository, any Error>, in repository: Repository, say: (Line) -> Void
) {
  do {
    let passed = try takePassesThatEndAFailure(from: try copy.get(), into: repository)
    if passed.isEmpty { return }
    say(
      .passed(
        "gate: recorded in this clone that \(passed.joined(separator: " ")) passed in the container, which ends the failure "
          + "recorded of \(passed.count == 1 ? "it" : "each") with the same tools"))
  } catch {
    if interruptingSignal != nil { return }
    say(
      .failed(
        "gate: which steps passed in the container is not recorded in this clone, so one-gate test may run one for a "
          + "failure that is over: \(error)"))
  }
}

/// Seconds that docker's service is given to answer a question, which one that works answers at once.
private let dockerAnswersWithin: Duration = .seconds(60)

/// What the run in a container, asked to end, is given before it is killed: its gate ends the program of its step, then what
/// that started in groups of its own, each asked and killed after `timeToEnd`. All else that it would clean up goes with the
/// container. Its end may take twice as long, and of `graceOfAGate` what that leaves is for the container's deletion.
let timeARunInAContainerHasToEnd: Duration = .seconds(30)

/// Seconds that docker is given to delete a run's container or its image: it deletes the files of what the steps built
/// there, some gigabytes, which a busy disk takes minutes over. After a signal it has what is left of `graceOfAGate`, and a
/// later run deletes what stays.
private let dockerDeletesWithin: Duration = .seconds(300)

/// `systemd`, `cgroupfs` or `none`, as docker's service answers it: refused where it does not answer. Some of docker's
/// command lines (26.1 and 28.0) end with 0 then all the same, the service's error on standard error and nothing answered.
/// One that works answers at once and one that hangs never does, so it is given `bound`.
@discardableResult
func dockersCgroupDriver(stoppingAfter bound: Duration = dockerAnswersWithin) throws -> String {
  let words = ["docker", "info", "--format", "{{.CgroupDriver}}"]
  let (end, driver, errors) = try attempt(words, stoppingAfter: bound)
  guard end == .exited(0), !driver.isEmpty else {
    let said = errors.isEmpty ? driver : errors
    let how =
      switch end {
      case .exited(0): "ended with \(end.whatHappened) and answered nothing"
      case .stoppedByThisProcess: "gave no answer in \(bound.inSeconds) and was stopped"
      case .exited, .signaled: "ended with \(end.whatHappened)"
      }
    throw Refused(
      failure(
        said, why: why(said),
        said:
          "\(named(words)) \(how): docker does not answer, so no container is made and no step ran: install it, or "
          + "start it anew where it is there, and where it refuses this user, this user needs to be in the group "
          + "docker"), end: end == .exited(0) ? nil : end)
  }
  return driver
}

/// The version in what `toolchain` answers, as an image's tag has it: a first release, 6.4, is tagged 6.4.0, and 6.4
/// moves on. No tag of Swift's image is of a snapshot, 6.5-dev, so it asks for a release's.
private func fullVersion(ofSwift on: String) -> String {
  let version = String(on.components(separatedBy: "Swift ").last?.prefix { $0 != "," } ?? "")
  if version.contains("-dev") { return "<a release's full version>" }
  return version.contains(/^[0-9]+\.[0-9]+$/) ? "\(version).0" : version
}

/// The Dockerfile to write, with nodejs where the repository has Python files, as the standard checks them with
/// basedpyright, which runs on node.
func missingContainerFile(swift on: String, python: Bool) -> String {
  let version = fullVersion(ofSwift: on)
  let packages = (python ? ["curl", "nodejs", "python3"] : ["curl", "python3"]).joined(
    separator: " ")
  return """
    \(containerFile) is not there, and one-gate test --all runs every step on Linux in a container made from it: write it, \
    with each Debian package a step needs beside Swift\(python ? ", and nodejs, as the standard checks the Python files with basedpyright, which runs on node" : ""), as
    FROM swift:\(version)-trixie
    RUN apt-get update -q && apt-get install -qy --no-install-recommends \(packages) && rm -rf /var/lib/apt/lists/*
    """
}

/// Docker makes a container whose `docker run` a signal ended all the same, a moment after a removal that came too soon:
/// so after a signal it is asked until it had one to remove, for some seconds, as it may have been asked for none.
/// Deletes the run's container, and says so where it is left: in the end a signal's line tells, or, in a run no signal
/// ended, on a line of its own.
private func removeContainer(_ name: String, say: (Line) -> Void) {
  let limit = ContinuousClock.now + .seconds(5)
  while true {
    let removed = attemptOfACleanup(
      ["docker", "rm", "--force", "--volumes", name], stoppingAfter: dockerDeletesWithin)?.output
    // it prints the name of what it removed
    if removed?.split(separator: "\n").contains(name[...]) == true {
      tellOfTheEnd(deleted: "the container \(name)")
      return
    }
    // after a signal, docker run may make it still
    if interruptingSignal == nil || ContinuousClock.now > limit { break }
    usleep(200_000)
  }
  // one that never came to be is none left
  let seen = attemptOfACleanup(
    ["docker", "container", "inspect", name], stoppingAfter: dockerAnswersWithin)
  if seen?.errors.contains("No such container") != true {
    left(whatIsLeft(ofAContainer: name), say: say)
  }
}

/// Of a container that docker did not say to be gone, for whichever cause.
func whatIsLeft(ofAContainer name: String) -> String {
  "the container \(name), or docker does not answer, or there was no time left to ask docker: docker rm --force --volumes "
    + name
}

private func removeImage(_ image: String, say: (Line) -> Void) {
  let end = attemptOfACleanup(["docker", "rmi", image], stoppingAfter: dockerDeletesWithin)
  if end?.end == .exited(0) || end?.errors.contains("No such image") == true {
    tellOfTheEnd(deleted: "the image \(image)")
  } else {
    left("the image \(image): docker rmi \(image)", say: say)
  }
}

/// What a run could not delete a later run with a container deletes, as its owner is gone then (`removeWhatEndedRunsLeft`).
private func left(_ what: String, say: (Line) -> Void) {
  tellOfWhatIsLeft(
    what, later: ", which a later run of one-gate test --all deletes once this run is gone",
    say: say
  )
}

/// Where docker writes the id of the image it made, so that a signal at any moment after leaves it known.
private func imageFile(in folder: String) -> String { "\(folder)/image" }

/// Nil where docker has made none.
private func imageMade(in folder: String) throws -> String? {
  try textIfThere(ofFile: imageFile(in: folder))?.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// What `containerFile` asks of the machine beside its packages, each by a LABEL of it.
private struct ContainerLabels {
  /// The container is booted by its own systemd, as a step that starts units of systemd needs. It then has the rights
  /// systemd needs, which are near the machine's own: for the repository's own code alone.
  static let bootsLabel = "one-gate.boots"
  /// Files and folders that git ignores, as the repository may not hold them, for the steps to read: the checkout's, or
  /// the clone's main checkout's where a worktree git added lacks them.
  static let readsLabel = labelOfReads
  /// Devices of the machine the steps open, as `/dev/kvm` for an emulator, each given with its group.
  static let devicesLabel = "one-gate.devices"

  let boots: Bool
  let reads: [ReadPlace]
  let devices: [GivenDevice]

  init(of image: String, repository: Repository) throws {
    func label(_ name: String) throws -> String {
      try answer([
        "docker", "image", "inspect", "--format", "{{index .Config.Labels \"\(name)\"}}", image,
      ])
    }
    let said = try label(Self.bootsLabel)
    guard ["", "systemd"].contains(said) else {
      throw Refused(
        "\(containerFile) has LABEL \(Self.bootsLabel)=\(said): write systemd, or take the line out"
      )
    }
    boots = said == "systemd"
    let named = try label(Self.readsLabel).split(separator: " ").map(String.init)
    // the file is read without docker too, by one-gate reads and the standard
    let written = try readsNamed(repository: repository.root)
    guard named == written else {
      throw Refused(
        "the image of \(containerFile) has LABEL \(Self.readsLabel)=\"\(named.joined(separator: " "))\", and its own "
          + "line reads \(written.isEmpty ? "as none" : "\"\(written.joined(separator: " "))\""): write the label on a "
          + "line of its own, as LABEL \(Self.readsLabel)=\"data rom.bin\"")
    }
    reads = try placesOfReads(named, repository: repository, onGitHub: isOnGitHub)
    devices = try devicesGiven(label(Self.devicesLabel)) {
      guard let its = try attributesIfThere(at: $0) else { return nil }
      guard let group = its[.groupOwnerAccountID] as? NSNumber else {
        throw Refused(
          "the system names no group of \($0), which the container's user is to be in: look at ls -l \($0)"
        )
      }
      return group.uint32Value
    }
  }
}

/// A device of the machine the container is given, and the group of the machine that may open it, which the container's
/// user is put in.
struct GivenDevice: Equatable {
  let path: String
  let group: UInt32
}

/// The devices `LABEL one-gate.devices="/dev/kvm"` names, each with its group as `group(of:)` answers it, nil for one this
/// machine does not have.
func devicesGiven(_ label: String, group: (String) throws -> UInt32?) throws -> [GivenDevice] {
  let place = "\(containerFile) has LABEL \(ContainerLabels.devicesLabel)"
  return try label.split(separator: " ").map(String.init).map { path in
    guard path.hasPrefix("/dev/"), !path.split(separator: "/").contains("..") else {
      throw Refused(
        "\(place) with \(path), which is no device: write a path under /dev, as LABEL "
          + "\(ContainerLabels.devicesLabel)=\"/dev/kvm\"")
    }
    guard let owner = try group(path) else {
      throw Refused(
        "\(place) with \(path), which this machine does not have, so no step ran: run it on a machine that has it"
          + (path == "/dev/kvm"
            ? ", KVM's: its processor's virtualization turned on in the firmware and the module kvm_intel or "
              + "kvm_amd loaded" : ""))
    }
    return GivenDevice(path: path, group: owner)
  }
}

/// A path `LABEL one-gate.reads` names, and the folder of the machine it is read from: the checkout the run is in, or,
/// where that is a worktree git added and it lacks the path, the clone's main checkout, as such a worktree holds none of
/// the main checkout's ignored files.
struct ReadPlace: Equatable {
  let path: String
  let from: String
}

/// Where each path is read from, of those `readsNamed` gives. A link to the same path of the main checkout, which a
/// run on the machine makes (`linkReadsTheWorktreeLacks`), is read as the main checkout's. Refused: a path that names
/// no file there; one a commit may hold, or that a pattern takes back (`!rom.bin`); one that a file other than the
/// repository's `.gitignore` ignores, as the container has no such file; and one any other link leads to or through,
/// as that would hand the container a path of the machine. `onGitHub` says why a run there finds none.
func placesOfReads(_ paths: [String], repository: Repository, onGitHub: Bool) throws
  -> [ReadPlace]
{
  let main = try mainCheckout(of: repository)
  return try paths.map { path in
    let place = "\(containerFile) has \(path) in LABEL \(labelOfReads)"
    func holds(_ root: String) throws -> Bool {
      let here = "\(root)/\(path)"
      // a link that leads nowhere is there too, and refused below
      guard try isLink(here) else { return FileManager.default.fileExists(atPath: here) }
      guard let main, root != main else { return true }
      return try FileManager.default.destinationOfSymbolicLink(atPath: here) != "\(main)/\(path)"
    }
    let from: String
    if try holds(repository.root) {
      from = repository.root
    } else if let main, try holds(main) {
      from = main
    } else {
      throw Refused(
        "\(place), and \(repository.root)/\(path) is not there"
          + (main.map { ", nor in the clone's main checkout \($0)" } ?? "")
          + (onGitHub
            ? ": GitHub's machines have no file git ignores, so a gate whose \(containerFile) has LABEL "
              + "\(labelOfReads) has its full run on Linux on a machine that holds them, as one-gate due names it, and no "
              + gateWorkflow
            : ": put it there"))
    }
    var walked = from
    for name in path.split(separator: "/") {
      walked += "/\(name)"
      guard try isLink(walked) else { continue }
      let target = try FileManager.default.destinationOfSymbolicLink(atPath: walked)
      throw Refused(
        "\(place), and \(walked) is a link to \(target), which would give the container a path of the machine: "
          + "put the files themselves at \(from)/\(path)")
    }
    var isFolder: ObjCBool = false
    _ = unsafe FileManager.default.fileExists(atPath: "\(from)/\(path)", isDirectory: &isFolder)
    // asked in the checkout of the run, whose .gitignore is the tree's; a folder's own pattern (data/) takes a path
    // that ends in a slash alone where the folder is not there, and git reads no path through a link
    let isThere =
      try FileManager.default.fileExists(atPath: "\(repository.root)/\(path)")
      || isLink("\(repository.root)/\(path)")
    let asked = isFolder.boolValue && !isThere ? "\(path)/" : path
    // given on stdin and said with a zero after each of <the file that ignores it> <its line> <its pattern> <the path>,
    // as any of them may hold a colon or a tab
    let (end, said) = try inFolder { scratch in
      let given = "\(scratch)/asked"
      try Data("\(asked)\0".utf8).write(to: URL(fileURLWithPath: given))
      return try attemptInOneLog(
        git(["check-ignore", "--verbose", "--stdin", "-z"]), in: repository.root, input: given)
    }
    let fields = said.split(separator: "\0", omittingEmptySubsequences: false)
    // a pattern that takes the path back (!rom.bin) is named too, and git ends with 0 for it; its first byte is read,
    // as a mark after the ! would make one character of the two
    let isTakenBack = fields.count >= 3 && fields[2].utf8.first == UInt8(ascii: "!")
    if end == .exited(1) || (end == .exited(0) && isTakenBack) {
      throw Refused(
        "\(place), and git does not ignore it, so the container has it already: take it out")
    }
    guard end == .exited(0), fields.count >= 3 else {
      throw Refused("\(place), and git cannot tell whether it ignores it: \(said)")
    }
    let file = fields[0]
    // read by its bytes: a mark after a slash would make one character of the two
    let names = file.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
    guard names.last?.elementsEqual(".gitignore".utf8) == true, names.first?.isEmpty == false else {
      throw Refused(
        "\(place), and \(file) alone ignores it, which the container does not have, so it would be a file of the "
          + "repository there: name it in the repository's .gitignore")
    }
    return ReadPlace(path: path, from: from)
  }
}

/// A run on the machine (one-gate test, one-gate test --all on macOS, one-gate reads) runs the steps in the checkout, where a
/// worktree git added holds none of the main checkout's ignored files: each path of `LABEL one-gate.reads` it lacks is
/// linked to the main checkout's. The links stay after the run, and are read as the main checkout's by every later one. A link git does not ignore would go into the tree the run
/// records, so it is refused, with the pattern that ignores it. A link that is there already is left as it is.
func linkReadsTheWorktreeLacks(repository folder: String, say: (Line) -> Void) throws {
  let repository = try Repository(holding: folder)
  guard let main = try mainCheckout(of: repository) else { return }
  var linked: [String] = []
  do {
    for path in try readsNamed(repository: repository.root) {
      let here = "\(repository.root)/\(path)"
      let there = "\(main)/\(path)"
      guard try !FileManager.default.fileExists(atPath: here) && !isLink(here),
        FileManager.default.fileExists(atPath: there)
      else { continue }
      try FileManager.default.createDirectory(
        atPath: folderHolding(here), withIntermediateDirectories: true)
      try FileManager.default.createSymbolicLink(atPath: here, withDestinationPath: there)
      linked.append(here)
      let (end, said) = try attemptInOneLog(
        git(["check-ignore", "--quiet", path]), in: repository.root)
      guard end == .exited(0) else {
        throw Refused(
          "\(containerFile) has \(path) in LABEL \(labelOfReads), which this worktree lacks, and git does not ignore the "
            + "link to the main checkout's that a run here makes, as a folder's pattern (\(path)/) ignores a folder "
            + "alone: write /\(path) in .gitignore, without the last slash\(said.isEmpty ? "" : " (\(said))")"
        )
      }
    }
  } catch {
    removeLinks(linked, say: say)
    throw error
  }
  if !linked.isEmpty {
    say(
      .passed(
        "gate: \(linked.joined(separator: " ")) linked to the clone's main checkout \(main), as this worktree has "
          + "none of its ignored files; the links stay, for every run here, as git ignores them"))
  }
}

private func removeLinks(_ links: [String], say: (Line) -> Void) {
  for link in links {
    do { try FileManager.default.removeItem(atPath: link) } catch {
      say(.failed("gate: the link \(link) is not deleted: \(error): delete it, rm \(link)"))
    }
  }
}

/// The checkout of the clone whose worktree the repository is, by git's own list, where the first is the clone's: nil
/// for that one itself and for a bare clone, which has none.
private func mainCheckout(of repository: Repository) throws -> String? {
  let listed = try answer(git(["worktree", "list", "--porcelain"]), in: repository.root)
  let first = listed.components(separatedBy: "\n\n").first?.split(separator: "\n") ?? []
  guard !first.contains("bare"), let line = first.first, line.hasPrefix("worktree ") else {
    return nil
  }
  let main = String(line.dropFirst("worktree ".count))
  return main == repository.root ? nil : main
}

/// The units a Debian boots with that a container has no use for: they would set the kernel it shares with the machine,
/// wait for devices that are not there, or put /tmp in memory, over a checkout that stands there and for a run to fill.
private let unitsOfAMachine = [
  "systemd-sysctl.service", "systemd-modules-load.service", "systemd-udevd.service",
  "systemd-udev-trigger.service", "systemd-binfmt.service", "systemd-remount-fs.service",
  "systemd-firstboot.service", "systemd-timesyncd.service", "sys-kernel-debug.mount",
  "sys-kernel-tracing.mount", "sys-kernel-config.mount", "sys-fs-fuse-connections.mount",
  "dev-hugepages.mount", "dev-mqueue.mount", "tmp.mount", "console-getty.service", "getty.target",
  "apt-daily.timer", "apt-daily-upgrade.timer",
]

/// The words that have docker start a run's container so that the machine's user goes before it where processors are
/// short, and what the run says of it. Linux shares processors out among the children of one cgroup alone, by the
/// weight of each, and docker's systemd driver puts a container into system.slice, which weighs as much as user.slice
/// with all of the users' work in it: a container's own weight says nothing against that work there. So it stands in
/// the user's own slice, beside their sessions and their manager, of cpu.weight 100 each. systemd starts a slice that a
/// unit names and that is not there (systemd.special(7), slices.target), as where the user has no session; docker's
/// documents do not say so.
func standingOfAContainer(cgroupDriver: String, user: uid_t) -> (words: [String], said: String) {
  let slice = "user-\(user).slice"
  // cpu.weight 35, by runc since 1.3.2, which docker starts it with, and 10 by one before, in the user's slice beside the
  // 100 of a session. No lower, as the bounds of a step (`stops-after`) go by the clock, and a sound commit would fail at
  // them on a machine its user works on: on one of 16 processors, a step of 39 s on the idle machine took, at a load of 27
  // to 43, 52 s with these shares and 91 s with 50, and in another run with 50, whose load was not recorded, 295 s
  let weight = ["--cpu-shares", "256"]
  guard cgroupDriver == "systemd" else {
    return (
      weight,
      "the container is not weighed against this user's other work, and may take the processors from it: docker's "
        + "cgroup driver is \(cgroupDriver), and only the driver systemd "
        + "puts a container into \(slice), beside this user's login sessions and their systemd manager"
    )
  }
  return (
    ["--cgroup-parent", slice] + weight,
    "the container stands in \(slice), where what this user does in their login sessions and under their systemd "
      + "manager goes before it when processors are short"
  )
}

/// Starts `program` in a new container `name` of `image`, its output this process's. `told` are the variables that tell it
/// what this run is, and `standing` is what `standingOfAContainer` answers.
private func started(
  _ program: [String], told: [String: String], in name: String, of image: String,
  heldTo memory: Int?, inside: Inside,
  standing: [String],
  asked: ContainerLabels, repository: Repository
) throws -> Running {
  let home = NSHomeDirectory()
  let user = "\(getuid()):\(getgid())"
  var variables = variablesOfARun(
    in: name, home: home,
    told: told.merging([
      placeVariable: "\(home)/\(Inside.placeInHome)",
      whereItStoppedVariable: "\(home)/\(Inside.stoppedInHome)",
    ]) { $1 })
  var volumes = [
    "\(inside.home):\(home)", "\(inside.checkout):\(repository.root)",
    "\(inside.failures):\(inside.failures)",
    "\(inside.downloads):\(home)/.cache/org.swift.swiftpm",
    "\(inside.tools):\(home)/\(toolsFolderInHome)", "\(inside.jars):\(home)/\(jarsFolderInHome)",
    "\(inside.program):\(gateInTheContainer):ro", "\(inside.passwd):/etc/passwd:ro",
    "\(inside.group):/etc/group:ro",
  ]
  for read in asked.reads {
    try inside.makePlace(for: read)
    volumes.append("\(read.from)/\(read.path):\(repository.root)/\(read.path):ro")
  }
  let run =
    [
      "docker", "run", "--name", name, "--label",
      "\(ownerLabel)=\(try MakerOfAThing.thisProcess().text)",
    ]
    + standing + limitsOfARun(memory: memory)
    + volumes.flatMap { ["--volume", $0] }
    + asked.devices.flatMap { ["--device", $0.path, "--group-add", "\($0.group)"] }
  if !asked.boots {
    return try Running(
      starting: run + ["--init", "--user", user, "--workdir", repository.root]
        + variables.sorted { $0.key < $1.key }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        + [image] + program,
      output: .ofThisProcess, errors: .ofThisProcess, endingWithin: timeARunInAContainerHasToEnd)
  }
  let booted =
    run + [
      "--detach", "--cgroupns", "private", "--tmpfs", "/run", "--tmpfs", "/run/lock",
      "--env", "container=docker",
    ] + rightsOfABootedContainer + [image, "/sbin/init"]
    + unitsOfAMachine.map { "systemd.mask=\($0)" }
  let (started, start) = try attemptInOneLog(booted)
  switch started {
  case .exited(0): break
  // what docker ends with where the image has no program to begin with, and where it cannot be run
  case .exited(127), .exited(126): throw refusedToBoot("docker did not start it: \(start)")
  default:
    throw Refused("\(start)\n\(named(booted)) ended with \(started.whatHappened)", end: started)
  }
  let runtime = "/run/user/\(getuid())"
  let limit = ContinuousClock.now + .seconds(systemdStartsWithin)
  let root = try rootGivenItsControllers(of: name, until: limit)
  // the user's own manager, with no login: what a step starts by systemd-run --user is its child
  let manager = ["docker", "exec", name, "systemctl", "start", "user@\(getuid()).service"]
  while true {
    let (end, said) = try attemptInOneLog(manager)
    if end == .exited(0) { break }
    if ContinuousClock.now > limit {
      throw refusedToBoot(
        "its systemd did not start the user's manager in \(systemdStartsWithin) s: \(said)"
      )
    }
    usleep(200_000)
  }
  try refuseAManagerWithoutControllers(in: root)
  let set = try answer(["docker", "image", "inspect", "--format", "{{json .Config.Env}}", image])
  variables = variablesOfABootedRun(
    variables, runtime: runtime,
    setByTheImage: try JSONDecoder().decode([String]?.self, from: Data(set.utf8)) ?? [],
    path: try answer(["docker", "exec", name, "printenv", "PATH"]))
  // a program docker starts stands in the machine's init.scope, out of which the user's systemd may move nothing: so the
  // gate is a service of the user's manager. env finds the program on the PATH given here, as systemd-run goes by its own.
  // docker exec gives a signal to nothing in the container, so the run in there is not asked to end and needs no time for
  // it (`timeARunInAContainerHasToEnd`): it goes with the container
  return try Running(
    [
      "docker", "exec", "--user", user, "--env", "XDG_RUNTIME_DIR=\(runtime)", name, "systemd-run",
      "--user", "--quiet", "--pipe", "--wait", "--collect", "--expand-environment=no",
      "--property", limitOfAUnitsFiles, "--working-directory", repository.root,
    ] + variables.sorted { $0.key < $1.key }.map { "--setenv=\($0.key)=\($0.value)" }
      + ["--", "env"] + program, output: .ofThisProcess, errors: .ofThisProcess)
}

/// What bounds a unit's memory, its tasks and its share of the processors, which the user's manager needs to have.
private let controllersOfUnits: Set<Substring> = ["cpu", "memory", "pids"]

/// What the container's systemd gives its root as it boots, cpu coming only once a unit asks for it: from then on a
/// `docker exec` stands in the root's init.scope, as a cgroup with controllers given holds no process.
private let controllersOfTheBoot: Set<Substring> = ["memory", "pids"]

/// The container's root cgroup, as the machine names it under /sys/fs/cgroup, once the container's systemd has given it
/// the controllers of its boot. Read from the machine, as a `docker exec` stands in that root until then, and systemd gives
/// no controller to a cgroup a process stands in: the user's manager it then starts has none, for the container's life,
/// and no unit of it is held to its MemoryMax or TasksMax.
private func rootGivenItsControllers(of name: String, until limit: ContinuousClock.Instant) throws
  -> String
{
  let pid = try answer(["docker", "inspect", "--format", "{{.State.Pid}}", name])
  // docker names 0 for one that has ended
  guard pid != "0", let listed = try textIfThere(ofFile: "/proc/\(pid)/cgroup") else {
    let (_, said) = try attemptInOneLog(["docker", "logs", name])
    throw refusedToBoot("its /sbin/init has ended: \(said)")
  }
  guard let line = listed.split(separator: "\n").first(where: { $0.hasPrefix("0::/") }) else {
    throw Refused(
      "the container \(name)'s first process stands in no cgroup of version 2 (/proc/\(pid)/cgroup reads \(listed)), "
        + "and a container systemd boots needs that version on the machine")
  }
  // systemd moves itself from the root into init.scope as it starts
  let path = String(line.dropFirst(3))
  let root = "/sys/fs/cgroup" + (path.hasSuffix("/init.scope") ? String(path.dropLast(11)) : path)
  func words(_ file: String) throws -> Set<Substring> {
    guard let said = try textIfThere(ofFile: "\(root)/\(file)") else {
      throw refusedToBoot(
        "its cgroup \(root) is gone, so it has ended: docker ran /sbin/init in it")
    }
    return Set(said.split(whereSeparator: \.isWhitespace))
  }
  let wanted = controllersOfTheBoot.intersection(try words("cgroup.controllers"))
  while true {
    let given = try words("cgroup.subtree_control")
    if wanted.isSubset(of: given) { return root }
    if ContinuousClock.now > limit {
      throw refusedToBoot(
        "its systemd did not give its root cgroup \(wanted.sorted().joined(separator: " ")) in \(systemdStartsWithin) s "
          + "(\(root)/cgroup.subtree_control reads \(given.sorted()))")
    }
    usleep(100_000)
    try refuseIfInterrupted()
  }
}

/// A container that is to be booted by systemd and was not: `why`, then what its image needs for it.
private func refusedToBoot(_ why: String) -> Refused {
  Refused(
    "the container was not booted by systemd: \(why)\n\(containerFile) has LABEL \(ContainerLabels.bootsLabel)=systemd, so "
      + "write apt-get install systemd systemd-sysv dbus-user-session in it, or take that line out where no step starts a "
      + "unit of systemd")
}

/// The user's manager reads its controllers once, as it starts: one started without them holds no unit to a limit.
private func refuseAManagerWithoutControllers(in root: String) throws {
  let manager = "\(root)/user.slice/user-\(getuid()).slice/user@\(getuid()).service"
  func controllers(of cgroup: String) throws -> Set<Substring> {
    Set(
      try String(contentsOfFile: "\(cgroup)/cgroup.controllers", encoding: .utf8)
        .split(whereSeparator: \.isWhitespace))
  }
  // of those docker gives the container
  let lacks = controllersOfUnits.intersection(try controllers(of: root))
    .subtracting(try controllers(of: manager))
  guard lacks.isEmpty else {
    throw Refused(
      "the container's user manager has no \(lacks.sorted().joined(separator: " ")) (\(manager)/cgroup.controllers), "
        + "so no unit of a step would be held to its limits: OneGate starts nothing in the container before its root "
        + "has them, so another process stood in the root as its systemd started, as an image's own /sbin/init that "
        + "starts one before systemd does: systemd needs to be the container's first process")
  }
}

/// What the container of one run holds of the machine, in a folder of that run's own.
private struct Inside {
  let home: String
  let checkout: String
  /// The copy of this program.
  let program: String
  /// This repository's alone, as another's may be of a private package.
  let downloads: String
  /// The pinned tools and jars its steps fetched, kept for the next run: fetched anew by each test that needs one, at
  /// once, in a new container each time, a fetch that does not connect for a moment fails a run. This repository's alone,
  /// as `downloads`, since its steps write there: a file one of them changed stays in the runs of this one alone.
  let tools: String
  let jars: String
  let failures: String
  /// Where the gate in the container says what it is doing.
  static let placeInHome = ".cache/one-gate/place"
  var place: String { "\(home)/\(Self.placeInHome)" }
  /// Where it says where it stopped.
  static let stoppedInHome = ".cache/one-gate/stopped"
  var stopped: String { "\(home)/\(Self.stoppedInHome)" }
  let passwd: String
  let group: String

  /// Copies the clone, its files as `tree` has them, and the file `given` answers.
  init(
    of repository: Repository, tree: String, program given: () throws -> String, in folder: String
  ) throws {
    let real = NSHomeDirectory()
    home = "\(folder)/home"
    checkout = "\(folder)/checkout"
    program = "\(folder)/one-gate"
    downloads = try repository.recordFile(of: "packages")
    tools = try repository.recordFile(of: "tools")
    jars = try repository.recordFile(of: "jars")
    failures = failuresKept(ofContainer: (folder as NSString).lastPathComponent)
    passwd = "\(folder)/passwd"
    group = "\(folder)/group"
    // docker makes a folder to mount at that is not there, as root, which this user could not delete after
    var folders = [
      "\(home)/.cache/org.swift.swiftpm", "\(home)/\(failuresFolderInHome)",
      "\(home)/\(toolsFolderInHome)", "\(home)/\(jarsFolderInHome)", downloads, tools, jars,
      failures,
    ]
    if repository.root.hasPrefix("\(real)/") {
      folders.append(home + repository.root.dropFirst(real.count))
    }
    for folder in folders {
      try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }
    // objects of its own: linked ones would let a step write into this clone's
    try run(
      gitThatMakesARepository(
        .cloned, ["--no-hardlinks", "--no-checkout", repository.root, checkout]),
      output: .ofThisProcess, errors: .ofThisProcess)
    func inCopy(_ words: [String]) throws { _ = try answer(git(words), in: checkout) }
    try inCopy([
      "fetch", "--quiet", "--prune", "origin", "+refs/remotes/origin/*:refs/remotes/origin/*",
      "+refs/notes/*:refs/notes/*",
    ])
    if let commit = try repository.commit("HEAD") {
      try inCopy(["update-ref", "--no-deref", "HEAD", commit])
    }
    try inCopy(["read-tree", "--reset", "-u", tree])
    if let origin = try answerWhereItPasses(
      git(["remote", "get-url", "origin"]), in: repository.root)
    {
      try inCopy(["remote", "set-url", "origin", origin])
    }
    try FileManager.default.copyItem(
      atPath: try given(), toPath: program)
  }

  /// The image's own users and groups with this one, by whose number the files are owned: git and ssh refuse a user
  /// with no name. It has no password, said here, as PAM would look for one in /etc/shadow and refuse it a session.
  /// The user is a member of each device's group too, as a step that systemd starts has the groups these files give.
  func writeUsers(of image: String, devices: [GivenDevice]) throws {
    let groups = Set(devices.map(\.group)).subtracting([getgid()]).sorted()
    for (file, name, line) in [
      (passwd, "passwd", "gate:*:\(getuid()):\(getgid())::\(NSHomeDirectory()):/bin/bash"),
      (group, "group", "gate:*:\(getgid()):"),
    ] {
      let own = try answer(["docker", "run", "--rm", "--entrypoint", "cat", image, "/etc/\(name)"])
      let number = name == "passwd" ? "\(getuid())" : "\(getgid())"
      let others = own.split(separator: "\n").filter {
        let fields = $0.split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count >= 3 else { return true }
        // a group of a device is written again below, with the user a member of it
        return fields[2] != number
          && (name == "passwd" || !groups.contains { "\($0)" == fields[2] })
      }.map(String.init)
      // the image's own group of that number, with the user among its members, or one named for the device
      let joined = groups.map { number in
        let theirs = own.split(separator: "\n").map {
          $0.split(separator: ":", omittingEmptySubsequences: false)
        }
        .first { $0.count == 4 && $0[2] == "\(number)" }
        guard let theirs else { return "one-gate-device-\(number):*:\(number):gate" }
        return "\(theirs[0]):\(theirs[1]):\(number):"
          + (theirs[3].isEmpty ? "gate" : "\(theirs[3]),gate")
      }
      let lines = others + [line] + (name == "group" ? joined : [])
      try (lines.joined(separator: "\n") + "\n").write(
        toFile: file, atomically: true, encoding: .utf8)
    }
  }

  /// A package whose address is ssh's needs a key, and none goes into the container: it is fetched here, by each
  /// `Package.resolved` that names one. SwiftPM there takes the revision it names from what was fetched and asks no
  /// address, but only where the file is of the manifest that the container's Swift reads, which the look at the standard
  /// there holds, but for one frozen or in a `testdata` folder (`refusePinsOfAnotherManifest`): with one of another it asks
  /// the address first, and fails where that refuses it.
  ///
  /// This machine's Swift may read another manifest of the package than the container's. SwiftPM then resolves by that one:
  /// it writes the file anew, or deletes it, and fetches none of what the file names where that one takes nothing. So it is
  /// given the file beside a manifest that takes no package, in a folder of its own, and is told to go by the file alone
  /// (`--force-resolved-versions`): it fetches each package the file names and writes nothing. The mirrors and registries
  /// that the package configures (`.swiftpm/configuration`) go with it.
  func fetchPackagesReadWithAKey(say: (Line) -> Void) throws {
    for pins in try files(under: ["."], endingIn: "Package.resolved", repository: checkout) {
      let text = try String(contentsOfFile: "\(checkout)/\(pins)", encoding: .utf8)
      let package = "\(checkout)/\(folderHolding(pins))"
      guard (pins as NSString).lastPathComponent == "Package.resolved",
        text.contains("\"git@") || text.contains("\"ssh://"),
        FileManager.default.fileExists(atPath: "\(package)/Package.swift")
      else { continue }
      let asking = "\(checkout)-packages"
      defer { try? FileManager.default.removeItem(atPath: asking) }
      try FileManager.default.createDirectory(atPath: asking, withIntermediateDirectories: false)
      for (name, text) in [
        (
          "Package.swift",
          "// swift-tools-version: 5.10\nimport PackageDescription\nlet package = Package(name: \"asking\")\n"
        ), ("Package.resolved", text),
      ] {
        try text.write(toFile: "\(asking)/\(name)", atomically: true, encoding: .utf8)
      }
      let configuration = ".swiftpm/configuration"
      if FileManager.default.fileExists(atPath: "\(package)/\(configuration)") {
        try FileManager.default.createDirectory(
          atPath: "\(asking)/.swiftpm", withIntermediateDirectories: false)
        try FileManager.default.copyItem(
          atPath: "\(package)/\(configuration)", toPath: "\(asking)/\(configuration)")
      }
      try passing(
        [
          "swift", "package", "--package-path", asking, "--cache-path", downloads,
          "--force-resolved-versions", "resolve",
        ],
        fix:
          "the packages of \(pins) are fetched on this machine, as one is read by ssh and no key goes into the "
          + "container: this user's key needs to read it")
      say(.passed("gate: fetched the packages of \(pins) for the container, as one is read by ssh"))
    }
  }

  /// Docker would make the place it mounts at as root.
  func makePlace(for read: ReadPlace) throws {
    let place = "\(checkout)/\(read.path)"
    var isFolder: ObjCBool = false
    _ = unsafe FileManager.default.fileExists(
      atPath: "\(read.from)/\(read.path)", isDirectory: &isFolder)
    let folder = isFolder.boolValue ? place : folderHolding(place)
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    if !isFolder.boolValue { try Data().write(to: URL(fileURLWithPath: place)) }
  }
}

/// The words as they are typed in a shell to run `program`, the file of this one, again: a pass is of the program that
/// gave it, by its bytes, so where `one-gate` on the PATH is another file, as beside a build of a checkout, or none, the
/// file is named by its whole path.
func typedToRunThisAgain(
  _ words: [String], program: String,
  path: String = environmentOfTheGate["PATH"] ?? pathWhereNoneIsSet,
  in folder: String = folderOfTheGate
) -> String {
  let found = findExecutable(
    "one-gate", on: path, in: folder)
  let isThis =
    found.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
    == URL(fileURLWithPath: program).resolvingSymlinksInPath().path
  return typedInAShell([isThis ? "one-gate" : program] + words)
}

/// What is typed to note the pass of the program at `program`.
func typedToNoteThePass(by program: String) -> String {
  typedToRunThisAgain(["test", "--all", "--note"], program: program)
}

/// This program's file, refused where it reads Swift's libraries from this machine, whose paths no container has.
@discardableResult
func ownProgramForTheContainer() throws -> String {
  let program = try ownProgram()
  // to its end by a handle: a file of /proc has no size, and String(contentsOfFile:) takes its first page for the whole,
  // which names none of the libraries
  let maps = try FileHandle(forReadingFrom: URL(fileURLWithPath: "/proc/self/maps"))
  defer { try? maps.close() }
  let mapped = String(decoding: try maps.readToEnd() ?? Data(), as: UTF8.self)
  if let why = refusalOfSwiftsLibraries(mapped: mapped, by: program) { throw Refused(why) }
  return program
}

/// `mapped` is the text of /proc/self/maps, which names each file the process runs from.
func refusalOfSwiftsLibraries(mapped: String, by program: String) -> String? {
  guard
    let library = mapped.split(separator: "\n").lazy
      .compactMap({ $0.split(separator: " ").last }).first(where: {
        $0.hasSuffix("/libswiftCore.so")
      })
  else { return nil }
  return
    "\(program) reads Swift's libraries from this machine (\(library)), and the full run on Linux copies it into a "
    + "container that has none there: build OneGate's one-gate product with --build-system native "
    + "--static-swift-stdlib and run that one"
}

/// Refuses an instruction of `containerFile` that copies a file of the repository, as the image is built from no file
/// beside it: an image is of packages, and the run's files reach the container as they are. One from another image, an
/// address or the Dockerfile's own text stands.
func refuseCopiesIntoTheImage(_ text: String) throws(Refused) {
  let copies = instructions(ofADockerfile: text).filter { _, instruction in
    let words = instruction.split(whereSeparator: \.isWhitespace)
    guard let first = words.first?.uppercased(), ["COPY", "ADD"].contains(first) else {
      return false
    }
    return !words.contains {
      $0.hasPrefix("--from=") || $0.contains("://") || $0.hasPrefix("git@") || $0.hasPrefix("<<")
    }
  }
  guard copies.isEmpty else {
    throw Refused(
      copies.map { "\(containerFile):\($0.line): \($0.text)" }.joined(separator: "\n")
        + "\nthe image is built from no file of the repository, so there is nothing to copy: take each out, as every "
        + "step runs in the repository's files, and have the step that needs the file put it in place"
    )
  }
}

/// A word as docker reads it, its quotes taken out: a \ quotes any character outside quotes, in double quotes a ", a $, a
/// ` or a \ alone, and nothing in single quotes, where it stands for itself.
private func withoutItsQuotes(_ word: Substring) -> String {
  word.replacing(#/'([^']*)'|"((?:\\.|[^"\\])*)"|\\(.)/#) { quoted in
    if let single = quoted.output.1 { return String(single) }
    if let double = quoted.output.2 {
      return double.replacing(#/\\(["$`\\])/#) { String($0.output.1) }.description
    }
    return quoted.output.3.map(String.init) ?? ""
  }.description
}

/// Each instruction with the line it starts on: lines that a \ joins are one, and the comments' are none, nor are those
/// of its here-documents, which start after the last line joined. As docker reads it, a word that begins with << starts
/// one, and a text in quotes is one word with what it touches. Docker refuses a here-document that no line ends.
private func instructions(ofADockerfile text: String) -> [(line: Int, text: String)] {
  var found: [(line: Int, text: String)] = []
  var joined = false
  // one of Windows' line ends is one Character, which is no "\n"
  let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
  var next = 0
  while next < lines.count {
    let line = lines[next].trimmingCharacters(in: .whitespaces)
    next += 1
    if line.isEmpty || line.hasPrefix("#") { continue }
    let goesOn = line.hasSuffix("\\")
    let words = goesOn ? String(line.dropLast()) : line
    if joined, let last = found.indices.last {
      found[last].text += " \(words)"
    } else {
      found.append((next, words))
    }
    joined = goesOn
    guard !joined, let last = found.last?.text,
      last.prefixMatch(of: #/(?:ONBUILD\s+)?(?:RUN|COPY|ADD)\s/#.ignoresCase()) != nil
    else { continue }
    for word in last.matches(of: #/(?:"(?:\\.|[^"\\])*"|'[^']*'|\\.|[^\s"'\\])+/#) {
      guard let start = word.output.wholeMatch(of: #/\d*<<(-?)([^<]+)/#) else { continue }
      let name = withoutItsQuotes(start.output.2)
      let end = lines[next...].firstIndex {
        (start.output.1.isEmpty ? $0 : $0.drop { $0 == "\t" }) == name
      }
      if let end { next = end + 1 }
    }
  }
  return found
}

/// A `FROM` of a Dockerfile that names an image, and no earlier stage of the file.
private struct ImageNamed {
  let line: Int
  let text: String
  /// The tag of Swift's own image, empty where the `FROM` gives none; nil where the image is another.
  let tagOfSwifts: String?
  /// Whether the image is Swift's own by a full version or by a digest, which move to no other Swift; where a digest stands
  /// docker goes by it alone, whatever the tag before it says. The one answer
  /// `refuseASwiftImageThatMoves` and `whatFixesNoSwift` go by. A digest of another image is no such answer, as a `RUN` on
  /// it may install the newest Swift, and neither is a digest or a version that an `ARG` gives.
  let fixesItsSwift: Bool

  init(line: Int, text: String, image: Substring) {
    self.line = line
    self.text = text
    let named = image.wholeMatch(
      of: /(?:(?:docker\.io\/)?library\/|docker\.io\/)?swift(?::([^@]*))?(@.+)?/)
    tagOfSwifts = named.map { String($0.output.1 ?? "") }
    fixesItsSwift =
      named.map {
        if let digest = $0.output.2 { return digest.wholeMatch(of: /@[a-z0-9]+:[0-9a-f]+/) != nil }
        return $0.output.1?.contains(/^[0-9]+\.[0-9]+\.[0-9]+(-|$)/) == true
      } ?? false
  }
}

/// Each `FROM` of an image, and the one that the last stage, which docker makes the image of, comes from through the
/// names of earlier stages; nil where the text has no `FROM`, which docker refuses.
private func imagesNamed(inADockerfile text: String) -> (
  all: [ImageNamed], ofTheLastStage: ImageNamed?
) {
  var all: [ImageNamed] = []
  var last: ImageNamed?
  // docker takes the name of a stage in any case
  var stages: [String: ImageNamed] = [:]
  for (line, instruction) in instructions(ofADockerfile: text) {
    let words = instruction.split(whereSeparator: \.isWhitespace)
    guard words.first?.uppercased() == "FROM" else { continue }
    let given = words.dropFirst().drop { $0.hasPrefix("--") }
    guard let image = given.first else { continue }
    let from: ImageNamed
    if let stage = stages[image.lowercased()] {
      from = stage
    } else {
      from = ImageNamed(line: line, text: instruction, image: image)
      all.append(from)
    }
    last = from
    let named = given.dropFirst()
    if named.first?.uppercased() == "AS", let name = named.dropFirst().first {
      stages[name.lowercased()] = from
    }
  }
  return (all, last)
}

/// The line of `containerFile` that leaves open which Swift its image has, as `one-gate.Dockerfile:1: FROM debian:13`: the
/// `FROM` its last stage comes from, where that is not Swift's own image by a full version or a digest. nil where it is,
/// so that a pass of these files is of the Swift that a run now would have.
func whatFixesNoSwift(repository: String) throws -> String? {
  let text = try String(contentsOfFile: "\(repository)/\(containerFile)", encoding: .utf8)
  guard let image = imagesNamed(inADockerfile: text).ofTheLastStage else {
    return "\(containerFile), which has no FROM,"
  }
  return image.fixesItsSwift ? nil : "\(containerFile):\(image.line): \(image.text)"
}

/// What `whatFixesNoSwift` answers, where it bears on a whole run of this machine: nil on a system whose run is in no
/// container, and where the file is not there, without which no whole run here passes.
func whatLeavesTheSwiftOpenHere(repository: String) throws -> String? {
  guard GateSystem.current == .linux,
    FileManager.default.fileExists(atPath: "\(repository)/\(containerFile)")
  else { return nil }
  return try whatFixesNoSwift(repository: repository)
}

/// Nil where the repository has no such file; one that is there and cannot be read is an error, as no rule would hold it.
private func textOfTheContainerFile(repository: String) throws(NotRead) -> String? {
  do throws(NotRead) {
    return String(decoding: try bytes(ofFile: "\(repository)/\(containerFile)"), as: UTF8.self)
  } catch {
    if error.isGone { return nil }
    throw error
  }
}

/// Refuses a `FROM` of Swift's image whose tag names no full version, or whose digest an `ARG` gives: the image it names moves to another Swift, while
/// the files that name it stay as they are, and what mends it is known. `on` is the Swift of this machine, as `toolchain`
/// answers it.
func refuseASwiftImageThatMoves(
  repository: String, swift on: () throws -> String = { try toolchain() }
) throws {
  guard let text = try textOfTheContainerFile(repository: repository) else { return }
  let moving = imagesNamed(inADockerfile: text).all.compactMap {
    image in
    image.fixesItsSwift ? nil : image.tagOfSwifts.map { (image.line, image.text, $0) }
  }
  if moving.isEmpty { return }
  let version = fullVersion(ofSwift: try on())
  let fixes = moving.map { line, text, tag in
    // what stands after the version, the system the image is made of
    let system = tag.firstIndex(of: "-").map { String(tag[$0...]) } ?? ""
    return
      "\(containerFile):\(line): \(text): write swift:\(version)\(system.isEmpty ? "-trixie" : system)"
  }
  throw Refused(
    fixes.joined(separator: "\n")
      + "\na tag that names no full version (6.4, latest), and a digest that is not written there itself, as one that an ARG "
      + "gives, move to another Swift, of which a pass recorded for these files says nothing: the version to write is this machine's, where its Swift is a release, and another "
      + "full version may be written in its place"
  )
}

/// Before a full run meets it, which is long after the other mistakes of the files are told.
func refuseADockerfileThatCopies(repository: String) throws {
  guard let text = try textOfTheContainerFile(repository: repository) else { return }
  try refuseCopiesIntoTheImage(text)
}

/// Built from no file of the repository. Every line of it is run, as on a machine that never built it: a layer kept would hold the packages of the day it was made.
private func builtImage(of checkout: String, in folder: String, say: (Line) -> Void) throws
  -> String
{
  let began = ContinuousClock.now
  let context = "\(folder)/context"
  try refuseCopiesIntoTheImage(
    try String(contentsOfFile: "\(checkout)/\(containerFile)", encoding: .utf8))
  try FileManager.default.createDirectory(atPath: context, withIntermediateDirectories: true)
  // a build takes minutes and prints nothing until it ends, so what it does is said before
  say(
    .passed(
      "gate: building the container's image from \(containerFile), every line of it run anew; its output is shown if "
        + "it fails"))
  // plain, and not quiet, which drops what the failing line printed: the id comes from the file iidfile names
  try passing(
    [
      "docker", "build", "--progress=plain", "--pull", "--no-cache", "--label",
      "\(ownerLabel)=\(try MakerOfAThing.thisProcess().text)", "--iidfile", imageFile(in: folder),
      "--file",
      "\(checkout)/\(containerFile)", context,
    ],
    // docker's own mark of the line that failed and of the build's end, beside the marks of a program in a RUN
    marks: failureMarks + ["ERROR:"],
    fix:
      "the image of the gate's container is not built from \(containerFile), so no step ran: mend that file"
  )
  guard let image = try imageMade(in: folder) else {
    throw Refused(
      "docker build ended with 0 and wrote no image's id to \(imageFile(in: folder)), which its --iidfile names, so no step "
        + "ran. No fix is known, as docker's own build writes it always: look at docker version, which tells whether another "
        + "program answers to that name, and at df -h \(containersFolder)")
  }
  say(
    .passed(
      "gate: the container's image is built from \(containerFile) (\(seconds(since: began))s)"))
  return image
}

/// Answers whether it is gone, and says why it is not: a run passed or failed all the same.
@discardableResult
private func removeRunsFolder(_ folder: String, say: (Line) -> Void) -> Bool {
  if !FileManager.default.fileExists(atPath: folder) { return true }
  do {
    try removeFolderWithRightsTaken(folder)
    tellOfTheEnd(deleted: "the folder \(folder)")
    return true
  } catch {
    say(.failed("gate: \(folder) of a container's run cannot be deleted: \(error)"))
    return false
  }
}

/// How long a booted container's systemd has to give its root cgroup the controllers and start the user's manager.
private let systemdStartsWithin = 60

/// `isLeft` by the label `ownerLabel` of a container or an image: one that names no process is said, as no run ever deletes
/// that thing.
private func isLeft(
  _ thing: String, byItsLabel maker: Substring, deletedBy command: String, say: (Line) -> Void
) -> Bool {
  if MakerOfAThing(maker) != nil { return isLeft(thing, by: maker, say: say) }
  say(
    .failed(
      "gate: \(thing) stays, as its label \(ownerLabel) names no process that made it, but \"\(maker)\": \(command) deletes "
        + "it once no gate runs"))
  return false
}

/// A run the kernel killed deletes neither its container, its image nor its folder.
func removeWhatEndedRunsLeft(say: (Line) -> Void) throws {
  let listed = try answer([
    "docker", "ps", "--all", "--filter", "label=\(ownerLabel)", "--format",
    "{{.Names}} {{.Label \"\(ownerLabel)\"}}",
  ])
  for line in listed.split(separator: "\n") {
    let words = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
    guard
      isLeft(
        "the container \(words[0])", byItsLabel: words.dropFirst().first ?? "",
        deletedBy: "docker rm --force --volumes \(words[0])", say: say)
    else { continue }
    // another run may have deleted it meanwhile
    let (end, said) = try attemptInOneLog([
      "docker", "rm", "--force", "--volumes", String(words[0]),
    ])
    say(
      end == .exited(0)
        ? .passed("gate: deleted the container \(words[0]), whose run is gone")
        : .failed(
          "gate: the container \(words[0]), whose run is gone, is not deleted: \(said)"))
  }
  // a run's image has no tag, and docker names none such unless it is asked for all, since version 29. All are also those
  // that another image was made from, and an image made from a run's has its label and goes as that does
  let images = try answer([
    "docker", "images", "--all", "--quiet", "--no-trunc", "--filter", "label=\(ownerLabel)",
  ])
  for image in Set(images.split(separator: "\n").map(String.init)) {
    let (asked, owner, errors) = try attempt([
      "docker", "image", "inspect", "--format", "{{index .Config.Labels \"\(ownerLabel)\"}}", image,
    ])
    guard asked == .exited(0) else {
      // another run may have deleted it meanwhile
      if errors.localizedCaseInsensitiveContains("no such image") { continue }
      say(
        .failed(
          "gate: the image \(image) stays, as docker did not say which run made it: \(errors.isEmpty ? "it ended with \(asked.whatHappened)" : errors): docker rmi "
            + "\(image) deletes it once no gate runs"))
      continue
    }
    guard
      isLeft(
        "the image \(image)", byItsLabel: owner[...], deletedBy: "docker rmi \(image)", say: say)
    else { continue }
    let (end, said) = try attemptInOneLog(["docker", "rmi", image])
    if end == .exited(0) {
      say(.passed("gate: deleted the image \(image), whose run is gone"))
    } else if said.localizedCaseInsensitiveContains("no such image") {
      // another run deleted it meanwhile, or docker did, with the last image that was made from it
      continue
    } else if said.contains("conflict: unable to delete") {
      say(
        .passed(
          "gate: the image \(image), whose run is gone, stays while a container or another image uses it, and there is "
            + "nothing to mend: a run of one-gate test --all after that deletes it: \(said)"
        ))
    } else {
      say(
        .failed("gate: the image \(image), whose run is gone, is not deleted: \(said)"))
    }
  }
  for name in try namesIfThere(inFolder: containersFolder) ?? []
  where interruptingSignal == nil
    && isLeft(
      "\(containersFolder)/\(name)", by: name.split(separator: "-").dropFirst().first, say: say)
  {
    if removeRunsFolder("\(containersFolder)/\(name)", say: say) {
      say(.passed("gate: deleted \(containersFolder)/\(name), whose run is gone"))
    }
  }
  // the deletion of a folder throws for no signal, and what follows makes the run's own before it starts a program
  try refuseIfInterrupted()
}
