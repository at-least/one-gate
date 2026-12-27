import OneGateFixtures
import Testing

@testable import OneGate

private let manifest = """
  // swift-tools-version: 6.2
  import PackageDescription

  let package = Package(name: "Kites", targets: [.testTarget(name: "KitesTests")])

  """

/// What the rule finds in a file of a test target, each as its line and what stands there.
private func found(
  _ text: String, at file: String = "Tests/KitesTests/a.swift", builtOnLinux: Bool = true
) throws -> [String] {
  let files = [
    "Package.swift": manifest, "Tests/KitesTests/empty.swift": "",
    file: "import Testing\n\(text)\n",
  ]
  return try inRepository(files) { folder in
    try whatTheSwiftRulesFind(
      [.testCompiledOnLinux], in: files.keys.sorted(), repository: folder, builtOnMacOS: true,
      builtOnLinux: builtOnLinux, describedBy: PackagesDescribed()
    ).findings.map { finding in
      let line = finding.split(separator: ":")[1]
      let what = finding.split(separator: "\n")[0].split(separator: ": ", maxSplits: 1).last ?? ""
      return "\(line) \(what.split(separator: ", which Linux").first ?? "")"
    }
  }
}

@Test(
  arguments: [
    (
      "#if os(macOS)\n@Test func fly() {}\n#endif",
      ["3 the test fly stands in #if os(macOS)"]
    ),
    (
      "#if os(Linux)\n#else\n@Test func fly() {}\n#endif",
      ["4 the test fly stands in the #else of #if os(Linux)"]
    ),
    (
      "#if canImport(Darwin)\n@Suite struct Kites {\n  @Test func fly() {}\n  @Test func land() {}\n}\n#endif",
      ["3 the suite Kites stands in #if canImport(Darwin)"]
    ),
    // one with no @Suite, and one that only a suite within holds the test of
    (
      "#if os(iOS)\nextension Kites {\n  struct Small {\n    @Test func fly() {}\n  }\n}\n#endif",
      ["3 the suite Kites stands in #if os(iOS)"]
    ),
    (
      "#if os(Linux)\n#if canImport(UIKit)\n@Test func fly() {}\n#endif\n#endif",
      ["4 the test fly stands in #if canImport(UIKit)"]
    ),
    (
      "struct Kites {\n  #if DEBUG\n  #elseif !os(Linux)\n  @Test func fly() {}\n  #endif\n}",
      ["5 the test fly stands in #elseif !os(Linux)"]
    ),
    (
      "#if DEBUG && os(macOS)\n@Testing.Test func fly() {}\n#endif",
      ["3 the test fly stands in #if DEBUG && os(macOS)"]
    ),
    (
      "#if canImport(FoundationNetworking)\n#else\n@Test func fly() {}\n#endif",
      ["4 the test fly stands in the #else of #if canImport(FoundationNetworking)"]
    ),
    ("#if os(Linux)\n@Test func fly() {}\n#endif", []),
    ("#if os(macOS)\n#else\n@Test func fly() {}\n#endif", []),
    ("#if os(macOS) || os(Linux)\n@Test func fly() {}\n#endif", []),
    ("@Test func fly() {\n  #if os(macOS)\n    land()\n  #endif\n}", []),
    ("#if os(macOS)\nfunc land() {}\nstruct Kites { func fly() {} }\n#endif", []),
    ("#if DEBUG\n@Test func fly() {}\n#endif", []),
    ("#if swift(>=6.2)\n#else\n@Test func fly() {}\n#endif", []),
    ("#if canImport(Kite)\n@Test func fly() {}\n#endif", []),
    ("#if os(macOS) || os(iOS) && DEBUG\n@Test func fly() {}\n#endif", []),
  ] as [(String, [String])])
func aTestThatLinuxNeverCompilesIsFound(text: String, told: [String]) throws {
  #expect(try found(text) == told)
}

/// A file of no test target of a package, as one that an Xcode project alone builds, and a gate that builds on no Linux.
@Test func whatNoBuildOnLinuxWouldHoldIsPassedOver() throws {
  let text = "#if os(macOS)\n@Test func fly() {}\n#endif"
  #expect(try found(text, at: "App/AppTests/a.swift") == [])
  #expect(try found(text, builtOnLinux: false) == [])
}

@Test func theFixTellsTheTraitThatLeavesTheTestCompiled() {
  let told = swiftFindings(
    in: "import Testing\n#if os(macOS)\n@Test func fly() {}\n#endif\n", of: "Tests/ATests/A.swift",
    builtOnMacOS: true, by: [.testCompiledOnLinux], isOfATestTarget: true)
  #expect(
    told == [
      "Tests/ATests/A.swift:3: the test fly stands in #if os(macOS), which Linux leaves out, so no gate on Linux "
        + "compiles it, and a name that goes stays in it until another system builds it [test-compiled-on-linux]\n  "
        + "fix: take the #if away from around it and write .enabled(if: isMacOS, \"<why>\") in its @Test or @Suite, "
        + "with a constant of the test target's own that is true where the #if was; where its body calls what one "
        + "system alone has, its name, arguments and trait stay outside, and that call stands in an #if inside the body"
    ])
}

@Test func aPackageThatSwiftPMDoesNotTellOfIsToldForItsTests() throws {
  let files = [
    "Package.swift": "torn",
    "Tests/KitesTests/a.swift": "import Testing\n#if os(macOS)\n@Test func fly() {}\n#endif\n",
  ]
  let found = try inRepository(files) { folder in
    try whatTheSwiftRulesFind(
      [.testCompiledOnLinux], in: files.keys.sorted(), repository: folder, builtOnMacOS: true,
      builtOnLinux: true, describedBy: PackagesDescribed()
    ).findings
  }
  try #require(found.count == 1, "\(found)")
  #expect(
    found[0].hasPrefix("Package.swift: which files are a test target's is not known, as SwiftPM"))
  #expect(found[0].contains(" [test-compiled-on-linux]\n  fix: mend the package until "))
}
