import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func rules(
  _ text: String, of file: String = "Tests/ATests/A.swift", builtOnMacOS macOS: Bool = true
) -> [String] {
  swiftFindings(in: text, of: file, builtOnMacOS: macOS).map { finding in
    let place = finding.split(separator: ":")[1]
    let rule =
      finding.split(separator: "\n")[0].split(separator: "[").last?.split(separator: "]").first
      ?? ""
    return "\(place) \(rule)"
  }
}

/// Swift Testing prints the values of one comparison, and of two joined by an operator none.
@Test(arguments: [
  ("#expect(a == 1 && b == 2)", true), ("#expect(a == 1 || a == 2)", true),
  ("try #require(a == 1 && b == 2)", true), ("#expect(!(a == 1 && b == 2))", true),
  ("#expect(a == 1 && b == 2, \"a message\")", true), ("#expect(a == 1)", false),
  ("#expect(list.contains { $0 == 1 && $1 == 2 })", false), ("#expect([1, 2].contains(a))", false),
  ("#expect(both(a && b) == true)", false), ("#expect(throws: E.self) { a && b }", false),
  ("#expect((a == 1 && b == 2) == c)", true), ("#expect(c != !(a == 1 || b == 2))", true),
  ("#expect((a == 1) == c)", false),
  // a ternary's condition, whose value the comparison prints
  ("#expect(found == (a && b ? [1] : []))", false), ("#expect(n != (a || b ? 1 : 2))", false),
])
func anExpectationHoldsOneCondition(line: String, refused: Bool) {
  let found = rules("import Testing\n\n@Test func a() throws {\n  \(line)\n}\n")
  #expect(found == (refused ? ["4 one-condition-per-expect"] : []))
}

@Test func anExpectationInAFunctionThatIsNoTestIsRefusedAndARequireIsNot() {
  let text = """
    import Testing

    @Test func a() {
      func here() { #expect(b == 1) }
      #expect(b == 1)
    }
    @Suite struct S {
      @Test(arguments: [1]) func c(d: Int) { [1].forEach { #expect($0 == d) } }
      func helper() { #expect(b == 1) }
    }
    func setUp() throws { try #require(b == 1) }
    func stub() { Issue.record("called") }
    """
  #expect(rules(text) == ["9 test-decides"])
}

/// swift-format lets a file that imports a test framework crash.
@Test(arguments: [
  ("let a = b!", true), ("let a = try! b()", true), ("let a = b as! Int", true),
  ("fatalError()", true), ("precondition(a == 1)", true), ("preconditionFailure()", true),
  ("let a = try #require(b)", false), ("let a = try? b()", false), ("let a = !b", false),
  ("await #expect(processExitsWith: .failure) { fatalError() }", false),
])
func aTestDoesNotEndItsProcess(line: String, refused: Bool) {
  let body = "@Test func t() async throws {\n  \(line)\n}\n"
  #expect(rules("import Testing\n\n\(body)") == (refused ? ["4 no-crash-in-tests"] : []))
  // swift-format's own rules, stop-says-why and the design hold it elsewhere
  let elsewhere = rules(body, of: "Sources/A/A.swift").filter { $0.hasSuffix("no-crash-in-tests") }
  #expect(elsewhere == [])
}

@Test func theFixOfACrashIsOfTheFrameworkTheFileImports() {
  let unwrap = "func t() {\n  let a = b!\n}\n"
  #expect(
    swiftFindings(in: "import Testing\n\(unwrap)", of: "A.swift", builtOnMacOS: true)
      == [
        "A.swift:3: b! ends the test process when it fails, and with it every other test's result "
          + "[no-crash-in-tests]\n  fix: try #require(b), in a test that throws"
      ])
  #expect(
    swiftFindings(in: "import XCTest\n\(unwrap)", of: "AUITests/A.swift", builtOnMacOS: true).first?
      .hasSuffix("fix: try XCTUnwrap(b), in a test that throws") == true)
}

@Test(arguments: [
  ("Sources/A/A.swift", "", true), ("Sources/A/main.swift", "", false),
  ("Sources/A/A.swift", "@main struct A {}\n", false), ("Sources/A/Environment.swift", "", false),
  ("Tests/ATests/Support.swift", "", false), ("Package.swift", "", false),
  ("scripts/a.swift", "print(1)\n", false), ("Sources/A/A.swift", "func f() {}\n", true),
])
func theEnvironmentIsReadAtTheEntry(file: String, entry: String, refused: Bool) {
  for read in [
    "ProcessInfo.processInfo.environment[\"A\"]", "ProcessInfo().environment",
    "Foundation.ProcessInfo().environment", "getenv(\"A\")", "Glibc.getenv(\"A\")",
    "putenv(a)",
  ] {
    let found = swiftFindings(in: "\(entry)let a = \(read)\n", of: file, builtOnMacOS: true)
    #expect(
      found.map { $0.contains("[environment-at-entry]") } == (refused ? [true] : []), "\(read)")
  }
}

/// A rule beside the environment's, which is refused already while this one is coming.
@Test(arguments: [
  ("Sources/A/A.swift", "", true), ("Sources/A/main.swift", "", false),
  ("Sources/A/A.swift", "@main struct A {}\n", false), ("Sources/A/Environment.swift", "", false),
  ("Tests/ATests/Support.swift", "", false), ("Sources/A/A.swift", "import Testing\n", false),
  ("scripts/a.swift", "#!/usr/bin/env swift\n", false),
  ("scripts/a.swift", "if true {}\n", false), ("scripts/a.swift", "#Preview { Kite() }\n", true),
  ("scripts/a.swift", "#if os(Linux)\nprint(1)\n#endif\n", false),
  ("Package.swift", "", false),
])
func whatTheProgramWasStartedWithIsReadAtTheEntry(file: String, entry: String, refused: Bool) {
  for (read, type) in [
    ("CommandLine.arguments", "[String]"), ("Swift.CommandLine.arguments", "[String]"),
    ("ProcessInfo.processInfo.arguments", "[String]"), ("ProcessInfo().arguments", "[String]"),
    ("FileManager.default.currentDirectoryPath", "String"),
    ("Foundation.FileManager().currentDirectoryPath", "String"),
    ("URL.currentDirectory()", "URL"), ("Foundation.URL.currentDirectory()", "URL"),
    (".currentDirectory()", "URL"),
  ] {
    let found = swiftFindings(
      in: "\(entry)func f(_ a: \(type) = \(read)) {}\n", of: file, builtOnMacOS: true)
    let line = entry.count { $0 == "\n" } + 1
    let then =
      read.hasSuffix("arguments")
      ? ""
      : ", and where the program changes its folder (changeCurrentDirectoryPath) before the call, the one it is in then"
    let told =
      "\(file):\(line): \(read) is read outside the program's entry, so no test can give this another, and it changes "
      + "with who starts the program [arguments-at-entry]\n  fix: take it as a parameter of type \(type), and read it in "
      + "main.swift or the file of the @main type, which passes it down\(then); a target that starts programs may read it in a "
      + "file named Environment.swift"
    #expect(found == (refused ? [told] : []), "\(read)")
  }
}

/// A chain over several lines is read, and told, as the one it is.
@Test(arguments: [
  ("CommandLine\n  .arguments", "arguments-at-entry"),
  ("Swift\n  .CommandLine\n  .arguments", "arguments-at-entry"),
  ("ProcessInfo\n  .processInfo\n  .arguments", "arguments-at-entry"),
  ("FileManager\n  .default\n  .currentDirectoryPath", "arguments-at-entry"),
  ("FileManager // the system's\n  .default\n  .currentDirectoryPath", "arguments-at-entry"),
  ("Foundation\n  .URL\n  .currentDirectory()", "arguments-at-entry"),
  ("ProcessInfo\n  .processInfo\n  .environment", "environment-at-entry"),
  ("Foundation\n  .ProcessInfo()\n  .environment", "environment-at-entry"),
  ("Foundation\n  .String(format: \"%d\", n)", "no-c-varargs"),
  ("String\n  .init(format: \"%d\", n)", "no-c-varargs"),
])
func aChainOverSeveralLinesIsReadAsOnOne(read: String, rule: String) {
  let found = swiftFindings(
    in: "let a = \(read)\n", of: "Sources/A/A.swift", builtOnMacOS: true)
  #expect(found.count == 1)
  let line = found.first?.components(separatedBy: "\n  fix: ").first ?? ""
  #expect(line.hasSuffix("[\(rule)]"))
  let chain = read.replacing(/\ \/\/.*|\s/, with: "")
  if rule != "no-c-varargs" {
    #expect(line.hasPrefix("Sources/A/A.swift:1: \(chain) is read"))
  }
}

/// Whose function the short spelling calls is told by what it is written for.
@Test(arguments: [
  ("let a = URL(filePath: b, relativeTo: .currentDirectory())", true),
  ("let a = Foundation.URL(fileURLWithPath: b, relativeTo: .currentDirectory())", true),
  ("let a = URL.init(filePath: b, relativeTo: .currentDirectory()).path", true),
  ("let a: URL = .init(filePath: b, relativeTo: .currentDirectory())", true),
  ("let a: URL = .currentDirectory()", true),
  ("let a: Foundation/* its own */.URL = .currentDirectory()", true),
  ("var a: Foundation.URL? = .currentDirectory()", true),
  ("struct A { init(_ a: URL? = .currentDirectory()) {} }", true),
  ("func f(_ b: URL?) { let a: URL = b ?? .currentDirectory() }", true),
  ("let a: URL = (b ?? c) ?? (.currentDirectory())", true),
  ("let a: URL = b ? .currentDirectory() : c", true),
  ("let a: URL = b == 1 ? c : try d ?? .currentDirectory()", true),
  ("let a: URL = b ? c : d ? .currentDirectory() : e", true),
  ("let a: URL = .currentDirectory().appending(path: b).standardizedFileURL", true),
  ("let a = URL(filePath: b, relativeTo: c ?? .currentDirectory().appending(path: d))", true),
  ("let a: Kite = b ?? .currentDirectory()", false),
  ("let a: Bool = .currentDirectory() == b", false),
  ("let a: URL = .currentDirectory() == b ? c : d", false),
  ("let a: URL = (b ?? .currentDirectory()).folder", false),
  ("let a: String = .currentDirectory().name", false),
  ("func f() { a = b ?? .currentDirectory() }", false),
  ("let a = Kite(at: .currentDirectory())", false), ("let a: Kite = .currentDirectory()", false),
  ("let a: Kite = .init(at: .currentDirectory())", false),
  ("let a: Kite = .init(b, relativeTo: .currentDirectory())", false),
  ("func f(_ a: Kite? = .init(b, relativeTo: .currentDirectory())) {}", false),
  ("let a = fly(.init(filePath: b, relativeTo: .currentDirectory()))", true),
  ("func f(_ a: Kite = .currentDirectory()) {}", false),
  ("let a: Kite = .currentDirectory", false),
  ("let a = Kite.URL(b, at: .currentDirectory())", false),
])
func theFolderInItsShortSpellingIsReadAtTheEntry(text: String, isFound: Bool) {
  let found = swiftFindings(
    in: "\(text)\n", of: "Sources/A/A.swift", builtOnMacOS: true, by: [.argumentsAtEntry])
  #expect(found.count == (isFound ? 1 : 0))
  let told = "Sources/A/A.swift:1: .currentDirectory() is read outside the program's entry"
  #expect(found.allSatisfy { $0.hasPrefix(told) }, "\(found)")
}

/// A type of the program's own may have a property of either name.
@Test(arguments: [
  "call.arguments", "process.arguments", "files.currentDirectoryPath", "arguments",
  "Kite.CommandLine.arguments", "Kite.ProcessInfo().arguments",
  "Kite.FileManager.default.currentDirectoryPath", "ProcessInfo.processInfo.processName",
  "CommandLine.argc", "Kite.URL.currentDirectory()", "kite.currentDirectory()",
])
func anotherTypesArgumentsArePassedOver(read: String) {
  #expect(rules("let a = \(read)\n", of: "Sources/A/A.swift") == [])
}

@Test func xcTestIsForUITestsAlone() {
  #expect(rules("import XCTest\n") == ["1 swift-testing"])
  #expect(rules("import `XCTest`\n") == ["1 swift-testing"])
  #expect(rules("import XCTest\n", of: "ios/AppUITests/Support/A.swift") == [])
}

@Test func theSwiftRulesArePartOfTheStandard() throws {
  let files = [
    "b.swift": "import Foundation\n\nlet b = ProcessInfo.processInfo.environment\n",
    "a.swift": "import Foundation\n\nlet a = ProcessInfo.processInfo.environment\n",
  ]
  let refused = try inRepository(files) { folder in
    #expect(throws: Refused.self) { try refuseWhatIsNotTheStandard(repository: folder) }
  }
  let lines = "\(try #require(refused))".split(separator: "\n")
  try #require(lines.count == 5)
  #expect(lines[0].hasPrefix("a.swift:3: ProcessInfo.processInfo.environment is read outside"))
  #expect(lines[2].hasPrefix("b.swift:3: "))
  #expect(lines[4] == "OneGate's rules on Swift's syntax report the above")
}

@Test(arguments: [
  ("a && b", "a line for each condition"), ("!(a && b)", "is if a { #expect(!b) }"),
  ("a || b", "else a || b is if !a { #expect(b) }"),
  ("!(a || b)", "#expect(!a) and #expect(!b)"), ("!(!(a && b))", "a line for each condition"),
  ("(a && b) == c", "(a && b) == c prints neither a nor b: branch on c"),
  ("c != !(a || b)", "(a || b) != c prints neither a nor b"),
])
func aJoinedConditionIsMendedToWhatItMeant(condition: String, fix: String) throws {
  let found = swiftFindings(
    in: "import Testing\n@Test func c() { #expect(\(condition)) }\n", of: "Tests/ATests/A.swift",
    builtOnMacOS: true)
  #expect(try #require(found.first).contains(fix))
}

/// Each hides from the compiler what threads share; a C pointer, which has no checked form, is named alone.
@Test(arguments: [
  ("final class A: @unchecked Sendable {}", true), ("extension A: @unchecked Sendable {}", true),
  ("nonisolated(unsafe) var a = 0", true), ("nonisolated(unsafe) let a = DateFormatter()", true),
  ("nonisolated(unsafe) let a: DateFormatter", true),
  ("private nonisolated(unsafe) let a: OpaquePointer", false),
  ("nonisolated(unsafe) let a: UnsafeMutablePointer<pid_t>", false),
  ("nonisolated(unsafe) let a: UnsafeRawPointer?", false),
  ("nonisolated(unsafe) var a: OpaquePointer", true), ("final class A: Sendable {}", false),
  ("nonisolated let a = 0", false),
  ("final class A: @`unchecked` Sendable {}", true),
  ("@preconcurrency import Bags", true), ("@unsafe @preconcurrency import Bags", true),
  ("extension A: @preconcurrency B {}", false),
  ("nonisolated(unsafe) let a: UnsafeBagPointer", true),
  ("nonisolated(unsafe) let a: UnsafePointer<CChar>!", false),
  ("nonisolated(unsafe) let a: Swift.UnsafeRawPointer?", false),
  ("nonisolated(unsafe) let a: Optional<OpaquePointer>", false),
  ("nonisolated(unsafe) let a: (OpaquePointer)?", false),
])
func whatThreadsShareIsCheckedByTheCompiler(line: String, refused: Bool) {
  #expect(rules("import Foundation\n\(line)\n") == (refused ? ["2 sharing-is-checked"] : []))
}

/// Before each kind of declaration that the compiler takes the attribute for, and however the arguments are laid out.
@Test(arguments: [
  "@diagnose(NoUsage, as: ignored) func a() {}", "@diagnose(NoUsage, as: warning) func a() {}",
  "@diagnose(NoUsage, as: ignored) import Foundation",
  "@diagnose(NoUsage, as: ignored) struct A {}", "@diagnose(NoUsage, as: ignored) actor A {}",
  "@diagnose(NoUsage, as: ignored) extension A {}",
  "@diagnose(NoUsage, as: ignored) protocol A {}",
  "@diagnose(NoUsage, as: ignored) typealias A = B", "@diagnose(NoUsage, as: ignored) var a = 0",
  "enum A { @diagnose(NoUsage, as: ignored) case a }",
  "final class A { @diagnose(NoUsage, as: ignored) init() {} }",
  "final class A { @diagnose(NoUsage, as: ignored) deinit {} }",
  "struct A { @diagnose(NoUsage, as: ignored) subscript(a: Int) -> Int { a } }",
  "var a: Int { @diagnose(NoUsage, as: ignored) get { 1 } }",
  "func a() { @diagnose(NoUsage, as: ignored) let b = 0 }",
  "@available(macOS 26, *) @diagnose(NoUsage, as: ignored) public func a() {}",
  "@diagnose(NoUsage /* a */, as : /* b */ ignored) func a() {}",
  "@diagnose(NoUsage, as: error) @diagnose(DeprecatedDeclaration, as: ignored) func a() {}",
  "@diagnose(NoUsage, as: ignored, reason: \"\") func a() {}",
  "@diagnose(NoUsage, as: warning, reason: \" … \") func a() {}",
  "using @diagnose(NoUsage, as: ignored)",
])
func aWarningTakenBackFromBeingAnErrorWithNoReasonIsRefused(line: String) {
  for file in ["Sources/A/A.swift", "Tests/ATests/A.swift", "Package.swift"] {
    #expect(rules("\n\(line)\n", of: file) == ["2 warning-stays-an-error"], "\(file)")
  }
}

/// The attribute under an `#if` alone, as the compilers before Swift 6.4 do not know it, and one of several lines.
@Test func aWarningTakenBackIsRefusedAtTheLineOfItsAttribute() {
  let text = """
    #if hasAttribute(diagnose)
      @diagnose(NoUsage, as: ignored)
    #endif
    @diagnose(
      DeprecatedDeclaration,
      as: warning
    )
    func a() {}
    """
  #expect(
    rules(text, of: "Sources/A/A.swift")
      == ["2 warning-stays-an-error", "4 warning-stays-an-error"])
}

@Test func theFixOfAWarningTakenBackIsTheMendAndTheFormWithItsReason() {
  let found = swiftFindings(
    in: "@diagnose(NoUsage, as: warning) func a() {}\n", of: "Sources/A/A.swift",
    builtOnMacOS: true)
  let told =
    "Sources/A/A.swift:1: @diagnose(NoUsage, as: warning) takes the warnings of NoUsage back from being errors in what it "
    + "stands before, and gives no reason [warning-stays-an-error]\n  fix: delete it and mend what the compiler then "
    + "reports: for DeprecatedDeclaration call what the message names in place of the old, for StrictMemorySafety write "
    + "unsafe before the expression. Only where no code does the job without the warning, write "
    + "@diagnose(NoUsage, as: warning, reason: \"…\") with why that is so in place of …, before the smallest declaration "
    + "that holds the place"
  #expect(found == [told])
}

/// One that keeps the error or says why it cannot be mended, and what is no attribute of Swift's of that name.
@Test(arguments: [
  "@diagnose(NoUsage, as: error) func a() {}",
  "@diagnose(NoUsage, as: error, reason: \"it hides a fault\") func a() {}",
  "@diagnose(NoUsage, as: ignored, reason: \"the old call alone answers\") func a() {}",
  "@diagnose(NoUsage, as: warning, reason: \"\"\"\n  the old call alone answers\n  \"\"\") func a() {}",
  "@diagnose struct A {}", "@diagnose() func a() {}", "@diagnose(1, as: 2) var a = 3",
  "@diagnose(kite) var a = 3", "@diagnose(kite, at: ignored) var a = 3",
  "@diagnose(kite, as: .ignored) var a = 3", "@Kites.diagnose(NoUsage, as: ignored) var a = 3",
  "@Diagnose(NoUsage, as: ignored) var a = 3", "let a = diagnose(NoUsage, as: ignored)",
  "let a = kite.diagnose(NoUsage, as: ignored)", "#diagnose(NoUsage, as: ignored)",
  "// @diagnose(NoUsage, as: ignored)", "let a = \"@diagnose(NoUsage, as: ignored)\"",
  "func diagnose(_ a: Int, as b: Int) {}",
])
func whatTakesNoWarningBackUnsaidIsPassedOver(text: String) {
  #expect(rules("\(text)\n", of: "Sources/A/A.swift") == [])
}

@Test func aTestImportingItsFrameworkUnderIfStillRefusesCrashes() {
  let text = """
    #if os(Linux)
      import Testing
    #endif

    @Test func t() {
      let a = b!
      fatalError()
    }
    """
  #expect(rules(text) == ["6 no-crash-in-tests", "7 no-crash-in-tests"])
}

@Test func anEntryTypeUnderIfMayReadTheEnvironment() {
  let text = """
    #if os(macOS)
      @main
      struct App {
        static func main() { _ = ProcessInfo.processInfo.environment }
      }
    #endif
    """
  #expect(rules(text, of: "Sources/A/App.swift") == [])
}

/// macOS's Foundation marks String(format:) unsafe, as it takes C's varargs, and Linux's does not: under the strict
/// memory safety every target has, it fails on the Mac alone, so a gate that builds there refuses it on either.
@Test(arguments: [
  ("let s = String(format: \"%016x\", n)", true),
  ("let s = String(format: \"%d %@\", arguments: [n, s])", true),
  ("let s = String.init(format: \"%.2f\", x)", true),
  ("let s = Foundation.String(format: \"%d\", n)", true),
  ("let s = String(n, radix: 16)", false), ("let s = Text(format: \"%d\")", false),
  ("let s = NSString(format: \"%d\", n)", false),
  // a file of an app, which Linux does not build
  ("let s = unsafe String(format: string(key), arguments: args)", false),
  // an unsafe covers all to its right, a call that holds the String(format:…) too
  ("let s = unsafe f(String(format: \"%d\", n))", false),
  ("let s = unsafe [String(format: \"%d\", n)]", false),
])
func aStringOfCVarargsIsRefusedWhereTheGateBuildsOnMacOS(line: String, refused: Bool) {
  #expect(
    rules("import Foundation\n\(line)\n", of: "Sources/A/A.swift")
      == (refused ? ["2 no-c-varargs"] : []))
  #expect(
    rules("import Foundation\n\(line)\n", of: "Sources/A/A.swift", builtOnMacOS: false).isEmpty)
}

/// A clause no Apple SDK builds takes String(format:) bare, as Linux refuses an unsafe there; one an Apple SDK may
/// build is refused, the Mac building iOS's too, and a condition the rule cannot decide counts as one it builds.
@Test(
  arguments: [
    (
      "#if canImport(Darwin)\nlet s = unsafe String(format: \"%x\", n)\n#else\nlet s = String(format: \"%x\", n)\n#endif",
      []
    ),
    ("#if os(Linux)\nlet s = String(format: \"%x\", n)\n#endif", []),
    ("#if canImport(Glibc)\nlet s = String(format: \"%x\", n)\n#endif", []),
    ("#if os(Linux) || os(Windows)\nlet s = String(format: \"%x\", n)\n#endif", []),
    ("#if !canImport(Darwin)\nlet s = String(format: \"%x\", n)\n#endif", []),
    (
      "#if os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)\nlet a = 1\n#else\nlet s = String(format: \"%x\", n)\n#endif",
      []
    ),
    ("#if os(macOS)\n#elseif os(Linux)\nlet s = String(format: \"%x\", n)\n#endif", []),
    ("#if (os(Linux))\nlet s = String(format: \"%x\", n)\n#endif", []),
    (
      "#if !(os(macOS) || os(iOS) || os(tvOS) || os(watchOS) || os(visionOS))\nlet s = String(format: \"%x\", n)\n#endif",
      []
    ),
    (
      "#if os(OSX) || os(iOS) || os(tvOS) || os(watchOS) || os(xrOS)\nlet a = 1\n#else\nlet s = String(format: \"%x\", n)\n#endif",
      []
    ),
    ("#if os(OSX)\nlet s = String(format: \"%x\", n)\n#endif", ["3 no-c-varargs"]),
    ("#if (os(macOS))\nlet s = String(format: \"%x\", n)\n#endif", ["3 no-c-varargs"]),
    (
      "#if os(macOS)\nlet s = unsafe String(format: \"%x\", n)\n#else\nlet s = String(format: \"%x\", n)\n#endif",
      ["5 no-c-varargs"]
    ),
    ("#if !os(macOS)\nlet s = String(format: \"%x\", n)\n#endif", ["3 no-c-varargs"]),
    ("#if os(iOS)\nlet s = String(format: \"%x\", n)\n#endif", ["3 no-c-varargs"]),
    ("#if os(macOS)\nlet s = String(format: \"%x\", n)\n#endif", ["3 no-c-varargs"]),
    (
      "#if os(Linux)\nlet a = 1\n#else\nlet s = String(format: \"%x\", n)\n#endif",
      ["5 no-c-varargs"]
    ),
    ("#if DEBUG\nlet a = 1\n#else\nlet s = String(format: \"%x\", n)\n#endif", ["5 no-c-varargs"]),
    (
      "#if os(Linux) && DEBUG\nlet a = 1\n#else\nlet s = String(format: \"%x\", n)\n#endif",
      ["5 no-c-varargs"]
    ),
    ("#if os(Linux) || DEBUG\nlet s = String(format: \"%x\", n)\n#endif", ["3 no-c-varargs"]),
  ] as [(String, [String])])
func aStringOfCVarargsInAClauseNoAppleSDKBuildsPasses(text: String, found: [String]) {
  #expect(rules("import Foundation\n\(text)\n", of: "Sources/A/A.swift") == found)
}

/// The rule follows `one-gate.json`'s systems through the standard's check: a gate that builds on Linux alone takes
/// String(format:).
@Test func aStringOfCVarargsIsRefusedByTheStandardOnlyWhereTheGateBuildsOnMacOS() throws {
  try inRepository(["Sources/A/A.swift": "import Foundation\n\nlet s = String(format: \"%x\", 1)\n"]
  ) { folder in
    var said = ""
    do {
      try refuseWhatIsNotTheStandard(repository: folder, systems: [.linux, .macOS])
    } catch let refused as Refused {
      said = refused.description
    }
    #expect(said.contains("Sources/A/A.swift:3: String(format:…) takes C's varargs"), "\(said)")
    try refuseWhatIsNotTheStandard(repository: folder, systems: [.linux])
  }
}

/// What it holds is not known, so no finding is made without it.
@Test func aFileTheSystemDoesNotGiveEndsTheReadingOfThem() throws {
  let text = "let a = 1\n"
  try inRepository(["a.swift": text, "b.swift/c.swift": text]) { folder in
    #expect(throws: NotRead.self) {
      try fromEachText(["a.swift", "b.swift"], in: folder) { $1 }
    }
    let read = try fromEachText(["b.swift/c.swift", "a.swift"], in: folder) { "\($0): \($1)" }
    #expect(read == ["b.swift/c.swift: \(text)", "a.swift: \(text)"])
  }
}

/// Which of the threads that read them ends last is chance.
@Test func ofSeveralFilesThatAreNotReadTheFirstInTheOrderGivenIsTold() throws {
  try inFolder { folder in
    let files = (0..<64).map { "\($0).swift" }
    #expect {
      try fromEachText(files, in: folder) { $1 }
    } throws: {
      ($0 as? NotRead)?.path == "\(folder)/0.swift"
    }
  }
}

/// Each thread is given the words of the error it asked for.
@Test func theSystemsWordsOfAnErrorAreItsOwnOnSeveralThreadsAtOnce() {
  let wanted = [
    ENOENT: "No such file or directory", EACCES: "Permission denied", EISDIR: "Is a directory",
  ]
  let codes = (0..<3000).map { [ENOENT, EACCES, EISDIR][$0 % 3] }
  let said = atOnce(codes) { systemsWords(of: $0) }
  #expect(zip(codes, said).allSatisfy { wanted[$0] == $1 })
}
