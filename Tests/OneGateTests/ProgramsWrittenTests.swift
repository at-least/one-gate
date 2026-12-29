import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func found(in body: String, of file: String = "Tests/ATests/a.swift") -> [String] {
  swiftFindings(
    in: "func f(program: URL, other: String, folder: String) throws {\n\(body)\n}\n", of: file,
    builtOnMacOS: false, by: [.programWrittenByAChild])
}

private let mode = "try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath:"

@Test(arguments: [
  ("try data.write(to: program)\n\(mode) program.path)", "program.path"),
  ("try data.write(to: program, options: .atomic)\n\(mode) program.path())", "program.path()"),
  ("try text.write(toFile: other, atomically: true, encoding: .utf8)\n\(mode) other)", "other"),
  (
    "try text.write(to: URL(fileURLWithPath: other), atomically: false, encoding: .utf8)\n\(mode) other)",
    "other"
  ),
  ("try data.write(to: URL(filePath: other))\nchmod(other, 0o700)", "other"),
  (
    "try data.write(to: program)\nunsafe Glibc.chmod(program.path(percentEncoded: false), 0o100)",
    "program.path(percentEncoded: false)"
  ),
  ("FileManager.default.createFile(atPath: other, contents: data)\n\(mode) other)", "other"),
  (
    "FileManager.default.createFile(\natPath: other, contents: data, attributes: [.posixPermissions: 0o755])",
    "other"
  ),
  (
    "try all.forEach { _ in\ntry data.write(to: program)\n}\nfor _ in all {\n\(mode) program.path)\n}",
    "program.path"
  ),
])
func aProgramThatTheTestsProcessWritesIsFound(body: String, path: String) {
  let found = found(in: body)
  #expect(found.count == 1, "\(found)")
  #expect(
    found.first?.contains("\"Text file busy\") [program-written-by-a-child]\n  fix: ") == true)
  #expect(found.first?.contains("\(path) + \".text\", \(path)] by what") == true, "\(found)")
}

@Test func theFindingSaysWhereTheFileIsWrittenAndHowItIsMended() {
  #expect(
    found(in: "try data.write(to: program)\nprint(1)\n\(mode) program.path)") == [
      "Tests/ATests/a.swift:2: this process writes program, and line 4 gives it the mode 0o755, by which it is run: a "
        + "child that another test starts meanwhile may have the file open for writing still, and Linux starts no such "
        + "file (\"Text file busy\") [program-written-by-a-child]\n  fix: have another process write the program: write "
        + "the text to program.path + \".text\" with no mode, then run [\"install\", \"-m\", \"755\", program.path + "
        + "\".text\", program.path] by what this file runs a program with, and go on once it has ended, with no change of "
        + "the mode after it; where the repository has a helper that does this, call it instead; the text stays beside the program, so where the test lists or compares that folder it "
        + "is written to another one; a file that nothing starts is written with no text, which is not found"
    ])
}

private let aTest = "Tests/ATests/a.swift"

/// Each beside the form that is one change away from it and is found, which shows what lets it stand.

@Test(arguments: [
  // a folder whose mode is changed
  (
    "try FileManager.default.createDirectory(atPath: other, withIntermediateDirectories: true)\n\(mode) other)",
    "try data.write(toFile: other)\n\(mode) other)",
    aTest
  ),
  (
    "try data.write(toFile: other)\nchmod(other, 0o600)",
    "try data.write(toFile: other)\nchmod(other, 0o700)",
    aTest
  ),
  // another file's mode
  (
    "try data.write(toFile: other)\n\(mode) folder)",
    "try data.write(toFile: other)\n\(mode) other)",
    aTest
  ),
  (
    "try data.write(to: program)\n\(mode) URL(filePath: \"run\", relativeTo: program).path)",
    "try data.write(to: program)\n\(mode) URL(filePath: program.path).path)",
    aTest
  ),
  // a file that a child wrote
  (
    "try run([\"install\", folder, other])\n\(mode) other)",
    "try data.write(toFile: other)\n\(mode) other)",
    aTest
  ),
  (
    "try run([\"cp\", folder, other])\nchmod(other, 0o755)",
    "try data.write(toFile: other)\nchmod(other, 0o755)",
    aTest
  ),
  // what is not seen
  (
    "try data.write(toFile: other)\nfunc g() { chmod(other, 0o755) }",
    "try data.write(toFile: other)\nlet g = { chmod(other, 0o755) }",
    aTest
  ),
  (
    "try data.write(toFile: other)\nchmod(other, mode)",
    "try data.write(toFile: other)\nchmod(other, 493)",
    aTest
  ),
  (
    "chmod(other, 0o755)\ntry data.write(toFile: other)",
    "try data.write(toFile: other)\nchmod(other, 0o7_55)",
    aTest
  ),
  // the mode that counts is the next one given: a file closed, and opened again to be deleted
  (
    "try data.write(toFile: other)\nchmod(other, 0)\nchmod(other, 0o700)",
    "try data.write(toFile: other)\nchmod(other, 0o700)\nchmod(other, 0)",
    aTest
  ),
  (
    "try data.write(toFile: other)\nchmod(other, mode)\nchmod(other, 0o700)",
    "try data.write(toFile: other)\nchmod(other, 0o700)\nchmod(other, mode)",
    aTest
  ),
  // a deferred mode is given last, wherever its `defer` is written
  (
    "try data.write(toFile: other)\ndefer { chmod(other, 0o700) }\nchmod(other, 0)",
    "try data.write(toFile: other)\ndefer { chmod(other, 0o700) }\nprint(other)",
    aTest
  ),
  // two branches of which one alone runs
  (
    "switch other {\ncase \"a\": try data.write(toFile: other)\ndefault: chmod(other, 0o700)\n}",
    "switch other {\ncase \"a\": try data.write(toFile: other)\nchmod(other, 0o700)\ndefault: break\n}",
    aTest
  ),
  (
    "if folder.isEmpty {\ntry data.write(toFile: other)\n} else {\nchmod(other, 0o700)\n}",
    "if folder.isEmpty {\ntry data.write(toFile: other)\n} else {\nprint(1)\n}\nchmod(other, 0o700)",
    aTest
  ),
  (
    "#if os(Linux)\ntry data.write(toFile: other)\n#else\nchmod(other, 0o700)\n#endif",
    "#if os(Linux)\ntry data.write(toFile: other)\n#endif\nchmod(other, 0o700)",
    aTest
  ),
  // a mode in one branch hides none of the other's
  (
    "try data.write(toFile: other)\nif folder.isEmpty {\nchmod(other, 0)\n}\nchmod(other, 0o700)",
    "try data.write(toFile: other)\nif folder.isEmpty {\nchmod(other, 0)\n} else {\nchmod(other, 0o700)\n}",
    aTest
  ),
  // a program that stands among tests is none
  (
    "try data.write(toFile: other)\nchmod(other, 0o700)",
    "try data.write(toFile: other)\nchmod(other, 0o700)",
    "Tests/ATests/main.swift"
  ),
  (
    "try data.write(toFile: other)\nchmod(other, 0o700)\n}\n@main enum Tool {\nstatic func main() {}\n}\nfunc g() {",
    "try data.write(toFile: other)\nchmod(other, 0o700)",
    aTest
  ),
  // a file written empty holds no program to start
  (
    "FileManager.default.createFile(atPath: other, contents: nil, attributes: [.posixPermissions: 0o755])",
    "FileManager.default.createFile(atPath: other, contents: data, attributes: [.posixPermissions: 0o755])",
    aTest
  ),
  (
    "FileManager.default.createFile(atPath: other, contents: Data(), attributes: [.posixPermissions: 0o755])",
    "FileManager.default.createFile(atPath: other, contents: Data(\"#!/bin/sh\\n\".utf8), "
      + "attributes: [.posixPermissions: 0o755])",
    aTest
  ),
  (
    "try Data().write(to: program)\n\(mode) program.path)",
    "try Data(\"#!/bin/sh\\n\".utf8).write(to: program)\n\(mode) program.path)",
    aTest
  ),
  (
    "try \"\".write(to: program, atomically: true, encoding: .utf8)\n\(mode) program.path)",
    "try \"\\(other)\".write(to: program, atomically: true, encoding: .utf8)\n\(mode) program.path)",
    aTest
  ),
  // the body of an exit test runs in a process of its own, in which no other test starts a child
  (
    "await #expect(processExitsWith: .success) {\ntry data.write(to: program)\n\(mode) program.path)\n}",
    "await run {\ntry data.write(to: program)\n\(mode) program.path)\n}",
    aTest
  ),
  (
    "try await #require(processExitsWith: .success) {\ntry data.write(toFile: other)\nchmod(other, 0o700)\n}",
    "try data.write(toFile: other)\nchmod(other, 0o700)",
    aTest
  ),
  // what Linux does not compile, as the fault is Linux's
  (
    "#if os(macOS)\ntry data.write(to: program)\n\(mode) program.path)\n#endif",
    "#if os(Linux)\ntry data.write(to: program)\n\(mode) program.path)\n#endif",
    aTest
  ),
  (
    "#if canImport(AppKit)\ntry data.write(to: program)\n\(mode) program.path)\n#endif",
    "#if os(macOS)\n#else\ntry data.write(to: program)\n\(mode) program.path)\n#endif",
    aTest
  ),
  // nor is a mode one that Linux does not compile, and it hides none that Linux does
  (
    "try data.write(toFile: other)\n#if os(macOS)\nchmod(other, 0o755)\n#endif",
    "try data.write(toFile: other)\n#if os(Linux)\nchmod(other, 0o755)\n#endif",
    aTest
  ),
  (
    "try data.write(toFile: other)\n#if os(Linux)\n#else\nchmod(other, 0o755)\n#endif",
    "try data.write(toFile: other)\n#if os(macOS)\n#else\nchmod(other, 0o755)\n#endif",
    aTest
  ),
  (
    "try data.write(toFile: other)\n#if os(Linux)\nchmod(other, 0o600)\n#endif\nchmod(other, 0o755)",
    "try data.write(toFile: other)\n#if os(macOS)\nchmod(other, 0o600)\n#endif\nchmod(other, 0o755)",
    aTest
  ),
  (
    "try data.write(toFile: other)\n#if os(macOS)\n#else\nchmod(other, 0o600)\n#endif\nchmod(other, 0o755)",
    "try data.write(toFile: other)\n#if os(Linux)\n#else\nchmod(other, 0o600)\n#endif\nchmod(other, 0o755)",
    aTest
  ),
  // a mode that an exit test gives counts, as the file was written in the test's own process
  (
    "await #expect(processExitsWith: .success) {\ntry data.write(toFile: other)\n}\nchmod(other, 0o755)",
    "try data.write(toFile: other)\nawait #expect(processExitsWith: .success) {\nchmod(other, 0o755)\n}",
    aTest
  ),
  // a module of Apple's alone, imported outside every #if, is in no file that Linux compiles
  (
    "try data.write(to: program)\n\(mode) program.path)\n}\nimport AppKit\nfunc g() {",
    "try data.write(to: program)\n\(mode) program.path)\n}\n"
      + "#if canImport(AppKit)\nimport AppKit\n#endif\nfunc g() {",
    aTest
  ),
])
func whatIsNoProgramWrittenByTheTestsProcessStands(
  stands: String, isFound: String, standsIn: String
) {
  #expect(found(in: stands, of: standsIn) == [])
  #expect(found(in: isFound).count == 1)
}

private let writes =
  "func f(_ path: String) throws {\n  try \"a\".write(toFile: path, atomically: true, encoding: .utf8)\n"
  + "  chmod(path, 0o755)\n}\n"

/// A test target is one by its folder, by what it imports or as SwiftPM says, and test support by what depends on it.
@Test func aProgramIsFoundInATestsFilesAloneAndByAGateOfLinux() throws {
  let manifest = """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "Kites",
      targets: [
        .target(name: "Kites"), .target(name: "Support"), .executableTarget(name: "kite", dependencies: ["Kites"]),
        .testTarget(name: "KitesTests", dependencies: ["Kites", "Support"]),
        .testTarget(name: "Checks", path: "Checks"),
      ])

    """
  let files = [
    "Package.swift": manifest, "Sources/Kites/a.swift": writes, "Sources/Support/a.swift": writes,
    "Sources/kite/main.swift": "print(1)\n", "Tests/KitesTests/a.swift": writes,
    "Checks/a.swift": writes, "Checks/b.swift": "import Testing\n\(writes)",
  ]
  try inRepository(files) { folder in
    func places(builtOnLinux: Bool) throws -> [Substring] {
      try whatTheSwiftRulesFind(
        [.programWrittenByAChild], in: files.keys.sorted(), repository: folder, builtOnMacOS: true,
        builtOnLinux: builtOnLinux, describedBy: PackagesDescribed()
      ).findings.map { $0.prefix { $0 != ":" } }
    }
    let ofLinux = try places(builtOnLinux: true)
    #expect(
      ofLinux == [
        "Checks/a.swift", "Checks/b.swift", "Sources/Support/a.swift", "Tests/KitesTests/a.swift",
      ])
    let ofAnother = try places(builtOnLinux: false)
    #expect(ofAnother == [])
  }
}
