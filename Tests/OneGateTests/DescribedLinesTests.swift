import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let held = [
  "Sources/a.swift": "let a = 1\nTask.detached {}\n  Task.detached {}\n",
  "Sources/Main.swift": "Task.detached {}\n", "Tests/b.swift": "Task.detached {}\n",
]

private func refusal(_ lines: DescribedLines) -> String? {
  do {
    try lines.refuse(in: Array(held.keys) + ["Sources/gone.swift"], fix: "use a Task") { held[$0] }
    return nil
  } catch {
    return "\(error)"
  }
}

@Test func eachLineThePatternTakesIsRefusedByItsPlaceButInTheExceptions() {
  #expect(
    refusal(
      DescribedLines(
        pattern: #"Task\.detached"#, among: ["Sources"], except: ["Sources/Main.swift"]))
      == "Sources/a.swift:2: Task.detached {}\nSources/a.swift:3: Task.detached {}\n"
      + #"each line above holds what Task\.detached takes: use a Task"#)
  #expect(refusal(DescribedLines(pattern: "^Task.await", among: ["Sources"])) == nil)
}

/// Swift reads \b by the words of a language, and finds no border after the dot of a call.
@Test func aWordBeginsAfterADot() {
  for pattern in [#"\bdetached\b"#, #"\bTask\b"#, #"^Task\.\bdetached"#] {
    #expect(
      refusal(DescribedLines(pattern: pattern, among: ["Sources/Main.swift"]))?.hasPrefix(
        "Sources/Main.swift:1: Task.detached {}\n") == true, "\(pattern)")
  }
}

/// What cannot be read cannot be told to hold no such line.
@Test func aFileThatCannotBeReadIsRefusedByItsName() throws {
  try inFolder { folder in
    try Data([0xFF, 0xFE, 0x61, 0x00]).write(to: URL(fileURLWithPath: "\(folder)/utf16"))
    try "a\n".write(toFile: "\(folder)/text", atomically: true, encoding: .utf8)
    try FileManager.default.createDirectory(
      atPath: "\(folder)/real", withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/link", withDestinationPath: "real")
    func refusal(_ lines: DescribedLines) -> String {
      do {
        try lines.refuse(in: ["utf16", "text", "link", "gone"], fix: "f") {
          try textOfATrackedFile("\(folder)/\($0)")
        }
        return ""
      } catch { return "\(error)" }
    }
    let said = refusal(DescribedLines(pattern: "b", among: ["."]))
    #expect(said.contains("/utf16 is no text in UTF-8"), "\(said)")
    #expect(said.contains("/link is a link to a folder"), "\(said)")
    #expect(refusal(DescribedLines(pattern: "b", among: ["."], except: ["utf16", "link"])) == "")
    #expect(refusal(DescribedLines(pattern: "b", among: ["."], endings: ["text"])) == "")
    #expect(
      refusal(DescribedLines(pattern: "a", among: ["."], endings: ["text"])).hasPrefix(
        "text:1: a\n"))
  }
}

/// The link is there and stays, so nobody deleted a file meanwhile, and the same command run again would say the same.
@Test func aLinkThatLeadsNowhereIsAFileOfNoText() throws {
  try inFolder { folder in
    try write(["text": "a\n"], in: folder)
    for (link, destination) in [("nowhere", "missing"), ("beneath", "text/missing")] {
      try FileManager.default.createSymbolicLink(
        atPath: "\(folder)/\(link)", withDestinationPath: destination)
    }
    let files = ["beneath", "nowhere", "text"]
    let refused = #expect(throws: Refused.self) {
      try DescribedLines(pattern: "b", among: ["."]).refuse(in: files, of: folder, fix: "f")
    }
    #expect(
      refused?.description.hasPrefix(
        """
        \(folder)/beneath is a link to text/missing, where nothing stands
        \(folder)/nowhere is a link to missing, where nothing stands
        whether the files above hold what b takes cannot be told
        """) == true, "\(String(describing: refused))")
    try DescribedLines(pattern: "b", among: ["."], except: ["beneath", "nowhere"]).refuse(
      in: files, of: folder, fix: "f")
  }
}

/// The system follows it nowhere, as it does a dangling one, and gives another error for it: that says nothing of this
/// process's rights.
@Test func aLinkThatLeadsRoundInACircleIsAFileOfNoText() throws {
  try inFolder { folder in
    try write(["text": "a\n"], in: folder)
    for (link, destination) in [("itself", "itself"), ("one", "other"), ("other", "one")] {
      try FileManager.default.createSymbolicLink(
        atPath: "\(folder)/\(link)", withDestinationPath: destination)
    }
    let files = ["itself", "one", "other", "text"]
    let refused = #expect(throws: Refused.self) {
      try DescribedLines(pattern: "b", among: ["."]).refuse(in: files, of: folder, fix: "f")
    }
    #expect(
      refused?.description.hasPrefix(
        """
        \(folder)/itself is a link to itself, which leads round in a circle
        \(folder)/one is a link to other, which leads round in a circle
        \(folder)/other is a link to one, which leads round in a circle
        whether the files above hold what b takes cannot be told
        """) == true, "\(String(describing: refused))")
    try DescribedLines(pattern: "b", among: ["."], except: ["itself", "one", "other"]).refuse(
      in: files, of: folder, fix: "f")
  }
}

/// Taken for one that is gone, it would be passed over with whatever it holds.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user")
)
func aFileInAFolderThatMayNotBeReadIsNoneThatIsGone() throws {
  try inFolder { folder in
    try write(["closed/a": "b\n"], in: folder)
    let closed = "\(folder)/closed"
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: closed)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed)
    }
    let refused = #expect(throws: NotRead.self) {
      try DescribedLines(pattern: "b", among: ["."]).refuse(
        in: ["closed/a", "gone"], of: folder, fix: "f")
    }
    #expect(refused?.path == "\(closed)/a")
    #expect(refused?.why == "Permission denied")
  }
}

/// Of every system's, as what refuses them is in the description and the files alone; an excepted file may be no text.
@Test func everyRuleOnLinesIsHeldToFilesOfTextWithoutARun() throws {
  try inFolder { folder in
    try Data([0xFF, 0xFE]).write(to: URL(fileURLWithPath: "\(folder)/logo.png"))
    try "a\n".write(toFile: "\(folder)/a.swift", atomically: true, encoding: .utf8)
    func refusal(_ rules: String...) throws -> String {
      let files = ["a.swift", "logo.png", "gone.swift"]
      let entries = rules.enumerated().map { index, rule in
        #"{"check": "c\#(index)", "only-on": "\#(index == 0 ? "linux" : "macOS")", "refuse-lines": \#(rule), "fix": "f"}"#
      }
      let made = try description(
        reading: Data(
          #"{"systems": ["linux", "macOS"], "parts": [{"part": "p", "checks": [\#(entries.joined(separator: ",\n"))]}]}"#
            .utf8), files: files)
      do { try made.refuseRulesOnLinesOfNoText(in: files, of: folder) } catch { return "\(error)" }
      return ""
    }
    let whole = #"{"pattern": "b", "among": ["."]}"#
    #expect(
      try refusal(whole, whole)
        == [1, 2].map {
          """
          one-gate.json:\($0): the "refuse-lines" of p/c\($0 - 1) reads files that are no text:
          \(folder)/logo.png is no text in UTF-8
          whether the files above hold what b takes cannot be told: name the files it is of by their "endings", or these in \
          "except"
          """
        }.joined(separator: "\n"))
    #expect(
      try refusal(
        #"{"pattern": "b", "among": ["."], "except": ["logo.png"]}"#,
        #"{"pattern": "a", "among": ["."], "endings": [".swift"]}"#) == "")
  }
}

@Test func theLinesShownAreCut() {
  let refused = #expect(throws: Refused.self) {
    try DescribedLines(pattern: "a", among: ["."]).refuse(in: ["f"], fix: "f") { _ in
      String(repeating: "a", count: 9999) + "\n" + String(repeating: "a\n", count: 199)
    }
  }
  #expect(refused?.description.contains("f:60: a\n(and 140 lines more)\n") == true)
  let long = "f:1: \(String(repeating: "a", count: 240))\n"
  #expect(refused?.description.hasPrefix(long) == true, "a line of any length is cut at 240")
}

/// Left behind, it would let the next such line of that file pass unseen.
@Test func anExceptionWhoseFilesHoldNoSuchLineIsRefused() {
  #expect(
    refusal(DescribedLines(pattern: "let b", among: ["Sources"], except: ["Sources/a.swift"]))
      == "\"except\" names Sources/a.swift, and no line there holds what let b takes: delete it from one-gate.json"
  )
}

@Test(arguments: [
  (#"{"pattern": "(", "among": ["Sources"]}"#, "is no regular expression ("),
  (#"{"among": ["Sources"]}"#, "has no \"pattern\": add \"pattern\": "),
  (#"{"pattern": "a"}"#, "has no \"among\": add \"among\": "),
  (
    #"{"pattern": "a", "among": ["Source"]}"#,
    "names \"Source\" in \"among\", which is no file of the repository: write \"Sources\""
  ),
  (
    #"{"pattern": "a", "among": ["Sources"], "except": ["Tests"]}"#,
    "excepts \"Tests\", which stands in none of \"Sources\", so it is not read: delete it"
  ),
  (
    #"{"pattern": "a", "among": ["Sources/a.swift", "Tests"], "except": ["Sources"]}"#,
    "excepts \"Sources\", which holds all it reads of \"Sources/a.swift\", so it refuses nothing there"
  ),
  (
    #"{"pattern": "a*", "among": ["."]}"#,
    "takes a part of no length, so it would refuse every line"
  ),
  (
    #"{"pattern": "a", "among": ["."], "endings": [".ts"]}"#,
    "reads no file: none of \".\" has a name that ends in \".ts\": write how the names of those it is to read end, as \".swift\" there, or delete \"endings\" to read them all"
  ),
])
func aRuleOnLinesThatCannotHoldIsRefused(lines: String, why: String) {
  let refused = #expect(throws: Refused.self) {
    try description(
      reading: Data(
        "{\"systems\": [\"linux\"], \"parts\": [{\"part\": \"p\", \"checks\": [{\"check\": \"c\", \"refuse-lines\": \(lines), \"fix\": \"f\"}]}]}"
          .utf8), files: Array(held.keys))
  }
  #expect(refused?.description.contains(why) == true, "\(String(describing: refused))")
}

@Test func aRuleOnLinesTakesNoKeyOfAProgramAndAStepOfItReadsItsFiles() {
  let refused = #expect(throws: Refused.self) {
    try description(
      reading: Data(
        #"""
        {"systems": ["linux"], "parts": [{"part": "p", "steps": [{"step": "s", "stops-after": 5, "says": "a",
          "refuse-lines": {"pattern": "a", "among": ["Sources", "Tests"]}, "reads": ["Tests"], "fix": "f"}]}]}
        """#.utf8), files: Array(held.keys))
  }
  let said = refused?.description ?? ""
  #expect(said.contains("has \"stops-after\", which goes with \"run\", \"swift-test\", "))
  #expect(said.contains("has \"says\", which goes with \"run\" alone: delete it"))
  #expect(said.contains("reads \"Sources\", which its \"reads\" do not hold"))
}

/// A file the system does not give is no finding about the file, whose fix would change the wrong thing: the run ends
/// with the system's own words and the file's whole path. A folder is one it gives nobody the bytes of, root neither.
@Test func aFileTheSystemDoesNotGiveEndsTheRunWithItsWords() throws {
  try inFolder { folder in
    let error = #expect(throws: NotRead.self) {
      try DescribedLines(pattern: "b", among: ["."]).refuse(in: ["a.swift"], fix: "f") { _ in
        try textInUTF8(ofFile: folder)
      }
    }
    let said = error?.description ?? ""
    #expect(
      said.hasPrefix("\(folder) was not read, as the system answered Is a directory"), "\(said)")
    #expect(!said.contains("\"except\""), "\(said)")
  }
}
