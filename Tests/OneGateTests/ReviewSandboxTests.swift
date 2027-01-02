import Foundation
import ProcessRunner
import Testing

@testable import OneGate
@testable import OneGateSteps

private func sandbox(
  on path: String = "/a/copy", variables: [String] = ["A_KEY"],
  ofTheManager: [String] = ["LANG", "USER", "A_KEY", "ANOTHER_KEY"]
) -> ReviewSandbox {
  ReviewSandbox(
    unit: "one-gate-review-1-a", home: "/home/kite",
    mounts: [
      Mount(on: path, at: "/review/copy", readOnly: false),
      Mount(on: "/a/tool", at: "/a/tool", readOnly: true),
    ],
    workdir: "/review/copy", path: "/usr/bin", variables: variables,
    ofTheManager: ofTheManager, bound: 60)
}

/// The words of a sandbox can be read by every user of the machine, so a variable stands there by its name alone; what
/// the reviewer writes and what it is shown stand apart; and the program follows the walls about it.
@Test func aSandboxsWordsGiveAVariableByNameAndEachPathItsRight() throws {
  let words = try sandbox().words(["fake", "a $prompt"])
  let set = words.indices.filter { words[$0] == "--setenv" }.map { words[$0 + 1] }
  #expect(set == ["HOME=/home/kite", "PATH=/usr/bin", "LANG=C.UTF-8", "A_KEY"])
  #expect(words.contains("BindPaths=/a/copy:/review/copy"))
  #expect(words.contains("BindReadOnlyPaths=/a/tool:/a/tool"))
  #expect(words.contains("--expand-environment=no"))
  #expect(words.suffix(4) == ["catatonit", "--", "fake", "a $prompt"])
}

/// Every review's unit stands in the one slice that bounds what they take together, and keeps the bound of its own.
@Test func aSandboxStandsInTheSliceOfAllReviews() throws {
  let words = try sandbox().words(["fake"])
  let slice = try #require(words.firstIndex(of: "--slice"))
  #expect(words[slice + 1] == "one_gate_reviews.slice")
  #expect(words.contains("MemoryMax=16G"))
  #expect(words.contains("MemorySwapMax=0"))
}

/// The memory is taken as systemd writes a size, and what bounds nothing, or a share of a machine nobody named, is none.
@Test(
  arguments: [
    ("24G", 24 << 30), ("512M", 512 << 20), ("1T", 1 << 40), ("7K", 7 << 10), ("24", nil),
    ("24g", nil), ("24GB", nil), ("0G", nil), ("1.5G", nil), ("80%", nil), ("infinity", nil),
    ("", nil), ("9999999999T", nil),
  ] as [(String, Int64?)])
func theMemoryOfTheReviewsIsReadAsSystemdWritesIt(written: String, bytes: Int64?) {
  #expect(MemoryOfReviews(written)?.bytes == bytes)
}

/// A unit begins with every variable of the user's service manager, and a key among them would reach each reviewer and
/// be kept out of no answer: all are taken away but what the sandbox is given itself, as systemd takes those away last.
@Test func aSandboxIsGivenNoVariableOfTheServiceManager() throws {
  let words = try sandbox().words(["fake"])
  #expect(
    words.contains("UnsetEnvironment=ANOTHER_KEY DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR"),
    "\(words)")
}

/// What macOS's sandbox alone sets is no variable of Linux's: one that the service manager holds is taken away as any other,
/// though no reviewer may be given it on either system.
@Test func aSandboxIsGivenNoVariableThatMacOSsAloneSets() throws {
  let words = try sandbox(ofTheManager: ["TMPDIR", "CFFIXED_USER_HOME", "HOME", "PATH"])
    .words(["fake"])
  #expect(
    words.contains(
      "UnsetEnvironment=CFFIXED_USER_HOME DBUS_SESSION_BUS_ADDRESS TMPDIR XDG_RUNTIME_DIR"),
    "\(words)")
}

/// systemd parts the paths of a mount at a blank and a colon, and would mount another path in silence.
@Test(arguments: ["/a b", "/a:b", "a", "/a\\b", "/a%h"])
func aPathASandboxCannotNameIsRefused(path: String) {
  let refused = #expect(throws: Refused.self) { _ = try sandbox(on: path).words(["fake"]) }
  #expect(refused?.description.hasPrefix("\(path) cannot be given to a review's sandbox") == true)
}

/// A tool the machine's file shows and the machine has not is refused by its path on each system, before a sandbox is started.
@Test func aMachineThatCannotStartASandboxIsRefused() {
  let refused = #expect(throws: Refused.self) {
    _ = try programsNotInASandbox([], shown: ["/no/such/tool"])
  }
  #expect(refused?.description.hasPrefix("/no/such/tool is not on this machine") == true)
}

/// Linux mounts a review's folders in /review, and macOS leaves them where they are.
@Test func aReviewsFoldersAreFoundWhereItsSystemHasThem() {
  let linux = ReviewSandboxLayout(of: "kite", in: "/a/review", on: .linux)
  #expect(linux.repository == "/review/repository/kite")
  #expect(linux.found == "/review/found")
  #expect(linux.range == "/review/range")
  #expect(linux.part == "/review/part")
  #expect(linux.plan == "/review/kite")
  let macOS = ReviewSandboxLayout(of: "kite", in: "/a/review", on: .macOS)
  #expect(macOS.repository == "/a/review/repository/kite")
  #expect(macOS.found == "/a/review/found")
  #expect(macOS.range == "/a/review/range")
  #expect(macOS.part == "/a/review/part")
  #expect(macOS.plan == "/a/review/tree")
}

/// On macOS the walls and the reviewer's own `pwd` have a path with no link in it, so the review's folder is named so, before
/// what is in it is made too; Linux mounts the folder by the path that it is given.
@Test func aReviewsFolderIsNamedWithNoLinkOnMacOSAlone() throws {
  try inFolder { made in
    let real = try pathWithNoLink(made)
    try FileManager.default.createDirectory(
      atPath: "\(real)/there", withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(
      atPath: "\(real)/link", withDestinationPath: "\(real)/there")
    #expect(try folderInSandbox("\(real)/link/run", on: .macOS) == "\(real)/there/run")
    #expect(try folderInSandbox("\(real)/link/run", on: .linux) == "\(real)/link/run")
  }
}
