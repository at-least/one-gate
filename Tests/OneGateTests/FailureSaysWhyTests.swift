import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let files = ["Tests/KiteTests/A.swift", "Sources/Kite/A.swift"]

/// What `failure-says-why` finds in `code`, each finding as the gate prints it.
private func found(_ code: String, of file: String = "Tests/KiteTests/A.swift") -> [String] {
  swiftFindings(in: code, of: file, builtOnMacOS: true, by: [.failureSaysWhy])
}

/// The one finding of a call on the first line: `told` is how it names the call, the call as written or with `…` where
/// that stands over several lines, and the fix's callee is what stands before the call's first bracket.
private func finding(
  code: String, told: String, _ prints: String, of file: String
) -> String {
  let callee = String(code.prefix { $0 != "(" })
  return
    "\(file):1: \(told) \(prints), so it says neither what was called nor what was wanted [failure-says-why]\n"
    + "  fix: write what was called, what it gave and what was wanted: \(callee)(\"<call> gave \\(value), wanted <result>\")"
}

/// The words of a literal alone are whitespace, an escape read as Swift reads it, in a file of the program's as in a
/// test's: `code` is the call, `told` how the finding names it, as one over several lines is `callee(…)`.
@Test(
  arguments: [
    ("Issue.record(\"\\(value)\")", "Issue.record(\"\\(value)\")", "prints a value alone"),
    ("XCTFail(\"\\(error)\")", "XCTFail(\"\\(error)\")", "prints a value alone"),
    (
      "Issue.record(\"\\(a)\\n\\t\\(b)\")", "Issue.record(\"\\(a)\\n\\t\\(b)\")",
      "prints a value alone"
    ),
    (
      "Issue.record(\" \\(a)  \\(b) \")", "Issue.record(\" \\(a)  \\(b) \")", "prints a value alone"
    ),
    ("XCTFail(\"\\(status)\\n\")", "XCTFail(\"\\(status)\\n\")", "prints a value alone"),
    ("Issue.record(#\"\\#(value)\"#)", "Issue.record(#\"\\#(value)\"#)", "prints a value alone"),
    ("Testing.Issue.record(\"\\(x)\")", "Testing.Issue.record(\"\\(x)\")", "prints a value alone"),
    ("XCTest.XCTFail(\"\\(x)\")", "XCTest.XCTFail(\"\\(x)\")", "prints a value alone"),
    (
      "Issue.record(\"\\(items.map { \"\\($0)\" }.joined(separator: \",\"))\")",
      "Issue.record(\"\\(items.map { \"\\($0)\" }.joined(separator: \",\"))\")",
      "prints a value alone"
    ),
    (
      "Issue.record(\"\\(value)\", severity: .warning)",
      "Issue.record(\"\\(value)\", severity: .warning)", "prints a value alone"
    ),
    (
      "XCTFail(\"\\(x)\", file: #filePath, line: #line)",
      "XCTFail(\"\\(x)\", file: #filePath, line: #line)", "prints a value alone"
    ),
    // in a raw literal the interpolation is \#(…): a \(…) there is text, and says nothing of a value
    ("Issue.record(#\"\"\"\n  \\#(value)\n  \"\"\"#)", "Issue.record(…)", "prints a value alone"),
    ("Issue.record(\"\")", "Issue.record(\"\")", "prints nothing"),
    ("Issue.record(\"   \")", "Issue.record(\"   \")", "prints nothing"),
    ("XCTFail(\"\\n\\t\")", "XCTFail(\"\\n\\t\")", "prints nothing"),
    ("Issue.record(\"\"\"\n  \"\"\")", "Issue.record(…)", "prints nothing"),
  ] as [(String, String, String)])
func aFailureThatPrintsAValueAloneIsRefused(code: String, told: String, prints: String) {
  for file in files {
    #expect(
      found("\(code)\n", of: file) == [finding(code: code, told: told, prints, of: file)], "\(file)"
    )
  }
}

/// A call over several lines is read by the tree, and told at its first line.
@Test func aCallOverSeveralLinesIsReadAtItsFirstLine() {
  let text = """
    import Testing

    @Test func a() {
      Issue.record(
        "\\(value)"
      )
      XCTFail(
        "\\(x)", file: #filePath, line: #line)
      Testing.Issue
        .record(
          \"\"\"
          \\(value)
          \"\"\"
        )
    }
    """
  #expect(
    found(text) == [
      "Tests/KiteTests/A.swift:4: Issue.record(…) prints a value alone, so it says neither what was called nor what was "
        + "wanted [failure-says-why]\n  fix: write what was called, what it gave and what was wanted: "
        + "Issue.record(\"<call> gave \\(value), wanted <result>\")",
      "Tests/KiteTests/A.swift:7: XCTFail(…) prints a value alone, so it says neither what was called nor what was wanted "
        + "[failure-says-why]\n  fix: write what was called, what it gave and what was wanted: "
        + "XCTFail(\"<call> gave \\(value), wanted <result>\")",
      "Tests/KiteTests/A.swift:9: Testing.Issue.record(…) prints a value alone, so it says neither what was called nor "
        + "what was wanted [failure-says-why]\n  fix: write what was called, what it gave and what was wanted: "
        + "Testing.Issue.record(\"<call> gave \\(value), wanted <result>\")",
    ])
}

/// The words say what was called and what was wanted, or are not known here.
@Test(arguments: [
  "Issue.record(\"decode gave \\(value), wanted .ok\")",
  "XCTFail(\"expected 200, got \\(status)\")",
  "Issue.record(\"?\")",
  "Issue.record(\"\\u{3F}\")",
  "Issue.record(#\"a: \\#(value)\"#)",
  "Issue.record(#\"\\(value)\"#)",
  "Issue.record(\"\"\"\n  decode gave \\(value), wanted .ok\n  \"\"\")",
  "Issue.record(message)",
  "Issue.record(try words())",
  "Issue.record(\"a: \" + \"\\(value)\")",
  "Issue.record(\"\\(value)\" + \", wanted .ok\")",
  "Issue.record(\"\\(value)\".description)",
  "Issue.record((\"\\(value)\"))",
  "Issue.record()",
  "Issue.record(sourceLocation: here)",
  "Kite.Issue.record(\"\\(x)\")",
  "record(\"\\(x)\")",
  "Other.XCTFail(\"\\(x)\")",
  "XCTFail(message)",
  "let a = \"\\(value)\"",
  "print(\"\\(value)\")",
])
func aFailureThatSaysWhatWasCalledStands(code: String) {
  for file in files { #expect(found("\(code)\n", of: file) == [], "\(file): \(code)") }
}

/// `one-gate standard --coming` tells of each, and counts them among what is coming.
@Test func whatAFailureThatPrintsAValueAloneLeavesIsToldAmongWhatIsComing() throws {
  try inRepository([
    "Tests/KiteTests/a.swift": "import Testing\n\n@Test func a() { Issue.record(\"\\(value)\") }\n",
    "Tests/KiteTests/b.swift": "import XCTest\n\nfunc b() { XCTFail(\"\\(error)\") }\n",
    "Tests/KiteTests/c.swift":
      "import Testing\n\nfunc c() { Issue.record(\"c gave \\(value), wanted .ok\") }\n",
  ]) { folder in
    let refused = #expect(throws: Refused.self) {
      try placesLeft(
        by: OwnRules(swift: [.failureSaysWhy]), afterTheStandard: nil, repository: folder,
        systems: [.linux],
        frozen: [],
        describedBy: PackagesDescribed())
    }
    let said = refused?.description ?? ""
    #expect(
      said.contains(
        "Tests/KiteTests/a.swift:3: Issue.record(\"\\(value)\") prints a value alone, so it says neither"
      ),
      "\(said)")
    #expect(
      said.contains("Tests/KiteTests/b.swift:3: XCTFail(\"\\(error)\") prints a value alone"),
      "\(said)")
    #expect(!said.contains("c.swift"), "\(said)")
    #expect(
      said.hasSuffix(
        "\n2 places are left that a later version refuses by a rule that is coming (failure-says-why), as said above: "
          + "one-gate test does not refuse them yet"), "\(said)")
  }
}
