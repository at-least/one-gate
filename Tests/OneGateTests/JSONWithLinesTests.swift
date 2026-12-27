import Foundation
import Testing

@testable import OneGate
@testable import OneGateSteps

private func read(_ text: String) throws(JSONRefused) -> JSONWithLines {
  try jsonWithLines(Data(text.utf8))
}

@Test func eachValueIsReadWithTheLineItStartsOn() throws {
  let whole = try read(
    """
    {
      "words": ["a", "b \\"c\\" \\u00e9\\ud83d\\ude00\\n"],
      "seconds": 120, "on": true, "off": false,
      "none": null,
      "empty": [{}, []]
    }

    """)
  func value(_ value: JSONWithLines.Value, _ line: Int) -> JSONWithLines {
    JSONWithLines(value: value, line: line)
  }
  #expect(
    whole
      == value(
        .object([
          .init(
            key: "words", line: 2,
            value: value(
              .array([value(.string("a"), 2), value(.string("b \"c\" é😀\n"), 2)]), 2)),
          .init(key: "seconds", line: 3, value: value(.number("120"), 3)),
          .init(key: "on", line: 3, value: value(.bool(true), 3)),
          .init(key: "off", line: 3, value: value(.bool(false), 3)),
          .init(key: "none", line: 4, value: value(.null, 4)),
          .init(
            key: "empty", line: 5,
            value: value(.array([value(.object([]), 5), value(.array([]), 5)]), 5)),
        ]), 1))
}

private struct NoJSON: Sendable, CustomTestStringConvertible {
  let text: String
  let line: Int
  let why: String
  var testDescription: String { text }

  init(_ text: String, _ line: Int, _ why: String) {
    (self.text, self.line, self.why) = (text, line, why)
  }
}

private let textsThatAreNoJSON: [NoJSON] = [
  NoJSON("", 1, "the file holds no value: write an object, { … }"),
  NoJSON(
    "\u{FEFF}{}", 1,
    "the file starts with a byte order mark, which JSON has none of: delete its first 3 bytes"),
  NoJSON("{}\n{}", 2, "{ stands after the end of the file's one value: delete it"),
  NoJSON(
    "{\n  // why\n}", 2,
    "a comment stands here, which JSON has none of: delete it"),
  NoJSON(
    "{\"a\": 1,\n\n \"a\": 2}", 3,
    "the key \"a\" is given twice in one object, first on line 1: keep one of the two"),
  NoJSON("[1,\n]", 1, "a comma stands before the ] that closes the list: delete the comma"),
  NoJSON("{\"a\": 1,}", 1, "a comma stands before the } that closes the object: delete the comma"),
  NoJSON(
    "[\n  1\n  2]", 3,
    "2 stands after a value of the list opened on line 1, where a comma or ] has to: write a comma after the value that "
      + "ends on line 2, or close the list"),
  NoJSON("[\n  1\n\n", 2, "the file ends within the list opened on line 1: close it with ]"),
  NoJSON(
    "{a: 1}", 1,
    "a stands in the object opened on line 1, where a key has to: write the key in double quotes"),
  NoJSON(
    "{\"a\" 1}", 1,
    "1 stands after the key \"a\", where a colon has to: write \"a\": and its value"),
  NoJSON(
    "{\"a\": True}", 1,
    "True stands after the key \"a\", where a value has to: write a string in double quotes, a number, true, false, a "
      + "list [ … ] or an object { … }"),
  NoJSON(
    "['a']", 1,
    "' stands in the list opened on line 1, where a value has to: write a string in double quotes, a number, true, "
      + "false, a list [ … ] or an object { … }"),
  NoJSON(
    "[\n", 2,
    "the end of the file stands in the list opened on line 1, where a value has to: write a string in double quotes, a "
      + "number, true, false, a list [ … ] or an object { … }"),
  NoJSON(
    "[016]", 1,
    "016 is no number as JSON writes one: write it in decimal, with no zero or + before it"),
  NoJSON(
    "[-]", 1, "- is no number as JSON writes one: write it in decimal, with no zero or + before it"),
  NoJSON(
    "[\"a\nb\"]", 1,
    "the string that starts here does not end on its line: end it with a double quote, or write \\n for a new line in it"
  ),
  NoJSON("[\"a\tb\"]", 1, "the string holds the control character U+0009: write it \\u0009"),
  NoJSON("[\"a", 1, "the file ends within the string that starts here: end it with a double quote"),
  NoJSON("[\"a\\", 1, "the file ends within a string: end it with a double quote"),
  NoJSON("[\"\\d\"]", 1, "\\d is no escape of JSON's: write \\\\ for a backslash"),
  NoJSON("[\"\\u12\"]", 1, "\\u is to be followed by four hexadecimal digits, as \\u00e9"),
  NoJSON(
    "[\"\\ud83d\"]", 1,
    "\\ud83d is one half of a character and its other half is not beside it: write the character itself"
  ),
]

/// Each way a text is no JSON, with the whole refusal: its line, what stands there and the text to write, as an agent
/// mends the file from this alone.
@Test(arguments: textsThatAreNoJSON)
private func aTextThatIsNoJSONIsRefusedWithItsLineAndTheFix(_ given: NoJSON) {
  #expect(throws: JSONRefused(line: given.line, why: given.why)) { try read(given.text) }
}

@Test func bytesThatAreNoUTF8AreRefusedOnTheirLine() {
  #expect(
    throws: JSONRefused(
      line: 2, why: "the line holds bytes that are no UTF-8: write the line again")
  ) { try jsonWithLines(Data("{\n".utf8) + [0xFF] + Data("\n}".utf8)) }
}

/// Each level is a call, so without a bound a text of brackets would end the gate with no word said.
@Test func aTextOfBracketsAloneIsRefusedAtTheBound() throws {
  _ = try read(String(repeating: "[", count: 64) + String(repeating: "]", count: 64))
  #expect(
    throws: JSONRefused(
      line: 1, why: "lists and objects stand 65 deep here, and 64 is the most that is read")
  ) { try read(String(repeating: "[", count: 100_000)) }
}

/// Where the reason of a comment goes is said of a description alone, which has a key for it.
@Test func theRefusalOfACommentSaysWhereItsReasonGoesInADescriptionAlone() throws {
  let text = Data("{\n  // why\n}".utf8)
  let comment = "a comment stands here, which JSON has none of: "
  let error = #expect(throws: JSONRefused.self) { try descriptionWithLines(text) }
  #expect(
    error?.why == comment
      + "write the reason as the \"why\" of the part, check or step it is about, and delete the comment"
  )
  let refused = #expect(throws: Refused.self) {
    try ReviewMachineFile(text, at: "/home/a/review.json")
  }
  #expect(
    refused?.description == "/home/a/review.json:2: \(comment)delete it",
    "\(refused?.description ?? "")")
}
