import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private struct Finding: Equatable {
  let line: String
  let what: String
  let fix: String
}

/// What the rule alone finds in the text.
private func found(in text: String) -> [Finding] {
  swiftFindings(in: text, of: "A.swift", builtOnMacOS: false, by: [.escapeByScalars]).map {
    let lines = $0.split(separator: "\n", maxSplits: 1)
    return Finding(
      line: String(lines[0].split(separator: ":")[1]), what: String(lines[0]),
      fix: lines.count > 1 ? String(lines[1]) : "")
  }
}

/// The calls that take a text's place, as the finding prints them.
private func mended(_ call: String) throws -> String {
  let one = try #require(found(in: "let a = text\(call)\n").first)
  return String(try #require(one.fix.firstMatch(of: /fix: write (.*) in its place/)).output.1)
}

private func split(_ quote: String, _ replacement: String) -> String {
  ".unicodeScalars.split(separator: \(quote), omittingEmptySubsequences: false).map(String.init)"
    + ".joined(\(replacement.isEmpty ? "" : "separator: \(replacement)"))"
}

@Test(arguments: [
  (#".replacing("'", with: "'\\''")"#, split(#""'""#, #""'\\''""#)),
  (#".replacing("'", with: other)"#, split(#""'""#, "other")),
  (#".replacing("'", with: "")"#, split(#""'""#, "")),
  (#".replacingOccurrences(of: "\"", with: "\"\"")"#, split(#""\"""#, #""\"\"""#)),
  (#".replacingOccurrences(of: "\"", with: "", options: [])"#, split(#""\"""#, "")),
  (#".replacingOccurrences(of: "\"", with: "", options: [ ])"#, split(#""\"""#, "")),
  // each way a literal is written, and each quote
  (##".replacing(#"""#, with: x)"##, split(#""\"""#, "x")),
  (#".replacing("\u{27}", with: x)"#, split(#""'""#, "x")),
  (#".replacing("\\", with: x)"#, split(#""\\""#, "x")),
  (##".replacing(#"\"#, with: x)"##, split(#""\\""#, "x")),
  (".replacing(\"`\", with: x)", split("\"`\"", "x")),
  (".replacing(\"\"\"\n'\n\"\"\", with: x)", split(#""'""#, "x")),
  // in a row: all of it from the first quote to the last, in its order
  (
    #".replacing("\\", with: "\\\\").replacing("'", with: "\\'")"#,
    split(#""\\""#, #""\\\\""#) + split(#""'""#, #""\\'""#)
  ),
  (
    #".replacing("a", with: "b").replacing("\\", with: "\\\\").replacing("\n", with: "\\n").replacingOccurrences(of: "\"", with: "\\\"").replacing("\t", with: "\\t")"#,
    split(#""\\""#, #""\\\\""#) + #".replacing("\n", with: "\\n")"# + split(#""\"""#, #""\\\"""#)
  ),
])
func aQuoteReplacedByCharactersIsFoundWithItsMend(call: String, mend: String) throws {
  #expect(try mended(call) == mend)
}

@Test(arguments: [
  // of several characters, of another, and of a quote with its mark
  #"text.replacing("\"build\"", with: "x")"#, #"text.replacing("a", with: "'")"#,
  #"text.replacing("'\u{301}", with: "x")"#, #"text.replacing("", with: "'")"#,
  #"text.replacing("\(quote)", with: "x")"#,
  #"text.unicodeScalars.replacing("'".unicodeScalars, with: "''".unicodeScalars)"#,
  // each of these finds the quote
  #"text.replacingOccurrences(of: "'", with: "''", options: .literal)"#,
  #"text.replacingOccurrences(of: "'", with: "''", options: [.regularExpression])"#,
  #"text.replacing(/'/.matchingSemantics(.unicodeScalar), with: "''")"#,
])
func whatEscapesNoQuoteByCharactersIsPassedOver(expression: String) {
  #expect(found(in: "let a = \(expression)\n") == [])
}

@Test func theLineIsThatOfTheFirstCallOfTheRowAndEachIsToldOnce() {
  let found = found(
    in: """
      let a =
        text
        .replacing("a", with: "b")
        .replacing("\\\\", with: x)
        .replacing(
          "'",
          with: y)
      let b = "\\(text.replacing("'", with: text.replacing("\\"", with: "")))"
      """)
  #expect(found.map(\.line) == ["4", "8", "8"])
  #expect(
    found.first?.what.contains(
      #": .replacing("\\", with: x).replacing("'", with: y) looks for \ and ' by"#)
      == true, "\(found)")
}

private let aSubstringIsWanted = "Substring(…) around it where a Substring is wanted"

private func conditionBefore(on text: String) -> String {
  "; where a condition before the line to mend gives the text back bare because it finds no quote in it, as "
    + "contains(where: { $0 == \"'\" }), that one is asked of \(text)unicodeScalars too, where $0.isWhitespace is "
    + "$0.properties.isWhitespace and \"…\".contains($0) is \"…\".unicodeScalars.contains($0); one that looks for a "
    + "pattern, as contains(/['\"]/), stays on the text, and the pattern gets .matchingSemantics(.unicodeScalar); one "
    + "that gives it back because each Character is of a list of safe ASCII ones, as "
    + "allSatisfy({ $0.isASCII && $0.isLetter }) or wholeMatch(of: /[a-z]+/), is right as it is; isLetter alone or \\w "
    + "is no such list, as a Character of theirs may hold a quote (U+0D4E before it): write $0.isASCII && $0.isLetter, "
    + "or [A-Za-z0-9_] for \\w"
}

private let aLetterThatHoldsAQuote = "\u{D4E}'"

/// As every finding says it, and why it gives the ASCII list to write in place of either.
@Test func aCharacterThatIsALetterMayHoldAQuote() {
  let one = aLetterThatHoldsAQuote
  #expect(one.count == 1)
  #expect(one.first?.isLetter == true)
  #expect(one.wholeMatch(of: /\w/) != nil)
  #expect(!one.allSatisfy { $0.isASCII && $0.isLetter })
  #expect(one.wholeMatch(of: /[A-Za-z0-9_]/) == nil)
}

private let aSubstringOfAChain =
  "( before the first name of the chain, ) after this, and .map { Substring($0) } after the ) where a Substring is wanted"

private let ofASubstring = "with Substring(…) around what is given to"

private func isASubstring(_ text: String) -> String {
  "\(ofASubstring) \(text) where that is a Substring"
}

private let mapped = "and .map { Substring($0) } after the ) where that is a Substring"

private let beforeTheMark =
  "what stands there now before the ? of ?.replace for each … beside the ="

/// The line that takes the ' out of a text of an optional chain.
private func unwrapped(_ text: String) -> String {
  "if let unwrapped = \(text) { \(text) = unwrapped\(split(#""'""#, "")) }"
}

@Test(arguments: [
  (
    #"text.replace("'", with: "''")"#,
    "write text = text\(split(#""'""#, #""''""#)) in its place, \(ofASubstring) text where"
  ),
  (#"self.a[0].replace("'", with: "")"#, "write self.a[0] = self.a[0]\(split(#""'""#, "")) in its"),
  (#"replace("'", with: "")"#, "write self = \(split(#""'""#, "").dropFirst()) in its place"),
  (#"text?.replace("'", with: "")"#, "write text = text?\(split(#""'""#, "")) in its place"),
  // what is on the right of the = is no Optional where the text is one of a chain
  (
    #"a?.b.replace("'", with: "")"#,
    "write \(unwrapped("a?.b")) in its place, \(isASubstring("a?.b")); where"
  ),
  (
    #"a?.b?.replace("'", with: "")"#,
    "write \(unwrapped("a?.b")) in its place, \(isASubstring("a?.b")); where"
  ),
  (
    "a?\n  .b.replace(\"'\", with: \"\")",
    "write \(unwrapped("…")) in its place, \(isASubstring("…")), and what stands there now for each …; where"
  ),
  // of several lines with a ? at their end, which each … leaves out
  (
    "text\n  .b?.replace(\"'\", with: \"\")",
    "write … = …?\(split(#""'""#, "")) in its place, with (…) around what is given to … \(mapped), and \(beforeTheMark); where"
  ),
  (
    "text\n  .b?.replace(\"'\", with: f {\n  1\n})",
    "\(beforeTheMark), and what stands there now for each other …; where"
  ),
  // a ? that is no chain's leaves the text what it was
  (
    #"a[b ?? c].replace("'", with: "")"#,
    "\(ofASubstring) a[b ?? c] where that is a Substring; where"
  ),
  (
    #"_ = (a ?? b).replacing("'", with: "")"#, "in its place, with \(aSubstringIsWanted); where"
  ),
  // Substring(…) takes no Optional
  (
    #"text?.replace("'", with: "")"#,
    "with (…) around what is given to text and .map { Substring($0) } after the ) where that is a Substring; where"
  ),
  (#"_ = rest?.replacing("'", with: "")"#, "in its place, with \(aSubstringOfAChain); where"),
  (
    #"_ = a?[0]!.b().c.replacing("'", with: "")"#, "in its place, with \(aSubstringOfAChain); where"
  ),
  (#"_ = replacing("'", with: "")"#, "write \(split(#""'""#, "").dropFirst()) in its place"),
  (#"_ = text.replacing("'", with: x)"#, "in its place, with String(x) for x where that is a Sub"),
  (#"_ = text.replacing("'", with: "")"#, "in its place, with \(aSubstringIsWanted); where a cond"),
  // … is told of where something was cut, and not where the code has it
  (
    #"_ = text.replacing("'", with: "…")"#,
    #""…") in its place, with \#(aSubstringIsWanted); where"#
  ),
  (
    "text\n  .b.replace(\"'\", with: \"\")",
    "write … = ….unicodeScalars.split(separator: \"'\", omittingEmptySubsequences: false).map(String.init).joined() in "
      + "its place, with Substring(…) around what is given to … where that is a Substring, and what stands there now for "
      + "each …" + conditionBefore(on: "the text's ")
  ),
  // the condition that is asked before the call is not reached
  (#"_ = a.b.replacing("'", with: "")"#, conditionBefore(on: "a.b.")),
  (#"_ = replacing("'", with: "")"#, conditionBefore(on: "")),
  (
    "_ = text.replacing(\"'\", with: f {\n  1\n})",
    "separator: …) in its place, with String(…) for … where that is a Substring, and \(aSubstringIsWanted), and what stands there now for each …;"
  ),
])
func theMendIsWrittenForWhereTheCallStands(line: String, fix: String) throws {
  #expect(try #require(found(in: "\(line)\n").first).fix.contains(fix))
}

/// The whole of a call's finding, as a word too many in it is no fault that a part of it shows.
@Test(arguments: [
  // of several lines is what is not in the mend: the quote, or what the call is called on
  (
    ".replacing(\"\"\"\n'\n\"\"\", with: x)", "text", ".replacing(…, with: x)",
    split(#""'""#, "x"),
    ", with String(x) for x where that is a Substring, and \(aSubstringIsWanted)", "text."
  ),
  (
    #".replacing("'", with: "")"#, "text\n  .b", #".replacing("'", with: "")"#, split(#""'""#, ""),
    ", with \(aSubstringIsWanted)", "the text's "
  ),
  // it gives a String, and so does its mend
  (
    #".replacingOccurrences(of: "'", with: "")"#, "text",
    #".replacingOccurrences(of: "'", with: "")"#, split(#""'""#, ""), "", "text."
  ),
])
func theFindingOfACallSaysNoMoreThanIsToBeWritten(
  call: String, base: String, told: String, mend: String, notes: String, asked: String
) {
  #expect(
    found(in: "_ = \(base)\(call)\n") == [
      Finding(
        line: base.contains("\n") ? "2" : "1",
        what:
          "A.swift:\(base.contains("\n") ? "2" : "1"): \(told) looks for ' by Characters, and one with a "
          + "combining mark after it (U+0301) is another Character: it is passed over, and what reads the text by "
          + "bytes, a shell or a database, takes it for a quote or a backslash of its own [escape-by-scalars]",
        fix: "  fix: write \(mend) in its place\(notes)" + conditionBefore(on: asked))
    ])
}

private func function(_ body: String, of type: String = "String") -> String {
  "func f(_ text: \(type)) -> String {\n  var out = \"\"\n\(body)\n  return out\n}\n"
}

/// A loop over what is seen to be a String, which writes an escape where its element is a quote.
@Test(arguments: [
  (#"for c in text { if c == "'" { out += "'\\''" } else { out.append(c) } }"#, "'"),
  (#"for c in text { if "'" == c { out += "'" + "\\'" + "'" } else { out.append(c) } }"#, "'"),
  (#"for c in text { if c == "\"" || c == "\\" { out += "\\" }; out.append(c) }"#, "\" and \\"),
  (
    #"for c in text { if c == "\"" { out += "\\" }; if c == "\\" { out += "\\" }; out.append(c) }"#,
    "\" and \\"
  ),
  (#"for c in text { if "\"\\".contains(c) { out.append("\\") }; out.append(c) }"#, "\" and \\"),
  (#"for c in text { if "\"\\".contains(c) { out += "\\\(c)" } }"#, "\" and \\"),
  (
    #"for c in text { switch c { case "\\": out += "\\\\"; case "\"": out += "\\\""; default: out.append(c) } }"#,
    "\\ and \""
  ),
])
func aLoopThatEscapesAQuoteByCharactersIsFound(body: String, quotes: String) throws {
  for type in ["String", "inout Substring", "some StringProtocol"] {
    let one = try #require(found(in: function(body, of: type)).first, "\(type)")
    #expect(one.line == "3")
    #expect(one.what.contains(" over text looks for \(quotes) by Characters"), "\(one)")
    #expect(one.fix.contains("fix: go over text.unicodeScalars in place of text, and"), "\(one)")
  }
  let own = body.replacing("text", with: "self")
  #expect(found(in: "extension String {\n  func f() { \(own) }\n}\n").count == 1)
  // of a type that is not written, and of a name declared twice, nothing is known
  for type in ["[Character]", "String.UnicodeScalarView", "T"] {
    #expect(found(in: function(body, of: type)) == [], "\(type)")
  }
  #expect(found(in: function("let text = text.unicodeScalars; \(body)")) == [])
  #expect(found(in: "struct A {\n  let text: String\n  func f() { \(body) }\n}\n") == [])
}

private let loop = #"for c in scalars { if c == "'" { out += "'\\''" } }"#

/// Each has the name declared as a String where the loop cannot see it, so that the name it goes over is of another file,
/// and may be a view of scalars.
@Test(arguments: [
  "func f() { \(loop) }\nfunc g(scalars: String) {}",
  "func f() { \(loop) }\nstruct A {\n  let scalars: String\n  func g(scalars: String) {}\n}",
  "func f() { \(loop) }\nvar g: Int { let scalars = \"a\"; return scalars.count }",
  "func f() {\n  func g(scalars: String) {}\n  \(loop)\n}",
  "func f() {\n  let g = { (scalars: String) in 1 }\n  \(loop)\n}",
  "func f() {\n  struct A { let scalars: String }\n  \(loop)\n}",
  "func f() {\n  if a { let scalars: String = b; g(scalars) }\n  \(loop)\n}",
  "func f() {\n  switch a { case 1: let scalars: String = b; default: \(loop) }\n}",
  // Swift takes the name for another's up to where the function declares it
  "func f() {\n  \(loop)\n  let scalars: String = b\n}",
  // of a text's name another thing is told in a block, a condition or a clause around the loop
  "func f(scalars: String) {\n  if a { let scalars = b; \(loop) }\n}",
  "func f(scalars: String) {\n  if let scalars = b { \(loop) }\n}",
  "func f(scalars: String) {\n  while case .some(let scalars) = b { \(loop) }\n}",
  "func f(scalars: String) {\n  guard let scalars = b else { return }\n  \(loop)\n}",
  "func f(scalars: String) {\n  for scalars in b { \(loop) }\n}",
  "func f(scalars: String) {\n  switch a { case .b(let scalars): \(loop); default: break }\n}",
  "func f(scalars: String) {\n  do { try g() } catch let scalars { \(loop) }\n}",
  "func f(scalars: String) {\n  g { scalars in \(loop) }\n}",
  "func f(scalars: String) {\n  g { [scalars = b] in \(loop) }\n}",
  "let scalars = \"a\"\nvar g: Int { get { 1 } set(scalars) { \(loop) } }",
  "func f(scalars: [Character]) {\n  if let scalars: String = b { g(scalars) } else { \(loop) }\n}",
  "func f(scalars: [Character]) {\n  guard let scalars: String = b else { \(loop); return }\n}",
])
func aNameDeclaredWhereTheLoopCannotSeeItIsNotTheLoops(text: String) {
  #expect(found(in: "\(text)\n") == [], "\(text)")
}

@Test(arguments: [
  "func f(scalars: String) { g { \(loop) } }",
  "func f(scalars: Swift\n  .String) { \(loop) }",
  "func f(scalars: String) {\n  func g(scalars: [Character]) {}\n  \(loop)\n}",
  "func f() {\n  let scalars: String = b\n  if a { g() } else { \(loop) }\n}",
  "func f(scalars: String) {\n  if let scalars = b { g(scalars) }\n  \(loop)\n}",
  "func f(scalars: String) {\n  while let scalars = b { g(scalars) }\n  \(loop)\n}",
  "func f(scalars: String) {\n  for scalars in b { g(scalars) }\n  \(loop)\n}",
  "func f(scalars: String) {\n  do { try g() } catch let scalars { g(scalars) }\n  \(loop)\n}",
  "func f() {\n  g { (scalars: String) in \(loop) }\n}",
  "var g: Int {\n  let scalars = \"a\"\n  \(loop)\n}",
  "func f() { \(loop) }\nlet scalars: String = b",
  "#if os(Linux)\n  func f() { \(loop) }\n  let scalars: String = b\n#endif",
  // of two of one name the inner one, and the outer one where the inner does not stand
  "func f(scalars: String) {\n  if a { let scalars: String = b; \(loop) }\n}",
  "func f(scalars: [Character]) {\n  if a { let scalars: String = b; \(loop) }\n}",
  "func f(scalars: [Character]) {\n  g { (scalars: String) in \(loop) }\n}",
  "func f(scalars: String) {\n  if let scalars = b { g(scalars) } else { \(loop) }\n}",
  "func f(scalars: String) {\n  if let scalars = b { g(scalars) } else if a { \(loop) }\n}",
  "func f(scalars: String) {\n  guard let scalars = b else { \(loop); return }\n}",
  "func f(scalars: String) {\n  g { [scalars] in \(loop) }\n}",
  "func f(scalars: String) {\n  let scalars = { \(loop) }()\n}",
  "func f() {\n  guard let scalars: String = b else { return }\n  \(loop)\n}",
  "func f() {\n  if let scalars: String = b, g({ \(loop) }) {}\n}",
  "func f() {\n  #if os(Linux)\n    let scalars = \"a\"\n  #else\n    let scalars = \"b\"\n  #endif\n  \(loop)\n}",
])
func aNameDeclaredWhereTheLoopSeesItIsTheLoops(text: String) {
  #expect(found(in: "\(text)\n").count == 1, "\(text)")
}

/// The whole of it, as an agent goes by its words: what of a loop over Characters is not so of one over scalars too.
@Test func theFindingOfALoopSaysAllThatIsToBeWritten() {
  let body = #"for c in text { if c == "'" { out += "'\\''" } else { out.append(c) } }"#
  #expect(
    found(in: function(body)) == [
      Finding(
        line: "3",
        what:
          "A.swift:3: the loop over text looks for ' by Characters, and one with a combining mark after it (U+0301) "
          + "is another Character: it is passed over, and what reads the text by bytes, a shell or a database, takes it "
          + "for a quote or a backslash of its own [escape-by-scalars]",
        fix:
          "  fix: go over text.unicodeScalars in place of text, and append c to a String named out by "
          + "out.unicodeScalars.append(c); String(c) stays as it is, a property of a Character is asked of Character(c) "
          + "or of c.properties, \"…\".contains(c) is \"…\".unicodeScalars.contains(c), and what counts Characters "
          + "is counted apart, over text; \"\\r\\n\" is one Character and two scalars, so a branch for \"\\n\" now meets it too"
          + conditionBefore(on: "text."))
    ])
}

/// Each reads quotes, escapes them by scalars, or escapes no quote.
@Test(arguments: [
  #"for c in text.unicodeScalars { if c == "'" { out += "'\\''" } }"#,
  #"for c in text { if c == "'" { open.toggle() } }"#,
  #"for c in text { if c == "'" { throw Refused("a ' in \(text)") } }"#,
  #"for c in text { if c == "'" { tokens.append("'") } }"#,
  #"for c in text { if c == "\\" { out += "\\" } }"#,
  // a literal that is compared, looked for or printed
  #"for c in text { if c == "\"" { if previous != "\\" { open.toggle() } }; previous = c }"#,
  #"for c in text { switch c { case "'": if last == "\\" { n += 1 }; default: break } }"#,
  #"for c in text { if c == "'" { print("\\") } }"#,
  #"for c in text { if c == "'" { guard last != "\\" else { return "" }; n += 1 } }"#,
  #"for c in text { if c == "'" { isEscaped = last == "\\" } }"#,
  // another Character, and another name
  #"for c in text { if c == "a" { out += "\\'" } }"#,
  #"for c in text { if other == "'" { out += "\\'" } }"#,
  // what is escaped here is no quote
  #"for c in text { if c != "'" { out += "\\'" } }"#,
])
func aLoopThatEscapesNoQuoteByCharactersIsPassedOver(body: String) {
  #expect(found(in: function(body)) == [])
}

/// The shapes under "Not seen" in README.md, in its order. A rule that comes to see one is right to, and README.md then
/// names it no longer.
@Test(arguments: [
  #"guard text.contains(where: { $0 == "'" }) else { return text }"#,
  #"if text.allSatisfy({ $0.isASCII && $0.isLetter }) { return text }"#,
  #"if text.wholeMatch(of: /[a-z]+/) != nil { return text }"#,
  #"out = Array(text).replacing("'", with: "")"#,
  #"out = String(ContiguousArray(text).replacing("a", with: "b").replacing("'", with: ""))"#,
  #"out = String([Character](text).replacing("'", with: ""))"#,
  #"out = String(Array<Character>(text).replacing("'", with: ""))"#,
  #"out = text.replacing("'", with: x, maxReplacements: 2)"#,
  #"out = text.replacing("'", with: x, subrange: r)"#,
  #"out = text.replacingOccurrences(of: "'", with: x, range: r)"#,
  #"out = text.replacingOccurrences(of: "'", with: "''", options: .backwards)"#,
  #"out = text.replacing(quote, with: x)"#, #"out = text.replacing(["'"], with: ["'", "'"])"#,
  #"out = text.replacing(/'/, with: x)"#, #"out = text.replacing(/['"]/, with: x)"#,
  #"out = text.components(separatedBy: "'").joined(separator: "''")"#,
  #"out = text.split(separator: "'", omittingEmptySubsequences: false).joined(separator: "''")"#,
  #"out = text.map { $0 == "'" ? "'\\''" : String($0) }.joined()"#,
  #"out = String(text.flatMap { $0 == "'" ? "''" : String($0) })"#,
  #"out = text.compactMap { $0 == "'" ? "''" : String($0) }.joined()"#,
  #"out = text.reduce(into: "") { if $1 == "'" { $0 += "\\'" } else { $0.append($1) } }"#,
  #"for c in text { out += c == "'" ? "\\'" : String(c) }"#,
  #"for c in text where c == "'" { out += "\\'" }"#,
  #"for c in text { if c == "'" { if isQuoted { out += "\\'" } } else { out.append(c) } }"#,
  #"for c in text { if c == "'" { out = out + "\\'" } else { out.append(c) } }"#,
  #"for c in text { if ["'"].contains(c) { out += "\\'" } else { out.append(c) } }"#,
  #"for c in text { if c != "'" { out.append(c) } else { out += "\\'" } }"#,
  #"for c in text { if case "'" = c { out += "\\'" } else { out.append(c) } }"#,
  #"for c in text { guard c == "'" else { out.append(c); continue }; out += "\\'" }"#,
  #"var rest = text[...]; while let c = rest.popFirst() { if c == "'" { out += "\\'" } }"#,
  "out = text.filter { $0 != \"`\" }", #"out.removeAll { $0 == "'" }"#,
  #"for c in one.text { if c == "'" { out += "\\'" } else { out.append(c) } }"#,
  #"for c in read() { if c == "'" { out += "\\'" } else { out.append(c) } }"#,
  #"for i in text.indices { if text[i] == "'" { out += "\\'" } else { out.append(text[i]) } }"#,
  #"out = quoted { one in for c in one { if c == "'" { out += "\\'" } else { out.append(c) } } }"#,
  #"for c in text { if c == "\"" { out += "&quot;" } else { out.append(c) } }"#,
  #"for c in text { if c == "'" { out += "%27" } else { out.append(c) } }"#,
  #"for c in text { if c == "$" { out += "\\$" } else { out.append(c) } }"#,
  #"for c in text { if c == "\n" { out += "\\n" } else { out.append(c) } }"#,
  #"for c in text { if c == "&" { out += "&amp;" } else { out.append(c) } }"#,
  #"changed.replaceOccurrences(of: "'", with: "''", options: [], range: all)"#,
  #"if text.contains("'") { throw Refused("a ' in \(text)") }"#,
])
func whatReadmeNamesAsNotSeenIsPassedOver(body: String) {
  #expect(found(in: function(body)) == [])
}

/// README.md says so, and what to do there.
@Test(arguments: ["characters", "ArraySlice(text)", "Array(text).dropFirst()"])
func anArrayThatTheSyntaxDoesNotTellIsFoundAllTheSame(array: String) {
  #expect(found(in: "let a = \(array).replacing(\"'\", with: \"\")\n").count == 1)
}

/// The texts a shell is to read back: a `'`, a `"` and a `\` with a mark after each, one at the end, two in a row. The
/// last is one Character, a letter.
private let texts = [
  "it's", "a'\u{301}; echo b; '", "'\u{301}'", "at the end'", "two''in a row",
  "a\"\u{301}b; echo c", "\\\u{301}\"\u{301}", "\\'\"", "\r\n'\"", "", aLetterThatHoldsAQuote,
]

/// A way to quote a text for a shell, which breaks at `quote` where a mark stands after it.
private struct Quoting {
  let quote: String
  /// The body of a function of `text`.
  let before: String
  /// The same with what its finding says done.
  let mended: String
  /// The texts that its condition gives back bare, though a shell reads them otherwise.
  var givenBackBare: Set<String> = []

  /// `body` is given the call, or the statement, that its finding names, and then the one it says to write.
  init(_ quote: String, _ call: String, in body: (String) -> String) throws {
    self.quote = quote
    before = body(call)
    let finding = try #require(found(in: before + "\n").first)
    mended = body(
      String(try #require(finding.fix.firstMatch(of: /fix: write (.*?) in its place/)).output.1))
  }

  /// In single quotes, but for a text that `condition` gives back bare: the condition is mended by the words of the
  /// finding too.
  init(givingBackBareBy condition: String, though givenBackBare: Set<String>) throws {
    func body(_ condition: String, _ call: String) -> String {
      "if \(condition) { return text }; return \(inSingleQuotes("text\(call)"))"
    }
    quote = "'"
    self.givenBackBare = givenBackBare
    before = body(condition, single)
    let fix = try #require(found(in: before + "\n").first).fix
    let call = try #require(fix.firstMatch(of: /fix: write (.*?) in its place/)).output.1
    let scalars = try #require(
      fix.firstMatch(
        of: /that one is asked of (\S+) too, where (\S+) is (\S+) and "…"(\S+) is "…"(\S+);/)
    ).output
    let semantics = try #require(fix.firstMatch(of: /and the pattern gets (\S+);/)).output.1
    let lists = try #require(fix.firstMatch(of: /before it\): write (.+), or (\S+) for (\S+)$/))
      .output
    var asked = condition
    if condition.contains("contains(where:") {
      asked = asked.replacing("text.", with: "\(scalars.1).")
        .replacing(scalars.2, with: scalars.3).replacing("\"\(scalars.4)", with: "\"\(scalars.5)")
    } else if condition.contains("contains(/") {
      asked = asked.replacing("/)", with: "/\(semantics))")
    } else {
      asked = asked.replacing("$0.isLetter", with: lists.1).replacing(lists.3, with: lists.2)
    }
    try #require(asked != condition)
    mended = body(asked, String(call))
  }

  /// A loop over `text` that appends `c` to `out`, by the words of its finding.
  init(_ quote: String, loop: String) throws {
    self.quote = quote
    before = loop
    let finding = try #require(found(in: function(loop)).first)
    let said = try #require(
      finding.fix.firstMatch(
        of: /go over (\S+) in place of (\S+), and append (\S+) to a String named out by (\S+);/))
    let (source, text, element, append) = (
      String(said.output.1), String(said.output.2), String(said.output.3), String(said.output.4)
    )
    let contains = try #require(finding.fix.firstMatch(of: /, "…"(\S+) is "…"(\S+),/)).output
    mended = loop.replacing("in \(text) ", with: "in \(source) ")
      .replacing("out.append(\(element))", with: append)
      .replacing("\"\(contains.1)", with: "\"\(contains.2)")
  }

  /// Whether a shell reads `text` otherwise: it is given back bare, or a quote in it is no Character of its own.
  func breaks(_ text: String) -> Bool {
    let scalars = text.unicodeScalars.filter { String($0) == quote }
    return givenBackBare.contains(text)
      || scalars.count != text.filter { String($0) == quote }.count
  }
}

private func inSingleQuotes(_ text: String) -> String { "\"'\" + \(text) + \"'\"" }

private let single = #".replacing("'", with: "'\\''")"#
private let double = #".replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")"#

private func waysToQuote() throws -> [Quoting] {
  [
    try Quoting("'", single) { inSingleQuotes("text\($0)") },
    try Quoting("'", #".replacingOccurrences(of: "'", with: "'\\''")"#) {
      inSingleQuotes("text\($0)")
    },
    try Quoting("'", single) { inSingleQuotes("(Optional(text)?\($0) ?? \"\")") },
    try Quoting("'", single) { inSingleQuotes("text[...]\($0)") },
    // as the finding says where a Substring is wanted of an optional chain
    try Quoting("'", single) { call in
      "var rest: Substring? = text[...]; rest = (rest?\(call)).map { Substring($0) }; "
        + "return \(inSingleQuotes("(rest ?? \"\")"))"
    },
    try Quoting("'", #"own.replace("'", with: "'\\''")"#) {
      "var own = text; \($0); return \(inSingleQuotes("own"))"
    },
    try Quoting("'", #"box?.own.replace("'", with: "'\\''")"#) {
      "struct Box { var own: String }; var box: Box? = Box(own: text); \($0); "
        + "return \(inSingleQuotes("(box?.own ?? \"\")"))"
    },
    // a \ and a ", each with a mark, are in the list, and neither is found
    try Quoting(
      givingBackBareBy:
        #"!text.contains(where: { $0 == "'" || $0.isWhitespace || "\"\\;".contains($0) })"#,
      though: ["\\\u{301}\"\u{301}"]),
    try Quoting(
      givingBackBareBy: #"!text.contains(/['"\\\s;]/)"#, though: ["\\\u{301}\"\u{301}"]),
    try Quoting(
      givingBackBareBy: "text.allSatisfy({ $0.isLetter })", though: [aLetterThatHoldsAQuote]),
    try Quoting(
      givingBackBareBy: #"text.wholeMatch(of: /\w+/) != nil"#, though: [aLetterThatHoldsAQuote]),
    try Quoting("\"", double) { "\"\\\"\" + text\($0) + \"\\\"\"" },
    // two places that a compiler may give up on for their time: a row in an interpolation in a ? : in a closure, and a
    // call after a ? : between two +
    try Quoting("\"", double) { call in
      #"[text].map { one in one.isEmpty ? "\"\"" : "\"\(one\#(call))\"" }.joined()"#
    },
    try Quoting("'", single) { inSingleQuotes("(text.isEmpty ? \"\" : \"\") + text\($0)") },
    try Quoting(
      "'",
      loop:
        #"var out = ""; for c in text { if c == "'" { out += "'\\''" } else { out.append(c) } }; return "'" + out + "'""#
    ),
    try Quoting(
      "'",
      loop:
        #"var out = ""; for c in text { if "'".contains(c) { out += "'\\''" } else { out.append(c) } }; return "'" + out + "'""#
    ),
    try Quoting(
      "\"",
      loop:
        #"var out = ""; for c in text { switch c { case "\"", "\\": out += "\\"; out.append(c); default: out.append(c) } }; return "\"" + out + "\"""#
    ),
  ]
}

/// A program that prints a command of a shell which prints a text of `texts`, quoted by a function: the two are given by
/// their numbers.
private func program(_ bodies: [String]) -> String {
  let list = texts.map { text in
    "\"" + text.unicodeScalars.map { "\\u{\(String($0.value, radix: 16))}" }.joined() + "\""
  }
  let functions = bodies.map { "{ (text: String) -> String in \($0) }" }
  return """
    let quoted: [(String) -> String] = [
      \(functions.joined(separator: ",\n  "))
    ]
    let texts = [\(list.joined(separator: ", "))]
    let numbers = CommandLine.arguments.dropFirst().compactMap { Int($0) }
    guard numbers.count == 2 else { fatalError("give the number of a function and that of a text") }
    print("printf '<%s>'", quoted[numbers[0]](texts[numbers[1]]))

    """
}

/// What a shell prints of each text by each function, each by itself, the program built by the standard's settings.
private func readBack(_ bodies: [String], after imported: String = "") throws -> [[String]] {
  try inFolder { folder in
    try write(["main.swift": imported + program(bodies)], in: folder)
    try buildByTheStandard(in: folder)
    return try atOnce(Array(bodies.indices)) { body in
      try texts.indices.map { text in
        let script = try answer(["\(folder)/main", "\(body)", "\(text)"], in: folder)
        return try attemptInOneLog(["/bin/sh", "-c", script], in: folder).log
      }
    }
  }
}

/// Before the mend a text comes back changed where `breaks` says so, and as it was elsewhere. The
/// mend needs no Foundation, which `replacingOccurrences` does.
@Test func aShellReadsBackEachTextOnceItsQuotingIsMendedAsTheFindingSays() throws {
  let ways = try waysToQuote()
  let before = try readBack(ways.map(\.before), after: "import Foundation\n")
  let after = try readBack(ways.map(\.mended))
  for (number, way) in ways.enumerated() {
    for (at, text) in texts.enumerated() {
      let wanted = Array("<\(text)>".utf8)
      // Foundation of Linux finds the quote of that letter, and no mend hangs on whether it does
      if text != aLetterThatHoldsAQuote || !way.before.contains("replacingOccurrences") {
        let isChanged = Array(before[number][at].utf8) != wanted
        #expect(isChanged == way.breaks(text), "\(way.before) of \(text.debugDescription)")
      }
      #expect(Array(after[number][at].utf8) == wanted, "\(way.mended) of \(text.debugDescription)")
    }
  }
}
