import Foundation

/// The word by which `one-gate review findings` is asked for what this project raised of others.
let listsRaised = "--raised"

/// `one-gate review findings --raised`: every point that the checkout's project raised, by library, the last one first, each
/// open or as it was closed, with the commit and the version or with the reason. Nobody waits for it at a session's start, so the look for
/// versions has the time of any question to an origin.
func listRaised(
  of checkout: ReviewedCheckout, home: String, say: @escaping @Sendable (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let origin = try ReviewMachineFile(home: home).findingsOrigin()
  let (points, answers, from, clone) = try withFindings(at: origin, home: home, say: say) {
    findings in
    let points = try findings.repositories().map { library in
      let came = try findings.feedbackAsItCame(for: library)
      let raised = try findings.of(library, named: kindOfFeedback).filter { point in
        point.raisers.contains { $0.name == checkout.name }
      }
      return (
        library: library,
        raised: raised.sorted {
          (came.firstIndex(of: $0.id) ?? -1) < (came.firstIndex(of: $1.id) ?? -1)
        }
      )
    }.filter { !$0.raised.isEmpty }
    return (
      points, try findings.of(checkout.name, named: kindOfAnAnswer),
      "\(findings.origin) at \(findings.tip)", findings.clone
    )
  }
  // the closed ones too: a project may have closed its answer before a version held the commit
  let looked = try AnswersWithTheirVersions(
    answers, at: origin, home: home, within: networkBound, say: say)
  let known = looked.toHandle + answers
  let count = points.reduce(0) { $0 + $1.raised.count }
  let lines = points.flatMap { library, raised in
    ["Of \(library):"]
      + raised.map { point in
        "- \(point.id) (\(became(of: point, by: known))): \(point.title)"
      }
  }
  let first =
    count == 0
    ? "\(checkout.name) raised no point of another repository, in \(from)"
    : "\(checkout.name) raised \(count) point\(count == 1 ? "" : "s"), in \(from)"
  say(
    .passed(
      ([
        "one-gate review: \(first) (\(seconds(since: began))s)"
          + (count == 0 ? "" : ": each is the file \(clone)/<id>.md")
      ] + lines + looked.said).joined(separator: "\n")))
}

/// What the library did of `point`, by the first of `answers` that tells of it.
private func became(of point: Finding, by answers: [Finding]) -> String {
  guard !point.isOpen else {
    return "open\(point["raised"].map { ", raised \($0)" } ?? "")"
  }
  let outcome = point["outcome"] ?? "no outcome"
  // of this closing alone: an older OneGate closes a point anew and leaves the answer as it was
  let answer = answers.first {
    $0.asAnAnswer?.point == point.id && $0.asAnAnswer?.outcome == outcome
  }
  let more =
    if outcome.hasPrefix("mended ") {
      answer?.versionOfTheMend.map { " in \($0)" }
        ?? (answer?.isOfALibraryWithNoVersions == true
          ? ", of a library with no versions" : ", in no version known yet")
    } else {
      point.wordsOfItsClosing.map { ": \(onOneLineWithoutKeys($0))" } ?? ""
    }
  return "\(outcome)\(more), closed \(point["closed"] ?? "at a time not written")"
}
