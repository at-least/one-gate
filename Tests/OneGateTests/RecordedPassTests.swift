import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let unit = Part("unit") { (steps) throws(PartStopped) in
  try steps.step("a", reads: ["a"]) {}
}
private let android = Part("android") { (steps) throws(PartStopped) in
  try steps.step("b", reads: ["a"]) {}
}

/// `work` in a repository every part of which passed in a run of all.
private func passed(_ parts: [Part], _ work: (String) throws -> Void) throws {
  try inRepository(["a": "a"]) { folder in
    try #require(runGate(parts, repository: folder, run: .all) { _ in } == 0)
    try work(folder)
  }
}

/// What a release asks: a pass of every part, and no pass of fewer.
@Test func aPassIsOfThePartsThatRanTogetherAndOfNoFewer() throws {
  try passed([unit, android]) { repository in
    let whole = try recordedPass(of: [unit.name, android.name], repository: repository)
    #expect(whole?.leftToTheOtherSystem == [])
    #expect(try recordedPass(of: [unit.name], repository: repository) == nil)
  }
}

/// On Linux a whole run is in a container, whose Swift is its image's and may be another than the machine's. A Mac's run
/// is of the machine's own, so a pass of another Swift there is an older one's.
@Test func aPassOfAnotherSwiftCountsWhereAWholeRunIsInAContainer() throws {
  try passed([unit]) { folder in
    let repository = try Repository(holding: folder)
    let record = try repository.recordFile(of: try repository.writeTree().id)
    let kept = try String(contentsOfFile: record, encoding: .utf8)
    /// The pass that is read where the record says `text`, one thing of what the run wrote changed.
    func pass(_ text: String) throws -> RecordedPass? {
      try #require(text != kept, "nothing of the record was changed: \(kept)")
      try text.write(toFile: record, atomically: true, encoding: .utf8)
      return try recordedPass(of: [unit.name], repository: folder)
    }
    let ofAnotherSwift = kept.replacing(#/Swift [^,]+/#, with: "Swift 0.1")
    let counted = try pass(ofAnotherSwift)
    #expect((counted != nil) == (GateSystem.current == .linux), "\(ofAnotherSwift)")
    #expect(
      counted.map { $0.on.contains(", Swift 0.1, OneGate ") } != false, "\(ofAnotherSwift)")
    // of this Swift and of another program, which counts on no system
    let ofAnotherProgram = kept.replacing(#/\([0-9a-f]{12}\)/#, with: "(000000000000)")
    #expect(try pass(ofAnotherProgram) == nil, "\(ofAnotherProgram)")
  }
}

/// Else a release asked on Linux would take the app, which only macOS runs, as passed.
@Test func aPassNamesThePartOrTheStepItLeftToTheOtherSystem() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let app = Part("app", on: other) { _ in }
  let site = Part("site") { (steps) throws(PartStopped) in try steps.step("screens", on: other) {} }
  for (parts, left) in [([unit, app], ["app"]), ([unit, site, app], ["site/screens", "app"])] {
    try passed(parts) { repository in
      let pass = try recordedPass(of: parts.map(\.name), repository: repository)
      #expect(pass?.leftToTheOtherSystem == left)
    }
  }
}
