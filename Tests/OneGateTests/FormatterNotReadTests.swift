import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// As swift-format, shfmt and ruff printed them, ruff as it checks and as it writes, and as a finding of Biome is told.
private let notOpened = [
  "<unknown>: error: Unable to open a.swift: file is not readable or does not exist",
  "open ./a.sh: permission denied", "a.py: io: Too many open files (os error 24)",
  "error: Failed to read a.py: Permission denied (os error 13)",
  "a.js:0: Permission denied (os error 13) [fs/io]",
  "lstat ./a.sh: no such file or directory",
]

private func refusal(of run: (end: End, text: String)) throws -> String {
  do {
    try refuseARunThatDidNotRead("shfmt", run, files: 300, openAtOnce: 128)
  } catch let refused as Refused {
    return refused.description
  }
  return "not refused"
}

/// A run that did not read each file is refused as that, whatever else it says: its end alone does not tell it from a
/// file laid out another way, as 1 is the end of both.
@Test(arguments: [
  (End.exited(1), notOpened[0], "could not open a file, and ended with exit status 1"),
  (.exited(1), notOpened[1], "could not open a file, and ended with exit status 1"),
  (.exited(2), notOpened[2], "could not open a file, and ended with exit status 2"),
  (.exited(2), notOpened[3], "could not open a file, and ended with exit status 2"),
  (.exited(1), notOpened[4], "could not open a file, and ended with exit status 1"),
  (.exited(1), notOpened[5], "could not open a file, and ended with exit status 1"),
  (
    .exited(1), "\(notOpened[0])\n\n*** Signal 4: Backtracing from 0x7f29...",
    "could not open a file and crashed, and ended with exit status 1"
  ),
  (.exited(132), "Fatal error: Unexpected", "crashed, and ended with exit status 132"),
  (.signaled(4), "Fatal error: Unexpected", "crashed, and ended with signal 4 (SIGILL)"),
])
func aFormatterThatDidNotReadEachFileIsRefusedAsThat(end: End, said: String, what: String) throws {
  let refusal = try refusal(of: (end, said))
  #expect(refusal.contains(said), "\(refusal)")
  #expect(
    refusal.contains(
      "\nshfmt \(what); this run does not tell how the files are laid out. It was given 300 files, and a program of "
        + "this run may hold 128 open at once: "), "\(refusal)")
}

/// With no word of its own, or past its bound, the files it was given are not named as the cause.
@Test func aFormatterEndedWithNoWordOfItsOwnIsNotToldOfOpenFiles() throws {
  #expect(
    try refusal(of: (.signaled(9), ""))
      == "shfmt crashed, and ended with signal 9 (SIGKILL); this run does not tell how the files are laid out. It printed nothing, "
      + "so its cause is not known: look at whether the machine's memory ran out, as a signal 9 often comes of that"
  )
  #expect(
    try refusal(of: (.pastItsBound(of: 9), ""))
      == "shfmt ended with \(End.pastItsBound(of: 9).whatHappened); this run does not tell how the files are laid out"
  )
}

@Test(arguments: [
  (End.exited(0), ""), (.exited(1), "a.swift:1:4: error: [Spacing] remove 1 space"),
  (.exited(1), "a.sh"), (.exited(1), "a.sh:3:1: open ./b.sh: is no command"),
  (.exited(2), "a.py:1:3: invalid-syntax: Expected an expression"),
  (.exited(1), "a.js:3: not laid out as Biome does [format]"),
  (.exited(0), "a.css:0: stream did not contain valid UTF-8 [fs/io]"),
])
func whatAFormatterFindsInAFileIsNotRefusedAsAFileNotRead(end: End, said: String) throws {
  try refuseARunThatDidNotRead("shfmt", (end, said), files: 300, openAtOnce: 128)
}

/// ruff's findings in the files it read are told beside the file it could not open, in one run, and that file is not
/// told as one to lay out, as it checks and as it is laid out, for which OneGate reads it.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user")
)
func aPythonFileRuffCannotOpenIsToldAsThatBesideItsFindings() throws {
  try inRepository(["a.py": "import os\n", "b.py": "x: int = 1\n"]) { folder in
    let path = "\(folder)/b.py"
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }
    let checked = try #require(throws: Refused.self) {
      try refuseWhatRuffReports(["a.py", "b.py"], repository: folder)
    }.description
    #expect(checked.contains("a.py:1: `os` imported but unused [F401]"), "\(checked)")
    #expect(checked.contains("\nruff could not open a file, and ended with "), "\(checked)")
    #expect(!checked.contains("mend it there"), "\(checked)")
    let written = try #require(throws: Refused.self) {
      try layOutPython(["a.py", "b.py"], repository: folder)
    }.description
    #expect(
      written.contains("/b.py was not read, as the system answered Permission denied: "),
      "\(written)")
    #expect(!written.contains("it can read"), "\(written)")
  }
}
