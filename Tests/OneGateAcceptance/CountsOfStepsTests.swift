import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What the pass of `line`, a step's or a whole run's, is once OneGate 0.1.0 gave it, whose program was another, with the
/// count that `raised` names one lower than it is now.
private func asOfBefore(_ line: String, raised: String? = nil) throws -> String {
  var line = line.replacing(#/OneGate [^ :,]+( \([0-9a-f]+\))?/#) {
    "OneGate 0.1.0\($0.output.1 == nil ? "" : " (000000000000)")"
  }
  if let raised {
    let count = try #require(
      line.firstMatch(of: try Regex(", \(raised) \\d+ [0-9a-f]+")), "\(line)")
    line.replaceSubrange(count.range, with: ", \(raised) 0 00000000")
  }
  return line
}

private let skippedByItsOwn =
  "src: skipped unit more, the whole part: of each, it passed for the files it reads, by OneGate 0.1.0"

/// The line of a step that runs for the count of `what`, in the words of the table after it.
private func runsAgain(_ step: String, for what: String) -> String {
  "src: \(step) runs again, though nothing it reads changed since it passed by OneGate 0.1.0, as what \(what) goes "
    + "through is stricter now: "
}

private let whatEachCountIsOf = ["every step": "every step", "run": "a step of \"run\""]

private let files = [
  "src/a": "1", "other": "1",
  "one-gate.json": describedGate(
    describedStep("unit", "grep -q . src/a"), describedStep("more", "true", reads: "other")),
]

@Test func theProgramSkipsAStepThatPassedUnderTheSameCountsAndRunsItWhereOneWasRaised() throws {
  try inRepository(files) { folder in
    let first = try oneGate("test", in: folder)
    try #require(first.end == .exited(0), "\(first.log)")
    let git = try gitAnswer(["rev-parse", "--path-format=absolute", "--git-dir"], in: folder)
    let records = ["unit", "more"].map { "\(git)/gate-records/steps/src/\($0)" }
    let kept = try records.map { try String(contentsOfFile: $0, encoding: .utf8) }
    /// The run after both steps passed as `asOfBefore` has it.
    func ran(raised: String? = nil) throws -> String {
      for (record, line) in zip(records, kept) {
        try asOfBefore(line, raised: raised).write(
          toFile: record, atomically: true, encoding: .utf8)
      }
      let run = try oneGate("test", in: folder)
      #expect(run.end == .exited(0), "\(run.log)")
      return run.log
    }

    let same = try ran()
    #expect(same.contains(skippedByItsOwn), "\(same)")

    for (raised, what) in whatEachCountIsOf {
      let again = try ran(raised: raised)
      #expect(again.contains(runsAgain("unit", for: what)), "\(again)")
      #expect(again.contains("src: passed unit more"), "\(again)")
      // once for the raise
      #expect(!again.contains("more runs again"), "\(again)")
    }

    // what one of them reads changed besides
    try write(["src/a": "2"], in: folder)
    let changed = try ran()
    #expect(changed.contains("src: passed unit; skipped more"), "\(changed)")
    #expect(!changed.contains("runs again"), "\(changed)")
  }
}

/// A round's clone has the notes on origin alone.
@Test func inACloneMadeAnewTheNoteOfAPassOfBeforeServesTheStepsWhoseCountsItHas() throws {
  try inRepository(files) { origin in
    let all = try oneGate(
      "test", "--all", in: origin, environment: ["ONE_GATE_CONTAINER": "a test"])
    try #require(all.end == .exited(0), "\(all.log)")
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: origin)
    let head = try gitAnswer(["rev-parse", "HEAD"], in: origin).prefix(12)
    let records = try gitAnswer(
      ["rev-parse", "--path-format=absolute", "--git-path", "gate-records"], in: origin)
    let pass = try #require(
      try String(contentsOfFile: "\(records)/\(tree)", encoding: .utf8).split(separator: "\n")
        .map(String.init).last)

    /// The first run of a clone made anew, whose origin has `line` as HEAD's note, once `files` are written in it.
    func ran(_ name: String, noted line: String, writing files: [String: String] = [:]) throws
      -> String
    {
      try git(
        [
          "notes", "--ref=refs/notes/gate/\(GateSystem.current.rawValue.lowercased())", "add",
          "--force", "-m", line,
        ], in: origin)
      let clone = "\(folderHolding(origin))/\(name)"
      try git(["clone", "--quiet", origin, clone], in: origin)
      try write(files, in: clone)
      let run = try oneGate("test", in: clone)
      #expect(run.end == .exited(0), "\(run.log)")
      return run.log
    }

    let same = try ran("same", noted: asOfBefore(pass))
    #expect(
      same.contains(
        "src: skipped unit more, the whole part: of each, nothing it reads changed since \(head), the last commit every "
          + "step passed for, by OneGate 0.1.0"), "\(same)")

    for (raised, what) in whatEachCountIsOf {
      let again = try ran(
        "raised-\(raised.replacing(" ", with: "-"))", noted: asOfBefore(pass, raised: raised))
      #expect(again.contains(runsAgain("unit", for: what)), "\(again)")
      #expect(again.contains("src: passed unit more"), "\(again)")
    }

    let changed = try ran("changed", noted: asOfBefore(pass), writing: ["src/a": "2"])
    #expect(changed.contains("src: passed unit; skipped more"), "\(changed)")

    // as each line of a OneGate that kept no counts
    let without = try asOfBefore(pass).replacing(#/, every step [^:]+/#, with: "")
    let none = try ran("without", noted: without)
    #expect(none.contains("src: passed unit more"), "\(none)")
    #expect(none.contains("has every step passed for it on this system, so each"), "\(none)")
  }
}
