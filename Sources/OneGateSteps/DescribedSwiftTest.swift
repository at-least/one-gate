import Foundation

/// What a `swift-test` runs: the built tests of a package, of the targets named where it names any, of their suites named
/// where it names those.
package struct DescribedSwiftTest: Equatable, Sendable {
  /// Its folder from the repository's root, "." for the root itself.
  package let package: String
  var targets: [String] = []
  var suites: [String] = []
  var oneAtATime = false
  var testsPerCore: Int?
  var buildSystem: String?
  /// Of the tests it runs those alone whose names hold this, as a run by hand asks.
  package var filter: String?

  /// Those of the build whose tests are run, which the list is read by too.
  var buildOptions: [String] { buildSystem.map { ["--build-system", $0] } ?? [] }

  func holds(_ test: ListedSwiftTest) -> Bool {
    (targets.isEmpty || targets.contains(test.target))
      && (suites.isEmpty || test.suite.map(suites.contains) ?? false)
      && (filter.map(test.name.contains) ?? true)
  }

  /// The words that run it, `cores` the machine's, and `picked` those alone of the tests it holds, named one by one.
  func words(cores: Int, picked: [ListedSwiftTest]? = nil) throws(Refused) -> [String] {
    var words = ["swift", "test", "--skip-build"] + buildOptions
    if let picked {
      let pattern = "^(\(anyOf(picked.map(\.name))))(/|$)"
      // Linux takes 128 KiB in one word
      guard pattern.utf8.count < 100_000 else {
        throw Refused(
          "\(picked.count) tests have names that hold \"\(filter ?? "")\", too many to name to swift test: give a longer "
            + "text, or leave \(filterOfARunByHand) out")
      }
      words += ["--filter", pattern]
    } else if !targets.isEmpty {
      let pattern = suites.isEmpty ? "\\." : "\\.(\(anyOf(suites)))/"
      words += ["--filter", "^(\(anyOf(targets)))\(pattern)"]
    }
    if oneAtATime { words += ["--no-parallel"] }
    if let testsPerCore {
      words += ["--experimental-maximum-parallelization-width", "\(testsPerCore * cores)"]
    }
    return words
  }

  private func anyOf(_ names: [String]) -> String {
    names.map(NSRegularExpression.escapedPattern).joined(separator: "|")
  }
}

/// The check OneGate runs before the first `swift-test` of each package: every check that builds it stands before.
let testList = "test-list"

extension DescribedSwiftTest {
  /// The name of the check that lists its package's tests, the package at the root having none of its own in it.
  var listName: String {
    let folder = package == "." ? "" : "-" + package.replacing("/", with: "-")
    return testList + folder + (buildSystem.map { "-\($0)" } ?? "")
  }
}

/// A check that lists a package's tests, of a part whose entries run them.
package struct TestListOfAPart: Sendable {
  package let name: String
  package let tests: DescribedSwiftTest
  /// The other system where the entries that run the tests are all left to it, and nil else.
  package let onlyOn: GateSystem?
  /// The checks of the part that stand before it on this system.
  package let after: [String]
}

extension DescribedPart {
  /// Those of its entries, each once: it is run before the first of them, a step's after every check.
  package var testLists: [TestListOfAPart] {
    var lists: [TestListOfAPart] = []
    let entries = checks + steps
    for tests in entries.compactMap(\.swiftTest)
    where !lists.contains(where: { $0.name == tests.listName }) {
      let its = entries.filter { $0.swiftTest?.listName == tests.listName }
      let first = its.first(where: \.isHere)
      lists.append(
        TestListOfAPart(
          name: tests.listName, tests: tests, onlyOn: first == nil ? its.first?.onlyOn : nil,
          after: checks.prefix { $0.name != first?.name }.filter(\.isHere).map(\.name)))
    }
    return lists
  }
}

/// A path in a package's folder, from the repository's root.
package func inPackage(_ package: String, _ path: String) -> String {
  package == "." ? path : "\(package)/\(path)"
}

/// A test as `swift test list` lists it.
package struct ListedSwiftTest: Equatable {
  package let target: String
  /// The outermost type that holds it; nil for a function of the file's own.
  let suite: String?
  /// As it is listed, with its target, but for the file that tells two of one name apart.
  package let name: String
}

extension Description {
  /// Every `swift-test` of `package`, of a check or a step of any part, with the system its entry runs on alone.
  private func swiftTests(of package: String) -> [(
    entry: String, on: GateSystem?, tests: DescribedSwiftTest
  )] {
    parts.flatMap { part in
      (part.checks + part.steps).compactMap { entry in
        guard let tests = entry.swiftTest, tests.package == package else { return nil }
        return ("\(part.name)/\(entry.name)", entry.onlyOn ?? part.onlyOn, tests)
      }
    }
  }

  /// The test targets of `package` that entries name, each of them one of the other system's alone.
  func targetsLeftToTheOther(than system: GateSystem, of package: String) -> Set<String> {
    let entries = swiftTests(of: package)
    let here = entries.filter { $0.on == nil || $0.on == system }
    // an entry that names no target runs every one
    if here.contains(where: { $0.tests.targets.isEmpty }) { return [] }
    return Set(entries.flatMap(\.tests.targets)).subtracting(here.flatMap(\.tests.targets))
  }

  /// Refuses a test that no entry of any system runs, and a name of an entry that runs on this system which `listed`,
  /// all the package's tests here, does not hold; answers how many are left to entries of the other system.
  func refuseTestsNotRun(of package: String, listed: [ListedSwiftTest], on system: GateSystem)
    throws(Refused) -> [String: Int]
  {
    let entries = swiftTests(of: package)
    var refusals: [String] = []
    for (entry, on, tests) in entries where on == nil || on == system {
      let targets = Set(listed.map(\.target))
      for target in tests.targets where !targets.contains(target) {
        refusals.append(
          "\(entry) names the target \(target), and swift test list lists none of its tests on \(system.described): write one "
            + "of \(targets.sorted().joined(separator: ", ")), or give it \"only-on\" where the target is the other system's"
        )
      }
      let suites = Set(listed.filter { tests.targets.contains($0.target) }.compactMap(\.suite))
      for suite in tests.suites where !suites.contains(suite) && targets.contains(tests.targets[0])
      {
        refusals.append(
          "\(entry) names the suite \(suite), and swift test list lists none of its tests in \(tests.targets[0]) on "
            + "\(system.described): "
            + (suites.isEmpty
              ? "it has no suite, so put the tests in one"
              : "write one of \(suites.sorted().joined(separator: ", "))"))
      }
    }
    var left: [String: Int] = [:]
    for test in listed where !entries.contains(where: { $0.tests.holds(test) }) {
      let inSuites = entries.contains { $0.tests.targets == [test.target] }
      left[
        !inSuites
          ? "the target \(test.target)"
          : test.suite.map { "the suite \($0) of \(test.target)" }
            ?? "\(test.target) that stand in no suite", default: 0] += 1
    }
    for (name, count) in left.sorted(by: { $0.key < $1.key }) {
      refusals.append(
        "\(name): \(count) tests of the package \(package) that no \"swift-test\" of \(descriptionFile) runs: "
          + (name.hasSuffix("in no suite")
            ? "put each in a suite, and name that"
            : "name it in a step, as \(DescriptionKey.swiftTest.example)"))
    }
    if !refusals.isEmpty { throw Refused(refusals.joined(separator: "\n")) }
    var elsewhere: [String: Int] = [:]
    let here = entries.filter { $0.on == nil || $0.on == system }
    for test in listed where !here.contains(where: { $0.tests.holds(test) }) {
      elsewhere[test.target, default: 0] += 1
    }
    return elsewhere
  }

  /// Refuses a check or a step whose written "reads" leave out what its tests are built from, as the manifest says: a
  /// change there would not run it.
  func refuseReadsThatMissSources(of package: SwiftPackageRead, on system: GateSystem) throws {
    var refusals: [String] = []
    for part in parts {
      for (entry, isACheck) in part.checks.map({ ($0, true) }) + part.steps.map({ ($0, false) })
      where !entry.readsItsSources {
        guard let tests = entry.swiftTest, tests.package == package.folder,
          let reads = entry.reads, (entry.onlyOn ?? part.onlyOn).map({ $0 == system }) ?? true
        else { continue }
        let missing = try package.reads(of: tests.targets)
          .filter { path in !reads.contains { isInside(path, folder: $0) } }
        if missing.isEmpty { continue }
        refusals.append(
          "\(part.name)/\(entry.name) runs tests built from \(missing.joined(separator: " ")), which its \"reads\" do not hold, so a "
            + "change there would not run it: add \(missing.map { "\"\($0)\"" }.joined(separator: ", ")) to them"
            + (isACheck ? "" : ", or \(DescriptionKey.readsItsSources.example)"))
      }
    }
    if !refusals.isEmpty { throw Refused(refusals.joined(separator: "\n")) }
  }
}

/// Every test of a built package here, as `swift test list` lists them; one with a test target that holds no test is
/// refused, and one of XCTest's, which no count here would hold. `elsewhere` are the targets that entries of the other
/// system alone name, whose tests may all be under its `#if`.
func listedSwiftTests(
  of tests: DescribedSwiftTest, package: SwiftPackageRead, elsewhere: Set<String>
) throws
  -> [ListedSwiftTest]
{
  let list = try answer(
    ["swift", "test", "list", "--skip-build"] + tests.buildOptions, in: package.path)
  let ofXCTest = xcTests(in: list)
  guard ofXCTest.isEmpty else {
    throw Refused(
      "\(ofXCTest.joined(separator: " "))\nthe tests above are XCTest's, which a \"\(DescriptionKey.swiftTest.rawValue)\" does not "
        + "count: write them by Swift Testing")
  }
  let listed = listedSwiftTests(in: list)
  let empty = package.targets.filter { target in
    target.type == "test" && !elsewhere.contains(target.c99name)
      && !listed.contains { $0.target == target.c99name }
  }
  guard !package.targets.contains(where: { $0.type == "test" }) || empty.isEmpty else {
    throw Refused(
      "the test targets of the package \(tests.package) that hold no test, "
        + "\(empty.map { "\($0.name) (\($0.path))" }.joined(separator: ", ")): write a test in each, or delete the target from "
        + "Package.swift")
  }
  guard !listed.isEmpty else {
    // a package of no test target is refused by swift test list itself, and one that is to hold a test above
    let here = GateSystem.current.described
    let left = package.targets.filter { $0.type == "test" }.map { "\($0.name) (\($0.path))" }
    let there = GateSystem.allCases.filter { $0 != .current }.map(\.described).joined()
    throw Refused(
      "the package \(tests.package) holds no test on \(here): each of its test targets, \(left.joined(separator: ", ")), is "
        + "named in \(descriptionFile) by entries of \(there) alone. Give each "
        + "\"\(DescriptionKey.swiftTest.rawValue)\" of the package that runs on \(here) "
        + "\"\(DescriptionKey.onlyOn.rawValue)\": \"\(there)\" too, or have it name one of them "
        + "that holds a test on \(here)")
  }
  return listed
}

/// What SwiftPM says of a package and of those it takes by their folders, as far as it says what a test target is built
/// of: what a step's "reads" are held to, by `one-gate test` and by `one-gate reads` alike.
package struct SwiftPackageRead {
  package struct Target: Equatable {
    package let name: String
    package let c99name: String
    package let type: String
    /// From the package's own folder.
    package let path: String
    let uses: [String]
  }

  /// From the repository's root, "." for the root itself; whole where the package stands outside of it, as one that a
  /// run made elsewhere.
  let folder: String
  package let root: String
  /// As git lists them, from the root.
  let files: [String]
  package let targets: [Target]
  /// The packages it depends on by path, and those they do, itself left out.
  let beside: [SwiftPackageRead]

  var path: String { Self.path(of: folder, root: root) }

  private static func path(of folder: String, root: String) -> String {
    folder.hasPrefix("/") ? folder : folder == "." ? root : "\(root)/\(folder)"
  }

  /// What the tests of `named` are built from, all the package's where none is named: the manifests git lists, the
  /// folders of those targets and of each they depend on, and all a package beside it builds for others.
  package func reads(of named: [String]) throws(Refused) -> [String] {
    var waiting = named.isEmpty ? targets.filter { $0.type == "test" }.map(\.name) : named
    var seen: Set<String> = []
    var read = manifests
    while let name = waiting.popLast() {
      guard let target = targets.first(where: { $0.name == name || $0.c99name == name }) else {
        // a product of another package's name stands among what a target uses
        if named.contains(name) {
          throw Refused(
            "the package \(folder) has no target \(name) that its Package.swift declares")
        }
        continue
      }
      guard seen.insert(target.name).inserted else { continue }
      read += tracked(target.path)
      waiting += target.uses
    }
    for package in beside {
      read += package.manifests
      for target in package.targets where target.type != "test" {
        read += package.tracked(target.path)
      }
    }
    return Array(Set(read)).sorted()
  }

  private var manifests: [String] {
    let holding = folder == "." ? "" : "\(folder)/"
    return files.filter { file in
      guard file.hasPrefix(holding) else { return false }
      let name = file.dropFirst(holding.count)
      return name == "Package.swift" || name == "Package.resolved"
        || name.hasPrefix("Package@swift-") && name.hasSuffix(".swift") && !name.contains("/")
    }
  }

  /// The folder of a target, where git lists a file of it: a binary one fetched by its URL has none. One that is the
  /// repository's root itself is each file and folder there.
  private func tracked(_ path: String) -> [String] {
    if folder.hasPrefix("/") { return [] }
    let whole = pathAsGitListsIt(folder, path)
    if whole.isEmpty {
      return Array(Set(files.map { String($0.prefix { $0 != "/" }) }))
    }
    return files.contains { isInside($0, folder: whole) } ? [whole] : []
  }
}

extension SwiftPackageRead {
  /// What becomes of a dependency that stands outside the repository.
  package enum Outside {
    /// A step's "reads" cannot name what its tests read of it.
    case refused
    /// A traced run judges the repository's files alone, and what that package takes of them is among those.
    case read
  }

  /// `folder` is from the root, or whole.
  package init(_ folder: String, root: String, files: [String], outside: Outside = .refused) throws
  {
    let root = URL(fileURLWithPath: root).resolvingSymlinksInPath().path
    let folder =
      folder.hasPrefix("/") ? Self.folder(at: folder, root: root) : folder
    var seen: Set<String> = [folder]
    self = try Self.read(folder, root: root, files: files, outside: outside, seen: &seen)
  }

  private static func folder(at path: String, root: String) -> String {
    let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    if real == root { return "." }
    return real.hasPrefix("\(root)/") ? String(real.dropFirst(root.count + 1)) : real
  }

  private static func read(
    _ folder: String, root: String, files: [String], outside: Outside, seen: inout Set<String>
  ) throws -> SwiftPackageRead {
    let path = path(of: folder, root: root)
    let described = try JSONDecoder().decode(
      DescribedPackage.self,
      from: Data(try answerOfSwiftPackage(["describe", "--type", "json"], in: path).utf8))
    // which plugins a target uses is in the manifest's own dump alone
    let plugins = try pluginsOfTargets(
      dumped: Data(try answerOfSwiftPackage(["dump-package"], in: path).utf8), of: folder)
    let targets = described.targets.map { target in
      Target(
        name: target.name, c99name: target.c99name, type: target.type, path: target.path,
        uses: (target.targetDependencies ?? [])
          + (plugins[target.name] ?? []))
    }
    var beside: [SwiftPackageRead] = []
    for dependency in described.dependencies ?? [] {
      guard let there = dependency.path else { continue }
      let its = Self.folder(at: there, root: root)
      guard outside == .read || !its.hasPrefix("/") else {
        throw Refused(
          "the package \(folder) depends on the one in \(its), which is outside the repository, so what its tests read is not "
            + "known: run them by a \"\(DescriptionKey.run.rawValue)\", whose \"reads\" name what they can"
        )
      }
      guard seen.insert(its).inserted else { continue }
      let package = try read(its, root: root, files: files, outside: outside, seen: &seen)
      beside += [package] + package.beside
    }
    return SwiftPackageRead(
      folder: folder, root: root, files: files, targets: targets, beside: beside)
  }
}

/// As `swift package describe --type json` writes it, the keys read here alone.
private struct DescribedPackage: Decodable {
  package struct Target: Decodable {
    package let name: String
    package let c99name: String
    package let type: String
    package let path: String
    package let targetDependencies: [String]?

    enum CodingKeys: String, CodingKey {
      case name
      case c99name
      case type
      case path
      case targetDependencies = "target_dependencies"
    }
  }
  package struct Dependency: Decodable {
    /// Of one by its folder alone.
    package let path: String?
  }
  package let targets: [Target]
  let dependencies: [Dependency]?
}

/// The plugins each target of the package in `folder` uses, by the target's name, as `swift package dump-package` writes
/// them: {"plugin": ["Lint", null]}, the package of the plugin in the null's place where it is another's. SwiftPM has no
/// form without a name, so one that is not read is refused: taken for no plugin, its sources would be left out of what the
/// tests are built from, and a change of them would run nothing.
func pluginsOfTargets(dumped: Data, of folder: String) throws -> [String: [String]] {
  let whole = try JSONSerialization.jsonObject(with: dumped)
  let wanted =
    "OneGate reads what a step's tests are built from there, and knows the plugins of a target as "
    + #"{"plugin": ["<its name>", <its package, or null>]} alone"#
  func refused(_ found: Any?, at place: String) throws -> Refused {
    let text = try found.map {
      String(
        decoding: try JSONSerialization.data(
          withJSONObject: $0, options: [.fragmentsAllowed, .sortedKeys]), as: UTF8.self)
    }
    return Refused(
      "swift package dump-package in the package \(folder) wrote \(text ?? "nothing") as \(place): \(wanted). No text to "
        + "write in the Package.swift is known: look at what this Swift writes there, and have OneGate read it"
    )
  }
  let list = (whole as? [String: Any])?["targets"]
  guard let targets = list as? [[String: Any]] else {
    throw try refused(list, at: "its targets")
  }
  var plugins: [String: [String]] = [:]
  for target in targets {
    guard let name = target["name"] as? String else {
      throw try refused(target["name"], at: "the name of a target")
    }
    guard let used = target["pluginUsages"], !(used is NSNull) else { continue }
    guard let usages = used as? [Any] else {
      throw try refused(used, at: "the pluginUsages of the target \(name)")
    }
    plugins[name] = try usages.map { usage in
      guard let form = usage as? [String: Any], form.count == 1,
        let plugin = (form["plugin"] as? [Any])?.first as? String
      else { throw try refused(usage, at: "a plugin of the target \(name)") }
      return plugin
    }
  }
  return plugins
}

/// The word of `one-gate test --step` before the text that the names of the tests to run hold.
package let filterOfARunByHand = "--filter"
