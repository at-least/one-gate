import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// macOS dates an old report anew where it has no room for the one of a crash that comes later, so a file's date does not
/// tell a new one, and it writes a report some time after the crash, so the time of that does not either.
@Test func theReportsOfARunAreThoseThatWereNotThereAsItBegan() throws {
  try inFolder { folder in
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func date(_ name: String, _ seconds: Double) throws {
      try FileManager.default.setAttributes(
        [.modificationDate: start.addingTimeInterval(seconds)], ofItemAtPath: "\(folder)/\(name)")
    }
    // fewer than macOS keeps, as it counts those deleted too
    let kept = (100_001...100_002).map { "a-2026-12-24-\($0).ips" }
    let renewed = "a-2026-12-24-100000.ips"
    for name in kept + [renewed, "a-2026-12-24.spin"] {
      try write([name: "{}"], in: folder)
      try date(name, -9)
    }
    let before = try CrashReportsHeld(in: folder)
    let (new, late) = ("a-2026-12-24-120000.ips", "a-2026-12-24-120000.0002.ips")
    try write([new: "{}", late: "{}", "new.spin": "{}"], in: folder)
    try date(late, -1)
    try date(renewed, 1)
    let now = try CrashReportsHeld(in: folder)
    #expect(now.written(since: before) == [late, new].map { "\(folder)/\($0)" })
    #expect(now.renewed(since: before) == ["\(folder)/\(renewed)"])
    let none = try CrashReportsHeld(in: "\(folder)/none")
    #expect(none.written(since: before) == [])
    #expect(now.written(since: none).count == 5)
    #expect(now.renewed(since: none) == [])
  }
}

/// A command that deletes reports would make no room, as macOS goes on counting those deleted until the Mac is started anew.
@Test func aFullFolderIsToldWithWhatMakesRoomAndWithNoCommandThatDoesNot() throws {
  try inFolder { folder in
    for time in 100_001...100_024 { try write(["a-2026-12-24-\(time).ips": "{}"], in: folder) }
    #expect(try CrashReportsHeld(in: folder).saidOfNoRoom(for: "a") == nil)
    try write(["a-2026-12-24-100025.ips": "{}"], in: folder)
    let said = try #require(try CrashReportsHeld(in: folder).saidOfNoRoom(for: "a"))
    #expect(
      said == """
        \(folder) holds 25 reports of crashes of a, and macOS keeps 25 of one name: it has room for more once some are \
        deleted and the Mac was started anew after that, as until then it goes on counting those deleted
        """)
    #expect(try CrashReportsHeld(in: folder).saidOfNoRoom(for: "b") == nil)
  }
}

private let id = "44bc71dd-0c9e-353e-a260-403979b6ccd2"

/// The head of a file for one processor with one load command of a UUID, `kind` being what its header says it is.
private func program(kind: UInt32, of processor: UInt32 = 0x0100_000c) -> [UInt8] {
  func bytes(_ number: UInt32) -> [UInt8] {
    (0..<4).map { UInt8(truncatingIfNeeded: number >> ($0 * 8)) }
  }
  let digits = Array(id.filter { $0 != "-" })
  let uuid = stride(from: 0, to: 32, by: 2).map {
    UInt8(String(digits[$0...$0 + 1]), radix: 16) ?? 0
  }
  return [0xfeed_facf, processor, 0, kind, 2, 32, 0, 0, 0x2a, 8].flatMap(bytes)
    + bytes(0x1b) + bytes(24) + uuid
}

/// What a process may load has a UUID, and an object file, whose UUID no report names, a script and a Java class are none.
@Test func theUUIDOfAProgramIsReadOfEachProcessorItIsFor() throws {
  func big(_ number: UInt32) -> [UInt8] {
    (0..<4).reversed().map { UInt8(truncatingIfNeeded: number >> ($0 * 8)) }
  }
  let one = program(kind: 6)
  let two =
    [0xcafe_babe, 2, 0, 0, 64, UInt32(one.count), 3, 0, 0, 64 + UInt32(one.count), 64, 3].flatMap(
      big)
  let forTwo = two + [UInt8](repeating: 0, count: 64 - two.count) + one + program(kind: 2)
  let archive = Array("!<arch>\n".utf8) + [UInt8](repeating: 0, count: one.count - 8)
  let whole = { (ids: [String]) in IdentifiersOfAProgram(ids: ids) }
  let lacksOne = { (ids: [String]) in IdentifiersOfAProgram(ids: ids, lacksOne: true) }
  for (bytes, wanted) in [
    (one, whole([id])), (program(kind: 2), whole([id])), (program(kind: 8), whole([id])),
    (forTwo, whole([id, id])), (Array(one.prefix(40)), lacksOne([])),
    (Array(one.prefix(20)), lacksOne([])),
    // the second cut before its UUID, in its header, and whole away; and the table that says where each is
    (Array(forTwo.dropLast(40)), lacksOne([id])), (Array(forTwo.dropLast(60)), lacksOne([id])),
    (Array(forTwo.prefix(64 + one.count)), lacksOne([id])),
    (Array(forTwo.prefix(30)), lacksOne([])),
    // libraries that the linker takes objects of, for two processors
    (Array(forTwo.prefix(64)) + archive + archive, nil),
    (program(kind: 1), nil), (big(0xcafe_babe) + big(61), nil),
    (Array("#!/bin/sh\n".utf8), nil), ([], nil),
  ] as [([UInt8], IdentifiersOfAProgram?)] {
    try inFolder { folder in
      try Data(bytes).write(to: URL(fileURLWithPath: "\(folder)/file"))
      #expect(try identifiers(ofTheProgram: "\(folder)/file") == wanted, "\(bytes.prefix(16))")
    }
  }
}

#if os(macOS)
  /// The program of the app that runs UI tests, and a library of tests or of Swift, of the Xcode of this machine: the folders its
  /// programs are looked for in are its own to name, and another version of it may move them.
  @Test(arguments: [
    "Platforms/MacOSX.platform/Developer/Library/Xcode/Agents/XCTRunner.app/Contents/MacOS/XCTRunner",
    "Platforms/iPhoneSimulator.platform/Developer/Library/PrivateFrameworks/XCTestCore.framework/XCTestCore",
    "Platforms/MacOSX.platform/Developer/Library/Frameworks/Testing.framework/Versions/A/Testing",
    "Platforms/MacOSX.platform/Developer/usr/lib/libXCTestSwiftSupport.dylib",
    "Toolchains/XcodeDefault.xctoolchain/usr/lib/swift-5.5/macosx/libswift_Concurrency.dylib",
  ])
  func whatXcodeCopiesIntoABuildIsFoundInTheXcodeInUse(file: String) throws {
    let build = BuildForTests(
      derivedData: "", environment: .ofThisProcess(), secondsForAnAnswer: secondsUntilATestGivesUp)
    let xcode = try answer(["xcode-select", "-p"]).trimmingCharacters(in: .newlines)
    let its = try #require(try identifiers(ofTheProgram: "\(xcode)/\(file)"))
    #expect(!its.ids.isEmpty)
    #expect(try build.identifiersOfXcodesOwn().isSuperset(of: its.ids))
  }

  @Test func theUUIDsReadAreThoseDwarfdumpNames() throws {
    for file in ["/bin/ls", "/usr/bin/true"] {
      let printed = try answer(["xcrun", "dwarfdump", "--uuid", file])
      let named = printed.split(separator: "\n").compactMap {
        $0.split(separator: " ").dropFirst().first?.lowercased()
      }
      #expect(try identifiers(ofTheProgram: file) == IdentifiersOfAProgram(ids: named))
    }
  }

  /// 40 where this process asks macOS for no report of a crash of its own, as it has no port that takes what is left of one,
  /// 41 where it asks for one, and 42 where that is not known: a number that a process may end with.
  private func whetherThisProcessAsksForAReport() -> Int32 {
    // EXC_MASK_CORPSE_NOTIFY of <mach/exception_types.h>, which Swift does not see
    let ofACorpse = exception_mask_t(1 << 13)
    let most = Int(EXC_TYPES_COUNT)
    var count = mach_msg_type_number_t(most)
    var masks = [exception_mask_t](repeating: 0, count: most)
    var ports = [mach_port_t](repeating: 0, count: most)
    var behaviors = [exception_behavior_t](repeating: 0, count: most)
    var flavors = [thread_state_flavor_t](repeating: 0, count: most)
    let answer = unsafe task_get_exception_ports(
      mach_task_self_, ofACorpse, &masks, &count, &ports, &behaviors, &flavors)
    guard answer == KERN_SUCCESS else { return 42 }
    return (0..<Int(count)).contains { masks[$0] & ofACorpse != 0 && ports[$0] != 0 } ? 41 : 40
  }

  /// macOS writes the report of a crash that asked for none to another folder than a run's are looked for in, so a test that
  /// means a crash refuses no run. No crash is made here, as each leaves a report on the Mac.
  @Test func anExitTestAsksForNoReportOfItsCrash() async {
    await #expect(processExitsWith: .exitCode(40)) { exit(whetherThisProcessAsksForAReport()) }
    #expect(whetherThisProcessAsksForAReport() == 41)
  }
#endif

/// One that macOS put away between the look at the folder and the look at it is none; one whose date is not told is not
/// taken for that, as the crash it tells of would be missed.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"))
func aCrashReportWhoseDateIsNotReadEndsTheLook() throws {
  try inFolder { folder in
    try write(["reports/a.ips": "{}"], in: folder)
    let reports = "\(folder)/reports"
    // the system tells the names in such a folder and nothing of what they name, so a file of it is what is not read
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: reports)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: reports)
    }
    let refused = #expect(throws: NotRead.self) { try CrashReportsHeld(in: reports) }
    #expect(refused?.path == "\(reports)/a.ips")
    #expect(refused?.why == "Permission denied")
  }
}
