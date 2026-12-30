import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

private let epoch = SuspendingClock().systemEpoch

private func at(_ seconds: Double) -> SuspendingClock.Instant { epoch + .seconds(seconds) }

private let flies = "KiteTests.flies()/Kites.swift:3:4"
private let cases = "KiteTests.cases(n:)/Kites.swift:7:2"

/// Appends `bytes` to the file at `path`, as a program does that has it open.
private func append(_ bytes: Data, to path: String) throws {
  let file = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
  try file.seekToEnd()
  try file.write(contentsOf: bytes)
  try file.close()
}

/// An event as Swift Testing writes it by version 6.3, with the seconds of its instant by the suspending clock.
private func event(_ kind: String, of id: String? = nil, at instant: Double? = nil) -> Data {
  var text = #"{"kind":"event","payload":{"kind":"\#(kind)","messages":[]"#
  if let instant { text += #","instant":{"absolute":\#(instant),"since1970":0}"# }
  if let id { text += #","testID":"\#(id)""# }
  return Data((text + "}}").utf8)
}

/// A test is told over the bound from when it began, by the instant its record carries, and never once it ended.
@Test func aTestIsToldOverTheBoundFromWhenItBeganAndNeverOnceItEnded() throws {
  var underWay = TestsUnderWay()
  underWay.read(event("testStarted", of: flies, at: 10))
  #expect(underWay.oldest(at: at(69))?.ran == .seconds(59))
  #expect(underWay.oldest(at: at(70))?.ran == .seconds(60))
  let told = try #require(underWay.oldest(at: at(71)))
  #expect(told.id == flies)
  #expect(told.test.place == "Kites.swift:3:4")
  #expect(told.ran == .seconds(61))
  #expect(TestsUnderWay.name(of: told.id) == "KiteTests.flies()")
  for kind in ["testEnded", "testSkipped", "testCancelled"] {
    var underWay = TestsUnderWay()
    underWay.read(event("testStarted", of: flies, at: 10))
    underWay.read(event(kind, of: flies, at: 70.5))
    #expect(underWay.oldest(at: at(71)) == nil, "\(kind)")
    #expect(underWay.tests.isEmpty, "\(kind)")
  }
}

/// A parameterized test is measured by each of its cases from when the case began, and by itself from when it began and
/// from the end of its last case under way.
@Test func aParameterizedTestIsMeasuredByEachCaseAndByItselfWhereNoCaseRuns() {
  var underWay = TestsUnderWay()
  underWay.read(event("testStarted", of: cases, at: 0))
  #expect(underWay.oldest(at: at(1))?.ran == .seconds(1))
  underWay.read(event("testCaseStarted", of: cases, at: 1))
  underWay.read(event("testCaseStarted", of: cases, at: 2))
  #expect(underWay.oldest(at: at(3))?.ran == .seconds(2))
  #expect(underWay.oldest(at: at(3))?.test.cases == [at(1), at(2)])
  underWay.read(event("testCaseEnded", of: cases, at: 3.5))
  #expect(underWay.oldest(at: at(4))?.ran == .seconds(2))
  #expect(underWay.oldest(at: at(4))?.test.cases == [at(2)])
  underWay.read(event("testCaseCancelled", of: cases, at: 5))
  #expect(
    underWay.oldest(at: at(6))?.test
      == TestsUnderWay.Test(place: "Kites.swift:7:2", itself: at(5), casesBegun: 2, casesEnded: 2))
  // an end with no case under way ends nothing
  underWay.read(event("testCaseEnded", of: cases, at: 6.5))
  #expect(underWay.oldest(at: at(7))?.ran == .seconds(2))
}

/// A case's end names no case: each ends the oldest under way, so of those kept the first began no later than any that is
/// really under way, and no test is told to have run longer than one did.
@Test func aCaseThatEndedBeforeOneBegunBeforeItEndsTheOldestKept() {
  var underWay = TestsUnderWay()
  underWay.read(event("testStarted", of: cases, at: 0))
  underWay.read(event("testCaseStarted", of: cases, at: 1))
  underWay.read(event("testCaseStarted", of: cases, at: 2))
  // the one begun at 2 ended first, which the stream does not say
  underWay.read(event("testCaseEnded", of: cases, at: 2.5))
  #expect(underWay.oldest(at: at(3))?.test.cases == [at(2)])
  #expect(underWay.oldest(at: at(3))?.ran == .seconds(1))
}

/// A suite is not measured, and a case of a test that never began is not kept.
@Test func aSuiteIsNotMeasured() {
  var underWay = TestsUnderWay()
  underWay.read(event("testStarted", of: "KiteTests.Kites", at: 0))
  underWay.read(event("testEnded", of: "KiteTests.Kites", at: 1))
  underWay.read(event("testCaseStarted", of: cases, at: 1))
  #expect(underWay.tests.isEmpty)
  #expect(underWay.oldest(at: at(100)) == nil)
}

/// What is kept is the tests under way alone: it grows with those that run at once and ends as each ends, whatever many ran.
@Test func whatIsKeptIsBoundedByHowManyTestsRunAtOnce() {
  var underWay = TestsUnderWay()
  let many = 10_000
  for n in 0..<many { underWay.read(event("testStarted", of: "T.t\(n)()/T.swift:\(n):2", at: 0)) }
  #expect(underWay.tests.count == many)
  for n in 0..<many { underWay.read(event("testEnded", of: "T.t\(n)()/T.swift:\(n):2", at: 1)) }
  #expect(underWay.tests.isEmpty)
  #expect(underWay.oldest(at: at(1_000)) == nil)
}

/// A record of another kind is passed over unread; one that tells of a test and is not of the event's form is counted, from
/// which the step is ended.
@Test func aRecordThatTellsOfATestAndIsNotReadIsCounted() {
  var underWay = TestsUnderWay()
  underWay.read(
    Data(
      #"{"kind":"test","payload":{"id":"KiteTests.a()/Kites.swift:1:2","kind":"function","name":"a()"},"version":"6.3.0"}"#
        .utf8))
  underWay.read(event("issueRecorded", of: flies, at: 0))
  underWay.read(event("valueAttached", of: flies, at: 0))
  #expect(underWay.notRead == 0)
  #expect(underWay.tests.isEmpty)
  underWay.read(Data(#"{"kind":"event","payload":{"kind":"testStarted""#.utf8))
  #expect(underWay.notRead == 1)
  #expect(underWay.tests.isEmpty)
}

/// An event with no instant of its own is read at the moment it is read.
@Test func anEventWithNoInstantIsReadAtTheMomentItIsRead() throws {
  let record = try JSONDecoder().decode(EventRecord.self, from: event("testStarted", of: flies))
    .payload
  var underWay = TestsUnderWay()
  underWay.take(record, readAt: at(12))
  #expect(underWay.oldest(at: at(15))?.ran == .seconds(3))
}

/// The stream is read as it grows, a whole record at a time, and a record too long to be held is passed over and counted.
@Test func theStreamIsFollowedARecordAtATime() throws {
  try inRepository(["a": "a"]) { folder in
    let path = "\(folder)/events"
    try write(["events": "one\ntw"], in: folder)
    var followed = try EventStreamFollowed(path)
    #expect(try followed.look() == [Data("one".utf8)])
    try append(Data("o\n".utf8), to: path)
    #expect(try followed.look() == [Data("two".utf8)])
    #expect(try followed.look().isEmpty)
    let long = Data(repeating: UInt8(ascii: "x"), count: EventStreamOfARun.mostBytesOfARecord + 10)
    try append(long, to: path)
    #expect(try followed.look().isEmpty)
    try append(Data("\nok\n".utf8), to: path)
    #expect(try followed.look() == [Data("ok".utf8)])
    #expect(followed.notRead == 1)
  }
}

/// The file given is read as it grows while the run has one process; where SwiftPM runs each test product in a process of its
/// own, the stream of each is read where SwiftPM keeps it, and the file given, which is their join once all ended, is left alone.
@Test func theStreamOfEachProductIsReadWhereSwiftPMKeepsIt() throws {
  try inRepository(["a": "a"]) { folder in
    let given = "\(folder)/events"
    try write(["events": "given one\n"], in: folder)
    var followed = EventStreamsOfARunFollowed(given: given, temporary: "\(folder)/tmp")
    #expect(try followed.look() == [Data("given one".utf8)])
    try write(
      [
        "tmp/swiftpm-test-output-abc/event-stream-0-ATests.jsonl": "a one\na tw",
        "tmp/swiftpm-test-output-abc/event-stream-1-BTests.jsonl": "", "tmp/other/x": "x\n",
      ],
      in: folder)
    #expect(try followed.look() == [Data("a one".utf8)])
    try append(
      Data("o\n".utf8), to: "\(folder)/tmp/swiftpm-test-output-abc/event-stream-0-ATests.jsonl")
    try append(Data("given two\n".utf8), to: given)
    #expect(try followed.look() == [Data("a two".utf8)])
    try append(
      Data("b one\n".utf8), to: "\(folder)/tmp/swiftpm-test-output-abc/event-stream-1-BTests.jsonl")
    #expect(try followed.look() == [Data("b one".utf8)])
    #expect(try followed.look().isEmpty)
  }
}

/// What is said names the test as the runner writes it, with its place, how long it ran and the bound, the others that ran
/// then, and last what to do.
@Test func whatIsSaidOfATestOverItsBound() throws {
  var underWay = TestsUnderWay()
  underWay.read(event("testStarted", of: "KiteTests.hangs()/Kites.swift:5:2", at: 0))
  underWay.read(event("testStarted", of: cases, at: 1))
  underWay.read(event("testCaseStarted", of: cases, at: 3))
  underWay.read(event("testCaseStarted", of: cases, at: 3.5))
  underWay.read(event("testCaseEnded", of: cases, at: 4))
  let oldest = try #require(underWay.oldest(at: at(61.5)))
  #expect(oldest.id == "KiteTests.hangs()/Kites.swift:5:2")
  let over = TestOverItsBound(oldest: oldest, underWay: underWay, bound: .seconds(60), at: at(61.5))
  #expect(over.said == "the test KiteTests.hangs() (Kites.swift:5:2) ran for 61.5 s")
  #expect(
    over.saidOfTheOthers
      == "the other tests that ran then: KiteTests.cases(n:) (Kites.swift:7:2), run for 58 s in 1 of its cases"
  )
  #expect(
    saidOfATestOverItsBound(over).hasSuffix(
      """
      the other tests that ran then: KiteTests.cases(n:) (Kites.swift:7:2), run for 58 s in 1 of its cases
      mend what KiteTests.hangs() waits for, or, where the test needs that long, raise "stops-after-each-test" in one-gate.json; do not run it again as it is
      """
    ))
  // alone, and as a case
  var alone = TestsUnderWay()
  alone.read(event("testStarted", of: cases, at: 0))
  alone.read(event("testCaseStarted", of: cases, at: 0))
  let ofACase = TestOverItsBound(
    oldest: try #require(alone.oldest(at: at(61))), underWay: alone, bound: .seconds(60), at: at(61)
  )
  #expect(
    ofACase.said
      == "a case of the test KiteTests.cases(n:) (Kites.swift:7:2), 1 of them begun and not ended, ran for 61 s at least"
  )
  #expect(ofACase.saidOfTheOthers == "no other test ran then")
  // no more than twenty are named
  var many = TestsUnderWay()
  many.read(event("testStarted", of: flies, at: 0))
  for n in 0..<25 { many.read(event("testStarted", of: "T.t\(n)()/T.swift:\(n):2", at: 0)) }
  let twentyFive = TestOverItsBound(
    oldest: try #require(many.oldest(at: at(61))), underWay: many, bound: .seconds(60), at: at(61))
  #expect(twentyFive.saidOfTheOthers.hasSuffix("; and 5 more"))
  #expect(twentyFive.saidOfTheOthers.components(separatedBy: "run for").count == 21)
}
