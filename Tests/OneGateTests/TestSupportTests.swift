import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let stops =
  "public func fly(_ kite: Int?) -> Int {\n  guard let kite else { fatalError(\"no kite\") }\n  return kite\n}\n"

private func manifest(_ products: String, _ targets: String) -> String {
  """
  // swift-tools-version: 6.2
  import PackageDescription

  let package = Package(
    name: "Kites", products: [\(products)],
    targets: [\(targets)])

  """
}

private func found(
  in files: [String: String], by rules: [SwiftRule] = [.noCrashInTestSupport]
) throws -> [String] {
  try inRepository(files) { folder in
    try whatTheSwiftRulesFind(
      rules, in: files.keys.filter { $0.hasSuffix(".swift") }.sorted(),
      repository: folder, builtOnMacOS: false, builtOnLinux: true, describedBy: PackagesDescribed()
    ).findings
  }
}

@Test func aStopInATargetThatTestsAloneAreBuiltOfIsFound() throws {
  let found = try found(in: [
    "app/Package.swift": manifest(
      ".library(name: \"KitesForTests\", targets: [\"Published\"])",
      """
      .target(name: "Kites"), .target(name: "Support", dependencies: ["Deeper", "Kites"]), .target(name: "Deeper"),
      .target(name: "Published"), .target(name: "Alone"), .target(name: "OfAProgram"),
      .executableTarget(name: "kite", dependencies: ["Kites", "OfAProgram"], path: "Tests/Program"),
      .testTarget(
        name: "KitesTests", dependencies: ["Kites", "Support", "Published", "OfAProgram", "kite"]),
      """),
    "app/Sources/Kites/a.swift": stops, "app/Sources/Support/a.swift": stops,
    "app/Sources/Support/b.swift": "import Testing\n\(stops)",
    "app/Sources/Support/c.swift": "// a fatalError would end the test\npublic let one = 1\n",
    "app/Sources/Deeper/in/a.swift": stops, "app/Sources/Published/a.swift": stops,
    "app/Sources/Alone/a.swift": stops, "app/Sources/OfAProgram/a.swift": stops,
    "app/Tests/Program/main.swift": "fatalError(\"it is to end\")\n",
    "app/Tests/KitesTests/a.swift": stops, "outside.swift": stops,
  ])
  #expect(
    found
      == ["Deeper/in", "Support"].map { place in
        "app/Sources/\(place)/a.swift:2: fatalError(…) ends the test process, and with it every other test's result, as tests "
          + "alone depend on this file's target, \(place.prefix { $0 != "/" }) [no-crash-in-test-support]\n  fix: write "
          + "throw WrongInATest(description: \"no kite\") in place of it, in a function that throws (a getter is written get "
          + "throws { … }), which the test calls by try, and once in the target struct WrongInATest: Error, "
          + "CustomStringConvertible { let description: String }"
      })
}

/// A target may be the package's own folder, which SwiftPM tells as a dot.
@Test func aTargetThatIsThePackagesFolderIsFoundByEachRuleOfTestSupport() throws {
  let text = """
    import Foundation
    func fly(_ n: Int) { fatalError("a") }
    func land(_ n: Int) { assert(n > 0, "a") }
    func name() -> String { ProcessInfo.processInfo.hostName }

    """
  let rules: [SwiftRule] = [.noCrashInTestSupport, .noAssert, .hostNameIsTheKernels]
  let told = swiftFindings(
    in: text, of: "Support.swift", builtOnMacOS: false, by: rules, onlyTestsDependOn: "Support"
  ).sorted()
  try #require(told.count == 3)
  for folder in ["", "app/"] {
    let found = try found(
      in: [
        "\(folder)Package.swift": manifest(
          "",
          """
          .target(name: "Support", path: ".", sources: ["Support.swift"]), .executableTarget(name: "kite"),
          .testTarget(name: "KitesTests", dependencies: ["Support"]),
          """),
        "\(folder)Support.swift": text, "\(folder)Sources/kite/main.swift": "print(1)\n",
        "\(folder)Tests/KitesTests/a.swift": "import Support\nimport Testing\n",
      ], by: rules)
    #expect(found.sorted() == told.map { "\(folder)\($0)" })
  }
}

/// What is tested there has tests alone depend on it as well.
@Test func aPackageThatGivesNothingIsPassedOver() throws {
  let found = try found(in: [
    "Package.swift": manifest(
      "", ".target(name: \"Kites\"), .testTarget(name: \"KitesTests\", dependencies: [\"Kites\"])"),
    "Sources/Kites/a.swift": stops, "Tests/KitesTests/a.swift": "import Testing\n",
  ])
  #expect(found == [])
}

/// SwiftPM, which here would refuse the manifest, is not asked of a package in which nothing hangs on its answer: a test
/// has its own rule, a comment stops nothing, and a stop that no error can replace stands in test support too.
@Test(arguments: [
  "let a = 1", "// a fatalError or an assert", "import Testing\nfunc f() { assert(true, \"a\") }",
  "import XCTest\nfunc f() { fatalError(\"a\") }", "let a: Int = { fatalError(\"a\") }()",
])
func aPackageThatHoldsNothingToAskOfIsNotDescribed(text: String) throws {
  #expect(try found(in: ["Package.swift": "torn", "Sources/A/a.swift": "\(text)\n"]) == [])
}

private let twoPackages = [
  "app/Package.swift": manifest(
    "",
    """
    .target(name: "Support"), .executableTarget(name: "kite"),
    .testTarget(name: "KitesTests", dependencies: ["Support"]),
    """),
  "app/Sources/Support/a.swift": stops, "app/Sources/kite/main.swift": "print(1)\n",
  "app/Tests/KitesTests/a.swift": "import Support\nimport Testing\n",
  "torn/Package.swift": "// swift-tools-version: 6.2\nimport NoSuchModule\n",
  "torn/Sources/A/a.swift": "func f(_ a: Int) { assert(a > 0, \"a\") }\n",
]

/// What is wrong with one package hides nothing of the others, nor what another rule finds in its own files.
@Test func aPackageThatSwiftPMDoesNotTellOfIsAFindingAndTheLookGoesOn() throws {
  let found = try found(in: twoPackages, by: SwiftRule.of(.coming))
  try #require(found.count == 3, "\(found)")
  #expect(found[0].hasPrefix("app/Sources/Support/a.swift:2: fatalError(…) ends the test process"))
  #expect(found[1].hasPrefix("torn/Sources/A/a.swift:1: a release build leaves assert out"))
  #expect(
    found[2].hasPrefix(
      "torn/Package.swift: what tests alone depend on is not judged, as SwiftPM did not answer: "))
  #expect(found[2].contains("NoSuchModule"))
  #expect(
    found[2].hasSuffix(
      " [no-crash-in-test-support, program-written-by-a-child, no-assert, host-name-is-the-kernels]\n  fix: mend the "
        + "package until swift package "
        + "describe answers in its folder; until then its files are read as a program's, not as test support"
    ))
}

/// The manifest is torn once SwiftPM has told of it, so that asked again it would refuse.
@Test func aPackageThatTheStandardAskedOfIsNotAskedOfAgain() throws {
  try inRepository(twoPackages.filter { $0.key.hasPrefix("app/") }) { folder in
    let packages = PackagesDescribed()
    try refuseDependenciesOffTheImports(
      ["app/Package.swift"], repository: folder, describedBy: packages)
    try write(["app/Package.swift": "torn"], in: folder)
    let found = try whatTheSwiftRulesFind(
      [.noCrashInTestSupport], in: ["app/Package.swift", "app/Sources/Support/a.swift"],
      repository: folder, builtOnMacOS: false, builtOnLinux: true, describedBy: packages
    ).findings
    #expect(found.count == 1)
    #expect(
      found.first?.hasPrefix("app/Sources/Support/a.swift:2: fatalError(…)") == true, "\(found)")
  }
}

private func namedInTestSupport(_ text: String, by rules: [SwiftRule]) -> [String] {
  swiftFindings(
    in: "\(text)\n", of: "Sources/Support/a.swift", builtOnMacOS: true, by: rules,
    onlyTestsDependOn: "Support")
}

/// No error leaves what a protocol may want not to throw, nor what is no function's.
@Test(arguments: [
  ("struct A: Flies { var height: Int { STOP } }", false),
  ("extension A { func fly() { STOP } }", false),
  ("struct A: Flies { func fly() throws { STOP } }", true),
  ("struct A: Flies { func fly() { func up() { STOP }; up() } }", true),
  ("struct A { func fly() { STOP } }", true), ("func fly() { STOP }", true),
  // what asks for no function holds none, and a private one meets no protocol's
  ("struct A: Sendable { func fly() { STOP } }", true),
  ("final class A: @unchecked Sendable { func fly() { STOP } }", true),
  ("struct A: ~Copyable { func fly() { STOP } }", true),
  ("struct A: Sendable, Flies { func fly() { STOP } }", false),
  ("struct A: Flies { private func fly() { STOP } }", true),
  ("extension A { private var height: Int { STOP } }", true),
  ("struct A: Flies { private(set) var height: Int { get { STOP } } }", false),
  ("private struct A: Flies { func fly() { STOP } }", false),
  ("struct A { var height: Int { STOP } }", true),
  ("struct A { var height: Int { get throws { STOP } } }", true),
  ("struct A { var height: Int { get { 1 } set { STOP } } }", false),
  // Swift takes no setter beside a getter that throws
  ("struct A { var height: Int { get { STOP } set {} } }", false),
  ("struct A { var height: Int { get { STOP } nonmutating _modify { yield &kite } } }", false),
  ("struct A { subscript(n: Int) -> Int { get { STOP } set {} } }", false),
  ("struct A { subscript(n: Int) -> Int { get { STOP } } }", true),
  ("let kites: Int = { STOP }()", false), ("struct A { let kites: Int = { STOP }() }", false),
  ("func fly() throws { queue.async { STOP } }", false),
  ("func fly() throws { defer { STOP } }", false), ("final class A { deinit { STOP } }", false),
  ("func fly() throws(KiteError) { STOP }", false), ("func fly() throws(any Error) { STOP }", true),
  ("func fly() throws(any Swift\n.Error) { STOP }", true),
  ("struct A: Swift\n.Sendable { func fly() { STOP } }", true),
  ("func fly(_ by: () throws -> Void) rethrows { STOP }", false),
  ("func fly(_ n: Int = { STOP }()) {}", false),
])
func aStopThatNoErrorCanReplaceIsPassedOver(text: String, isFound: Bool) {
  for stop in ["fatalError(\"a\")", "precondition(false, \"a\")", "preconditionFailure()"] {
    let found = namedInTestSupport(
      text.replacing("STOP", with: stop), by: [.noCrashInTestSupport])
    #expect(found.count == (isFound ? 1 : 0), "\(stop)")
  }
}

private struct Shape {
  let holder: String
  let stop: String
  /// The stop once what the finding says is done, `…` having been answered by `why`.
  let mended: String
}

private let whatEndsThere = [
  Shape(
    holder: "func f(_ n: Int) throws -> Int {\n  STOP\n  return n\n}",
    stop: "precondition(n > 0, \"n is \\(n)\")",
    mended: "guard n > 0 else { throw WrongInATest(description: \"n is \\(n)\") }"),
  Shape(
    holder: "func f(_ n: Int) throws -> Int {\n  STOP\n}",
    stop: "Swift.preconditionFailure(\"no kite\")",
    mended: "throw WrongInATest(description: \"no kite\")"),
  Shape(
    holder: "func f(_ n: Int) throws -> Int {\n  STOP\n}", stop: "fatalError()",
    mended: "throw WrongInATest(description: \"why\")"),
  Shape(
    holder: "struct A { var height: Int { get throws { STOP } } }",
    stop: "fatalError(\"no kite\", file: #file, line: #line)",
    mended: "throw WrongInATest(description: \"no kite\")"),
  Shape(
    holder: "func f(_ n: [Int], file: StaticString = #file) throws {\n  STOP\n}",
    stop: "assert(n.allSatisfy { $0 > 0 }, \"no kite\", file: file)",
    mended: "guard (n.allSatisfy { $0 > 0 }) else { throw WrongInATest(description: \"no kite\") }"),
  Shape(
    holder: "func f(_ n: Int) throws {\n  STOP\n}", stop: "assert(n > 0)",
    mended: "guard n > 0 else { throw WrongInATest(description: \"why\") }"),
  Shape(
    holder: "func f(_ n: Int) throws -> Int {\n  STOP\n  return n\n}",
    stop: "assertionFailure(\"no kite\")", mended: "throw WrongInATest(description: \"no kite\")"),
  Shape(
    holder:
      "protocol Flies { func fly(_ n: Int) }\nstruct Kite: Flies { func fly(_ n: Int) { STOP } }",
    stop: "assert(n > 0, \"no kite\", file: #file)",
    mended: "guard n > 0 else { fatalError(\"no kite\", file: #file) }"),
  Shape(
    holder: "let height: Int = {\n  STOP\n  return 1\n}()", stop: "assertionFailure(\"no kite\")",
    mended: "fatalError(\"no kite\")"),
]

/// Each place, with what its finding says done to it, is built by the standard's settings and named by no rule.
@Test func eachMendInTestSupportIsBuiltAndNamedByNoRule() throws {
  try inFolder { folder in
    let error = "struct WrongInATest: Error, CustomStringConvertible { let description: String }"
    try write(["error.swift": "\(error)\n"], in: folder)
    for shape in whatEndsThere {
      let found = namedInTestSupport(
        shape.holder.replacing("STOP", with: shape.stop), by: SwiftRule.of(.coming))
      try #require(found.count == 1, "\(found)")
      #expect(
        found[0].contains("write \(shape.mended.replacing("why", with: "…")) in place of it"),
        "\(found)")
      #expect(found[0].contains("\"…\"") == found[0].contains("in place of … write what was"))
      #expect(found[0].contains("once in the target \(error)") == shape.mended.contains("WrongIn"))
      let deletes = found[0].contains("and delete the statements after it")
      #expect(deletes == shape.stop.hasPrefix("assertionFailure"))
      let mended = shape.holder
        .replacing(deletes ? /STOP\n  return \w+/ : /STOP/, with: shape.mended)
      #expect(namedInTestSupport(mended, by: SwiftRule.allCases) == [], "\(mended)")
      try write(["a.swift": "\(mended)\n"], in: folder)
      try buildByTheStandard(
        ["a.swift", "error.swift"], options: ["-parse-as-library", "-emit-library"], in: folder)
    }
  }
}

private let passedOn = "catch let wrong as WrongInATest { throw wrong } "

/// Each a function with a `STOP` in the body of a `do`, and `ON` before the first `catch` of each `do` that takes it there.
private let stopsInADo = [
  "func f(_ n: Int) throws -> Int? { do { STOP; return try up(n) } ON catch { return nil } }",
  "func f(_ n: Int) throws -> Int? { do { STOP; return try up(n) } ON catch let error { print(error); return nil } }",
  "func f(_ n: Int) throws -> Int? { do { STOP; return try up(n) } ON catch is Lost { return 1 } catch { return nil } }",
  "func f(_ n: Int) throws -> Int? { do { do { STOP; return try up(n) } ON catch { return nil } } catch is Lost { return 2 } }",
  "func f(_ n: Int) throws -> Int? { do { if n < 9 { STOP }; return try up(n) } ON catch _ where n > 3 { return nil } }",
  "func f(_ n: Int) throws -> Int? { do { STOP; return try up(n) } ON catch where n < 3 { return nil } }",
  "func f(_ n: Int) throws -> Int? { do { STOP; return try up(n) } ON catch { if n < 3 { return nil }; throw error } }",
  "func f(_ n: Int) throws -> Int? { for _ in 0..<1 { do { STOP; print(try up(n)) } ON catch { if n < 3 { continue }; throw error } }; return nil }",
  "func f(_ n: Int) throws -> Int? { do { STOP; return try up(n) } ON catch let error where n > 3 { throw error } catch { return nil } }",
  "func f(_ n: Int) throws -> Int? { do { STOP; return try up(n) } ON catch let error as NSError { print(error.code); return nil } }",
  // none takes it there
  "func f(_ n: Int) throws -> Int? { do { STOP; return try up(n) } catch let wrong as WrongInATest { throw wrong } catch { return nil } }",
  "func f(_ n: Int) throws -> Int { do { STOP; return try up(n) } catch is Lost { return 1 } }",
  "func f(_ n: Int) throws -> Int { do { STOP; return try up(n) } catch { print(error); throw error } }",
  "func f(_ n: Int) throws -> Int { do { return try up(n) } catch { STOP; return 1 } }",
  "func f(_ n: Int) throws -> Int { do { func g() throws { STOP }; try g(); return 1 } catch { return 1 } }",
]

/// The test would go on where it stopped before, had the `catch` around the throw taken it.
@Test func aStopWhoseThrowIsCaughtInItsFunctionIsToldToBeThrownOn() throws {
  let bodies = try stopsInADo.enumerated().map { at, text in
    let before = text.replacing("STOP", with: "precondition(n > 0, \"no kite\")")
      .replacing("ON ", with: "")
    let found = namedInTestSupport(before, by: [.noCrashInTestSupport])
    let fix = try #require(found.first)
    let told = ", and before the first catch of each do around it there \(passedOn.dropLast()), as"
    #expect(fix.contains(told) == text.contains("ON"), "\(text)")
    return text.replacing("func f(", with: "func f\(at)(").replacing("ON ", with: passedOn)
      .replacing("STOP", with: "guard n > 0 else { throw WrongInATest(description: \"no kite\") }")
  }
  let program = """
    import Foundation
    struct WrongInATest: Error, CustomStringConvertible { let description: String }
    struct Lost: Error {}
    func up(_ n: Int) throws -> Int { if n == 7 { throw Lost() }; return n }
    \(bodies.joined(separator: "\n"))
    for f in [\((0..<10).map { "f\($0)" }.joined(separator: ", "))] {
      do { print(try f(0) ?? 0) } catch { print(error) }
    }

    """
  try inFolder { folder in
    try write(["main.swift": program], in: folder)
    try buildByTheStandard(in: folder)
    let printed = try answer(["\(folder)/main"], in: folder).split(separator: "\n")
    #expect(printed == Array(repeating: "no kite", count: 10))
  }
}

/// The error of a `catch` has the one type that all in its `do` throw, until another is thrown there.
@Test func aCatchThatReadsAnErrorOfOneTypeIsToldToNameTheType() throws {
  let shape =
    "func f(_ n: Int) throws -> Int { do { STOP; return try up(n) } CATCH { return error.code } }"
  func written(_ stop: String, _ clause: String) -> String {
    shape.replacing("STOP", with: stop).replacing("CATCH", with: clause)
  }
  let stop = "precondition(n > 0, \"no kite\")"
  let program = """
    struct WrongInATest: Error, CustomStringConvertible { let description: String }
    struct KiteError: Error { let code: Int }
    func up(_ n: Int) throws(KiteError) -> Int { throw KiteError(code: n + 1) }
    F
    do { print(try f(1)); print(try f(0)) } catch { print(error) }

    """
  let finding = namedInTestSupport(written(stop, "catch"), by: [.noCrashInTestSupport]).first
  let clause = try #require(
    finding?.firstMatch(of: /reads the error is written (catch let error as KiteError), as/)?.1)
  try inFolder { folder in
    let mended = written(
      "guard n > 0 else { throw WrongInATest(description: \"no kite\") }", passedOn + clause)
    for text in [written(stop, "catch"), mended] {
      try write(["main.swift": program.replacing("F\n", with: text + "\n")], in: folder)
      try buildByTheStandard(in: folder)
    }
    #expect(try answer(["\(folder)/main"], in: folder) == "2\nno kite")
  }
  for other in [
    "catch let error as KiteError", "catch is KiteError", "catch let KiteError.lost(error)",
  ] {
    let found = namedInTestSupport(written(stop, other), by: [.noCrashInTestSupport])
    #expect(found.first?.contains("reads the error") == false, "\(found)")
  }
}

/// The compiler warns of a test for what every error is, so no such clause is built here.
@Test(arguments: [
  "is Error", "is any Error", "let error as any Swift.Error", "let error as Foundation.NSError",
  "is Lost, let error",
])
func aCatchThatNamesWhatEveryErrorIsTakesTheThrow(what: String) {
  let found = namedInTestSupport(
    "func f() throws { do { fatalError(\"no kite\") } catch \(what) { print(1) } }",
    by: [.noCrashInTestSupport])
  #expect(found.first?.contains(passedOn.dropLast()) == true, "\(found)")
}

@Test func aStopOfSeveralLinesInTestSupportIsToldByItsParts() {
  let found = namedInTestSupport(
    "func f(_ n: Int) throws {\n  precondition(\n    n > 0,\n    \"a\"\n      + \"b\")\n}",
    by: [.noCrashInTestSupport])
  #expect(
    found.first?.contains(
      "write guard … else { throw WrongInATest(description: …) } in place of it, in a function that throws"
    ) == true)
  #expect(found.first?.hasSuffix("; each … in it is what stands there now, in its order") == true)
}

/// The rule in force cannot ask which targets those are, so it says the other mend at each place.
@Test func theRuleInForceTellsOfTheThrow() {
  let clause =
    "; where only tests depend on this target, throw an error that says the same, past any catch around it"
  for stop in ["fatalError()", "precondition(n > 0, \"a\")", "preconditionFailure(\"a\")"] {
    let text = "func f(_ n: Int) { \(stop) }"
    let found = namedInTestSupport(text, by: SwiftRule.of(.refused))
    #expect(found.count == 1)
    #expect(found.first?.hasSuffix(clause) == true, "\(found)")
    #expect(namedInTestSupport(text, by: SwiftRule.of(.coming)).count == 1)
  }
}

@Test func theErrorThatTheMendThrowsIsSaidWhole() throws {
  let finding = try #require(namedInTestSupport(stops, by: [.noCrashInTestSupport]).first)
  let said = try #require(
    finding.firstMatch(of: /fix: write (.*) in place of it, .* once in the target (.*)$/)
  ).output
  let mended = stops.replacing("-> Int", with: "throws -> Int")
    .replacing("fatalError(\"no kite\")", with: said.1)
  try inFolder { folder in
    let program = "\(said.2)\n\(mended)do { print(try fly(nil)) } catch { print(error) }\n"
    try write(["main.swift": program], in: folder)
    try buildByTheStandard(in: folder)
    #expect(try answer(["\(folder)/main"], in: folder) == "no kite")
  }
}
