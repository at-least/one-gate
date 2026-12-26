import Foundation

/// The bytes of a report of a crash that are read: some hundred times what one of a process of tests holds, which was
/// some 36 kB at the most on macOS 27.3.1. One that is longer "cannot be read".
let bytesOfAReportRead = 4 << 20

/// What macOS wrote of one crash.
struct CrashReport {
  /// A program, library or bundle the process had loaded.
  struct Image: Decodable {
    let name: String?
    let path: String?
    let uuid: String?
  }

  /// How what is said of a crash begins where its reports do not tell whose it was.
  static let whoseIsNotKnown = "it is not known whose crash it was"

  let path: String
  let process: String
  /// When the process crashed, nil where the report does not say it as macOS 27.3.1 does.
  let captured: Date?
  /// What the thread that crashed stood in.
  let symbols: Set<String>
  let images: [Image]

  /// Those that stand in no folder of the system's or of Xcode, but for the process's own program: of a process that runs
  /// tests, what holds them, and the copies an app has of Xcode's libraries.
  var programs: [Image] {
    images.filter { image in
      guard let path = image.path, image.name != process else { return false }
      return !["/System/", "/usr/lib/", "/Library/", "/Applications/"].contains(
        where: path.hasPrefix)
    }
  }

  /// Nil of a report that tells of no crash, as one of the memory's end, and of one put away meanwhile.
  init?(readFrom path: String) throws {
    let text: Data
    do {
      let file = try fileHandle(toRead: path)
      defer { try? file.close() }
      text = try file.read(upToCount: bytesOfAReportRead + 1) ?? Data()
    } catch {
      if !FileManager.default.fileExists(atPath: path) { return nil }
      throw Refused("\(path) cannot be read: \(systemsWords(of: error))")
    }
    do {
      if text.count > bytesOfAReportRead {
        throw Refused("it holds more than \(bytesOfAReportRead) bytes, and no more of one is read")
      }
      try self.init(text, at: path)
    } catch {
      throw Refused("\(path) cannot be read: \(error)")
    }
  }

  /// `text` is a line of what the report is and then the report, each a JSON of its own.
  private init?(_ text: Data, at path: String) throws {
    struct Head: Decodable {
      let type: String?
      enum CodingKeys: String, CodingKey { case type = "bug_type" }
    }
    struct Body: Decodable {
      struct Thread: Decodable {
        struct Frame: Decodable { let symbol: String? }
        let frames: [Frame]?
      }
      let captureTime: String?
      let procName: String
      let faultingThread: Int?
      let threads: [Thread]?
      let usedImages: [Image]
    }
    guard let line = text.firstIndex(of: UInt8(ascii: "\n")) else {
      throw Refused("it holds one line, and a report of a crash has its JSON after the first")
    }
    // what macOS numbers a crash, and no other thing it reports
    if let type = try JSONDecoder().decode(Head.self, from: Data(text[..<line])).type, type != "309"
    {
      return nil
    }
    let body = try JSONDecoder().decode(Body.self, from: Data(text[line...]))
    let threads = body.threads ?? []
    let crashed = body.faultingThread.flatMap { threads.indices.contains($0) ? threads[$0] : nil }
    self.path = path
    process = body.procName
    captured = body.captureTime.flatMap(date(ofACrash:))
    symbols = Set((crashed?.frames ?? []).compactMap(\.symbol))
    images = body.usedImages
  }
}

/// The time a report gives its crash, as "2026-12-24 20:55:57.7533 +0800", or macOS's log one of its lines, with no space
/// before the zone.
func date(ofACrash text: String) -> Date? {
  guard
    let said = text.wholeMatch(
      of: /(\d{4}-\d\d-\d\d) (\d\d:\d\d:\d\d)(\.\d+)? ?([+-]\d\d)(\d\d)/),
    let second = try? Date(
      "\(said.output.1)T\(said.output.2)\(said.output.4):\(said.output.5)", strategy: .iso8601)
  else { return nil }
  return second.addingTimeInterval(said.output.3.flatMap { Double("0\($0)") } ?? 0)
}
