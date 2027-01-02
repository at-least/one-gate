package import Foundation

/// The machine's file that `one-gate review` goes by, under the home folder (`ReviewMachineFile`): a JSON object whose
/// key `findings` is the git address of the private repository of findings, which this public repository does not name.
package let reviewFileInHome = ".config/one-gate/review.json"
/// OneGate's own clone of the findings, under the home folder, which nobody works in: each command makes it origin's
/// main again before it reads or writes, so what a killed run left is gone.
package let findingsCloneInHome = ".cache/one-gate/findings"

/// A file of the repository of findings: `<repository>/<name>.md`, its id `<repository>/<name>`, its proofs in the
/// folder `<id>/` beside it. The file is a line `---`, a line `<field>: <value>` for each field, a line `---`, the title
/// as `# <title>`, and the text. The fields a session is shown or that closing changes are read here; the others
/// (reviewer, model, reviewed, point, failures, machine) are kept as they stand.
package struct Finding: Equatable, Sendable {
  package let id: String
  package let title: String
  /// The header's lines in their order, as `field: value`.
  private(set) var header: [String]
  /// What follows the title, its blank lines at the end left out.
  private(set) var text: String

  package init?(id: String, file: String) {
    // by the bytes, as a split or a comparison of texts takes the square of the length of a run of combining marks; a CR
    // before an LF makes one character with it, which ends no line
    var before: UInt8?
    let lines = file.utf8.split(omittingEmptySubsequences: false) { byte in
      defer { before = byte }
      return byte == UInt8(ascii: "\n") && before != UInt8(ascii: "\r")
    }.map { String(Substring($0)) }
    func isTheFence(_ line: String) -> Bool { line.utf8.elementsEqual("---".utf8) }
    guard lines.first.map(isTheFence) == true,
      let end = lines.dropFirst().firstIndex(where: isTheFence)
    else { return nil }
    let after = lines[(end + 1)...].drop { $0.isEmpty }
    guard let title = after.first, title.utf8.starts(with: "# ".utf8) else { return nil }
    var text = Array(after.dropFirst())
    while text.last?.isEmpty == true { text.removeLast() }
    self.id = id
    self.title = String(Substring(title.utf8.dropFirst(2)))
    self.header = Array(lines[1..<end])
    self.text = text.joined(separator: "\n")
    guard self["state"] != nil else { return nil }
  }

  /// The value of the first line of the header that has the field, found by the bytes, as `init` says.
  package subscript(_ field: String) -> String? {
    header.lazy.compactMap { line -> String? in
      guard line.utf8.starts(with: "\(field):".utf8) else { return nil }
      let value = line.utf8.dropFirst(field.utf8.count + 1).drop { $0 == UInt8(ascii: " ") }
      return String(Substring(value))
    }.first
  }

  /// The value of each line of the header that has the field, in their order.
  func all(_ field: String) -> [String] {
    header.filter { $0.utf8.starts(with: "\(field): ".utf8) }.map {
      String(Substring($0.utf8.dropFirst(field.utf8.count + 2)))
    }
  }

  /// With `lines` after those of its header, and its text as `change` makes it.
  func adding(_ lines: [String], changing change: (String) -> String) -> Finding {
    var added = self
    added.header += lines
    added.text = change(text)
    return added
  }

  package var isOpen: Bool { self["state"]?.utf8.elementsEqual("open".utf8) == true }

  package var file: String {
    (["---"] + header + ["---", "# \(title)"]).joined(separator: "\n") + "\n" + text + "\n"
  }

  /// Closed, at `time`: its state, the outcome and the time in the header, and at its end what was said of it and when, a
  /// key in it by its kind. Of one closed before, the header has the new outcome alone, and the text keeps each closing,
  /// the last one last.
  func closed(_ closing: Closing, at time: String) -> Finding {
    var closed = self
    closed.header =
      header.filter {
        !$0.utf8.starts(with: "outcome:".utf8) && !$0.utf8.starts(with: "closed:".utf8)
      }.map {
        $0.utf8.starts(with: "state:".utf8) ? "state: closed" : $0
      } + ["outcome: \(closing.outcome)", "closed: \(time)"]
    closed.text = textWithItsLastClosingDated
    closed.text += "\n\n## Closed at \(time)\n\n\(withoutKeys(closing.words(of: self["kind"])))"
    return closed
  }
}

extension Finding {
  /// The text with the time at its last closing's heading, which an older OneGate wrote in the header alone, where the next
  /// closing's takes its place.
  var textWithItsLastClosingDated: String {
    var dated = text
    if let before = self["closed"], !dated.contains("\n\n## Closed at \(before)\n"),
      let heading = dated.range(of: "\n\n## Closed\n", options: .backwards)
    {
      dated.replaceSubrange(heading, with: "\n\n## Closed at \(before)\n")
    }
    return dated
  }
}

/// What the outcome of an answer begins with that was closed as its project raised the point again, before the new point's id.
let raisedAgainOutcome = "raised-again "

/// The outcome of a finding that nobody weighed.
let notTakenUp = "not-taken-up"

/// What a session did about a finding.
package enum Closing: Equatable, Sendable {
  /// It held, and the commit, whole, mends it.
  case mended(commit: String)
  /// It did not hold, and why.
  case noFault(why: String)
  /// Nobody weighed it, as one of a part that stands still, and why: whether it holds is not known, so whoever counts a
  /// reviewer's points that held counts it as neither.
  case notTakenUp(why: String)
  /// A failed review's, closed by OneGate once a range holding its tip was reviewed, by whichever reviewer: that range,
  /// `<A>[,<A>…]..<B>`.
  case reviewed(range: String)
  /// An answer's, closed by OneGate as the project that it was given raised the point again, as the finding `id` of the library.
  case raisedAgain(as: String)

  var outcome: String {
    switch self {
    case .mended(let commit): "mended \(commit)"
    case .noFault: "no-fault"
    case .notTakenUp: OneGate.notTakenUp
    case .reviewed(let range): "reviewed \(range)"
    case .raisedAgain(let id): "\(raisedAgainOutcome)\(id)"
    }
  }

  /// What the finding's text says of it, by the finding's `kind`, as what a project does of an answer is another thing.
  func words(of kind: String?) -> String {
    switch self {
    case .mended(let commit) where kind == kindOfAnAnswer:
      "The workaround was taken away in commit \(commit)."
    case .noFault(let why) where kind == kindOfAnAnswer: "Nothing was to be taken away: \(why)"
    case .notTakenUp(let why) where kind == kindOfAnAnswer: "The workaround stays: \(why)"
    case .mended(let commit): "Held, and mended in commit \(commit)."
    case .noFault(let why): "Did not hold: \(why)"
    case .notTakenUp(let why): "Not weighed, so not known to hold or not: \(why)"
    case .reviewed(let range):
      "Its last commit was reviewed in the range \(range)."
    case .raisedAgain(let id): "Not agreed to, and raised again as `\(id)`."
    }
  }
}

/// How a finding is closed, as a session is told it.
func closingCommands(_ id: String) -> String {
  "`one-gate review close \(id) mended <commit>`, the commit of this checkout that mends it, pushed, or "
    + "`one-gate review close \(id) no-fault \"<why>\"` where it does not hold, or `one-gate review close \(id) "
    + "not-taken-up \"<why>\"` where nobody weighs it, as of a part that stands still"
}

/// The end of a command some of whose reviewers failed, each said before.
private func refuse(failed: [String]) throws {
  guard failed.isEmpty else {
    throw Refused("failed by \(failed.joined(separator: ", ")), each said above")
  }
}

/// `one-gate review` given `words`, run in `folder`, which a checkout holds, with `home` the user's home folder.
package func review(
  _ words: [String], in folder: String, home: String, standardInput: FileHandle = .standardInput,
  say: @escaping @Sendable (Line) -> Void
) throws {
  let usage = usage(of: "review")
  switch words.first {
  case "findings" where Array(words.dropFirst()) == [listsRaised]:
    try listRaised(of: ReviewedCheckout(holding: folder), home: home, say: say)
  case "findings":
    try listFindings(
      Array(words.dropFirst()), of: ReviewedCheckout(holding: folder), home: home, say: say)
  case "raise":
    try raise(
      Array(words.dropFirst()), in: folder, home: home, input: standardInput, say: say)
  case "send" where words.count == 2:
    try sendKept(words[1], in: folder, home: home, say: say)
  case "close" where words.count >= 2:
    try close(Array(words.dropFirst()), in: folder, home: home, say: say)
  case "plan" where words.count == 2 || words.count == 4 && words[2] == byAReviewer:
    let machine = try ReviewMachineFile(home: home)
    let reviewers = try ReviewersAsked(words.dropFirst(2).last, of: machine)
    try refuse(
      failed: try reviewPlan(
        words[1], in: folder, by: reviewers, shown: machine.shown, home: home, say: say))
  case "range":
    guard let by = try ReviewerAndSystem(words.dropFirst()) else { fallthrough }
    let machine = try ReviewMachineFile(home: home)
    let reviewers = try ReviewersAsked(by.reviewer, of: machine)
    try refuse(
      failed: try reviewRangeOfACheckout(
        in: folder, by: reviewers, for: by.system, shown: machine.shown,
        findings: machine.findingsOrigin(), home: home, say: say))
  case "baseline" where [3, 4].contains(words.count) && words[1] == byAReviewer:
    try noteABaseline(
      at: words.count == 4 ? words[3] : nil, by: words[2], in: folder,
      machine: ReviewMachineFile(home: home), say: say)
  case "waiting" where words.dropFirst().first == eachClone:
    try reviewWaiting(Array(words.dropFirst(2)), from: folder, home: home, say: say)
  default:
    throw Refused(
      "one-gate review takes \(usage), and was given \(words.isEmpty ? "nothing" : words.joined(separator: " "))"
    )
  }
}

/// `one-gate review close <id> [<id>…] mended <commit>|no-fault <why>|not-taken-up <why>`, given the words after close:
/// every one of them closed in one commit and one push, or none, where the refusal names each that cannot be. One that was
/// closed as another outcome is closed anew. The same commit gives each project that raised one of them its answer.
private func close(
  _ words: [String], in folder: String, home: String, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let checkout = try ReviewedCheckout(holding: folder)
  // an id holds a /, so where no word is an outcome the first with none was meant for one
  let outcome =
    words.firstIndex { outcomesOfASession.contains($0) }
    ?? words.dropFirst().firstIndex { !$0.contains("/") } ?? words.endIndex
  guard outcome > 0 else {
    throw Refused(
      "nothing closed: no finding's id stands before \(words[0]): write one or more, as one-gate review findings lists "
        + "them")
  }
  let closing = try closingRead(Array(words[outcome...]), in: checkout.root, say: say)
  var ids: [String] = []
  var seen: Set<String> = []
  var wrong: [String] = []
  for given in words[..<outcome] {
    do {
      let id = try findingId(given, of: checkout.name)
      if seen.insert(id).inserted { ids.append(id) } else { wrong.append("\(id) is given twice") }
    } catch let refused as Refused { wrong.append(refused.description) }
  }
  let origin = try ReviewMachineFile(home: home).findingsOrigin()
  let address = withoutAPassword(try configuredOrigin(of: checkout.root) ?? "no origin")
  do {
    // by the outcome's word alone, as each commit that mends one is another
    var before: [String: Int] = [:]
    let count = "\(ids.count) finding\(ids.count == 1 ? "" : "s") of \(checkout.name)"
    var begin: ((GateSystem) -> WhereRangesBegin)?
    var said: [String] = []
    var answered: [String] = []
    var left: [String] = []
    /// The notes as they are now, beside what is asked for: a look that fails closes that all the same, and says so.
    func lookAtTheNotes() throws -> Bool {
      // of the try that begins alone
      said = []
      do {
        try fetchForReviews(checkout.root, say: say)
        let linux = try WhereRangesBegin(in: checkout.root, for: .linux)
        let macOS = try WhereRangesBegin(in: checkout.root, for: .macOS)
        begin = { $0 == .macOS ? macOS : linux }
      } catch {
        try refuseIfInterrupted()
        begin = nil
        say(
          .passed(
            "one-gate review: whether a failed review's commits are reviewed by now is not looked at, as "
              + saidOfAnEnd(by: error, in: "the look at \(checkout.root)")))
      }
      return true
    }
    let pushed = try changeFindings(
      at: origin, home: home, nothing: "nothing closed", atMost: boundOfAClosingsPushes, say: say,
      before: lookAtTheNotes
    ) { standing in
      before = [:]
      var closed: [Finding] = []
      var wrongNow = wrong
      var answers: [Finding] = []
      left = []
      var taken: Set<String> = []
      let time = timestamp()
      for id in ids {
        do {
          let finding = try standing.toClose(id, as: closing.outcome)
          if !finding.isOpen {
            before[String(finding["outcome"]?.prefix { $0 != " " } ?? "no outcome"), default: 0] +=
              1
          }
          closed.append(finding.closed(closing, at: time))
          let told = try standing.answers(
            to: finding, closedAs: closing, by: checkout.name, at: address, time, besides: &taken)
          answers += told.written
          left += told.left
        } catch let refused as Refused {
          try refuseIfInterrupted()
          wrongNow.append(refused.description)
        }
      }
      guard wrongNow.isEmpty else {
        throw Refused("nothing closed: \(wrongNow.joined(separator: "\n"))")
      }
      var change = ChangeOfFindings(
        closed + answers,
        message: "\(closing.outcome): \(count) closed\n\n"
          + (ids + answers.map { "answered by \($0.id)" }).joined(separator: "\n"))
      answered = answers.map(\.id)
      if let begin {
        (change, said) = try withTheFailuresRead(
          change, over: try standing.of(checkout.name), by: begin, at: time)
      }
      return change
    }
    guard let pushed else { return }
    for line in said { say(.passed("one-gate review: \(line)")) }
    if !answered.isEmpty {
      say(
        .passed(
          "one-gate review: who raised it is answered in the same commit, in its own list: \(answered.joined(separator: ", "))"
        ))
    }
    for line in left { say(.passed("one-gate review: \(line)")) }
    let anew =
      before.isEmpty
      ? ""
      : ", \(before.values.reduce(0, +)) of them closed before ("
        + before.sorted { $0.key < $1.key }.map { "\($0.value) as \($0.key)" }.joined(
          separator: ", ")
        + ")"
    say(
      .passed(
        "one-gate review: closed \(ids.count == 1 ? ids[0] : count) as \(closing.outcome)\(anew), pushed to "
          + "\(origin) as \(pushed), whose message names \(ids.count == 1 ? "it" : "each") "
          + "(\(seconds(since: began))s)"))
  }
}

/// The checkout a session works in, and the name its findings are filed by.
struct ReviewedCheckout {
  let root: String
  let name: String

  init(holding folder: String) throws {
    root = try Repository(holding: folder).root
    name = try reviewedName(of: root)
  }
}

func isAName(_ name: String) -> Bool {
  !name.isEmpty && !name.hasPrefix(".") && name.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil
}

/// The id given, as the list names it, or as the path of its file, and the repository whose finding it is.
func idOfAFinding(_ given: String) throws -> (repository: String, id: String) {
  var id = Substring(given)
  if let at = id.range(of: "/\(findingsCloneInHome)/") { id = id[at.upperBound...] }
  if id.hasSuffix(".md") { id = id.dropLast(3) }
  let parts = id.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
  guard parts.count == 2, parts.allSatisfy(isAName) else {
    throw Refused(
      "\(given) is no finding's id, which is <repository>/<name>, as one-gate review findings lists it"
    )
  }
  return (parts[0], parts.joined(separator: "/"))
}

/// The id given, of one of `repository`'s findings.
private func findingId(_ given: String, of repository: String) throws -> String {
  let (its, id) = try idOfAFinding(given)
  guard its == repository else {
    throw Refused(
      "\(given) is a finding of \(its), and this checkout is of \(repository): close it in a "
        + "checkout of \(its)")
  }
  return id
}

/// The words by which a session says what it did about a finding.
private let outcomesOfASession: Set = ["mended", "no-fault", "not-taken-up"]

/// `mended <commit>`, the commit looked up in `root` and given whole, `no-fault <why>` or `not-taken-up <why>`.
private func closingRead(_ words: [String], in root: String, say: (Line) -> Void) throws -> Closing
{
  let wanted =
    "write `mended <commit>` for one that held, `no-fault \"<why>\"` for one that did not, or `not-taken-up "
    + "\"<why>\"` for one that nobody weighed"
  switch words.first {
  case "mended" where words.count == 2:
    let asked = "nothing closed: whether \(words[1]) is a commit"
    guard let commit = try commitNamed(words[1], whichTells: asked, in: root) else {
      throw Refused(
        "nothing closed: there is no commit \(words[1]) in \(root): run it in the checkout that holds the commit"
      )
    }
    // on origin, so that the finding names a commit others can read, which no amend or rebase takes away
    let fetched = try holdingTheRefsOfReviews(of: root, say: say) {
      try attemptInOneLog(
        gitThatWritesRefs(["fetch", "--quiet", "origin"]), in: root, stoppingAfter: networkBound)
    }
    guard fetched.end == .exited(0) else {
      throw Refused(
        "nothing closed: git fetch origin in \(root) ended with \(fetched.end.whatHappened): \(why(fetched.log)); the commit "
          + "is looked for on origin, so mend the fetch and run the command again")
    }
    let holding = try answer(
      git(["branch", "--remotes", "--contains", commit, "--format=%(refname)"]), in: root)
    guard holding.split(separator: "\n").contains(where: { $0.hasPrefix("refs/remotes/origin/") })
    else {
      throw Refused(
        "nothing closed: commit \(commit.prefix(12)) is on no branch of origin: push it, then close the finding, "
          + "so that it names a commit others can read")
    }
    return .mended(commit: commit)
  case "no-fault" where words.dropFirst().contains(where: { !$0.allSatisfy(\.isWhitespace) }):
    return .noFault(why: words.dropFirst().joined(separator: " "))
  case "not-taken-up" where words.dropFirst().contains(where: { !$0.allSatisfy(\.isWhitespace) }):
    return .notTakenUp(why: words.dropFirst().joined(separator: " "))
  case "mended": throw Refused("nothing closed: mended takes one commit: \(wanted)")
  case "no-fault": throw Refused("nothing closed: no-fault takes why it is none: \(wanted)")
  case "not-taken-up":
    throw Refused("nothing closed: not-taken-up takes why nobody weighed it: \(wanted)")
  default:
    throw Refused(
      "nothing closed: \(words.first.map { "`\($0)` says no outcome" } ?? "no outcome stands after the ids"): \(wanted)"
    )
  }
}

/// The form of the time of a finding's header and of a range's line, as `2026-12-21T00:44:05+0800`.
func reviewTimeFormat() -> DateFormatter {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
  return format
}

/// Now, in `reviewTimeFormat`.
func timestamp() -> String { reviewTimeFormat().string(from: Date()) }

/// `work`'s answer, given OneGate's clone of the findings made main of `origin`, the machine's file's address, again, which no other process changes
/// while it works. Where `end` is given, neither the wait for another that holds the clone nor a git on it lasts longer.
func withFindings<Made>(
  at origin: String, home: String, until end: ContinuousClock.Instant? = nil, say: (Line) -> Void,
  _ work: (FindingsClone) throws -> Made
) throws -> Made {
  let clone = "\(home)/\(findingsCloneInHome)"
  try FileManager.default.createDirectory(
    atPath: folderHolding(clone), withIntermediateDirectories: true)
  return try whileHolding(
    "\(clone).lock", what: "OneGate's clone of the findings", until: end, say: say
  ) {
    try work(FindingsClone(origin: origin, clone: clone, until: end))
  }
}

/// What was to be pushed is not on origin, or is not known to be, for a cause that says nothing of it: another push came
/// first for as long as it was tried (`TriesOfAPush`), or origin did not answer whether it took the push. A review is not noted as
/// failed for it, as its points may be on origin.
struct PushOfNoKnownEnd: Error, CustomStringConvertible {
  let description: String
}

/// Whether git says of a push that another came first, in the words it has for it: where that one was in origin before this
/// one was begun, and where the two met there.
func saysThatAnotherPushCameFirst(_ words: String) -> Bool {
  [
    "(fetch first)", "(non-fast-forward)", "cannot lock ref", "failed to update ref",
    "incorrect old value",
  ].contains(where: words.contains)
}

/// What is said of a push that git ended as one that failed, and whose commit origin holds.
func saidOfAPushThatLanded(_ commit: String, on origin: String, _ ended: String) -> String {
  "\(origin) holds the commit \(commit), so the push that brought it is done, though git push \(ended)"
}

/// What one commit writes in the repository of findings: the findings, and each proof, a file of the machine copied to its
/// path there.
struct ChangeOfFindings {
  let findings: [Finding]
  let proofs: [(from: String, to: String)]
  let message: String

  init(_ findings: [Finding], proofs: [(from: String, to: String)] = [], message: String) {
    self.findings = findings
    self.proofs = proofs
    self.message = message
  }
}

/// How one push of a change of the findings ended.
private enum TriedPush {
  /// Origin has the change, as the commit of that short hash, or nothing was to be written.
  case done(String?)
  /// Another push came first, and origin's main stands at that hash by now.
  case lost(String, standingAt: String)
}

/// Commits what `made` gives and pushes that to the main of the findings' `origin`: the commit's short hash, or nil where
/// `made` gives nil, or `before` false, as nothing is to be written. Where another push came first, the clone is made
/// origin's main again, `made` is asked anew by what stands there, and that is pushed, for as long as `bound` says, with a
/// pause between. The clone's lock is held for one push alone, so that the other writers of this machine are not held up
/// meanwhile. `before` is asked before each try, outside that lock and before origin's findings are fetched, so that it
/// takes nothing from the time between that fetch and the push. A push that is lost for the whole time is refused, saying that
/// `nothing` was done, and what to do as `mend`. Where `end` is given, all of it is over by then: what is begun is stopped,
/// the wait for the clone and a push too, which origin may have taken all the same, and that is refused.
func changeFindings(
  at origin: String, home: String, nothing: String, mend: String = "run the same command again",
  atMost bound: Duration = boundOfAReviewsPushes, until end: ContinuousClock.Instant? = nil,
  clock: ClockOfPushes = ClockOfPushes(), say: (Line) -> Void, before: () throws -> Bool = { true },
  _ made: (_ standing: FindingsClone) throws -> ChangeOfFindings?
) throws -> String? {
  var tries = TriesOfAPush(atMost: bound, by: clock)
  while true {
    guard try before() else { return nil }
    let tried = try withFindings(at: origin, home: home, until: end, say: say) { findings in
      try findings.tried(nothing: nothing, mend: mend, say: say, made)
    }
    switch tried {
    case .done(let commit):
      if commit != nil { tries.saysThatItIsPushed("the findings' change", say: say) }
      return commit
    case .lost(let said, let tip):
      let line =
        "one-gate review: another push to \(origin) came first, so what is written there is worked out anew by what "
        + "stands at \(tip), and pushed again"
      guard try tries.goesOnAfterALoss(saying: line, say: say) else {
        throw PushOfNoKnownEnd(
          description:
            "\(said); another push came first \(tries.lost) times in \(tries.took)s, as long as is tried, and the clone "
            + "is origin's main again: \(mend)")
      }
    }
  }
}

/// `most`, or the time that is left until `end`, where one is given and that is less: the bound of a git, refused where none
/// is left to start it in.
func timeLeft(until end: ContinuousClock.Instant?, atMost most: Duration = programTimeBound)
  throws -> Duration
{
  guard let end else { return most }
  let left = end - .now
  guard left > .zero else {
    throw Refused("the time for it was over before git was started")
  }
  return min(left, most)
}

/// OneGate's clone of the findings, made origin's main again.
struct FindingsClone {
  let origin: String
  let clone: String
  /// By when each git that changes the clone or asks origin is stopped, beside its own bound, where the caller has no more time.
  private let end: ContinuousClock.Instant?
  /// Origin's main as it was taken, by its short hash.
  let tip: String

  init(origin: String, clone: String, until end: ContinuousClock.Instant? = nil) throws {
    self.origin = origin
    self.clone = clone
    self.end = end
    if !FileManager.default.fileExists(atPath: "\(clone)/.git") {
      let cloned = try attemptInOneLog(
        gitThatMakesARepository(.cloned, ["--no-checkout", origin, clone]),
        stoppingAfter: timeLeft(until: end, atMost: networkBound))
      guard cloned.end == .exited(0) else {
        throw Refused(
          "git clone \(origin) ended with \(cloned.end.whatHappened): \(why(cloned.log)); look at the address `findings` in the "
            + "machine's file ~/\(reviewFileInHome), and at this machine's sign-in to it")
      }
    }
    let configured = try configuredOrigin(of: clone) ?? "no origin"
    guard configured == origin else {
      throw Refused(
        "\(clone) is a clone of \(configured), and the machine's file \(reviewFileInHome) names \(origin): delete "
          + "\(clone), which one-gate makes again")
    }
    _ = try answer(
      git(["-C", clone, "fetch", "--quiet", "origin", "+refs/heads/main:refs/remotes/origin/main"]),
      stoppingAfter: timeLeft(until: end, atMost: networkBound))
    // forced, so that a file a killed run wrote, which origin has changed since, does not stop the checkout
    _ = try answer(
      git(["-C", clone, "checkout", "--quiet", "--force", "-B", "main", "origin/main"]),
      stoppingAfter: timeLeft(until: end))
    _ = try answer(
      git(["-C", clone, "clean", "--quiet", "-d", "--force", "-x"]),
      stoppingAfter: timeLeft(until: end))
    tip = try answer(git(["-C", clone, "rev-parse", "--short", "HEAD"]))
  }

  /// The findings of `repository`, those of one `kind` alone where that is given, by which their files' names begin: only of a
  /// kind of what one repository tells another.
  func of(_ repository: String, named kind: String? = nil) throws -> [Finding] {
    let folder = "\(clone)/\(repository)"
    guard FileManager.default.fileExists(atPath: folder) else { return [] }
    return try names(inFolder: folder).filter {
      $0.hasSuffix(".md") && (kind == nil || $0.hasPrefix("\(kind ?? "")-"))
    }
    .sorted().compactMap { try finding("\(repository)/\($0.dropLast(3))") }
  }

  /// The finding of the file `<id>.md`, nil where there is none; a file that is no finding is refused.
  func finding(_ id: String) throws -> Finding? {
    let path = "\(clone)/\(id).md"
    guard FileManager.default.fileExists(atPath: path) else { return nil }
    guard let finding = Finding(id: id, file: try textOfAll(ofFile: path))
    else {
      throw Refused(
        "\(path), in \(origin) at \(tip), is no finding: a finding's file is a line ---, a line <field>: <value> for "
          + "each field with state among them, a line ---, then # <title> and the text, each line ending with LF; "
          + "mend the file in the repository of findings")
    }
    return finding
  }

  /// The finding of `id`, refused where there is none, or where it was closed as `outcome` last: one that was closed as
  /// another is closed anew, as a wrong closing is put right so.
  func toClose(_ id: String, as outcome: String) throws -> Finding {
    guard let finding = try finding(id) else {
      throw Refused(
        "there is no \(clone)/\(id).md in \(origin) at \(tip): an id is the path of its file there, without .md, as "
          + "one-gate review findings lists it")
    }
    guard finding.isOpen || finding["outcome"] != outcome else {
      throw Refused(
        "\(id) was closed as \(outcome) already, at \(finding["closed"] ?? "a time not written")")
    }
    return finding
  }

  /// Commits what `made` gives and pushes that to origin's main once. After a push that failed origin's main is taken first:
  /// where it holds the commit, origin took the push and its answer was lost, so the change is made. A push that origin
  /// refuses for any other reason than another's coming first, by git's words or by what origin's main is then, leaves the
  /// clone as origin has it and is refused, saying that `nothing` was done.
  fileprivate func tried(
    nothing: String, mend: String, say: (Line) -> Void,
    _ made: (_ standing: FindingsClone) throws -> ChangeOfFindings?
  ) throws -> TriedPush {
    guard let change = try made(self) else { return .done(nil) }
    let refused = try push(change)
    let pushed = try answer(git(["-C", clone, "rev-parse", "HEAD"]))
    let short = try answer(git(["-C", clone, "rev-parse", "--short", "HEAD"]))
    guard let refused else { return .done(short) }
    try refuseIfInterrupted()
    let said = "\(nothing): git push to \(origin) \(refused)"
    if let end, .now >= end {
      // the clone is made origin's main again by whoever takes it next
      throw PushOfNoKnownEnd(
        description:
          "\(said), as the time for it was over; whether origin took it all the same is not known")
    }
    let standing: FindingsClone
    do { standing = try FindingsClone(origin: origin, clone: clone, until: end) } catch {
      try refuseIfInterrupted()
      throw PushOfNoKnownEnd(
        description:
          "\(said), unless origin took it all the same, which is not known, as \(error): mend that and \(mend)"
      )
    }
    if try isReached(pushed, by: standing.tip, called: "origin's main \(standing.tip)", in: clone) {
      say(.passed("one-gate review: \(saidOfAPushThatLanded(short, on: origin, refused))"))
      return .done(short)
    }
    guard standing.tip != tip || saysThatAnotherPushCameFirst(refused) else {
      throw Refused(
        "\(said); the clone is origin's main again, and no other push came first: mend what git's words name, then \(mend)"
      )
    }
    return .lost(said, standingAt: standing.tip)
  }

  /// The change written in the clone, committed and pushed to origin's main: nil, or how git push ended and what it said,
  /// where origin did not take it.
  private func push(_ change: ChangeOfFindings) throws -> String? {
    let (findings, proofs, message) = (change.findings, change.proofs, change.message)
    for finding in findings {
      try FileManager.default.createDirectory(
        atPath: folderHolding("\(clone)/\(finding.id)"),
        withIntermediateDirectories: true)
      try Data(finding.file.utf8).write(to: URL(fileURLWithPath: "\(clone)/\(finding.id).md"))
    }
    for proof in proofs {
      let to = "\(clone)/\(proof.to)"
      try FileManager.default.createDirectory(
        atPath: folderHolding(to), withIntermediateDirectories: true)
      if FileManager.default.fileExists(atPath: to) {
        try FileManager.default.removeItem(atPath: to)
      }
      try FileManager.default.copyItem(atPath: proof.from, toPath: to)
    }
    // the program's own author, and no hook: the user's hooks are for what a session commits
    let own = [
      "-C", clone, "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgSign=false", "-c",
      "user.name=one-gate",
      "-c", "user.email=one-gate@localhost",
    ]
    // by files, as Linux starts no program with a word of 128 KiB, which the message of some thousand ids is
    try inFolder { folder in
      let (paths, words) = ("\(folder)/paths", "\(folder)/message")
      try Data((findings.map { "\($0.id).md" } + proofs.map(\.to)).joined(separator: "\0").utf8)
        .write(to: URL(fileURLWithPath: paths))
      try Data(message.utf8).write(to: URL(fileURLWithPath: words))
      // by force, as a proof may be a .gitignore that another of them matches
      _ = try answer(
        git(own + ["add", "--force", "--pathspec-from-file=\(paths)", "--pathspec-file-nul"]),
        stoppingAfter: timeLeft(until: end))
      _ = try answer(
        git(own + ["commit", "--quiet", "--file", words]),
        stoppingAfter: timeLeft(until: end))
    }
    let pushed = try attemptInOneLog(
      git(own + ["push", "--quiet", "origin", "HEAD:refs/heads/main"]),
      stoppingAfter: timeLeft(until: end, atMost: networkBound))
    return pushed.end == .exited(0)
      ? nil : "ended with \(pushed.end.whatHappened): \(why(pushed.log))"
  }
}

/// The machine's file, `reviewFileInHome`: a JSON object whose keys are `findings`, the git address of the private
/// repository of findings, `reviewers`, a list of the agents that review (`Reviewer`), in whose order they do, and with it
/// `memory` and `shown`. Each command needs its own key alone, and a key that is not one of these is refused, so a misspelt
/// one is not passed over; `plans`, the key of the one reviewer before 0.38.0, and `reviewer`, before 0.39.0, are refused with
/// what to write.
struct ReviewMachineFile {
  let path: String
  let findings: String?
  /// None on a machine that reviews nothing.
  let reviewers: [Reviewer]
  /// The files and folders of the machine's own tools, by their whole paths, that a review's sandbox shows read-only
  /// where they stand, beside the system's own (`ReviewSandbox`). None of them may hold a key, as each reviewer reads it.
  let shown: [String]
  /// The most that all reviews of the machine may take together, given wherever one of the reviewers reviews here.
  let memory: MemoryOfReviews?

  static let findingsWanted =
    "\"findings\": \"<the git address of the private repository of findings>\""

  private static func wanted(at path: String) -> String {
    "write \(path) as a JSON object of \(findingsWanted), on a machine that reviews or gives reviews to a command "
      + "\"reviewers\": [\(Reviewer.wanted), …], and where one of them reviews on this machine \(MemoryOfReviews.wanted) "
      + "and \"shown\": [\"<whole path of the machine's tools that a review may run>\", …]"
  }

  /// The file as it is written under `home`, which is refused where it is not there or cannot be read.
  static func written(under home: String) throws -> (path: String, text: Data) {
    let path = "\(home)/\(reviewFileInHome)"
    do throws(NotRead) { return (path, try bytes(ofFile: path)) } catch {
      throw error.isGone ? Refused("there is no \(path): \(wanted(at: path))") : error
    }
  }

  init(home: String) throws {
    let file = try Self.written(under: home)
    try self.init(file.text, at: file.path)
  }

  /// What `data` says, the bytes of the file `path`, refused where it is not written as it is to be.
  init(_ data: Data, at path: String) throws {
    self.path = path
    let wanted = Self.wanted(at: path)
    // for the line of a mistake, which JSONSerialization does not give
    do { _ = try jsonWithLines(data) } catch {
      throw Refused("\(path):\(error.line): \(error.why)")
    }
    guard
      let object = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        as? [String: Any]
    else {
      throw Refused("\(path) is no JSON object: \(wanted)")
    }
    if object["plans"] != nil {
      throw Refused(
        "\(path) has the key plans, which is reviewers since OneGate 0.39.0, a list, and the reviewer's own key "
          + "reviewer is name, and its prompt plan-prompt: \(wanted)")
    }
    if object["reviewer"] != nil {
      throw Refused(
        "\(path) has the key reviewer, which is reviewers since OneGate 0.39.0, a list: write the reviewer it gives as "
          + "one of the list, with the key environment, {} where it is given no variable: \(wanted)"
      )
    }
    if let other = object.keys.sorted().first(where: {
      !["findings", "reviewers", "shown", "memory"].contains($0)
    }) {
      throw Refused("\(path) has the key \(other), which one-gate review does not read: \(wanted)")
    }
    if let given = object["findings"] {
      guard let origin = given as? String, !origin.isEmpty else {
        throw Refused("\(path)'s findings is no address: write \(Self.findingsWanted)")
      }
      findings = origin
    } else {
      findings = nil
    }
    let file = path
    if let given = object["reviewers"] {
      guard let list = given as? [Any], !list.isEmpty else {
        throw Refused("\(path)'s reviewers is no list of one or more: \(wanted)")
      }
      reviewers = try standingByForEachOther(
        list.enumerated().map { try Reviewer($0.element, number: $0.offset + 1, in: file) },
        in: file)
    } else {
      reviewers = []
    }
    guard let shown = (object["shown"] ?? [String]()) as? [String],
      shown.allSatisfy({ $0.hasPrefix("/") })
    else {
      throw Refused("\(path)'s shown is no list of whole paths: \(wanted)")
    }
    var places: Set<String> = []
    for given in shown {
      let place = ReviewSandbox.place(of: given)
      guard ReviewSandbox.Place(rawValue: place) == nil else {
        throw Refused(
          "\(path)'s \"shown\" names \(given), where each review's sandbox has a mount of its own, and systemd would take one of "
            + "the two and say nothing: take the path out of \"shown\"")
      }
      guard places.insert(place).inserted else {
        throw Refused("\(path)'s \"shown\" names \(place) twice: take one out")
      }
    }
    self.shown = shown
    let noneReviewsHere = reviewers.allSatisfy { $0.agent == nil }
    guard noneReviewsHere || object["shown"] != nil else {
      throw Refused(
        "\(path) gives reviewers and no shown, the machine's tools a review may run, [] for none: \(wanted)"
      )
    }
    guard noneReviewsHere || object["memory"] != nil else {
      throw Refused(
        "\(path) gives reviewers and no memory, the most that all reviews of the machine may take together: write "
          + "\(MemoryOfReviews.wanted) beside \"reviewers\"")
    }
    let memory = (object["memory"] as? String).flatMap(MemoryOfReviews.init)
    if memory == nil, let given = object["memory"] {
      throw Refused(
        "\(path) has the memory \(given), which is none: write \(MemoryOfReviews.wanted)")
    }
    self.memory = memory
    let names = reviewers.map(\.name)
    if let twice = names.first(where: { name in names.count { $0 == name } > 1 }) {
      throw Refused(
        "\(path) gives two reviewers the name \(twice), by which their notes, findings and locks are kept apart: "
          + "write a name of its own in each")
    }
  }

  func findingsOrigin() throws -> String {
    guard let findings else {
      throw Refused("\(path) gives no findings: write \(Self.findingsWanted) in it")
    }
    return findings
  }

  /// The bound of the reviews of this machine, nil where none is made here.
  var memoryOfTheReviewsHere: MemoryOfReviews? {
    reviewers.contains { $0.agent != nil } ? memory : nil
  }

  /// Sets that bound, as each command that starts a reviewer does first.
  func boundTheReviewsHere() throws {
    if let memory = memoryOfTheReviewsHere { try boundTheReviews(to: memory) }
  }

  func reviewersWithinTheMemory() throws -> [Reviewer] {
    let reviewers = try givenReviewers()
    try boundTheReviewsHere()
    return reviewers
  }

  func givenReviewers() throws -> [Reviewer] {
    guard !reviewers.isEmpty else {
      throw Refused(
        "\(path) gives no reviewers, so this machine reviews nothing: write \"reviewers\": [\(Reviewer.wanted), …] in "
          + "it, each that reviews here on a Linux machine where it is signed in")
    }
    return reviewers
  }
}
