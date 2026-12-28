import Testing

@testable import OneGate

/// A run of some thousand combining marks, of two classes, which a comparison of texts has to put in order.
private let marks = String(repeating: "\u{301}\u{316}", count: 2000)

/// The header ends at its second fence, blank lines before the title and at the end are left out, and what stands between is
/// kept. A CR before an LF makes one character with it, which ends no line.
@Test func aFindingsFileIsReadByItsLines() throws {
  let finding = try #require(
    Finding(
      id: "kite/a",
      file: "---\nstate: open\nkind:   range\n---\n\n# A\r\nB\n\nOne\r\ntwo\n\r\n\n---\n\n\n"))
  #expect(finding.title == "A\r\nB")
  #expect(finding["kind"] == "range")
  #expect(
    finding.file == "---\nstate: open\nkind:   range\n---\n# A\r\nB\n\nOne\r\ntwo\n\r\n\n---\n")
}

/// Its fences and lines are ended by LF alone.
@Test(arguments: [
  "---\r\nstate: open\r\n---\r\n# A\r\n", "---\r\nstate: open\n---\n# A\n",
  "---\nstate: open\r\n---\n# A\n", "---\nstate: open\n---\r\n# A\n",
])
func aFindingsFileWhoseFencesEndWithCrLfIsNone(file: String) {
  #expect(Finding(id: "kite/a", file: file) == nil)
}

/// A run of combining marks is read where it stands, at the start of a line too.
@Test func aRunOfCombiningMarksIsReadAsItStands() throws {
  let file =
    "---\n-\(marks)\nstate: open\nkind: -\(marks)\n---\n# -\(marks)\n-\(marks)\n\(marks)\n"
  let finding = try #require(Finding(id: "kite/a", file: file))
  #expect(finding.isOpen)
  #expect(finding.title.utf8.elementsEqual("-\(marks)".utf8))
  #expect(finding.all("kind").map { Array($0.utf8) } == [Array("-\(marks)".utf8)])
  #expect(finding.file.utf8.elementsEqual(file.utf8))
}

/// `raise` writes a title as it is given, so one that begins with a mark is read again.
@Test func aTitleThatBeginsWithACombiningMarkIsRead() throws {
  let finding = try #require(
    Finding(id: "kite/a", file: "---\nstate: open\n---\n# \u{301}A\n"))
  #expect(finding.title.utf8.elementsEqual("\u{301}A".utf8))
}
