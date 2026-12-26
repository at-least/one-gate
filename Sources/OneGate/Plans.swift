import Foundation

/// The folder at a repository's root whose files are plans: each is reviewed as a plan before the work it plans is built.
let plansFolder = "plans/"

/// Where a review writes on origin a line for each review of a commit, one ref for each reviewer:
/// `<reviewer> <model> <ask> <excluded>..<tip> <points>`, or `failed: <why>` in place of the points (`planNoteLine`
/// writes a plan's). The ref keeps the name of the program that wrote them first, as every standing note is there.
let reviewNotesOnOrigin = "refs/notes/commit-review/"

/// Where one-gate test fetches origin's `reviewNotesOnOrigin`, forced, so a review's line is read as origin has it whatever
/// the checkout's own notes hold. Under refs/notes/, as git notes --ref reads a ref there alone.
let reviewNotesFetched = "refs/notes/one-gate-commit-review/"

/// While a plan stands in `plansFolder`, a change outside it that a push would publish or the working tree holds is
/// refused until the commit that added the plan has a finished plan review noted on it, by any reviewer: a line whose
/// ask is `plan` and whose last word is its count of points, not `failed: …`. A plan stands where the working tree,
/// HEAD or origin's branch holds it, or where a commit a push would publish added it, so the commit that builds the
/// plan and deletes it is held too. A file there that is no Markdown, which one-gate review reviews no plan in, is refused
/// while the working tree or the index holds it, and not once it is deleted or moved out. Notes are written for what
/// origin holds alone, so a plan not yet pushed is refused with that fix. A plan whose every reviewer's newest review
/// failed as its quota is spent holds nothing back, which is said: a quota may be days away, and another reader is asked
/// about the plan meanwhile. One that a reviewer failed on for any other reason holds the work, as that can be mended.
/// Where origin's notes cannot be fetched, those fetched before are read: a finished review stays one, so it lets the work
/// pass, and it is said that origin was not asked; a spent quota lets nothing through, as a line after it may say more.
/// Origin's notes are fetched only when a plan holds back a change, so a run with nothing unpublished (on GitHub, or of
/// a commit `one-gate due` named) touches no network. Where origin's branch is not fetched the check says so and passes.
package func refuseWorkOnPlansNotReviewed(
  repository: String, fetchBound: Duration = networkBound, say: (Line) -> Void
) throws {
  guard let commits = try unpublishedCommits(repository: repository),
    let published = try publishedBranch(of: repository)
  else {
    say(
      .passed(
        "gate: no plan's review was looked for, as origin's branch is not fetched, so what a push would publish is "
          + "not known"))
    return
  }
  func paths(_ words: [String]) throws -> Set<String> {
    Set(
      try answer(git(words), in: repository).split(separator: "\0").map(String.init).filter {
        !$0.isEmpty
      })
  }
  func plansIn(_ tree: String) throws -> Set<String> {
    try paths(["ls-tree", "-r", "-z", "--name-only", tree, "--", plansFolder])
  }
  let head = try headOrNoFile(of: repository)
  let inHead = try plansIn(head)
  let inPublished = try plansIn(published)
  // a commit's files, a merge's those it took from no parent as it is
  let ofCommits = [
    "log", "--no-walk=unsorted", "--format=", "--name-only", "-z", "--no-renames",
    "--diff-merges=dense-combined",
  ]
  let addedUnpublished =
    commits.isEmpty
    ? [] : try paths(ofCommits + ["--diff-filter=A"] + commits + ["--", plansFolder])
  let inCheckout = try paths([
    "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", plansFolder,
  ])
  // one-gate review reviews as a plan a Markdown file in a folder named plans
  func isMarkdown(_ path: String) -> Bool { path.hasSuffix(".md") || path.hasSuffix(".markdown") }
  let plans = inCheckout.union(inHead).union(inPublished).union(addedUnpublished).filter {
    isMarkdown($0) || inCheckout.contains($0)
  }
  guard !plans.isEmpty else {
    say(.passed("gate: no plan stands in \(plansFolder), so no review of one was looked for"))
    return
  }
  var changed = try paths(["diff", head, "--name-only", "-z", "--no-renames"])
    .union(try paths(["ls-files", "-z", "--others", "--exclude-standard"]))
  if !commits.isEmpty { changed.formUnion(try paths(ofCommits + commits)) }
  guard let outside = changed.sorted().first(where: { !$0.hasPrefix(plansFolder) }) else {
    say(
      .passed(
        "gate: nothing a push would publish or the working tree holds is outside \(plansFolder), so no plan's review "
          + "was looked for"))
    return
  }
  let root = try answer(git(["rev-parse", "--show-toplevel"]), in: repository)
  var notes: NotesOfOrigin?
  var off: [String] = []
  var reviewed: [String] = []
  var unreviewed: [String] = []
  for plan in plans.sorted() {
    guard isMarkdown(plan) else {
      off.append(
        "\(plan) is no Markdown file, so one-gate review reviews no plan in it: write the plan as "
          + "\(plansFolder)<name>.md, and anything else outside \(plansFolder)")
      continue
    }
    // looked for in the history where the plan stands, so a plan written again at an old plan's path is not the old
    // one; one added and deleted by commits a push would publish stands in HEAD's history
    let tip =
      inHead.contains(plan) || addedUnpublished.contains(plan)
      ? "HEAD" : inPublished.contains(plan) ? published : nil
    let added =
      try tip.map { try commitThatAdded(plan, inHistoryOf: $0, repository: repository) } ?? ""
    guard !added.isEmpty else {
      off.append(
        "\(plan) is not committed: commit it alone and push it, as one-gate review reviews a plan once origin holds it"
      )
      continue
    }
    let short = try answer(git(["log", "-1", "--format=%h %s", added]), in: repository)
    // the files of the commit as one-gate review reads them, which are none for a merge: it reviews no plan there
    let ofAdded = try paths([
      "diff-tree", "-r", "--root", "--no-commit-id", "--name-only", "-z", "--no-renames", added,
    ])
    guard !ofAdded.isEmpty else {
      // a commit that deletes the plan leaves the merge the commit that added it while origin does not hold it, so
      // the plan is taken out of the merge itself, with the commits after it set aside and put back
      let merge = String(short.prefix { $0 != " " })
      let takenOut =
        try answer(git(["rev-parse", "HEAD"]), in: repository) == added
        ? "git rm --cached \(plan), then git commit --amend --no-edit"
        : "git branch after-\(merge) HEAD, git reset --keep \(merge), git rm --cached \(plan), git commit --amend "
          + "--no-edit, then git cherry-pick \(merge)..after-\(merge) and git branch -D after-\(merge)"
      off.append(
        "\(plan), added by commit \(short), a merge: one-gate review reads no file of a merge, so it reviews no plan a "
          + "merge adds, and one-gate review plan refuses it: "
          + (commits.contains(added)
            ? "take the plan out of the merge before it is pushed (\(takenOut)), so that it stands uncommitted, then "
              + "commit it alone"
            : "delete the plan in a commit, then add it again in a commit of its own and push that")
      )
      continue
    }
    // a commit with files that are no documents beside the plan is reviewed as code, and one-gate review plan refuses it;
    // which are documents is one-gate review's to say
    let beside = ofAdded.filter { !$0.hasPrefix(plansFolder) }.sorted()
    guard !commits.contains(added) else {
      off.append(
        "\(plan) is added by commit \(short), which origin does not hold: "
          + (beside.isEmpty
            ? "push it before the work it plans, as one-gate review reviews only what origin holds"
            : "it also changes \(beside.joined(separator: ", ")), and one-gate review reviews as a plan only a commit of "
              + "documents alone, so where one of those is no document, take it out of that commit, so that the plan "
              + "is committed alone, then push that commit before the work it plans"))
      continue
    }
    let fetched = try notes ?? NotesOfOrigin(fetchedInto: repository, bound: fetchBound, say: say)
    notes = fetched
    let lines = try reviewLines(of: added, repository: repository)
    let failed: [String]
    switch NotedOnAPlan(lines: lines) {
    case .finished:
      reviewed.append("\(plan) (\(short.prefix { $0 != " " }))")
      continue
    case .noQuota(let newest) where fetched.whyNotFetched != nil: failed = newest
    case .noQuota(let newest):
      unreviewed.append(
        "\(plan) (\(short.prefix { $0 != " " })): \(newest.joined(separator: "; "))")
      continue
    case .unfinished(let lines): failed = lines
    }
    let isKnown = try fetched.whyNotFetched == nil || holdsReviewNotes(repository)
    off.append(
      "\(plan), added by commit \(short), has no finished plan review noted on it in "
        + (isKnown
          ? "origin's \(reviewNotesOnOrigin)*"
          : "this clone, which holds none of origin's \(reviewNotesOnOrigin)*")
        + (isKnown && fetched.whyNotFetched != nil ? " as they were fetched last" : "")
        + (failed.isEmpty ? "" : " (\(failed.joined(separator: "; ")))")
        + (fetched.whyNotFetched.map {
          "; \($0)\nmend that and run the gate again, as origin may hold a finished review by now. Where origin holds "
            + "none, the plan is still to be reviewed"
        } ?? "")
        + (beside.isEmpty
          ? ": review it with one-gate review plan \(added) in a clone of it on the Linux machine that reviews "
            + "plans, whose ~/\(reviewFileInHome) gives reviewers"
          : ". That commit also changes \(beside.joined(separator: ", ")): one-gate review reviews as a plan only "
            + "a commit of documents alone, and one-gate review plan refuses any other, so where one of those is no document, "
            + "delete the plan in a commit, then add it again in a commit of its own and push that; else run its "
            + "review with one-gate review plan \(added) in \(root)"))
  }
  guard off.isEmpty else {
    throw Refused(
      "\(off.joined(separator: "\n"))\n\(outside) and the rest of the work outside \(plansFolder) wait for the "
        + "review of each plan that stands: commit a plan alone, in a commit of documents alone (a plan committed "
        + "beside code is reviewed as code and never as a plan), push it, and its review is noted on origin once it "
        + "ends")
  }
  for plan in unreviewed {
    say(
      .passed(
        "gate: a plan stands with no review, which holds nothing back as its reviewer's quota is spent: \(plan); ask "
          + "another reader about it before it is built"))
  }
  if !reviewed.isEmpty {
    say(
      .passed(
        "gate: each \(unreviewed.isEmpty ? "" : "other ")plan in \(plansFolder) has a finished plan review noted on the "
          + "commit that added it: \(reviewed.joined(separator: ", "))"
          + (notes?.whyNotFetched.map { "; origin was not asked for newer notes: \($0)" } ?? ""))
    )
  }
}

/// The newest commit of `tip`'s history that added `path`, whole, or "" where none did. A merge added it where no parent
/// held it. git log's filter for added files also prints a merge that joined its parents' edits of the file, with no
/// file after its hash: that one added nothing and is passed over.
func commitThatAdded(_ path: String, inHistoryOf tip: String, repository: String) throws
  -> String
{
  let printed = try answer(
    git([
      // or a plan named a[b].md would be a pattern, which ab.md matches too
      "--literal-pathspecs", "log", "--format=%x00%H", "--name-only", "--diff-filter=A",
      "--no-renames",
      "--diff-merges=dense-combined", tip, "--", path,
    ]), in: repository)
  let added = printed.split(separator: "\0").lazy.map { $0.split(separator: "\n") }
    .first { $0.count > 1 }
  return added.map { String($0[0]) } ?? ""
}

/// A review's line that is a plan's, finished or failed.
func isOfAPlan(_ line: String) -> Bool {
  let words = line.split(separator: " ")
  return words.count > 4 && words[2] == "plan"
}

/// What the lines noted on the commit that added a plan say of the work it plans.
enum NotedOnAPlan: Equatable {
  /// A review of it finished, by any reviewer: the work goes on.
  case finished
  /// The newest line of each reviewer, given here, says that its quota is spent: the work goes on, and that is said.
  case noQuota([String])
  /// The lines of its reviews, none of them finished, or none at all: the work waits.
  case unfinished([String])

  init(lines: [String]) {
    let ofAPlan = lines.filter(isOfAPlan)
    let newest = newestOfEachReviewer(ofAPlan)
    if lines.contains(where: isAFinishedPlanReview) {
      self = .finished
    } else if !newest.isEmpty, newest.allSatisfy(isAPlanReviewWithNoQuota) {
      self = .noQuota(newest)
    } else {
      self = .unfinished(ofAPlan)
    }
  }
}

/// The last of each reviewer's lines, in its reviewers' order. Lines stand in the order of time in one reviewer's ref
/// alone, so the last line of all is the newest of nothing but the ref that is read last.
func newestOfEachReviewer(_ lines: [String]) -> [String] {
  Dictionary(
    lines.map { (String($0.prefix { $0 != " " }), $0) }, uniquingKeysWith: { _, later in later }
  ).sorted { $0.key < $1.key }.map(\.value)
}

/// A plan's review that never started, in one-gate review's words: `… failed: <reviewer>'s quota is spent`.
func isAPlanReviewWithNoQuota(_ line: String) -> Bool {
  isOfAPlan(line) && line.wholeMatch(of: /\S+ \S+ plan \S+ failed: \S+'s quota is spent/) != nil
}

/// A review's line that is a plan's and ended with its points: `<reviewer> <model> plan <excluded>..<tip> <points>`.
func isAFinishedPlanReview(_ line: String) -> Bool {
  let words = line.split(separator: " ", omittingEmptySubsequences: false)
  return words.count == 5 && words[2] == "plan" && !words[4].isEmpty
    && words[4].allSatisfy { $0.isASCII && $0.isNumber }
}

/// Whether origin's review notes are those of now, for the check of plans, which goes on without them.
private struct NotesOfOrigin {
  /// Nil where they were fetched.
  let whyNotFetched: String?

  init(fetchedInto repository: String, bound: Duration, say: (Line) -> Void) throws {
    do {
      try fetchReviewNotes(repository: repository, bound: bound, say: say)
      whyNotFetched = nil
    } catch let failed as FetchOfOriginFailed {
      try refuseIfInterrupted()
      whyNotFetched = failed.description
    } catch let refused as Refused {
      try refuseIfInterrupted()
      whyNotFetched = refused.description
    }
  }
}

/// `work`'s answer, with the lock of `clone` that goes around each fetch for reviews and each writing and pushing of a note,
/// as git refuses the second of two that change one ref at once. Each takes seconds; no review is made under it, and none of
/// what takes it is called by another that does, as it would wait for itself.
func holdingTheRefsOfReviews<Made>(
  of clone: String, say: (Line) -> Void, _ work: () throws -> Made
) throws -> Made {
  // of the repository, which its worktrees share with their refs
  let shared = try answer(
    git(["rev-parse", "--path-format=absolute", "--git-common-dir"]), in: clone)
  return try whileHolding(
    "\(shared)/one-gate-review-refs.lock", what: "the refs of the reviews in \(clone)",
    say: say, work)
}

/// Seconds that a git waits for the lock of a ref, or of the file of all that are packed, which another holds for the time
/// it takes to write one file.
let refLockWaitedFor = 30

/// The git of `words` that fetches into the refs of a clone, or writes or deletes one, under the lock of
/// `holdingTheRefsOfReviews`. That lock keeps apart what OneGate runs, and git's own tidying takes none of it: a fetch may
/// begin a `git gc` that goes on by itself once the fetch has ended, and packs the refs while the next git writes one. So
/// each waits `refLockWaitedFor` for a ref's lock that another git holds, where git's own way is to give up after a second, or
/// a tenth of one.
func gitThatWritesRefs(_ words: [String]) -> [String] {
  let wait = "\(refLockWaitedFor * 1000)"
  return git(
    ["-c", "core.filesRefLockTimeout=\(wait)", "-c", "core.packedRefsTimeout=\(wait)"] + words)
}

/// Origin's review notes fetched into `reviewNotesFetched`, refused with what git said where they are not. The flags and
/// bound are fetchNotes's, as for origin's gate notes.
func fetchReviewNotes(repository: String, bound: Duration, say: (Line) -> Void) throws {
  let (end, said) = try holdingTheRefsOfReviews(of: repository, say: say) {
    try attemptInOneLog(
      gitThatWritesRefs(
        [
          "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--prune", "--refmap=",
          "origin", "+\(reviewNotesOnOrigin)*:\(reviewNotesFetched)*",
        ]), in: repository, stoppingAfter: bound)
  }
  guard end == .exited(0) else {
    throw FetchOfOriginFailed(
      Refused(
        "origin's notes were not fetched, git fetch ended with \(end.whatHappened): \(said)",
        end: end))
  }
}

/// Whether origin's review notes were fetched here once.
private func holdsReviewNotes(_ repository: String) throws -> Bool {
  try !answer(git(["for-each-ref", "--count=1", reviewNotesFetched]), in: repository).isEmpty
}

/// Every line of the review notes on `commit` in the refs fetched from origin, as `linesNoted` reads a range's: a line
/// that the checkout's own `reviewNotesOnOrigin` holds alone is no review origin has. A note git cannot read is
/// refused, as without it a plan already reviewed would be taken for one that waits.
func reviewLines(of commit: String, repository: String) throws -> [String] {
  let refs = try answer(
    git(["for-each-ref", "--format=%(refname)", reviewNotesFetched]),
    in: repository
  ).split(separator: "\n")
  return try refs.flatMap { try linesOfTheNote(on: commit, in: String($0), repository: repository) }
}

/// Every line of the note of a review that `ref` has on `commit`, none where it has no such note.
func linesOfTheNote(on commit: String, in ref: String, repository: String) throws -> [String] {
  let note = try answerWhereItPasses(
    git(["notes", "--ref", ref, "show", commit]), in: repository,
    refused: { refused in
      // where the commit has no note in the ref
      guard refused.end != .exited(1) else { return }
      throw Refused(
        "the note on \(commit) in \(ref) of \(repository) cannot be read, so whether it is reviewed is not known: "
          + "\(refused)", end: refused.end)
    })
  return (note ?? "").split(separator: "\n").map(String.init)
}
