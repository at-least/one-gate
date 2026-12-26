import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func found(in text: String, of file: String = "Sources/A/A.swift") -> [String] {
  swiftFindings(in: text, of: file, builtOnMacOS: false, by: [.noAssert])
}

private let returns =
  "and return or throw there where what follows needs what was asserted"

private let tells = "with import Foundation, or tell the program's own log the same,"

/// What goes on, as the finding writes it with a condition and without one.
private func told(_ message: String, where condition: String? = nil) -> String {
  let line = "FileHandle.standardError.write(Data((\(message) + \"\\n\").utf8))"
  return condition.map { "if !(\($0)) { \(line) }, \(tells) \(returns)" }
    ?? "\(line), \(tells) and leave the statements after it"
}

private let shapes: [(call: String, ends: String, goesOn: String)] = [
  (
    #"assert(n > 0, "n is \(n)")"#, #"guard n > 0 else { fatalError("n is \(n)") }"#,
    told(#""n is \(n)""#, where: "n > 0")
  ),
  (
    #"Swift.assertionFailure("no kite")"#, #"Swift.fatalError("no kite")"#, told(#""no kite""#)
  ),
  (
    "assert(n > 0)", #"guard n > 0 else { fatalError("…") }"#,
    "\(told("\"…\"", where: "n > 0")); in place of … write what was found broken"
  ),
  (
    "assert(\n    n > 0,\n    \"a\"\n      + \"b\")", "guard … else { fatalError(…) }",
    "\(told("…", where: "…")); each … is what stands there now, in its order"
  ),
]

@Test(arguments: shapes)
func anAssertIsFoundWithTheTwoWaysOut(call: String, ends: String, goesOn: String) {
  let function = call.contains("Failure") ? "assertionFailure" : "assert"
  #expect(
    found(in: "func f(_ n: Int) {\n  \(call)\n}\n") == [
      "Sources/A/A.swift:2: a release build leaves \(function) out, so what it tells of goes on there and nobody is told "
        + "[no-assert]\n  fix: where the program cannot go on, write \(ends); where it can, write \(goesOn)"
    ])
}

@Test(arguments: [
  "assertionFailure(\"no kite\")\n  return nil", "assert(false, \"no kite\")\n  return nil",
])
func whatStandsAfterAnAssertionFailureIsToldOf(body: String) {
  let told = "fatalError(\"no kite\"), and delete the statements after it, which never run"
  #expect(found(in: "func f() -> Int? {\n  \(body)\n}\n").first?.contains(told) == true)
}

@Test(arguments: [
  "#if DEBUG\n  assert(isSorted(all), \"all are not sorted\")\n#endif\n",
  "#if os(macOS) && DEBUG\n  assert(isSorted(all), \"all are not sorted\")\n#endif\n",
  // functions of the file's own, or of another's
  "func assert(_ isSo: Bool) {}\nfunc f() { assert(true) }\n", "assert(that: 1, is: 2)\n",
  "#if !DEBUG\n#else\n  assert(isSorted(all), \"a\")\n#endif\n",
  "#if (DEBUG)\n  assert(isSorted(all), \"a\")\n#endif\n",
  "func f(_ assert: (Bool) -> Void) { assert(true) }\n",
  "struct A { let assert: (Bool, String) -> Void; func f() { assert(true, \"a\") } }\n",
  "kite.assert(true)\n", "precondition(a, \"b\")\n",
])
func whatAReleaseBuildLeavesOutKnowinglyIsPassedOver(text: String) {
  #expect(found(in: text) == [])
}

@Test func anAssertOutsideDebugAloneOrInATestIsJudgedByWhereItStands() {
  let call = "func f() { assert(1 == 1, \"a\") }\n"
  #expect(found(in: "#if DEBUG\n#else\n\(call)#endif\n").count == 1)
  #expect(found(in: "#if DEBUG || os(Linux)\n\(call)#endif\n").count == 1)
  #expect(found(in: "import Testing\n\(call)") == [])
  #expect(found(in: call, of: "Tests/ATests/Support.swift") == [])
}

@Test func anAssertInAnExpressionIsToldToBeAStatement() {
  let text = "func f(_ n: Int) { n > 0 ? () : assertionFailure(\"a\") }\n"
  let told =
    "; each is a statement of its own, so the expression that holds this one is written as an if first"
  #expect(found(in: text).first?.hasSuffix(told) == true)
}

/// The module's name says which is meant, where the file has one of its own.
@Test(arguments: ["assert(n > 0, \"a\")", "assertionFailure(\"a\")"])
func anAssertBehindItsModuleIsSwiftsBesideOneOfTheFilesOwn(call: String) {
  let own = "func assert(_ isSo: Bool, _ why: String) {}\nfunc assertionFailure(_ why: String) {}\n"
  #expect(found(in: "\(own)func f(_ n: Int) { \(call) }\n") == [])
  let found = found(in: "\(own)func f(_ n: Int) { Swift.\(call) }\n")
  #expect(found.count == 1)
  #expect(found.first?.contains("Swift.fatalError(\"a\")") == true)
}

/// Each way out as the finding writes it, in a release build: one ends the program with the message and one tells of it
/// and goes on, where the assert said nothing.
@Test func eachWayOutOfAnAssertTellsInAReleaseBuild() throws {
  let shapes: [(call: String, after: String, message: String)] = [
    (#"assert(n.count { $0 > 0 } == 9, "n is \(n)")"#, "", "n is [1]"),
    ("assertionFailure(\"no kite\")", "return 1", "no kite"),
    ("assert(n.isEmpty, n.count > 0 ? \"near\" : \"far\")", "", "near"),
  ]
  try inFolder { folder in
    var functions: [String] = []
    for (call, after, _) in shapes {
      let written = "func f(_ n: [Int]) -> Int {\n  \(call)\n  \(after)\n}\n"
      let fix = try #require(found(in: written).first)
      let ways = try #require(
        fix.firstMatch(
          of: /cannot go on, write (.*?)(?:, and delete .*?)?; where it can, write (.*?), with/)
      ).output
      let isFollowed = fix.contains(", and delete the statements after it")
      #expect(isFollowed == !after.isEmpty)
      let end = after.isEmpty ? "return 1" : ""
      functions += [
        "\(call); return 1", "\(ways.1)\(end.isEmpty ? "" : "; \(end)")", "\(ways.2); return 1",
      ].map { "{ (n: [Int]) -> Int in \($0) }" }
    }
    let program = """
      import Foundation
      let all: [([Int]) -> Int] = [
        \(functions.joined(separator: ",\n  "))
      ]
      guard let number = CommandLine.arguments.last.flatMap(Int.init) else { fatalError("no number") }
      print("went on with", all[number]([1]))

      """
    try write(["main.swift": program], in: folder)
    try buildByTheStandard(options: ["-O"], in: folder)
    for (at, (call, _, message)) in shapes.enumerated() {
      let ran = try (0..<3).map {
        try attemptInOneLog(["\(folder)/main", "\(at * 3 + $0)"], in: folder)
      }
      #expect(ran[0].end == .exited(0), "\(call)")
      #expect(ran[0].log == "went on with 1", "\(call)")
      #expect(ran[1].end != .exited(0), "\(call)")
      #expect(ran[1].log.contains("Fatal error: \(message)"), "\(call)")
      #expect(ran[2].end == .exited(0), "\(call)")
      #expect(ran[2].log.contains(message), "\(call)")
      // each on a line of its own
      #expect(ran[2].log.split(separator: "\n").contains("went on with 1"), "\(call)")
      #expect(ran[2].log.split(separator: "\n").count == 2, "\(call)")
    }
  }
}
