import Foundation

/// What an entry runs.
package enum DescribedKind: Equatable, Sendable {
  /// A program and its words; none where the entry was refused.
  case run([String])
  case swiftTest(DescribedSwiftTest)
  case xcodebuildTest(DescribedXcodebuildTest)
  case gradleTest(DescribedGradleTest)
  case nodeTest(DescribedNodeTest)
  case detekt(DescribedDetekt)
  case gradleDetekt(DescribedGradleDetekt)
  case refuseLines(DescribedLines)
}

extension DescribedEntry {
  /// The program's words, none where it is of another kind.
  var run: [String] {
    if case .run(let words) = kind { return words }
    return []
  }

  var swiftTest: DescribedSwiftTest? {
    if case .swiftTest(let tests) = kind { return tests }
    return nil
  }

  /// The folder its program starts in, from the root; nil for the root itself.
  var startsIn: String? {
    let folder =
      switch kind {
      case .swiftTest(let tests): tests.package
      case .gradleTest(let tests): tests.project
      default: folder ?? "."
      }
    return folder == "." ? nil : folder
  }

  /// Each text of the entry in which `{folder}` and `{udid}` are read.
  var filledIn: [String] {
    var texts = under + run + environment.values
    if case .xcodebuildTest(let tests) = kind { texts.append(tests.destination) }
    return texts
  }
}

/// The keys that say what an entry runs, with those of the entry that go with each beside the keys any entry takes.
private let kindsOfAnEntry: [(key: DescriptionKey, takes: Set<DescriptionKey>)] = {
  let ofAProgram: Set<DescriptionKey> = [.environment, .stopsAfter, .stopsWhenSilent]
  let ofTests = ofAProgram.union([.under, .testedBy])
  return [
    (
      .run,
      ofTests.union([
        .inFolder, .simulator, .mustFail, .prints, .leavesUnchanged, .says, .printsItsFix,
      ])
    ),
    // swift test writes what its tests print in blocks, so it is silent while they run: its event stream tells of each test
    // as it begins and ends, by which its "stops-when-silent" is held, which each of the kind is to write, though this version
    // takes an entry without it (DescriptionReader.refuseTheSilenceOfSwiftTests)
    (.swiftTest, ofTests.union([.simulator])),
    (.xcodebuildTest, ofTests.union([.simulator])),
    (.gradleTest, ofTests),
    (.nodeTest, ofTests.union([.inFolder])),
    (.detekt, []),
    (.gradleDetekt, []),
    (.refuseLines, []),
  ]
}()

/// Those that an entry names, one where it is right.
func kindsWritten(in fields: Fields) -> [(key: DescriptionKey, takes: Set<DescriptionKey>)] {
  kindsOfAnEntry.filter { fields.members[$0.key] != nil }
}

extension DescriptionReader {
  mutating func kind(of fields: Fields) -> DescribedKind {
    let written = kindsWritten(in: fields)
    if written.isEmpty {
      refuse(
        fields.line,
        "\(fields.what) does not say what it runs: add \(kindsOfAnEntry.map(\.key.example).joined(separator: ", or "))"
      )
    }
    if written.count > 1 {
      refuse(
        fields.line(of: written[1].key),
        "\(fields.what) has both \(written.map { "\"\($0.key.rawValue)\"" }.joined(separator: " and ")), and an entry runs "
          + "one thing: write an entry for each")
    }
    guard written.count == 1, let (key, takes) = written.first else { return .run([]) }
    let ofSome = kindsOfAnEntry.reduce(into: Set<DescriptionKey>()) { $0.formUnion($1.takes) }
    for other in DescriptionKey.allCases
    where ofSome.contains(other) && !takes.contains(other) && fields.members[other] != nil {
      let with = kindsOfAnEntry.filter { $0.takes.contains(other) }.map { "\"\($0.key.rawValue)\"" }
      refuse(
        fields.line(of: other),
        "\(fields.what) has \"\(other.rawValue)\", which goes with \(with.joined(separator: ", ")) alone: delete it"
          + (other == .inFolder && key == .swiftTest
            ? ", as \"package\" names the folder its tests run in" : ""))
    }
    let kind: DescribedKind? =
      switch key {
      case .swiftTest: swiftTest(of: fields).map { .swiftTest($0) }
      case .xcodebuildTest: xcodebuildTest(of: fields).map { .xcodebuildTest($0) }
      case .gradleTest: gradleTest(of: fields).map { .gradleTest($0) }
      case .nodeTest: nodeTest(of: fields).map { .nodeTest($0) }
      case .detekt: detekt(of: fields).map { .detekt($0) }
      case .gradleDetekt: gradleDetekt(of: fields).map { .gradleDetekt($0) }
      case .refuseLines: refuseLines(of: fields).map { .refuseLines($0) }
      default: texts(.run, of: fields).map { .run($0) }
      }
    return kind ?? .run([])
  }

  /// The object of a kind's own keys; a key of `needed` it lacks is refused.
  private mutating func own(
    _ key: DescriptionKey, of fields: Fields, in place: DescribedPlace, needed: [DescriptionKey]
  ) -> Fields? {
    guard let value = fields.members[key],
      let own = self.fields(of: value, what: "\"\(key.rawValue)\" of \(fields.what)", in: place)
    else { return nil }
    refuseWithout(needed, own)
    return own
  }

  private mutating func refuseWithout(_ needed: [DescriptionKey], _ own: Fields) {
    for key in needed where own.members[key] == nil {
      refuse(own.line, "\(own.what) has no \"\(key.rawValue)\": add \(key.example)")
    }
  }

  private mutating func refuseUnlessInTheRepository(
    _ paths: [String], _ key: DescriptionKey, of own: Fields
  ) {
    for path in paths where !files.contains(where: { isInside($0, folder: path) }) {
      refuse(
        own.line(of: key),
        "\(own.what) names \"\(path)\" in \"\(key.rawValue)\", which is no file of the repository: \(pathToWrite(for: path))"
      )
    }
  }

  // MARK: xcodebuild-test

  private mutating func xcodebuildTest(of fields: Fields) -> DescribedXcodebuildTest? {
    guard
      let own = own(
        .xcodebuildTest, of: fields, in: .xcodebuildTest,
        needed: [.project, .scheme, .destination, .derivedData]),
      let project = text(.project, of: own), let scheme = text(.scheme, of: own),
      let destination = text(.destination, of: own), let derivedData = text(.derivedData, of: own)
    else { return nil }
    if !project.hasSuffix(".xcodeproj") || !isAPathFromTheRoot(project) {
      refuse(
        own.line(of: .project),
        "\(own.what) names the project \"\(project)\": write the path of its .xcodeproj from the root, as "
          + DescriptionKey.project.example)
    }
    if !isAPathFromTheRoot(derivedData) {
      refuse(
        own.line(of: .derivedData),
        "\(own.what) builds in \"\(derivedData)\", which is no path from the repository's root: write a folder git ignores, "
          + "as \(DescriptionKey.derivedData.example)")
    }
    return DescribedXcodebuildTest(
      project: project, scheme: scheme, destination: destination, derivedData: derivedData,
      onlyTesting: texts(.onlyTesting, of: own) ?? [],
      skipTesting: texts(.skipTesting, of: own) ?? [])
  }

  mutating func refuseAKindOfAnotherSystem(
    _ entry: DescribedEntry, _ fields: Fields, in part: DescribedPart, systems: [GateSystem]
  ) {
    guard case .xcodebuildTest = entry.kind, (entry.onlyOn ?? part.onlyOn) != .macOS,
      systems.contains(.linux)
    else { return }
    refuse(
      fields.line(of: .xcodebuildTest),
      "\(fields.what) runs xcodebuild, which a Mac alone has, and runs on linux too: add \"only-on\": \"macOS\""
    )
  }

  // MARK: gradle-test, gradle-detekt

  private mutating func gradleProject(of own: Fields) -> (project: String, task: String)? {
    guard let project = text(.project, of: own), let task = text(.task, of: own) else { return nil }
    if !files.contains(inPackage(project, "gradlew")) {
      refuse(
        own.line(of: .project),
        "\(own.what) names the project \"\(project)\", and the repository has no \(inPackage(project, "gradlew")): write the "
          + "folder of the Gradle project, which holds its wrapper, from the root, as \"android\"")
    }
    return (project, task)
  }

  private mutating func gradleTest(of fields: Fields) -> DescribedGradleTest? {
    guard
      let own = own(
        .gradleTest, of: fields, in: .gradleTest, needed: [.project, .task, .sources]),
      let (project, task) = gradleProject(of: own), let sources = texts(.sources, of: own)
    else { return nil }
    refuseUnlessInTheRepository(sources, .sources, of: own)
    let tests = DescribedGradleTest(project: project, task: task, sources: sources)
    if tests.files(among: files).isEmpty {
      refuse(
        own.line(of: .sources),
        "\(own.what) counts the tests declared in \(quoted(sources)), which hold no .kt or .java file: name the folder of the "
          + "test's sources")
    }
    return tests
  }

  private mutating func gradleDetekt(of fields: Fields) -> DescribedGradleDetekt? {
    guard
      let own = own(
        .gradleDetekt, of: fields, in: .gradleDetekt, needed: [.project, .task, .plant]),
      let (project, task) = gradleProject(of: own), let plant = plant(of: own)
    else { return nil }
    return DescribedGradleDetekt(project: project, task: task, plant: plant)
  }

  // MARK: node-test

  private mutating func nodeTest(of fields: Fields) -> DescribedNodeTest? {
    guard let own = own(.nodeTest, of: fields, in: .nodeTest, needed: [.among]),
      let among = texts(.among, of: own)
    else { return nil }
    let tests = DescribedNodeTest(among: among, except: texts(.except, of: own) ?? [])
    refuseUnlessInTheRepository(tests.among, .among, of: own)
    refuseUnlessInTheRepository(tests.except, .except, of: own)
    let held = tests.files(among: files)
    let empty = among.filter { place in !held.contains { isInside($0, folder: place) } }
    if !empty.isEmpty {
      refuse(
        own.line(of: .among),
        "\(own.what) names \(quoted(empty)) in \"among\", which hold no file of node's tests: name a folder of files that end in "
          + DescribedNodeTest.endings.joined(separator: ", "))
    }
    return tests
  }

  // MARK: detekt

  private mutating func plant(of own: Fields) -> DescribedPlant? {
    guard let value = own.members[.plant],
      let plant = self.fields(of: value, what: "\"plant\" of \(own.what)", in: .plant)
    else { return nil }
    refuseWithout([.kotlinPackage, .folder], plant)
    guard let package = text(.kotlinPackage, of: plant), let folder = text(.folder, of: plant)
    else { return nil }
    refuseUnlessInTheRepository([folder], .folder, of: plant)
    return DescribedPlant(package: package, folder: folder)
  }

  /// The file of the repository that says which version is built with, and the text it says it in.
  private mutating func chosen(by own: Fields) -> DescribedChoice? {
    guard let file = text(.file, of: own), let holds = text(.holds, of: own) else { return nil }
    if !files.contains(file) {
      refuse(
        own.line(of: .file),
        "\(own.what) names \"\(file)\" in \"file\", which is no file of the repository: \(pathToWrite(for: file))"
      )
    }
    return DescribedChoice(file: file, holds: holds, line: own.line(of: .holds))
  }

  /// The version detekt reads the sources as, which the text that chooses it names, or the file could move to another
  /// and hold that text still.
  private mutating func jvmTarget(of detekt: Fields) -> DescribedJvmTarget? {
    guard let value = detekt.members[.jvmTarget],
      let own = self.fields(of: value, what: "\"jvm-target\" of \(detekt.what)", in: .jvmTarget)
    else { return nil }
    refuseWithout([.version, .file, .holds], own)
    guard let version = text(.version, of: own), let choice = chosen(by: own) else { return nil }
    let target = DescribedJvmTarget(version: version, chosenBy: choice)
    if !target.isNamedByItsChoice {
      refuse(
        own.line(of: .holds),
        "\(own.what) has \"version\" \(version) and \"holds\" \"\(choice.holds)\", which does not name \(version), so \(choice.file) "
          + "could hold it and build for another: write in \"holds\" the text there that says \(version), as "
          + "JvmTarget.JVM_\(version.replacing(".", with: "_"))")
    }
    return target
  }

  private mutating func detekt(of fields: Fields) -> DescribedDetekt? {
    guard
      let own = own(
        .detekt, of: fields, in: .detekt, needed: [.sourceSets, .jars, .jvmTarget, .plant])
    else { return nil }
    // one that is refused is refused with the rest of the file
    let jvmTarget = jvmTarget(of: own)
    var sourceSets: [[String]] = []
    var jars: [DescribedJar] = []
    var androidPlatform: DescribedAndroidPlatform?
    for value in list(.sourceSets, of: own) ?? [] {
      guard let set = texts(.sourceSets, in: value, of: own) else { continue }
      refuseUnlessInTheRepository(set, .sourceSets, of: own)
      refuseASetDetektCannotRead(set, of: own)
      sourceSets.append(set)
    }
    for value in list(.jars, of: own) ?? [] {
      guard let jar = self.fields(of: value, what: "a jar of \(own.what)", in: .jar) else {
        continue
      }
      refuseWithout([.url, .sha256, .file, .holds], jar)
      guard let url = text(.url, of: jar), let sha256 = text(.sha256, of: jar),
        let choice = chosen(by: jar)
      else { continue }
      jars.append(DescribedJar(url: url, sha256: sha256, chosenBy: choice))
    }
    if let value = own.members[.androidPlatform],
      let platform = self.fields(
        of: value, what: "\"android-platform\" of \(own.what)", in: .androidPlatform)
    {
      refuseWithout([.name, .file, .holds], platform)
      if let name = text(.name, of: platform), let choice = chosen(by: platform) {
        androidPlatform = DescribedAndroidPlatform(name: name, chosenBy: choice)
      }
    }
    guard let plant = plant(of: own) else { return nil }
    let setOfThePlant = sourceSets.firstIndex { set in
      set.contains { isInside(plant.folder, folder: $0) }
    }
    guard let setOfThePlant else {
      refuse(
        own.line(of: .plant),
        "\(own.what) plants in \"\(plant.folder)\", which stands in none of its \"source-sets\", so no run would read it: name "
          + "a folder in one of \(quoted(sourceSets.flatMap(\.self)))")
      return nil
    }
    guard let jvmTarget else { return nil }
    return DescribedDetekt(
      sourceSets: sourceSets, jars: jars, androidPlatform: androidPlatform, jvmTarget: jvmTarget,
      plant: plant, setOfThePlant: setOfThePlant)
  }

  private mutating func refuseASetDetektCannotRead(_ set: [String], of own: Fields) {
    let empty = set.filter { path in
      !files.contains {
        isInside($0, folder: path) && ($0.hasSuffix(".kt") || $0.hasSuffix(".kts"))
      }
    }
    if !empty.isEmpty {
      refuse(
        own.line(of: .sourceSets),
        "\(own.what) reads \(quoted(empty)), which hold no Kotlin file, so detekt would find nothing there: name a folder of "
          + ".kt files, or take it out")
    }
    for (index, path) in set.enumerated() {
      for (other, holding) in set.enumerated()
      where other != index && isInside(path, folder: holding) {
        // two that are one, a / behind either or not, are told once
        if isInside(holding, folder: path), other > index { continue }
        refuse(
          own.line(of: .sourceSets),
          "\(own.what) names \"\(path)\" in a set that holds \"\(holding)\" too, so detekt would read it twice: take \"\(path)\" out"
        )
      }
    }
  }

  // MARK: what a step reads

  /// What a Gradle build is made of: its project's folder, and for one at the root, where every file would be in it, the
  /// wrapper and the build's own files.
  private func builtFrom(gradle project: String) -> [String] {
    if project != "." { return [project] }
    return files.filter { file in
      ["gradle.properties", "gradlew"].contains(file) || file.hasPrefix("gradle/")
        || ((file.hasSuffix(".gradle") || file.hasSuffix(".gradle.kts")) && !file.contains("/"))
    }
  }

  /// What an Xcode project is, or is made from; its targets' sources are named in it alone.
  private func madeFrom(xcode project: String) -> [String] {
    let folder = project.split(separator: "/").dropLast().joined(separator: "/")
    let written = inPackage(folder.isEmpty ? "." : folder, "project.yml")
    return files.filter { $0 == written || isInside($0, folder: project) }
  }

  /// What a kind reads that its entry's "reads" do not hold, so that a change there would not run the entry.
  mutating func refuseWhatIsNotRead(by entry: DescribedEntry, _ fields: Fields) {
    guard let reads = entry.reads else { return }
    let read: [String] =
      switch entry.kind {
      case .run, .swiftTest: []
      case .xcodebuildTest(let tests): madeFrom(xcode: tests.project)
      case .refuseLines(let lines): lines.among.filter { $0 != DescribedLines.everywhere }
      case .nodeTest(let tests): tests.among
      case .gradleTest(let tests): builtFrom(gradle: tests.project) + tests.sources
      case .gradleDetekt(let detekt):
        builtFrom(gradle: detekt.project) + [detekt.plant.folder]
      case .detekt(let detekt):
        detekt.sourceSets.flatMap(\.self) + detekt.jars.map(\.chosenBy.file)
          + [detekt.androidPlatform?.chosenBy.file, detekt.jvmTarget.chosenBy.file].compactMap(
            \.self)
      }
    if case .refuseLines(let lines) = entry.kind, lines.among.contains(DescribedLines.everywhere) {
      refuse(
        fields.line(of: .reads),
        "\(fields.what) reads every file of the repository, so its \"reads\" leave some out: "
          + (fields.members[.check] == nil
            ? "write it as a check, which runs each time, or give it \(DescriptionKey.alwaysRuns.example) in place of them"
            : "delete them, and write it in a part of its own where the rest of this one is to be skipped")
      )
      return
    }
    let missing = Array(Set(read.filter { path in !reads.contains { isInside(path, folder: $0) } }))
      .sorted()
    if missing.isEmpty { return }
    refuse(
      fields.line(of: .reads),
      "\(fields.what) reads \(quoted(missing)), which its \"reads\" do not hold, so a change there would not run the \(fields.noun): add "
        + "\(quoted(missing)) to them")
  }

  // MARK: refuse-lines

  mutating func refuseLines(of fields: Fields) -> DescribedLines? {
    guard let value = fields.members[.refuseLines],
      let own = self.fields(
        of: value, what: "\"refuse-lines\" of \(fields.what)", in: .refuseLines)
    else { return nil }
    for key in [DescriptionKey.pattern, .among] where own.members[key] == nil {
      refuse(own.line, "\(own.what) has no \"\(key.rawValue)\": add \(key.example)")
    }
    let among = texts(.among, of: own) ?? []
    let except = texts(.except, of: own) ?? []
    let everywhere = DescribedLines.everywhere
    refuseUnlessInTheRepository(among.filter { $0 != everywhere }, .among, of: own)
    refuseUnlessInTheRepository(except, .except, of: own)
    for path in except {
      if among.contains(where: { $0 == path || isInside($0, folder: path) }) {
        refuse(
          own.line(of: .except),
          "\(own.what) excepts \"\(path)\", which holds all it reads of \(quoted(among.filter { isInside($0, folder: path) })), so "
            + "it refuses nothing there: take it out of \"among\", or except the files alone")
      } else if !among.contains(where: { $0 == everywhere || isInside(path, folder: $0) }) {
        refuse(
          own.line(of: .except),
          "\(own.what) excepts \"\(path)\", which stands in none of \(quoted(among)), so it is not read: delete it"
        )
      }
    }
    guard let pattern = text(.pattern, of: own) else { return nil }
    do {
      if try expression(of: pattern).firstMatch(in: "") != nil {
        refuse(
          own.line(of: .pattern),
          "\"pattern\" of \(own.what) takes a part of no length, so it would refuse every line: write one that takes at least a "
            + "letter, as \(DescriptionKey.pattern.example)")
      }
    } catch {
      refuse(
        own.line(of: .pattern),
        "\"pattern\" of \(own.what) is no regular expression (\(error)): mend it, a backslash written twice in JSON, as "
          + DescriptionKey.pattern.example)
    }
    let lines = DescribedLines(
      pattern: pattern, among: among, endings: texts(.endings, of: own) ?? [], except: except)
    // a place where no file stands is refused above, and with no "endings" each other gives one
    let there = files.filter { file in
      among.contains { $0 == everywhere || isInside(file, folder: $0) }
    }
    if !there.isEmpty, !there.contains(where: lines.reads) {
      let endings = Set(there.map { ($0 as NSString).pathExtension }.filter { !$0.isEmpty })
        .sorted().prefix(5).map { ".\($0)" }
      refuse(
        own.line(of: .endings),
        "\(own.what) reads no file: none of \(quoted(among)) has a name that ends in \(quoted(lines.endings)): "
          + (endings.isEmpty
            ? ""
            : "write how the names of those it is to read end, as \(quoted(endings)) there, or ")
          + "delete \"\(DescriptionKey.endings.rawValue)\" to read them all")
    }
    return lines
  }

  mutating func swiftTest(of fields: Fields) -> DescribedSwiftTest? {
    guard let value = fields.members[.swiftTest],
      let own = self.fields(of: value, what: "\"swift-test\" of \(fields.what)", in: .swiftTest)
    else { return nil }
    guard let package = text(.package, of: own) else {
      if own.members[.package] == nil {
        refuse(
          own.line,
          "\(own.what) names no package: add \(DescriptionKey.package.example), or \"package\": \".\" for the one at the root"
        )
      }
      return nil
    }
    if !files.contains(inPackage(package, "Package.swift")) {
      refuse(
        own.line(of: .package),
        "\(own.what) names the package \"\(package)\", and the repository has no \(inPackage(package, "Package.swift")): write "
          + "the folder that holds the Package.swift, from the root, or \".\" for the root itself")
    }
    var tests = DescribedSwiftTest(package: package)
    tests.targets = texts(.targets, of: own) ?? []
    tests.suites = texts(.suites, of: own) ?? []
    tests.oneAtATime = holds(.oneAtATime, of: own)
    tests.testsPerCore = number(.testsPerCore, of: own, wanted: "a whole number of tests over 0")
    tests.buildSystem = text(.buildSystem, of: own)
    let buildSystems = ["native", "swiftbuild"]
    if let written = tests.buildSystem, !buildSystems.contains(written) {
      refuse(
        own.line(of: .buildSystem),
        "\(own.what) is built by \"\(written)\", which is none of SwiftPM's build systems: write one of \(quoted(buildSystems))"
      )
    }
    refuseTwice(tests.targets, .targets, of: own)
    refuseTwice(tests.suites, .suites, of: own)
    if !tests.suites.isEmpty, tests.targets.count != 1 {
      refuse(
        own.line(of: .suites),
        "\(own.what) names suites and \(tests.targets.count) targets, and a suite is one target's: name the one target they "
          + "stand in, and write an entry for each other")
    }
    if tests.oneAtATime, tests.testsPerCore != nil {
      refuse(
        own.line(of: .testsPerCore),
        "\(own.what) has both \"one-at-a-time\" and \"tests-per-core\", which each say how many tests run at once: delete one"
      )
    }
    return tests
  }

  /// The options of a `swift build --build-tests` with their values; nil for other words, and for any option but those
  /// that leave the build where `swift test --skip-build` looks for it.
  private func optionsOfATestBuild(_ words: [String]) -> [String: String]? {
    guard words.starts(with: ["swift", "build"]), words.contains("--build-tests") else {
      return nil
    }
    var left = words.dropFirst(2).filter { $0 != "--build-tests" }[...]
    var given: [String: String] = [:]
    while let option = left.popFirst() {
      guard ["--build-system", "--package-path"].contains(option), let value = left.popFirst()
      else {
        return nil
      }
      given[option] = value
    }
    return given
  }

  /// `--skip-build` runs whatever build lies there, so one check before it has built the same tests the same way.
  mutating func refuseTestsNoCheckBuilds(
    _ entry: DescribedEntry, _ fields: Fields, in part: DescribedPart
  ) {
    guard let tests = entry.swiftTest else { return }
    let builds = part.checks.contains { check in
      guard !check.mustFail, let given = optionsOfATestBuild(check.run),
        package(of: check.run, in: check.folder) == (tests.package == "." ? "" : tests.package),
        check.onlyOn == nil || check.onlyOn == (entry.onlyOn ?? part.onlyOn)
      else { return false }
      return given["--build-system"] == tests.buildSystem
    }
    if builds { return }
    let words =
      ["swift", "build", "--build-tests"]
      + (tests.package == "." ? [] : ["--package-path", tests.package]) + tests.buildOptions
    refuse(
      fields.line(of: .swiftTest),
      "\(fields.what) runs the tests that a build before it made, and no check of the part \(part.name) before it builds them so: "
        + "add a check, \"run\": [\(quoted(words))]")
  }
}
