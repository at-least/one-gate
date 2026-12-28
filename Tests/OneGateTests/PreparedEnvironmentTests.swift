import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// The library words the refusal of a start, by a program's first twelve words.
@Test func aGitThatCannotBeStartedIsNamedByItsOwnWords() throws {
  let refused = #expect(throws: Refused.self) {
    try answer(git(["rev-parse", "HEAD"]), environment: .only(["PATH": "/nowhere"]))
  }
  let said = try #require(refused).description
  #expect(said.hasPrefix("cannot start git --no-replace-objects rev-parse HEAD: "), "\(said)")
}

@Test func preparedEnvironmentUnsetsWhatChangesGitsAnswersAndAddsSwiftlyOnlyWhenNoSwiftIsFound()
  throws
{
  try inFolder { folder in
    let existingBin = "\(folder)/existing"
    let swiftlyBin = "\(folder)/home/\(swiftlyBinInHome)"
    try FileManager.default.createDirectory(atPath: existingBin, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(atPath: swiftlyBin, withIntermediateDirectories: true)
    for bin in [existingBin, swiftlyBin] {
      try #require(
        FileManager.default.createFile(atPath: "\(bin)/swift", contents: Data("#!/bin/sh\n".utf8)))
      try makeExecutable("\(bin)/swift")
    }

    var hookEnvironment: [String: String] = ["PATH": existingBin, "KEEP": "yes"]
    for variable in gitVariablesThatChangeItsAnswers {
      hookEnvironment[variable] = "/other"
    }
    let withSwift = preparedEnvironment(
      hookEnvironment, home: "\(folder)/home", currentDirectory: folder)
    for variable in gitVariablesThatChangeItsAnswers {
      #expect(withSwift.environment[variable] == nil)
    }
    #expect(withSwift.environment["KEEP"] == "yes")
    #expect(withSwift.environment["PATH"] == existingBin)
    #expect(withSwift.swift == "\(existingBin)/swift")

    let withoutSwift = preparedEnvironment(
      ["PATH": "\(folder)/empty"], home: "\(folder)/home", currentDirectory: folder)
    #expect(withoutSwift.environment["PATH"] == "\(swiftlyBin):\(folder)/empty")
    #expect(withoutSwift.swift == "\(swiftlyBin)/swift")

    let emptyPath = preparedEnvironment(
      ["PATH": ""], home: "\(folder)/home", currentDirectory: folder)
    #expect(emptyPath.environment["PATH"] == swiftlyBin)
    #expect(emptyPath.swift == "\(swiftlyBin)/swift")

    // where the system keeps a swift among its own programs, as macOS does, swiftly's is not needed
    let noPath = preparedEnvironment([:], home: "\(folder)/home", currentDirectory: folder)
    let systemsOwn = findExecutable("swift", on: pathWhereNoneIsSet, in: folder)
    #expect(
      noPath.environment["PATH"]
        == (systemsOwn == nil ? "\(swiftlyBin):" : "") + pathWhereNoneIsSet)
    #expect(noPath.swift == systemsOwn ?? "\(swiftlyBin)/swift")

    // a directory or non-executable file named swift on PATH is skipped so swiftly is tried
    let notExecutable = "\(folder)/not-executable"
    let directory = "\(folder)/directory"
    try FileManager.default.createDirectory(
      atPath: notExecutable, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      atPath: "\(directory)/swift", withIntermediateDirectories: true)
    try #require(
      FileManager.default.createFile(
        atPath: "\(notExecutable)/swift", contents: Data("#!/bin/sh\n".utf8),
        attributes: [.posixPermissions: 0o644]))
    let skipped = preparedEnvironment(
      ["PATH": "\(notExecutable):\(directory)"], home: "\(folder)/home", currentDirectory: folder)
    #expect(skipped.swift == "\(swiftlyBin)/swift")

    let missingEverywhere = preparedEnvironment(
      ["PATH": "\(folder)/empty"], home: "\(folder)/other-home", currentDirectory: folder)
    #expect(missingEverywhere.swift == nil)
  }
}
