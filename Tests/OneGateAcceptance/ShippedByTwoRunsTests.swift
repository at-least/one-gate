import Foundation
import OneGate
import OneGateFixtures
import Testing

/// A part whose step `build` ships the file `out/<name>`, which holds the part's name, tested by its step `uses`.
private func partThatShips(_ name: String) -> String {
  let build = describedStep("build", "mkdir -p out && echo \(name) >out/\(name)")
    .replacing(
      #""fix""#,
      with: #""ships": { "files": ["out/\#(name)"], "tested-by": ["uses"] }, "fix""#)
  return """
    { "part": \(quotedInJSON(name)), "steps": [
    \(build),
    \(describedStep("uses", "cat out/\(name)"))
    ] }
    """
}

/// A `cp` that says, in the file `copying` beside its folder, that it was started for a file that ships, waits until the file
/// `go` is there, or the folder is gone with the test, and then copies as the system's does.
private let cpThatWaits = """
  #!/bin/sh
  beside="${0%/*}/.."
  if [ "$1" = -pL ]; then
    : >"$beside/copying"
    while [ -d "$beside" ] && [ ! -e "$beside/go" ]; do sleep 0.05; done
  fi
  exec /bin/cp "$@"
  """

/// Two worktrees of a clone keep the files of one tree at once, each run those of another part. The first's copy waits
/// between what it read of the place and its move there, and the second begins then. It waits for the first and adds to what
/// that one kept: else the later move would replace the other's files, though the pass of their run is recorded.
@Test func twoWorktreesThatKeepOneTreeAtOnceKeepBothRunsFiles() throws {
  let gate = """
    { "systems": ["linux", "macOS"], "parts": [
    \(partThatShips("first")),
    \(partThatShips("second"))
    ] }
    """
  try inRepository(["src/a": "1", "one-gate.json": gate, ".gitignore": "/out/\n"]) { folder in
    let (beside, other) = ("\(folder)/..", "\(folder)-other")
    try git(["worktree", "add", "--quiet", other], in: folder)
    try write(["programs/cp": cpThatWaits], in: beside)
    try makeExecutable("\(beside)/programs/cp")
    let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
    func start(_ part: String, in checkout: String, path: String) throws -> Running {
      try Running(
        ["env"] + onThisMachine() + [
          try besideTheTests("interrupted-gate"), "all-of-one-part", part,
        ],
        in: checkout, environment: .ofThisProcess(adding: ["PATH": path]),
        output: .file("\(beside)/\(part)"), errors: .file("\(beside)/\(part)"))
    }

    let first = try start("first", in: folder, path: "\(beside)/programs:\(path)")
    try wait { FileManager.default.fileExists(atPath: "\(beside)/copying") }
    let second = try start("second", in: other, path: path)
    // where it does not wait it keeps its files, and the first then moves its own into their place
    try wait {
      let its = said(in: "\(beside)/second")
      return its.contains("waiting for the shipped files") || its.contains("gate: kept ")
    }
    try write(["go": ""], in: beside)
    let ends = (try first.wait(), try second.wait())
    let (ofTheFirst, ofTheSecond) = (said(in: "\(beside)/first"), said(in: "\(beside)/second"))
    #expect(ends.0 == .exited(0), "\(ofTheFirst)")
    #expect(ends.1 == .exited(0), "\(ofTheSecond)")
    #expect(ofTheSecond.contains("waiting for the shipped files kept in "), "\(ofTheSecond)")

    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    let place = "\(folder)/.git/gate-shipped/\(tree)-\(GateSystem.current.rawValue)"
    let manifest = said(in: "\(place)/manifest").split(separator: "\n")
    #expect(manifest.count { $0.hasPrefix("entry ") } == 2, "\(manifest)")
    for name in ["first", "second"] {
      #expect(manifest.contains { $0.hasSuffix("  out/\(name)") }, "\(manifest)")
      #expect(said(in: "\(place)/files/out/\(name)") == "\(name)\n", "\(ofTheSecond)")
    }
  }
}
