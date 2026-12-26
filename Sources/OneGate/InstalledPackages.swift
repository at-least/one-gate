import Foundation

/// Runs `install`, which makes `folder`, where there was none. One that does not end whole leaves it half made, and the
/// next run would take that for the writer's own: it is deleted, and said as `named`.
func installingWhole(
  _ folder: String, named: String, say: (Line) -> Void = say, _ install: () throws -> Void
) throws {
  do { try install() } catch let failed {
    guard FileManager.default.fileExists(atPath: folder) else { throw failed }
    let unfinished = "\(named), whose install did not finish"
    do { try FileManager.default.removeItem(atPath: folder) } catch {
      tellOfTheEnd(left: "\(unfinished): \(error)")
      throw Refused("\(failed)\n\(unfinished), cannot be deleted: delete it: \(error)")
    }
    tellOfTheEnd(deleted: unfinished)
    if interruptingSignal == nil { say(.passed("gate: deleted \(unfinished)")) }
    throw failed
  }
}
