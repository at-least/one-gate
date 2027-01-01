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
  shown: [String] = ["/opt/tools"], program: String? = "/Users/kite/bin/fake",
  readable: [String] = ["\(folder)/seatbelt", "\(folder)/tree"],
  writable: [String] = ["\(folder)/home", "\(folder)/found"],
  shared: [String] = ["/Users/kite/shared"]
) -> ReviewSeatbelt {
  ReviewSeatbelt(
    home: "/Users/kite", running: running, folder: folder, shown: shown, program: program,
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

/// The home and the other volumes are followed by name and not read, and neither docker's socket nor that of the user's
/// ssh-agent is reached.
@Test func aSeatbeltHidesTheHomeAndTheSocketsOfTheUsersDaemons() throws {
  let text = try walls().profileText()
  let hidden = #"(subpath "/Users/kite") (subpath "/Volumes")"#
  let denied = try place(of: "(deny file-read* \(hidden))", in: text)
  #expect(try place(of: "(allow file-read-metadata \(hidden))", in: text) == denied + 1)
  let sockets = try place(
    of: "(deny network-outbound \(hidden) (literal \"/private/var/run/docker.sock\") "
      + #"(regex #"^/private/(tmp|var/run)/com\.apple\.launchd\.[^/]+/"))"#, in: text)
  #expect(sockets == denied + 2)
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

/// A folder that holds the home opens all of it, so the machine's file may show none.
@Test(arguments: ["/", "/Users", "/Users/kite"])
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

/// The folders by which gates wait for each other are opened by their whole paths, and what a simulator's name begins with is none.
@Test func theFoldersGatesShareAreThoseThatOneGateSharesByAPath() {
  #expect(foldersGatesShare.contains(locksFolderInHome))
  #expect(foldersGatesShare.contains(simulatorsFolderInHome))
  #expect(foldersGatesShare.allSatisfy { $0.hasPrefix(".cache/") }, "\(foldersGatesShare)")
}
