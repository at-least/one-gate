import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The open finding `n` of `kite`, a point of a range.
private func finding(_ n: Int) -> String {
  """
  ---
  state: open
  kind: range
  repository: kite
  reviewer: fake
  raised: 2026-12-20T10:00:00+0800
  ---
  # Point \(n)

  Its words.

  """
}

private func idOf(_ n: Int) -> String { "kite/range-a-fake-\(n)" }

private func findings(_ numbers: ClosedRange<Int>) -> [String: String] {
  Dictionary(uniqueKeysWithValues: numbers.map { ("\(idOf($0)).md", finding($0)) })
}

/// Nobody weighed the point, so it is told apart from one that did not hold, by which a reviewer would be judged.
@Test func aPointThatNobodyWeighedIsClosedAsNotTakenUp() throws {
  try withAReviewedRepository(findings: findings(1...1)) { reviewed in
    let (end, text) = try reviewed.review(
      "close", idOf(1), "not-taken-up", "the port stands still")
    #expect(end == .exited(0), "\(text)")
    let file = try reviewed.ofTheFindings("show", "main:\(idOf(1)).md")
    #expect(file.contains("\nstate: closed\n"), "\(file)")
    #expect(file.contains("\noutcome: not-taken-up\n"), "\(file)")
    #expect(
      file.hasSuffix("\n\nNot weighed, so not known to hold or not: the port stands still"),
      "\(file)")
    #expect(!file.contains("Did not hold"), "\(file)")
  }
}

/// As with no-fault, whoever reads the finding later is told why.
@Test func notTakenUpWithNoReasonIsRefused() throws {
  try withAReviewedRepository(findings: findings(1...1)) { reviewed in
    let (end, text) = try reviewed.review("close", idOf(1), "not-taken-up", " ")
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains("nothing closed: not-taken-up takes why nobody weighed it: "), "\(text)")
    #expect(try reviewed.ofTheFindings("rev-list", "--count", "main") == "1")
  }
}

/// One call closes a part's points in one commit, whose first line says the outcome and how many, and whose text names
/// each: a call and a push for each took over 40 minutes for 494 of them. The ids here, of 100 characters, make a message
/// longer than Linux lets one word of a command be, 128 KiB.
@Test func severalFindingsAreClosedInOneCommit() throws {
  let count = 1400
  let prefix = "kite/range-\(String(repeating: "a", count: 80))-fake-"
  let ids = (1...count).map { "\(prefix)\($0)" }
  let files = Dictionary(
    uniqueKeysWithValues: ids.enumerated().map { ("\($1).md", finding($0 + 1)) })
  try withAReviewedRepository(findings: files) { reviewed in
    let (end, printed) = try attemptInOneLog(
      [
        // by the shell, as the call takes its ids side by side
        "sh", "-c",
        "exec \"$0\" review close $(seq -f \(prefix)%.0f 1 \(count)) not-taken-up 'the port stands' still",
        try besideTheTests("one-gate"),
      ], in: reviewed.checkout, environment: .ofThisProcess(adding: reviewed.environment))
    let text = printed
    #expect(end == .exited(0), "\(text)")
    #expect(
      text.contains("closed \(count) findings of kite as not-taken-up, pushed to "), "\(text)")
    #expect(try reviewed.ofTheFindings("rev-list", "--count", "main") == "2")
    let message = try reviewed.ofTheFindings("show", "-s", "--format=%B", "main")
    #expect(message.utf8.count > 128 * 1024)
    let lines = message.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(lines.first == "not-taken-up: \(count) findings of kite closed")
    #expect(Array(lines.dropFirst(2)) == ids)
    let closed = try reviewed.ofTheFindings(
      "grep", "-l", "^outcome: not-taken-up$", "main", "--", "kite/")
    #expect(closed.split(separator: "\n").count == count)
    #expect(
      try reviewed.ofTheFindings("show", "main:\(ids[count - 1]).md").hasSuffix(
        "Not weighed, so not known to hold or not: the port stands still"))
  }
}

/// Whoever mends the call is told of each id at once, and nothing is closed by halves.
@Test func eachIdThatCannotBeClosedIsNamedAndNoneIsClosed() throws {
  try withAReviewedRepository(findings: findings(1...2)) { reviewed in
    let (end, text) = try reviewed.review(
      "close", idOf(1), "port", "reed/range-a-fake-1", idOf(9), idOf(2), "\(idOf(1)).md",
      "no-fault",
      "why")
    #expect(end == .exited(1), "\(text)")
    for said in [
      "port is no finding's id",
      "reed/range-a-fake-1 is a finding of reed, and this checkout is of kite",
      "/\(idOf(9)).md in ", "\(idOf(1)) is given twice",
    ] { #expect(text.contains(said), "\(said): \(text)") }
    #expect(text.contains("nothing closed: "), "\(text)")
    #expect(!text.contains("\(idOf(2)) "), "\(text)")
    #expect(try reviewed.ofTheFindings("rev-list", "--count", "main") == "1")
  }
}

/// A call without an outcome, or without an id, is told which of the two is lacking.
@Test func aCloseThatLacksItsOutcomeOrItsIdsIsToldSo() throws {
  try withAReviewedRepository(findings: findings(1...2)) { reviewed in
    let none = try reviewed.review("close", idOf(1), idOf(2))
    #expect(none.end == .exited(1), "\(none.text)")
    #expect(none.text.contains("nothing closed: no outcome stands after the ids"), "\(none.text)")
    let wrong = try reviewed.review("close", idOf(1), idOf(2), "mend", "HEAD")
    #expect(wrong.text.contains("nothing closed: `mend` says no outcome"), "\(wrong.text)")
    let noId = try reviewed.review("close", "no-fault", "why")
    #expect(noId.text.contains("no finding's id stands before no-fault"), "\(noId.text)")
  }
}

/// A wrong closing is put right by closing the finding anew: the header has the last outcome and its time alone, and the
/// text each closing with its time, the one of an older OneGate too, which wrote it in the header. What is said tells how
/// many were closed before and as what.
@Test func aFindingClosedByAnotherOutcomeIsClosedAnew() throws {
  let before = "2026-12-21T11:00:00+0800"
  let ofAnOlder =
    finding(1).replacing("state: open", with: "state: closed").replacing(
      "+0800\n---", with: "+0800\noutcome: no-fault\nclosed: \(before)\n---")
    + "\n## Closed\n\nDid not hold: the port stands still\n"
  try withAReviewedRepository(findings: ["\(idOf(1)).md": ofAnOlder, "\(idOf(2)).md": finding(2)]) {
    reviewed in
    let anew = try reviewed.review("close", idOf(1), idOf(2), "not-taken-up", "nobody weighed it")
    #expect(anew.end == .exited(0), "\(anew.text)")
    #expect(
      anew.text.contains(
        "closed 2 findings of kite as not-taken-up, 1 of them closed before (1 as no-fault), pushed to "
      ),
      "\(anew.text)")
    let last = try reviewed.review("close", idOf(1), "mended", "HEAD")
    #expect(last.end == .exited(0), "\(last.text)")
    #expect(last.text.contains("1 of them closed before (1 as not-taken-up)"), "\(last.text)")
    let file = try reviewed.ofTheFindings("show", "main:\(idOf(1)).md")
    let lines = file.split(separator: "\n").map(String.init)
    let commit = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
    #expect(lines.filter { $0.hasPrefix("outcome: ") } == ["outcome: mended \(commit)"], "\(file)")
    let times = lines.filter { $0.hasPrefix("closed: ") }
    #expect(times.count == 1, "\(file)")
    let headings = lines.filter { $0.hasPrefix("## Closed") }
    #expect(headings.count == 3, "\(file)")
    #expect(headings.first == "## Closed at \(before)", "\(file)")
    #expect(headings.last == times.first.map { "## Closed at \($0.dropFirst("closed: ".count))" })
    let said = lines.filter { line in
      ["Did not hold: ", "Not weighed, ", "Held, "].contains(where: line.hasPrefix)
    }
    #expect(
      said == [
        "Did not hold: the port stands still",
        "Not weighed, so not known to hold or not: nobody weighed it",
        "Held, and mended in commit \(commit).",
      ], "\(file)")
  }
}

/// It says nothing new, and may be a call made twice: none of the ids given with it is closed.
@Test func aFindingClosedByTheSameOutcomeIsRefusedWithItsTime() throws {
  try withAReviewedRepository(findings: findings(1...2)) { reviewed in
    let first = try reviewed.review("close", idOf(1), "no-fault", "why")
    #expect(first.end == .exited(0), "\(first.text)")
    let closed = try reviewed.ofTheFindings("grep", "-h", "^closed: ", "main")
    let (end, text) = try reviewed.review("close", idOf(1), idOf(2), "no-fault", "another why")
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains(
        "nothing closed: \(idOf(1)) was closed as no-fault already, at \(closed.dropFirst(8))"),
      "\(text)")
    #expect(try reviewed.ofTheFindings("rev-list", "--count", "main") == "2")
  }
}
