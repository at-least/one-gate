package import Foundation

/// A JSON value and the line it starts on, which every refusal of `one-gate.json` names. Foundation's decoder gives no
/// line for a key it does not know and takes the last of a key given twice with nothing said.
package struct JSONWithLines: Equatable, Sendable {
  package enum Value: Equatable, Sendable {
    case string(String)
    /// As written: JSON says nothing of its size, and who reads it says which numbers it takes.
    case number(String)
    case bool(Bool)
    case null
    case array([JSONWithLines])
    case object([Member])
  }

  package struct Member: Equatable, Sendable {
    package let key: String
    package let line: Int
    package let value: JSONWithLines
  }

  package let value: Value
  package let line: Int

  /// What the value is, as a refusal says what stands there.
  package var said: String {
    switch value {
    case .string(let text): "the string \"\(text)\""
    case .number(let digits): "the number \(digits)"
    case .bool(let value): "\(value)"
    case .null: "null"
    case .array: "a list"
    case .object: "an object"
    }
  }
}

/// Why a text is no JSON, and the line that shows it.
package struct JSONRefused: Error, Equatable {
  package let line: Int
  package let why: String
}

private let whyACommentIsRefused = "a comment stands here, which JSON has none of: delete it"

/// `jsonWithLines` of the text of a `one-gate.json`, or of the former program's description: its refusal of a comment says
/// where the reason of one goes there.
package func descriptionWithLines(_ text: Data) throws(JSONRefused) -> JSONWithLines {
  do { return try jsonWithLines(text) } catch {
    guard error.why == whyACommentIsRefused else { throw error }
    throw JSONRefused(
      line: error.line,
      why:
        "a comment stands here, which JSON has none of: write the reason as the \"why\" of the part, check or step "
        + "it is about, and delete the comment")
  }
}

/// Reads `text` as RFC 8259 writes JSON and nothing beside it: no comment, no comma after the last value, and no key
/// twice in one object, which the RFC leaves open and each reader takes another way.
package func jsonWithLines(_ text: Data) throws(JSONRefused) -> JSONWithLines {
  var reader = JSONReader(bytes: Array(text))
  return try reader.whole()
}

private struct JSONReader {
  /// Deeper than any description is; each level is a call, and a text of brackets alone would use up the stack.
  static let deepest = 64

  let bytes: [UInt8]
  var at = 0
  var line = 1
  var depth = 0

  init(bytes: [UInt8]) { self.bytes = bytes }

  private var next: UInt8? { at < bytes.count ? bytes[at] : nil }

  private func refused(_ why: String, line: Int? = nil) -> JSONRefused {
    JSONRefused(line: line ?? self.line, why: why)
  }

  mutating func whole() throws(JSONRefused) -> JSONWithLines {
    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
      throw refused(
        "the file starts with a byte order mark, which JSON has none of: delete its first 3 bytes")
    }
    if let bad = lineOfBytesThatAreNoUTF8() {
      throw refused("the line holds bytes that are no UTF-8: write the line again", line: bad)
    }
    try skipSpace()
    guard next != nil else { throw refused("the file holds no value: write an object, { … }") }
    let value = try value(after: "at the start of the file")
    try skipSpace()
    if next != nil {
      throw refused("\(found) stands after the end of the file's one value: delete it")
    }
    return value
  }

  private func lineOfBytesThatAreNoUTF8() -> Int? {
    var number = 1
    for line in bytes.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
      if String(validating: line, as: UTF8.self) == nil { return number }
      number += 1
    }
    return nil
  }

  /// What stands at the place reached: the word there, or its one character.
  private var found: String {
    guard let next else { return "the end of the file" }
    if next == UInt8(ascii: "\"") { return "a string" }
    let run = bytes[at...].prefix { $0 >= 0x80 || Self.isOfAWord(Character(Unicode.Scalar($0))) }
    let word = String(decoding: run, as: UTF8.self).prefix(while: Self.isOfAWord)
    if word.isEmpty {
      return String(decoding: bytes[at...].prefix(4), as: UTF8.self).first.map(String.init) ?? ""
    }
    return cutWithoutKeys(String(word), to: .firstCharacters(64)).text
  }

  private static func isOfAWord(_ character: Character) -> Bool {
    character.isLetter || character.isNumber || "_-.+".contains(character)
  }

  private mutating func skipSpace() throws(JSONRefused) {
    while let byte = next {
      switch byte {
      case UInt8(ascii: "\n"):
        line += 1
        at += 1
      case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r"): at += 1
      case UInt8(ascii: "/"), UInt8(ascii: "#"):
        throw refused(whyACommentIsRefused)
      default: return
      }
    }
  }

  private mutating func value(after place: String) throws(JSONRefused) -> JSONWithLines {
    let began = line
    switch next {
    case UInt8(ascii: "{"): return JSONWithLines(value: .object(try members()), line: began)
    case UInt8(ascii: "["): return JSONWithLines(value: .array(try elements()), line: began)
    case UInt8(ascii: "\""): return JSONWithLines(value: .string(try string()), line: began)
    case let digit?
    where digit == UInt8(ascii: "-") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(digit):
      return JSONWithLines(value: .number(try number()), line: began)
    default: break
    }
    let word = found
    let value: JSONWithLines.Value
    switch word {
    case "true": value = .bool(true)
    case "false": value = .bool(false)
    case "null": value = .null
    default:
      throw refused(
        "\(word) stands \(place), where a value has to: write a string in double quotes, a number, true, false, a list "
          + "[ … ] or an object { … }")
    }
    at += word.utf8.count
    return JSONWithLines(value: value, line: began)
  }

  private mutating func goDeeper() throws(JSONRefused) {
    depth += 1
    if depth > Self.deepest {
      throw refused(
        "lists and objects stand \(depth) deep here, and \(Self.deepest) is the most that is read")
    }
  }

  private mutating func elements() throws(JSONRefused) -> [JSONWithLines] {
    let began = line
    try goDeeper()
    at += 1
    var elements: [JSONWithLines] = []
    try skipSpace()
    if next == UInt8(ascii: "]") {
      at += 1
      depth -= 1
      return []
    }
    while true {
      elements.append(try value(after: "in the list opened on line \(began)"))
      if try goPastCommaOrEnd(closedBy: "]", of: "list", opened: began) { return elements }
    }
  }

  private mutating func members() throws(JSONRefused) -> [JSONWithLines.Member] {
    let began = line
    try goDeeper()
    at += 1
    var members: [JSONWithLines.Member] = []
    try skipSpace()
    if next == UInt8(ascii: "}") {
      at += 1
      depth -= 1
      return []
    }
    while true {
      guard next == UInt8(ascii: "\"") else {
        throw refused(
          "\(found) stands in the object opened on line \(began), where a key has to: write the key in double quotes"
        )
      }
      let keyLine = line
      let key = try string()
      if let first = members.first(where: { $0.key == key }) {
        throw refused(
          "the key \"\(key)\" is given twice in one object, first on line \(first.line): keep one of the two",
          line: keyLine)
      }
      try skipSpace()
      guard next == UInt8(ascii: ":") else {
        throw refused(
          "\(found) stands after the key \"\(key)\", where a colon has to: write \"\(key)\": and its value"
        )
      }
      at += 1
      try skipSpace()
      members.append(
        .init(key: key, line: keyLine, value: try value(after: "after the key \"\(key)\"")))
      if try goPastCommaOrEnd(closedBy: "}", of: "object", opened: began) { return members }
    }
  }

  /// Past the comma to the next value, or past the end of the list or object, where it answers true.
  private mutating func goPastCommaOrEnd(
    closedBy close: Character, of kind: String, opened: Int
  ) throws(JSONRefused) -> Bool {
    let valueEnded = line
    try skipSpace()
    if next == close.asciiValue {
      at += 1
      depth -= 1
      return true
    }
    guard next != nil else {
      throw refused(
        "the file ends within the \(kind) opened on line \(opened): close it with \(close)",
        line: valueEnded)
    }
    guard next == UInt8(ascii: ",") else {
      throw refused(
        "\(found) stands after a value of the \(kind) opened on line \(opened), where a comma or \(close) has to: write "
          + "a comma after the value that ends on line \(valueEnded), or close the \(kind)")
    }
    let commaLine = line
    at += 1
    try skipSpace()
    if next == close.asciiValue {
      throw refused(
        "a comma stands before the \(close) that closes the \(kind): delete the comma",
        line: commaLine)
    }
    return false
  }

  private mutating func number() throws(JSONRefused) -> String {
    let word = found
    guard word.wholeMatch(of: /-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?/) != nil else {
      throw refused(
        "\(word) is no number as JSON writes one: write it in decimal, with no zero or + before it")
    }
    at += word.utf8.count
    return word
  }

  private mutating func string() throws(JSONRefused) -> String {
    let began = line
    at += 1
    var text: [UInt8] = []
    while let byte = next {
      switch byte {
      case UInt8(ascii: "\""):
        at += 1
        return String(decoding: text, as: UTF8.self)
      case UInt8(ascii: "\\"): text += try escaped()
      case 0..<0x20:
        throw refused(
          byte == UInt8(ascii: "\n")
            ? "the string that starts here does not end on its line: end it with a double quote, or write \\n for a new "
              + "line in it"
            : "the string holds the control character U+\(hex(UInt32(byte))): write it \\u\(hex(UInt32(byte)))",
          line: began)
      default:
        text.append(byte)
        at += 1
      }
    }
    throw refused(
      "the file ends within the string that starts here: end it with a double quote", line: began)
  }

  private mutating func escaped() throws(JSONRefused) -> [UInt8] {
    at += 1
    guard let byte = next else {
      throw refused("the file ends within a string: end it with a double quote")
    }
    at += 1
    switch byte {
    case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): return [byte]
    case UInt8(ascii: "n"): return [0x0A]
    case UInt8(ascii: "t"): return [0x09]
    case UInt8(ascii: "r"): return [0x0D]
    case UInt8(ascii: "b"): return [0x08]
    case UInt8(ascii: "f"): return [0x0C]
    case UInt8(ascii: "u"):
      let first = try fourHexDigits()
      var scalar = first
      if (0xD800..<0xDC00).contains(first), bytes[at...].starts(with: Array("\\u".utf8)) {
        at += 2
        let second = try fourHexDigits()
        if (0xDC00..<0xE000).contains(second) {
          scalar = 0x10000 + (first - 0xD800) << 10 + (second - 0xDC00)
        }
      }
      guard let scalar = Unicode.Scalar(scalar) else {
        throw refused(
          "\\u\(hex(first)) is one half of a character and its other half is not beside it: write the character itself"
        )
      }
      return Array(String(Character(scalar)).utf8)
    default:
      throw refused(
        "\\\(String(decoding: bytes[(at - 1)...].prefix(4), as: UTF8.self).prefix(1)) is no escape of JSON's: write "
          + "\\\\ for a backslash")
    }
  }

  private mutating func fourHexDigits() throws(JSONRefused) -> UInt32 {
    let digits = bytes[at...].prefix(4)
    guard digits.count == 4, digits.allSatisfy({ Character(Unicode.Scalar($0)).isHexDigit }),
      let value = UInt32(String(decoding: digits, as: UTF8.self), radix: 16)
    else { throw refused("\\u is to be followed by four hexadecimal digits, as \\u00e9") }
    at += 4
    return value
  }

  private func hex(_ value: UInt32) -> String {
    let digits = String(value, radix: 16)
    return String(repeating: "0", count: max(0, 4 - digits.count)) + digits
  }
}

package func quotedInJSON(_ text: String) -> String {
  var quoted = "\""
  for scalar in text.unicodeScalars {
    switch scalar {
    case "\"": quoted += "\\\""
    case "\\": quoted += "\\\\"
    case "\n": quoted += "\\n"
    case "\t": quoted += "\\t"
    case "\r": quoted += "\\r"
    case "\u{0}"..<" ":
      let digits = String(scalar.value, radix: 16)
      quoted += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
    default: quoted.unicodeScalars.append(scalar)
    }
  }
  return quoted + "\""
}
