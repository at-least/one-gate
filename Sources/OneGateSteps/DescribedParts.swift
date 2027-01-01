import Foundation

extension Description {
  /// The parts the gate runs, as `one-gate.json` describes them. Where they are some of it alone, as a run by hand takes,
  /// `whole` is all of it, by which a test that no step runs is told. `clock` is what the bounds of `attempt`'s own wait go by.
  package func gateParts(
    of whole: Description? = nil, simulators: SimulatorPlaces = .ofThisMachine,
    afterXcodesTests questions: QuestionsAfterXcodesTests = .ofThisMachine,
    clock: @escaping ClockOfBounds = { .now }
  ) -> [Part] {
    parts.map { part in
      let here = (part.checks + part.steps).filter(\.isHere)
      return Part(
        part.name, on: part.onlyOn,
        kinds: here.reduce(into: []) { $0.formUnion(part.kinds(of: $1)) },
        tools: here.reduce(into: []) { $0.formUnion(part.tools(of: $1)) }, clock: clock
      ) {
        (steps) throws(PartStopped) in
        try DescribedRun(
          of: part, in: whole ?? self, by: steps, simulators: simulators,
          afterXcodesTests: questions, clock: clock
        ).run()
      }
    }
  }
}

extension DescribedPart {
  /// What the pass of a check or a step is kept for beside the files it reads: what its entry says, and those it rests
  /// on, so a change of one of them runs it again.
  func says(of entry: DescribedEntry) -> String {
    ([entry] + restsOn(entry)).map(\.does).joined(separator: " on ")
  }

  /// The files a check's pass is of, nil where it has no `"reads"`: its own, and those of the checks before it, as what
  /// one of them builds of its files may be what this one runs. It costs no run, as a change of those runs the whole
  /// part.
  func paths(of check: DescribedEntry) -> [String]? {
    check.reads.map { $0 + restsOn(check).flatMap { $0.reads ?? [] } }
  }

  /// The kinds the pass of a check or a step is of, by whose counts it stands: its own, and those of what it rests on,
  /// as what one of them leaves for it may be another once that one is run otherwise.
  func kinds(of entry: DescribedEntry) -> Set<KindOfAStep> {
    Set(([entry] + restsOn(entry)).map(\.kind.kindOfAStep))
  }

  /// The tools that OneGate starts on this system for it and for what it rests on, whose versions its pass is of. What is left
  /// to the other system starts none here, and a pass serves on the system alone that gave it.
  func tools(of entry: DescribedEntry) -> Set<ToolOfAStep> {
    let here = ([entry] + restsOn(entry)).filter(\.isHere)
    return Set(here.compactMap { $0.tool(in: name) })
  }

  /// Of a check those before it. Of a step each check of the part, which stands before every step, and the steps that
  /// it needs or is tested by, with theirs.
  private func restsOn(_ step: DescribedEntry) -> [DescribedEntry] {
    if let at = checks.firstIndex(where: { $0.name == step.name }) { return Array(checks[..<at]) }
    var names: Set<String> = []
    func add(_ entry: DescribedEntry) {
      for other in steps
      where (entry.needs + entry.testedBy).contains(other.name) && !names.contains(other.name) {
        names.insert(other.name)
        add(other)
      }
    }
    add(step)
    return checks + steps.filter { names.contains($0.name) }
  }
}

/// One part's run. A step that was skipped left nothing for a later one that needs it, so it is run first for that one.
private final class DescribedRun {
  private enum Ended {
    case passed
    case skipped
    case failed
  }

  private let part: DescribedPart
  private let description: Description
  private let steps: Steps
  private let simulators: SimulatorPlaces
  private let questions: QuestionsAfterXcodesTests
  private let clock: ClockOfBounds
  private var ended: [String: Ended] = [:]
  /// The tests `swift test list` lists of each package tested so far, by the name of the check that listed them.
  private var listed: [String: [ListedSwiftTest]] = [:]
  private var packages: [String: SwiftPackageRead] = [:]

  package init(
    of part: DescribedPart, in description: Description, by steps: Steps,
    simulators: SimulatorPlaces, afterXcodesTests questions: QuestionsAfterXcodesTests,
    clock: @escaping ClockOfBounds
  ) {
    self.part = part
    self.description = description
    self.steps = steps
    self.simulators = simulators
    self.questions = questions
    self.clock = clock
  }

  func run() throws(PartStopped) {
    if try isSkippedWhole() { return }
    // those that stand together run side by side, whatever the others found
    var readingAlone: [CheckThatReads] = []
    // listed once for those, and anew after a check of another kind, which may have made or deleted some
    var files: Result<[String], any Error>?
    func runThoseReadingAlone() throws(PartStopped) {
      let run = readingAlone
      readingAlone = []
      try steps.checks(run)
    }
    for check in part.checks {
      if case .refuseLines(let lines) = check.kind, check.isHere {
        let (root, whys) = (steps.repository, whys(of: check))
        let held = files ?? Result { try Repository(holding: root).files() }
        files = held
        readingAlone.append(
          CheckThatReads(name: check.name, recorded: recorded(check), reads: check.reads) {
            try withWhys(whys) {
              try lines.refuse(in: try held.get(), of: root, fix: check.fix)
            }
          })
        continue
      }
      try runThoseReadingAlone()
      files = nil
      if let tests = check.swiftTest, check.isHere { try listTests(for: tests) }
      if let system = check.onlyOn, system != .current {
        steps.leave(check.name, to: system)
        continue
      }
      try steps.check(check.name, as: recorded(check), reads: check.reads) { try work(of: check) }
    }
    try runThoseReadingAlone()
    for step in part.steps where step.isHere {
      if let tests = step.swiftTest { try listTests(for: tests) }
    }
    for tests in part.testListsAlone { try listTests(for: tests) }
    for step in part.steps { try run(step) }
  }

  /// Skips the part whole where `one-gate test` need run none of its checks and steps here, and answers whether it did.
  /// Where one is to run, every check runs: a check makes what a later one or a step takes, as a build does, and
  /// nothing says which. Where no step is to run, whose own line would say why, the checks that keep the part from being
  /// skipped are named: those that have not passed for what they read, or else those with no `"reads"`, as that is how a
  /// writer finds them.
  private func isSkippedWhole() throws(PartStopped) -> Bool {
    guard steps.goesByPasses else { return false }
    var skipped: [(name: String, why: String)] = []
    var withoutReads: [String] = []
    var notPassed: [String] = []
    for check in part.checks where check.isHere {
      guard let recorded = recorded(check) else {
        withoutReads.append(check.name)
        continue
      }
      if let why = try steps.whyItIsSkipped(check.name, recorded) {
        skipped.append((check.name, why))
      } else {
        notPassed.append(check.name)
      }
    }
    for step in part.steps where step.isHere {
      // one whose reads are not known, or that always runs, is told of once it runs
      guard let reads = try? reads(of: step),
        let why = try steps.whyItIsSkipped(
          step.name, recorded(step, reading: reads), onlyInAll: step.onlyInAll)
      else { return false }
      skipped.append((step.name, why))
    }
    if skipped.isEmpty { return false }
    var lists: Set<String> = []
    for tests in (part.checks + part.steps).filter(\.isHere).compactMap(\.swiftTest)
    where lists.insert(tests.listName).inserted {
      if let list = recordedList(of: tests),
        let why = try steps.whyItIsSkipped(tests.listName, list)
      {
        skipped.append((tests.listName, why))
      } else {
        notPassed.append(tests.listName)
      }
    }
    func its(_ names: [String]) -> String {
      "its check\(names.count == 1 ? "" : "s") \(names.joined(separator: " ")) \(names.count == 1 ? "has" : "have")"
    }
    if !notPassed.isEmpty {
      steps.say(
        "runs, each check of it, as \(its(notPassed)) not passed for the files read and for what \(descriptionFile) says"
      )
      return false
    }
    guard withoutReads.isEmpty else {
      steps.say(
        "runs, as \(its(withoutReads)) no \"\(DescriptionKey.reads.rawValue)\", and nothing else of the part is to run: give such a check "
          + "the files a change of which may fail it, as \(DescriptionKey.reads.example), or, where it looks at more than files "
          + "(commits, the clock, the machine) or at every file of the repository, write it in a part of its own"
      )
      return false
    }
    steps.skipWhole(skipped)
    for entry in part.checks + part.steps {
      if let system = entry.onlyOn, system != .current { steps.leave(entry.name, to: system) }
    }
    return true
  }

  /// A check as its passes are looked for and recorded, nil for one with no `"reads"`.
  private func recorded(_ check: DescribedEntry) -> StepOfARecord? {
    part.paths(of: check).map { paths in
      steps.recorded(
        check.name, isACheck: true, of: part.kinds(of: check), with: part.tools(of: check),
        paths: paths, saying: part.says(of: check))
    }
  }

  private func recorded(_ step: DescribedEntry, reading paths: [String]) -> StepOfARecord {
    steps.recorded(
      step.name, isACheck: false, of: part.kinds(of: step), with: part.tools(of: step),
      paths: paths, saying: part.says(of: step))
  }

  /// The list of a package's tests, by which a test that no entry runs is refused, is kept for what every `swift-test`
  /// of the package says, by whichever build system, so that one taken out of the description has it asked again. A file of the package has it asked
  /// again by the entries here that read it, as the list is asked wherever one of the part runs, and by what is read by
  /// those that this run leaves out whatever changed: a step of the run of all alone, and the written `"reads"` of one
  /// left to the other system. What `"reads-its-sources"` adds to the latter is known there alone, and so is a new test
  /// in it that no entry runs. Nil where SwiftPM does not say what is read, which the listing itself then refuses.
  private func recordedList(of tests: DescribedSwiftTest) -> StepOfARecord? {
    let entries = description.parts.flatMap { $0.checks + $0.steps }
      .filter { $0.swiftTest?.package == tests.package }
    let leftOut = description.parts.flatMap { part in
      (part.checks + part.steps).filter { entry in
        entry.swiftTest?.package == tests.package
      }.map { (entry: $0, isHere: ($0.onlyOn ?? part.onlyOn ?? .current) == .current) }
    }.filter { !$0.isHere || $0.entry.onlyInAll }
    guard
      let paths = try? leftOut.flatMap({ entry, isHere in
        (isHere ? try reads(of: entry) : entry.reads) ?? []
      })
    else { return nil }
    return steps.recorded(
      tests.listName, isACheck: true, of: [.swiftTest], with: [], paths: paths,
      saying: entries.map(\.does).joined(separator: " and "))
  }

  /// Lists a package's tests once, after each check that stands before its first `swift-test`, one of which built them,
  /// and wherever the part is not skipped, as a new target or suite is in no step's `reads`.
  private func listTests(for tests: DescribedSwiftTest) throws(PartStopped) {
    let name = tests.listName
    if listed[name] != nil { return }
    listed[name] = try steps.check(name, as: recordedList(of: tests), reads: nil) {
      let package = try read(tests.package)
      let all = try listedSwiftTests(
        of: tests, package: package,
        elsewhere: description.targetsLeftToTheOther(than: .current, of: tests.package))
      // first, as it says which names a misspelled target was to be one of
      let elsewhere = try description.refuseTestsNotRun(
        of: tests.package, listed: all, on: .current)
      try description.refuseReadsThatMissSources(of: package, on: .current)
      if !elsewhere.isEmpty {
        let named = elsewhere.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        let other = GateSystem.allCases.filter { $0 != .current }.map(\.described).joined()
        steps.say(
          "\(name): tests built here that steps of \(other) alone run: \(named.joined(separator: ", "))"
        )
      }
      return all
    }
  }

  private func read(_ package: String) throws -> SwiftPackageRead {
    if let read = packages[package] { return read }
    let root = steps.repository
    let read = try SwiftPackageRead(
      package, root: root, files: try Repository(holding: root).files())
    packages[package] = read
    return read
  }

  private func reads(of step: DescribedEntry) throws -> [String]? {
    guard step.readsItsSources, let tests = step.swiftTest, let reads = step.reads else {
      return step.reads
    }
    // what it is built from is asked on the system that runs it, and here it is left to that one
    guard step.isHere else { return reads + [inPackage(tests.package, "Package.swift")] }
    return Array(Set(reads + (try read(tests.package).reads(of: tests.targets)))).sorted()
  }

  private func run(_ step: DescribedEntry) throws(PartStopped) {
    let failed = (step.needs + step.testedBy).filter { ended[$0] == .failed }
    // one left to the other system did not fail here, whatever it rests on
    if !failed.isEmpty, step.onlyOn.map({ $0 == .current }) ?? true {
      steps.fail(
        step.name, "not run, as \(failed.joined(separator: " and ")) failed, which it rests on")
      if failed.allSatisfy(steps.failedForAnothersCrash) { steps.noteAnothersCrash(step.name) }
      ended[step.name] = .failed
      return
    }
    var began = false
    let reads: [String]?
    do {
      reads = try self.reads(of: step)
    } catch {
      steps.fail(step.name, "not run, as what it reads is not known: \(error)")
      ended[step.name] = .failed
      return
    }
    let passed: Void? = try steps.step(
      step.name, of: part.kinds(of: step), with: part.tools(of: step), on: step.onlyOn,
      reads: reads,
      onlyInAll: step.onlyInAll,
      ships: step.ships.map { Shipped($0.files, testedBy: $0.testedBy) },
      saying: part.says(of: step)
    ) {
      began = true
      try runSkipped(neededBy: step)
      try work(of: step)
    }
    ended[step.name] = passed != nil ? .passed : began ? .failed : .skipped
  }

  private func runSkipped(neededBy step: DescribedEntry) throws {
    for name in step.needs where ended[name] != .passed {
      guard let needed = part.steps.first(where: { $0.name == name }) else { continue }
      if ended[name] == .failed {
        if steps.failedForAnothersCrash(name) { steps.noteAnothersCrash(step.name) }
        throw Refused("\(name), which it needs, failed, so it did not run")
      }
      steps.say("\(name), which was skipped, runs first, as \(step.name) needs what it leaves")
      do {
        try runSkipped(neededBy: needed)
        try work(of: needed)
      } catch {
        ended[name] = .failed
        if steps.failedForAnothersCrash(name) { steps.noteAnothersCrash(step.name) }
        throw Refused("\(error)\n\(name), which it needs, failed, so it did not run")
      }
      ended[name] = .passed
    }
  }

  private func work(of entry: DescribedEntry) throws {
    try withWhys(whys(of: entry)) {
      guard let device = entry.simulator else { return try work(of: entry, udid: nil) }
      // the entry's bounds are its programs', so they begin once it has its simulator
      try withSimulator(device, iOS: .newest, in: simulators, say: say) { simulator in
        var given = entry
        given.environment.merge(simulator.environment) { $1 }
        try work(of: given, udid: simulator.udid)
      }
    }
  }

  /// What `one-gate.json` says of why the entry and its part are there, which a refusal ends with.
  private func whys(of entry: DescribedEntry) -> [String] {
    [(entry.name, entry.why), ("the part \(part.name)", part.why)].compactMap { of, why in
      why.map { "\n\(descriptionFile) says why \(of) is there: \($0)" }
    }
  }

  /// An entry as it is run: in its folders, on its simulator.
  private struct EntryRun {
    let entry: DescribedEntry
    let root: String
    let folder: String
    let udid: String?
    /// The file of the turn for a simulator that the entry holds, where it is on one.
    let turn: String?
    let clock: ClockOfBounds

    func filled(_ text: String) -> String {
      text.replacing("{folder}", with: folder).replacing("{udid}", with: udid ?? "")
    }

    /// Runs `words` under the entry's own program, with its variables and its bounds; `silentTests` where it runs Swift Testing's
    /// tests, whose `"stops-when-silent"` is that of its tests and not of what it printed. Then, where the run is ended by the
    /// silence of its tests or by a record of its stream that was not read, it does not come back to the entry, so what it printed
    /// is given to `tellingWarningsOf` first; and the refusal of that end, which says what to do, ends with the entry's `"fix"`
    /// as each refusal of the step's own does (`fixed`).
    func attemptInOneLog(
      _ words: [String], in place: String, fix: String,
      asItHangs: EndOfOneThatHangs? = nil, silentTests: SilentTests? = nil,
      tellingWarningsOf: (String) -> Void = { _ in }
    ) throws -> (end: End, log: String) {
      do {
        return try OneGateSteps.attemptInOneLog(
          entry.under.map(filled) + words, in: place,
          environment: entry.environment.mapValues(filled),
          stoppingAfter: entry.stopsAfter.map(Duration.seconds) ?? programTimeBound,
          orSilentFor: silentTests == nil ? entry.stopsWhenSilent : nil,
          fix: entry.fix.isEmpty ? fix : entry.fix, asItHangs: asItHangs, telling: turn,
          silentTests: silentTests, clock: clock, tellingWarningsOf: tellingWarningsOf)
      } catch let refused as Refused {
        // the two refusals of an end this process took are the silence of the tests and a record not read, which say what to do
        guard silentTests != nil, case .stoppedByThisProcess = refused.end else { throw refused }
        throw fixed(refused)
      }
    }

    /// `refused` with what the entry says to do, where it says something.
    func fixed(_ refused: Refused) -> Refused {
      entry.fix.isEmpty ? refused : Refused("\(refused): \(entry.fix)", end: refused.end)
    }

    /// `refused` with what the entry says to do.
    func withFix(_ work: () throws -> Void) throws {
      do {
        try work()
      } catch let refused as Refused where !entry.fix.isEmpty {
        throw fixed(refused)
      }
    }
  }

  private func work(of entry: DescribedEntry, udid: String?) throws {
    let root = steps.repository
    let holdsFolder = entry.filledIn.contains { $0.contains("{folder}") }
    let running = EntryRun(
      entry: entry, root: root, folder: holdsFolder ? try steps.folder : "", udid: udid,
      turn: udid == nil ? nil : simulators.turn, clock: clock)
    switch entry.kind {
    case .run(let words): try run(words, running)
    case .swiftTest(let tests): try test(tests, running)
    case .xcodebuildTest(let tests): try test(tests, running)
    case .gradleTest(let tests): try test(tests, running)
    case .nodeTest(let tests): try test(tests, running)
    case .detekt(let detekt):
      try running.withFix { try detekt.refuseFindings(in: root, folder: steps.folder) }
    case .gradleDetekt(let detekt):
      try running.withFix { try detekt.refuseFindings(in: root) }
    case .refuseLines(let lines):
      try lines.refuse(in: try Repository(holding: root).files(), of: root, fix: entry.fix)
    }
  }

  private func test(_ tests: DescribedSwiftTest, _ running: EntryRun) throws {
    try inFolder { try test(tests, running, eventsIn: "\($0)/events.jsonl") }
  }

  private func test(_ tests: DescribedSwiftTest, _ running: EntryRun, eventsIn events: String)
    throws
  {
    let entry = running.entry
    let root = running.root
    let cores = ProcessInfo.processInfo.activeProcessorCount
    var all = tests
    all.filter = nil
    let whole = (listed[tests.listName] ?? []).filter(all.holds)
    let chosen = whole.filter(tests.holds)
    if let filter = tests.filter, chosen.isEmpty {
      throw Refused(
        "no test of \(part.name)/\(entry.name) has a name that holds \"\(filter)\": give a part of one that swift test "
          + "list prints")
    }
    // with no "stops-when-silent" the run is bounded by "stops-after" alone and says so as it begins and once more where it came
    // to that bound: this version takes the key as lacking (DescriptionReader.refuseTheSilenceOfSwiftTests)
    let silence = entry.stopsWhenSilent.map { SilentTests(events: events, silentFor: .seconds($0)) }
    if silence == nil { steps.say(saidOfNoSilence(of: entry)) }
    // before how they ended, as a run that failed recorded some too; told as well where the run is ended by the silence of its
    // tests or by a record of its stream not read, as then nothing of what it printed comes back here
    func tellWarnings(of output: String) {
      let warnings = saidOfWarnings(in: output)
      for said in warnings.isEmpty ? ["its output holds no warning of its tests"] : warnings {
        steps.say("\(entry.name): \(said)")
      }
    }
    let (end, output) = try running.attemptInOneLog(
      try tests.words(cores: cores, picked: chosen.count == whole.count ? nil : chosen)
        + wordsOfTheEventStream(to: events),
      in: inPackage(root, tests.package), fix: "mend the test that hangs",
      asItHangs: { program, output in
        try endOfHungSwiftTests(program, printingTo: output, root: root)
      },
      silentTests: silence, tellingWarningsOf: tellWarnings)
    tellWarnings(of: output)
    // the last line before the refusal, where "stops-after" alone ended a test that hangs
    if silence == nil, case .stoppedByThisProcess = end { steps.say(saidOfNoSilence(of: entry)) }
    let read = EventStreamOfARun(file: events, listed: chosen)
    var (skipped, source): ([SkippedTest], String) = ([], "")
    try running.withFix {
      (skipped, source) = try skippedOfSwiftTestsThatPassed(
        chosen, end: end, output: output, events: read, step: "\(part.name)/\(entry.name)")
    }
    let atOnce = tests.testsPerCore.map { ", at most \($0 * cores) at once" } ?? ""
    guard skipped.count < chosen.count else {
      throw Refused(
        "\(entry.name) passed no test, \(skipped.count) were skipped: \(namedWithReasons(skipped, noReason: noReasonGiven)): mend what they were "
          + "skipped for")
    }
    TimeOfAStep.current?.ran(tests: chosen.count, skipped: skipped.count)
    steps.say(
      "\(entry.name): \(chosen.count) tests ran, as swift test list lists them\(source)\(saidSkipped(skipped, noReason: noReasonGiven))\(atOnce)"
    )
  }

  private func test(_ tests: DescribedGradleTest, _ running: EntryRun) throws {
    let root = running.root
    let declared = try tests.files(among: try Repository(holding: root).files()).reduce(0) {
      $0 + kotlinTestsDeclared(in: try textOfAll(ofFile: "\(root)/\($1)"))
    }
    let folder = "\(root)/\(tests.reports)"
    // those of an earlier run would stand for tests this one did not run
    if FileManager.default.fileExists(atPath: folder) {
      try FileManager.default.removeItem(atPath: folder)
    }
    let (end, output) = try running.attemptInOneLog(
      tests.words, in: inPackage(root, tests.project), fix: "mend the test that hangs")
    let reports =
      FileManager.default.fileExists(atPath: folder)
      ? try names(inFolder: folder)
        .filter { $0.hasSuffix(".xml") }.sorted()
        .map { try textOfAll(ofFile: "\(folder)/\($0)") }
      : []
    try running.withFix {
      if end == .exited(0), reports.isEmpty {
        throw Refused(
          failure(
            output, why: "",
            said:
              "\(tests.task) passed and wrote no JUnit report in \(tests.reports): where the task is a module's, name the "
              + "module in \"\(DescriptionKey.task.rawValue)\", as \(DescriptionKey.task.example)"))
      }
      try refuseKotlinTestsOtherThan(declared, end: end, output: output, reports: reports)
    }
    // none skipped, as a report that holds one is refused above
    TimeOfAStep.current?.ran(tests: declared, skipped: 0)
    steps.say(
      "\(running.entry.name): \(declared) tests ran, as \(tests.sources.joined(separator: " ")) declare"
    )
  }

  private func test(_ tests: DescribedNodeTest, _ running: EntryRun) throws {
    let root = running.root
    let files = tests.files(among: try Repository(holding: root).files())
      .map { "\(root)/\($0)" }
    // with no file, node would look for its own
    let gone = tests.among.filter { place in
      !files.contains { isInside($0, folder: "\(root)/\(place)") }
    }
    guard gone.isEmpty else {
      throw Refused(
        "\(gone.joined(separator: " ")), of \"\(DescriptionKey.among.rawValue)\" of \(running.entry.name), holds no file of "
          + "node's tests here: put back what was deleted, or take it out of \(descriptionFile)")
    }
    let place = "\(try steps.folder)/\(UUID().uuidString)"
    try nodeReporter.write(toFile: "\(place).mjs", atomically: true, encoding: .utf8)
    let (end, output) = try running.attemptInOneLog(
      [
        "node", "--test", "--test-reporter=tap", "--test-reporter-destination=stdout",
        "--test-reporter=\(place).mjs", "--test-reporter-destination=\(place).events",
      ] + files.map(asNodePattern),
      in: running.entry.folder.map { "\(root)/\($0)" } ?? root, fix: "mend the test that hangs")
    let ran = try NodeTestsRan(
      FileManager.default.fileExists(atPath: "\(place).events")
        ? try textOfAll(ofFile: "\(place).events") : "")
    try running.withFix {
      guard let refusal = ran.refusal(end: end, given: files) else { return }
      throw Refused(
        failure(output, why: why(output, marks: failureMarks + ["not ok "]), said: refusal),
        end: end == .exited(0) ? nil : end)
    }
    TimeOfAStep.current?.ran(tests: ran.tests, skipped: ran.skipped.count)
    steps.say(
      "\(running.entry.name): \(ran.tests) tests of \(files.count) files ran\(saidSkipped(ran.skipped, noReason: noReasonGiven))"
    )
  }

  private func test(_ tests: DescribedXcodebuildTest, _ running: EntryRun) throws {
    let root = running.root
    let destination = running.filled(tests.destination)
    let folder = try steps.folder
    let name = UUID().uuidString
    // the Xcode a DEVELOPER_DIR names lists and reads what it ran
    let environment = running.entry.environment.mapValues(running.filled)
    let bundle = "\(folder)/\(name).xcresult"
    func endWithStacksOfTheApps(_ program: consuming Running, _ output: FileHandle) throws -> (
      text: String, seen: String, stop: Stop
    ) {
      let seen = stacksOfTheApps(
        builtIn: "\(root)/\(tests.derivedData)", on: running.udid, folder: folder)
      let stop = try program.stop()
      return (try trimmedText(of: output), seen, stop)
    }
    let others = description.parts.flatMap { $0.checks + $0.steps }.compactMap { entry in
      if case .xcodebuildTest(let tests) = entry.kind { tests } else { nil }
    }
    // built and listed first, so a test that no entry runs, or a name of none, is refused before any test runs; the
    // run is of that build, so its list is the run's
    let time = TimeOfAStep.current ?? TimeOfAStep(by: clock)
    let ((built, buildLog), secondsOfTheBuild) = try time.timed {
      try OneGateSteps.attemptInOneLog(
        tests.words(["build-for-testing"], destination: destination), in: root,
        environment: environment,
        stoppingAfter: running.entry.stopsAfter.map(Duration.seconds) ?? programTimeBound,
        orSilentFor: running.entry.stopsWhenSilent, fix: "mend what its last lines say",
        asItHangs: nil, telling: running.turn, clock: clock)
    }
    let buildOutput = buildLog
    var (listed, secondsOfTheList) = (XcodeTestsListed(), Int64(0))
    try running.withFix {
      guard built == .exited(0) else {
        throw Refused(
          failure(
            buildOutput, why: why(buildOutput, marks: xcodeMarks),
            said:
              "xcodebuild build-for-testing ended with \(built.whatHappenedInAStep(mend: "mend what the lines above say"))"
          ),
          end: built)
      }
      do {
        (listed, secondsOfTheList) = try time.timed {
          try listing(
            tests, to: "\(folder)/\(name).json", at: destination, running,
            environment: environment, asItHangs: endWithStacksOfTheApps)
        }
      } catch let refused as Refused {
        try refuseIfInterrupted()
        throw listingRefused(refused, under: running.entry.under)
      }
      if let refusal = tests.refusalOfTheChoice(listed: listed.on, others: others) {
        throw Refused(
          "\(refusal)\nthis was refused after the build and its listing, before any test ran")
      }
    }
    // with no "fix" of the entry's, as the text is to be mended
    if let refusal = tests.refusalOfTheFilter(
      among: listed, of: "\(part.name)/\(running.entry.name)")
    {
      throw Refused(
        "\(refusal)\nthis was refused after the build and its listing, before any test ran")
    }
    let choice = try tests.choice(among: listed.on)
    let build = BuildForTests(
      derivedData: "\(root)/\(tests.derivedData)", environment: .ofThisProcess(adding: environment),
      secondsForAnAnswer: questions.secondsForAnAnswer)
    // with no wait for one that macOS still writes, as it is told to be of a crash before these tests by its own time
    let reportsBefore = Result { try CrashReportsHeld(in: questions.reports) }
    let ((end, output), secondsOfTheTests) = try time.timed {
      try running.attemptInOneLog(
        tests.words(
          ["test-without-building", "-resultBundlePath", bundle] + choice,
          destination: destination),
        in: root, fix: "mend the test that hangs",
        asItHangs: tellingBuildSettings(endWithStacksOfTheApps))
    }
    let run = EndedRunOfTests(build: build, before: reportsBefore, end: .now)
    // before how they ended, as where a run that failed spent its time is asked too
    let waits = saidOfWaits(time.waits)
    steps.say(
      "\(running.entry.name): built in \(secondsOfTheBuild)s, its tests listed in \(secondsOfTheList)s and run in "
        + "\(secondsOfTheTests)s\(waits.isEmpty ? ", with no wait for a turn" : waits)"
    )
    // the whole record of a run that is refused, its screenshots with it, is kept beside what it printed
    func refused(_ lines: String, _ said: String) -> Refused {
      let ofTheRecord = keptRecord(bundle, as: "\(name).xcresult", in: failuresFolder)
      return Refused(
        failure(output, why: lines, said: said + ofTheRecord), end: end == .exited(0) ? nil : end)
    }
    func record(_ part: [String], within seconds: Int) throws -> Data {
      let printed = try askingTheMachine {
        try answer(
          ["xcrun", "xcresulttool", "get", "test-results"] + part + [
            "--path", bundle, "--compact",
          ],
          environment: .ofThisProcess(adding: environment),
          stoppingAfter: .seconds(seconds))
      }
      return Data(printed.utf8)
    }
    // before the tests that failed, which it may be the cause of
    let settings = refusalOfBuildSettings(givenToTheRunOf: output)
    // read before the run is refused, which moves its record
    let ran: Result<XcodeTestsRan, any Error>
    var crash: CrashThatFailedTests?
    if case .exited(let status) = end, settings == nil,
      status == 0 || FileManager.default.fileExists(atPath: bundle)
    {
      ran = Result { try xcodeTestsRan(record(["tests"], within: questions.secondsForTheRecord)) }
      try refuseIfInterrupted()
      switch ran {
      case .success(let ran):
        // before how they ended, as a run that failed recorded some too
        for said in saidOfXcodesWarnings(
          ran.warnings, asking: { try record($0, within: questions.secondsForAnAnswer) })
        {
          steps.say("\(running.entry.name): \(said)")
        }
        try refuseIfInterrupted()
        var asIfTheyPassed = ran
        for test in ran.failed { asIfTheyPassed.ends[test] = "Passed" }
        crash = try ran.crashThatFailedTests(
          of: run,
          alsoFailed: [
            // those xcodebuild ends with where its tests failed, or passed by another try
            [0, 65].contains(status)
              ? nil
              : "the run ended with \(end.whatHappened), and xcodebuild ends with 65 where tests fail: xcodebuild failed otherwise too, "
                + "or what \"\(DescriptionKey.under.rawValue)\" puts before it did",
            output.contains(startedAgain)
              ? "xcodebuild started the tests' process again after it crashed or stood still" : nil,
            tests.refusal(listed: listed.on, ran: asIfTheyPassed),
          ].compactMap(\.self),
          began: {
            try whenXcodesTestsBegan(record(["summary"], within: questions.secondsForTheRecord))
          },
          asking: questions, say: { steps.say("\(running.entry.name): \($0)") })
      case .failure(let error):
        crash = .besideTheFailure(
          "whether a test failed for the crash of another process is not known, as the run's record could not be read by "
            + "xcrun xcresulttool: \(error)")
      }
    } else {
      ran = .failure(
        Refused(
          settings == nil
            ? "xcodebuild ended with \(end.whatHappened)"
            : "\"under\" gave the run build settings, for which it is refused"))
    }
    if case .failure(let error) = ran {
      steps.say(
        "\(running.entry.name): whether its tests recorded warnings is not told, as the run's record was not read: "
          + onOneLineWithoutKeys("\(error)"))
    }
    let beside = if case .besideTheFailure(let said) = crash { "; \(said)" } else { "" }
    // with no "fix" of the entry's, which is of what is to be mended here
    if case .ofAnother(let whose) = crash {
      steps.noteAnothersCrash(running.entry.name)
      throw refused(
        why(output, marks: xcodeMarks),
        "xcodebuild ended with \(end.whatHappened), as \(whose): nothing in this repository is to be mended for it, run it again"
      )
    }
    func whyItFailed() -> String {
      let printed = why(output, marks: xcodeMarks)
      let notPrinted = (try? ran.get().failuresNotPrinted(in: output)) ?? ""
      if notPrinted.isEmpty { return printed }
      return
        "\(printed)\nthe tests below failed for what the run's record says, as xcodebuild printed no word of it:\n"
        + why(notPrinted, of: "lines of the record")
    }
    try running.withFix {
      if let settings { throw refused(whyItFailed(), settings) }
      guard end == .exited(0) else {
        let failed = try? ran.get()
        let exitTests = failed?.exitTestsNotRun(isInASandbox: questions.isInASandbox)
        let toMend =
          failed?.failedForExitTestsNotRunAlone == true ? nil : "mend what the lines above say"
        let failedBefore = toMend != nil && failed?.failed.isEmpty == false
        let ifStopped = [failedBefore ? "mend what failed" : nil, exitTests].compactMap(\.self)
        throw refused(
          whyItFailed(),
          "xcodebuild ended with "
            + end.whatHappenedInAStep(
              mend: [toMend, exitTests].compactMap(\.self).joined(separator: "; "),
              ifStopped: ifStopped)
            + beside)
      }
      guard !output.contains(startedAgain) else {
        throw refused(
          whyItFailed(),
          "xcodebuild ended with exit status 0, and it had started the tests' process again after it crashed or stood still: "
            + "mend what the test that ran before the line above does\(beside)")
      }
      let whatRan: XcodeTestsRan
      do {
        whatRan = try ran.get()
      } catch {
        // nothing else says what each test came to
        throw refused(
          whyItFailed(),
          "xcodebuild ended with exit status 0, and its record, which alone says what each test came to, could not be read "
            + "by xcrun xcresulttool: \(error)\nthis tells of no test that failed: run it again")
      }
      time.ran(SlowestSuites(of: whatRan.suites))
      if let refusal = tests.refusal(listed: listed.on, ran: whatRan) {
        throw refused(whyItFailed(), "\(refusal)\(beside)")
      }
      // before what is asked of the machine, as no answer to that changes how the tests ended
      sayWhatRan(whatRan, listed: listed, of: tests, others: others, named: running.entry.name)
      let crashes: [CrashOfTheBuild]
      do {
        crashes = try reportsOfCrashes(
          in: run,
          numbers: {
            try inFolder { scratch in
              let diagnostics = "\(scratch)/diagnostics"
              _ = try askingTheMachine {
                try answer(
                  [
                    "xcrun", "xcresulttool", "export", "diagnostics", "--path", bundle,
                    "--output-path", diagnostics,
                  ], environment: .ofThisProcess(adding: environment),
                  stoppingAfter: .seconds(questions.secondsForTheRecord))
              }
              return try numbersOfTheTestsProcesses(of: whatRan.bundles, toldIn: diagnostics)
            }
          }, asking: questions,
          say: { steps.say("\(running.entry.name): \($0)") })
      } catch {
        try refuseIfInterrupted()
        throw refused(
          whyItFailed(),
          "xcodebuild ended with exit status 0 and every test passed, but \(error)")
      }
      guard crashes.isEmpty else {
        throw refused(
          whyItFailed(),
          "xcodebuild ended with exit status 0 and every test passed, but what this run built crashed since they began: mend it "
            + "by the stack in macOS's report of it: "
            + crashes.map { "\($0.report.process) (\($0.report.path))" }.joined(separator: ", ")
            + (crashes.contains(where: \.heldTests)
              ? "; a process that held tests crashed as it exited, so mend what runs then (what atexit was given, a thread that "
                + "still runs)" : "")
            + "; where a test means the crash, have it come in an exit test of Swift Testing "
            + "(#expect(processExitsWith: .failure)), whose report macOS writes elsewhere, and in a target that swift test "
            + "runs where the gate runs in a sandbox too, as xcodebuild runs no exit test in one; or have the program end "
            + "with a status, where it is a tool of its own")
      }
    }
  }

  private func sayWhatRan(
    _ ran: XcodeTestsRan, listed: XcodeTestsListed, of tests: DescribedXcodebuildTest,
    others: [DescribedXcodebuildTest], named name: String
  ) {
    let known = ran.ends.filter { $0.value == "Expected Failure" }.keys.sorted()
    // one no entry holds would be named by none
    let off = Set(listed.off.filter(tests.holds)).union(
      tests.heldByNone(listed.off, others: others)
    ).sorted()
    TimeOfAStep.current?.ran(tests: ran.ends.count, skipped: ran.skipped.count)
    steps.say(
      "\(name): \(ran.ends.count) tests ran, as xcodebuild lists them"
        + saidSkipped(ran.skipped, noReason: XcodeTestsRan.noReason)
        + (known.isEmpty ? "" : "; failed as they say they do: \(known.joined(separator: ", "))")
        + (off.isEmpty ? "" : "; switched off in the test plan: \(off.joined(separator: ", "))")
        + (listed.empty.isEmpty
          ? "" : "; of no test: \(listed.empty.sorted().joined(separator: ", "))"))
  }

  /// The tests xcodebuild built, for which it starts the app they run in: so it has the run's bounds, and the app's
  /// stacks are taken where it hangs.
  private func listing(
    _ tests: DescribedXcodebuildTest, to list: String, at destination: String, _ running: EntryRun,
    environment: [String: String], asItHangs: @escaping EndOfOneThatHangs
  ) throws -> XcodeTestsListed {
    let (end, said) = try attemptInOneLog(
      tests.words(
        [
          "test-without-building", "-enumerate-tests", "-test-enumeration-style", "flat",
          "-test-enumeration-format", "json", "-test-enumeration-output-path", list,
        ], destination: destination), in: running.root, environment: environment,
      stoppingAfter: running.entry.stopsAfter.map(Duration.seconds) ?? programTimeBound,
      orSilentFor: running.entry.stopsWhenSilent, fix: "mend what its last lines say",
      asItHangs: asItHangs, telling: running.turn, clock: clock)
    guard end == .exited(0) else {
      throw Refused(
        "\(why(said, marks: xcodeMarks))\nxcodebuild ended with \(end.whatHappenedInAStep(mend: nil))"
      )
    }
    return try xcodeTestsListed(bytes(ofFile: list))
  }

  private func run(_ given: [String], _ running: EntryRun) throws {
    let entry = running.entry
    let root = running.root
    let words = (entry.under + given).map(running.filled)
    let before = try entry.leavesUnchanged.map {
      (path: $0, held: try sha256OfEachFile(at: "\(root)/\($0)"))
    }
    let (end, output) = try attemptInOneLog(
      words, in: entry.folder.map { "\(root)/\($0)" } ?? root,
      environment: entry.environment.mapValues(running.filled),
      stoppingAfter: entry.stopsAfter.map(Duration.seconds) ?? programTimeBound,
      orSilentFor: entry.stopsWhenSilent,
      fix: entry.fix, asItHangs: nil, telling: running.turn, clock: clock)
    // what it runs is its own to know, so of tests that recorded none nothing is said
    for said in saidOfWarnings(in: output) { steps.say("\(entry.name): \(said)") }
    try refuse(words, endedWith: end, output: output, of: entry)
    let gone = entry.leavesUnchanged.filter {
      !FileManager.default.fileExists(atPath: "\(root)/\($0)")
    }
    guard gone.isEmpty else {
      throw Refused(
        "\(named(words)) left no \(gone.joined(separator: " ")), which \"\(DescriptionKey.leavesUnchanged.rawValue)\" says it "
          + "writes: \(entry.fix)")
    }
    let changed = try before.filter { path, held in
      try sha256OfEachFile(at: "\(root)/\(path)") != held
    }.map(\.path)
    guard changed.isEmpty else {
      let files = changed.joined(separator: " ")
      let keep =
        !isInTheContainer
        ? "git diff -- \(files) shows what changed: keep it with the change"
        : "the copy this run is of is deleted: run it in the checkout, and keep what it writes with the change"
      throw Refused(
        "\(named(words)) wrote \(files) anew, which the checkout did not hold as it writes it; \(keep); \(entry.fix)"
      )
    }
    guard let says = entry.says else { return }
    let news = output.split(separator: "\n").filter { $0.hasPrefix(says) }
    for line in news { steps.say("\(entry.name): \(line)") }
    if news.isEmpty { steps.say("\(entry.name): printed no line that starts with \"\(says)\"") }
  }

  private func refuse(
    _ words: [String], endedWith end: End, output: String, of entry: DescribedEntry
  ) throws {
    let wrong: String?
    switch end {
    case .exited(0): wrong = entry.mustFail ? "passed, where it has to fail" : nil
    case .exited: wrong = entry.mustFail ? nil : "ended with \(end.whatHappened)"
    case .signaled: wrong = "ended with \(end.whatHappened)"
    case .stoppedByThisProcess: wrong = "ended with \(end.whatHappenedInAStep(mend: nil))"
    }
    let missing = entry.prints.filter { !output.contains($0) }
    guard wrong != nil || !missing.isEmpty else { return }
    let said = wrong ?? "printed no \(missing.map { "\"\($0)\"" }.joined(separator: " and no "))"
    throw Refused(
      failure(output, why: why(output), said: "\(named(words)) \(said): \(entry.fix)"),
      end: end == .exited(0) ? nil : end)
  }
}

extension End {
  /// How the program of a step ended, with what is to be done about it, for whoever wrote the step: `mend` where it ended by
  /// itself. One that was stopped need have failed at nothing, so what it waited for and the key that gives it longer are
  /// named in the place of that, and behind them `ifStopped`: what is known to be mended all the same, as a test that failed before.
  func whatHappenedInAStep(mend: String?, ifStopped: [String] = []) -> String {
    if case .stoppedByThisProcess = self {
      return
        "\(whatHappened). End what it waited for (a test that hangs, a lock another process holds), or give "
        + "it longer (\"\(DescriptionKey.stopsAfter.rawValue)\")"
        + ifStopped.map { "; \($0)" }.joined()
    }
    return "\(whatHappened)\(mend.map { ": \($0)" } ?? "")"
  }
}

private func withWhys(_ whys: [String], _ work: () throws -> Void) throws {
  do { try work() } catch let refused as Refused where !whys.isEmpty {
    throw Refused("\(refused)\(whys.joined())", end: refused.end)
  }
}

/// The SHA-256 of the file, or of each file of the folder by its path, as a file is of any length; nothing where none is
/// there, so that one made is a change.
private func sha256OfEachFile(at path: String) throws -> [String: String] {
  guard FileManager.default.fileExists(atPath: path) else { return [:] }
  guard isFolder(path) else {
    return Dictionary(uniqueKeysWithValues: zip([""], try sha256(ofEach: [path])))
  }
  let files = try pathsBelow(folder: path).filter { !isFolder("\(path)/\($0)") }
  let held = try sha256(ofEach: files.map { "\(path)/\($0)" })
  return Dictionary(uniqueKeysWithValues: zip(files, held))
}

/// What xcodebuild's log marks a failure by: a signing failure says its cause on lines with no "error:".
private let xcodeMarks =
  failureMarks + [
    "errSec", "CodeSign failed", "** TEST", startedAgain, "Failing tests:",
  ]

/// How xcodebuild's log begins the one line that tells of a test process that went before its tests were done. Of one
/// that crashes after its last test, as it exits, the log and the result bundle say nothing.
private let startedAgain = "Restarting after unexpected exit"

/// What this Mac's own xcodebuild prints as it waits for another project's tests, which is no silence of these.
let waitsForTheScreen = "waiting for another project's macOS UI tests"

/// The stacks of each app the run started, as its build folder or its simulator holds its program, said to be read where
/// they are kept: a test that hangs waits for one of them, and its own process is the app's, which no one started here.
func stacksOfTheApps(builtIn derivedData: String?, on udid: String?, folder: String)
  -> String
{
  do {
    let built = derivedData.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
    let places =
      (built.map { ["\($0)/Build/Products/"] } ?? [])
      + (udid.map { ["/\($0)/data/Containers/Bundle/"] } ?? [])
    let apps = try askingTheMachine {
      try answer(["ps", "-axww", "-o", "pid=,comm="], stoppingAfter: .seconds(secondsForAQuestion))
    }
    .split(separator: "\n").filter { line in places.contains { line.contains($0) } }
    if apps.isEmpty { return "no app of the run was running, so no stack was taken" }
    return try apps.map { line in
      let pid = String(line.drop { $0 == " " }.prefix { $0 != " " })
      let name = line.split(separator: "/").last ?? ""
      let file = "\(folder)/\(pid).sample"
      let (end, said) = try attemptInOneLog(
        ["sample", pid, "2", "-file", file], stoppingAfter: .seconds(secondsForAQuestion))
      guard end == .exited(0) else {
        return
          "the stacks of \(name) (process \(pid)) were not taken, as sample ended with \(end.whatHappened)\(saidOfTheLoad(where: end)): \(said)"
      }
      let stacks: String
      do { stacks = String(decoding: try bytes(ofFile: file), as: UTF8.self) } catch {
        return "the stacks of \(name) (process \(pid)) were not taken: \(error)"
      }
      return "the stacks of \(name) (process \(pid)) \(asItHung): \(kept(stacks))"
    }.joined(separator: "\n")
  } catch {
    return "the stacks of the run's apps were not taken: \(error)"
  }
}

/// Compared by the caller and never told: what is told of a text goes through `cutWithoutKeys`.
func lastLine(of file: FileHandle) throws -> String {
  let end = try file.seekToEnd()
  try file.seek(toOffset: end - min(end, 4096))
  let text = String(decoding: try file.readToEnd() ?? Data(), as: UTF8.self)
  return text.split(whereSeparator: \.isNewline).suffix(1).joined()
}

/// Tells the time the bounds of a step's program, or of one that `reading` reads, are counted by: the system's, but in a
/// test that makes a bound run out at a moment of its own.
package typealias ClockOfBounds = @Sendable () -> ContinuousClock.Instant

/// What a `swift-test` with no `"stops-when-silent"` is told, as the step begins and once more where it came to its
/// `"stops-after"`: this version takes the key as lacking, as 0.58.0, installed, refuses it on a `"swift-test"`, so a test that
/// hangs is ended by `"stops-after"` alone, the library's `programTimeBound` where none is written; the text to write is the
/// refusal's that `refuseTheSilenceOfSwiftTests` gave before this version, which the next gives again. The value it names is
/// one OneGate takes: under the step's `"stops-after"`, and where that is 1 s, under which no whole number of seconds is, the
/// text raises that bound.
private func saidOfNoSilence(of entry: DescribedEntry) -> String {
  let key = DescriptionKey.stopsWhenSilent.rawValue
  let after = DescriptionKey.stopsAfter.rawValue
  let whole = entry.stopsAfter ?? Int(programTimeBound / .seconds(1))
  let fix =
    whole > 1
    ? "write \"\(key)\": \(min(120, whole / 2))"
    : "no whole number of seconds is under 1, so raise \"\(after)\" and write \"\(key)\" under it, as \"\(after)\": 2 and \"\(key)\": 1"
  return
    "\(entry.name) has no \"\(key)\" written, so a test that hangs is ended by \"\(after)\" alone, after \(whole) s"
    + "\(entry.stopsAfter == nil ? ", the library's bound where none is written" : ""): \(fix), which ends the "
    + "step once no test began or ended for that long in its event stream, above the longest time in which one test of it runs "
    + "alone (one-gate times names the slowest); the next version of OneGate refuses a \"swift-test\" without it"
}

/// What ends a `swift-test` whose tests fell silent: no test, or case of one, began or ended in Swift Testing's event stream
/// at `events` for `silentFor`, counted from the first record of a test on (`TestsUnderWay`). No other kind's runner tells
/// OneGate of each test while the step runs.
package struct SilentTests: Sendable {
  package let events: String
  package let silentFor: Duration

  package init(events: String, silentFor: Duration) {
    (self.events, self.silentFor) = (events, silentFor)
  }
}

/// The log of a step's program, of both its streams, as each reader of one looks through it for what the program's
/// tests did. As the other `attemptInOneLog`, but with no bound of its length, with the times
/// of its tests given to the run's timer, and with `silence` ended too once it printed nothing for that many seconds, its first line
/// waited for as any other. One past a bound is ended by `asItHangs`, whose words are shown with the refusal, and let
/// go of where that is nil. With `telling`, the file of a lock, those that wait for it are told how long the program has
/// printed nothing. With `silentTests`, a `swift test` in whose event stream no test began or ended for that long is ended
/// as `asItHangs` does, and the step is refused with the tests under way (`TestsSilent`); the program is then given the
/// temporary folder `tmp` of this call's own, unless `environment` names a `TMPDIR`, which is the folder where SwiftPM
/// keeps the stream of each test product's process meanwhile (`EventStreamsOfARunFollowed`). Both bounds go by `clock`; but
/// where none of `silence`, `asItHangs`, `silentTests` and `telling` is given: ProcessRunner waits then, by the system's.
/// Where `silentTests` ends the call by its refusal, by the silence of the tests or by a record of their stream that was not read,
/// nothing of what the program printed comes back to the caller: `tellingWarningsOf` is given it first, that the caller tells
/// what it has to of it, as the warnings its tests recorded (`test(_:_)` of a `DescribedSwiftTest` above).
func attemptInOneLog(
  _ words: [String], in folder: String, environment: [String: String],
  stoppingAfter bound: Duration,
  orSilentFor silence: Int?, fix: String, asItHangs: EndOfOneThatHangs?, telling: String? = nil,
  silentTests: SilentTests? = nil, clock: ClockOfBounds = { .now },
  tellingWarningsOf: (String) -> Void = { _ in }
) throws -> (end: End, log: String) {
  if silence == nil, asItHangs == nil, telling == nil, silentTests == nil {
    let (end, log) = try attemptInOneLog(
      words, in: folder, environment: .ofThisProcess(adding: environment), outputUpTo: .max,
      stoppingAfter: bound)
    RunTimer.current?.tests(in: log)
    return (end, log)
  }
  return try inFolder { scratch in
    let file = "\(scratch)/output"
    func endAsItHangs(
      _ program: consuming Running, printingTo output: FileHandle
    ) throws -> (text: String, seen: String, stop: Stop) {
      if let asItHangs {
        let (text, seen, stop) = try asItHangs(program, output)
        return (text, seen.isEmpty ? "" : "\n\(seen)", stop)
      }
      let stop = try program.stop()
      return (try trimmedText(of: output), "", stop)
    }
    var toTheLine = telling.map { SilenceToldToThoseThatWait(under: $0, at: clock()) }
    defer { toTheLine?.end() }
    var environment = environment
    if silentTests != nil {
      // where SwiftPM keeps the stream of each test product's process: a folder of this call's own, that none else writes in,
      // unless the entry names one
      let temporary = environment["TMPDIR"] ?? "\(scratch)/tmp"
      if environment["TMPDIR"] == nil {
        try FileManager.default.createDirectory(
          atPath: temporary, withIntermediateDirectories: false)
      }
      environment["TMPDIR"] = temporary
    }
    var streams = silentTests.map {
      EventStreamsOfARunFollowed(given: $0.events, temporary: environment["TMPDIR"])
    }
    var underWay = TestsUnderWay()
    // a bound of silence is looked for at least four times within it, and at most once a second
    let silenceBound = silence.map(Duration.seconds) ?? silentTests?.silentFor
    var program = try Running(
      words, in: folder, environment: .ofThisProcess(adding: environment), output: .file(file),
      errors: .file(file))
    // once for every look and for the end, as this process may have no file left to open by then, and what a run that hangs
    // printed is what tells why
    let output = try fileHandle(toRead: file)
    defer { try? output.close() }
    var silenceSoFar = SilenceOfAProgram(at: clock())
    var size = UInt64(0)
    while true {
      switch try program.wait(upTo: silenceBound.map { min(.seconds(1), $0 / 4) } ?? .seconds(1)) {
      case .ended(let end):
        let text = try trimmedText(of: output)
        RunTimer.current?.tests(in: text)
        return (end, text)
      case .running(let still): program = still
      }
      let now = clock()
      let printed = try output.seekToEnd()
      // neither bound counts the time another project's tests take
      if let waited = try silenceSoFar.look(
        at: now, printed: printed != size,
        waits: { try lastLine(of: output).contains(waitsForTheScreen) })
      {
        TimeOfAStep.current?.waited(waited, for: "the machine's screen")
      }
      toTheLine?.look(at: now, printed: printed != size)
      size = printed
      // by the clock of the bounds, as the records are read at each look
      if let silentTests {
        underWay.read(try streams?.look() ?? [])
        // a record that could not be read, torn or too long to be held and of a kind whose whole is needed, is counted by the
        // read: from it whether a test ended is not known
        if underWay.notRead > 0 {
          let (text, seen, stop) = try endAsItHangs(program, printingTo: output)
          let end = End.stoppedByThisProcess(stop)
          tellingWarningsOf(text)
          throw Refused(
            failure(
              text, why: why(text) + seen,
              said: "swift test ended with \(end.whatHappened): "
                + saidOfARecordOfTheStreamNotRead(underWay.notRead)),
            end: end)
        }
        // taken as the decision is made, before the program is asked for its stacks and ended
        if let silentFor = underWay.silentFor(at: now), silentFor > silentTests.silentFor {
          let silent = TestsSilent(
            underWay: underWay.underWay(), silentFor: silentFor, bound: silentTests.silentFor)
          let (text, seen, stop) = try endAsItHangs(program, printingTo: output)
          let end = End.stoppedByThisProcess(stop)
          tellingWarningsOf(text)
          throw Refused(
            failure(
              text, why: why(text) + seen,
              said: "swift test ended with \(end.whatHappened), as \(silent.said)\n"
                + saidOfSilentTests(silent)),
            end: end)
        }
      }
      if silenceSoFar.ran > bound {
        let (text, seen, stop) = try endAsItHangs(program, printingTo: output)
        return (stop.past(bound), text + seen)
      }
      guard let silence, silenceSoFar.silent > .seconds(silence) else { continue }
      let (text, seen, stop) = try endAsItHangs(program, printingTo: output)
      let mayStillRun = stop.mayStillRun.map { "\n\($0)" } ?? ""
      throw Refused(
        failure(
          text, why: why(text) + seen,
          said:
            "\(named(words)) printed nothing for \(silence) s after these lines, so it was ended as hung (where what its "
            + "last line began takes longer, raise \"\(DescriptionKey.stopsWhenSilent.rawValue)\"): \(fix)"
            + saidOfTestsNotEnded(text) + saidOfWarnings(in: text).map { "\n\($0)" }.joined()
            + mayStillRun
        ))
    }
  }
}
