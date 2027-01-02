import Foundation
import OneGateFixtures
import ProcessRunner
import Testing

@testable import OneGate
@testable import OneGateSteps

// The walls of a review on macOS as their text, which both systems make; that macOS holds a reviewer to it is for
// MachineTests to show, as no sandbox starts inside another.

private let running = "/Users/kite/\(reviewsFolderInHome)/\(runningReviews)"
private let folder = "\(running)/a"

private func walls(
  home: String = "/Users/kite", shown: [String] = ["/opt/tools"],
  program: String? = "/Users/kite/bin/fake",
  readable: [String] = ["\(folder)/seatbelt", "\(folder)/tree"],
  writable: [String] = ["\(folder)/home", "\(folder)/found"],
  shared: [String] = ["/Users/kite/shared"]
) -> ReviewSeatbelt {
  ReviewSeatbelt(
    home: home, running: running, folder: folder, shown: shown, program: program,
    readable: readable, writable: writable, shared: shared)
}

/// The place of a rule in the profile, of which the last that fits holds.
private func place(
  of rule: String, in text: String, sourceLocation: SourceLocation = #_sourceLocation
) throws -> Int {
  let rules = text.split(separator: "\n").map(String.init)
  return try #require(
    rules.firstIndex(of: rule), "\(rule) is not in\n\(text)", sourceLocation: sourceLocation)
}

/// Nothing is written but in the system's folders of temporary files and where the review is given to write.
@Test func aSeatbeltDeniesEachWriteButInTheFoldersOfTemporaryFiles() throws {
  let text = try walls().profileText()
  #expect(text.hasPrefix("(version 1)\n(allow default)\n(deny file-write*)\n"), "\(text)")
  let allowed = try place(
    of: #"(allow file-write* (subpath "/private/tmp") (subpath "/private/var/tmp") "#
      + #"(subpath "/private/var/folders") (subpath "/dev"))"#, in: text)
  #expect(allowed == 3)
}

/// The home and the other volumes are followed by name, and neither read nor written, and neither docker's socket nor that of
/// the user's ssh-agent is reached.
@Test func aSeatbeltHidesTheHomeAndTheSocketsOfTheUsersDaemons() throws {
  let text = try walls().profileText()
  let hidden = #"(subpath "/Users/kite") (subpath "/Volumes")"#
  let denied = try place(of: "(deny file-read* file-write* \(hidden))", in: text)
  #expect(try place(of: "(allow file-read-metadata \(hidden))", in: text) == denied + 1)
  let sockets = try place(
    of: "(deny network-outbound \(hidden) (literal \"/private/var/run/docker.sock\") "
      + #"(regex #"^/private/(tmp|var/run)/com\.apple\.launchd\.[^/]+/"))"#, in: text)
  #expect(sockets == denied + 2)
}

/// A home that stands in a folder of temporary files is written no more for that, as the last rule that fits holds.
@Test func aHomeAmongTheTemporaryFilesIsNotWritten() throws {
  let home = "/private/var/folders/aa/bb/T/one-gate-1/home"
  let text = try walls(home: home).profileText()
  let allowed = try place(
    of: #"(allow file-write* (subpath "/private/tmp") (subpath "/private/var/tmp") "#
      + #"(subpath "/private/var/folders") (subpath "/dev"))"#, in: text)
  let denied = try place(
    of: "(deny file-read* file-write* (subpath \"\(home)\") (subpath \"/Volumes\"))", in: text)
  #expect(denied > allowed)
}

/// The other reviews that run are hidden after the tools, as a folder of those may hold them, and before the review's own
/// folders are opened in the same place.
@Test func aSeatbeltHidesTheOtherReviewsThatRun() throws {
  let text = try walls(shown: ["/Users/kite/.cache"]).profileText()
  let hidden = try place(
    of: "(deny file-read* file-write* network-outbound (subpath \"\(running)\"))", in: text)
  let tools = try place(
    of: #"(allow file-read* (subpath "/Users/kite/.cache") (literal "/Users/kite/bin/fake"))"#,
    in: text)
  let own = try place(
    of: "(allow file-read-metadata file-read-data (literal \"\(folder)\"))", in: text)
  #expect(tools < hidden)
  #expect(hidden < own)
}

/// What is shown is read and not written, and what the review writes in is, with the folders the gates share, kept in its place.
@Test func aSeatbeltGivesEachFolderItsRight() throws {
  let text = try walls().profileText()
  let hidden = try place(
    of: "(deny file-read* file-write* network-outbound (subpath \"\(running)\"))", in: text)
  let tools = #"(subpath "/opt/tools") (literal "/Users/kite/bin/fake")"#
  #expect(
    try place(of: "(deny file-write* \(tools))", in: text)
      == place(of: "(allow file-read* \(tools))", in: text) + 1)
  let readable = "(subpath \"\(folder)/seatbelt\") (subpath \"\(folder)/tree\")"
  let read = try place(of: "(allow file-read* \(readable))", in: text)
  #expect(read > hidden)
  #expect(try place(of: "(deny file-write* \(readable))", in: text) == read + 1)
  let own = "\"\(folder)/home\") (subpath \"\(folder)/found\")"
  let written = try place(
    of: "(allow file-read* file-write* (subpath \(own) (subpath \"/Users/kite/shared\"))", in: text)
  #expect(written > read + 1)
  #expect(try place(of: "(allow network-outbound (subpath \(own))", in: text) > hidden)
  let kept = try place(
    of: "(deny file-write-unlink (literal \"\(folder)/home\") (literal \"\(folder)/found\") "
      + "(literal \"/Users/kite/shared\"))", in: text)
  #expect(kept > written)
}

/// A folder between the review's own and one that it is given is listed as the review's own is, as what asks for its own path
/// lists each folder above it, and is written no more for that; the other reviews stay hidden. Each stands there once.
@Test func aSeatbeltListsTheFoldersAboveWhatAReviewIsGiven() throws {
  let (copy, deep) = ("\(folder)/repository/kite", "\(folder)/a/b/c")
  let text = try walls(
    readable: ["\(folder)/seatbelt", deep, "\(folder)/a/b/d"],
    writable: ["\(folder)/home", copy]
  ).profileText()
  let hidden = try place(
    of: "(deny file-read* file-write* network-outbound (subpath \"\(running)\"))", in: text)
  let listed = try place(
    of:
      "(allow file-read-metadata file-read-data (literal \"\(folder)\") (literal \"\(folder)/a\") "
      + "(literal \"\(folder)/a/b\") (literal \"\(folder)/repository\"))", in: text)
  #expect(listed > hidden)
  let naming = text.split(separator: "\n").filter { $0.contains("\"\(folder)/repository\"") }
  #expect(naming.count == 1, "\(text)")
  #expect(!text.contains("\(running)/b"), "\(text)")
}

/// A look at whether a sandbox starts shows nothing and names no reviewer, and no rule stands there without a path, which would
/// hold for every one.
@Test func aSeatbeltWithNothingToShowHasNoRuleWithoutAPath() throws {
  let text = try walls(shown: [], program: nil, readable: [], writable: [], shared: [])
    .profileText()
  let rules = text.split(separator: "\n")
  #expect(rules.filter { $0.hasPrefix("(allow file") }.allSatisfy { $0.contains("\"") }, "\(text)")
  #expect(rules.filter { $0.hasPrefix("(deny file") }.count == 3, "\(text)")
  #expect(!text.contains(" )"), "\(text)")
}

/// The folders the gates share are opened and kept in their places for a review that writes in no folder of its own too, and no
/// socket is opened then, by a rule that would name none.
@Test func aSeatbeltThatWritesNowhereOfItsOwnStillSharesTheGatesFolders() throws {
  let text = try walls(writable: [], shared: ["/Users/kite/shared"]).profileText()
  let opened = try place(
    of: #"(allow file-read* file-write* (subpath "/Users/kite/shared"))"#, in: text)
  let kept = try place(
    of: #"(deny file-write-unlink (literal "/Users/kite/shared"))"#, in: text)
  #expect(opened < kept)
  #expect(!text.contains("(allow network-outbound"), "\(text)")
}

/// A reviewer ends its own programs alone, but for the two signals xcodebuild sends outside, and starts no job of launchd's; ps, which
/// runs as root, starts outside the walls, as no such program does in them.
@Test func aSeatbeltHoldsSignalsAndLaunchctl() throws {
  let rules = try walls().profileText().split(separator: "\n").map(String.init)
  #expect(
    rules.suffix(5) == [
      "(deny signal)", "(allow signal (target same-sandbox))",
      "(allow signal (signal-number SIGKILL) (signal-number SIGCONT))",
      "(deny process-exec* (literal \"/bin/launchctl\"))",
      "(allow process-exec (literal \"/bin/ps\") (with no-sandbox))",
    ])
}

/// A path whose text could end the quotes of a rule, or that climbs, is refused wherever it stands.
@Test(arguments: [
  "/a b", "/a\"b", "/a\\b", "/a:b", "/a\nb", "/a/../b", "a/b", "", "/a\u{7}", "/é",
  "/a\")(allow default)",
])
func aPathASeatbeltCannotHoldInQuotesIsRefused(path: String) {
  let each = [
    walls(shown: [path]), walls(program: path), walls(readable: [path]), walls(writable: [path]),
    walls(shared: [path]),
    ReviewSeatbelt(
      home: path, running: running, folder: folder, shown: [], program: nil, readable: [],
      writable: [], shared: []),
  ]
  for one in each {
    let refused = #expect(throws: Refused.self) { _ = try one.profileText() }
    #expect(
      refused?.description.hasPrefix("\(path) cannot be given to a review's sandbox, whose rules")
        == true)
  }
}

/// A folder that holds the home opens all of it, so the machine's file may show none, however it writes the path.
@Test(arguments: [
  "/", "/Users", "/Users/kite", "/Users/", "/Users/kite/", "/Users/.", "//Users", "///",
])
func aShownFolderThatHoldsTheHomeIsRefused(path: String) {
  let refused = #expect(throws: Refused.self) { _ = try walls(shown: [path]).profileText() }
  #expect(
    refused?.description.contains("names \(path), which holds the home folder /Users/kite") == true)
}

/// The kernel holds a rule against the path with no link in it, so a rule of a link's own would hold nothing; what is not made
/// yet is named in the folder that is.
@Test func aPathIsNamedAsTheKernelHasIt() throws {
  try inFolder { made in
    let real = try pathWithNoLink(made)
    try write(["there/a": "a\n"], in: real)
    try FileManager.default.createSymbolicLink(
      atPath: "\(real)/link", withDestinationPath: "\(real)/there")
    #expect(try pathWithNoLink("\(real)/link/a") == "\(real)/there/a")
    #expect(try pathWithNoLink("\(real)/link/b/c") == "\(real)/there/b/c")
  }
  #if os(macOS)
    #expect(try pathWithNoLink("/tmp") == "/private/tmp")
    #expect(try pathWithNoLink("/var/folders") == "/private/var/folders")
  #endif
}

/// A wrapper that a test gave a stand-in of its program, run with `words`: the words the stand-in was given, a line each.
private func given(_ words: [String], by tool: (String) -> String) throws -> [String] {
  try inFolder { made in
    // what a shell reads in a path is the path's own
    let program = "\(made)/the $(real) 'one'"
    try write(
      ["the $(real) 'one'": "#!/bin/sh\nprintf '%s\\n' \"$@\"\n", "tool": tool(program)], in: made)
    for name in [program, "\(made)/tool"] { try makeExecutable(name) }
    return try answer(
      ["\(made)/tool"] + words,
      environment: .only(["HOME": "/a home", "PATH": "/usr/bin:/bin"])
    ).split(separator: "\n").map(String.init)
  }
}

/// SwiftPM's own sandbox is left out of what makes one, and every other word is passed as it is.
@Test(
  arguments: [
    (["build", "-c", "a b"], ["build", "--disable-sandbox", "-c", "a b"]),
    (["test"], ["test", "--disable-sandbox"]),
    (["run", "kite", "--", "test"], ["run", "--disable-sandbox", "kite", "--", "test"]),
    (["package", "resolve"], ["package", "--disable-sandbox", "resolve"]),
    (["--version"], ["--version"]), (["format", "test"], ["format", "test"]),
  ] as [([String], [String])])
func theSwiftOfAReviewMakesNoSandbox(words: [String], given its: [String]) throws {
  #expect(try given(words, by: ReviewSeatbelt.swiftTool) == its)
}

private let derived =
  "-IDECustomDerivedDataLocation=/a home/Library/Developer/Xcode/DerivedData"
private let manifest = "-IDEPackageSupportDisableManifestSandbox=1"
private let plugins = "-IDEPackageSupportDisablePluginExecutionSandbox=1"

/// Xcode's own sandboxes are left out, the settings of a build are given to a build alone, and DerivedData is the review's.
@Test(
  arguments: [
    (["-version"], [manifest, derived]), (["-showsdks"], [manifest, derived]),
    (["-scheme", "a b", "-showBuildSettings"], ["-scmProvider", "system", manifest, derived]),
    (["-list"], ["-scmProvider", "system", manifest, derived]),
    (["-showdestinations"], ["-scmProvider", "system", manifest, derived]),
    (
      ["test-without-building", "-xctestrun", "a"],
      ["-scmProvider", "system", manifest, plugins, derived]
    ),
    (
      ["build-for-testing", "-scheme", "a b"],
      [
        "-scmProvider", "system", manifest, plugins, derived,
        "OTHER_SWIFT_FLAGS=$(inherited) -disable-sandbox", "ENABLE_USER_SCRIPT_SANDBOXING=NO",
      ]
    ),
  ] as [([String], [String])])
func theXcodebuildOfAReviewMakesNoSandbox(words: [String], adds: [String]) throws {
  #expect(try given(words, by: ReviewSeatbelt.xcodebuildTool) == words + adds)
}

/// The reviewer is given each word as it is, a prompt of many among them.
@Test func theReviewersToolPassesEachWord() throws {
  let words = ["-p", "a $prompt  with `marks` and 'quotes'"]
  #expect(try given(words, by: ReviewSeatbelt.reviewersTool) == words)
}

/// A reviewer has the variables of its walls, those that say who the user is, and its own values; no key and no socket of the gate's.
@Test func aSeatbeltsVariablesAreTheWallsAndTheReviewersAlone() throws {
  let gates = [
    "HOME": "/Users/kite", "PATH": "/usr/bin", "USER": "kite", "LOGNAME": "kite", "LANG": "zh_TW",
    "SSH_AUTH_SOCK": "/a/agent", "A_KEY_OF_THE_GATE": "a secret", "TMPDIR": "/var/folders/a",
    "DYLD_INSERT_LIBRARIES": "/a/b",
  ]
  let given = try ReviewSeatbelt.environment(
    home: "/r/home", temporary: "/r/tmp", tools: "/r/tools", values: ["A_KEY": "its secret"],
    ofTheGate: gates)
  #expect(
    given == [
      "HOME": "/r/home", "CFFIXED_USER_HOME": "/r/home", "TMPDIR": "/r/tmp",
      "PATH": "/r/tools:/usr/bin", "LANG": "C.UTF-8", "USER": "kite", "LOGNAME": "kite",
      "A_KEY": "its secret",
    ])
  #expect(
    ReviewSeatbelt.words("/usr/bin/sandbox-exec", profile: "/r/profile.sb", ["fake", "a $prompt"])
      == ["/usr/bin/sandbox-exec", "-f", "/r/profile.sb", "--", "fake", "a $prompt"])
}

/// One that the walls set cannot be the reviewer's too: one of the two would be lost with no word of it.
@Test(arguments: ["HOME", "CFFIXED_USER_HOME", "TMPDIR", "PATH", "LANG"])
func aVariableOfTheWallsIsNoReviewers(name: String) {
  let refused = #expect(throws: Refused.self) {
    _ = try ReviewSeatbelt.environment(
      home: "/r/home", temporary: "/r/tmp", values: [name: "a secret"], ofTheGate: [:])
  }
  #expect(refused?.description.contains("names \(name), which each review's sandbox sets") == true)
  #expect(refused?.description.contains("a secret") == false)
}

/// The machine's file is refused by the list of both systems, so that has each one that the walls set.
@Test func eachVariableOfTheWallsIsAmongThoseNoReviewerMayHave() throws {
  let set = try ReviewSeatbelt.environment(
    home: "/r/home", temporary: "/r/tmp", tools: "/r/tools", ofTheGate: [:])
  #expect(Set(set.keys) == Set(ReviewSandbox.itsOwnVariables))
}

private let left = MayStillRun(program: 7, groups: [.init(number: 7)])

/// Where a reviewer's program left what may still write, its streams and its points are read by nobody, whether its end is told or
/// thrown; its end is known all the same.
@Test(
  arguments: [
    (.stoppedByThisProcess(Stop(after: .seconds(60), isKilled: true, mayStillRun: left)), true),
    (.exited(0), false), (.signaled(9), false),
  ] as [(End, Bool)])
func whatMayStillBeWrittenIsNotRead(end: End, isAtTheBound: Bool) throws {
  var told: End?
  let unread = #expect(throws: EndedUnread.self) {
    try leavingUnreadWhatMayStillBeWritten(telling: &told) { ended in
      guard isAtTheBound else { throw Refused("it may run on", end: end, mayStillRun: left) }
      try ended(end)
      Issue.record("what it wrote is read")
    }
  }
  #expect(told == end)
  #expect(unread?.isAtTheBound == isAtTheBound)
  #expect(
    unread?.description.contains("may still write, so nothing it wrote is read: \(left)") == true)
}

/// It is read no more where the folder of the two streams could not be removed after that, which is thrown in place of what was
/// refused, with no end.
@Test func whatMayStillBeWrittenIsNotReadWhereItsFolderStaysToo() throws {
  let end = End.stoppedByThisProcess(
    Stop(after: .seconds(60), isKilled: true, mayStillRun: left))
  var told: End?
  let unread = #expect(throws: EndedUnread.self) {
    try leavingUnreadWhatMayStillBeWritten(telling: &told) { ended in
      do { try ended(end) } catch { throw Refused("\(error); and /a cannot be removed") }
    }
  }
  #expect(unread?.isAtTheBound == true)
  #expect(unread?.description.hasSuffix("; and /a cannot be removed") == true)
  #expect(told == end)
}

/// Every other end and refusal is as it was.
@Test func whatNothingWritesAnyMoreIsRead() throws {
  let atTheBound = End.stoppedByThisProcess(Stop(after: .seconds(60), isKilled: true))
  for end in [.exited(0), atTheBound] {
    var told: End?
    let read = try leavingUnreadWhatMayStillBeWritten(telling: &told) { ended in
      try ended(end)
      return "its answer"
    }
    #expect(read == "its answer")
    #expect(told == end)
  }
  var told: End?
  let refused = #expect(throws: Refused.self) {
    try leavingUnreadWhatMayStillBeWritten(telling: &told) { _ in throw Refused("no start") }
  }
  #expect(refused?.description == "no start")
  #expect(told == nil)
}

/// A reviewer that came to its bound gives its points all the same where its streams cannot be read, but not where those may still
/// be written.
@Test func aReviewersPointsAreNotReadAtItsBoundWhileItMayWrite() throws {
  let reviewer = Reviewer(
    name: "fake", model: "a-model", program: "/x", words: ["{prompt}"], copied: [], marks: [],
    environment: [:], planPrompt: "/p", rangePrompt: "/r", quotaSpent: "QUOTA SPENT",
    tell: ["true", "{repository}", "{message}"], atOnce: 1)
  let agent = try #require(reviewer.agent)
  let atTheBound = End.stoppedByThisProcess(Stop(after: .seconds(60), isKilled: true))
  func answer(
    _ error: any Error, refusingAtAnEnd refuse: (End) throws -> Void = { _ in }
  ) throws -> ReviewersAnswer {
    try reviewersAnswer(
      .failure(error), end: atTheBound, by: "fake", as: agent, givenValues: [:], pointsAre: .files,
      refusingAtAnEnd: refuse, say: { _ in })
  }
  #expect(try answer(Refused("no stream")).isAtTheBound)
  #expect(throws: EndedUnread.self) {
    try answer(EndedUnread(isAtTheBound: true, description: "it may still write"))
  }
  // what the wait threw in its place, as of a folder that stays, hides it no more
  #expect(throws: EndedUnread.self) {
    try answer(Refused("/a cannot be removed")) { end in
      throw EndedUnread(isAtTheBound: end.isAtABound, description: "it may still write")
    }
  }
}

/// The folders by which gates wait for each other are opened by their whole paths, and what a simulator's name begins with is none.
@Test func theFoldersGatesShareAreThoseThatOneGateSharesByAPath() {
  #expect(foldersGatesShare.contains(locksFolderInHome))
  #expect(foldersGatesShare.contains(simulatorsFolderInHome))
  #expect(foldersGatesShare.allSatisfy { $0.hasPrefix(".cache/") }, "\(foldersGatesShare)")
}

/// What the look for programs answers, or refuses, of a machine whose PATH has `sandboxExec` as its sandbox-exec, where it is
/// given one, and which has besides the programs `readable`, and `unreadable`, which may be run and not read.
private func notInASeatbelt(_ programs: [String], sandboxExec: String?) throws -> [String] {
  try inFolder { made in
    let bin = "\(made)/bin"
    try write(["readable": "#!/bin/sh\n", "unreadable": "#!/bin/sh\n"], in: bin)
    if let sandboxExec { try write(["sandbox-exec": sandboxExec], in: bin) }
    for name in ["readable", "unreadable"] + (sandboxExec == nil ? [] : ["sandbox-exec"]) {
      try makeExecutable("\(bin)/\(name)")
    }
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o111], ofItemAtPath: "\(bin)/unreadable")
    return try programsNotInASeatbelt(
      programs, shown: [], home: made,
      // the system's own folders hold macOS's sandbox-exec
      environment: ["PATH": sandboxExec == nil ? bin : "\(bin):/usr/bin:/bin"])
  }
}

/// A stand-in of sandbox-exec that holds what it starts from nothing: `-f <profile> --` stand before its program.
private let holdsNothing = "#!/bin/sh\nshift 3\nexec \"$@\"\n"

/// A program that no folder of the PATH holds is told, and one that is there is not.
@Test func aProgramThatASeatbeltLacksIsNamed() throws {
  #expect(
    try notInASeatbelt(["readable", "no-such-program", "sh"], sandboxExec: holdsNothing)
      == ["no-such-program"])
  #expect(try notInASeatbelt([], sandboxExec: holdsNothing) == [])
}

/// The walls leave a file they hide its name and its rights, so a program is looked for by whether it can be read: the
/// interpreter of a script has to be.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user")
)
func aProgramThatCannotBeReadInASeatbeltIsNamed() throws {
  #expect(
    try notInASeatbelt(["readable", "unreadable"], sandboxExec: holdsNothing) == ["unreadable"])
}

/// Without a sandbox-exec no review starts, and none is begun with no walls about it.
@Test func aMachineWithNoSandboxExecIsRefused() {
  let refused = #expect(throws: Refused.self) { try notInASeatbelt(["sh"], sandboxExec: nil) }
  let said = refused?.description ?? ""
  #expect(said.hasPrefix("no sandbox starts on this machine: "), "\(said)")
  #expect(said.contains("sandbox-exec"), "\(said)")
  #expect(said.contains("with the folder of sandbox-exec, /usr/bin, on the PATH"), "\(said)")
}

/// One that starts nothing, as inside another sandbox, is told from programs that are missing, with what it said.
@Test func aSandboxExecThatStartsNothingIsRefused() {
  let refused = #expect(throws: Refused.self) {
    try notInASeatbelt(["sh"], sandboxExec: "#!/bin/sh\necho 'not permitted' >&2\nexit 71\n")
  }
  let said = refused?.description ?? ""
  #expect(said.hasPrefix("no sandbox starts on this machine, "), "\(said)")
  #expect(said.contains("exit status 71: not permitted"), "\(said)")
  #expect(said.contains("which starts inside no other sandbox: run the command outside"), "\(said)")
}
