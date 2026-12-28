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
    try inFolder { folder in
      try write(held, in: folder)
      try lines.refuse(in: held.keys + ["Sources/gone.swift"], of: folder, fix: "use a Task")
    }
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
        try lines.refuse(in: ["utf16", "text", "link", "gone"], of: folder, fix: "f")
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
          one-gate.json:\($0): the "refuse-lines" of p/c\($0 - 1) reads files whose lines cannot be judged:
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

/// What a `"refuse-lines"` of `pattern` says of `bytes`, the whole of the file f, read in pieces of `most` bytes; nothing
/// where it refuses none.
private func said(
  of bytes: some Sequence<UInt8>, by pattern: String, ofAtMost most: Int = bytesReadAtOnce
) throws -> String {
  try inFolder { folder in
    try Data(bytes).write(to: URL(fileURLWithPath: "\(folder)/f"))
    do {
      try DescribedLines(pattern: pattern, among: ["."]).refuse(
        in: ["f"], of: folder, fix: "mend it", ofAtMost: most)
      return ""
    } catch let refused as Refused {
      return refused.description.replacing("\(folder)/", with: "")
    }
  }
}

@Test func theLinesShownAreCut() throws {
  let said = try said(
    of: (String(repeating: "a", count: 9999) + "\n" + String(repeating: "a\n", count: 199)).utf8,
    by: "a")
  #expect(said.contains("f:60: a\n(and 140 lines more)\n"))
  let long = "f:1: \(String(repeating: "a", count: 240))\n"
  #expect(said.hasPrefix(long), "a line of any length is cut at 240")
}

/// The numbers are those that `isNewline` parts a whole text by, and a pattern is held to whole lines, wherever a piece of
/// the file ends: within an end of a line of several bytes, a character of several, or a word the pattern takes.
@Test func aLineIsJudgedWholeWhereverAPieceOfItsFileEnds() throws {
  let ends = [
    "\n", "\r\n", "\r", "\u{B}", "\u{C}", "\u{85}", "\u{2028}", "\u{2029}", "\n\r", "\r\r\n",
  ]
  let lines = ["kite", "a kite", "kite 風箏", "", "é\u{2027}kite"]
  let text = ends.flatMap { end in lines.map { $0 + end } }.joined()
  for whole in ["\u{FEFF}\(text)", "\(text)kite", "\(text)\r", "kite"] {
    let expected = whole.replacing("\u{FEFF}", with: "")
      .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated()
      .filter { $1.hasPrefix("kite") }.map { "f:\($0 + 1): \($1)" }
    for most in Array(1...9) + [bytesReadAtOnce] {
      let told = try said(of: whole.utf8, by: "^kite", ofAtMost: most)
        .split(separator: "\n").dropLast().map(String.init)
      #expect(told == expected, "in pieces of \(most)")
    }
  }
}

/// The mark with which some editors begin a file is dropped as Foundation drops it from the text of a whole file: one, at
/// the beginning alone, so that a check judges such a file the same by either.
@Test func aMarkOfTheOrderOfBytesIsDroppedAsFoundationDropsIt() throws {
  let mark = "\u{FEFF}"
  let texts = ["\(mark)kite", "\(mark)\(mark)kite", "a\n\(mark)kite", mark, "\(mark)\nkite"]
  for text in texts {
    let whole = try #require(String(data: Data(text.utf8), encoding: .utf8))
    let expected = whole.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      .enumerated().filter { $1.unicodeScalars.starts(with: "kite".unicodeScalars) }
      .map { "f:\($0 + 1): \($1)" }
    #expect(expected.isEmpty == !["\(mark)kite", "\(mark)\nkite"].contains(text))
    for most in [1, 2, 3, 4, bytesReadAtOnce] {
      let told = try said(of: text.utf8, by: "^kite", ofAtMost: most)
        .split(separator: "\n").dropLast().map(String.init)
      #expect(told == expected, "\(text.debugDescription) in pieces of \(most)")
    }
  }
}

/// It is told by its name alone, whichever of its lines were taken before the bytes that are none of a text's.
@Test(arguments: [[0xFF], [0xC2], [0xE2, 0x80], [0xE2, 0x80, 0x0A], [0xF0, 0xE2, 0x80, 0xA8]])
func aFileWhoseEndIsNoTextIsToldWithNoneOfItsLines(end: [UInt8]) throws {
  #expect(
    try said(of: Array("kite\nkite ".utf8) + end, by: "kite", ofAtMost: 4) == """
      f is no text in UTF-8
      whether the files above hold what kite takes cannot be told: name the files it is of by their "endings", or these in \
      "except"
      """)
}

/// A line is judged whole, so that one of any length would be held in memory.
@Test func aLineLongerThanTheMostThatAreReadOfOneIsRefusedByItsNumber() throws {
  let longest = [UInt8](repeating: UInt8(ascii: "a"), count: mostBytesOfALine - 4)
  #expect(
    try said(of: Array("b\n".utf8) + longest + Array("kite\n".utf8), by: "kite$").hasPrefix(
      "f:2: aaa"))
  for rest in ["", "\n", "\nkite\n"] {
    #expect(
      try said(of: Array("b\n".utf8) + longest + Array("kites\(rest)".utf8), by: "kite").hasPrefix(
        """
        f has more than \(mostBytesOfALine) bytes on line 2, the most that are read of one, as a line is judged whole
        whether the files above hold what kite takes cannot be told: name the files
        """))
  }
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
/// with the system's own words and the file's whole path.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"))
func aFileTheSystemDoesNotGiveEndsTheRunWithItsWords() throws {
  try inFolder { folder in
    try write(["open/a": "b\n"], in: folder)
    let file = "\(folder)/open/a"
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
    let error = #expect(throws: NotRead.self) {
      try DescribedLines(pattern: "b", among: ["."]).refuse(
        in: ["open/a"], of: folder, fix: "f")
    }
    #expect(error?.path == file)
    #expect(error?.why == "Permission denied")
    let said = error?.description ?? ""
    #expect(said.contains(file), "\(said)")
    #expect(!said.contains("\"except\""), "\(said)")
  }
}

/// A folder is what the system gives nobody the bytes of, root neither.
@Test func aFolderReadPieceByPieceIsNotReadInTheSystemsWords() throws {
  try inFolder { folder in
    let error = #expect(throws: NotRead.self) {
      try eachPiece(ofFile: folder) { _ in true }
    }
    let said = error?.description ?? ""
    #expect(
      said.hasPrefix("\(folder) was not read, as the system answered Is a directory"), "\(said)")
  }
}
