import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

/// The name `text` in `folder`.
private func name(_ text: String, in folder: borrowing OpenedFolder) throws -> OpenedFolder.Name {
  let names = try folder.names(atMost: 10)
  return try #require(names?.first { $0.text == text })
}

/// What stands in a place is judged by what was opened there and never by a look before that: a link that came in a file's or a
/// folder's place since its name was read gives nothing of what it names.
@Test func aLinkThatCameInAFilesPlaceIsNotFollowed() throws {
  try inFolder { folder in
    try write(
      [
        "outside/secret": "of the machine\n", "found/a": "a\n", "found/1/proof": "p\n",
        "found/still": "s\n",
      ], in: folder)
    let found = try OpenedFolder(at: "\(folder)/found")
    let (file, inner) = (try name("a", in: found), try name("1", in: found))
    let kinds = [try found.kind(of: file), try found.kind(of: inner)]
    #expect(kinds == [.file, .folder])
    for (path, to) in [("a", "../outside/secret"), ("1", "../outside")] {
      try FileManager.default.removeItem(atPath: "\(folder)/found/\(path)")
      try FileManager.default.createSymbolicLink(
        atPath: "\(folder)/found/\(path)", withDestinationPath: to)
    }
    let kind = try found.kind(of: file)
    #expect(kind == .another)
    if try found.file(file) != nil { Issue.record("a link was opened as a file") }
    if try found.folder(inner) != nil { Issue.record("a link was opened as a folder") }
    guard let still = try found.file(name("still", in: found)) else {
      throw Refused("a regular file was not opened")
    }
    let bytes = try still.bytes(atMost: 2)
    #expect(bytes == Data("s\n".utf8))
  }
}

/// The folder itself is no link either, and one that is moved while it is open is read where it went.
@Test func theFolderItselfIsOpenedWithNoLinkFollowed() throws {
  try inFolder { folder in
    try write(["real/a": "a\n"], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/link", withDestinationPath: "real")
    #expect(throws: NotRead.self) { _ = try OpenedFolder(at: "\(folder)/link") }
    let real = try OpenedFolder(at: "\(folder)/real")
    try FileManager.default.moveItem(atPath: "\(folder)/real", toPath: "\(folder)/moved")
    try write(["real/a": "another\n"], in: folder)
    guard let file = try real.file(name("a", in: real)) else {
      throw Refused("a regular file was not opened")
    }
    let bytes = try file.bytes(atMost: 100)
    #expect(bytes == Data("a\n".utf8))
  }
}

/// A pipe with nobody who writes to it is no file, and holds nothing back: that `file` answers is what is held. One that waited
/// for a writer would hang the run, which the step's own bound ends, naming this test as begun and not ended. It has no limit
/// of time of its own, which would count its wait for a turn too and end no call that blocks.
@Test func aPipeIsNoFileAndIsNotWaitedFor() throws {
  try inFolder { folder in
    _ = try answer(["mkfifo", "\(folder)/pipe"])
    let its = try OpenedFolder(at: folder)
    let pipe = try name("pipe", in: its)
    let kind = try its.kind(of: pipe)
    #expect(kind == .another)
    if try its.file(pipe) != nil { Issue.record("a pipe was opened as a file") }
  }
}

@Test func aFileIsReadToItsBoundAndKeepsWhetherItIsAProgram() throws {
  try inFolder { folder in
    try write(["run.sh": "12345", "text": ""], in: folder)
    try makeExecutable("\(folder)/run.sh")
    let its = try OpenedFolder(at: folder)
    guard let program = try its.file(name("run.sh", in: its)),
      let text = try its.file(name("text", in: its))
    else { throw Refused("a regular file was not opened") }
    let (ofTheProgram, ofTheText) = (program.isAProgram, text.isAProgram)
    #expect(ofTheProgram)
    #expect(!ofTheText)
    let size = program.size
    #expect(size == 5)
    let bytes = try program.bytes(atMost: 4)
    #expect(bytes == nil)
  }
}
