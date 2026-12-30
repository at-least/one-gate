import Foundation

/// The tests of a run of Swift Testing that began and did not end, as its event stream tells of them while the run goes on,
/// each with when what runs in it began by the clock of the stream's own instants. It holds `"stops-after-each-test"`: a
/// test that began longer than that ago and did not end ends the step (`attemptInOneLog` in DescribedParts.swift). A test is
/// measured by the instant its records carry and not by the moment they were read, so a stream that comes late tells the
/// same; one that is read only once the run is over ends nothing, as that run is over.
///
/// A test's own time runs from its `testStarted`. A parameterized test is measured by each of its cases from the case's
/// `testCaseStarted`, and by the test itself from its `testStarted` until its first case begins and whenever none of its
/// cases is under way: so a case is never measured before it began, which is what the runner counts too (a test whose task
/// waits for its turn is told by the runner to have run all that time). A case's end names no case, so each end ends the
/// oldest case under way; of the cases under way the oldest began no later than the first kept, so no test is told over the
/// bound that did not run that long. A suite is not measured. What is kept is the tests under way, one entry for each, and
/// each goes as it ends: it is bounded by how many run at once and not by how many there are. The whole stream is read
/// once the run ended, by `EventStreamOfARun`.
struct TestsUnderWay: Equatable {
  /// A test function begun and not ended.
  struct Test: Equatable {
    /// `File.swift:8:4`, as the test's ID ends; nil where it ends in no place.
    let place: String?
    /// When the test began what it runs of its own: at its `testStarted`, and again where its last case under way ended.
    /// It is not asked while a case is under way, as the test is measured by that case then.
    var itself: SuspendingClock.Instant
    /// Its cases that began and did not end, the oldest first.
    var cases: [SuspendingClock.Instant] = []
    /// How many of its cases began and ended in all.
    var casesBegun = 0
    var casesEnded = 0

    /// When what runs in the test began.
    var began: SuspendingClock.Instant { cases.first ?? itself }
  }

  /// The tests begun and not ended, by the ID the stream writes for them.
  private(set) var tests: [String: Test] = [:]
  /// The records that tell of a test and were not read, as they are longer than is held or not of the event's form. From the
  /// first of them it is not known whether a test ended, so the step is ended rather than told of a test over the bound.
  private(set) var notRead = 0

  /// Reads one record of the stream, a line of JSON. A record of a kind nothing is taken from is passed over unread.
  mutating func read(_ record: Data) {
    let kinds = EventStreamOfARun.kindsNamed(in: record)
    guard !kinds.isEmpty, kinds.isSubset(of: Self.kindsRead) else { return }
    guard let event = try? JSONDecoder().decode(EventRecord.self, from: record).payload else {
      notRead += 1
      return
    }
    take(event, readAt: .now)
  }

  /// Of the payloads that say of a test that it began or ended, with the kinds of the records themselves.
  private static let kindsRead: Set<String> = [
    "event", "testStarted", "testEnded", "testSkipped", "testCancelled", "testCaseStarted",
    "testCaseEnded",
    "testCaseCancelled",
  ]

  /// Takes one event. `readAt` is now by the suspending clock, for an event that carries no instant of its own.
  mutating func take(_ event: EventRecord.Payload, readAt: SuspendingClock.Instant) {
    let at = event.instant?.onTheSuspendingClock ?? readAt
    switch event.kind {
    case "testStarted" where event.isOfAFunction:
      guard let id = event.testID else { return }
      tests[id] = Test(place: Self.place(of: id), itself: at)
    case "testEnded", "testSkipped", "testCancelled":
      guard let id = event.testID, event.isOfAFunction else { return }
      tests[id] = nil
    case "testCaseStarted":
      guard let id = event.testID, tests[id] != nil else { return }
      tests[id]?.cases.append(at)
      tests[id]?.casesBegun += 1
    case "testCaseEnded", "testCaseCancelled":
      guard let id = event.testID, var test = tests[id], !test.cases.isEmpty else { return }
      test.cases.removeFirst()
      test.casesEnded += 1
      // the test goes on by itself from the end of its last case under way
      if test.cases.isEmpty { test.itself = at }
      tests[id] = test
    default:
      return
    }
  }

  /// `File.swift:8:4` of `Target.Suite/name()/File.swift:8:4`, nil where the ID has no place.
  static func place(of id: String) -> String? {
    id.firstMatch(of: placeInAnID).map { String($0.output.dropFirst()) }
  }

  /// `Target.Suite/name()` of `Target.Suite/name()/File.swift:8:4`.
  static func name(of id: String) -> String { id.replacing(placeInAnID, with: "") }

  /// The test under way that began first, with how long it has run at `now`; of two that began together, the one whose ID is first.
  func oldest(at now: SuspendingClock.Instant) -> (id: String, test: Test, ran: Duration)? {
    tests.map { (id: $0.key, test: $0.value, ran: $0.value.began.duration(to: now)) }
      .max { $0.ran != $1.ran ? $0.ran < $1.ran : $0.id > $1.id }
  }

  /// Those under way at `now` but `one`, the one that began first first.
  func others(than one: String, at now: SuspendingClock.Instant) -> [(
    id: String, test: Test, ran: Duration
  )] {
    tests.filter { $0.key != one }
      .map { (id: $0.key, test: $0.value, ran: $0.value.began.duration(to: now)) }
      .sorted { $0.ran != $1.ran ? $0.ran > $1.ran : $0.id < $1.id }
  }
}

/// Swift Testing's event stream as it grows: what is new is taken at each look, a whole record at a time. A record longer
/// than `EventStreamOfARun.mostBytesOfARecord` is passed over to the end of its line and counted, as nothing of it is held.
struct EventStreamFollowed {
  private let file: FileHandle
  /// The beginning of a record not yet whole.
  private var held = Data()
  /// Whether a record too long to be held is being passed over, until the end of its line.
  private var passingOver = false
  /// The records passed over.
  private(set) var notRead = 0

  init(_ path: String) throws { file = try fileHandle(toRead: path) }

  /// What was written since the last look, each whole record.
  mutating func look() throws -> [Data] {
    let newline = Data([UInt8(ascii: "\n")])
    var records: [Data] = []
    while let new = try file.read(upToCount: bytesReadAtOnce), !new.isEmpty {
      held += new
      while let end = held.range(of: newline) {
        let record = Data(held[..<end.lowerBound])
        held.removeSubrange(..<end.upperBound)
        if passingOver {
          passingOver = false
        } else {
          records.append(record)
        }
      }
      if held.count > EventStreamOfARun.mostBytesOfARecord {
        held.removeAll(keepingCapacity: true)
        passingOver = true
        notRead += 1
      }
    }
    return records
  }
}

/// The name SwiftPM gives the temporary folder in which each test product's process writes its own event stream, where
/// SwiftPM runs the products one after another in processes of their own (`runTestProducts` of its SwiftTestCommand): the
/// file of `--event-stream-output-path` is then written by none of them, and is joined from theirs, `event-stream-<n>-<product>.jsonl`
/// in that folder, only once the last has ended. The folder is made in the temporary folder the `swift test` was given, so
/// the step gives it one of its own (`attemptInOneLog`) and reads theirs there as they grow.
let swiftpmsFolderOfEachProductsStream = "swiftpm-test-output-"
let nameOfEachProductsStream = "event-stream-"

/// The streams of the run of a `swift test`, read as they grow: the file it was given, which a run of one test product
/// writes as it goes, and where there are several, the one of each product under the temporary folder `temporary` the swift
/// test was given. Once a product's is seen the file given is left alone, as what it holds from then is their join, which
/// `EventStreamOfARun` reads after the run.
struct EventStreamsOfARunFollowed {
  private let given: String
  private let temporary: String?
  private var followed: [String: EventStreamFollowed] = [:]
  /// Whether a product's stream was seen, by which the file given is the join of them.
  private var sawProducts = false

  init(given: String, temporary: String?) { (self.given, self.temporary) = (given, temporary) }

  /// The records written since the last look, of each stream, those of the products in the order of their names.
  mutating func look() throws -> [Data] {
    var records: [Data] = []
    for path in try streams() {
      if followed[path] == nil { followed[path] = try EventStreamFollowed(path) }
      records += try followed[path]?.look() ?? []
    }
    return records
  }

  /// The records passed over as too long to be held.
  var notRead: Int { followed.values.reduce(0) { $0 + $1.notRead } }

  private mutating func streams() throws -> [String] {
    var paths: [String] = []
    if let temporary, let folders = try namesIfThere(inFolder: temporary) {
      for folder in folders.filter({ $0.hasPrefix(swiftpmsFolderOfEachProductsStream) }).sorted() {
        let whole = "\(temporary)/\(folder)"
        let files = try namesIfThere(inFolder: whole) ?? []
        paths += files.filter { $0.hasPrefix(nameOfEachProductsStream) }.sorted().map {
          "\(whole)/\($0)"
        }
      }
    }
    if !paths.isEmpty {
      sawProducts = true
      followed[given] = nil
    }
    if paths.isEmpty, !sawProducts, FileManager.default.fileExists(atPath: given) {
      paths = [given]
    }
    return paths
  }
}

/// How many tests under way are named beside the one over the bound; the rest are counted.
private let mostOthersNamed = 20

/// What ends a `swift test` as one of its tests ran past `"stops-after-each-test"`: the test, with its place and how long it
/// ran, the others that ran at that moment, what may still run, and last what to do.
struct TestOverItsBound {
  let name: String
  let place: String?
  /// Nil of a test measured by itself; some where a case of it is, with how many of its cases began and did not end.
  let inACase: Int?
  let ran: Duration
  let bound: Duration
  let others: [(name: String, place: String?, ran: Duration, cases: Int)]

  /// `oldest` is the test over the bound and `underWay` all that ran then, both of `TestsUnderWay`.
  init(
    oldest: (id: String, test: TestsUnderWay.Test, ran: Duration), underWay: TestsUnderWay,
    bound: Duration, at now: SuspendingClock.Instant
  ) {
    name = TestsUnderWay.name(of: oldest.id)
    place = oldest.test.place
    inACase = oldest.test.cases.isEmpty ? nil : oldest.test.cases.count
    ran = oldest.ran
    self.bound = bound
    others = underWay.others(than: oldest.id, at: now).map {
      (TestsUnderWay.name(of: $0.id), $0.test.place, $0.ran, $0.test.cases.count)
    }
  }

  /// The test and how long it ran: by itself, or as a case, which is told to have run that long at least as a case's end
  /// names no case.
  var said: String {
    let at = place.map { " (\($0))" } ?? ""
    if let inACase {
      return
        "a case of the test \(name)\(at), \(inACase) of them begun and not ended, ran for \(Self.said(ran)) at least"
    }
    return "the test \(name)\(at) ran for \(Self.said(ran))"
  }

  /// The others that ran then, the one that began first first, the first `mostOthersNamed` named and the rest counted.
  var saidOfTheOthers: String {
    func said(_ other: (name: String, place: String?, ran: Duration, cases: Int)) -> String {
      "\(other.name)\(other.place.map { " (\($0))" } ?? ""), run for \(Self.said(other.ran))"
        + (other.cases > 0 ? " in \(other.cases) of its cases" : "")
    }
    let named = others.prefix(mostOthersNamed).map(said).joined(separator: "; ")
    let more = others.count - mostOthersNamed
    return others.isEmpty
      ? "no other test ran then"
      : "the other tests that ran then: \(named)\(more > 0 ? "; and \(more) more" : "")"
  }

  /// How long a test ran, as a test's time is told to a tenth of a second and no finer: "2.5 s", "61 s".
  static func said(_ ran: Duration) -> String {
    let tenths = ((ran / .seconds(1)) * 10).rounded() / 10
    return tenths == tenths.rounded() ? "\(Int(tenths)) s" : "\(tenths) s"
  }
}

/// What the refusal of that end says after how the program was stopped, which says what may still run as at `"stops-after"`:
/// the tests that ran then, and last what to do.
func saidOfATestOverItsBound(_ over: TestOverItsBound) -> String {
  [
    over.saidOfTheOthers,
    "mend what \(over.name) waits for, or, where the test needs that long, raise "
      + "\"\(DescriptionKey.stopsAfterEachTest.rawValue)\" in \(descriptionFile); do not run it again as it is",
  ].joined(separator: "\n")
}

/// Why a step is ended where a record of the stream that tells of a test could not be read as the run went on.
func saidOfARecordOfTheStreamNotRead(_ count: Int) -> String {
  "\(count) records of Swift Testing's event stream that tell of a test were not read as the run went on: longer than "
    + "\(EventStreamOfARun.mostBytesOfARecord) bytes, or not of the event's form. From then whether a test ended is not known, "
    + "so the step was ended rather than told of a test over the bound of one: where a test's name or a case's arguments are "
    + "that long, shorten them; where the records are of another form, Swift Testing's stream of version "
    + "\(versionOfTheEventStream) is not what it was: tell OneGate's session"
}
