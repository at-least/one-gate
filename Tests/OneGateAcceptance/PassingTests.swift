import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func aProgramIsJudgedToHavePassedByItsOutputAndItsErrors() throws {
  var judged = ""
  try passing(["sh", "-c", "echo out; echo err >&2"], fix: "unused") {
    judged = $0
    return true
  }
  #expect(judged == "out\nerr")
}

@Test func aProgramThatFailsIsRefusedWithTheLinesThatSayWhyAndTheFix() {
  #expect {
    try passing(["sh", "-c", "echo a; echo 'error: b' >&2; echo c; exit 3"], fix: "mend b")
  } throws: {
    "\($0)".hasSuffix(
      "error: b\nc\nsh -c echo a; echo 'error: b' >&2; echo c; exit 3 ended with exit status 3: mend b"
    )
  }
}

@Test func aProgramThatPrintedNothingIsRefusedWithItsEndAndTheFix() {
  #expect {
    try passing(["false"], fix: "mend it")
  } throws: {
    "\($0)" == "false ended with exit status 1: mend it"
  }
}

@Test func anOutputNotReadAsPassedIsRefusedThoughTheProgramEndedWithZero() throws {
  #expect {
    try passing(["echo", "Test run with 0 tests passed"], fix: "write a test") {
      !$0.contains("with 0 tests")
    }
  } throws: {
    afterTheFileNamed(in: "\($0)") == "Test run with 0 tests passed\nwrite a test"
  }
  try passing(["echo", "Test run with 2 tests passed"], fix: "write a test") {
    !$0.contains("with 0 tests")
  }
}

@Test func whyKeepsTheLinesOfSwiftsAndGosFailures() {
  let failures = [
    "✘ Test b() failed", "↳ expected 1", "a.swift:3:1: error: no b", "Test run with 2 tests failed",
    "--- FAIL: TestB (0.00s)", "FAIL\texample.com/b\t0.01s", "panic: b",
  ]
  let others = Array(repeating: "c", count: 10)
  #expect(
    why((["a"] + failures + others).joined(separator: "\n"))
      .hasSuffix(" failure's)\n" + (failures + others).joined(separator: "\n")))
}

@Test func whyKeepsTheLastThirtyLinesWhenNoneIsMarkedAndSaysWhatItLeftOut() {
  let lines = (1...40).map(String.init)
  let left =
    "(10 of the 40 lines printed are left out, 0 of them marked as a failure's)"
  #expect(
    why(lines.joined(separator: "\n")) == ([left] + lines.suffix(30)).joined(separator: "\n"))
}

/// A check's last line counts what the others name, so the end of the marked lines is kept with their start.
@Test func whyKeepsTheStartAndTheEndOfManyMarkedLinesAndSaysWhatItLeftOut() {
  let lines = (1...100).map { "error: \($0)" }
  let left =
    "(20 of the 100 lines printed are left out, 20 of them marked as a failure's)"
  #expect(
    why(lines.joined(separator: "\n"))
      == ([left] + lines.prefix(60) + lines.suffix(20)).joined(separator: "\n"))
}

/// A mark that a script's progress holds too does not hide a cause that has none.
@Test func whyKeepsTheLastLinesBesideTheMarkedOnes() {
  let lines = ["linux: begins"] + (1...20).map(String.init) + ["no space left on device"]
  let said = why(lines.joined(separator: "\n"), marks: ["linux:"])
  #expect(said.contains("\nlinux: begins\n12\n"))
  #expect(said.hasSuffix("\nno space left on device"))
}

/// What Swift Testing says of itself and an app's lines in the system's log come first and in hundreds.
@Test func whyPassesOverMarkedLinesThatTellNoFailure() {
  let noise = [
    "↳ Testing Library Version: 6.4.3", "↳ Target Platform: arm64-apple-ios",
    "2026-12-16 02:11:05.123456+0800 App[812:9931] [xpc] proxy returned error: no com.apple.commcenter",
  ]
  let end = Array(repeating: "c", count: 10)
  let said = why((noise + ["✘ Test a() failed"] + end).joined(separator: "\n"))
  #expect(said.hasSuffix(" failure's)\n" + (["✘ Test a() failed"] + end).joined(separator: "\n")))
}

@Test func whyKeepsTheLinesOfTheMarksGiven() {
  let others = Array(repeating: "c", count: 10)
  #expect(
    why((["error: a", "FAILED b"] + others).joined(separator: "\n"), marks: ["FAILED"])
      .hasSuffix(" failure's)\nFAILED b\n" + others.joined(separator: "\n")))
}

@Test func aScriptsOwnMarkPicksItsLinesBesideTheCompilers() {
  #expect {
    try passing(
      ["sh", "-c", "echo b; echo 'a gone: x'; echo d; echo 'error: c'; seq 10; exit 1"],
      marks: failureMarks + ["gone:"], fix: "mend c")
  } throws: {
    "\($0)".contains("\na gone: x\nerror: c\n1\n")
  }
}

/// An issue's description runs on past its line, as a caught error's does with the words of the program that failed,
/// up to Swift Testing's next line: those lines are kept with the issue, however much else is left out.
@Test func whyKeepsTheLinesAnIssuesDescriptionRunsOnTo() {
  let noise = (1...500).map { "progress \($0)" }
  let issue = [
    "✘ Test assembles() recorded an issue at Commands.swift:18:7: Caught error: ./gradlew -q assembleRelease: exited(1)",
    "FAILURE: Build failed with an exception.",
    "* What went wrong:",
    "Cannot find a Java installation matching languageVersion=17.",
    "",
  ]
  let end = [
    "◇ Test other() started.", "✘ Test assembles() failed after 9.000 seconds with 1 issue.",
  ]
  let said = why((noise + issue + noise + end).joined(separator: "\n"))
  #expect(said.contains("\n" + issue.joined(separator: "\n") + "\n"), "\(said)")
}

/// A description of thousands of lines keeps its first ones, and says how many it left out.
@Test func whyKeepsTheFirstLinesOfALongDescription() {
  let issue =
    ["✘ Test a() recorded an issue at a.swift:1:1: Caught error: x"]
    + (1...500).map { "line \($0)" }
  let said = why(issue.joined(separator: "\n"))
  #expect(
    said.contains("\n" + issue.prefix(1 + issueLinesKept).joined(separator: "\n") + "\n"), "\(said)"
  )
  #expect(!said.contains("\nline \(issueLinesKept + 1)\n"))
}

/// The order the refusal of a trailer says: a commit made before the whole run says none of its gate, and the run comes
/// before the last commit, on the files it is made of. Its pass is of the files, so the commit asks no second run, and no
/// commit is reworded.
@Test func theRunBeforeTheLastCommitHoldsForIt() throws {
  let gate = describedGate(describedStep("unit", "echo ran >>../ran"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["src/a": "2"], in: folder)
    try commit("Two\n\nGate: none\nUntested: one-gate test, which is still to run", in: folder)
    try write(["src/a": "3", "src/b": "new"], in: folder)
    let before = try oneGate("test", in: folder)
    #expect(before.end == .exited(0), "\(before.log)")
    try commit(
      "Three\n\nGate: one-gate test: \"gate: passed, every test step ran\"\nUntested: none",
      in: folder)
    let after = try oneGate("test", in: folder)
    #expect(after.end == .exited(0), "\(after.log)")
    #expect(
      try String(contentsOfFile: "\(folder)/../ran", encoding: .utf8) == "ran\n", "\(after.log)")
  }
}
