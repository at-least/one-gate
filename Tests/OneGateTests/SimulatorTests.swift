import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// As `xcrun simctl list runtimes -j` prints them: the newest runs the iPhone Duo alone, and one is gone.
private let runtimes = Data(
  """
  {"runtimes": [
    \(runtime("27.0", ["iPhone 17 Pro", "iPad Air"])), \(runtime("27.10", ["iPhone Duo"])),
    \(runtime("27.2", ["iPhone 17 Pro"])), \(runtime("18.4", ["iPhone 17 Pro"])),
    \(runtime("28.0", ["iPhone 17 Pro"], available: false)),
    \(runtime("26.0", ["iPhone 17 Pro"], platform: "watchOS"))
  ]}
  """.utf8)

private func runtime(
  _ version: String, _ devices: [String], platform: String = "iOS", available: Bool = true
) -> String {
  let types = devices.map { "{\"name\": \"\($0)\", \"identifier\": \"type \($0)\"}" }
  return """
    {"identifier": "runtime \(version)", "version": "\(version)", "platform": "\(platform)",
      "isAvailable": \(available), "supportedDeviceTypes": [\(types.joined(separator: ", "))]}
    """
}

@Test(
  arguments: [
    ("iPhone 17 Pro", .newest, "27.2"), ("iPhone Duo", .newest, "27.10"),
    ("iPhone 17 Pro", .version("18"), "18.4"), ("iPhone 17 Pro", .version("27"), "27.2"),
    ("iPhone 17 Pro", .version("27.0"), "27.0"),
  ] as [(String, SimulatorIOS, String)])
func aSimulatorRunsTheNewestIOSAskedForThatRunsItsDevice(
  device: String, iOS: SimulatorIOS, version: String
) throws {
  let chosen = try simulatorChosen(device, iOS: iOS, runtimes: runtimes)
  #expect(chosen == ("type \(device)", "runtime \(version)", version))
}

@Test(
  arguments: [
    (
      "iPhone 17 Pro", .version("1"),
      "no iOS 1 simulator is on this Mac (this Mac has iOS 27.0, 27.10, 27.2, 18.4): install it, xcodebuild "
        + "-downloadPlatform iOS -buildVersion 1, or ask for one it has"
    ),
    (
      "iPhone 9", .version("27.0"),
      "no simulator iPhone 9 runs on iOS 27.0 (this Mac has iOS 27.0, 27.10, 27.2, 18.4): name one of iPad Air, iPhone 17 Pro"
    ),
    (
      "iPhone Duo", .version("18"),
      "no simulator iPhone Duo runs on iOS 18.4 (this Mac has iOS 27.0, 27.10, 27.2, 18.4): ask for iOS 27.10, or name one of iPhone 17 Pro"
    ),
  ] as [(String, SimulatorIOS, String)])
func aSimulatorThisMacCannotMakeIsRefusedWithWhatItCan(
  device: String, iOS: SimulatorIOS, says: String
) {
  #expect {
    try simulatorChosen(device, iOS: iOS, runtimes: runtimes)
  } throws: {
    "\($0)" == says
  }
}

// apart from what makes them a simulator of one's own, as this file is held to the rule too
private let tool = "simctl"
private let on = "iOS Simulator"
private let escaped = "iOS\\ Simulator"

@Test(arguments: [
  ("xcrun \(tool) create a b c", ["1: create"]), ("xcrun -v \(tool) boot $1", ["1: boot"]),
  ("xcrun \(tool) --set \"$dir\" erase $1", ["1: erase"]),
  ("x; xcrun \(tool) clone $1", ["1: clone"]),
  ("run(\n  [\"\(tool)\",\n    \"boot\", id])", ["2: boot"]),
  ("\(tool)(\"delete\", id)", ["1: delete"]),
  ("\(tool)([\"delete\", id])", ["1: delete"]),
  ("run(\"xcrun\", ['\(tool)', 'shutdown', udid])", ["1: shutdown"]),
  ("for v in a b; do xcrun \(tool) $v; done", ["1: $v"]), ("xcrun \(tool) \"${v[@]}\"", ["1: ${v"]),
  ("xcrun \(tool) bootstatus $1 \("-b")", ["1: bootstatus -b"]),
  ("xcrun \(tool) bootstatus $1; xcrun \(tool) list devices booted", []),
  ("xcrun \(tool) reboot $1; xcrun \(tool) install $1 a.app", []),
  ("-destination 'platform=\(on),name=iPhone 17'", ["1: -destination … name="]),
  ("-destination platform=\(escaped),name=a", ["1: -destination … name="]),
  ("-destination 'name=iPhone 17,platform=\(on)'", ["1: -destination … name="]),
  ("-destination 'generic/platform=\(on)'", []), ("-destination 'platform=\(on),id=$1'", []),
  ("-destination 'platform=macOS,name=My Mac'", []),
  ("  # xcrun \(tool) create makes one", []), ("echo '\(tool) delete failed'", []),
  ("let tool = \"\(tool)\"\nboot(server)", []),
])
func aSimulatorAProjectMakesItselfIsFound(text: String, found: [String]) {
  let says = simulatorsOfItsOwn(in: text).map {
    $0.split(separator: ": ").prefix(2).joined(separator: ": ").replacingOccurrences(
      of: "\(tool) ", with: "")
  }
  #expect(says == found)
}

@Test(
  arguments: [
    (["xcrun", tool, "create", "a"], "delete it, as OneGate makes the simulator"),
    (
      ["sh", "-c", "exec \"$@\"", "sh", "xcrun", tool, "erase", "a"],
      "delete it, as OneGate's simulator is new"
    ),
    (["sh", "-c", "xcrun \(tool) boot $1", "sh", "a"], "delete it, as OneGate's simulator is on"),
    (
      ["bash", "-lc", "xcrun \(tool) --set /p shutdown a"],
      "delete it, as OneGate deletes the simulator"
    ),
    (["sh", "-c", "xcrun \(tool) bootstatus a -b"], "write it without -b"),
    (["sh", "-c", "xcrun \(tool) list; echo boot"], nil),
    (["xcrun", tool, "bootstatus", "a", "-b"], "write it without -b"),
    (["xcrun", tool, "bootstatus", "a"], nil), (["xcrun", tool, "launch", "a", "boot"], nil),
    (
      ["xcodebuild", "test", "-destination", "platform=\(on),name=a"],
      "write id=<the simulator's id> in place of"
    ),
    (["xcodebuild", "test", "-destination", "platform=\(on),id=a"], nil),
    (["xcodebuild", "build", "-destination", "generic/platform=\(on)"], nil),
    (["xcodebuild", "test", "-sdk", "iphonesimulator"], "add -destination id="),
    (["xcodebuild", "build", "-sdk", "iphonesimulator"], nil),
  ] as [([String], String?)])
func aProgramThatWouldMakeOrPickASimulatorIsRefusedAsItStarts(words: [String], says: String?) {
  let why = startRefusal(words, environment: [:])
  #expect((why == nil) == (says == nil))
  if let says { #expect(why?.contains(": \(says)") == true) }
}

/// A file's line is refused for each verb a program's words are refused for, read from the one list.
@Test(arguments: verbsOfItsOwn.keys.sorted())
func eachVerbOfOneGatesOwnIsFoundInAFile(verb: String) throws {
  let fix = try #require(verbsOfItsOwn[verb])
  #expect(simulatorsOfItsOwn(in: "xcrun \(tool) \(verb) a") == ["1: \(tool) \(verb): \(fix)"])
}

@Test func whatKeepsTheMachinesSimulatorsIsNamedAndAloneMayEndOne() throws {
  let words = "xcrun \(tool) delete unavailable\n"
  try inRepository(["bin/clean": words, "bin/idle": "ls\n"]) { folder in
    func refusal(_ keepers: [String]) -> String? {
      do {
        try refuseSimulatorsOfItsOwn(repository: folder, frozen: [], keepers: keepers)
      } catch { return "\(error)" }
      return nil
    }
    #expect(refusal([])?.contains("bin/clean:1") == true)
    #expect(refusal(["bin/clean"]) == nil)
    // a name that hides nothing now would hide what is written there later
    #expect(
      refusal(["bin/clean", "bin/idle", "gone"])?.contains("names bin/idle, gone, which") == true)
    try write(["test.sh": words], in: folder)
    #expect(refusal(["bin/clean"])?.contains("test.sh:1") == true)
  }
}

@Test func aSimulatorAProjectMakesItselfIsRefusedButInADocument() throws {
  let words = "xcrun \(tool) create a b c\n"
  try inRepository(["README.md": words, "notes.txt": words]) {
    try refuseSimulatorsOfItsOwn(repository: $0, frozen: [])
  }
  // an agent follows AGENTS.md, a runner a hidden folder, and no byte of another encoding hides a script
  for file in ["ios/Makefile", "AGENTS.md", ".github/workflows/a.yml"] {
    _ = try inRepository([file: "test:\n\t\(words)"]) { folder in
      #expect {
        try refuseWhatIsNotTheStandard(repository: folder)
      } throws: {
        "\($0)".contains(
          "\(file):2: \(tool) create: delete it, as OneGate makes the simulator\neach place")
      }
    }
  }
  _ = try inRepository(["a": "a"]) { folder in
    try Data([0x23, 0xE9, 0x0A] + Array(words.utf8)).write(
      to: URL(fileURLWithPath: "\(folder)/a.command"))
    #expect(throws: Refused.self) { try refuseSimulatorsOfItsOwn(repository: folder, frozen: []) }
  }
}

@Test(
  arguments: [
    (["iPhone 17 Pro", "newest"], "no -- among its words: want one-gate simulator <device>"),
    (["iPhone 17 Pro", "newest", "--"], "no program after --: want"),
    (
      ["iPhone", "17", "Pro", "newest", "--", "make", "{udid}"],
      "-- after 4 words (iPhone, 17, Pro, newest), not after two: quote a device's name"
    ),
    (
      ["iPhone 17 Pro", "latest", "--", "echo", "{udid}"],
      "one-gate simulator takes newest or a version"
    ),
    (["iPhone 17 Pro", "newest", "--", "make", "test"], "no word of make test holds {udid}"),
    (["iPhone 17 Pro", "newest", "--", "./gone.sh", "{udid}"], ""),
    (["iPhone 17 Pro", "newest", "--", "sh", "-c", "xcodebuild test {udid}"], "sh -c xcodebuild"),
  ] as [([String], String)])
func gateSimulatorRefusesWordsItCannotTakeBeforeItMakesOne(words: [String], says: String) {
  #expect {
    try simulatorAsked(by: words, usage: usage(of: "simulator"))
  } throws: {
    "\($0)".hasPrefix(says)
  }
}

/// Of one that ended with no answer the simulator may come yet.
@Test(
  arguments: [
    (.exited(0), true), (.exited(22), true), (.signaled(SIGKILL), false),
    (.pastItsBound(of: 180), false), (nil, false),
  ] as [(End?, Bool)])
func aSimctlThatWasEndedGaveNoAnswer(end: End?, isAnswer: Bool) {
  #expect(isAnAnswer(end) == isAnswer)
}

@Test func aSimulatorsCPUSecondsAreThoseOfAllItStarted() {
  let listed = """
        1     0   9:00.00 /sbin/launchd
       70     1   1:02.50 launchd_sim /Devices/AB-1/data/var/run/launchd_bootstrap.plist
       71    70   0:01.25 SpringBoard
      712    71   0:00.25 a widget
       80     1   5:00.00 launchd_sim /Devices/AB-2/data/var/run/launchd_bootstrap.plist
    """
  #expect(cpuSecondsUsed(by: "AB-1", listed: listed) == 64)
  #expect(cpuSecondsUsed(by: "AB-3", listed: listed) == nil)
}

/// Each gate's lock is in the same folder, by the gate's name.
@Test func theFileSimulatorsTakeTurnsByIsNoGatesLock() {
  let turn = SimulatorPlaces.ofThisMachine.turn as NSString
  #expect(turn.deletingLastPathComponent == "\(NSHomeDirectory())/\(locksFolderInHome)")
  for end in [".lock", ".waiting"] where turn.lastPathComponent.hasSuffix(end) {
    #expect(nameRefusal(String(turn.lastPathComponent.dropLast(end.count)), of: "gate lock") != nil)
  }
  #expect(turn.pathExtension == "lock")
}

/// The time a program may print nothing counts from its last line, and that of a wait for another's tests for neither of
/// its bounds.
@Test func theSilenceOfAProgramCountsFromItsLastLineAndNoWaitForAnothersTests() {
  let start = ContinuousClock.now
  var silenceSoFar = SilenceOfAProgram(at: start)
  func look(_ seconds: Int, printed: Bool = false, waits: Bool = false) -> Duration? {
    silenceSoFar.look(at: start + .seconds(seconds), printed: printed) { waits }
  }
  #expect(look(100, printed: true) == nil)
  #expect(look(699) == nil)
  #expect((silenceSoFar.ran, silenceSoFar.silent) == (.seconds(699), .seconds(599)))
  #expect(look(999, waits: true) == .seconds(300))
  #expect((silenceSoFar.ran, silenceSoFar.silent) == (.seconds(699), .zero))
  #expect(look(1600) == nil)
  #expect(silenceSoFar.silent == .seconds(601))
  #expect(silenceSoFar.silent > .seconds(secondsOfSilenceOnASimulator))
}
