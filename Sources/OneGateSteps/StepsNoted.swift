import Foundation

/// One test step of a run whose programs' opened files are written down, or one check that has `"reads"`, by the
/// machine's clock.
package struct StepRan: Codable, Equatable {
  package let part: String
  package let step: String
  package let isACheck: Bool
  /// Nil for a step that declares none and always runs.
  package let reads: [String]?
  package let began: Double
  package let ended: Double
}

/// Where a run under strace notes when each of its steps ran. It reads and writes no record: a program may end
/// otherwise when it is traced, so the run is no pass and no failure.
package final class StepsNoted: Sendable {
  private let file: String

  package init(file: String) {
    self.file = file
  }

  func note(_ ran: StepRan) throws {
    try append(String(decoding: try JSONEncoder().encode(ran), as: UTF8.self), to: file)
  }

  package static func read(_ file: String) throws -> [StepRan] {
    try bytes(ofFile: file).split(separator: UInt8(ascii: "\n")).map {
      try JSONDecoder().decode(StepRan.self, from: $0)
    }
  }
}
