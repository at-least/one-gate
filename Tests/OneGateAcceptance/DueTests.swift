import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The bytes git prints for a commit of main as it lists them: its id and the line's end.
private let bytesOfACommitListed = 41

/// A repository `app` whose main is `commits` long after its first, and a clone of it in the folder `clones`.
private func withAMain(
  of commits: Int, _ work: (_ origin: String, _ folder: String) throws -> Void
) throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { origin in
    let folder = URL(fileURLWithPath: origin).deletingLastPathComponent().path
    // by awk, as a list of them made here would be this process's memory
    try run(
      [
        "sh", "-c",
        """
        awk -v commits="$2" 'BEGIN { for (n = 1; n <= commits; n++) {
          printf "commit refs/heads/main\\ncommitter gate <gate@example.com> %d +0000\\ndata 1\\nx\\n", 1797000000 + n
          if (n == 1) print "from refs/heads/main^0" } }' | git -C "$1" fast-import --quiet
        """, "sh", origin, "\(commits)",
      ], output: .ofThisProcess, errors: .ofThisProcess)
    try git(["clone", "--quiet", "--bare", origin, "\(folder)/clones/app.git"], in: folder)
    try work(origin, folder)
  }
}

/// Notes a pass on Linux on as many commits as main has, none of them of main, as a main written anew leaves them.
private func notePasses(onOthers commits: Int, in origin: String) throws {
  try run(
    [
      "sh", "-c",
      """
      awk -v commits="$2" 'BEGIN {
        printf "commit refs/notes/gate/linux\\ncommitter gate <gate@example.com> 1797000000 +0000\\ndata 1\\nx\\n"
        # ids whose beginnings differ, as those of commits do
        for (n = 1; n <= commits; n++) {
          id = sprintf("%04x%04x", n * 40503 % 65536, n / 65536)
          printf "M 100644 inline %s/%s%032d\\ndata 1\\nx\\n", substr(id, 1, 2), substr(id, 3), 0 } }' | git -C "$1" fast-import --quiet
      """, "sh", origin, "\(commits)",
    ], output: .ofThisProcess, errors: .ofThisProcess)
}

/// The most memory `one-gate due` held of a main so long, in bytes, with as many notes of passes on other commits. With no
/// pass on main each question is asked of all its commits; where its first commit alone passed and was looked at, each is
/// answered there.
private func memoryHeld(ofAMainOf commits: Int, itsFirstPassed: Bool) throws -> Int {
  var held = 0
  try withAMain(of: commits) { origin, folder in
    let first = try gitAnswer(["rev-list", "--max-parents=0", "main"], in: origin)
    try notePasses(onOthers: commits, in: origin)
    if itsFirstPassed {
      let blob = try gitAnswer(["rev-parse", "\(first):one-gate.json"], in: origin)
      let look = #"{"at":"2026-12-01T00:00:00Z","gate":"\#(blob)","judged":true}"#
      for (ref, note) in [("gate/linux", "Linux, Swift 6: src"), ("gate-reads", look)] {
        try git(["notes", "--ref=\(ref)", "add", "--message", note, first], in: origin)
      }
    }
    let ran = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "due", "--each", "\(folder)/clones"], in: folder)
    try #require(ran.end == .exited(0), "\(ran.log)")
    let last = itsFirstPassed ? first : "none"
    try #require(ran.log.contains(#""lastPassed":"\#(last)""#), "\(ran.log)")
    let said = try #require(ran.log.split(separator: "\n").last)
    held = try #require(
      Int(said.replacing("held at most ", with: "", maxReplacements: 1)), "\(ran.log)")
  }
  return held
}

/// Main's length is bounded by nothing, and a program that held its list would hold the bytes git prints at the least: of
/// two mains the longer is to cost it less than those of the commits it has more.
@Test(arguments: [false, true])
func theMemoryOfALookAtWhatIsDueDoesNotFollowMainsLength(itsFirstPassed: Bool) throws {
  let (short, long) = (1_000, 150_000)
  let ofTheShort = try memoryHeld(ofAMainOf: short, itsFirstPassed: itsFirstPassed)
  let ofTheLong = try memoryHeld(ofAMainOf: long, itsFirstPassed: itsFirstPassed)
  let listed = (long - short) * bytesOfACommitListed
  #expect(
    ofTheLong - ofTheShort < listed,
    "\(ofTheShort) bytes for \(short) commits and \(ofTheLong) for \(long)")
}

/// The one pass lies behind more commits than a look has in memory at once, and is met. The last look at the reads, by its
/// time, is on the newest commit, before more of them than are read at once: it stands, so the reads are not due again.
/// So do the failure and the runs that decided nothing that newer commits have, which the look met before that page's border.
@Test func aPassBehindAPageOfCommitsIsMetAndTheLastOfManyLooksStands() throws {
  try withAMain(of: 10_500) { origin, folder in
    let commits = try gitAnswer(["rev-list", "main"], in: origin).split(separator: "\n")
    let first = String(try #require(commits.last))
    let blob = try gitAnswer(["rev-parse", "\(first):one-gate.json"], in: origin)
    func note(_ text: String, _ ref: String, on commit: String) throws {
      try git(["notes", "--ref=\(ref)", "add", "--message", text, commit], in: origin)
    }
    try note("Linux, Swift 6: src", "gate/linux", on: first)
    let now = Date().formatted(.iso8601)
    let newest = String(commits[0])
    try note(#"{"at":"\#(now)","gate":"\#(blob)","judged":true}"#, "gate-reads", on: newest)
    // an earlier look, at another description, on many after it
    try note(
      #"{"at":"2026-01-01T00:00:00Z","gate":"another","judged":true}"#, "gate-reads", on: first)
    let copies = commits[1...150].map { "\(first) \($0)\n" }.joined()
    try write(["copies": copies], in: folder)
    try run(
      [
        "sh", "-c",
        "git -C \"$1\" -c user.name=gate -c user.email=gate@example.com notes --ref=gate-reads copy --stdin <\"$2\"/copies",
        "sh", origin, folder,
      ],
      output: .ofThisProcess, errors: .ofThisProcess)
    let (undecided, failed) = (String(commits[1]), String(commits[2]))
    // as many as a commit is left after
    for at in ["2026-12-01T00:00:00Z", "2026-12-02T00:00:00Z"] {
      try git(
        [
          "notes", "--ref=gate-undecided/linux", "append", "--message", "\(at) failed at src/late",
          undecided,
        ], in: origin)
    }
    try note(
      "-- Linux\none-gate test --all --note --unattended, OneGate 0.45.1\ngate: failed at src/unit",
      "gate-failed", on: failed)
    let ran = try attemptInOneLog(
      ["\(try folderOfOneGate())/one-gate", "due", "--each", "\(folder)/clones"], in: folder)
    #expect(ran.end == .exited(0), "\(ran.log)")
    #expect(ran.log.contains(#""lastPassed":"\#(first)""#), "\(ran.log)")
    let lines = ran.log.split(separator: "\n")
    for (commit, told) in [
      (failed, #""failedOnOwnMachine":"failed at src/unit""#),
      (undecided, #""undecidedOnOwnMachine":"failed at src/late""#),
    ] {
      #expect(
        lines.contains { $0.contains(told) && $0.contains(#""commit":"\#(commit)""#) },
        "\(told): \(ran.log)")
    }
    #expect(!ran.log.contains(#""run":"one-gate reads"#), "\(ran.log)")
  }
}

/// A look asks for the failures a page of commits at a time: the first commit's lies on the page after the tip's, with no pass
/// between them to end the walk over main, and it was over once the tip failed. Before that the first one's is the newest, and
/// is told though it lies there.
@Test func aFailureBehindAPageOfCommitsDoesNotTakeThePlaceOfTheNewest() throws {
  try withAMain(of: 10_500) { origin, folder in
    let commits = try gitAnswer(["rev-list", "main"], in: origin).split(separator: "\n")
    let (tip, first) = (String(commits[0]), String(try #require(commits.last)))
    for (commit, step) in [(first, "src/older"), (tip, "src/newest")] {
      try git(
        [
          "notes", "--ref=gate-failed", "add", "--message",
          "-- Linux\none-gate test --all --note --unattended, OneGate 0.45.1\ngate: failed at \(step)",
          commit,
        ], in: origin)
      let ran = try attemptInOneLog(
        ["\(try folderOfOneGate())/one-gate", "due", "--each", "\(folder)/clones"], in: folder)
      #expect(ran.end == .exited(0), "\(ran.log)")
      let failures = ran.log.split(separator: "\n").filter {
        $0.contains(#""failedOnOwnMachine""#)
      }
      #expect(failures.count == 1, "\(ran.log)")
      #expect(
        failures.first?.contains(
          #""commit":"\#(commit)","failedOnOwnMachine":"failed at \#(step)""#)
          == true, "\(ran.log)")
    }
  }
}

/// A wrong path is mended by another word of the command, not by rights or a volume.
@Test(arguments: [["due"], ["standard"], ["standard", "--coming"]], ["none", "file"])
func aFolderOfClonesThatIsNoFolderIsRefusedWithWhatIsWanted(command: [String], path: String) throws
{
  try inFolder { folder in
    try write(["file": ""], in: folder)
    let ran = try attemptInOneLog(
      ["\(try folderOfOneGate())/one-gate"] + command + ["--each", path], in: folder)
    let text = ran.log
    let called = "one-gate \(command.joined(separator: " ")) --each"
    #expect(ran.end == .exited(1), "\(text)")
    #expect(
      text.contains("/\(path) is no folder: \(called) takes the folder that holds the clones"),
      "\(text)")
    #expect(text.contains(": \(called) <folder of clones> [--repository "), "\(text)")
    #expect(!text.contains("was not read"), "\(text)")
  }
}

@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a folder whatever its rights, so none is refused: run this test as another user"),
  arguments: ["due", "standard"])
func aFolderOfClonesThatMayNotBeReadIsToldInTheSystemsWords(command: String) throws {
  try inFolder { folder in
    let closed = "\(folder)/closed"
    try FileManager.default.createDirectory(
      atPath: closed, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o300])
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed)
    }
    let ran = try attemptInOneLog(
      ["\(try folderOfOneGate())/one-gate", command, "--each", closed], in: folder)
    let text = ran.log
    #expect(ran.end == .exited(1), "\(text)")
    #expect(
      text.contains("/closed was not read, as the system answered Permission denied: "), "\(text)")
  }
}

/// An error of the system that no refusal is for is told as one whose fix OneGate does not know, and not by Foundation's
/// words alone: here of the list of the files that a run shipped, which is no UTF-8.
@Test func anErrorOfTheSystemsIsToldAsOneOfNoKnownFix() throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    let kept = "\(folder)/.git/gate-shipped/\(tree)-\(GateSystem.current.rawValue)"
    try FileManager.default.createDirectory(atPath: kept, withIntermediateDirectories: true)
    try Data([0x46, 0xE9, 0x0A]).write(to: URL(fileURLWithPath: "\(kept)/manifest"))
    let ran = try oneGate("shipped", "\(folder)/out", in: folder)
    let text = ran.log
    #expect(ran.end == .exited(1), "\(text)")
    #expect(
      text.contains("the system gave an error OneGate has no refusal for, so it knows no fix"),
      "\(text)")
  }
}
