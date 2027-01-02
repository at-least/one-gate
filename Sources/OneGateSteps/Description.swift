package import Foundation

/// What `one-gate.json` says.
package struct Description: Equatable, Sendable {
  package var systems: [GateSystem] = []
  package var lock: String?
  package var frozen: [String: String] = [:]
  package var simulatorKeepers: [String] = []
  package var notReviewed: [PathNotReviewed] = []
  package var hostsClosedToReviews: [String] = []
  package var parts: [DescribedPart] = []
}

package struct DescribedPart: Equatable, Sendable {
  package let name: String
  package let onlyOn: GateSystem?
  let why: String?
  package var checks: [DescribedEntry] = []
  package var steps: [DescribedEntry] = []
  /// The lists of tests that are asked with no entry that runs them, as a run by hand of that check alone does.
  package var testListsAlone: [DescribedSwiftTest] = []
}

/// A check or a step.
package struct DescribedEntry: Equatable, Sendable {
  package let name: String
  package let line: Int
  package var kind: DescribedKind
  var under: [String] = []
  var folder: String?
  var environment: [String: String] = [:]
  var stopsAfter: Int?
  /// A `swift-test`'s is that of its tests, held under its `stopsAfter` where written (`DescriptionReader.refuseTheSilenceOfSwiftTests`).
  var stopsWhenSilent: Int?
  package var onlyOn: GateSystem?
  var simulator: String?
  var mustFail = false
  var prints: [String] = []
  var leavesUnchanged: [String] = []
  var says: String?
  package var testedBy: [String] = []
  var why: String?
  var fix = ""
  /// Nil where a step always runs, and of a check that keeps its part from being skipped.
  package var reads: [String]?
  /// The folders of the targets its `swift-test` names, and of those they depend on, are read too.
  package var readsItsSources = false
  var onlyInAll = false
  package var ships: DescribedShipping?
  package var needs: [String] = []
  /// The entry in one line, its keys in order and those that only tell a reader something left out: what it does.
  var does = ""

  package var isHere: Bool { onlyOn == nil || onlyOn == .current }
}

package struct DescribedShipping: Equatable, Sendable {
  package let files: [String]
  let testedBy: [String]
}

extension GateSystem {
  /// As `one-gate.json` writes it.
  package var described: String {
    switch self {
    case .linux: "linux"
    case .macOS: "macOS"
    }
  }
}

/// Reads `one-gate.json`. `files` is every file of the repository, as git lists them. Each mistake is refused with its line,
/// what stands there and what to write, all of them at once, but for a text that is no JSON, which is read no further.
package func description(reading text: Data, files: [String]) throws(Refused) -> Description {
  let whole: JSONWithLines
  do {
    whole = try descriptionWithLines(text)
  } catch {
    throw Refused("\(descriptionFile):\(error.line): \(error.why)")
  }
  var reader = DescriptionReader(files: files)
  let description = reader.description(whole)
  guard reader.refusals.isEmpty else { throw reader.refused }
  return description
}

/// The members of one object, once its keys are known ones of its place.
struct Fields {
  package let what: String
  package let line: Int
  let members: [DescriptionKey: JSONWithLines]

  /// What a refusal calls an entry whose fields these are.
  var noun: String { members[.check] == nil ? "step" : "check" }

  func line(of key: DescriptionKey) -> Int { members[key]?.line ?? line }
}

/// The path from the root that a word names for a program run in `folder`, or for a file that is read from there on, ""
/// for the root itself; nil where it is outside the repository.
package func fromTheRoot(_ word: String, in folder: String?) -> String? {
  if word.hasPrefix("/") { return nil }
  var path: [Substring] = []
  for name in "\(folder ?? "")/\(word)".split(separator: "/") where name != "." {
    if name != ".." {
      path.append(name)
    } else if path.popLast() == nil {
      return nil
    }
  }
  return path.joined(separator: "/")
}

struct DescriptionReader {
  let files: [String]
  var refusals: [(line: Int, why: String)] = []

  init(files: [String]) { self.files = files }

  mutating func refuse(_ line: Int, _ why: String) { refusals.append((line, why)) }

  /// All that it refused, in the order of the lines.
  var refused: Refused {
    Refused(
      refusals.sorted { $0.line < $1.line }.map { "\(descriptionFile):\($0.line): \($0.why)" }
        .joined(separator: "\n"))
  }

  mutating func description(_ whole: JSONWithLines) -> Description {
    var made = Description()
    guard let fields = fields(of: whole, what: "the file", in: .file) else { return made }
    if let systems = self.texts(.systems, of: fields) {
      made.systems = systems.compactMap { system($0, .systems, of: fields) }
      refuseTwice(systems, .systems, of: fields)
    } else if fields.members[.systems] == nil {
      refuse(
        fields.line,
        "the file names no system its gate runs on: add \(DescriptionKey.systems.example), or one of them"
      )
    }
    if let lock = self.text(.lock, of: fields) {
      if let why = nameRefusal(lock, of: "gate lock") { refuse(fields.line(of: .lock), why) }
      made.lock = lock
    }
    made.frozen = self.textsByName(.frozen, of: fields) ?? [:]
    made.simulatorKeepers = self.texts(.simulatorKeepers, of: fields) ?? []
    made.notReviewed = self.pathsNotReviewed(of: fields)
    made.hostsClosedToReviews = self.hostsClosedToReviews(of: fields)
    guard let parts = self.list(.parts, of: fields) else {
      if fields.members[.parts] == nil {
        refuse(
          fields.line,
          "the file has no part, so its gate checks nothing: add \(DescriptionKey.parts.example)")
      }
      return made
    }
    for part in parts {
      guard let read = self.part(part, systems: made.systems) else { continue }
      if made.parts.contains(where: { $0.name == read.name }) {
        refuse(part.line, "two parts are named \(read.name): name each another way")
      }
      made.parts.append(read)
    }
    refuseBuildsOfAnotherBranch(in: made)
    return made
  }

  mutating func part(_ value: JSONWithLines, systems: [GateSystem]) -> DescribedPart? {
    guard let (name, fields) = named(value, .part, what: "part", in: .part) else { return nil }
    let onlyOn = self.onlyOn(fields, systems: systems)
    var part = DescribedPart(name: name, onlyOn: onlyOn, why: text(.why, of: fields))
    for check in list(.checks, of: fields) ?? [] {
      guard let read = entry(check, .check, in: part, systems: systems) else { continue }
      part.checks.append(read)
    }
    for step in list(.steps, of: fields) ?? [] {
      guard let read = entry(step, .step, in: part, systems: systems) else { continue }
      part.steps.append(read)
    }
    if fields.members[.checks] == nil, fields.members[.steps] == nil {
      refuse(
        fields.line,
        "the part \(name) has neither checks nor steps, so it does nothing: add \(DescriptionKey.steps.example), or "
          + "delete the part")
    }
    for entry in part.checks + part.steps
    where entry.name.hasPrefix(testList)
      && (part.checks + part.steps).contains(where: { $0.swiftTest != nil })
    {
      refuse(
        entry.line,
        "the part \(name) has an entry named \(entry.name), and the checks that list its packages' tests are named "
          + "\(testList): name this one another way")
    }
    for (index, step) in part.steps.enumerated() {
      guard let ships = step.ships else { continue }
      let later = part.steps[(index + 1)...].map(\.name)
      for suite in ships.testedBy {
        guard let its = part.steps[(index + 1)...].first(where: { $0.name == suite }) else {
          refuse(
            step.line,
            "the step \(name)/\(step.name) ships files tested by \"\(suite)\", which is no step of \(name) after it: name "
              + (later.isEmpty ? "a step, and write it after this one" : "one of \(quoted(later))"))
          continue
        }
        refuse(
          step.line, .testedBy, of: step, "the step \(name)/\(step.name)",
          namingOneOfAnotherSystem: its,
          in: part, systems: systems)
      }
    }
    return part
  }

  mutating func entry(
    _ value: JSONWithLines, _ kind: DescriptionKey, in part: DescribedPart, systems: [GateSystem]
  ) -> DescribedEntry? {
    let place: DescribedPlace = kind == .step ? .step : .check
    guard let (name, fields) = named(value, kind, what: "\(kind.rawValue) \(part.name)/", in: place)
    else { return nil }
    let what = fields.what
    let earlier = part.checks + part.steps
    if earlier.contains(where: { $0.name == name }) {
      refuse(
        value.line, "two entries of the part \(part.name) are named \(name): name each another way")
    }
    var entry = DescribedEntry(name: name, line: value.line, kind: self.kind(of: fields))
    entry.under = texts(.under, of: fields) ?? []
    entry.folder = text(.inFolder, of: fields)
    entry.environment = textsByName(.environment, of: fields) ?? [:]
    entry.stopsAfter = seconds(.stopsAfter, of: fields)
    entry.stopsWhenSilent = seconds(.stopsWhenSilent, of: fields)
    entry.onlyOn = onlyOn(fields, systems: systems)
    entry.simulator = text(.simulator, of: fields)
    entry.mustFail = holds(.mustFail, of: fields)
    entry.prints = texts(.prints, of: fields) ?? []
    entry.leavesUnchanged = texts(.leavesUnchanged, of: fields) ?? []
    entry.says = text(.says, of: fields)
    entry.testedBy = texts(.testedBy, of: fields) ?? []
    entry.why = text(.why, of: fields)
    // of a kind that does not take the key, the look at the kind says so, and here it says nothing
    let mayPrintItsFix = kindsWritten(in: fields).contains { $0.takes.contains(.printsItsFix) }
    let printsItsFix = mayPrintItsFix && holds(.printsItsFix, of: fields)
    if printsItsFix, fields.members[.fix] != nil {
      refuse(
        fields.line(of: .printsItsFix),
        "\(what) has both \"fix\" and \"prints-its-fix\", which says that the run prints what to do: delete one"
      )
    }
    if let fix = text(.fix, of: fields) {
      entry.fix = fix
    } else if printsItsFix {
      entry.fix = "do what its own lines above say"
    } else if fields.members[.fix] == nil,
      fields.members[.run] != nil || fields.members[.refuseLines] != nil
    {
      refuse(
        value.line,
        "\(what) does not say what to do when it fails: add \(DescriptionKey.fix.example), in words of this "
          + kind.rawValue
          + (mayPrintItsFix
            ? ", or \(DescriptionKey.printsItsFix.example) where each failure of its run prints its own"
            : "")
      )
    }
    entry.reads = texts(.reads, of: fields)
    for path in entry.reads ?? [] where !files.contains(where: { isInside($0, folder: path) }) {
      refuse(
        fields.line(of: .reads),
        "\(fields.what) reads \"\(path)\", which names no file of the repository: \(pathToWrite(for: path))"
      )
    }
    if kind == .step { readAStepsOwn(of: &entry, fields) }
    entry.does = whatItDoes(value)
    refuseWhatDoesNotFit(entry, fields, in: part, earlier: earlier, systems: systems)
    return entry
  }

  mutating func readAStepsOwn(of entry: inout DescribedEntry, _ fields: Fields) {
    let alwaysRuns = holds(.alwaysRuns, of: fields)
    entry.readsItsSources = holds(.readsItsSources, of: fields)
    entry.onlyInAll = holds(.onlyInAll, of: fields)
    if entry.readsItsSources {
      if entry.swiftTest == nil {
        refuse(
          fields.line(of: .readsItsSources),
          "\(fields.what) has \"\(DescriptionKey.readsItsSources.rawValue)\", which adds the folders of the targets a "
            + "\"\(DescriptionKey.swiftTest.rawValue)\" names, and has none: delete it, and name what it reads in \"reads\""
        )
      }
      // what the manifest gives is added as the step runs
      if fields.members[.reads] == nil { entry.reads = [] }
    }
    entry.needs = texts(.needs, of: fields) ?? []
    switch (fields.members[.reads] != nil || entry.readsItsSources, alwaysRuns) {
    case (false, false):
      refuse(
        fields.line,
        "\(fields.what) does not say which files it reads: add \"reads\" with each file and folder a change of which "
          + "may fail it, as \(DescriptionKey.reads.example), or \(DescriptionKey.alwaysRuns.example) where it looks at "
          + "something outside the repository")
    case (true, true):
      refuse(
        fields.line(of: .alwaysRuns),
        "\(fields.what) has both \"reads\", which says when it runs, and \"always-runs\": delete one"
      )
    default: break
    }
    if entry.onlyInAll, alwaysRuns {
      refuse(
        fields.line(of: .onlyInAll),
        "\(fields.what) has both \"only-in-all\" and \"always-runs\": give it \"reads\" in place of \"always-runs\", as "
          + "its last end is kept for the files it reads")
    }
    guard let value = fields.members[.ships],
      let ships = self.fields(of: value, what: "\"ships\" of \(fields.what)", in: .ships)
    else { return }
    for key in [DescriptionKey.files, .testedBy] where ships.members[key] == nil {
      refuse(ships.line, "\(ships.what) has no \"\(key.rawValue)\": add \(key.example)")
    }
    // each asked for once, whatever the other is, so that each mistake is said and said once
    let (files, testedBy) = (texts(.files, of: ships), texts(.testedBy, of: ships))
    for path in files ?? [] where !isAPathFromTheRoot(path) {
      refuse(
        ships.line(of: .files),
        "\(ships.what) names \"\(path)\", which is no path from the repository's root: write it as the step leaves it there, "
          + "as \(DescriptionKey.files.example)")
    }
    if let files, let testedBy {
      entry.ships = DescribedShipping(files: files, testedBy: testedBy)
    }
  }

  /// Refuses `key` of `entry`, which the refusal calls `what`, where the `other` that it names runs on one system alone and
  /// `entry` runs elsewhere too: there nothing would have run the other.
  private mutating func refuse(
    _ line: Int, _ key: DescriptionKey, of entry: DescribedEntry, _ what: String,
    namingOneOfAnotherSystem other: DescribedEntry, in part: DescribedPart, systems: [GateSystem]
  ) {
    guard let there = other.onlyOn, there != entry.onlyOn, part.onlyOn == nil, systems.count > 1
    else { return }
    refuse(
      line,
      "\(what) has \"\(key.rawValue)\" \"\(other.name)\", which runs on \(there.described) alone: give this one "
        + "\"only-on\": \"\(there.described)\" too, or take it from \"\(other.name)\"")
  }

  /// What is wrong of an entry beside its own keys' types: what it names elsewhere, and keys that go together.
  mutating func refuseWhatDoesNotFit(
    _ entry: DescribedEntry, _ fields: Fields, in part: DescribedPart, earlier: [DescribedEntry],
    systems: [GateSystem]
  ) {
    let what = fields.what
    if let folder = entry.folder,
      !files.contains(where: { isInside($0, folder: folder) && !isTheFile($0, folder) })
    {
      refuse(
        fields.line(of: .inFolder),
        "\(what) runs in \"\(folder)\", which names no folder of the repository: \(folderToWrite(for: folder))"
      )
    }
    if let onlyOn = entry.onlyOn, let parts = part.onlyOn, onlyOn != parts {
      refuse(
        fields.line(of: .onlyOn),
        "\(what) runs on \(onlyOn.described) alone, in a part that runs on \(parts.described) alone, so nothing runs it: "
          + "delete one of the two \"only-on\"")
    }
    for (key, names) in [(DescriptionKey.needs, entry.needs), (.testedBy, entry.testedBy)] {
      let can = key == .needs ? part.steps : earlier
      for name in names {
        guard let other = can.first(where: { $0.name == name }) else {
          refuse(
            fields.line(of: key),
            "\(what) has \"\(key.rawValue)\" \"\(name)\", which names no earlier \(key == .needs ? "step" : "check or step") "
              + "of the part \(part.name): "
              + (can.isEmpty
                ? "none stands before it, so write that entry before it"
                : "name one of \(quoted(can.map(\.name)))"))
          continue
        }
        refuse(
          fields.line(of: key), key, of: entry, what, namingOneOfAnotherSystem: other, in: part,
          systems: systems)
        if key == .needs {
          refuseToStandStill(entry, while: other, fields)
        } else if other.onlyInAll, !entry.onlyInAll {
          refuse(
            fields.line(of: key),
            "\(what) has \"\(key.rawValue)\" \"\(name)\", which runs in one-gate test --all alone, so a run of the changed steps "
              + "would trust the program untested: give this one \(DescriptionKey.onlyInAll.example) too, or take it from "
              + "\"\(name)\"")
        }
      }
    }
    if entry.mustFail, entry.prints.isEmpty {
      refuse(
        fields.line(of: .mustFail),
        "\(what) must fail and does not say with which words, so a failure of any cause would pass it: add "
          + DescriptionKey.prints.example)
    }
    let holdsTheID = entry.filledIn.contains { $0.contains("{udid}") }
    if entry.simulator != nil {
      if !holdsTheID {
        refuse(
          fields.line(of: .simulator),
          "\(what) is given a simulator and says nowhere which one, so it would run on another: write {udid} where its "
            + "words or \"environment\" take the id")
      }
      if (entry.onlyOn ?? part.onlyOn) != .macOS, systems.contains(.linux) {
        refuse(
          fields.line(of: .simulator),
          "\(what) is given a simulator, which a Mac alone can make, and runs on linux too: add \"only-on\": \"macOS\""
        )
      }
    }
    if entry.simulator == nil, holdsTheID {
      refuse(
        fields.line,
        "\(what) holds {udid} and has no simulator made for it: add \(DescriptionKey.simulator.example)"
      )
    }
    refuseWhatCannotStayUnchanged(entry, fields)
    refuseAProgramOfTheProject(entry.run, .run, in: entry.folder, of: entry, fields)
    refuseAProgramOfTheProject(entry.under, .under, in: entry.startsIn, of: entry, fields)
    if let verb = testWithNoTimeouts(entry.run) {
      refuse(
        fields.line(of: .run),
        "\(fields.what) runs xcodebuild \(verb) with no bound of a test, so a test that waits for ever runs on: add "
          + "\"-test-timeouts-enabled\", \"YES\" to the words of xcodebuild in its \"run\"")
    }
    refuseTestsNoCheckBuilds(entry, fields, in: part)
    refuseAKindOfAnotherSystem(entry, fields, in: part, systems: systems)
    refuseWhatIsNotRead(by: entry, fields)
    refuseTheSilenceOfSwiftTests(entry, fields)
  }

  /// A `swift-test` is held to the silence of its tests where it writes `"stops-when-silent"`, as `swift test` prints what they
  /// print in blocks: the key ends the step once no test began or ended for that long in the run's event stream, above the
  /// longest time in which one sound test of it runs alone, and with a value under that of the step's own `"stops-after"`,
  /// which is the library's `programTimeBound` where the entry gives none, as past that the step is ended anyway. The key is
  /// not required in this version, as 0.58.0, installed, refuses it on a `swift-test`, so no description could pass from one
  /// version to the other: a step without it runs, bounded by `"stops-after"` alone, and says what to write as it begins and
  /// once more where it came to that bound; the next version refuses the entry without it (plans/one-gate-binary.md). Every
  /// other kind may write the key too, of what its program printed; it is not required there.
  mutating func refuseTheSilenceOfSwiftTests(_ entry: DescribedEntry, _ fields: Fields) {
    guard entry.swiftTest != nil, let silence = entry.stopsWhenSilent else { return }
    let key = DescriptionKey.stopsWhenSilent
    let whole = entry.stopsAfter ?? Int(programTimeBound / .seconds(1))
    guard silence >= whole else { return }
    // under 1 s no whole number of seconds is, which the key takes: the bound is raised then, for one to be under it
    let fix =
      whole > 1
      ? "write one under that, as \"\(key.rawValue)\": \(whole / 2)"
      : "no whole number of seconds is under 1, so raise \"\(DescriptionKey.stopsAfter.rawValue)\" and write one under "
        + "that, as \"\(DescriptionKey.stopsAfter.rawValue)\": 2 and \"\(key.rawValue)\": 1"
    refuse(
      fields.line(of: key),
      "\"\(key.rawValue)\" of \(fields.what) is \(silence), which is not less than the \(whole) s its \"\(DescriptionKey.stopsAfter.rawValue)\" "
        + "gives the whole step\(entry.stopsAfter == nil ? ", the library's own where none is written" : ""): \(fix)"
    )
  }

  /// What an entry writes again is a file kept with the rest, and one of its `"reads"`, as an edit of it by hand is
  /// refused.
  mutating func refuseWhatCannotStayUnchanged(_ entry: DescribedEntry, _ fields: Fields) {
    let key = DescriptionKey.leavesUnchanged
    for path in entry.leavesUnchanged {
      // the system finds nothing at a file's path with a / behind it, so no change would be seen there
      if !files.contains(where: {
        isInside($0, folder: path) && !(path.hasSuffix("/") && isTheFile($0, path))
      }) {
        refuse(
          fields.line(of: key),
          "\(fields.what) leaves \"\(path)\" unchanged, which names no file of the repository: \(pathToWrite(for: path)), or "
            + "run its program once where it has not written the file yet")
      } else if let reads = entry.reads, !reads.contains(where: { isInside(path, folder: $0) }) {
        refuse(
          fields.line(of: key),
          "\(fields.what) leaves \"\(path)\" unchanged, which its \"reads\" do not hold, so an edit of it would not run the "
            + "\(fields.noun): add \"\(path)\" to them")
      }
    }
  }

  /// A program of the project is tested before what it says is trusted, and is among what the entry reads.
  mutating func refuseAProgramOfTheProject(
    _ words: [String], _ key: DescriptionKey, in folder: String?, of entry: DescribedEntry,
    _ fields: Fields
  ) {
    guard let program = words.first else { return }
    if program.split(separator: "/").contains(".build") {
      refuse(
        fields.line(of: key),
        "\(fields.what) runs \(program), which may be of a build before the last change: run it by swift run, as \"run\": "
          + "[\"swift\", \"run\", \"\(program.split(separator: "/").last ?? "")\"]")
    }
    if words.starts(with: ["swift", "run"]), entry.testedBy.isEmpty {
      refuse(
        fields.line(of: key),
        "\(fields.what) trusts a program of the project that no entry is said to test: add \"tested-by\" with the earlier "
          + "check or step that runs its tests")
    }
    guard let reads = entry.reads else { return }
    if words.starts(with: ["swift", "run"]), let package = package(of: words, in: folder) {
      let prefix = package.isEmpty ? "" : "\(package)/"
      // of its sources the step may read one target's alone
      let missing = ["\(prefix)Package.swift", "\(prefix)Sources"].filter { path in
        files.contains { isInside($0, folder: path) }
          && !reads.contains { isInside(path, folder: $0) || isInside($0, folder: path) }
      }
      if !missing.isEmpty {
        refuse(
          fields.line(of: key),
          "\(fields.what) runs a program built from \(missing.joined(separator: " and ")), which its \"reads\" do not hold, so a "
            + "change of it would not run the \(fields.noun): add \(quoted(missing)) to them")
      }
    }
    for word in words {
      guard let path = fromTheRoot(word, in: folder) else { continue }
      guard files.contains(path), !reads.contains(where: { isInside(path, folder: $0) }) else {
        continue
      }
      refuse(
        fields.line(of: key),
        "\(fields.what) runs with \(path), which its \"reads\" do not hold, so a change of it would not run the \(fields.noun): add "
          + "\"\(path)\" to them")
    }
  }

  /// The folder of the package `swift run` builds, as SwiftPM finds it: the one named, else the nearest above; nil where
  /// the repository holds none there.
  func package(of words: [String], in folder: String?) -> String? {
    let named = words.firstIndex(of: "--package-path").flatMap { words.dropFirst($0 + 1).first }
    guard var folder = fromTheRoot(named ?? ".", in: folder) else { return nil }
    while !files.contains(folder.isEmpty ? "Package.swift" : "\(folder)/Package.swift") {
      if folder.isEmpty { return nil }
      folder = folderHolding(folder)
    }
    return folder
  }

  /// A step runs whenever one it needs does: else what that one leaves changes, and this one is skipped for its own files.
  mutating func refuseToStandStill(
    _ entry: DescribedEntry, while needed: DescribedEntry, _ fields: Fields
  ) {
    guard let reads = entry.reads else { return }
    let says = "\(fields.what) has \"\(DescriptionKey.needs.rawValue)\" \"\(needed.name)\", "
    if needed.readsItsSources {
      return refuse(
        fields.line(of: .needs),
        says
          + "whose reads come of its package's manifest, so this step cannot be held to them: write that step's \"reads\" out"
      )
    }
    guard let theirs = needed.reads else {
      // a run of all runs both
      if entry.onlyInAll { return }
      return refuse(
        fields.line(of: .needs),
        says + "which always runs, so what it leaves may change while no file does: give this one "
          + "\(DescriptionKey.alwaysRuns.example) in place of \"reads\"")
    }
    let missing = theirs.filter { path in !reads.contains { isInside(path, folder: $0) } }
    if missing.isEmpty { return }
    refuse(
      fields.line(of: .needs),
      says
        + "which reads \(quoted(missing)), and its own \"reads\" do not, so a change there would run \"\(needed.name)\" and "
        + "not this step: add \(quoted(missing)) to them")
  }

  // MARK: one key's value

  mutating func onlyOn(_ fields: Fields, systems: [GateSystem]) -> GateSystem? {
    guard let name = text(.onlyOn, of: fields), let found = system(name, .onlyOn, of: fields) else {
      return nil
    }
    if !systems.isEmpty, !systems.contains(found) {
      refuse(
        fields.line(of: .onlyOn),
        "\(fields.what) runs on \(found.described) alone, which the file's \"systems\" do not name, so nothing runs it: add "
          + "\"\(found.described)\" to them")
    }
    return found
  }

  mutating func system(_ name: String, _ key: DescriptionKey, of fields: Fields)
    -> GateSystem?
  {
    if let found = GateSystem.allCases.first(where: { $0.described == name }) { return found }
    refuse(
      fields.line(of: key),
      "\"\(key.rawValue)\" of \(fields.what) names \"\(name)\", which is no system a gate runs on: write "
        + GateSystem.allCases.map { "\"\($0.described)\"" }.joined(separator: " or "))
    return nil
  }

  mutating func text(_ key: DescriptionKey, of fields: Fields) -> String? {
    guard let value = fields.members[key] else { return nil }
    if case .string(let text) = value.value, !text.isEmpty { return text }
    refuse(of: key, value, fields, wanted: "a string that is not empty")
    return nil
  }

  mutating func list(_ key: DescriptionKey, of fields: Fields) -> [JSONWithLines]? {
    guard let value = fields.members[key] else { return nil }
    if case .array(let values) = value.value, !values.isEmpty { return values }
    refuse(of: key, value, fields, wanted: "a list that is not empty")
    return nil
  }

  mutating func texts(_ key: DescriptionKey, of fields: Fields) -> [String]? {
    guard let values = list(key, of: fields) else { return nil }
    return texts(key, values, of: fields)
  }

  /// One list of a key that takes several.
  mutating func texts(
    _ key: DescriptionKey, in value: JSONWithLines, of fields: Fields
  ) -> [String]? {
    if case .array(let values) = value.value, !values.isEmpty {
      return texts(key, values, of: fields)
    }
    refuse(of: key, value, fields, wanted: "a list of lists, none empty", within: true)
    return nil
  }

  private mutating func texts(
    _ key: DescriptionKey, _ values: [JSONWithLines], of fields: Fields
  ) -> [String]? {
    var texts: [String] = []
    for value in values {
      // a word of a program may be empty, the program's name may not
      guard case .string(let text) = value.value, !text.isEmpty || key == .run && !texts.isEmpty
      else {
        refuse(of: key, value, fields, wanted: "a list of strings, none empty", within: true)
        return nil
      }
      texts.append(text)
    }
    return texts
  }

  mutating func textsByName(_ key: DescriptionKey, of fields: Fields) -> [String: String]? {
    guard let value = fields.members[key] else { return nil }
    guard case .object(let members) = value.value, !members.isEmpty else {
      refuse(of: key, value, fields, wanted: "an object that is not empty")
      return nil
    }
    var texts: [String: String] = [:]
    for member in members {
      guard case .string(let text) = member.value.value else {
        refuse(of: key, member.value, fields, wanted: "an object of strings", within: true)
        return nil
      }
      texts[member.key] = text
    }
    return texts
  }

  mutating func seconds(_ key: DescriptionKey, of fields: Fields) -> Int? {
    number(key, of: fields, wanted: "a whole number of seconds over 0")
  }

  mutating func number(_ key: DescriptionKey, of fields: Fields, wanted: String) -> Int? {
    guard let value = fields.members[key] else { return nil }
    if case .number(let digits) = value.value, let number = Int(digits), number > 0 {
      return number
    }
    refuse(of: key, value, fields, wanted: wanted)
    return nil
  }

  /// `false` is refused, as it says what leaving the key out says.
  mutating func holds(_ key: DescriptionKey, of fields: Fields) -> Bool {
    guard let value = fields.members[key] else { return false }
    if case .bool(true) = value.value { return true }
    refuse(of: key, value, fields, wanted: "true, or no such key")
    return false
  }

  mutating func refuse(
    of key: DescriptionKey, _ value: JSONWithLines, _ fields: Fields, wanted: String,
    within: Bool = false
  ) {
    let empty =
      switch value.value {
      case .string(""), .array([]), .object([]): ", empty"
      default: ""
      }
    refuse(
      value.line,
      "\"\(key.rawValue)\" of \(fields.what) \(within ? "holds" : "is") \(value.said)\(empty), and takes \(wanted): write "
        + "it as \(key.example)")
  }

  mutating func refuseTwice(_ names: [String], _ key: DescriptionKey, of fields: Fields) {
    for (index, name) in names.enumerated() where names[..<index].contains(name) {
      refuse(
        fields.line(of: key),
        "\"\(key.rawValue)\" of \(fields.what) names \"\(name)\" twice: delete one")
    }
  }

  // MARK: objects

  /// The object's name by `key` and its fields; one with no name or a name the gate's lines cannot show is refused.
  mutating func named(
    _ value: JSONWithLines, _ key: DescriptionKey, what: String, in place: DescribedPlace
  ) -> (name: String, fields: Fields)? {
    var name: String?
    if case .object(let members) = value.value,
      case .string(let text)? = members.first(where: { $0.key == key.rawValue })?.value.value,
      !text.isEmpty
    {
      name = text
    }
    let said =
      name.map { "the \(what)\(what.hasSuffix("/") ? "" : " ")\($0)" }
      ?? "\(place.rawValue) with no name"
    guard let fields = fields(of: value, what: said, in: place) else { return nil }
    guard let name else {
      if fields.members[key] == nil {
        refuse(value.line, "\(place.rawValue) has no name: add \(key.example)")
      } else {
        _ = text(key, of: fields)
      }
      return nil
    }
    if let why = nameRefusal(name, of: key.rawValue) {
      refuse(fields.line(of: key), why)
      return nil
    }
    return (name, fields)
  }

  mutating func fields(
    of value: JSONWithLines, what: String, in place: DescribedPlace
  ) -> Fields? {
    guard case .object(let members) = value.value else {
      let key = DescriptionKey.allCases.first {
        place.rawValue.hasSuffix("\"\($0.rawValue)\"")
      }
      refuse(
        value.line,
        "\(value.said) stands where \(place.rawValue) has to: write an object, \(key?.example ?? "{ … }")"
      )
      return nil
    }
    let taken = DescriptionKey.taken(in: place)
    var known: [DescriptionKey: JSONWithLines] = [:]
    for member in members {
      if let key = taken.first(where: { $0.rawValue == member.key }) {
        known[key] = member.value
        continue
      }
      let elsewhere = DescriptionKey(rawValue: member.key).map { key in
        "is a key of \(DescribedPlace.allCases.filter(key.places.contains).map(\.rawValue).joined(separator: " and ")) alone"
      }
      let near = elsewhere == nil ? nearest(to: member.key, among: taken.map(\.rawValue)) : nil
      refuse(
        member.line,
        "\(what) has the key \"\(member.key)\", which "
          + (elsewhere ?? "\(place.rawValue) does not take in OneGate \(oneGateVersion)") + ": "
          + (near.map { "write \"\($0)\"" }
            ?? "delete it, or write one that \(place.rawValue) takes: \(taken.map(\.rawValue).joined(separator: ", "))")
          // a file written for a version this machine has not yet is right as it is
          + (elsewhere == nil ? "; a key of a later OneGate needs that version installed here" : "")
      )
    }
    return Fields(what: what, line: value.line, members: known)
  }

  // MARK: words

  func quoted(_ names: [String]) -> String {
    names.map { "\"\($0)\"" }.joined(separator: ", ")
  }

  /// The folder a program is to run in, for one written that is none: a file's own folder, else the nearest folder.
  private func folderToWrite(for written: String) -> String {
    let path = files.first { isTheFile($0, written) } ?? written
    if fromTheRoot(path, in: nil) == "" {
      return "a program runs at the root with no \"in\": delete the key"
    }
    guard files.contains(path) else { return pathToWrite(for: path, among: folders, of: "folder") }
    let holding = folderHolding(path)
    return holding.isEmpty
      ? "it is a file at the root, where a program runs with no \"in\": delete the key"
      : "it is a file: write its folder, \"\(holding)\""
  }

  /// Whether `path`, as somebody wrote it, is of the file itself and of no folder: `isInside` takes one with a / behind it
  /// for the one without, each way.
  private func isTheFile(_ file: String, _ path: String) -> Bool {
    isInside(file, folder: path) && isInside(path, folder: file)
  }

  var folders: [String] {
    files.flatMap { file in
      file.indices.filter { file[$0] == "/" }.map { String(file[..<$0]) }
    }
  }

  func pathToWrite(for path: String) -> String {
    pathToWrite(for: path, among: files + folders, of: "file or folder")
  }

  /// A path as git lists it, from the root: what is wrong with how it is written, else the one of `paths` nearest to it.
  func pathToWrite(for path: String, among paths: [String], of kind: String) -> String {
    var bare = path[...]
    while bare.hasPrefix("./") || bare.hasPrefix("/") {
      bare = bare.drop { $0 == "." || $0 == "/" }
    }
    if bare != path[...], files.contains(where: { isInside($0, folder: String(bare)) }) {
      return "write it from the root with nothing before it, \"\(bare)\""
    }
    if let near = nearest(to: path, among: Array(Set(paths)).sorted()) {
      return "write \"\(near)\""
    }
    return "write a \(kind) from the root, as git ls-files prints them"
  }
}

/// An entry in one line, its keys in order, without its "why" and "fix".
private func whatItDoes(_ entry: JSONWithLines) -> String {
  guard case .object(let members) = entry.value else { return inOrder(entry) }
  let told = [DescriptionKey.why, .fix].map(\.rawValue)
  return inOrder(members.filter { !told.contains($0.key) }.map { ($0.key, $0.value) })
}

private func inOrder(_ members: [(key: String, value: JSONWithLines)]) -> String {
  "{\(members.sorted { $0.key < $1.key }.map { "\(quotedInJSON($0.key)):\(inOrder($0.value))" }.joined(separator: ","))}"
}

private func inOrder(_ value: JSONWithLines) -> String {
  switch value.value {
  case .string(let text): return quotedInJSON(text)
  case .number(let digits): return digits
  case .bool(let value): return "\(value)"
  case .null: return "null"
  case .array(let values): return "[\(values.map(inOrder).joined(separator: ","))]"
  case .object(let members): return inOrder(members.map { ($0.key, $0.value) })
  }
}
