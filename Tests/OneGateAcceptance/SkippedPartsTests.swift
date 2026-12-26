import Foundation
import OneGate
import OneGateFixtures
import Testing

/// Each entry that runs a program writes its name into `ran`, which git ignores.
private func files(buildReads: String? = "src") -> [String: String] {
  let lines = """
            {
              "check": "lines",
              "refuse-lines": { "pattern": "planted", "among": ["src"] },
              "reads": ["src"],
              "fix": "mend lines"
            }
    """
  return [
    "src/a": "1", "web/a": "1", "other": "1", ".gitignore": "ran\nbroken\n",
    "one-gate.json": describedGate(
      describedStep("unit", "echo unit >> ran"),
      describedStep("page", "echo page >> ran", reads: "web"),
      checks: [
        describedCheck("build", "echo build >> ran; ! test -e broken", reads: buildReads), lines,
      ]),
  ]
}

/// What ran since it was last asked, and the lines of the part.
private func test(in folder: String) throws -> (end: End, ran: String, said: [String]) {
  let ran = "\(folder)/ran"
  try? FileManager.default.removeItem(atPath: ran)
  let run = try oneGate("test", in: folder)
  return (
    run.end, (try? String(contentsOfFile: ran, encoding: .utf8)) ?? "",
    run.log.split(separator: "\n").map { String($0).replacing(#/ \(\d+s\)/#, with: "") }
      .filter { $0.hasPrefix("src: ") }
  )
}

@Test func aPartOfWhichNothingIsConcernedByAChangeIsSkippedWholeInOneLine() throws {
  try inRepository(files()) { folder in
    #expect(try test(in: folder).ran == "build\nunit\npage\n")
    try write(["other": "2"], in: folder)
    let elsewhere = try test(in: folder)
    #expect(elsewhere.end == .exited(0))
    #expect(elsewhere.ran == "")
    #expect(
      elsewhere.said == [
        "src: skipped build lines unit page, the whole part: of each, it passed for the files it reads, by OneGate "
          + oneGateVersion
      ])
    // a run of all skips no part
    let all = try oneGate(
      "test", "--all", in: folder, environment: ["ONE_GATE_CONTAINER": "a test"])
    #expect(all.end == .exited(0), "\(all.log)")
    #expect(all.log.contains("src: passed build lines unit page"), "\(all.log)")
  }
}

@Test func everyCheckOfAPartRunsWhereOneOfItsStepsIsToRun() throws {
  try inRepository(files()) { folder in
    #expect(try test(in: folder).end == .exited(0))
    try write(["web/a": "2"], in: folder)
    let changed = try test(in: folder)
    #expect(changed.end == .exited(0))
    #expect(changed.ran == "build\npage\n")
    #expect(changed.said.contains("src: lines passed"), "\(changed.said)")
    #expect(changed.said.last == "src: passed build lines page; skipped unit", "\(changed.said)")
  }
}

@Test func aCheckThatNamesNoReadsKeepsItsPartFromBeingSkippedAndIsNamed() throws {
  try inRepository(files(buildReads: nil)) { folder in
    #expect(try test(in: folder).end == .exited(0))
    let again = try test(in: folder)
    #expect(again.end == .exited(0))
    #expect(again.ran == "build\n")
    #expect(
      again.said.first?.hasPrefix(
        "src: runs, as its check build has no \"reads\", and nothing else of the part is to run: ")
        == true,
      "\(again.said)")
    #expect(again.said.last == "src: passed build lines; skipped unit page", "\(again.said)")
    // where another is to run it is not the reason
    try write(["src/a": "2"], in: folder)
    let changed = try test(in: folder)
    #expect(changed.ran == "build\nunit\n")
    #expect(!changed.said.contains { $0.contains("has no \"reads\"") }, "\(changed.said)")
  }
}

/// What it failed for may be no file: a tool, or the network. Nothing else of the part is to run.
@Test func aCheckThatFailedRunsAgainThoughItsFilesAreTheSame() throws {
  try inRepository(files(buildReads: "other")) { folder in
    #expect(try test(in: folder).end == .exited(0))
    try write(["other": "2", "broken": ""], in: folder)
    let failed = try test(in: folder)
    #expect(failed.end == .exited(1))
    #expect(failed.ran == "build\n")
    try FileManager.default.removeItem(atPath: "\(folder)/broken")
    let mended = try test(in: folder)
    #expect(mended.end == .exited(0))
    #expect(mended.ran == "build\n")
    #expect(try test(in: folder).ran == "")
  }
}
