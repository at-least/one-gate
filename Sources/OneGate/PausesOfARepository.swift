import Foundation

/// The file of `PausesOfARepository`, in the repository's folder under `reviewsFolderInHome`.
private let pausesFile = "pauses.json"

/// What the runs of `one-gate review waiting` on this machine know of one repository by a command that gave no end of a
/// review, or a false one: a run may end minutes after that, and the next one, which would give the same review to the same
/// entry at once, beside the one that may go on, reads it here. It is written as it changes, before the run can end, and the file
/// is gone once nothing of it holds any more.
struct PausesOfARepository: Codable, Equatable, Sendable {
  struct Kept: Codable, Equatable, Sendable {
    let what: LeftAlone.What
    /// Whether each reviewer leaves it alone, and else that one whose command it was.
    let isForAll: Bool
    let pause: Pause
  }
  var pauses: [Kept] = []
  /// The reviewers that come after the others there in Linux's reviews, by their names, until a review by each came to a
  /// known end.
  var last: [String] = []
  /// Those of macOS's reviews: nil where there are none, as in the files that were written before there were any.
  var lastOnMacOS: [String]?

  var isEmpty: Bool { pauses.isEmpty && last.isEmpty && lastOnMacOS == nil }

  static func file(of repository: String, home: String) -> String {
    "\(home)/\(reviewsFolderInHome)/\(repository)/\(pausesFile)"
  }

  /// As the file has it, and with nothing in it where there is none. One that cannot be read is refused, as a review may go on
  /// that it told of.
  init(of repository: String, home: String) throws {
    let file = Self.file(of: repository, home: home)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    do {
      guard let its = try bytesIfThere(ofFile: file) else {
        self.init()
        return
      }
      self = try decoder.decode(Self.self, from: its)
    } catch {
      throw Refused(
        "\(file), which says until when what of \(repository) is given to which reviewer no more, cannot be read: \(systemsWords(of: error)); so "
          + "nothing of \(repository) is begun, as a review of it may go on: look whether one does on the machines that make "
          + "them, and once none does, delete the file: \(typedInAShell(["rm", file]))")
    }
  }

  init(pauses: [Kept] = [], last: [String] = [], lastOnMacOS: [String] = []) {
    (self.pauses, self.last) = (pauses, last)
    self.lastOnMacOS = lastOnMacOS.isEmpty ? nil : lastOnMacOS
  }

  /// Written whole or not at all; with nothing in it the file is deleted, where one is there still.
  func write(of repository: String, home: String) throws {
    let file = Self.file(of: repository, home: home)
    if isEmpty { return try Self.delete(file, of: repository) }
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      try FileManager.default.createDirectory(
        atPath: folderHolding(file), withIntermediateDirectories: true)
      try encoder.encode(self).write(to: URL(fileURLWithPath: file), options: .atomic)
    } catch {
      throw Refused(
        "\(file) could not be written, so the next run does not know until when what of \(repository) is given to which "
          + "reviewer no more, and may begin a review beside one that goes on: \(error)")
    }
  }

  private static func delete(_ file: String, of repository: String) throws {
    guard unsafe unlink(file) != 0, ![ENOENT, ENOTDIR].contains(errno) else { return }
    throw Refused(
      "\(file) could not be deleted: \(systemsWords()): nothing that it says of \(repository) holds any more, and the next run "
        + "still goes by what it says, so it may leave alone what is due, or give it to another reviewer first: mend what the system "
        + "names, as the rights of the folder that holds the file, then delete it: \(typedInAShell(["rm", file]))"
    )
  }
}

extension LeftAlone.What: Codable {
  private static let ofAPlan = "plan "

  /// `everything`, `ranges and parts`, `ranges and parts macos` or `plan <commit>`: the first two are Linux's, whose names are
  /// those of the files that were written before macOS had reviews of its own.
  var written: String {
    switch self {
    case .everythingOnLinux: "everything"
    case .rangesAndParts(.linux): "ranges and parts"
    case .rangesAndParts(.macOS): "ranges and parts \(GateSystem.macOS.reviewName)"
    case .plan(let commit): Self.ofAPlan + commit
    }
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let word = try container.decode(String.self)
    let known = [Self.everythingOnLinux] + GateSystem.allCases.map(Self.rangesAndParts)
    if let known = known.first(where: { $0.written == word }) {
      self = known
      return
    }
    guard word.hasPrefix(Self.ofAPlan), word.count > Self.ofAPlan.count else {
      throw DecodingError.dataCorruptedError(
        in: container, debugDescription: "\(word) is no name of what is left alone")
    }
    self = .plan(String(word.dropFirst(Self.ofAPlan.count)))
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(written)
  }
}
