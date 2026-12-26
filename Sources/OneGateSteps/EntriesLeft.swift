import Foundation

/// How many entries a check or a step may leave in the run's temporary folder with no word said of it, those of
/// `namesOfTheToolchain` not counted: a few go with the folder and are no harm, and a test that leaves its folder leaves
/// more, as it stands beside others that do.
let entriesLeftUnsaid = 100

/// How the name of an entry of the temporary folder begins and ends, by which it is told whose it is.
struct NameOfAnEntry {
  let beginning: String
  let end: String

  func isThat(of name: String) -> Bool {
    name.count >= beginning.count + end.count && name.hasPrefix(beginning) && name.hasSuffix(end)
  }
}

/// What the Swift toolchain leaves in the temporary folder at each build and test of a package, on Linux and on macOS: no
/// writer of a step can mend that, and it goes with the run's folder.
let namesOfTheToolchain = [
  // SwiftPM's and swiftc's: a folder of one call, with nothing in it but .keep-directory
  NameOfAnEntry(beginning: "TemporaryDirectory.", end: ""),
  // SwiftPM's: an empty file by which it locks a path, whose name is that path with each / a _
  NameOfAnEntry(beginning: "_", end: ".lock"),
  // swiftc's: the folder of the sources that macros made
  NameOfAnEntry(beginning: "swift-generated-sources", end: ""),
]

/// The names in a folder, counted, and how many of them begin alike, those of `namesOfTheToolchain` apart.
///
/// Nothing bounds how many beginnings there are, so `beginningsKept` are counted at a time. Where one more comes, one is
/// taken off the count of each and off its own, and those that come to none make room (Misra and Gries' way of counting). So
/// a beginning that many names have is counted wherever they stand in the folder's order, and each count is less than the
/// true one by `takenOff` at the most.
struct NamesInAFolder {
  static let beginningsKept = 1000
  /// How many beginnings a line names.
  static let beginningsSaid = 3
  static let ofAUUID = "a bare UUID"
  /// How much of a beginning a line tells, as a name may be one word of 255 bytes.
  static let charactersSaid = 40

  private(set) var count = 0
  private(set) var countOfTheToolchain = 0
  private(set) var byBeginning: [String: Int] = [:]
  private(set) var takenOff = 0

  init() {}

  init(in folder: String) throws {
    let descriptor = unsafe openUninterrupted(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard descriptor >= 0 else {
      throw Refused("\(folder) cannot be opened: \(systemsWords())")
    }
    defer { close(descriptor) }
    try eachName(inFolderOf: descriptor) { name in
      add(text(ofName: name))
      return true
    }
  }

  mutating func add(_ name: String) {
    if namesOfTheToolchain.contains(where: { $0.isThat(of: name) }) {
      countOfTheToolchain += 1
      return
    }
    count += 1
    let beginning = Self.beginning(of: name)
    if byBeginning[beginning] != nil || byBeginning.count < Self.beginningsKept {
      byBeginning[beginning, default: 0] += 1
    } else {
      takenOff += 1
      byBeginning = byBeginning.compactMapValues { $0 > 1 ? $0 - 1 : nil }
    }
  }

  /// What a program that makes many gives each: `kite-` of `kite-k3J9xQ`, up to what follows its first word.
  static func beginning(of name: String) -> String {
    if UUID(uuidString: name) != nil { return ofAUUID }
    let word = name.drop { !$0.isLetter }.drop(while: \.isLetter)
    return String(name[..<word.startIndex] + word.prefix(1))
  }

  private static func told(_ beginning: String) -> String {
    beginning == ofAUUID
      ? ofAUUID : "\(cutWithoutKeys(beginning, to: .firstCharacters(charactersSaid)).text)…"
  }

  /// What is said of the entries that came since `before`, where they are more than `entriesLeftUnsaid`.
  func saidOfThoseLeft(since before: NamesInAFolder, in folder: String) -> String? {
    let left = count - before.count
    guard left > entriesLeftUnsaid else { return nil }
    let areAllCounted = takenOff == 0 && before.takenOff == 0
    // what is surely more: as many as were taken off before may have stood there uncounted
    let most = byBeginning.map {
      (beginning: $0, more: $1 - (before.byBeginning[$0] ?? 0) - before.takenOff)
    }
    .filter { $0.more > 0 }
    .sorted { ($1.more, $0.beginning) < ($0.more, $1.beginning) }
    .prefix(Self.beginningsSaid)
    .map { "\(areAllCounted ? "" : "at least ")\($0.more) of \(Self.told($0.beginning))" }
    let notKnown =
      areAllCounted
      ? []
      : [
        "\(most.isEmpty ? "how they begin" : "and more") is not known, as the names there begin in more than "
          + "\(Self.beginningsKept) ways, too many to count each"
      ]
    let ofTheToolchain = countOfTheToolchain - before.countOfTheToolchain
    let beside =
      ofTheToolchain > 0
      ? ", beside \(ofTheToolchain) of the Swift toolchain's own, which are no fault" : ""
    return
      "left \(left) entries in the run's temporary folder \(folder)\(beside): \((most + notKnown).joined(separator: ", ")): what makes "
      + "one is to delete it"
  }
}
