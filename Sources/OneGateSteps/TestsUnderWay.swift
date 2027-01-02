import Foundation

/// The tests of a run of Swift Testing that began and did not end, as its event stream tells of them while the run goes on,
/// and how long none began or ended: by it a `swift-test` is held to its `"stops-when-silent"`, as `swift test` prints what
/// its tests print in blocks, so its output says whether anything happens only late (`attemptInOneLog` in DescribedParts.swift).
/// The silence is counted from the first record of a test on: the build before it and the start of each further test product are
/// no silence of the tests, the latter told by the `runEnded` of the product before, where no test is under way, and both are
/// bounded by `"stops-after"` alone. What is kept is the tests under way, one entry for each and gone as it ends, so it is
/// bounded by how many tests the run has and not by how long the run is. No time is told of a test, as its task is made, and
/// so begun, long before its body runs where it waits for its turn. The whole stream is read once the run ended, by
/// `EventStreamOfARun`.
struct TestsUnderWay: Equatable {
  /// A test function begun and not ended.
  struct Test: Equatable {
    /// `File.swift:8:4`, as the test's ID ends; nil where it ends in no place.
    let place: String?
    /// When its `testStarted` came by the clock of its own instant, for the order of those under way alone and told nowhere.
    let began: SuspendingClock.Instant
  }

  /// The tests begun and not ended, by the ID the stream writes for them.
  private(set) var tests: [String: Test] = [:]
  /// The records that may tell of a test and were not read: torn, not of the event's form, or too long to be held and of a kind
  /// whose whole is needed; the step is ended from the first of them. From it is not known whether a test ended, so the step is
  /// ended rather than held to the silence of its tests.
  private(set) var notRead = 0
  /// When a test or a case of one last began or ended, by the clock of the bounds: nil before the first did, and from a run's
  /// end until a test of the next product begins.
  private var lastActive: ContinuousClock.Instant?
  /// Whether a test or a case of one began or ended since `lastActive` was set.
  private var active = false

  /// Reads the records of a look, a line of JSON each, in the order of the instants they carry: those of several streams come
  /// by their files, which is no order in time, and a run's end is to end the counting where it came, before or after the next
  /// product's first test. A record of a kind nothing is taken from is passed over unread where it is whole. One that begins as a
  /// record does and is not whole is torn, as a process ended within it and another's follows on the same line, or it is cut within
  /// it, before its payload's kind too: whatever kinds the line holds may be another's, so it is counted and never passed over nor
  /// taken as a case's beginning. Of a case nothing is taken but that it began or ended, so its record is not decoded, and one too
  /// long to be held, which `EventStreamFollowed` gives out as its beginning, that many bytes, is taken as a whole one is, as its
  /// kind stands in the beginning: a case's arguments stand in the message of its start and are of any length. Of the other kinds
  /// the whole is needed, the test's ID or the instant, so one too long to be held is counted with the torn ones.
  mutating func read(_ records: [Data]) {
    var events: [(at: Double, event: EventRecord.Payload)] = []
    for record in records {
      // the beginning of one too long to be held, as many bytes as the bound, which `EventStreamFollowed` gives out
      let isTheBeginningOfOneTooLong = record.count == EventStreamOfARun.mostBytesOfARecord
      let isTorn =
        !isTheBeginningOfOneTooLong && !EventStreamOfARun.isOneWholeRecord(record)
        && record.starts(with: EventStreamOfARun.beginningOfARecord)
      if isTorn {
        notRead += 1
        continue
      }
      let kinds = EventStreamOfARun.kindsNamed(in: record)
      // the empty kind is one cut within its kind, or longer than every kind that is known: none of those that are passed over
      guard !kinds.isEmpty, !kinds.isDisjoint(with: Self.kindsRead) || kinds.contains("") else {
        continue
      }
      if kinds.isSubset(of: Self.kindsOfACase) {
        active = true
        continue
      }
      guard let event = try? JSONDecoder().decode(EventRecord.self, from: record).payload else {
        notRead += 1
        continue
      }
      events.append((event.instant?.absolute ?? .greatestFiniteMagnitude, event))
    }
    for (_, event) in events.sorted(by: { $0.at < $1.at }) { take(event) }
  }

  /// Of the payloads that say of a test or a case that it began or ended, with a run's end, and the kinds of the records
  /// themselves.
  private static let kindsRead: Set<String> = [
    "event", "runEnded", "testStarted", "testEnded", "testSkipped", "testCancelled",
    "testCaseStarted", "testCaseEnded", "testCaseCancelled",
  ]

  /// The payloads that say of a case of a test that it began or ended, of which nothing is taken but that.
  private static let kindsOfACase: Set<String> = [
    "testCaseStarted", "testCaseEnded", "testCaseCancelled",
  ]

  /// Takes one event of a kind whose record was decoded.
  mutating func take(_ event: EventRecord.Payload) {
    switch event.kind {
    case "testStarted" where event.isOfAFunction:
      guard let id = event.testID else { return }
      active = true
      tests[id] = Test(
        place: Self.place(of: id), began: event.instant?.onTheSuspendingClock ?? .now)
    case "testEnded", "testSkipped", "testCancelled":
      active = true
      guard let id = event.testID, event.isOfAFunction else { return }
      tests[id] = nil
    case "runEnded" where tests.isEmpty:
      // the start of each further product is no silence of the tests: from a run's end nothing is counted until a test
      // begins. Where a test of another product is under way, the products interleave, and that one is counted from
      (active, lastActive) = (false, nil)
    default:
      return
    }
  }

  /// How long at `now` nothing began or ended since the look before; nil where it is not counted: before the first record of
  /// a test, and from a run's end until a test of the next product begins. The time is that of the clock of the bounds at the
  /// looks, so it is shorter than what really went by by less than one look.
  mutating func silentFor(at now: ContinuousClock.Instant) -> Duration? {
    if active { lastActive = now }
    active = false
    return lastActive.map { now - $0 }
  }

  /// `File.swift:8:4` of `Target.Suite/name()/File.swift:8:4`, nil where the ID has no place.
  static func place(of id: String) -> String? {
    id.firstMatch(of: placeInAnID).map { String($0.output.dropFirst()) }
  }

  /// `Target.Suite/name()` of `Target.Suite/name()/File.swift:8:4`.
  static func name(of id: String) -> String { id.replacing(placeInAnID, with: "") }

  /// Those under way, the one that began first first; of two that began together, the one whose ID is first.
  func underWay() -> [(name: String, place: String?)] {
    tests
      .sorted {
        $0.value.began != $1.value.began ? $0.value.began < $1.value.began : $0.key < $1.key
      }
      .map { (Self.name(of: $0.key), $0.value.place) }
  }
}

/// Swift Testing's event stream as it grows: what is new is taken at each look, a whole record at a time. A record longer
/// than `EventStreamOfARun.mostBytesOfARecord` is passed over to the end of its line and given out as its beginning, that many
/// bytes, which hold its kind; nothing else of it is held.
struct EventStreamFollowed {
  private let file: FileHandle
  /// The bytes read of the record not yet whole, from its beginning.
  private var bytes = Data()
  /// Whether a record too long to be held is being passed over, until the end of its line.
  private var passingOver = false

  init(_ path: String) throws(NotRead) { file = try fileHandle(toRead: path) }

  /// What was written since the last look, each whole record, and one too long to be held as its beginning, its first
  /// `EventStreamOfARun.mostBytesOfARecord` bytes. A record is looked for within that many bytes and a newline: one whose end is
  /// past them is too long to be held, is passed over to the end of its line, wherever in a read that end comes, and its
  /// beginning is given out once, whatever how much longer it is. Swift Testing writes the kind before the messages, whose
  /// length nothing bounds, so the beginning tells of what kind it is, and a reader that takes nothing else of that kind, as
  /// `TestsUnderWay` does of a case, takes it as whole.
  mutating func look() throws -> [Data] {
    let newline = Data([UInt8(ascii: "\n")])
    var records: [Data] = []
    while let new = try file.read(upToCount: bytesReadAtOnce), !new.isEmpty {
      bytes += new
      while true {
        if passingOver {
          guard let end = bytes.range(of: newline) else {
            bytes.removeAll(keepingCapacity: true)
            break
          }
          bytes.removeSubrange(..<end.upperBound)
          passingOver = false
          continue
        }
        // the most a record holds, and its newline
        let within =
          bytes.startIndex..<bytes.startIndex
          + min(bytes.count, EventStreamOfARun.mostBytesOfARecord + 1)
        guard let end = bytes.range(of: newline, in: within) else {
          if bytes.count > EventStreamOfARun.mostBytesOfARecord {
            records.append(Data(bytes.prefix(EventStreamOfARun.mostBytesOfARecord)))
            passingOver = true
            continue
          }
          break
        }
        records.append(Data(bytes[..<end.lowerBound]))
        bytes.removeSubrange(..<end.upperBound)
      }
    }
    return records
  }
}

/// The name SwiftPM gives the temporary folder in which each test product's process writes its own event stream, where
/// SwiftPM runs the products one after another in processes of their own (`runTestProducts` of its SwiftTestCommand): the
/// file of `--event-stream-output-path` is then written by none of them, and is joined from theirs, `event-stream-<n>-<product>.jsonl`
/// in that folder, only once the last has ended. The folder is made in the temporary folder the `swift test` was given, by
/// `TMPDIR`, so the step reads theirs there as they grow.
let swiftpmsFolderOfEachProductsStream = "swiftpm-test-output-"
let nameOfEachProductsStream = "event-stream-"

/// The streams of the run of a `swift test`, read as they grow: the file it was given, which a run of one test product
/// writes as it goes, and where there are several, the one of each product under the temporary folder `temporary` the swift
/// test was given, the run's or the one its entry names: SwiftPM makes its folder there. A folder of SwiftPM's that stood
/// there before is another swift test's, which was ended before it removed its own, and is not this run's.
/// Once a product's is seen the file given is left alone, as what it holds from then is their join, which
/// `EventStreamOfARun` reads after the run. A product's stream that is gone by the time it is opened is passed over at that
/// look: swift test ended between the listing and the opening, and SwiftPM joined the streams into the file given and deleted
/// the folder, so what it held is read from the join after the run.
struct EventStreamsOfARunFollowed {
  private let given: String
  private let temporary: String?
  /// The folders of SwiftPM's that stood in `temporary` as this was made.
  private let before: Set<String>
  private var followed: [String: EventStreamFollowed] = [:]
  /// Whether a product's stream was seen, by which the file given is the join of them.
  private var sawProducts = false

  init(given: String, temporary: String?) throws(NotRead) {
    (self.given, self.temporary) = (given, temporary)
    var before: Set<String> = []
    if let temporary, let folders = try namesIfThere(inFolder: temporary) { before = Set(folders) }
    self.before = before
  }

  /// The records written since the last look, of each stream, those of the products in the order of their names.
  mutating func look() throws -> [Data] {
    var records: [Data] = []
    for path in try streams() {
      if followed[path] == nil { followed[path] = try streamIfThere(at: path) }
      records += try followed[path]?.look() ?? []
    }
    return records
  }

  /// The stream at `path` opened, nil where nothing stands there by then. One that stands there and is not opened is an error.
  private func streamIfThere(at path: String) throws -> EventStreamFollowed? {
    do throws(NotRead) { return try EventStreamFollowed(path) } catch {
      if error.isGone { return nil }
      throw error
    }
  }

  private mutating func streams() throws -> [String] {
    var paths: [String] = []
    if let temporary, let folders = try namesIfThere(inFolder: temporary) {
      for folder in folders.filter({
        $0.hasPrefix(swiftpmsFolderOfEachProductsStream) && !before.contains($0)
      })
      .sorted() {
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

/// How many tests under way are named; the rest are counted.
private let mostNamed = 20

/// What ends a `swift-test` whose tests fell silent: how long nothing began or ended and the bound, the tests under way then,
/// among which the one that hangs is, and last what to do.
struct TestsSilent {
  let underWay: [(name: String, place: String?)]
  /// How long nothing began or ended as the step was ended.
  let silentFor: Duration
  let bound: Duration

  /// `underWay` of `TestsUnderWay` as the step is ended.
  init(underWay: [(name: String, place: String?)], silentFor: Duration, bound: Duration) {
    self.underWay = underWay
    self.silentFor = silentFor
    self.bound = bound
  }

  /// The first `mostNamed` named, each with its place, and the rest counted.
  private var named: String {
    let names = underWay.prefix(mostNamed).map { "\($0.name)\($0.place.map { " (\($0))" } ?? "")" }
    let more = underWay.count - mostNamed
    return names.joined(separator: ", ") + (more > 0 ? "; and \(more) more" : "")
  }

  /// What happened, after `swift test ended with …, as`: how long nothing came, the bound, and the tests under way, one alone
  /// named as the one that hangs.
  var said: String {
    let silent =
      "for \(Self.said(silentFor)) no test began or ended in its event stream, past the \(Self.said(bound)) that "
      + "\"\(DescriptionKey.stopsWhenSilent.rawValue)\" gives"
    switch underWay.count {
    case 0:
      return
        "\(silent), with no test under way: what hangs is swift test or Swift Testing itself, not a test"
    case 1:
      return "\(silent), with one test under way, which hangs: \(named)"
    default:
      return
        "\(silent), with \(underWay.count) tests under way, among which the one that hangs is: \(named)"
    }
  }

  /// How long, as a test's time is told to a tenth of a second and no finer: "2.5 s", "61 s".
  static func said(_ time: Duration) -> String {
    let tenths = ((time / .seconds(1)) * 10).rounded() / 10
    return tenths == tenths.rounded() ? "\(Int(tenths)) s" : "\(tenths) s"
  }
}

/// The last line of the refusal of that end: what to do.
func saidOfSilentTests(_ silent: TestsSilent) -> String {
  let raise = "raise \"\(DescriptionKey.stopsWhenSilent.rawValue)\" in \(descriptionFile)"
  let again = "do not run it again as it is"
  switch silent.underWay.count {
  case 0:
    return
      "mend what swift test waits for, or, where its test products start slower than that, \(raise); \(again)"
  case 1:
    return
      "mend what \(silent.underWay[0].name) waits for, or, where the test needs that long, \(raise); \(again)"
  default:
    return
      "mend what one of them waits for, or, where a sound test runs alone for longer than that, \(raise); \(again)"
  }
}

/// Why a step is ended where a record of the stream that may tell of a test could not be read as the run went on: one torn, as a
/// process ended within it and another's follows on the same line or it is cut within it, not of the event's form, or too long to be
/// held and of a kind whose whole is needed, as a test's end is for its ID. A record of a case's start, which holds the case's
/// arguments, is read as far as its kind, so a long argument ends no step.
func saidOfARecordOfTheStreamNotRead(_ count: Int) -> String {
  "\(count) records of Swift Testing's event stream that may tell of a test were not read as the run went on: torn, as the "
    + "process of the tests ended within it, longer than \(EventStreamOfARun.mostBytesOfARecord) bytes, or not of the event's "
    + "form. From then whether a test ended is not known, so the step was ended rather than held to the silence of its tests: "
    + "where a test's name is that long, shorten it; where the records are of another form, Swift Testing's stream of version "
    + "\(versionOfTheEventStream) is not what it was: tell OneGate's session"
}
