import Foundation

/// Where a gate stopped that did not run its parts to a pass, as it says it itself, in a file the program that started it named: all a gate
/// prints holds lines of its steps' programs and of the files it refuses too, and one of those may read like its own.
enum WhereAGateStopped: Codable, Equatable {
  /// At a look before its first part, which is under way or refused the files.
  case look(LookBeforeTheParts)
  /// At the checks and the steps it names, each as its last line has them: `failed at src/unit`, `stopped at src/build`.
  /// `needARunOfAll` is said where a step did what a run of those steps by `one-gate test` need not show again: it failed
  /// for a file it ships, though its program passed, or left a folder that cannot be removed, though it passed itself.
  /// `isOfAnothersCrash` is said where each of them failed as another repository's test program crashed on the Mac while its
  /// UI tests ran, or as it rests on one that did: nothing of the commit.
  case parts([String], needARunOfAll: Bool = false, isOfAnothersCrash: Bool = false)
  /// After its last part, with no check and no step that failed, for what its steps did.
  case afterItsLastPart(StopAfterTheParts)
  /// Before its first part, with 0 and nothing run, as a pass of every step for the same files is recorded.
  case atARecordedPass
  /// After it recorded its own pass: what ended it later, as it cleaned up or noted the pass, says nothing of the steps.
  case onceItsPassWasRecorded
  /// At none of these: it passed, or ended by an error of its own.
  case nowhereItNames

  /// Writes it for the program that started this gate, where that named a file, and else nothing.
  func writeForTheStarter() throws {
    guard let file = environmentOfTheGate[whereItStoppedVariable] else { return }
    try write(to: file)
  }

  /// What this gate wrote last.
  fileprivate static func toldTheStarter() throws -> WhereAGateStopped {
    try environmentOfTheGate[whereItStoppedVariable].map(read(from:)) ?? .nowhereItNames
  }

  /// In a folder made where it is not there, as a step of a container's may have deleted it with the home folder's rest.
  func write(to file: String) throws {
    try FileManager.default.createDirectory(
      atPath: folderHolding(file), withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: URL(fileURLWithPath: file), options: .atomic)
  }

  /// What a gate that has ended wrote; one that ended before it wrote anything stopped nowhere it names.
  static func read(from file: String) throws -> Self {
    guard FileManager.default.fileExists(atPath: file) else { return .nowhereItNames }
    let data = try bytes(ofFile: file)
    do {
      return try JSONDecoder().decode(Self.self, from: data)
    } catch {
      throw Refused(
        "\(file) does not say where a gate of OneGate \(oneGateVersion) stopped, and that gate alone writes it: look for a "
          + "step that writes over it or a gate of another version (one-gate --version) that ran in its place, as no fix is known. "
          + "It holds: \(cutWithoutKeys(String(decoding: data, as: UTF8.self), to: .firstCharacters(300)).text)"
      )
    }
  }

  /// `failed at src/unit`; nil where it names no check and no step.
  var steps: String? {
    guard case .parts(let ends, _, _) = self else { return nil }
    return ends.joined(separator: "; ")
  }

  /// As `parts` has it.
  var needsARunOfAll: Bool {
    if case .parts(_, needARunOfAll: true, _) = self { true } else { false }
  }

  /// As `parts` has it.
  var isOfAnothersCrash: Bool {
    if case .parts(_, _, isOfAnothersCrash: true) = self { true } else { false }
  }

  /// Whether every step had passed for the files, by the gate's own pass or one it found.
  var isAtAPass: Bool { self == .atARecordedPass || self == .onceItsPassWasRecorded }

  /// The checks that failed, each as `<part>/<check>`, none where a step did or a look refused the files.
  var checksThatEndedIt: [String] {
    guard case .parts(let ends, _, _) = self else { return [] }
    return named(in: ends.filter { $0.hasPrefix("\(stoppedAt) ") }, after: stoppedAt)
  }

  private func named(in ends: [String], after beginning: String) -> [String] {
    ends.flatMap { $0.dropFirst(beginning.count).split(separator: " ").map(String.init) }
  }

  /// What a second try of the gate is to run: the steps that failed, and nil for every step. After a check that failed
  /// some steps did not run, and a gate that named no step may have run none.
  var stepsToRunAgain: [String]? {
    let begins = "\(failedAt) "
    guard case .parts(let ends, needARunOfAll: false, _) = self, !ends.isEmpty,
      ends.allSatisfy({ $0.hasPrefix(begins) })
    else { return nil }
    return named(in: ends, after: failedAt)
  }
}

/// What the steps did that a gate says no pass for once its last part has ended, though each of them passed: a fault of the
/// commit's, met at every run. By the words a note of the commit says it with: OneGate's own, with no path, as the
/// readers of a public repository are not to be told what a machine's folders are named.
enum StopAfterTheParts: String, CaseIterable, Codable {
  /// The pass is then recorded for no tree, and the run ends with 0 all the same: in a container it is no pass, as the
  /// gate outside finds none recorded, and elsewhere none is noted.
  case filesChanged = "files of the checkout changed while the steps ran"
  case shippedFilesChanged = "a file a step ships was written or deleted after its part had ended"
  case folderLeft = "a step left a folder that cannot be removed"

  /// How the gate ended, as its note and its last line say it.
  var said: String { "stopped at the end, after its last part, as \(rawValue)" }
}

/// Runs what a gate does for itself once its parts have ended with `status`: an error there is its own, though the parts
/// passed with files changed as they ran (`StopAfterTheParts.filesChanged`), which a run that ended with 0 has written.
/// That a pass is recorded stays said.
func afterTheParts<Made>(endedWith status: Int32, _ work: () throws -> Made) throws -> Made {
  do {
    return try work()
  } catch {
    if status == 0, try !WhereAGateStopped.toldTheStarter().isAtAPass {
      try WhereAGateStopped.nowhereItNames.writeForTheStarter()
    }
    throw error
  }
}

/// Runs a look, which stays where the gate stopped where it refuses.
func looking<Made>(at look: LookBeforeTheParts, _ work: () throws -> Made) throws -> Made {
  try WhereAGateStopped.look(look).writeForTheStarter()
  let made = try work()
  try WhereAGateStopped.nowhereItNames.writeForTheStarter()
  return made
}
