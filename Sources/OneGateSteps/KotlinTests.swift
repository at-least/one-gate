import Foundation

/// Each line that starts with `@Test`, after spaces or tabs, is one, as JUnit runs each such method once; a line ends
/// at an LF or a CRLF. Swift's are those that `swift test list` names (`listedSwiftTests`), as a Swift test file can hold `@Test` inside a string.
package func kotlinTestsDeclared(in text: String) -> Int {
  text.split(whereSeparator: \.isNewline).filter {
    let words = $0.drop { $0 == " " || $0 == "\t" }
    return words == "@Test" || words.hasPrefix("@Test ") || words.hasPrefix("@Test(")
  }.count
}

/// A test Gradle did not find or compile is in no report, and the run still passes.
package func refuseKotlinTestsOtherThan(
  _ declared: Int, end: End, output: String, reports: [String]
) throws {
  guard declared > 0 else {
    throw Refused(
      "the test files declare no test (no line starts with @Test): write one, as a run of none passes"
    )
  }
  let ran = kotlinTestsRan(reports: reports)
  if end == .exited(0), let ran, ran.tests == declared, ran.failed == 0, ran.skipped == 0 { return }
  let isStopped = if case .stoppedByThisProcess = end { true } else { false }
  let said: String
  if reports.isEmpty, isStopped {
    said =
      "Gradle wrote no JUnit report, and ended with \(end.whatHappenedInAStep(mend: nil))"
  } else if reports.isEmpty {
    said =
      "Gradle ended with \(end.whatHappened) and wrote no JUnit report: the tests did not build or run; mend what the lines above "
      + "say"
  } else if let ran {
    let counted =
      "the test files declare \(declared) tests (a line that starts with @Test each), and the JUnit reports hold "
      + "\(ran.tests), \(ran.failed) of them failed or errored and \(ran.skipped) skipped"
    var fixes: [String] = []
    if ran.failed > 0 { fixes.append("mend each failure above") }
    if ran.skipped > 0 {
      fixes.append(
        "\(ran.skipped) were skipped: \(namedWithReasons(kotlinTestsSkipped(reports: reports), noReason: noReasonGiven)): "
          + "mend what they were skipped for")
    }
    if ran.tests < declared, !isStopped {
      fixes.append("a declared test in no class above is one Gradle did not compile or find")
    }
    if ran.tests > declared {
      fixes.append(
        "a test no line that starts with @Test declares is counted by none: put its @Test at the start of a "
          + "line")
    }
    if fixes.isEmpty, !isStopped { fixes.append("mend what the lines above say") }
    let toMend = fixes.isEmpty ? "" : ": \(fixes.joined(separator: "; "))"
    said = "Gradle ended with \(end.whatHappenedInAStep(mend: nil)); \(counted)\(toMend)"
  } else {
    said =
      "Gradle ended with \(end.whatHappenedInAStep(mend: nil)), and a report given holds no <testsuite> tag with its tests, failures, errors and "
      + "skipped counts: only Gradle's own XML reports may stand in build/test-results/<task>, so look at what else wrote one "
      + "there"
  }
  let lines = [
    why(output, marks: ["FAILED", "AssertionError", "e: ", "What went wrong"]),
    kotlinWhy(reports: reports),
  ].filter { !$0.isEmpty }
  // the reports after it, as the next run deletes them before it begins
  throw Refused(
    failure(
      ([output] + reports).filter { !$0.isEmpty }.joined(separator: "\n"),
      why: lines.joined(separator: "\n"), said: said))
}

/// `failed` are those that errored too.
func kotlinTestsRan(reports: [String]) -> (tests: Int, failed: Int, skipped: Int)? {
  var ran = (tests: 0, failed: 0, skipped: 0)
  for report in reports {
    guard let suite = report.range(of: "<testsuite ") else { return nil }
    let tag = report[suite.lowerBound...].prefix { $0 != ">" }
    func count(_ name: String) -> Int? {
      guard let start = tag.range(of: " \(name)=\"") else { return nil }
      return Int(tag[start.upperBound...].prefix { $0 != "\"" })
    }
    guard let tests = count("tests"), let skipped = count("skipped"),
      let failures = count("failures"),
      let errors = count("errors")
    else {
      return nil
    }
    ran.tests += tests
    ran.failed += failures + errors
    ran.skipped += skipped
  }
  return ran
}

/// The tests that the reports hold as skipped, each by its class and its own name, with the reason where JUnit wrote one.
func kotlinTestsSkipped(reports: [String]) -> [SkippedTest] {
  func value(_ name: String, in tag: Substring) -> String? {
    guard let start = tag.range(of: " \(name)=\"") else { return nil }
    return String(tag[start.upperBound...].prefix { $0 != "\"" })
  }
  return reports.flatMap { report in
    report.components(separatedBy: "<testcase ").dropFirst().compactMap { test -> SkippedTest? in
      let tag = " " + test.prefix { $0 != ">" }
      // what the tests printed stands after the last of them, and may hold the same words
      guard !tag.hasSuffix("/"), let end = test.range(of: "</testcase>"),
        let mark = test[..<end.lowerBound].range(of: "<skipped")
      else { return nil }
      let name = [value("classname", in: tag[...]), value("name", in: tag[...])].compactMap { $0 }
      return SkippedTest(
        name: name.joined(separator: "."),
        reason: value("message", in: test[mark.upperBound...].prefix { $0 != ">" }))
    }
  }
}

private let kotlinFailuresTold = 20

/// The failures first, so many classes do not crowd them out. What is cut or left out of either is said.
func kotlinWhy(reports: [String]) -> String {
  func lines(marked mark: String, _ what: String) -> String {
    let marked = reports.flatMap { report in
      report.split(separator: "\n").compactMap { line in
        line.range(of: mark).map {
          let (text, leavesOut) = cutWithoutKeys(
            String(line[$0.lowerBound...]), to: .firstCharacters(240))
          return leavesOut ? "\(text) …" : text
        }
      }
    }
    let told = marked.prefix(kotlinFailuresTold).joined(separator: "\n")
    let leftOut = marked.count - kotlinFailuresTold
    if leftOut <= 0 { return told }
    return "\(told)\nand \(leftOut) more \(what), which the reports in the file named above hold"
  }
  return [
    lines(marked: "<failure message=\"", "failures"),
    lines(marked: "<testsuite name=\"", "classes"),
  ].filter { !$0.isEmpty }.joined(separator: "\n")
}
