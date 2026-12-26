import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A test makes a socket in its temporary folder, and the system takes no longer path for one. macOS's temporary folder is
/// `/var/folders/<2>/<30>/T`.
@Test func aSocketsPathHasRoomBelowTheFolderOfARun() {
  #if os(macOS)
    let (machines, bytes, left) = (String(repeating: "t", count: 48), 103, 44)
  #else
    let (machines, bytes, left) = ("/tmp", 107, 92)
  #endif
  #expect(FolderOfTheRun.bytesOfASocketsPath == bytes)
  #expect(bytes - "\(machines)/\(FolderOfTheRun.newName())/".utf8.count == left)
}

@Test func aRunsNameIsToldFromEveryOther() {
  let name = FolderOfTheRun.newName()
  #expect(FolderOfTheRun.isAName(name))
  for other in ["", "og", "og-", "og-abcde", "og-abcdefg", "og-abc.ef", "og+abcdef", "x\(name)"] {
    #expect(!FolderOfTheRun.isAName(other), "\(other)")
  }
}

/// A program puts its temporary folder's path into an extended regular expression, a web form's text or a shell's words.
@Test func aRunsNameIsReadAsItIsWhereverItIsWritten() throws {
  let name = FolderOfTheRun.newName()
  #expect(name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }, "\(name)")
  #expect(try name.wholeMatch(of: Regex(name)) != nil, "\(name)")
}

@Test func theMachinesFolderIsToldFromTheFolderOfTheRunAround() {
  let run = "/tmp/\(FolderOfTheRun.newName())"
  for (own, machines) in [
    ("/tmp", "/tmp"), (run, "/tmp"), ("\(run)/own", "\(run)/own"), ("/tmp/og", "/tmp/og"),
  ] {
    #expect(FolderOfTheRun.machinesFolder(whereItsOwnIs: own) == machines, "\(own)")
  }
}

private func isThere(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

/// A run on macOS has one in the user's cache folder too. The file of a run that ended says both, and neither goes for a
/// folder that another made in its place, which is told of.
@Test func theFoldersOfARunInTwoPlacesGoTogether() throws {
  try inFolder { folder in
    let places = PlacesOfARun(temporary: "\(folder)/T", cache: "\(folder)/C")
    for place in places.all {
      try FileManager.default.createDirectory(atPath: place, withIntermediateDirectories: false)
    }
    let files = try FilesOfTheRuns(in: places)
    defer { close(files.descriptor) }
    let (goesOn, ended, replaced) = (
      try files.newFolder(), try files.newFolder(), try files.newFolder()
    )
    defer { close(goesOn.lock) }
    for run in [goesOn, ended, replaced] {
      #expect(run.folders.all.map(\.path) == places.all.map { "\($0)/\(run.name)" })
      for one in run.folders.all { try write(["made/a": "a"], in: one.path) }
    }
    let another = "\(folder)/C/\(replaced.name)"
    try FileManager.default.moveItem(atPath: another, toPath: "\(folder)/its-own")
    try write(["others": "a"], in: another)
    for run in [ended, replaced] {
      // a program that another test starts meanwhile has a copy of the descriptor until it is itself
      #expect(flock(run.lock, LOCK_UN) == 0)
      close(run.lock)
    }
    var said: [String] = []
    files.removeFoldersOfEndedRuns { said.append($0) }
    #expect(said.last?.contains("removed 1 temporary folder of") == true, "\(said)")
    #expect(said.contains { $0.contains("left \(another), which is another folder ") }, "\(said)")
    #expect(isThere("\(another)/others"))
    for place in places.all {
      #expect(isThere("\(place)/\(goesOn.name)/made/a"))
      #expect(!isThere("\(place)/\(ended.name)"))
    }
    #expect(!isThere("\(folder)/T/\(replaced.name)"))
    #expect(
      try Set(FileManager.default.contentsOfDirectory(atPath: files.path))
        == [goesOn.name, replaced.name], "the file stays by which the other folder is told of")
  }
}

/// What macOS guards is told once, and a subcommand that has nowhere to tell it did not: the next gate does. Here what a
/// removal on macOS answers is given, as no other system guards anything.
@Test func whatMacOSGuardsIsNotedAsToldWhereItWasToldAlone() throws {
  try inFolder { folder in
    let files = try FilesOfTheRuns(in: PlacesOfARun(temporary: "\(folder)/T", cache: nil))
    defer { close(files.descriptor) }
    func isNotedAsTold(_ say: ((String) -> Void)?) throws -> Bool {
      let its = try files.newFolder()
      defer { close(its.lock) }
      tell(of: .success(.guarded("it is guarded")), its, of: files, say: say)
      let noted = try String(contentsOfFile: "\(files.path)/\(its.name)", encoding: .utf8)
      return noted.hasSuffix("\ntold\n")
    }
    var said: [String] = []
    #expect(try isNotedAsTold { said.append($0) })
    try #require(said.count == 1, "\(said)")
    #expect(said[0].contains(": it is guarded: this is told once"), "\(said)")
    #expect(try !isNotedAsTold(nil))
  }
}

/// The system makes the one in the cache folder again for the next program that asks, and the run would leave that. The
/// step that removed it fails, and the next is refused by its name.
@Test(arguments: [false, true])
func aStepThatRemovesTheRunsCacheFolderAloneFails(isMadeAgain: Bool) throws {
  try inRepository(["a": "1"]) { repository in
    let places = PlacesOfARun(temporary: "\(repository)/../T", cache: "\(repository)/../C")
    for place in places.all {
      try FileManager.default.createDirectory(atPath: place, withIntermediateDirectories: false)
    }
    let files = try FilesOfTheRuns(in: places)
    defer { close(files.descriptor) }
    let its = try files.newFolder()
    defer { close(its.lock) }
    let cache = "\(repository)/../C/\(its.name)"
    let part = Part("app") { (steps) throws(PartStopped) in
      try steps.step("tidies") {
        // moved and not deleted, as the system may give a new folder the inode of one that is gone
        try FileManager.default.moveItem(atPath: cache, toPath: "\(repository)/../removed")
        if isMadeAgain {
          try FileManager.default.createDirectory(atPath: cache, withIntermediateDirectories: false)
        }
      }
      try steps.step("next") { Issue.record("it ran") }
    }
    var said: [String] = []
    let status = FolderOfTheRun.$current.withValue(its.folders) {
      runGate([part], repository: repository, run: .all) { line in
        if case .failed(let text) = line { said.append(text) }
      }
    }
    #expect(status == 1)
    let gone =
      "is gone after app/tidies, and is not made again: let a step remove what it made there"
    #expect(said.contains { $0.hasPrefix("app: tidies failed") && $0.contains(gone) }, "\(said)")
    #expect(said.contains { $0.hasPrefix("app: next failed") && $0.contains(gone) }, "\(said)")
  }
}

/// Both answers go by one name, so a run takes no name that another program has in either place.
@Test func aRunThatCannotMakeOneOfItsFoldersLeavesNone() throws {
  try inFolder { folder in
    try write(["T/a": "a"], in: folder)
    let files = try FilesOfTheRuns(
      in: PlacesOfARun(temporary: "\(folder)/T", cache: "\(folder)/none"))
    defer { close(files.descriptor) }
    let refused = #expect(throws: Refused.self) { try files.newFolder() }
    #expect(refused?.description.contains("\(folder)/none/og-") == true, "\(refused)")
    let left = try FileManager.default.subpathsOfDirectory(atPath: "\(folder)/T").sorted()
    #expect(left == ["a", FolderOfTheRun.nameOfTheFiles])
  }
}
