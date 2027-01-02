import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

private let epoch = SuspendingClock().systemEpoch

private func at(_ seconds: Double) -> SuspendingClock.Instant { epoch + .seconds(seconds) }

private func onTheBounds(_ seconds: Double) -> ContinuousClock.Instant {
  ContinuousClock.now + .seconds(seconds)
}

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
  return Data((text + #"},"version":"\#(versionOfTheEventStream).0"}"#).utf8)
}

/// A test is under way from its `testStarted` until it ends, is skipped or is cancelled, and is told by its name and place.
@Test func aTestIsUnderWayFromWhenItBeganUntilItEnded() {
  var underWay = TestsUnderWay()
  underWay.read([event("testStarted", of: flies, at: 10)])
  #expect(underWay.underWay().map(\.name) == ["KiteTests.flies()"])
  #expect(underWay.underWay().map { $0.place ?? "" } == ["Kites.swift:3:4"])
  for kind in ["testEnded", "testSkipped", "testCancelled"] {
    var underWay = TestsUnderWay()
    underWay.read([event("testStarted", of: flies, at: 10)])
    underWay.read([event(kind, of: flies, at: 70.5)])
    #expect(underWay.underWay().isEmpty, "\(kind)")
  }
}

/// The silence is counted from the first record of a test on, and from then by when a test or a case of one began or ended:
/// a look at which nothing came makes it grow by the time since the look before, and one at which something came ends it.
@Test func theSilenceIsCountedFromTheFirstRecordOfATestOn() {
  var underWay = TestsUnderWay()
  // before the first record of a test, however long the build takes, nothing is counted
  #expect(underWay.silentFor(at: onTheBounds(0)) == nil)
  #expect(underWay.silentFor(at: onTheBounds(500)) == nil)
  underWay.read([event("runStarted")])
  #expect(underWay.silentFor(at: onTheBounds(600)) == nil)
  underWay.read([event("testStarted", of: flies, at: 0)])
  let began = onTheBounds(0)
  #expect(underWay.silentFor(at: began) == .zero)
  #expect(underWay.silentFor(at: began + .seconds(30)) == .seconds(30))
  #expect(underWay.silentFor(at: began + .seconds(61.5)) == .seconds(61.5))
  underWay.read([event("testCaseStarted", of: cases, at: 1)])
  let ofTheCase = began + .seconds(62)
  #expect(underWay.silentFor(at: ofTheCase) == .zero)
  #expect(underWay.silentFor(at: ofTheCase + .seconds(3)) == .seconds(3))
  underWay.read([event("testCaseEnded", of: cases, at: 2)])
  #expect(underWay.silentFor(at: ofTheCase + .seconds(4)) == .zero)
  underWay.read([event("testCaseCancelled", of: cases, at: 3)])
  #expect(underWay.silentFor(at: ofTheCase + .seconds(5)) == .zero)
  underWay.read([event("testSkipped", of: flies, at: 4)])
  #expect(underWay.silentFor(at: ofTheCase + .seconds(6)) == .zero)
  // a record of another kind is no activity of the tests
  underWay.read([event("issueRecorded", of: flies, at: 6)])
  underWay.read([event("valueAttached", of: flies, at: 6)])
  #expect(underWay.silentFor(at: ofTheCase + .seconds(7)) == .seconds(1))
}

/// From a run's end nothing is counted until a test of the next product begins, as the start of each further product is no
/// silence of the tests: it is bounded by `"stops-after"` alone.
@Test func fromARunsEndNothingIsCountedUntilATestOfTheNextProductBegins() {
  var underWay = TestsUnderWay()
  underWay.read([event("testStarted", of: flies, at: 0)])
  underWay.read([event("testEnded", of: flies, at: 1)])
  let began = onTheBounds(0)
  #expect(underWay.silentFor(at: began) == .zero)
  underWay.read([event("runEnded", at: 2)])
  #expect(underWay.silentFor(at: began + .seconds(5)) == nil)
  #expect(underWay.silentFor(at: began + .seconds(500)) == nil)
  underWay.read([event("runStarted", at: 502)])
  #expect(underWay.silentFor(at: began + .seconds(501)) == nil)
  underWay.read([event("testStarted", of: cases, at: 503)])
  #expect(underWay.silentFor(at: began + .seconds(502)) == .zero)
  #expect(underWay.silentFor(at: began + .seconds(503)) == .seconds(1))
  // the end of the last test and the run's end in one look count nothing
  underWay.read([event("testEnded", of: cases, at: 504), event("runEnded", at: 504.5)])
  #expect(underWay.silentFor(at: began + .seconds(505)) == nil)
}

/// The records of a look are taken in the order of their instants, not of their files: those of several streams come by
/// their names, which is no order in time. A product whose last test ended and that then hangs inside the runner, its file
/// read before another's that ended earlier, would have the counting ended for good by that other's `runEnded` were the
/// files' order kept; in time that end came first, and the silence of the first is counted from its test's end. Where
/// products interleave, so that one ends while a test of another is under way, the run's end ends nothing: that test is
/// counted from.
@Test func theRecordsOfALookAreTakenInTheOrderOfTheirInstants() {
  var underWay = TestsUnderWay()
  underWay.read([
    // the file of the product that hangs after its test, read first by its name
    event("runStarted", at: 0.31), event("testStarted", of: cases, at: 0.32),
    event("testEnded", of: cases, at: 0.33),
    // the file of the product that ended earlier, read after it
    event("runStarted", at: 0.11), event("testStarted", of: flies, at: 0.12),
    event("testEnded", of: flies, at: 0.13), event("runEnded", at: 0.14),
  ])
  let now = onTheBounds(0)
  #expect(underWay.silentFor(at: now) == .zero)
  #expect(underWay.silentFor(at: now + .seconds(9)) == .seconds(9))
  // one that ends while a test of another product is under way ends nothing
  var interleaved = TestsUnderWay()
  interleaved.read([
    event("runStarted", at: 0.21), event("testStarted", of: "T.hangs()/T.swift:1:2", at: 0.22),
    event("runStarted", at: 0.31), event("testStarted", of: cases, at: 0.32),
    event("testEnded", of: cases, at: 0.33), event("runEnded", at: 0.34),
  ])
  #expect(interleaved.underWay().map(\.name) == ["T.hangs()"])
  #expect(interleaved.silentFor(at: now) == .zero)
  #expect(interleaved.silentFor(at: now + .seconds(9)) == .seconds(9))
}

/// Those under way are told the one that began first first, and of two that began together the one whose ID is first; what is
/// kept is the tests under way alone, so it grows with those that run at once and ends as each ends, whatever many ran.
@Test func thoseUnderWayAreToldInTheOrderTheyBegan() {
  var underWay = TestsUnderWay()
  underWay.read([event("testStarted", of: "T.b()/T.swift:2:2", at: 1)])
  underWay.read([event("testStarted", of: "T.a()/T.swift:1:2", at: 1)])
  underWay.read([event("testStarted", of: flies, at: 0.5)])
  #expect(underWay.underWay().map(\.name) == ["KiteTests.flies()", "T.a()", "T.b()"])
  let many = 10_000
  for n in 0..<many { underWay.read([event("testStarted", of: "T.t\(n)()/T.swift:\(n):2", at: 2)]) }
  #expect(underWay.tests.count == many + 3)
  for n in 0..<many { underWay.read([event("testEnded", of: "T.t\(n)()/T.swift:\(n):2", at: 3)]) }
  #expect(underWay.tests.count == 3)
  #expect(underWay.underWay().count == 3)
}

/// A record of another kind is passed over unread; one that tells of a test and is not of the event's form is counted, from
/// which the step is ended.
@Test func aRecordThatTellsOfATestAndIsNotReadIsCounted() {
  var underWay = TestsUnderWay()
  underWay.read([
    Data(
      #"{"kind":"test","payload":{"id":"KiteTests.a()/Kites.swift:1:2","kind":"function","name":"a()"},"version":"6.3.0"}"#
        .utf8)
  ])
  underWay.read([event("issueRecorded", of: flies, at: 0)])
  underWay.read([event("valueAttached", of: flies, at: 0)])
  #expect(underWay.notRead == 0)
  #expect(underWay.tests.isEmpty)
  underWay.read([Data(#"{"kind":"event","payload":{"kind":"testStarted""#.utf8)])
  #expect(underWay.notRead == 1)
  #expect(underWay.tests.isEmpty)
}

/// A record that tells of a test and is not whole is counted too, where it was passed over unread: one a process ended
/// within, with the beginning of another's after it on the same line, is of the kinds of both, and one cut within its kind is
/// of the empty kind, which is none of those that are passed over. Either may hold a test's end, so from it the step is ended
/// rather than held to the silence of its tests; the records of the kinds nothing is taken from, whole, are passed over as before.
@Test func aRecordThatTellsOfATestAndIsTornIsCounted() {
  var underWay = TestsUnderWay()
  underWay.read([event("testStarted", of: flies, at: 0)])
  underWay.read([
    event("issueRecorded", of: flies, at: 1), event("valueAttached", of: flies, at: 1),
  ])
  #expect(underWay.notRead == 0)
  // a process ended within its testEnded, and another's issueRecorded follows on the same line
  underWay.read([
    Data(
      #"{"kind":"event","payload":{"kind":"testEnded","testID":"\#(flies){"kind":"event","payload":{"kind":"issueRecorded","messages":[]}}"#
        .utf8)
  ])
  #expect(underWay.notRead == 1)
  #expect(underWay.underWay().map(\.name) == ["KiteTests.flies()"])
  // one cut within its kind
  underWay.read([Data(#"{"kind":"event","payload":{"kind":"testEnd"#.utf8)])
  #expect(underWay.notRead == 2)
  // a torn one of a kind nothing is taken from, and one cut within its kind after it on the same line
  underWay.read([
    Data(
      #"{"kind":"event","payload":{"kind":"issueRecorded","messages":[{"kind":"event","payload":{"kind":"te"#
        .utf8)
  ])
  #expect(underWay.notRead == 3)
  underWay.read([event("issueRecorded", of: flies, at: 2)])
  #expect(underWay.notRead == 3)
}

/// A record that begins as one does and is not whole is counted, whatever kinds it holds, where it was passed over or taken as a
/// case's beginning by them: one a process ended within before its payload's kind, with another's whole record after it on the same
/// line, holds that one's kind alone; one of a case's start, cut within it, with the beginning of another's after it, holds the case's
/// kind alone; and one cut before its payload's kind holds none, as a line of no record does. A line that begins as no record does is
/// passed over as before.
@Test func aRecordCutBeforeItsPayloadsKindIsCountedWhateverKindsTheLineHolds() {
  var underWay = TestsUnderWay()
  // a process ended within its record before the payload's kind, and another's issueRecorded follows whole on the same line
  underWay.read([
    Data(
      #"{"kind":"event","payload":{{"kind":"event","payload":{"kind":"issueRecorded","messages":[]},"version":"6.3.0"}"#
        .utf8)
  ])
  #expect(underWay.notRead == 1)
  // a testCaseStarted cut within it, and the beginning of another's after it on the same line
  underWay.read([
    Data(
      #"{"kind":"event","payload":{"kind":"testCaseStarted","messages":[{"symbol":"default","text":""#
        .utf8)
      + Data(#"{"kind":"event","payload":{"#.utf8)
  ])
  #expect(underWay.notRead == 2)
  #expect(underWay.underWay().isEmpty)
  // alone, cut before its payload's kind
  underWay.read([Data(#"{"kind":"event","payload":{"#.utf8)])
  #expect(underWay.notRead == 3)
  // a line of no record, or empty, is passed over
  underWay.read([Data(), Data("not a record".utf8)])
  #expect(underWay.notRead == 3)
  // a record of a kind nothing is taken from, whole, is passed over as before
  underWay.read([event("issueRecorded", of: flies, at: 1)])
  #expect(underWay.notRead == 3)
}

/// The stream is read as it grows, a whole record at a time, and a record too long to be held is passed over and given out as
/// its beginning, as many bytes as the bound.
@Test func theStreamIsFollowedARecordAtATime() throws {
  try inRepository(["a": "a"]) { folder in
    let path = "\(folder)/events"
    try write(["events": "one\ntw"], in: folder)
    var followed = try EventStreamFollowed(path)
    #expect(try followed.look() == [Data("one".utf8)])
    try append(Data("o\n".utf8), to: path)
    #expect(try followed.look() == [Data("two".utf8)])
    #expect(try followed.look().isEmpty)
    let most = EventStreamOfARun.mostBytesOfARecord
    try append(Data(repeating: UInt8(ascii: "x"), count: most + 10), to: path)
    #expect(try followed.look() == [Data(repeating: UInt8(ascii: "x"), count: most)])
    // the rest of it is passed over, and the record after it is read whole
    try append(Data("\nok\n".utf8), to: path)
    #expect(try followed.look() == [Data("ok".utf8)])
  }
}

/// A record too long to be held is passed over wherever its end comes: written with its newline in one piece, as Swift Testing
/// writes a line, so that the read that crosses the bound holds the end too; and its beginning is given out once, whatever many
/// times longer than the bound it is. A record of the bound itself is read whole.
@Test func aRecordTooLongIsPassedOverWhereverItsEndComesAndGivenOutOnceAsItsBeginning() throws {
  try inRepository(["a": "a"]) { folder in
    let path = "\(folder)/events"
    let most = EventStreamOfARun.mostBytesOfARecord
    try write(["events": ""], in: folder)
    var followed = try EventStreamFollowed(path)
    let ofTheBound = Data(repeating: UInt8(ascii: "x"), count: most)
    let over = Data(repeating: UInt8(ascii: "y"), count: most + 10)
    let thrice = Data(repeating: UInt8(ascii: "z"), count: 3 * most)
    let newline = Data("\n".utf8)
    try append(
      ofTheBound + newline + over + newline + thrice + newline + Data("ok\n".utf8), to: path)
    #expect(
      try followed.look()
        == [
          ofTheBound, Data(repeating: UInt8(ascii: "y"), count: most),
          Data(repeating: UInt8(ascii: "z"), count: most), Data("ok".utf8),
        ])
    #expect(try followed.look().isEmpty)
  }
}

/// A record of a case's start too long to be held, given out as its beginning by `EventStreamFollowed`, is taken as a whole
/// one is: nothing is taken of a case but that it began, and its kind stands in the beginning. One of a kind whose whole is
/// needed, as a test's end is for its ID, which stands after the messages, is counted as not read, from which the step is ended.
@Test func aRecordOfACasesStartTooLongToBeHeldIsTakenAsTheCasesBeginning() {
  var underWay = TestsUnderWay()
  underWay.read([event("testStarted", of: cases, at: 0)])
  #expect(underWay.silentFor(at: onTheBounds(0)) == .zero)
  let most = EventStreamOfARun.mostBytesOfARecord
  // the first megabyte of a testCaseStarted whose message is longer, as the follower gives it out
  let beginning = Data(
    (#"{"kind":"event","payload":{"kind":"testCaseStarted","messages":[{"symbol":"default","text":""#
      + String(repeating: "b", count: most)).utf8)
  #expect(beginning.count > most)
  underWay.read([beginning.prefix(most)])
  #expect(underWay.notRead == 0)
  #expect(underWay.silentFor(at: onTheBounds(1)) == .zero)
  underWay.read([event("testCaseEnded", of: cases, at: 1.5)])
  #expect(underWay.silentFor(at: onTheBounds(2)) == .zero)
  #expect(underWay.underWay().map(\.name) == ["KiteTests.cases(n:)"])
  // the first megabyte of a testEnded whose message is longer
  let torn = Data(
    (#"{"kind":"event","payload":{"kind":"testEnded","messages":[{"symbol":"pass","text":""#
      + String(repeating: "c", count: most)).utf8)
  underWay.read([torn.prefix(most)])
  #expect(underWay.notRead == 1)
  #expect(underWay.underWay().map(\.name) == ["KiteTests.cases(n:)"])
}

/// The file given is read as it grows while the run has one process; where SwiftPM runs each test product in a process of its
/// own, the stream of each is read where SwiftPM keeps it, and the file given, which is their join once all ended, is left alone.
@Test func theStreamOfEachProductIsReadWhereSwiftPMKeepsIt() throws {
  try inRepository(["a": "a"]) { folder in
    let given = "\(folder)/events"
    try write(["events": "given one\n"], in: folder)
    var followed = try EventStreamsOfARunFollowed(given: given, temporary: "\(folder)/tmp")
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

/// A product's stream that is gone by the time it is opened is passed over at that look, and the others are read: swift test
/// ended between the listing and the opening, and SwiftPM joined the streams into the file given and deleted the folder, so
/// what it held is read from the join after the run. A link to nothing stands for that stream, as the listing gives its name
/// and the opening answers that it is gone.
@Test func aProductsStreamThatIsGoneWhenItIsOpenedIsPassedOver() throws {
  try inRepository(["a": "a"]) { folder in
    var followed = try EventStreamsOfARunFollowed(
      given: "\(folder)/events", temporary: "\(folder)/tmp")
    let gone = "\(folder)/tmp/swiftpm-test-output-abc/event-stream-0-ATests.jsonl"
    try write(["tmp/swiftpm-test-output-abc/event-stream-1-BTests.jsonl": "b one\n"], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: gone, withDestinationPath: "\(folder)/tmp/nowhere")
    #expect(try followed.look() == [Data("b one".utf8)])
    try FileManager.default.removeItem(atPath: "\(folder)/tmp/swiftpm-test-output-abc")
    try write(["events": "the join\n"], in: folder)
    #expect(try followed.look().isEmpty)
  }
}

/// A folder of SwiftPM's that stood in the temporary folder before the run began is not followed, as it is another swift test's,
/// which was ended before it removed its own: the run's temporary folder is every step's, and a step that hangs is ended with its
/// folder there. One made after is followed, and what the one before holds is read no more.
@Test func aFolderOfSwiftPMsThatStoodThereBeforeIsNotFollowed() throws {
  try inRepository(["a": "a"]) { folder in
    let stale = "tmp/swiftpm-test-output-abc/event-stream-0-ATests.jsonl"
    try write([stale: "old one\nold two\n"], in: folder)
    var followed = try EventStreamsOfARunFollowed(
      given: "\(folder)/events", temporary: "\(folder)/tmp")
    #expect(try followed.look().isEmpty)
    try write(
      ["tmp/swiftpm-test-output-def/event-stream-0-BTests.jsonl": "new one\n"], in: folder)
    #expect(try followed.look() == [Data("new one".utf8)])
    try append(Data("old three\n".utf8), to: "\(folder)/\(stale)")
    #expect(try followed.look().isEmpty)
  }
}

/// What is said tells how long nothing came and the bound, then the tests under way with their places: one alone as the one
/// that hangs, several as those among which it is, none as the runner's own hang; and last what to do.
@Test func whatIsSaidOfTestsThatFellSilent() {
  let bound = Duration.seconds(60)
  let silent =
    "for 61.5 s no test began or ended in its event stream, past the 60 s that \"stops-when-silent\" gives"
  var underWay = TestsUnderWay()
  underWay.read([event("testStarted", of: "KiteTests.hangs()/Kites.swift:5:2", at: 0)])
  underWay.read([event("testStarted", of: cases, at: 1)])
  let several = TestsSilent(
    underWay: underWay.underWay(), silentFor: .seconds(61.5), bound: bound)
  #expect(
    several.said
      == silent
      + ", with 2 tests under way, among which the one that hangs is: KiteTests.hangs() (Kites.swift:5:2), "
      + "KiteTests.cases(n:) (Kites.swift:7:2)")
  #expect(
    saidOfSilentTests(several)
      == "mend what one of them waits for, or, where a sound test runs alone for longer than that, raise "
      + "\"stops-when-silent\" in one-gate.json; do not run it again as it is")
  // alone
  var alone = TestsUnderWay()
  alone.read([event("testStarted", of: "KiteTests.hangs()/Kites.swift:5:2", at: 0)])
  let one = TestsSilent(underWay: alone.underWay(), silentFor: .seconds(2.5), bound: .seconds(2))
  #expect(
    one.said
      == "for 2.5 s no test began or ended in its event stream, past the 2 s that \"stops-when-silent\" gives, "
      + "with one test under way, which hangs: KiteTests.hangs() (Kites.swift:5:2)")
  #expect(
    saidOfSilentTests(one)
      == "mend what KiteTests.hangs() waits for, or, where the test needs that long, raise \"stops-when-silent\" in "
      + "one-gate.json; do not run it again as it is")
  // none
  let none = TestsSilent(underWay: [], silentFor: .seconds(120), bound: bound)
  #expect(
    none.said
      == "for 120 s no test began or ended in its event stream, past the 60 s that \"stops-when-silent\" gives, "
      + "with no test under way: what hangs is swift test or Swift Testing itself, not a test")
  #expect(
    saidOfSilentTests(none)
      == "mend what swift test waits for, or, where its test products start slower than that, raise \"stops-when-silent\" "
      + "in one-gate.json; do not run it again as it is")
  // no more than twenty are named
  var many = TestsUnderWay()
  many.read([event("testStarted", of: flies, at: 0)])
  for n in 0..<25 { many.read([event("testStarted", of: "T.t\(n)()/T.swift:\(n):2", at: 0)]) }
  let twentySix = TestsSilent(underWay: many.underWay(), silentFor: .seconds(61), bound: bound)
  #expect(
    twentySix.said.hasPrefix(
      silent.replacing("61.5", with: "61")
        + ", with 26 tests under way, among which the one that hangs is: "))
  #expect(twentySix.said.hasSuffix("; and 6 more"))
  #expect(twentySix.said.components(separatedBy: "Kites.swift:").count == 2)
  #expect(twentySix.said.components(separatedBy: "T.swift:").count == 20)
}
