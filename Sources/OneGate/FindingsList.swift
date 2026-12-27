import Foundation

/// The words by which `one-gate review findings` is asked for findings that it leaves out of its list.
let listsNotReviewed = "--not-reviewed"
let listsNotTakenUp = "--not-taken-up"

/// What `one-gate review findings` is asked for by the words after it.
private struct FindingsAsked {
  enum Which: Equatable {
    /// The open ones that a session is to handle.
    case toHandle
    /// The open ones that lie in paths that are not reviewed.
    case notReviewed
    /// Those closed as not taken up.
    case notTakenUp
  }
  let which: Which
  /// The newest so many, or nil for every one.
  let newest: Int?

  /// The command that lists all of them.
  var command: String {
    switch which {
    case .toHandle: "one-gate review findings"
    case .notReviewed: "one-gate review findings \(listsNotReviewed)"
    case .notTakenUp: "one-gate review findings \(listsNotTakenUp)"
    }
  }

  init(by words: [String]) throws {
    let ways =
      "run one-gate review findings for every open finding, with \(listsNotReviewed) after it for those that lie in paths "
      + "that are not reviewed or \(listsNotTakenUp) for those closed as not taken up, and with --newest <n> last for the "
      + "newest n of them; \(listsRaised) alone lists what this project raised of other repositories"
    var words = words[...]
    which =
      switch words.first {
      case listsNotReviewed?: .notReviewed
      case listsNotTakenUp?: .notTakenUp
      default: .toHandle
      }
    if which != .toHandle { words = words.dropFirst() }
    guard let first = words.first else {
      newest = nil
      return
    }
    guard first == "--newest" else {
      throw Refused(
        "one-gate review findings takes no \(first)"
          + (first == "--all" ? ", as it lists every open finding by itself" : "") + ": \(ways)")
    }
    let given = words.dropFirst()
    guard given.count == 1, let count = given.first.flatMap({ Int($0) }), count >= 1 else {
      throw Refused(
        "--newest takes one number, 1 or more, and was given "
          + "\(given.isEmpty ? "nothing" : given.joined(separator: " ")): \(ways)")
    }
    newest = count
  }
}

/// The open findings in the order a session is shown them: the points, the newest first, then the reviews that failed,
/// whose fault is the review's and not the repository's.
package func inTheOrderToHandle(_ findings: [Finding]) -> [Finding] {
  let newest = newestFirst(findings)
  return newest.filter { $0["kind"] != "failed" } + newest.filter { $0["kind"] == "failed" }
}

/// By the time each was raised, which each machine writes in its own zone, so never by the text of it; one that gives no
/// time (`reviewTimeFormat`) is the oldest. Those of one time are in the order of their ids.
private func newestFirst(_ findings: [Finding]) -> [Finding] {
  let format = reviewTimeFormat()
  let timed = findings.map { finding -> (finding: Finding, raised: Date) in
    let raised = finding["raised"].flatMap { format.date(from: $0) }
    return (finding, raised ?? .distantPast)
  }
  return timed.sorted { a, b in
    guard a.raised == b.raised else { return a.raised > b.raised }
    return a.finding.id.compare(b.finding.id, options: .numeric) == .orderedAscending
  }.map(\.finding)
}

/// Those of `open` that lie in paths which origin's default branch, as `clone` has it, says are not reviewed, the entries
/// they lie in, and what of the entries could not be read. A failed review's lies in none, and one of the repository's users names
/// files of theirs.
private func notReviewed(among open: [Finding], in clone: String) throws -> (
  findings: [Finding], entries: [PathNotReviewed], said: [String]
) {
  let tip = try defaultBranch(of: clone).tip
  let (entries, said) = try pathsNotReviewed(at: tip, in: clone)
  guard !entries.isEmpty, !open.isEmpty else { return ([], [], said) }
  let tree = try FilesOfATree(of: tip, in: clone)
  var lying: [Finding] = []
  var holding: Set<String> = []
  for finding in open where finding["kind"] != "failed" && !finding.isBetweenRepositories {
    let named = tree.named(by: finding)
    guard named.isAllIn(entries) else { continue }
    lying.append(finding)
    holding.formUnion(
      entries.filter { entry in named.files.contains(where: entry.holds) }.map(\.path))
  }
  return (lying, entries.filter { holding.contains($0.path) }, said)
}

/// `one-gate review findings [--not-reviewed|--not-taken-up] [--newest <n>]`, given the words after findings: the open
/// findings of the checkout's repository but those that lie in paths that are not reviewed, which are counted, or those
/// alone, or those closed as not taken up. The first of the three has the points of the repository's users before all others, each
/// of them whatever `--newest` says, then the answers to what this one raised of which there is something to do
/// (`AnswersWithTheirVersions`), and those of branches apart (`linesOfTheBranches`).
func listFindings(
  _ words: [String], of checkout: ReviewedCheckout, home: String,
  say: @escaping @Sendable (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let asked = try FindingsAsked(by: words)
  let machine = try ReviewMachineFile(home: home)
  let (all, from, clone) = try withFindings(
    at: machine.findingsOrigin(), home: home, say: say
  ) { findings in
    (
      try findings.of(checkout.name), "\(findings.origin) at \(findings.tip)", findings.clone
    )
  }
  let open = all.filter(\.isOpen)
  var lying: (findings: [Finding], entries: [PathNotReviewed], said: [String]) = ([], [], [])
  if asked.which != .notTakenUp {
    do { lying = try notReviewed(among: open, in: checkout.root) } catch {
      try refuseIfInterrupted()
      if asked.which == .notReviewed { throw error }
      lying.said = ["which of them lie in paths that are not reviewed is not known, as \(error)"]
    }
  }
  var ofAnswers: [String] = []
  let ids = Set(lying.findings.map(\.id))
  var found =
    switch asked.which {
    case .toHandle: open.filter { !ids.contains($0.id) && $0.branches == nil }
    case .notReviewed: lying.findings
    // of an answer the words mean that a workaround stays, which somebody weighed
    case .notTakenUp:
      all.filter {
        !$0.isOpen && $0["outcome"] == notTakenUp && $0["kind"] != kindOfAnAnswer
      }
    }
  if asked.which == .toHandle {
    let answers = found.filter { $0["kind"] == kindOfAnAnswer }
    let looked = try AnswersWithTheirVersions(
      answers, at: machine.findingsOrigin(), home: home, within: boundOfALookForVersions, say: say)
    found = found.filter { $0["kind"] != kindOfAnAnswer } + looked.toHandle
    ofAnswers = looked.said
  }
  func counted(_ count: Int, _ kind: String) -> String {
    "\(count) \(kind)finding\(count == 1 ? "" : "s")"
  }
  let paths = named(lying.entries)
  var ofBranches: [String] = []
  // each begun as no finding's line is, as the lines of findings are counted
  var after = ofAnswers + lying.said.map { "Of the paths that are not reviewed: \($0)" }
  if asked.which == .toHandle, !ids.isEmpty {
    after.append(
      "\(counted(ids.count, "more open ")) lie\(ids.count == 1 ? "s" : "") in paths that are not reviewed, \(paths): "
        + "one-gate review findings \(listsNotReviewed) lists \(ids.count == 1 ? "it" : "them")")
  }
  if asked.which == .toHandle {
    ofBranches = try linesOfTheBranches(
      open.filter { !ids.contains($0.id) && $0.branches != nil }, newest: asked.newest,
      in: checkout.root, ofFolder: clone)
  }
  let kind =
    switch asked.which {
    case .toHandle: "open finding"
    case .notReviewed: "open finding that lies in a path that is not reviewed"
    case .notTakenUp: "finding closed as not taken up"
    }
  let time = "(\(seconds(since: began))s)"
  guard !found.isEmpty else {
    let toHandle = asked.which == .toHandle && !ids.isEmpty ? " to handle" : ""
    let none = "no \(kind) of \(checkout.name)\(toHandle) in \(from) \(time)"
    say(.passed((["one-gate review: \(none)"] + after + ofBranches).joined(separator: "\n")))
    return
  }
  // first and each of them, however few are asked for, as somebody waits for them
  let told = asked.which == .toHandle ? newestFirst(found.filter(\.isBetweenRepositories)) : []
  let answers = told.filter { $0["kind"] == kindOfAnAnswer }
  let ofUsers = told.filter { $0["kind"] != kindOfAnAnswer }
  let apart = [
    (ofUsers.count, "point\(ofUsers.count == 1 ? "" : "s") of its users"),
    (answers.count, "answer\(answers.count == 1 ? "" : "s") to what it raised"),
  ].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
  let ofReviews = found.filter { finding in !told.contains { $0.id == finding.id } }
  let newest = inTheOrderToHandle(
    // a failed review is as new as a point raised then
    Array(newestFirst(ofReviews).prefix(asked.newest ?? ofReviews.count)))
  let shown = ofUsers + answers + newest
  let left = found.count - shown.count
  let lines = shown.map { finding in
    let of = [saidOf(finding), finding.ofItsBranches].compactMap { $0 }.joined(separator: ", ")
    return "- \(finding.id) (\(of)): \(finding.title)"
      + (finding.saidOfTheAnswer.map { " [\($0)]" } ?? "")
  }
  let (first, what, more) =
    switch asked.which {
    case .toHandle:
      (
        told.isEmpty
          ? "\(counted(found.count, "open ")) of \(checkout.name)"
          : "\(([counted(ofReviews.count, "open ")] + apart.dropLast()).joined(separator: ", ")) and \(apart.last ?? ""), of "
            + checkout.name,
        "handle them before new work\(ofUsers.isEmpty ? "" : ", those of its users first, who wait for an answer"). Each is "
          + "the file \(clone)/<id>.md, which holds the point, its proofs and how to handle it. Close each by "
          + "\(closingCommands("<id>")); several of one outcome take one call, their ids side by side."
          + (answers.isEmpty
            ? ""
            : " An answer is closed by the same words, and its file says what each of them means there."),
        "more open "
      )
    case .notReviewed:
      (
        "\(counted(found.count, "open ")) of \(checkout.name) in paths that are not reviewed, \(paths)",
        "none is to be handled while its path is not reviewed. Each is the file \(clone)/<id>.md. Those that nobody will "
          + "weigh are closed, their ids side by side, by one-gate review close <id> [<id>…] not-taken-up \"<why>\".",
        "more such "
      )
    case .notTakenUp:
      (
        "\(counted(found.count, "")) of \(checkout.name) closed as not taken up",
        "nobody weighed them. Each is the file \(clone)/<id>.md. One that is weighed after all is closed anew by one-gate "
          + "review close <id> mended <commit> or one-gate review close <id> no-fault \"<why>\".",
        "more such "
      )
    }
  let howMany =
    left == 0
    ? "all"
    : "the newest \(newest.count)\(told.isEmpty ? "" : " of the findings and all of the rest")"
  if left > 0 {
    after.insert(
      "Not shown: \(counted(left, more)). \(asked.command) lists all \(found.count).", at: 0)
  }
  say(
    .passed(
      ([
        "one-gate review: \(first), \(howMany) shown here, in \(from) \(time): " + what
      ] + lines + after + ofBranches).joined(separator: "\n")))
}
