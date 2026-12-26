import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let workflowFile = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .appending(path: "../../.github/workflows/gate-on-github.yml")

/// The shell script of the workflow's step `name`, with the inputs and the matrix's system as a run of 30 minutes on
/// Linux has them.
private func script(ofStep name: String) throws -> String {
  let workflow = try String(contentsOf: workflowFile, encoding: .utf8)
  let step = try #require(
    workflow.components(separatedBy: "      - name: \(name)\n").dropFirst().first)
  let body = try #require(step.components(separatedBy: "        run: |\n").dropFirst().first)
  return body.split(separator: "\n", omittingEmptySubsequences: false)
    .prefix { $0.isEmpty || $0.hasPrefix("          ") }
    .map { $0.dropFirst(min(10, $0.count)) }.joined(separator: "\n")
    .replacingOccurrences(of: "${{ inputs.minutes }}", with: "30")
    .replacingOccurrences(of: "${{ matrix.system }}", with: "Linux")
}

/// The workflow and the program it builds are of one version: the tag is written in it, as a called workflow is told of
/// no commit of its own that was tried here.
@Test func theWorkflowBuildsTheTagOfItsOwnVersion() throws {
  let workflow = try String(contentsOf: workflowFile, encoding: .utf8)
  let checkout = try #require(
    workflow.components(separatedBy: "repository: at-least/one-gate\n").dropFirst().first)
  #expect(checkout.hasPrefix("          ref: v\(oneGateVersion)\n"))
}

/// The note of a failed run, as the step that keeps it writes it from what the gate printed and how it ended.
private func failureNote(printed: String, status: String?) throws -> String {
  try inFolder { temp in
    try Data(printed.utf8).write(to: URL(fileURLWithPath: "\(temp)/gate.txt"))
    if let status {
      try Data("\(status)\n".utf8).write(to: URL(fileURLWithPath: "\(temp)/status"))
    }
    let kept = try script(ofStep: "the end of what a failed run printed is kept")
    try run(
      ["bash", "-c", kept],
      environment: .ofThisProcess(adding: ["RUNNER_TEMP": temp, "HOME": temp]),
      output: .ofThisProcess, errors: .ofThisProcess)
    return try String(contentsOfFile: "\(temp)/failed/Linux.txt", encoding: .utf8)
  }
}

/// A gate that ended by itself, whatever its last line, came to an end of its own: one that passed and could not push
/// its note (75), or left a folder it could not remove, is no run ended at its bound.
@Test func aRunThatEndedByItselfIsToldByItsStatus() throws {
  let passedWithNoNote = try failureNote(
    printed:
      "p: passed a\ngate: every step passed and is recorded here, but origin has no note of it\n",
    status: "75")
  #expect(!passedWithNoNote.contains("came to no end of its own"), "\(passedWithNoNote)")
  #expect(passedWithNoNote.contains("one-gate test --all --note ended with exit status 75"))
  let left = try failureNote(
    printed: "gate: left /tmp/x, which cannot be removed, for what its line above says\n",
    status: "1")
  #expect(!left.contains("came to no end of its own"), "\(left)")
}

/// No status written: the step was ended at its bound.
@Test func aRunWithNoStatusIsToldAsEndedAtItsBound() throws {
  let ended = try failureNote(printed: "p: a started\n", status: nil)
  #expect(ended.contains("it came to no end of its own: it was ended after 30 minutes"), "\(ended)")
}

/// A machine that was not made ready leaves no gate's failure, and the note says so in no system's name: a schedule
/// passes over a commit whose note has a line of one, and is to run this one.
@Test func aMachineNotMadeReadyIsNotedAsNoGatesFailure() throws {
  try inFolder { temp in
    let kept = try script(ofStep: "the end of what a failed run printed is kept")
    try run(
      ["bash", "-c", kept],
      environment: .ofThisProcess(adding: ["RUNNER_TEMP": temp, "HOME": temp]),
      output: .ofThisProcess, errors: .ofThisProcess)
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: "\(temp)/failed") == ["Linux.not-begun"])
    try git(["init", "--quiet", "--initial-branch=main", "\(temp)/origin"], in: temp)
    try git(
      [
        "-c", "user.name=a", "-c", "user.email=a@example.com", "commit", "--quiet", "--allow-empty",
        "-m", "a",
      ], in: "\(temp)/origin")
    try git(["clone", "--quiet", "\(temp)/origin", "\(temp)/clone"], in: temp)
    let noting = try script(ofStep: "the failure is noted on the commit")
    try run(
      ["bash", "-c", noting], in: "\(temp)/clone",
      environment: .ofThisProcess(adding: [
        "RUNNER_TEMP": temp, "HOME": temp, "DUE": "success", "SYSTEMS": "[\"Linux\", \"macOS\"]",
        "RUN": "the run's page",
      ]), output: .ofThisProcess, errors: .ofThisProcess)
    let note = try gitAnswer(["notes", "--ref=gate-failed", "show", "main"], in: "\(temp)/origin")
    #expect(
      note
        == "the run's page\nLinux: its machine was not made ready, so no gate began: the run's page says why\n"
        + "macOS: it left no output: its machine was lost, or it was cancelled")
  }
}

/// An origin that does not answer is not one that has no such note, and nothing is pushed over what it may have.
@Test func aFetchOfTheFailuresThatFailedIsNotToldAsNoNoteYet() throws {
  try inFolder { temp in
    try git(["init", "--quiet", "--initial-branch=main", "\(temp)/origin"], in: temp)
    try git(["commit", "--quiet", "--allow-empty", "-m", "a"], in: "\(temp)/origin")
    let noting = try script(ofStep: "the failure is noted on the commit")
    for isThere in [true, false] {
      let clone = "\(temp)/clone-\(isThere)"
      try git(["clone", "--quiet", "\(temp)/origin", clone], in: temp)
      if !isThere { try git(["remote", "set-url", "origin", "\(temp)/gone"], in: clone) }
      // of a run whose first job failed, which fetches no other notes before
      let (end, text) = try attemptInOneLog(
        ["bash", "-c", noting], in: clone,
        environment: .ofThisProcess(adding: [
          "RUNNER_TEMP": temp, "HOME": temp, "DUE": "failure", "SYSTEMS": "",
          "RUN": "the run's page",
        ]))
      let said = text
      #expect(end == .exited(isThere ? 0 : 1), "\(said)")
      #expect(said.contains("origin has no refs/notes/gate-failed yet") == isThere, "\(said)")
      #expect(
        said.contains("::error::origin's refs/notes/gate-failed could not be fetched") == !isThere,
        "\(said)")
    }
  }
}

/// A machine of the owner's noted the failure of macOS's gate on the commit: the note of GitHub's Linux keeps it, and has
/// its own gate's end last.
@Test func theFailureOfAnotherSystemStaysInTheNoteOfGitHubsRun() throws {
  try inFolder { temp in
    try git(["init", "--quiet", "--initial-branch=main", "\(temp)/origin"], in: temp)
    try git(["commit", "--quiet", "--allow-empty", "-m", "a"], in: "\(temp)/origin")
    let macOSs = "-- macOS\n\(FailureNote.ofAMachine)0.42.0\ngate: failed at app/ui"
    try git(
      ["notes", "--ref=gate-failed", "add", "-m", macOSs],
      in: "\(temp)/origin")
    try git(["clone", "--quiet", "\(temp)/origin", "\(temp)/clone"], in: temp)
    try write(["failed/Linux.txt": "gate: failed at p/a\n"], in: temp)
    let noting = try script(ofStep: "the failure is noted on the commit")
    // twice, as a rerun of the job finds its own
    for _ in 1...2 {
      try run(
        ["bash", "-c", noting], in: "\(temp)/clone",
        environment: .ofThisProcess(adding: [
          "RUNNER_TEMP": temp, "HOME": temp, "DUE": "success", "SYSTEMS": "[\"Linux\"]",
          "RUN": "the run's page",
        ]), output: .ofThisProcess, errors: .ofThisProcess)
    }
    let text = try gitAnswer(["notes", "--ref=gate-failed", "show", "main"], in: "\(temp)/origin")
    #expect(
      text
        == "the run's page\n\(macOSs)\n-- Linux\ngate: failed at p/a"
    )
    let note = FailureNote(text)
    #expect(note.whatFailed(on: .macOS) == "failed at app/ui")
    #expect(note.whatFailed(on: .linux) == "failed at p/a")
    #expect(
      note.ofGitHub == "the run's page\n-- Linux\ngate: failed at p/a")
  }
}

/// By a schedule, a commit whose gate failed is not run again, and one that failed on a machine of the owner's alone, of
/// another system, is.
@Test(arguments: [
  ("-- macOS\ngate: failed at app/ui", true), ("page\n-- Linux\ngate: failed", false),
])
func aScheduleRunsACommitOfWhichAnotherSystemAloneFailed(note: String, isRun: Bool) throws {
  try inFolder { temp in
    try git(["init", "--quiet", "--initial-branch=main", "\(temp)/origin"], in: temp)
    try git(["commit", "--quiet", "--allow-empty", "-m", "a"], in: "\(temp)/origin")
    try git(["notes", "--ref=gate-failed", "add", "-m", note], in: "\(temp)/origin")
    try git(["clone", "--quiet", "\(temp)/origin", "\(temp)/clone"], in: temp)
    try run(
      ["bash", "-c", try script(ofStep: "the systems with no pass noted on this commit")],
      in: "\(temp)/clone",
      environment: .ofThisProcess(adding: [
        "SYSTEMS": "[\"Linux\"]", "EVENT": "schedule", "GITHUB_OUTPUT": "\(temp)/output",
      ]), output: .ofThisProcess, errors: .ofThisProcess)
    #expect(
      try String(contentsOfFile: "\(temp)/output", encoding: .utf8)
        == "systems=\(isRun ? "[\"Linux\"]" : "[]")\n")
  }
}

/// The step that runs the gate writes how it ended, for the step after it to read.
@Test func theGatesStepWritesItsStatus() throws {
  try inFolder { temp in
    try FileManager.default.createDirectory(
      atPath: "\(temp)/bin", withIntermediateDirectories: true)
    for (name, text) in [
      ("one-gate", "echo 'gate: failed at p/a'; exit 1"), ("swift", "echo 'Swift version 6'"),
    ] {
      try Data("#!/bin/sh\n\(text)\n".utf8).write(to: URL(fileURLWithPath: "\(temp)/bin/\(name)"))
      try makeExecutable("\(temp)/bin/\(name)")
    }
    let gateStep = try script(ofStep: "one-gate test --all --note")
    let path = "\(temp)/bin:\(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")"
    let (end, _) = try attemptInOneLog(
      ["bash", "-c", gateStep],
      environment: .ofThisProcess(adding: ["RUNNER_TEMP": temp, "RUNNER_OS": "Linux", "PATH": path])
    )
    #expect(end == .exited(1))
    #expect(try String(contentsOfFile: "\(temp)/status", encoding: .utf8) == "1\n")
  }
}

/// This repository's own workflow: the job every public repository has, as the standard asks for it, and beside it
/// `make test`, which runs what no run in a container can hold.
@Test func thisRepositorysOwnWorkflowRunsTheGateAndMakeTest() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../..")
    .standardizedFileURL.path
  let own = try String(contentsOfFile: "\(root)/\(gateWorkflow)", encoding: .utf8)
  let gate = try #require(gateWorkflowToWrite.components(separatedBy: "jobs:\n").last)
  #expect(own.contains("\njobs:\n\(gate)"), "its first job is another than the README's")
  try refuseAGateWorkflowOffTheStandard(repository: root, systems: [.linux, .macOS])
  // a review's sandbox needs a newer systemd than ubuntu-24.04 has, and what is built on this one starts in no Debian 13
  #expect(own.contains("    runs-on: ubuntu-26.04\n"))
  let words = "make --old-file=build test"
  // ended before its job is, as a failure: GitHub calls a job past its own bound cancelled, and keeps nothing of it
  #expect(own.contains("    timeout-minutes: 150\n"))
  #expect(own.contains("timeout-minutes: 120\n        run: \(words)\n"))
  #expect(own.contains(" one-gate-build make build\n"))
  // the program built in the container is not built again, and the Makefile's own lines run
  let lines = try answer(
    ["sh", "-c", "\(words) --dry-run"], in: root,
    environment: .ofThisProcess(adding: outsideAnyMake)
  ).split(separator: "\n")
  #expect(lines.count == 2, "\(lines)")
  #expect(lines.first?.hasSuffix("swift test --package-path MachineTests") == true, "\(lines)")
  // last, as what it says of its pass is what whoever ran it is to do next
  #expect(lines.last?.hasSuffix("test --all") == true, "\(lines)")
}

/// One of the system's that no refusal was made for, as of a Dockerfile that is no UTF-8, is said to have no known fix.
@Test func anErrorOfTheSystemAtTheLookForAWorkflowIsSaidToHaveNoKnownFix() throws {
  let gate =
    #"{"systems": ["linux"], "parts": [{"part": "a", "checks": [{"check": "b", "run": ["true"], "fix": "c"}]}]}"#
  try inRepository([descriptionFile: gate]) { repository in
    try setOriginOnGitHub(in: repository)
    try Data([0x46, 0xE9, 0x0A]).write(to: URL(fileURLWithPath: "\(repository)/\(containerFile)"))
    let refused = try #require(
      try refusalOfNoWorkflow(in: repository, say: { _ in }, privateRepositories: { [] }))
    #expect(
      refused.hasPrefix("in the look for \(gateWorkflow), the system gave an error"), "\(refused)")
    #expect(refused.contains("it knows no fix: "), "\(refused)")
  }
}
