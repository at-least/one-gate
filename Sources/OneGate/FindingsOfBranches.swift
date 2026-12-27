import Foundation

extension Finding {
  /// The branches of the review that raised it, before they landed, as its header names them: nil for one of a daily review.
  var branches: [String]? {
    self["branch"].map { $0.split(separator: " ").map(String.init) }
  }

  /// `of the branch kites`, nil for one of a daily review.
  var ofItsBranches: String? {
    branches.map { "of the branch\($0.count == 1 ? "" : "es") \($0.joined(separator: " and "))" }
  }
}

/// What `one-gate review findings` lists after the open findings of the daily reviews: `open`, those of branches that were
/// reviewed before they landed, under words of their own, no line begun as that of a daily one is, as those are counted; the
/// `newest` so many alone where that is given. Beside one whose branch is gone from origin stands whether what was reviewed
/// has landed, by origin's branches as they are now.
func linesOfTheBranches(
  _ open: [Finding], newest: Int?, in clone: String, ofFolder folder: String
) throws -> [String] {
  guard !open.isEmpty else { return [] }
  let shown = Array(inTheOrderToHandle(open).prefix(newest ?? open.count))
  let count = "\(open.count) open finding\(open.count == 1 ? "" : "s")"
  var lines = [
    "Of branches that were reviewed before they landed, \(count): each is for whoever has the branch, to be mended on it and "
      + "closed as any other before it lands, and no daily review reads its commits again once they landed. Each is the file "
      + "\(folder)/<id>.md."
  ]
  var heads: HeadsOfOrigin?
  do { heads = try HeadsOfOrigin(of: clone) } catch {
    try refuseIfInterrupted()
    lines.append(
      "Of those branches: which of them origin still has is not known, as \(onOneLineWithoutKeys("\(error)"))"
    )
  }
  for finding in shown {
    let became = try heads.flatMap { try $0.whatBecame(of: finding, in: clone) }
    lines.append(
      "- \(finding.ofItsBranches ?? ""): \(finding.id) (\(saidOf(finding))): \(finding.title)"
        + (became.map { " [\($0)]" } ?? ""))
  }
  if shown.count < open.count {
    lines.append(
      "Not shown: \(open.count - shown.count) more of branches. one-gate review findings lists all \(open.count)."
    )
  }
  return lines
}

/// What stands in the brackets after a finding's id in a list.
func saidOf(_ finding: Finding) -> String {
  let raisers = finding.raisers.map(\.name).joined(separator: " and ")
  let kind =
    finding.asAnAnswer.map { "\(kindOfAnAnswer) of \($0.library)" }
    ?? (raisers.isEmpty ? finding["kind"] : "\(kindOfFeedback) of \(raisers)")
  return [
    kind, finding["system"],
    finding["raised"].map { "raised \($0)" },
    finding.isOpen ? nil : finding["closed"].map { "closed \($0)" },
  ].compactMap { $0 }.joined(separator: ", ")
}

/// The branches of origin as it is asked now, with the last commit of each.
private struct HeadsOfOrigin {
  private let tips: [String: String]
  /// The name of its default branch, as the clone knows it.
  private let defaultName: String

  init(of clone: String) throws {
    let heads = "refs/heads/"
    let listed = try answer(
      git(["ls-remote", "--heads", "origin"]), in: clone, stoppingAfter: networkBound)
    tips = Dictionary(
      listed.split(separator: "\n").compactMap { line in
        let words = line.split(separator: "\t").map(String.init)
        guard words.count == 2, words[1].hasPrefix(heads) else { return nil }
        return (String(words[1].dropFirst(heads.count)), words[0])
      }, uniquingKeysWith: { first, _ in first })
    defaultName = String(
      try defaultBranch(of: clone).branch.dropFirst("refs/remotes/origin/".count))
  }

  /// What is to be said of the branch of `finding`: nil where origin has one of its names still.
  func whatBecame(of finding: Finding, in clone: String) throws -> String? {
    guard let branches = finding.branches, !branches.contains(where: { tips[$0] != nil }) else {
      return nil
    }
    let gone = "the branch is gone from origin"
    let unknown =
      "\(gone), and whether its default branch holds what was reviewed is not known here: git fetch origin, then ask again"
    guard let last = finding["reviewed"].flatMap(NamedRange.init(words:))?.tip,
      let its = tips[defaultName],
      let tip = try commitNamed(its, whichTells: "the default branch's last commit", in: clone)
    else { return unknown }
    // the clone holds all that its default branch does, so one that it lacks is not there
    let reviewed = try commitNamed(last, whichTells: "the last commit reviewed", in: clone)
    let isLanded = try reviewed.map {
      try isReached($0, by: tip, called: defaultName, in: clone)
    }
    return isLanded == true
      ? "what was reviewed has landed"
      : "\(gone), and its default branch does not hold \(last.prefix(12)), the last commit that was reviewed: it was rebased "
        + "or given up"
  }
}
