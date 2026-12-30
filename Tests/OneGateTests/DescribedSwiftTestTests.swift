import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

private let files = [
  "README.md", "one-gate.json", "server/Package.swift", "server/Sources/Server/a.swift",
  "server/Tests/ServerTests/a.swift", "server/testdata/under.sh",
]

private let build =
  #"{"check": "build", "run": ["swift", "build", "--build-tests"], "in": "server", "fix": "mend it"}"#

/// What is refused of a file of one part, `p`, whose one step `unit` has `keys`, beside the bound of one test that a
/// `"swift-test"` needs (`aSwiftTestWithNoBoundOfOneTestIsRefusedWithTheLineToWrite`).
private func refusal(_ keys: String, checks: String = build) -> String? {
  let checks = checks.isEmpty ? "" : "\"checks\": [\(checks)], "
  let text =
    "{\"systems\": [\"linux\", \"macOS\"], \"parts\": [{\"part\": \"p\", \(checks)\"steps\": [{\"step\": \"unit\", \(keys), \"stops-after-each-test\": 60}]}]}"
  do {
    _ = try description(reading: Data(text.utf8), files: files)
    return nil
  } catch {
    return "\(error)"
  }
}

extension ListedSwiftTest {
  fileprivate init(target: String, suite: String?) {
    self.init(target: target, suite: suite, name: "\(target).\(suite.map { "\($0)/" } ?? "")a()")
  }
}

private let reads = #""reads": ["server"]"#

@Test(arguments: [
  (#""reads": ["server"], "fix": "mend it""#, "does not say what it runs: add \"run\": ["),
  (
    #""run": ["true"], "fix": "mend it", "swift-test": {"package": "server"}, "reads": ["server"]"#,
    "has both \"run\" and \"swift-test\", and an entry runs one thing: write an entry for each"
  ),
  (
    #""swift-test": {"targets": ["ServerTests"]}, "reads": ["server"]"#,
    "names no package: add \"package\": \"server\", or \"package\": \".\" for the one at the root"
  ),
  (
    #""swift-test": {"package": "."}, "reads": ["server"]"#,
    "names the package \".\", and the repository has no Package.swift: write the folder that holds the Package.swift"
  ),
  (
    #""swift-test": {"package": "server", "suites": ["A"]}, "reads": ["server"]"#,
    "names suites and 0 targets, and a suite is one target's"
  ),
  (
    #""swift-test": {"package": "server", "one-at-a-time": true, "tests-per-core": 4}, "reads": ["server"]"#,
    "has both \"one-at-a-time\" and \"tests-per-core\""
  ),
  (
    #""swift-test": {"package": "server"}, "stops-when-silent": 60, "reads": ["server"]"#,
    "has \"stops-when-silent\", which goes with \"run\", \"xcodebuild-test\", \"gradle-test\", \"node-test\" alone: delete it"
  ),
  (
    #""swift-test": {"package": "server"}, "in": "server", "reads": ["server"]"#,
    "has \"in\", which goes with \"run\", \"node-test\" alone: delete it, as \"package\" names the folder"
  ),
  (
    #""swift-test": {"package": "server"}, "must-fail": true, "prints": ["a"], "reads": ["server"]"#,
    "has \"must-fail\", which goes with \"run\" alone: delete it"
  ),
  (
    #""swift-test": {"package": "server", "build-system": "xcode"}, "reads": ["server"]"#,
    "is built by \"xcode\", which is none of SwiftPM's build systems: write one of \"native\", \"swiftbuild\""
  ),
  (
    #""swift-test": {"package": "server"}, "reads": ["server/Tests"], "under": ["testdata/under.sh"]"#,
    "runs with server/testdata/under.sh, which its \"reads\" do not hold"
  ),
  (
    #""run": ["true"], "fix": "mend it", "reads-its-sources": true"#,
    "has \"reads-its-sources\", which adds the folders of the targets a \"swift-test\" names, and has none"
  ),
  (
    #""swift-test": {"package": "server", "target": ["ServerTests"]}, "reads": ["server"]"#,
    "has the key \"target\", which \"swift-test\" does not take in OneGate \(oneGateVersion): write \"targets\""
      + "; a key of a later OneGate needs that version installed here"
  ),
])
func aSwiftTestThatCannotBeRunAsWrittenIsRefused(keys: String, why: String) {
  let refused = refusal(keys)
  #expect(refused?.contains(why) == true, "\(refused ?? "nothing was refused")")
}

@Test func aSwiftTestNeedsNoFixAndMayReadItsSourcesAlone() {
  let tests = #""swift-test": {"package": "server", "targets": ["ServerTests"]}"#
  #expect(refusal("\(tests), \(reads)") == nil)
  #expect(refusal("\(tests), \"reads-its-sources\": true") == nil)
}

/// The gate runs a check of that name itself, and its line would say either.
@Test func anEntryNamedAsTheListOfTestsIsRefused() {
  let refused = refusal(
    "\"swift-test\": {\"package\": \"server\"}, \(reads)",
    checks: build + #", {"check": "test-list", "run": ["true"], "fix": "mend it"}"#)
  #expect(refused?.contains("has an entry named test-list, and the checks that list") == true)
}

/// `--skip-build` takes whatever build lies there: one by another build system, or an old one, would pass for this one.
@Test(arguments: [
  "", build.replacing("\"in\": \"server\", ", with: ""),
  build.replacing(", \"--build-tests\"", with: ""),
  build.replacing("\"--build-tests\"", with: "\"--build-tests\", \"--build-system\", \"native\""),
  build.replacing("\"--build-tests\"", with: "\"--build-tests\", \"-c\", \"release\""),
  build.replacing("\"--build-tests\"", with: "\"--build-tests\", \"--configuration=release\""),
  build.replacing("\"--build-tests\"", with: "\"--build-tests\", \"--build-system=native\""),
  build.replacing("\"--build-tests\"", with: "\"--build-tests\", \"--scratch-path\", \"b\""),
  build.replacing("\"fix\"", with: "\"must-fail\": true, \"prints\": [\"a\"], \"fix\""),
  build.replacing("\"fix\"", with: "\"only-on\": \"linux\", \"fix\""),
])
func testsThatNoCheckBuildsTheSameWayAreRefused(checks: String) {
  let refused = refusal("\"swift-test\": {\"package\": \"server\"}, \(reads)", checks: checks)
  #expect(
    refused?.contains(
      "no check of the part p before it builds them so: add a check, \"run\": [\"swift\", \"build\", \"--build-tests\", "
        + "\"--package-path\", \"server\"]") == true, "\(refused ?? "nothing was refused")")
}

@Test func aCheckThatBuildsTheTestsTheSameWayIsFound() {
  let native = build.replacing(
    "\"--build-tests\"", with: "\"--build-tests\", \"--build-system\", \"native\""
  )
  .replacing("\"in\": \"server\", ", with: "").replacing(
    "\"build\", \"--build", with: "\"build\", \"--package-path\", \"server\", \"--build")
  #expect(
    refusal(
      "\"swift-test\": {\"package\": \"server\", \"build-system\": \"native\"}, \(reads)",
      checks: native) == nil)
}

/// Such a step would stand still while the one it needs runs, as the manifest is read once the gate runs.
@Test func aStepThatNeedsOneWhoseReadsAreTheManifestsIsRefused() {
  let refused = refusal(
    #""swift-test": {"package": "server"}, "reads-its-sources": true}, {"step": "after", "run": ["true"], "needs": ["unit"], "reads": ["server"], "fix": "f""#
  )
  #expect(
    refused?.contains("whose reads come of its package's manifest") == true, "\(refused ?? "")")
}

@Test func aSwiftTestRunsTheTestsItNamesAsItsOptionsSay() throws {
  let built = ["swift", "test", "--skip-build"]
  #expect(try DescribedSwiftTest(package: ".").words(cores: 8) == built)
  #expect(
    try DescribedSwiftTest(
      package: ".", targets: ["ATests", "BTests"], oneAtATime: true, buildSystem: "native"
    ).words(cores: 8) == built + [
      "--build-system", "native", "--filter", "^(ATests|BTests)\\.", "--no-parallel",
    ])
  #expect(
    try DescribedSwiftTest(
      package: ".", targets: ["ATests"], suites: ["One", "Two"], testsPerCore: 4
    )
    .words(cores: 8) == built + [
      "--filter", "^(ATests)\\.(One|Two)/", "--experimental-maximum-parallelization-width", "32",
    ])
}

/// A run by hand names each test its text picks, as the text may stand in a target's or a suite's name.
@Test func aFilterPicksTestsByAPartOfTheirNames() throws {
  let all = listedSwiftTests(in: "ATests.One/first()\nATests.One/second()\nBTests.first()")
  let tests = DescribedSwiftTest(package: ".", targets: ["ATests"], filter: "first")
  let chosen = all.filter(tests.holds)
  #expect(chosen.map(\.name) == ["ATests.One/first()"])
  #expect(
    try tests.words(cores: 8, picked: chosen)
      == ["swift", "test", "--skip-build", "--filter", #"^(ATests\.One\/first\(\))(/|$)"#])
  let many = Array(repeating: ListedSwiftTest(target: "ATests", suite: "One"), count: 10_000)
  #expect {
    try tests.words(cores: 8, picked: many)
  } throws: {
    "\($0)".hasPrefix("10000 tests have names that hold \"first\", too many to name to swift test")
  }
}

@Test func aListedTestsTargetAndOutermostSuiteAreRead() {
  let listed = listedSwiftTests(
    in: """
      Building for debugging...
      ATests.One/first()
      ATests.One/Inner/second(value:)
      ATests.alone()
      ATests.`a/b with words`()
      ATests.`a suite`/third()
      BTests.twice()/B.swift:12:2
      """)
  #expect(
    listed == [
      ListedSwiftTest(target: "ATests", suite: "One", name: "ATests.One/first()"),
      ListedSwiftTest(target: "ATests", suite: "One", name: "ATests.One/Inner/second(value:)"),
      ListedSwiftTest(target: "ATests", suite: nil, name: "ATests.alone()"),
      ListedSwiftTest(target: "ATests", suite: nil, name: "ATests.`a/b with words`()"),
      ListedSwiftTest(
        target: "ATests", suite: "`a suite`", name: "ATests.`a suite`/third()"),
      ListedSwiftTest(target: "BTests", suite: nil, name: "BTests.twice()"),
    ])
  #expect(xcTests(in: "ATests.Old/testOne\nATests.One/first()\n") == ["ATests.Old/testOne"])
}

/// Two steps of the package `.`: ATests on every system, and the suite Mac of CTests on macOS alone.
private func twoSteps() throws -> Description {
  try description(
    reading: Data(
      """
      {"systems": ["linux", "macOS"], "parts": [{"part": "p",
        "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}], "steps": [
        {"step": "a", "swift-test": {"package": ".", "targets": ["ATests"]}, "stops-after-each-test": 60, "always-runs": true},
        {"step": "c", "only-on": "macOS", "always-runs": true, "stops-after-each-test": 60,
          "swift-test": {"package": ".", "targets": ["CTests"], "suites": ["Mac"]}}
      ]}]}
      """.utf8), files: ["Package.swift"])
}

/// A target or a suite written later, which no step names, would be run by nobody, and nobody would be told.
@Test func aTestThatNoStepOfAnySystemRunsIsRefused() throws {
  let described = try twoSteps()
  let a = ListedSwiftTest(target: "ATests", suite: nil)
  let mac = ListedSwiftTest(target: "CTests", suite: "Mac")
  // the other system's step holds it, and this one says so
  #expect(try described.refuseTestsNotRun(of: ".", listed: [a, mac], on: .linux) == ["CTests": 1])
  let refused = #expect(throws: Refused.self) {
    try described.refuseTestsNotRun(
      of: ".",
      listed: [
        a, mac, ListedSwiftTest(target: "BTests", suite: nil),
        ListedSwiftTest(target: "CTests", suite: "New"),
        ListedSwiftTest(target: "CTests", suite: "New"),
        ListedSwiftTest(target: "CTests", suite: nil),
      ], on: .linux)
  }
  let lines = try #require(refused).description.split(separator: "\n")
  try #require(lines.count == 3, "\(lines)")
  #expect(
    lines[0].hasPrefix(
      "CTests that stand in no suite: 1 tests of the package . that no \"swift-test\" of one-gate.json runs: put each in a "
        + "suite"), "\(lines)")
  #expect(
    lines[1].hasPrefix("the suite New of CTests: 2 tests of the package . that no"), "\(lines)")
  #expect(lines[2].hasPrefix("the target BTests: 1 tests of the package . that no"), "\(lines)")
}

/// A target for one system alone is not listed on the other, where its step does not run.
@Test func aNameThatTheListDoesNotHoldIsRefusedWhereItsStepRuns() throws {
  let described = try twoSteps()
  let a = ListedSwiftTest(target: "ATests", suite: nil)
  #expect(try described.refuseTestsNotRun(of: ".", listed: [a], on: .linux) == [:])
  let target = #expect(throws: Refused.self) {
    try described.refuseTestsNotRun(of: ".", listed: [a], on: .macOS)
  }
  #expect(target?.description.contains("p/c names the target CTests, and swift test list") == true)
  let suite = #expect(throws: Refused.self) {
    try described.refuseTestsNotRun(
      of: ".", listed: [a, ListedSwiftTest(target: "CTests", suite: "Other")], on: .macOS)
  }
  #expect(suite?.description.contains("write one of Other") == true, "\(String(describing: suite))")
}

private func manifest(_ name: String, _ rest: String) -> String {
  "// swift-tools-version: 6.2\nimport PackageDescription\n\nlet package = Package(name: \"\(name)\", \(rest))\n"
}

/// What a step's tests are built from, as SwiftPM says it of packages made here: a target whose name is no identifier,
/// one in a folder of another name, a manifest of one Swift's own, and a package beside the package that one uses.
@Test func aTargetReadsAllItIsBuiltFrom() throws {
  try inRepository([
    "server/Package.swift": manifest(
      "server",
      """
      dependencies: [.package(path: "../shared")], targets: [
        .target(name: "Server", dependencies: ["Core", .product(name: "Shared", package: "shared")]),
        .target(name: "Core", path: "core"), .target(name: "Unread"),
        .testTarget(name: "a-tests", dependencies: ["Server"]), .testTarget(name: "BTests", dependencies: ["Unread"])]
      """),
    "server/Package@swift-6.4.swift": manifest(
      "server",
      """
      dependencies: [.package(path: "../shared")], targets: [
        .target(name: "Server", dependencies: ["Core", .product(name: "Shared", package: "shared")]),
        .target(name: "Core", path: "core"), .target(name: "Unread"),
        .testTarget(name: "a-tests", dependencies: ["Server"]), .testTarget(name: "BTests", dependencies: ["Unread"])]
      """),
    "server/Sources/Server/a.swift": "", "server/core/a.swift": "",
    "server/Sources/Unread/a.swift": "",
    "server/Tests/a-tests/a.swift": "", "server/Tests/BTests/a.swift": "",
    "shared/Package.swift": manifest(
      "shared",
      """
      products: [.library(name: "Shared", targets: ["Shared"])], dependencies: [.package(path: "../clibs")],
        targets: [.target(name: "Shared", dependencies: [.product(name: "C", package: "clibs")]), .testTarget(name: "SharedTests")]
      """),
    "shared/Sources/Shared/a.swift": "", "shared/Tests/SharedTests/a.swift": "",
    "clibs/Package.swift": manifest(
      "clibs",
      "products: [.library(name: \"C\", targets: [\"C\"])], targets: [.target(name: \"C\")]"),
    "clibs/Sources/C/a.swift": "", ".gitignore": ".build/\nPackage.resolved\n",
  ]) { folder in
    let package = try SwiftPackageRead(
      "server", root: folder, files: Repository(holding: folder).files())
    let a = [
      "clibs/Package.swift", "clibs/Sources/C", "server/Package.swift",
      "server/Package@swift-6.4.swift",
      "server/Sources/Server", "server/Tests/a-tests", "server/core", "shared/Package.swift",
      "shared/Sources/Shared",
    ]
    #expect(try package.reads(of: ["a-tests"]) == a)
    // as swift test list names it
    #expect(try package.reads(of: ["a_tests"]) == a)
    #expect(try package.reads(of: ["BTests"]).contains("server/Sources/Unread"))
    #expect(try package.reads(of: []).contains("server/Tests/BTests"))
    #expect(throws: Refused.self) { try package.reads(of: ["CTests"]) }

    // reads copied from another entry; a check has no key that reads them from the manifest
    for (kind, last) in [("step", ", or \"reads-its-sources\": true"), ("check", "")] {
      let tests =
        "{\"\(kind)\": \"b\", \"swift-test\": {\"package\": \"server\", \"targets\": [\"BTests\"]}, \"stops-after-each-test\": 60, "
        + "\"reads\": [\"server/Package.swift\", \"server/Sources\", \"server/Tests/a-tests\"]}"
      let build =
        #"{"check": "build", "run": ["swift", "build", "--build-tests"], "in": "server", "fix": "f"}"#
      let checks = [build] + (kind == "check" ? [tests] : [])
      let described = try description(
        reading: Data(
          """
          {"systems": ["linux", "macOS"], "parts": [{"part": "p", "checks": [\(checks.joined(separator: ", "))]\(kind == "step" ? "," : "")
            \(kind == "step" ? "\"steps\": [\(tests)]" : "")}]}
          """.utf8), files: Repository(holding: folder).files())
      #expect {
        try described.refuseReadsThatMissSources(of: package, on: .linux)
      } throws: {
        "\($0)".contains("p/b runs tests built from")
          && "\($0)".hasSuffix(
            "\"server/Tests/BTests\", \"shared/Package.swift\", \"shared/Sources/Shared\" to them\(last)"
          )
      }
    }
  }
}

/// SwiftPM holds a package's build folder locked while it builds or tests there, and another call waits for it.
@Test func aPackageIsReadWithoutItsBuildFolder() throws {
  try inRepository([
    "Package.swift": manifest("p", "targets: [.testTarget(name: \"ATests\")]"),
    "Tests/ATests/a.swift": "", ".gitignore": ".build/\nPackage.resolved\n",
  ]) { folder in
    let package = try SwiftPackageRead(
      ".", root: folder, files: Repository(holding: folder).files())
    #expect(try package.reads(of: ["ATests"]) == ["Package.swift", "Tests/ATests"])
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/.build"))
  }
}

/// An example beside a library at the root takes the library by "..".
@Test func aPackageThatTakesTheOneAtTheRootReadsItsSources() throws {
  try inRepository([
    "Package.swift": manifest(
      "lib", "products: [.library(name: \"L\", targets: [\"L\"])], targets: [.target(name: \"L\")]"),
    "Sources/L/a.swift": "", "other/a": "",
    "example/Package.swift": manifest(
      "example",
      "dependencies: [.package(name: \"lib\", path: \"..\")], targets: [.testTarget(name: \"ETests\", dependencies: [.product(name: \"L\", package: \"lib\")])]"
    ), "example/Tests/ETests/a.swift": "", ".gitignore": ".build/\nPackage.resolved\n",
  ]) { folder in
    let package = try SwiftPackageRead(
      "example", root: folder, files: Repository(holding: folder).files())
    #expect(
      try package.reads(of: ["ETests"]) == [
        "Package.swift", "Sources/L", "example/Package.swift", "example/Tests/ETests",
      ])
  }
}

/// A package of two test targets, and what its gate says as tests come and fail.
@Test func aPackagesStepsRunItsTestsAndATestNoStepNamesFailsTheGate() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let gate = """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "mend the errors"}],
      "steps": [
        {"step": "a", "swift-test": {"package": ".", "targets": ["ATests"]}, "stops-after-each-test": 60, "reads-its-sources": true},
        {"step": "b", "swift-test": {"package": ".", "targets": ["BTests"], "suites": ["One"], "one-at-a-time": true},
          "stops-after-each-test": 60, "reads": ["Package.swift", "Sources", "Tests/BTests"]},
        {"step": "c", "only-on": "\(other.described)", "swift-test": {"package": ".", "targets": ["CTests"]}, "stops-after-each-test": 60, "reads-its-sources": true}
      ]}]}

    """
  try inRepository([
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "P",
      targets: [
        .target(name: "L"), .testTarget(name: "ATests", dependencies: ["L"]),
        .testTarget(name: "BTests"), .testTarget(name: "CTests"),
      ])

    """,
    "Sources/L/L.swift": "public let one = 1\n",
    "Tests/ATests/A.swift":
      "import L\nimport Testing\n\n@Test func oneIsOne() { #expect(one == 1) }\n",
    "Tests/BTests/B.swift":
      "import Testing\n\n@Suite struct One {\n  @Test func first() {}\n  @Test func second() {}\n}\n",
    // a target whose every test is the other system's, which this one builds and lists none of
    "Tests/CTests/C.swift":
      "#if os(\(other == .linux ? "Linux" : "macOS"))\nimport Testing\n\n@Test func there() {}\n#endif\n",
    ".gitignore": ".build/\n", descriptionFile: gate,
  ]) { folder in
    func run() throws -> (status: Int32, said: [String]) {
      let repository = try Repository(holding: folder)
      let made = try description(
        reading: Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(descriptionFile)")),
        files: repository.files())
      var said: [String] = []
      let status = runGate(
        made.gateParts(), repository: folder, run: .changed
      ) { said.append("\($0)") }
      return (status, said)
    }
    let first = try run()
    #expect(first.status == 0, "\(first.said)")
    #expect(first.said.contains { $0.contains("p: test-list passed") })
    #expect(first.said.contains { $0.contains("a: 1 tests ran, as swift test list lists them") })
    #expect(first.said.contains { $0.contains("b: 2 tests ran, as swift test list lists them") })

    #expect(
      first.said.contains { $0.contains("c not run here, as it is left to \(other.rawValue)") })

    // by hand, the tests alone whose names hold a text, and none is no pass
    func byHand(_ asked: String...) throws -> (status: Int32, said: [String]) {
      let made = try description(
        reading: Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(descriptionFile)")),
        files: Repository(holding: folder).files())
      var said: [String] = []
      let status = try #require(try RunByHand(asked: ["test"] + asked, of: made))
        .run(in: folder, lock: nil) { said.append("\($0)") }
      return (status, said)
    }
    let picked = try byHand(RunByHand.step, "p/b", filterOfARunByHand, "second")
    #expect(picked.status == 0, "\(picked.said)")
    #expect(picked.said.contains { $0.contains("b: 1 tests ran, as swift test list lists them") })
    let none = try byHand(RunByHand.step, "p/b", filterOfARunByHand, "third")
    #expect(none.status == 1)
    #expect(none.said.contains { $0.contains("no test of p/b has a name that holds ") })

    // a check alone lists the tests before it runs them, as in its part's run, and the list is a check of its own
    let asACheck = gate.replacing(
      "\"fix\": \"mend the errors\"}],",
      with:
        "\"fix\": \"mend the errors\"}, {\"check\": \"b-too\", \"swift-test\": {\"package\": \".\", \"targets\": [\"BTests\"]}, \"stops-after-each-test\": 60}],"
    )
    try write([descriptionFile: asACheck], in: folder)
    let tested = try byHand(RunByHand.check, "p/b-too")
    #expect(tested.status == 0, "\(tested.said)")
    #expect(tested.said.contains { $0.contains("p: passed test-list b-too") }, "\(tested.said)")
    #expect(tested.said.contains { $0.contains("b-too: 2 tests ran, as swift test list lists") })
    #expect(tested.said.contains { $0.contains("not run: the check build, which stands before") })
    #expect(!tested.said.contains { $0.contains("build passed") }, "\(tested.said)")
    try write([descriptionFile: gate], in: folder)
    let list = try byHand(RunByHand.check, "p/test-list")
    #expect(list.status == 0, "\(list.said)")
    #expect(list.said.contains { $0.contains("p: passed test-list\")") }, "\(list.said)")
    #expect(list.said.contains { $0.contains("not run: the check build, which stands before") })
    let unknown = #expect(throws: Refused.self) { try byHand(RunByHand.check, "p/list") }
    #expect(
      unknown?.description.contains(
        "the part p has the checks p/build, p/test-list, and the steps p/a, p/b, p/c") == true)

    // the library is read by the target built from it alone, as the manifest says
    try write(["Sources/L/L.swift": "public let one = 2\n"], in: folder)
    let broken = try run()
    #expect(broken.status == 1)
    #expect(broken.said.contains { $0.contains("p: a failed") }, "\(broken.said)")

    // a run counts a test it skipped as one that passed
    let tests = try String(contentsOfFile: "\(folder)/Tests/BTests/B.swift", encoding: .utf8)
    try write(
      ["Tests/BTests/B.swift": tests.replacing("@Suite", with: "@Suite(.disabled(\"later\"))")],
      in: folder)
    let away = try run()
    #expect(away.status == 1)
    #expect(
      away.said.contains {
        $0.contains(
          /b passed no test, 2 were skipped: BTests\.[\w\/]+\(\), BTests\.[\w\/]+\(\) \(the reason given: later\): mend/
        )
      }, "\(away.said)")

    try write(
      [
        "Sources/L/L.swift": "public let one = 1\n",
        "Tests/BTests/B.swift": tests,
        "Tests/BTests/New.swift": "import Testing\n\n@Suite struct Two { @Test func third() {} }\n",
      ], in: folder)
    let unnamed = try run()
    #expect(unnamed.status == 1)
    let suiteTwo =
      "the suite Two of BTests: 1 tests of the package . that no \\\"swift-test\\\""
    #expect(unnamed.said.contains { $0.contains(suiteTwo) }, "\(unnamed.said)")
    let listed = try byHand(RunByHand.check, "p/test-list")
    #expect(listed.status == 1)
    #expect(listed.said.contains { $0.contains(suiteTwo) }, "\(listed.said)")
  }
}

@Test func theTestsOfEachTargetAreCountedAsTheCompilerBuiltThem() throws {
  try inRepository([
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "Counted",
      targets: [
        .target(name: "Counted"), .testTarget(name: "CountedTests", dependencies: ["Counted"]),
        .testTarget(name: "other-tests"),
      ])
    """,
    "Sources/Counted/Counted.swift": "public let counted = 1\n",
    "Tests/CountedTests/CountedTests.swift": "import Testing\n",
    "Tests/other-tests/OtherTests.swift": "import Testing\n\n@Test func other() {}\n",
    ".gitignore": ".build/\n",
  ]) { package in
    let read = try SwiftPackageRead(
      ".", root: package, files: Repository(holding: package).files())
    /// What a step's list check counts by, elsewhere being the targets that the other system's entries alone name.
    func listed(_ system: String? = nil, elsewhere: Set<String> = []) throws -> [String: Int] {
      let tests = DescribedSwiftTest(package: ".", buildSystem: system)
      return Dictionary(
        try listedSwiftTests(of: tests, package: read, elsewhere: elsewhere).map { ($0.target, 1) },
        uniquingKeysWith: +)
    }
    try run(
      ["swift", "build", "--build-tests", "--quiet"], in: package, output: .ofThisProcess,
      errors: .ofThisProcess)
    // the list names other_tests alone: a target it does not name is still the package's
    let refused = #expect(throws: Refused.self) { try listed() }
    #expect(
      refused?.description
        == "the test targets of the package . that hold no test, CountedTests (Tests/CountedTests): write a test in "
        + "each, or delete the target from Package.swift")
    #expect(try listed(elsewhere: ["CountedTests"]) == ["other_tests": 1])
    let empty = try attemptInOneLog(["swift", "test", "--skip-build"], in: package)
    #expect(empty.end == .exited(0))

    try write(
      [
        "Tests/CountedTests/CountedTests.swift": """
        import Testing

        @Test func one() {}

        struct Suite {
          @Test func two() {}
        }

        // a test inside a string literal is none
        let written = "@Test func three() {}"
        """
      ], in: package)
    try run(
      ["swift", "build", "--build-tests", "--quiet"], in: package, output: .ofThisProcess,
      errors: .ofThisProcess)
    let counts = try listed()
    #expect(counts == ["CountedTests": 2, "other_tests": 1])
    let ran = try attemptInOneLog(["swift", "test", "--skip-build"], in: package)
    try refuseSwiftTestsOtherThan(counts, end: ran.end, output: ran.log, listed: [])
    let short = #expect(throws: Refused.self) {
      try refuseSwiftTestsOtherThan(
        ["CountedTests": 3, "other_tests": 1], end: ran.end, output: ran.log, listed: [])
    }
    #expect(
      short?.description.hasSuffix(
        "(swift build --build-tests) when they changed after they were counted, or the run was another build's"
      ) == true)
    // the native build system runs every test target in one run, and lists the tests of its own build
    let native = ["--build-system", "native"]
    try run(
      ["swift", "build", "--build-tests", "--quiet"] + native, in: package, output: .ofThisProcess,
      errors: .ofThisProcess)
    #expect(try listed("native") == counts)
    let one = try attemptInOneLog(["swift", "test", "--skip-build"] + native, in: package)
    try refuseSwiftTestsOtherThan(counts, end: one.end, output: one.log, listed: [])
  }
}

@Test func aPackageOfNoTestTargetIsRefusedInSwiftsWords() throws {
  try inRepository([
    "Package.swift": manifest("Untested", "targets: [.target(name: \"Untested\")]"),
    "Sources/Untested/Untested.swift": "public let untested = 1\n", ".gitignore": ".build/\n",
  ]) { folder in
    let package = try SwiftPackageRead(
      ".", root: folder, files: Repository(holding: folder).files())
    let refused = #expect(throws: Refused.self) {
      try listedSwiftTests(of: DescribedSwiftTest(package: "."), package: package, elsewhere: [])
    }
    #expect(refused?.description.contains("no tests found") == true, "\(refused as Any)")
  }
}

/// Builds the package of a test target alone, whose one file is `source`, and gives what its list of tests is refused
/// with.
private func refusalOfTheList(_ source: String, elsewhere: Set<String> = []) throws -> String? {
  try inRepository([
    "Package.swift": manifest("Listed", "targets: [.testTarget(name: \"ListedTests\")]"),
    "Tests/ListedTests/a.swift": source, ".gitignore": ".build/\n",
  ]) { folder in
    try run(
      ["swift", "build", "--build-tests", "--quiet"], in: folder, output: .ofThisProcess,
      errors: .ofThisProcess)
    let package = try SwiftPackageRead(
      ".", root: folder, files: Repository(holding: folder).files())
    do {
      _ = try listedSwiftTests(
        of: DescribedSwiftTest(package: "."), package: package, elsewhere: elsewhere)
      return nil
    } catch let refused as Refused {
      return refused.description
    }
  }
}

@Test func aListThatHoldsTestsOfXCTestIsRefused() throws {
  let said = try refusalOfTheList(
    "import XCTest\n\nfinal class Old: XCTestCase {\n  func testA() {}\n}\n")
  #expect(
    said
      == "ListedTests.Old/testA\nthe tests above are XCTest's, which a \"swift-test\" does not count: write them by "
      + "Swift Testing")
}

/// The one target that holds no test is the other system's, so no target is refused for it, and the entries that run here
/// are, as none of them names a target that stands there.
@Test func aPackageWhoseListHoldsNoTestIsRefused() throws {
  let said = try refusalOfTheList("import Testing\n", elsewhere: ["ListedTests"])
  #if os(macOS)
    let (here, there) = ("macOS", "linux")
  #else
    let (here, there) = ("linux", "macOS")
  #endif
  #expect(
    said
      == "the package . holds no test on \(here): each of its test targets, ListedTests (Tests/ListedTests), is named in "
      + "one-gate.json by entries of \(there) alone. Give each \"swift-test\" of the package that runs on \(here) "
      + "\"only-on\": \"\(there)\" too, or have it name one of them that holds a test on \(here)")
}

@Test func aPackageThatTakesOneOutsideTheRepositoryByAPathIsRefused() throws {
  try inRepository([
    "Package.swift": manifest(
      "Taking", "dependencies: [.package(path: \"../kit\")], targets: [.target(name: \"Taking\")]"),
    "Sources/Taking/a.swift": "",
  ]) { folder in
    try write(
      [
        "kit/Package.swift": manifest("kit", "targets: [.target(name: \"Kit\")]"),
        "kit/Sources/Kit/k.swift": "",
      ], in: "\(folder)/..")
    let kit = URL(fileURLWithPath: "\(folder)/../kit").resolvingSymlinksInPath().path
    let refused = #expect(throws: Refused.self) {
      try SwiftPackageRead(".", root: folder, files: Repository(holding: folder).files())
    }
    #expect(
      refused?.description
        == "the package . depends on the one in \(kit), which is outside the repository, so what its tests read is not "
        + "known: run them by a \"run\", whose \"reads\" name what they can")
  }
}

@Test func aFolderOfNoPackageIsRefused() throws {
  try inRepository(["a": ""]) { folder in
    let refused = #expect(throws: Refused.self) {
      try SwiftPackageRead(".", root: folder, files: ["a"])
    }
    #expect(
      refused?.description.contains("Could not find Package.swift") == true, "\(refused as Any)")
  }
}

/// A plugin runs as what uses it is built, so its sources, and those of the tool it runs, are what the tests are built
/// from: of the package's own, and of another package in the repository, whose every source is.
@Test func thePluginsOfATargetAreAmongWhatItsTestsAreBuiltFrom() throws {
  let plugin = """
    import PackagePlugin

    @main struct Plugin: BuildToolPlugin {
      func createBuildCommands(context: PluginContext, target: Target) -> [Command] { [] }
    }

    """
  try inRepository([
    "Package.swift": manifest(
      "Linted",
      """
      dependencies: [.package(path: "other")],
      targets: [
        .executableTarget(name: "Tool"),
        .plugin(name: "Lint", capability: .buildTool(), dependencies: ["Tool"]),
        .plugin(name: "Unused", capability: .buildTool()),
        .target(name: "Linted", plugins: ["Lint", .plugin(name: "OtherLint", package: "other")]),
        .testTarget(name: "LintedTests", dependencies: ["Linted"]),
      ]
      """),
    "Sources/Tool/main.swift": "", "Plugins/Lint/a.swift": plugin,
    "Plugins/Unused/a.swift": plugin, "Sources/Linted/a.swift": "",
    "Tests/LintedTests/a.swift": "",
    "other/Package.swift": manifest(
      "other",
      """
      products: [.plugin(name: "OtherLint", targets: ["OtherLint"])],
      targets: [.plugin(name: "OtherLint", capability: .buildTool())]
      """),
    "other/Plugins/OtherLint/a.swift": plugin,
  ]) { folder in
    let package = try SwiftPackageRead(
      ".", root: folder, files: Repository(holding: folder).files())
    #expect(
      try package.reads(of: ["LintedTests"]) == [
        "Package.swift", "Plugins/Lint", "Sources/Linted", "Sources/Tool", "Tests/LintedTests",
        "other/Package.swift", "other/Plugins/OtherLint",
      ])
  }
}

/// The wait for the gate's lock is told where all else of the run is, and not to this process's own output.
@Test func aRunByHandTellsItsWaitForTheLockWhereItTellsAllElse() throws {
  let name = "test-\(UUID().uuidString)"
  let path = lockPath(ofTheGate: name)
  let gate = #"""
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "steps": [{"step": "a", "run": ["true"], "always-runs": true, "fix": "f"}]}]}

    """#
  try inRepository([descriptionFile: gate]) { folder in
    let held = Held(try takeTheLock(path))
    defer {
      held.letGo()
      removeTheLock(ofTheGate: name)
    }
    // where the wait is told elsewhere nothing here lets go, so the run is let on for the test to end and say so
    Thread.detachNewThread {
      sleep(20)
      held.letGo()
    }
    let described = try description(
      reading: Data(gate.utf8), files: Repository(holding: folder).files())
    var said: [String] = []
    let status = try #require(
      try RunByHand(asked: ["test", RunByHand.step, "p/a"], of: described)
    ).run(in: folder, lock: name) {
      said.append("\($0)")
      if said.last?.contains("waiting for the lock of the gate \(name)") == true { held.letGo() }
    }
    #expect(status == 0, "\(said)")
    for line in ["one-gate: waiting for", "one-gate: waited "] {
      #expect(said.contains { $0.contains(line) }, "\(said)")
    }
  }
}

/// A descriptor that holds a lock, closed once by whichever thread comes first.
private final class Held: Sendable {
  private let descriptor: Mutex<Int32?>
  init(_ descriptor: Int32) { self.descriptor = Mutex(descriptor) }
  func letGo() {
    descriptor.withLock {
      if let open = $0 { close(open) }
      $0 = nil
    }
  }
}
