import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func aFolderOfNoPackageIsRefused() throws {
  let folder = FileManager.default.temporaryDirectory.path
  // swift package describe fails, and its words say why
  #expect(throws: Refused.self) { _ = try swiftTests(package: "\(folder)/no-package-of-the-gate") }
}

@Test func aSwiftTestRunPassesOnlyWithOneRunOfEachCount() {
  let output = """
    ✔ Test run with 3 tests in 0 suites passed after 0.1 seconds.
    ✔ Test run with 5 tests in 1 suite passed after 0.2 seconds.
    """
  #expect(swiftTestsPassed(output, counts: [5, 3]))
  #expect(!swiftTestsPassed(output, counts: [3]))
  #expect(!swiftTestsPassed(output, counts: []))
  #expect(!swiftTestsPassed(output + "\n✔ Test run with 0 tests passed", counts: [5, 3]))
}

@Test func oneRunCannotStandForTwoTargetsOfOneCount() {
  let output = "✔ Test run with 3 tests in 0 suites passed after 0.1 seconds."
  #expect(!swiftTestsPassed(output, counts: [3, 3]))
}

@Test func oneRunOfEveryTargetsTestsPasses() {
  let output = "✔ Test run with 8 tests in 0 suites passed after 0.1 seconds."
  #expect(swiftTestsPassed(output, counts: [5, 3]))
  #expect(!swiftTestsPassed(output, counts: [5, 2]))
  let short = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(["A": 5, "B": 4], end: .exited(0), output: output, listed: [])
  }
  #expect(
    short?.description.hasSuffix(
      "no passed run held the tests of A 5, B 4, each target's in a run of its own or every target's, 9, in one: "
        + "build the tests again (swift build --build-tests) when they changed after they were counted, or the run "
        + "was another build's") == true)
}

@Test func noCountOrARunOfNoTestIsNoPass() {
  #expect(!swiftTestsPassed("", counts: []))
  // a test target that ran no test exits 0 too
  #expect(!swiftTestsPassed("✔ Test run with 0 tests passed after 0.001 seconds.", counts: [0]))
}

@Test func aRunThatFailedIsNoPass() {
  let output = "✘ Test run with 3 tests in 0 suites failed after 0.1 seconds with 1 issue."
  #expect(!swiftTestsPassed(output, counts: [3]))
}

@Test func theTestsOfEachTargetAreCountedAsTheCompilerBuiltThem() throws {
  try inFolder { package in
    try write(
      [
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
      ], in: package)
    try run(
      ["swift", "build", "--build-tests", "--quiet"], in: package, output: .ofThisProcess,
      errors: .ofThisProcess)
    // the list names other_tests alone: a target it does not name is still the package's
    let refused = #expect(throws: Refused.self) { try swiftTests(package: package) }
    #expect(
      refused?.description
        == "the test targets of \(package) that hold no test, CountedTests (Tests/CountedTests): write a test in "
        + "each, or delete the target from Package.swift; or build the tests again (swift build --build-tests) when "
        + "they were written after the last build"
    )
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
    let counts = try swiftTests(package: package)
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
    #expect(try swiftTests(package: package, options: native) == counts)
    let one = try attemptInOneLog(["swift", "test", "--skip-build"] + native, in: package)
    try refuseSwiftTestsOtherThan(counts, end: one.end, output: one.log, listed: [])
  }
}

@Test func aPackageOfNoTestTargetIsRefused() throws {
  try inFolder { package in
    try write(
      [
        "Package.swift": """
        // swift-tools-version: 6.2
        import PackageDescription

        let package = Package(name: "Untested", targets: [.target(name: "Untested")])
        """,
        "Sources/Untested/Untested.swift": "public let untested = 1\n",
      ], in: package)
    let refused = #expect(throws: Refused.self) { try swiftTests(package: package) }
    #expect(
      refused?.description
        == "the package in \(package) has no test target: add one (.testTarget) to its Package.swift"
    )
  }
}

@Test func aRefusedRunNamesTheTestsOfEachTargetAndTheRunsSeen() {
  let output = """
    ✔ Test run with 2 tests in 1 suite passed after 0.2 seconds.
    ✘ Test one() recorded an issue at OtherTests.swift:3:2: Expectation failed
    ✘ Test run with 1 test in 0 suites failed after 0.1 seconds with 1 issue.
    """
  let refused = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["CountedTests": 2, "OtherTests": 1], end: .exited(1), output: output, listed: [])
  }
  #expect(
    refused.flatMap { afterTheFileNamed(in: $0.description) } == """
      ✔ Test run with 2 tests in 1 suite passed after 0.2 seconds.
      ✘ Test one() recorded an issue at OtherTests.swift:3:2: Expectation failed
      ✘ Test run with 1 test in 0 suites failed after 0.1 seconds with 1 issue.
      swift test ended with exit status 1: mend what failed, as each test target's tests were to run and pass, \
      CountedTests 2, OtherTests 1
      """)
}

@Test func aRunOfTheWrongCountIsRefusedThoughItPassed() {
  let output = "✔ Test run with 2 tests in 1 suite passed after 0.2 seconds."
  let extra = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["CountedTests": 2], end: .exited(0), output: output + "\n" + output, listed: [])
  }
  #expect(
    extra?.description.hasSuffix(
      "runs of 2 tests match no test target counted: run the targets counted alone (swift test --filter)"
    ) == true)
  let failed = #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["CountedTests": 2], end: .exited(0),
      output: output
        + "\n✘ Test run with 1 test in 0 suites failed after 0.1 seconds with 1 issue.", listed: [])
  }
  #expect(
    failed?.description.hasSuffix(
      "ended with exit status 0 and a run failed: mend what failed, as each test target's tests were to run and pass, CountedTests 2"
    ) == true)
  #expect(throws: Never.self) {
    try refuseSwiftTestsOtherThan(["CountedTests": 2], end: .exited(0), output: output, listed: [])
  }
  // a run that crashed prints no count of its own
  #expect(throws: Refused.self) {
    try refuseSwiftTestsOtherThan(
      ["CountedTests": 2], end: .signaled(11), output: output, listed: [])
  }
}

@Test func aFailedRunBesideThePassedOnesIsNoPass() {
  let output = """
    ✔ Test run with 5 tests in 1 suite passed after 0.2 seconds.
    ✘ Test run with 3 tests in 1 suite failed after 0.1 seconds with 1 issue.
    """
  #expect(!swiftTestsPassed(output, counts: [5]))
}
