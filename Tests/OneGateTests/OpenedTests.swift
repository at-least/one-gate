import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What strace's log of the lines `text` tells, read from a file as `one-gate reads` reads it.
private func openedAsRead(inLog text: String) throws -> [Opened] {
  try inFolder { folder in
    let log = "\(folder)/log"
    try Data(text.utf8).write(to: URL(fileURLWithPath: log))
    var opened: [Opened] = []
    try eachOpened(inLog: log) { opened.append($0) }
    return opened
  }
}

private func what(_ line: String) throws -> Opened.What? {
  try openedAsRead(inLog: line).first?.what
}

/// Git goes by whole seconds: the files, their index and its refresh here would all be of one, but for the wait.
@Test func theIndexIsRefreshedOnceTheFilesAreOlderThanIt() throws {
  func second(of file: String) throws -> Double {
    let modified = try FileManager.default.attributesOfItem(atPath: file)[.modificationDate]
    return try #require(modified as? Date).timeIntervalSince1970.rounded(.down)
  }
  let now = Date().timeIntervalSince1970
  Thread.sleep(forTimeInterval: now.rounded(.up) - now)
  try inRepository(["a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    try refreshTheIndex(of: repository)
    #expect(try second(of: "\(folder)/a") < second(of: "\(folder)/.git/index"))

    // an entry that is to be written anew, beside a git that holds the index
    try write(["a": "1", ".git/index.lock": ""], in: folder)
    let refused = #expect(throws: NotJudged.self) { try refreshTheIndex(of: repository) }
    #expect(refused?.description.contains("Where it is a file index.lock, ") == true)
  }
}

@Test func aLineOfStraceTellsTheFileOpenedToBeRead() throws {
  let begun = #"12 1.5 openat(AT_FDCWD</r>, "a", "#
  #expect(
    try openedAsRead(inLog: "\(begun)O_RDONLY) = 3</r/a.txt>")
      == [Opened(at: 1.5, what: .file("/r/a.txt"))])
  #expect(
    try what(#"12 1.5 openat(AT_FDCWD</r>, "a", O_RDONLY) = 3</r/\345\255\227 \"q\">"#)
      == .file("/r/字 \"q\""))
  #expect(try what("\(begun)O_WRONLY|O_CREAT, 0644) = 3</r/a.txt>") == nil)
  #expect(try what("\(begun)O_RDONLY) = -1 ENOENT (No such file or directory)") == nil)
}

/// 1 is the gate and 2 a thread of it; 3 is a program the first step started and left running, and 4 what 3 started.
@Test func whatAProcessOpensIsChargedToTheStepThatStartedIt() throws {
  let log = """
    1 1.0 execve("/h/.local/bin/one-gate", ["one-gate"], 0x7f) = 0
    1 2.0 clone3({flags=CLONE_VM|CLONE_THREAD} => {parent_tid=[2]}, 88) = 2
    3 3.1 openat(AT_FDCWD</r>, "a", O_RDONLY) = 3</r/a>
    1 3.0 vfork()         = 3
    3 12.0 clone(child_stack=NULL, flags=SIGCHLD) = 4
    4 12.1 openat(AT_FDCWD</r>, "b", O_RDONLY) = 3</r/b>
    2 13.0 openat(AT_FDCWD</r>, "c", O_RDONLY) = 3</r/c>
    2 14.0 openat(AT_FDCWD</r>, "d", O_WRONLY|O_CREAT, 0644) = 3</r/d>
    """
  #expect(
    try openedAsRead(inLog: log) == [
      Opened(at: 3.0, what: .file("/r/a")), Opened(at: 3.0, what: .file("/r/b")),
      Opened(at: 13.0, what: .file("/r/c")),
    ])
}

@Test func aRunnerTellsTheTestTargetOnlyWhereItRanItsTests() throws {
  for (words, ran) in [
    ([], true), (["--skip-build", "--filter", #"^AppTests\\."#], true),
    (["--filter", #"^OtherTests\\."#], false), (["--filter", "^AppTests"], true),
    ([#"--filter=^OtherTests\\."#], false), ([#"--skip=^AppTests\\."#], false),
    (["--skip", #"^AppTests\\."#], false), (["--skip", #"^OtherTests\\."#], true),
    // tests of a target it cannot tell
    (["--filter", "aTest"], false), (["--filter", ".*"], false),
    (["--dump-tests-json"], false), (["--list-tests", "list"], false),
  ] {
    let program = "/r/server/.build/out/Debug/AppTests-test-runner"
    let all = ([program] + words).map { "\"\($0)\"" }.joined(separator: ", ")
    let line = "12 1.5 execve(\"\(program)\", [\(all)], 0x7f /* 9 vars */) = 0"
    #expect(
      try what(line) == (ran ? .tests(of: "AppTests", package: "/r/server") : nil), "\(words)")
  }
  #expect(
    try what(#"12 1.5 execve("/usr/bin/ld", ["ld", "/r/.build/A-test-runner"], 0x7f) = 0"#) == nil)
}

@Test func aFileAStepOpenedWithinItsTimeAndDoesNotNameIsFound() throws {
  let step = StepRan(
    part: "p", step: "s", isACheck: false, reads: ["Sources", "a.txt"], began: 10, ended: 20)
  let always = StepRan(part: "p", step: "always", isACheck: false, reads: nil, began: 10, ended: 20)
  func open(_ path: String, at time: Double) -> Opened { Opened(at: time, what: .file(path)) }
  let opened = [
    open("/r/a.txt", at: 11), open("/r/Sources/x", at: 11), open("/r/README.md", at: 12),
    open("/r/early", at: 9), open("/r/late", at: 21), open("/r/.build/product", at: 12),
    open("/r/.gitignore", at: 12), open("/other/README.md", at: 12),
    Opened(at: 13, what: .tests(of: "T", package: "/r")),
    Opened(at: 14, what: .bundle(package: "/r", words: ["--filter", #"^U\."#])),
  ]
  var notInReads = FilesNotInReads(
    [step, always],
    files: [
      "U.swift", "V.swift", "a.txt", "Sources/x", "README.md", "early", "late", ".gitignore",
      "Lib/l.swift",
    ],
    root: "/r",
    built: { target, _ in target == "T" ? ["Sources/x", "Lib/l.swift"] : ["\(target).swift"] },
    testTargets: { _ in ["U", "V"] })
  for one in opened { try notInReads.see(one) }
  let found = notInReads.found
  #expect(found.map(\.step) == [step])
  #expect(
    found.first?.files == ["README.md": nil, "Lib/l.swift": "T", "U.swift": "U"])
}

@Test func aTestTargetIsBuiltOfWhatItLinksInAPackageTakenByAPathToo() throws {
  let settings = "// swift-tools-version: 6.2\nimport PackageDescription\n"
  try inRepository([
    "app/Package.swift": settings + """
      let package = Package(name: "app", traits: ["Extra"], dependencies: [.package(path: "../kit")], targets: [
        .target(
          name: "App",
          dependencies: [
            .product(name: "Kit", package: "kit"),
            // the trait is off as the step builds it
            .target(name: "Unused", condition: .when(traits: ["Extra"])),
          ]),
        .target(name: "Unused"),
        .testTarget(name: "AppTests", dependencies: ["App"]),
      ])
      """,
    "app/Sources/App/a.swift": "", "app/Sources/Unused/u.swift": "",
    "app/Tests/AppTests/t.swift": "",
    "kit/Package.swift": settings + """
      let package = Package(name: "kit", products: [.library(name: "Kit", targets: ["Kit"])],
        targets: [.target(name: "Core"), .target(name: "Kit", dependencies: ["Core"])])
      """,
    "kit/Sources/Kit/k.swift": "", "kit/Sources/Core/c.swift": "",
  ]) { folder in
    let root = try answer(["realpath", folder])
    let files = try Repository(holding: folder).files()
    let built = try BuiltOf(root: root, files: files)
      .files(ofTests: "AppTests", inPackage: "\(root)/app")
    #expect(
      built == [
        "app/Package.swift", "app/Sources/App/a.swift", "app/Tests/AppTests/t.swift",
        "kit/Package.swift", "kit/Sources/Core/c.swift", "kit/Sources/Kit/k.swift",
      ])
  }
}

/// A step is refused for a package outside the repository, and a traced run is not: it judges the repository's files,
/// those that such a package takes among them. The files at the repository's root have the names of the outside
/// packages' own.
@Test func aTestTargetIsBuiltOfTheRepositorysFilesAloneThroughAPackageOutsideIt() throws {
  let settings = "// swift-tools-version: 6.2\nimport PackageDescription\n"
  try inRepository([
    "app/Package.swift": settings + """
      let package = Package(name: "app", dependencies: [.package(path: "../../kit")], targets: [
        .target(name: "App", dependencies: [.product(name: "Kit", package: "kit")]),
        .testTarget(name: "AppTests", dependencies: ["App"]),
      ])
      """,
    "app/Sources/App/a.swift": "", "app/Tests/AppTests/t.swift": "",
    "shared/Package.swift": settings + """
      let package = Package(name: "shared", products: [.library(name: "Shared", targets: ["Shared"])],
        targets: [.target(name: "Shared")])
      """,
    "shared/Sources/Shared/s.swift": "",
    "Package.swift": "", "Sources/Kit/k.swift": "", "Tests/LoneTests/t.swift": "",
  ]) { folder in
    try write(
      [
        "kit/Package.swift": settings + """
          let package = Package(name: "kit", products: [.library(name: "Kit", targets: ["Kit"])],
            dependencies: [.package(path: "../repository/shared")],
            targets: [.target(name: "Kit", dependencies: [.product(name: "Shared", package: "shared")])])
          """,
        "kit/Sources/Kit/k.swift": "",
        "lone/Package.swift": settings
          + #"let package = Package(name: "lone", targets: [.testTarget(name: "LoneTests")])"#,
        "lone/Tests/LoneTests/t.swift": "",
      ], in: "\(folder)/..")
    let root = try answer(["realpath", folder])
    let built = BuiltOf(root: root, files: try Repository(holding: folder).files())
    let ofTheApp = try built.files(ofTests: "AppTests", inPackage: "\(root)/app")
    #expect(
      ofTheApp == [
        "app/Package.swift", "app/Sources/App/a.swift", "app/Tests/AppTests/t.swift",
        "shared/Package.swift", "shared/Sources/Shared/s.swift",
      ])
    #expect(try built.testTargets(ofPackage: "\(root)/../lone") == ["LoneTests"])
    let ofTheOneOutside = try built.files(ofTests: "LoneTests", inPackage: "\(root)/../lone")
    #expect(ofTheOneOutside.isEmpty, "\(ofTheOneOutside)")
  }
}

/// Else one-gate reads would pass a step over a file whose change one-gate test refuses it for: a target of a package
/// taken by a path that nothing links, a plugin, the manifest of one Swift.
@Test func aTracedRunHoldsTheTestsToTheFilesThatTheirStepIsHeldTo() throws {
  let settings = "// swift-tools-version: 6.2\nimport PackageDescription\n"
  let kit =
    settings + """
      let package = Package(name: "kit", products: [.library(name: "Kit", targets: ["Kit"])],
        targets: [.target(name: "Kit"), .target(name: "Unlinked")])
      """
  try inRepository([
    "app/Package.swift": settings + """
      let package = Package(name: "app", dependencies: [.package(path: "../kit")], targets: [
        .plugin(name: "Made", capability: .buildTool()),
        .target(name: "App", dependencies: [.product(name: "Kit", package: "kit")], plugins: ["Made"]),
        .testTarget(name: "AppTests", dependencies: ["App"]),
      ])
      """,
    "app/Sources/App/a.swift": "", "app/Tests/AppTests/t.swift": "", "app/Plugins/Made/m.swift": "",
    "kit/Package.swift": kit, "kit/Package@swift-6.4.swift": kit,
    "kit/Sources/Kit/k.swift": "", "kit/Sources/Unlinked/u.swift": "",
  ]) { folder in
    let root = try answer(["realpath", folder])
    let files = try Repository(holding: folder).files()
    let ofTheStep = try SwiftPackageRead("app", root: root, files: files).reads(of: ["AppTests"])
    let ofTheTracedRun = try BuiltOf(root: root, files: files)
      .files(ofTests: "AppTests", inPackage: "\(root)/app")
    #expect(
      ofTheTracedRun == files.filter { file in ofTheStep.contains { isInside(file, folder: $0) } })
    #expect(
      ofTheTracedRun == [
        "app/Package.swift", "app/Plugins/Made/m.swift", "app/Sources/App/a.swift",
        "app/Tests/AppTests/t.swift", "kit/Package.swift", "kit/Package@swift-6.4.swift",
        "kit/Sources/Kit/k.swift", "kit/Sources/Unlinked/u.swift",
      ])
  }
}

/// A test of a step makes a package in a folder of its own, runs its tests and removes it, all before the log is read.
@Test(arguments: ["", "app/"])
func aTestTargetIsBuiltOfATargetThatIsThePackagesFolder(folder: String) throws {
  try inRepository([
    "\(folder)Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription
    let package = Package(name: "app", targets: [
      .target(name: "App", path: ".", exclude: ["Tests"], sources: ["a.swift"]),
      .testTarget(name: "AppTests", dependencies: ["App"]),
    ])
    """,
    "\(folder)a.swift": "", "\(folder)Tests/AppTests/t.swift": "", "beside/b.swift": "",
  ]) { repository in
    let root = try answer(["realpath", repository])
    let package = folder.isEmpty ? root : "\(root)/app"
    let files = try Repository(holding: repository).files()
    let built = try BuiltOf(root: root, files: files).files(
      ofTests: "AppTests", inPackage: package)
    // the folder of each target is taken whole, as by "reads-its-sources", and here it is the package's
    #expect(built == files.filter { $0.hasPrefix(folder) })
    #expect(built.contains("\(folder)a.swift"))
  }
}

@Test func aPackageMadeAndRemovedInTheRunIsDescribedByNobody() throws {
  try inRepository(["a": "1"]) { folder in
    let gone = "\(folder)/../gone"
    let built = BuiltOf(root: folder, files: ["a"])
    let files = try built.files(ofTests: "KitTests", inPackage: gone)
    #expect(files.isEmpty)
    let targets = try built.testTargets(ofPackage: gone)
    #expect(targets.isEmpty)
  }
}

@Test func aTracedRunNotesEachStepAndRecordsNothing() throws {
  try inRepository(["a": "1"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("one", reads: ["a"]) {}
      try steps.step("two") { throw Refused("it ends otherwise when traced") }
    }
    let noted = "\(folder)/../steps"
    #expect(runGate([part], repository: folder, run: .traced(to: noted)) { _ in } == 1)
    let ran = try StepsNoted.read(noted)
    #expect(ran.map(\.step) == ["one", "two"])
    #expect(ran.map(\.reads) == [["a"], nil])
    #expect(ran.allSatisfy { $0.began <= $0.ended })
    // neither a pass nor a failure: one-gate test asks nothing of it
    let records = try gitAnswer(
      ["rev-parse", "--path-format=absolute", "--git-path", "gate-records"], in: folder)
    #expect(!FileManager.default.fileExists(atPath: records))
    #expect(try TracedEnd.read(beside: noted)?.ends == ["failed at p/two"])
  }
}

/// Its refusal is its end, so one-gate reads can name why it judged nothing, and takes it as a stop: no step after it ran.
@Test func aTracedRunThatIsRefusedWritesTheRefusalAsItsEnd() throws {
  try inRepository(["a": "1"]) { folder in
    let noted = "\(folder)/../steps"
    let part = Part("a b") { (_) throws(PartStopped) in }
    #expect(runGate([part], repository: folder, run: .traced(to: noted)) { _ in } == 1)
    let end = try #require(try TracedEnd.read(beside: noted)?.ends)
    #expect(end.count == 1)
    #expect(
      end.first?.hasPrefix("\(TracedEnd.refused)the part name \"a b\" is empty or holds a space")
        == true)
  }
}

@Test func aNativeBuildTestBundleIsReadAsRunningThePackagesTests() throws {
  let line =
    #"12 1.5 execve("/r/server/.build/x86_64-unknown-linux-gnu/debug/AppPackageTests.xctest", ["/r/server/.build/x86_64-unknown-linux-gnu/debug/AppPackageTests.xctest", "--skip-build", "--build-system", "native", "--testing-library", "swift-testing"], 0x7f /* 9 vars */) = 0"#
  #expect(try what(line) != nil)
}

/// A test target is found by the name C writes it with, which its runner and `testTargets` give: SwiftPM writes one
/// whose name begins with a digit otherwise.
@Test func aTestTargetIsFoundByTheNameCWritesItWith() throws {
  let settings = "// swift-tools-version: 6.2\nimport PackageDescription\n"
  try inRepository([
    "app/Package.swift": settings + """
      let package = Package(name: "app", targets: [
        .target(name: "App"), .testTarget(name: "1Tests", dependencies: ["App"]),
      ])
      """,
    "app/Sources/App/a.swift": "", "app/Tests/1Tests/t.swift": "",
  ]) { folder in
    let root = try answer(["realpath", folder])
    let built = BuiltOf(root: root, files: try Repository(holding: folder).files())
    // SwiftPM's C name of 1Tests, which is neither its name nor the name with each other character a _
    let target = try #require(try built.testTargets(ofPackage: "\(root)/app").first)
    #expect(target != "1Tests")
    #expect(
      try built.files(ofTests: target, inPackage: "\(root)/app") == [
        "app/Package.swift", "app/Sources/App/a.swift", "app/Tests/1Tests/t.swift",
      ])
  }
}

/// A thread of the gate's thread is the gate's, though the line of its start stands before the one that tells of its
/// starter's: what it opens is charged to when it opens it.
@Test func aThreadOfAGateThreadIsTheGatesWhicheverLineComesFirst() throws {
  let log = """
    1 1.0 execve("/h/.local/bin/one-gate", ["one-gate"], 0x7f) = 0
    2 2.05 clone3({flags=CLONE_VM|CLONE_THREAD} => {parent_tid=[5]}, 88) = 5
    1 2.0 clone3({flags=CLONE_VM|CLONE_THREAD} => {parent_tid=[2]}, 88) = 2
    5 13.0 openat(AT_FDCWD</r>, "c", O_RDONLY) = 3</r/c>
    """
  #expect(try openedAsRead(inLog: log) == [Opened(at: 13.0, what: .file("/r/c"))])
}

/// Such a path's lines are not found in strace's log, so its reads would pass unseen.
@Test func aPathThatStraceWritesOtherwiseIsTold() {
  for path in [
    "/a\"b", "/a\"\u{301}b", "/a\\\u{301}b", "/a<b", "/a>\u{301}", "/a\tb", "/a\nb", "/a\u{7f}",
  ] {
    #expect(!isWrittenAsItIs(path), "\(path)")
  }
  for path in ["/a b", "/a'\u{301}b", "/é", "/a\u{2028}b"] {
    #expect(isWrittenAsItIs(path), "\(path)")
  }
}

/// Read as a letter, the name would be of no file of the repository, and the step's reads would pass.
@Test func aNameWithAControlCharacterIsReadFromStracesLogAsItIs() throws {
  let log = """
    1 1.0 openat(AT_FDCWD</r>, "a", O_RDONLY) = 3</r/a\\tb\\nc\\vd\\fe\\rf\\1g\\"h\\\\i>
    """
  #expect(
    try openedAsRead(inLog: log) == [
      Opened(at: 1.0, what: .file("/r/a\tb\nc\u{b}d\u{c}e\rf\u{1}g\"h\\i"))
    ])
}

/// strace writes a `<` of a path itself as `\74`, and its first word as it is.
@Test func aNameThatReadsAsACallsAnswerIsReadWhole() throws {
  let line = #"12 1.5 openat(AT_FDCWD</r>, "n/) = 3<b", O_RDONLY) = 3</r/n/) = 3\74b>"#
  #expect(try what(line) == .file("/r/n/) = 3<b"))
}

/// Cut, it would be read as another line, and the reads of a step would pass unseen.
@Test func aLineOfALogLongerThanAnyThatStraceWritesIsRefused() throws {
  let begun = "1 1.0 execve(\"/r/a\", [\""
  func refusal(ofALineOf count: Int) throws -> String? {
    try inFolder { folder in
      let log = "\(folder)/log"
      try (Data(begun.utf8) + Data(repeating: UInt8(ascii: "x"), count: count - begun.utf8.count))
        .write(to: URL(fileURLWithPath: log))
      do {
        try eachOpened(inLog: log) { _ in }
        return nil
      } catch let refused as NotJudged {
        return refused.description
      }
    }
  }
  #expect(try refusal(ofALineOf: mostBytesOfALogsLine) == nil)
  let said = try #require(try refusal(ofALineOf: mostBytesOfALogsLine + 1))
  #expect(said.hasPrefix("strace's log holds a line of more than \(mostBytesOfALogsLine) bytes"))
  #expect(said.contains(begun))
  #expect(said.utf8.count < 1000)
}

/// The gate had two steps: `threads` is a program whose three threads open src/f1 to src/f3, which fails to start a
/// fourth and then starts one that opens src/f4, and `tests` starts programs side by side, among them a runner of tests.
@Test func theRecordedLogTellsWhatEachStepOpened() throws {
  let steps = [
    StepRan(
      part: "p", step: "threads", isACheck: false, reads: ["many.py"], began: 1798152273.1917005,
      ended: 1798152273.2485747),
    StepRan(
      part: "p", step: "tests", isACheck: false, reads: ["src/f1"], began: 1798152273.2490163,
      ended: 1798152273.2726786),
  ]
  var notInReads = FilesNotInReads(
    steps,
    files: [
      ".gitignore", "many.py", "one-gate.json", "src/a \"b\"", "src/f1", "src/f2", "src/f3",
      "src/f4",
      "src/late",
    ],
    root: "/tmp/g/gate-é",
    built: { target, package in
      target == "KitTests" && package == "/tmp/g/gate-é/kit" ? ["src/late"] : []
    },
    testTargets: { _ in [] })
  for one in try openedAsRead(inLog: recordedLogOfStrace) { try notInReads.see(one) }
  let found = notInReads.found
  #expect(found.map(\.step.step) == ["threads", "tests"])
  #expect(
    found.first?.files == ["src/f1": nil, "src/f2": nil, "src/f3": nil, "src/f4": nil])
  #expect(
    found.last?.files == [
      "src/a \"b\"": nil, "src/f2": nil, "src/f3": nil, "src/f4": nil, "src/late": "KitTests",
    ])
}

#if os(Linux)
  /// Programs side by side, of which each opens a file that is not there too: `eachOpened` reads no half of a call. The
  /// folder's name holds the names of the calls that start a process, as a checkout's may, and keeps no other call by that.
  @Test(.startsAStrace) func theLogHoldsWholeEachCallThatWasDone() throws {
    try inFolder { folder in
      let root = try answer(["realpath", folder]) + "/clone-and-fork"
      try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: false)
      try createIfMissing("\(root)/a")
      let log = "\(root)/log"
      let script = "for n in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do cat a none & done; wait"
      try run(
        try straceKeeping(in: log, theFilesOf: root, scratch: root) + ["sh", "-c", script],
        in: root, output: .file("\(root)/said"), errors: .file("\(root)/errors"))
      let lines = try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n")
      // the gate's own process is told by it
      #expect(lines.first?.contains(#", ["sh", "-c", "#) == true)
      #expect(lines.filter { $0.hasSuffix(" = 3<\(root)/a>") }.count == 16)
      let others = lines.dropFirst().filter { !$0.hasSuffix(" = 3<\(root)/a>") }
      #expect(others.count == 16)
      #expect(others.allSatisfy { $0.contains(/\ (clone3?|v?fork)\(.*\) += [0-9]+$/) }, "\(others)")
    }
  }
#endif

/// Taken for none, a run whose end stands there would be waited for as one that still goes on.
@Test func anEndOfATracedRunThatIsNotReadIsNotTakenForNone() throws {
  try inFolder { folder in
    let steps = "\(folder)/steps"
    #expect(try TracedEnd.read(beside: steps) == nil)
    // a folder is no file to be read
    try write(["steps.end/a": ""], in: folder)
    let refused = #expect(throws: NotRead.self) { try TracedEnd.read(beside: steps) }
    #expect(refused?.path == "\(steps).end")
  }
}

#if os(Linux)
  /// What strace traced ends with it, so nobody is sent to look for it, and the cause told is the one that it was.
  @Test(arguments: [
    (
      MayStillRun(
        program: 7, notKnown: .init(why: "no file was left to open", mend: "Close files")),
      "the system's processes could not be read (no file was left to open)"
    ),
    (
      MayStillRun(program: 7, isEndTakenElsewhere: true),
      "another wait of this process took strace's end before this one did"
    ),
  ])
  func whatStraceTracedIsNotToBeLookedForWhateverTheCause(left: MayStillRun, cause: String) {
    #expect(
      saidOfStraceEnded(leaving: left)
        == "gate: strace was ended, and what it had started was not looked for, as \(cause). Nothing need be looked for, "
        + "as strace's --kill-on-exit ends all it traced")
  }

  @Test func whatIsKnownToRunOnceStraceIsEndedIsNamed() {
    let said = saidOfStraceEnded(leaving: MayStillRun(program: 7, groups: [.init(number: 7)]))
    #expect(
      said.hasPrefix("gate: strace was ended. The process group 7 was still there "), "\(said)")
    #expect(!said.contains("Nothing need be looked for"), "\(said)")
  }
#endif
