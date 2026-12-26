import Foundation

/// How a traced run ended, in a file beside the steps' own once its last part did: what `runParts` says ended it.
struct TracedEnd: Codable {
  let ends: [String]
  /// The checks and steps whose time the run could not note, each as `<part>/<name>`: what they opened is not judged.
  var notNoted: [String] = []

  private static func file(beside steps: String) -> String { "\(steps).end" }

  func write(beside steps: String) throws {
    try JSONEncoder().encode(self).write(
      to: URL(fileURLWithPath: Self.file(beside: steps)), options: .atomic)
  }

  /// How a refusal's end begins: no step after it ran.
  static let refused = "refused: "

  /// A traced run refused before its parts ended: the refusal, on one line, is its end, which one-gate reads names.
  static func write(refusal error: any Error, beside steps: String, say: (Line) -> Void) {
    let line = onOneLineWithoutKeys("\(error)")
    do {
      try TracedEnd(ends: ["\(refused)\(line)"]).write(beside: steps)
    } catch {
      say(.failed("gate: the traced run's end is not written beside \(steps): \(error)"))
    }
  }

  static func read(beside steps: String) throws -> TracedEnd? {
    guard let data = try bytesIfThere(ofFile: file(beside: steps)) else { return nil }
    return try JSONDecoder().decode(TracedEnd.self, from: data)
  }
}

/// The exit status of a command that could not judge and found nothing wrong: `one-gate reads` with no strace or in a
/// process that is traced already, or a run that ended before its last step; `one-gate private-names` when GitHub gave no list.
let notJudged: Int32 = 69

struct NotJudged: Error, CustomStringConvertible {
  let description: String
}

/// Every step's reads were held against what it opened, and some miss a file: a look that judged, as one that found
/// nothing did.
struct ReadsMissAFile: Error, CustomStringConvertible {
  let description: String
}

/// What a traced run's log says was done at a time: a file opened to be read, or a program of Swift's tests started.
struct Opened: Equatable {
  enum What: Equatable {
    case file(String)
    /// The test target whose tests it ran, and the folder of its package.
    case tests(of: String, package: String)
    /// The one program the native build system makes of every test target of the package in a folder, and the words it
    /// was given, which choose among them.
    case bundle(package: String, words: [String])
  }
  let at: Double
  let what: What
}

/// swift test starts the runner of every test target, to list its tests and to run them, with the words it was given
/// itself: the target's tests ran where no `--filter` chose others. With `--build-system native` it starts one bundle of
/// them all.
func testsRun(by program: String, with given: () -> ArraySlice<String>) -> Opened.What? {
  let mark = "-test-runner"
  let isABundle = program.hasSuffix("PackageTests.xctest")
  guard isABundle || program.hasSuffix(mark), let build = program.range(of: "/.build/")
  else { return nil }
  let words = given()
  guard !words.contains("--dump-tests-json"), !words.contains("--list-tests") else { return nil }
  let package = String(program[..<build.lowerBound])
  if isABundle { return .bundle(package: package, words: Array(words)) }
  let target = String((program as NSString).lastPathComponent.dropLast(mark.count))
  return choose(target, Array(words)) ? .tests(of: target, package: package) : nil
}

/// Whether the words given to swift test leave the tests of `target` among those it runs. A filter that names no target
/// chooses tests this cannot tell the target of, and is left.
func choose(_ target: String, _ words: [String]) -> Bool {
  func names(_ flag: String) -> [Bool] {
    let after = zip(words, words.dropFirst()).filter { $0.0 == flag }.map(\.1)
    let joined = words.filter { $0.hasPrefix("\(flag)=") }.map {
      String($0.dropFirst(flag.count + 1))
    }
    return (after + joined).map { text in
      guard let pattern = try? Regex(text) else { return false }
      // a pattern without the dot too, `^AppTests`, but not one an empty text matches
      return (try? pattern.firstMatch(in: "\(target).")) != nil
        && (try? pattern.firstMatch(in: "")) == nil
    }
  }
  let chosen = names("--filter")
  return (chosen.isEmpty || chosen.contains(true)) && !names("--skip").contains(true)
}

/// strace writes what is not printable ASCII as `\345`, but five control characters as C does (`\t`), and a quote and a
/// backslash after a backslash.
func unescaped(_ text: ArraySlice<UInt8>) -> String {
  let controls: [UInt8: UInt8] = [
    UInt8(ascii: "t"): 9, UInt8(ascii: "n"): 10, UInt8(ascii: "v"): 11, UInt8(ascii: "f"): 12,
    UInt8(ascii: "r"): 13,
  ]
  var bytes: [UInt8] = []
  var rest = text
  while let byte = rest.popFirst() {
    guard byte == UInt8(ascii: "\\"), let next = rest.first else {
      bytes.append(byte)
      continue
    }
    let digits = rest.prefix(3).prefix { (UInt8(ascii: "0")...UInt8(ascii: "7")).contains($0) }
    if let octal = UInt8(String(decoding: digits, as: UTF8.self), radix: 8) {
      bytes.append(octal)
      rest = rest.dropFirst(digits.count)
    } else {
      bytes.append(controls[next] ?? next)
      rest = rest.dropFirst()
    }
  }
  return String(decoding: bytes, as: UTF8.self)
}

/// A path as strace writes it.
func asStraceWrites(_ path: String) -> String {
  path.utf8.map { byte in
    byte < 0x80 ? String(UnicodeScalar(byte)) : "\\" + String(byte, radix: 8)
  }.joined()
}

/// Whether `asStraceWrites` holds for a path: strace puts a backslash before a quote and a backslash and writes a control
/// character as an escape, and `<` and `>` stand around a path in its log. By scalars, as one with a combining mark after
/// it is no such Character.
func isWrittenAsItIs(_ path: String) -> Bool {
  !path.unicodeScalars.contains {
    $0.value < 0x20 || $0.value == 0x7f || "\"\\<>".unicodeScalars.contains($0)
  }
}

/// Finds the files each step opened, or ran the tests built of, that its reads do not name. It is given what was opened one
/// after another, as often as it was, and holds of all that each step's files of `files`, each once.
struct FilesNotInReads {
  private struct Judged {
    let step: StepRan
    let reads: [String]
    var seen: Set<String> = []
    var missed: [String: String?] = [:]
  }

  private var judged: [Judged]
  private let files: Set<String>
  /// The repository's folder, with a slash.
  private let root: String
  private let built: (_ target: String, _ package: String) throws -> [String]
  private let testTargets: (_ package: String) throws -> [String]

  init(
    _ steps: [StepRan], files: Set<String>, root: String,
    built: @escaping (_ target: String, _ package: String) throws -> [String],
    testTargets: @escaping (_ package: String) throws -> [String]
  ) {
    judged = steps.compactMap { step in step.reads.map { Judged(step: step, reads: $0) } }
    self.files = files
    self.root = "\(root)/"
    self.built = built
    self.testTargets = testTargets
  }

  /// By step, each file with the test target it is built into, nil for one opened.
  var found: [(step: StepRan, files: [String: String?])] {
    judged.filter { !$0.missed.isEmpty }.map { ($0.step, $0.missed) }
  }

  mutating func see(_ one: Opened) throws {
    for index in judged.indices
    where one.at >= judged[index].step.began && one.at <= judged[index].step.ended {
      switch one.what {
      case .file(let path):
        if path.hasPrefix(root) {
          see(String(Substring(path.utf8.dropFirst(root.utf8.count))), in: nil, by: index)
        }
      case .tests(let target, let package):
        for file in try built(target, package) { see(file, in: target, by: index) }
      case .bundle(let package, let words):
        for target in try testTargets(package) where choose(target, words) {
          for file in try built(target, package) { see(file, in: target, by: index) }
        }
      }
    }
  }

  private mutating func see(_ file: String, in target: String?, by index: Int) {
    // git opens .gitignore and its like for itself
    if files.contains(file), judged[index].seen.insert(file).inserted,
      !(file as NSString).lastPathComponent.hasPrefix(".git"),
      !judged[index].reads.contains(where: { isInside(file, folder: $0) })
    {
      judged[index].missed[file] = .some(target)
    }
  }
}

/// The repository's files that a Swift test target is built of: its own, those of each target it links, through the
/// packages it takes by a path too, and their manifests. None of a package whose folder is gone: the run made it and
/// built it, so each file of the repository it is built of is in the log as one its build opened.
final class BuiltOf: ~Sendable {
  private let root: String
  private let files: [String]
  private var packages: [String: SwiftPackage] = [:]
  private var answers: [String: [String]] = [:]

  init(root: String, files: [String]) {
    self.root = root
    self.files = files
  }

  func files(ofTests target: String, inPackage folder: String) throws -> [String] {
    let key = "\(folder)\n\(target)"
    if let known = answers[key] { return known }
    guard FileManager.default.fileExists(atPath: folder) else { return [] }
    var paths: Set<String> = []
    var seen: Set<String> = []
    try follow(target, in: folder, paths: &paths, seen: &seen)
    // a target's folder may be its package's own, and that the repository's
    let found = files.filter { file in paths.contains { isInside("\(root)/\(file)", folder: $0) } }
    answers[key] = found
    return found
  }

  func testTargets(ofPackage folder: String) throws -> [String] {
    guard FileManager.default.fileExists(atPath: folder) else { return [] }
    return try described(folder).targets.filter { $0.type == "test" }.map(\.c99name)
  }

  private func follow(
    _ target: String, in folder: String, paths: inout Set<String>, seen: inout Set<String>
  ) throws {
    guard seen.insert("\(folder)\n\(target)").inserted else { return }
    let package = try described(folder)
    // a test target is named as C writes it, by its runner and testTargets; a target it depends on by its name
    guard let target = package.targets.first(where: { $0.name == target || $0.c99name == target })
    else { return }
    paths.insert("\(package.path)/Package.swift")
    paths.insert("/\(pathAsGitListsIt(package.path, target.path))")
    for name in target.targetDependencies ?? [] {
      try follow(name, in: folder, paths: &paths, seen: &seen)
    }
    for name in target.productDependencies ?? [] {
      for local in package.dependencies.compactMap({ $0.type == "fileSystem" ? $0.path : nil }) {
        for product in try described(local).products where product.name == name {
          for linked in product.targets {
            try follow(linked, in: local, paths: &paths, seen: &seen)
          }
        }
      }
    }
  }

  private func described(_ folder: String) throws -> SwiftPackage {
    if let known = packages[folder] { return known }
    // a step's tests are built with the traits that are on by default
    let answered = try SwiftPackage.described(in: folder, withEveryTrait: false)
    packages[folder] = answered
    return answered
  }
}

private let readsRunOnLinux = Refused(
  "one-gate reads runs the steps under strace, which macOS has not: run it on Linux; a step that runs on macOS alone is "
    + "held by one-gate test --all")

/// The checkout's root by its real path, where this process can start a strace whose log can be read of that path: none
/// traces it already, and the machine has strace.
func rootStraceCanTrace(in repository: Repository) throws -> String {
  #if os(macOS)
    throw readsRunOnLinux
  #else
    // first, as a strace that is installed would not start either
    if let tracer = try tracerOfThisProcess() {
      throw NotJudged(
        description:
          "one-gate reads ran no step: this process is traced by \(tracer), and a process has one tracer only, so the "
          + "strace it runs the steps under cannot start. Run one-gate reads outside of that, where nothing traces it: a "
          + "step of a gate does not run it, as one-gate reads traces every step itself")
    }
    let (end, said): (End, String)
    do { (end, said) = try attemptInOneLog(["strace", "--version"]) } catch let refused as Refused
      where refused.notOnThePath != nil
    {
      try refuseIfInterrupted()
      throw NotJudged(
        description: "one-gate reads needs strace on the PATH: sudo apt-get install strace")
    }
    guard end == .exited(0) else {
      throw NotJudged(
        description:
          "one-gate reads runs the steps under strace, and strace --version ended with \(end.whatHappened), so it ran no step: mend the "
          + "strace that command -v strace names, as what it printed says: \(why(said))")
    }
    let root = try answer(["realpath", repository.root])
    if !isWrittenAsItIs(root) {
      throw NotJudged(
        description:
          "strace's log writes the path \(root) in a way this does not read, as it holds one of \" \\ < > or a control "
          + "character, as a line's end is: run one-gate reads in a clone at another path")
    }
    return root
  #endif
}

/// Has git's index tell by the times of the files that each is as the index has it, where it is. A git that a step runs,
/// `git status` as SwiftPM does too, opens a file whole where they do not decide: where the file was written no earlier than
/// the index, by whole seconds, as those of a new clone are, or where its times are others than the index holds. Such an open
/// would be told as one of the step's, though no change of the file changes what the step does. Of a process of git's none is
/// left out instead, as `git grep` and `git hash-object` open a file for what it holds. What is still opened so is a file
/// changed and not staged, one that a step writes, and one whose time is yet to come.
func refreshTheIndex(of repository: Repository) throws {
  // until each file written before this is of an earlier second than the index is then; a file's time may lag the clock's by
  // a tick of the kernel's
  let now = Date().timeIntervalSince1970
  Thread.sleep(forTimeInterval: now.rounded(.down) + 1.05 - now)
  // no hook of the user's is run for it (post-index-change). With -q a file that is changed is no error, and git says
  // nothing of why it cannot write the index either
  do {
    try repository.read([
      "-c", "core.hooksPath=/dev/null", "update-index", "-q", "--unmerged", "--refresh",
    ])
  } catch {
    try refuseIfInterrupted()
    throw NotJudged(
      description:
        "one-gate reads ran no step, as git could not write its index, and would open files for it that no step reads: git "
        + "update-index --refresh in \(repository.root) says why. Where it is a file index.lock, run one-gate reads again "
        + "once the git that works there has ended, or, where none does, delete that file, which one that was killed left: "
        + "\(error)")
  }
}

/// `one-gate reads`: runs every check and step once more under strace and refuses a step, or a check that has
/// `"reads"`, that opened a file, or ran tests built of one, that its reads do not name, as `one-gate test` would skip
/// it when that file alone changed. `words` are none or `--give-way`; `program` is the file of this one.
///
/// What a run that is not traced has made in the checkout before its first step is made here, outside of the trace
/// (`prepareTheCheckout`), so this process holds the checkout from before that until the traced gate has ended.
func refuseReadsThatMissAFile(
  words: [String], program: String, repository folder: String, frozen: Set<String>,
  say: (Line) -> Void
) throws -> Int32 {
  #if os(macOS)
    throw readsRunOnLinux
  #else
    let repository = try Repository(holding: folder)
    let root = try rootStraceCanTrace(in: repository)
    say(
      .passed(
        "gate: every check and step of the gate that Linux runs is run now, under strace, whatever "
          + "passed; \(try saidOfTheLastRunThatPassed(in: repository))"))
    try holdTheCheckout(
      repository.root, givingWay: words.contains("--give-way"), say: { say($0) })
    try prepareTheCheckout(of: repository, frozen: frozen)
    // before the run, as what a step writes is no file its reads could name, and before the traced gate links the paths
    // of LABEL one-gate.reads a worktree lacks (linkReadsTheWorktreeLacks), as a link is a file to git where a folder's
    // pattern (data/) ignores the folder alone
    let files = try repository.files()
    try refreshTheIndex(of: repository)
    return try inFolder { scratch in
      let log = "\(scratch)/opened"
      let noted = "\(scratch)/steps"
      try createIfMissing(noted)
      // the traced gate says there what it does, for one that waits for the checkout and for a signal's lines; strace gives
      // it the variables, and goes without them itself
      let place = "\(scratch)/what-the-gate-does"
      let variables = [
        "\(holdsTheCheckoutVariable)=\(try HolderForATry().value)", "\(placeVariable)=\(place)",
      ]
      let (end, ended) = try during("the traced run of the gate", inside: place) {
        try endOfTheTraced(
          try straceKeeping(in: log, theFilesOf: root, scratch: scratch)
            + variables.flatMap { ["-E", $0] }
            + [program, "test", "--all", "\(Run.stepsTo)\(noted)"] + words, in: repository.root,
          noted: noted, say: say)
      }
      if end == .exited(128 + SIGTERM) { return 128 + SIGTERM }
      // before the steps' file is read, which may end in half a line then
      if let notNoted = ended?.notNoted, !notNoted.isEmpty {
        throw NotJudged(
          description:
            "the traced run could not note when \(notNoted.joined(separator: " ")) ran, so what each opened is told apart from "
            + "nothing else and no reads are judged: the lines above say why; mend that (a disk that is full, as the run's "
            + "temporary folder is on it) and run one-gate reads again")
      }
      let steps = try StepsNoted.read(noted)
      guard !steps.isEmpty else {
        // its own end first, as the last line is what a program that keeps the end alone has of it
        let own = ended.flatMap { $0.ends.isEmpty ? nil : " (\($0.ends.joined(separator: "; ")))" }
        throw NotJudged(
          description:
            "the run ended with \(end.whatHappened)\(own ?? "") before any test step ran, so no reads are judged: the lines above say "
            + "why, and one-gate test --all says whether it ends so untraced")
      }
      let size = try FileManager.default.attributesOfItem(atPath: log)[.size] as? Int ?? 0
      let began = ContinuousClock.now
      say(
        .passed(
          "gate: the steps have run, and strace's log of \(size / 1_000_000) MB is read now"
        ))
      let built = BuiltOf(root: root, files: files)
      var notInReads = FilesNotInReads(
        steps, files: Set(files), root: root,
        built: { try built.files(ofTests: $0, inPackage: $1) },
        testTargets: { try built.testTargets(ofPackage: $0) })
      try eachOpened(inLog: log) { try notInReads.see($0) }
      let found = notInReads.found
      let judged = saidOfTheJudged(steps.filter { $0.reads != nil })
      say(.passed("gate: the log is read (\(seconds(since: began))s)"))
      let stopped =
        ended.map {
          $0.ends.filter { $0.hasPrefix("stopped at ") || $0.hasPrefix(TracedEnd.refused) }
        }
        ?? ["ended with \(end.whatHappened)"]
      if let ended, !ended.ends.isEmpty {
        say(
          .passed(
            "gate: the traced run \(ended.ends.joined(separator: "; ")), which is no failure of the gate, as some programs "
              + "end otherwise when they are traced: a step that failed may open more than is told here"
          ))
      }
      for (step, missed) in found {
        let shown = missed.sorted { $0.key < $1.key }.prefix(20).map { file, target in
          target.map { "  \(file), which the tests of \($0) are built of" }
            ?? "  \(file), which it opened"
        }
        let more = missed.count > shown.count ? "\n  and \(missed.count - shown.count) more" : ""
        say(
          .failed(
            "\(step.part)/\(step.step) reads files its reads do not name:\n\(shown.joined(separator: "\n"))\(more)"
          ))
      }
      guard found.isEmpty else {
        throw ReadsMissAFile(
          description:
            "one-gate test skips each step above when only such a file changed, and a check's part by what its checks and "
            + "steps name, each of them the files it opens itself: add the file, or the folder it is in, to its reads; "
            + (try placesOfTheSteps(found.map(\.0), repository: repository)))
      }
      if !stopped.isEmpty {
        throw NotJudged(
          description:
            "the traced run \(stopped.joined(separator: "; ")), so no step after it ran or is judged; the \(judged) before "
            + "it opened no file that their reads do not name: the lines above say why it ended")
      }
      say(.passed("gate: \(judged) opened no file that their reads do not name"))
      return 0
    }
  #endif
}

/// How many steps, and checks that have `"reads"`, were judged.
private func saidOfTheJudged(_ judged: [StepRan]) -> String {
  let checks = judged.filter(\.isACheck).count
  return (checks == 0 ? "" : "\(checks) checks and ") + "\(judged.count - checks) test steps"
}

/// Where `one-gate.json` says each step's reads, and each check's.
private func placesOfTheSteps(_ steps: [StepRan], repository: Repository) throws -> String {
  let described = try descriptionOfTheGate(in: repository.root, asked: [])
  return "they stand at "
    + steps.compactMap { ran in
      described.parts.first { $0.name == ran.part }
        .flatMap { part in (part.checks + part.steps).first { $0.name == ran.step } }
        .map { "\(descriptionFile):\($0.line) (\(ran.part)/\(ran.step))" }
    }.joined(separator: ", ")
}

#if !os(macOS)
  /// Makes what the steps of a run that is not traced find in the checkout: the packages of its locks, which that run's look
  /// at the standard installs. Where that fails no step ran, so nothing is judged.
  private func prepareTheCheckout(of repository: Repository, frozen: Set<String>) throws {
    do {
      try installPackagesOfTheLocks(repository: repository.root, frozen: frozen)
    } catch {
      try refuseIfInterrupted()
      throw NotJudged(
        description:
          "one-gate reads ran no step, as the packages its steps may run are not there: \(error)")
    }
  }

  /// The end of strace, or the traced gate's own once it is written: strace waits for every process, one a step left
  /// running for hours too (Gradle's daemon), and ends it when it is ended itself.
  private func endOfTheTraced(
    _ words: [String], in folder: String, noted: String, say: (Line) -> Void
  ) throws -> (End, TracedEnd?) {
    var running = try Running(
      starting: words, in: folder, output: .ofThisProcess, errors: .ofThisProcess,
      endingWithin: timeAGateHasToEnd)
    let limit = ContinuousClock.now + programTimeBound * 3
    while true {
      let ended = try TracedEnd.read(beside: noted)
      // the gate itself has only to exit then
      switch try running.wait(upTo: ended == nil ? .milliseconds(500) : .seconds(5)) {
      case .ended(let end): return (end, try TracedEnd.read(beside: noted))
      case .running(let still):
        if let ended {
          // which holds a signal back until every process it traces is gone, and takes them with it (--kill-on-exit)
          var mayStillRun: MayStillRun?
          do { mayStillRun = try still.stopByAKill().mayStillRun } catch let refused as Refused
            where refused.mayStillRun != nil
          {
            try refuseIfInterrupted()
            mayStillRun = refused.mayStillRun
          }
          // the traced gate's end is known and stands
          if let mayStillRun { say(.passed(saidOfStraceEnded(leaving: mayStillRun))) }
          return (.exited(ended.ends.isEmpty ? 0 : 1), ended)
        }
        if ContinuousClock.now > limit { return (try still.stop().past(programTimeBound * 3), nil) }
        running = still
      }
    }
  }

  /// What is said where not all that strace had started is known to be ended, by the cause that it was. All that strace traces the
  /// system ends with it (--kill-on-exit), so only what is known to be there still is to be looked at.
  func saidOfStraceEnded(leaving mayStillRun: MayStillRun) -> String {
    if !mayStillRun.groups.isEmpty { return "gate: strace was ended. \(mayStillRun)" }
    let cause =
      mayStillRun.isEndTakenElsewhere
      ? "another wait of this process took strace's end before this one did"
      : "the system's processes could not be read"
        + (mayStillRun.notKnown.map { " (\($0.why))" } ?? "")
    return
      "gate: strace was ended, and what it had started was not looked for, as \(cause). Nothing need be looked for, as "
      + "strace's --kill-on-exit ends all it traced"
  }
#endif
