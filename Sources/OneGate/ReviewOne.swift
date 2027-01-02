import Foundation

/// How `one-gate review one` is called, each kind of review by its own words.
let usagesOfOneReview = [
  "range <A>[,<A>…]..<B> \(usageOfTheSystem)", "plan <commit>",
  "part <path> <commit> <i>-of-<k>", "branch <A>..<B> \(usageOfTheSystem) < <the task>",
].map { "\(oneReview) \(byAReviewer) <name> \($0)" }

/// The word after `review` that asks for one review, and the flag that names its reviewer.
private let oneReview = "one"
let byAReviewer = "--reviewer"

/// The flag that names the system whose files a range or a branch is reviewed for, and how a usage shows it.
let onSystem = "--system"
let usageOfTheSystem =
  "[\(onSystem) \(GateSystem.allCases.map(\.reviewName).joined(separator: "|"))]"

/// What `byAReviewer` and `onSystem` name, each at most once and in either order, as the words after a review by hand.
struct ReviewerAndSystem {
  private(set) var reviewer: String?
  private(set) var system: GateSystem?

  /// nil where `words` hold anything else.
  init?(_ words: some Collection<String>) throws {
    var rest = Array(words)
    while let flag = rest.first {
      let word = rest.count > 1 ? rest[1] : nil
      switch flag {
      case byAReviewer where reviewer == nil && word != nil: reviewer = word
      case onSystem where system == nil: system = try systemAsked(by: word)
      default: return nil
      }
      rest.removeFirst(2)
    }
  }
}

/// The system that `word` names after `onSystem`, nil where nothing stands there.
func systemAsked(by word: String?) throws -> GateSystem {
  guard let word, let system = GateSystem(reviewName: word) else {
    throw Refused(
      "\(onSystem) takes \(GateSystem.allCases.map(\.reviewName).joined(separator: " or ")), and was given "
        + (word.map { $0.isEmpty ? "an empty word" : $0 } ?? "nothing"))
  }
  return system
}

/// Whether `words`, all that `one-gate` is given, ask for one review that they name.
func asksForOneReview(_ words: [String]) -> Bool { words.starts(with: ["review", oneReview]) }

/// One review, by its reviewer's name and what is reviewed, as the words of `one-gate review one` name it.
struct NamedReview: Equatable {
  enum Kind: Equatable {
    case plan(commit: String)
    case range(NamedRange)
    case part(NamedPart)
    /// Of a branch that has not landed, from the commit where it left the default one: the task that it was written for is given
    /// beside the words, on standard input.
    case branch(NamedRange)
  }
  let reviewer: String
  let kind: Kind
  /// The system whose files of a range or a branch are reviewed: nil where the words name none, and for every other kind.
  let system: GateSystem?

  /// `range <A>[,<A>…]..<B>`, `plan <commit>`, `part <path> <commit> <i>-of-<k>` or `branch <A>..<B>`, a word each.
  private var itsWords: [String] {
    switch kind {
    case .plan(let commit): ["plan", commit]
    case .range(let range): ["range", range.words]
    case .branch(let range): ["branch", range.words]
    case .part(let part):
      ["part", part.path, part.commit, "\(part.part.index)-of-\(part.part.of)"]
    }
  }

  /// `the plan 0123…cdef by fake`, as the lines of a run name what it is of.
  var said: String {
    "the \(itsWords.joined(separator: " "))\(system.map { " on \($0.rawValue)" } ?? "") by \(reviewer)"
  }

  /// The words of the command that makes it.
  var words: [String] {
    ["one-gate", "review", oneReview, byAReviewer, reviewer] + itsWords
      + (system.map { [onSystem, $0.reviewName] } ?? [])
  }

  /// The same as they are typed in a shell.
  var command: String { typedInAShell(words) }

  init(reviewer: String, kind: Kind, system: GateSystem? = nil) {
    self.reviewer = reviewer
    self.kind = kind
    self.system = system
  }

  /// The words after `one-gate review one`. A commit is given whole, as a note's line names it: a shorter one would name
  /// another commit once a second one begins so.
  init(_ words: [String]) throws {
    let command = "one-gate review \(oneReview)"
    let wanted =
      "\(command) takes \(usagesOfOneReview.map { "one-gate review \($0)" }.joined(separator: ", ")), and was given "
      + (words.isEmpty ? "nothing" : typedInAShell(words))
    guard words.count >= 3, words[0] == byAReviewer, !words[1].isEmpty else {
      throw Refused(wanted)
    }
    func whole(_ commit: String) throws -> String {
      guard isAWholeHash(commit) else {
        throw Refused(
          "\(command) takes each commit by its whole hash, of 40 digits, or of 64 in a repository of SHA-256 ids, and "
            + "was given \(quoted(commit)): git rev-parse prints the whole one of a shorter one, in a clone that holds the commit"
        )
      }
      return commit
    }
    func quoted(_ word: String) -> String { word.isEmpty ? "none" : word }
    var rest = Array(words[3...])
    reviewer = words[1]
    if ["range", "branch"].contains(words[2]), rest.count > 1, rest[1] == onSystem {
      system = try systemAsked(by: rest.count > 2 ? rest[2] : nil)
      rest.removeSubrange(1..<3)
    } else {
      system = nil
    }
    switch words[2] {
    case "plan" where rest.count == 1: kind = .plan(commit: try whole(rest[0]))
    case "range" where rest.count == 1, "branch" where rest.count == 1:
      guard let (_, after, tip) = rest[0].wholeMatch(of: /(.*?)\.\.([^.]*)/)?.output else {
        throw Refused(
          "\(command) takes a \(words[2]) as <A>[,<A>…]..<B>, the commits that the range begins after, one alone for a branch, "
            + "and its last one, and was given \(quoted(rest[0]))")
      }
      let range = NamedRange(
        excluded: try after.split(separator: ",", omittingEmptySubsequences: false)
          .map { try whole(String($0)) }, tip: try whole(String(tip)))
      if words[2] == "range" {
        kind = .range(range)
      } else {
        guard range.excluded.count == 1 else {
          throw Refused(
            "\(command) takes a branch from the one commit where it left the default branch, and was given "
              + "\(range.excluded.count): \(after)")
        }
        kind = .branch(range)
      }
    case "part" where rest.count == 3:
      guard !rest[0].isEmpty,
        let (_, index, of) = rest[2].wholeMatch(of: /([1-9][0-9]*)-of-([1-9][0-9]*)/)?.output,
        let index = Int(index), let of = Int(of), index <= of
      else {
        throw Refused(
          "\(command) takes a part as its path, the commit it is read at and its number, as 3-of-12, and was given "
            + typedInAShell(rest))
      }
      kind = .part(
        NamedPart(
          path: rest[0], commit: try whole(rest[1]), part: RangePart(index: index, of: of)))
    default: throw Refused(wanted)
    }
  }
}

/// How `one-gate review one` ended, by which a program that sent the review to this machine knows what to do with it: a
/// signal alone ends it otherwise, with 128 and its number. An error that nobody foresaw has the end that fits how far the
/// review came (`StageOfATurn`).
enum EndOfOneReview: CaseIterable {
  case reviewed
  case noLongerToBeMade
  case quotaSpent
  case failed
  case notToldAll
  case notOnOrigin
  case noReviewerStarted
  case refused

  var status: Int32 {
    switch self {
    case .reviewed: 0
    case .noLongerToBeMade: 79
    case .quotaSpent: 80
    case .failed: 81
    case .notToldAll: 82
    case .notOnOrigin: doneWithNoNote
    case .noReviewerStarted: couldNotRun
    case .refused: 1
    }
  }

  /// As the last line says it, and README's table.
  var said: String {
    switch self {
    case .reviewed:
      "reviewed, and its end is on origin, as is that of a range that asks nobody anything"
    case .noLongerToBeMade: "no longer to be made"
    case .quotaSpent: "the reviewer's quota is spent"
    case .failed:
      "the review failed, and the failure is on origin, but for one of a branch, whose failure the lines before say and "
        + "origin does not"
    case .notToldAll:
      "reviewed and noted, but a plan's points, or what is left unread of a part, did not reach the session, or may not have: "
        + "the lines before say what to send to whom"
    case .notOnOrigin:
      "reviewed, but its end is not on origin: the lines before name the one-gate review send that sends what was kept"
    case .noReviewerStarted:
      "no reviewer was started, or one that is not signed in and read nothing, as something is missing here, which another "
        + "machine may have, or as the review is another system's than this machine's, or as one-gate.json of origin's "
        + "default branch, or its list of hosts, is written wrong or closes a host that the reviewer needs, which is mended "
        + "there: the lines before say which"
    case .refused:
      "the words, or the machine's file as it is written, are refused, or by that file the review is not one that the reviewer "
        + "may make"
    }
  }

  /// nil is the end of a review that was left, as it was to be made no longer.
  init(_ end: EndOfATurn?) {
    self =
      switch end {
      case nil, .answered(.unfinishedAndNoted): .noLongerToBeMade
      case .done, .answered(.finished): .reviewed
      case .failed, .answered(.failed): .failed
      case .quotaSpent, .answered(.quotaSpent): .quotaSpent
      case .notBegun: .noReviewerStarted
      case .notNoted, .answered(.notNoted): .notOnOrigin
      case .failedOnceNoted: .notToldAll
      // of a review that is given to a command, which this one gives none to
      case .nothingStarted, .noEndCame, .falseEnd: .noReviewerStarted
      }
  }

  /// Says the last line of the run of `what`, and answers its exit status.
  func told(of what: String, say: (Line) -> Void) -> Int32 {
    let line = "one-gate review: \(what): \(said) (exit status \(status))"
    say(self == .reviewed ? .passed(line) : .failed(line))
    return status
  }
}

/// The variables that the reviewers of the machine's file are given, neither the name of which nor the value is printed by
/// `one-gate review one`, whose lines go to another machine and what that one keeps. The lines are those of the code that it
/// shares with commands typed by hand, which name a variable for whoever has to set it here.
private struct VariablesWithheld {
  private var names: Set<String> = []
  private var values: [String] = []

  init() {}

  init(of reviewers: [Reviewer]) {
    let agents = reviewers.compactMap(\.agent)
    names = Set(agents.flatMap { $0.environment.flatMap { [$0.key, $0.value] } })
    // the longest first, as one may hold another
    values = Set(agents.flatMap { $0.values().values }).filter { !$0.isEmpty }
      .sorted { $0.count > $1.count }
  }

  /// Of a machine's file that is refused, so that which of its words are variables is not known: each whole word that may be
  /// one, a capital that stands alone too, as that is a variable's name.
  init(inARefusedFile text: Data) {
    // a refusal prints what an escape stands for, so the n of \n is no letter of the word behind it
    let words = String(decoding: text, as: UTF8.self)
      .replacing(/\\(?:u[0-9A-Fa-f]{4}|[bfnrt])/, with: " ")
      .matches(of: /[A-Za-z0-9_]+/).map { String($0.output) }
    names = Set(words.filter { $0.wholeMatch(of: /[A-Z_][A-Z0-9_]*/) != nil })
  }

  func takenOut(of line: Line) -> Line {
    switch line {
    case .passed(let text): .passed(takenOut(of: text))
    case .failed(let text): .failed(takenOut(of: text))
    }
  }

  private func takenOut(of text: String) -> String {
    takenOut(of: text, values: values[...])
  }

  /// What stands beside a value is looked at alone, so that a shorter value is found in none of the words that are put in the
  /// place of a longer one.
  private func takenOut(of text: String, values: ArraySlice<String>) -> String {
    if let value = values.first {
      return text.components(separatedBy: value)
        .map { takenOut(of: $0, values: values.dropFirst()) }
        .joined(separator: "<the value of a variable of \"environment\">")
    }
    return text.replacing(/[A-Za-z0-9_]+/) { word in
      names.contains(String(word.output))
        ? "<a variable of \"environment\">" : String(word.output)
    }
  }
}

/// `one-gate review one --reviewer <name> …`, `words` those after `one`, in a clone of the repository, whose files need not be
/// checked out: the one review they name made here, where it is still to be made, for a program that knew it to be due and
/// sent it to this machine. No other is taken in its place, and no time is judged. How it ended is said in the last line and
/// answered as the exit status (`EndOfOneReview`), and after a signal the last lines say what of it is on origin.
func reviewOne(_ words: [String], in folder: String, home: String, say: (Line) -> Void) -> Int32 {
  var withheld = VariablesWithheld()
  func tell(_ line: Line) { say(withheld.takenOut(of: line)) }
  var what = "one review"
  var stage = StageOfATurn.beforeTheReviewer
  /// Its last line is said as it stands, of this program's own words, which a value as short as a digit would take apart.
  func ended(_ end: EndOfOneReview, as why: (any Error)? = nil) -> Int32 {
    // a review that came to its end stands though its reader went, and any other signal's status is the program's
    if let status = interruptedStatus, why != nil || status != 128 + SIGPIPE {
      // the points that were not told are said too, as nothing else tells anyone to send them
      if let why = why as? PointsNotTold { tell(.failed("one-gate review: \(why)")) }
      say(
        .failed(
          "one-gate review: \(what): a signal ended it (exit status \(status)), and \(stage.saidAfterASignal)"
        ))
      return status
    }
    if let why { tell(.failed("one-gate review: \(saidOfAnEnd(by: why, in: what))")) }
    return end.told(of: what, say: say)
  }

  let review: NamedReview
  // read whole before any other program is asked for anything, as whoever writes it waits for that
  var task = Data()
  do {
    review = try NamedReview(words)
    if case .branch = review.kind { task = try taskOfABranch(from: STDIN_FILENO, say: tell) }
  } catch { return ended(.refused, as: error) }
  what = review.said
  do {
    let file = try ReviewMachineFile.written(under: home)
    let machine: ReviewMachineFile
    do { machine = try ReviewMachineFile(file.text, at: file.path) } catch {
      withheld = VariablesWithheld(inARefusedFile: file.text)
      return ended(.refused, as: error)
    }
    withheld = VariablesWithheld(of: machine.reviewers)
    let given = try machine.givenReviewers()
    guard let reviewer = given.first(where: { $0.name == review.reviewer }) else {
      throw Refused(
        "\(file.path) gives no reviewer \(review.reviewer), but \(given.map(\.name).joined(separator: ", ")): name one of "
          + "those, or give it there, on a machine where it is signed in")
    }
    guard reviewer.agent != nil else {
      throw Refused(
        "\(file.path) gives the reviews of \(reviewer.name) to a command, by its \"\(Reviewer.givenTo)\", and would give this "
          + "one on for ever: send it to a machine whose file has \(reviewer.name) review there")
    }
    try machine.boundTheReviewsHere()
    return ended(
      try during(review.said) {
        try review.made(
          by: reviewer, machine, task: task, in: folder, home: home, reaches: { stage = $0 },
          say: tell)
      })
  } catch let refused as NotItsToReview {
    return ended(.refused, as: refused)
  } catch let refused as NoSystemOfTheGate {
    return ended(.refused, as: refused)
  } catch {
    return ended(EndOfOneReview(stage.end(by: error)), as: error)
  }
}

/// The refusal of a review whose `--system` the gate of its repository does not run on: no machine can make it, and its line
/// would say that a system reviewed what it has no part in.
private struct NoSystemOfTheGate: Error, CustomStringConvertible {
  let description: String
}

extension NamedReview {
  /// The review made by `reviewer`, or left where it is to be made no longer: every end but an error's, its cause said. `task`
  /// is a branch's, and empty for every other.
  fileprivate func made(
    by reviewer: Reviewer, _ machine: ReviewMachineFile, task: Data, in folder: String,
    home: String, reaches: (StageOfATurn) -> Void, say: (Line) -> Void
  ) throws -> EndOfOneReview {
    let clone = try Repository(holding: folder).root
    let system = try systemOfThisMachine(in: clone, say: say)
    let shown = machine.shown
    try refuseWhatIsMissing(for: [reviewer], shown: shown, home: home)
    let turn: TurnAsked
    switch kind {
    case .plan(let commit):
      let repository = try reviewedName(of: clone)
      try fetchForReviews(clone, say: say)
      do { turn = .plan(try PlanToReview(commit, in: clone, of: repository), .alone) } catch let
        none as NoPlanToReview
      {
        say(.failed("one-gate review: \(none)"))
        return if case .notOnOrigin = none { .noLongerToBeMade } else { .refused }
      }
    case .range(let range):
      turn = .range(
        .named(range), for: system, findings: try machine.findingsOrigin(), startsAReviewer: true)
    case .part(let part):
      turn = .part(.named(part), for: system, findings: try machine.findingsOrigin())
    case .branch(let range):
      turn = .branch(range, for: system, task: task, findings: try machine.findingsOrigin())
    }
    try refuseWhatIsNotItsToReview(
      by: reviewer, among: machine.reviewers, on: system, in: clone, say: say)
    let had = try turnHad(
      turn, of: clone, by: reviewer, among: machine.reviewers, shown: shown, home: home,
      reaches: reaches,
      say: say)
    if let why = had?.failure { say(.failed("one-gate review: \(why)")) }
    return EndOfOneReview(had?.end)
  }
}

extension NamedReview {
  /// The system that the review is for, which is this machine's: refused, before any reviewer starts, where it is the other,
  /// by its words or, where they name none, as the gate of the repository runs on the other alone by the last commit of the
  /// range, and of a part as that system reads the parts by the last commit of the default branch. Words that name a system
  /// that the gate does not run on are refused first, whatever this machine runs, as no machine could make that review
  /// (`NoSystemOfTheGate`) and whoever sent it here would send it on to the next.
  private func systemOfThisMachine(in clone: String, say: (Line) -> Void) throws -> GateSystem {
    let here = GateSystem.current
    func refuse(_ wanted: GateSystem, as why: String) throws {
      guard wanted != here else { return }
      throw Refused(
        "the \(itsWords.joined(separator: " ")) is to be reviewed on \(wanted.rawValue), as \(why), and this machine runs "
          + "\(here.rawValue): send it to a machine that runs \(wanted.rawValue)")
    }
    func refuseTheOtherThatIsAskedFor() throws {
      if let system { try refuse(system, as: "\(onSystem) \(system.reviewName) asks") }
    }
    let tip: String
    switch kind {
    case .plan: return here
    case .part:
      try fetchForReviews(clone, say: say)
      let last = try defaultBranch(of: clone).tip
      let its = try systemsToReview(at: last, in: clone)
      try refuse(its.ofTheParts, as: its.whyThePartsAreOfOne(asOf: last))
      return here
    case .range(let range), .branch(let range): tip = range.tip
    }
    try fetchForReviews(clone, say: say)
    // one that origin has no more is no longer to be made, which the look at the range says
    let asked = "whether \(tip.prefix(12)), the last commit of the range, is a commit"
    guard try commitNamed(tip, whichTells: asked, in: clone) != nil else {
      try refuseTheOtherThatIsAskedFor()
      return here
    }
    let its = try systemsToReview(at: tip, in: clone)
    if let system {
      let gate = "the repository does not have as of \(tip.prefix(12))"
      if let why = its.whyNotAsked(for: system, of: gate) {
        throw NoSystemOfTheGate(description: why)
      }
      try refuseTheOtherThatIsAskedFor()
    } else if its.systems.count == 1 {
      try refuse(its.systems[0], as: its.whyOfOneAlone(asOf: tip))
    }
    return here
  }

  /// Refuses a review on `here` that the machine's file does not let `reviewer` make, by the writers of its commits, which
  /// are the same whatever became of the branch since. A part is of files and of no writer. Of commits that origin does not
  /// have any more it says nothing, as the review is to be made no longer. The command it gives for another names a machine
  /// where that one reviews where its reviews are given to a command, as this command would give the review on for ever
  /// here.
  private func refuseWhatIsNotItsToReview(
    by reviewer: Reviewer, among all: [Reviewer], on here: GateSystem, in clone: String,
    say: (Line) -> Void
  ) throws {
    guard !reviewer.writers.mayHaveAll else { return }
    let commits: [String]
    // a plan is no system's
    var ofThis: GateSystem? = here
    switch kind {
    case .part: return
    case .plan(let commit): (commits, ofThis) = ([commit], nil)
    case .range(let range), .branch(let range):
      try fetchForReviews(clone, say: say)
      for given in range.excluded + [range.tip] {
        let asked = "whether \(given.prefix(12)) of the range is a commit"
        guard try commitNamed(given, whichTells: asked, in: clone) != nil else { return }
      }
      commits = try commitsInOrder(of: range, in: clone)
    }
    let written = try attributed(commits, in: clone)
    guard !written.isEmpty, let why = reviewer.whyNotIts(written, on: ofThis) else { return }
    throw NotItsToReview(
      "the \(itsWords.joined(separator: " "))", by: reviewer, why, written, among: all, on: ofThis,
      instead: {
        NamedReview(reviewer: $0, kind: kind, system: system).command
          + (isOfABranch ? " < <the task>" : "")
      },
      whereGivenTo: { "on a machine whose file has \($0) review there" })
  }

  private var isOfABranch: Bool { if case .branch = kind { true } else { false } }
}

extension StageOfATurn {
  /// What of a review is on origin whose run a signal ended here.
  var saidAfterASignal: String {
    switch self {
    case .beforeTheReviewer, .withACommand, .reviewing:
      "nothing that a reviewer gave in this run is on origin"
    case .writing:
      "whether its end is on origin is not known, as it was being written: one-gate review send of the folder that a "
        + "line before names sends what is missing of it, and with no folder named the same command again finds it there, "
        + "or makes the review"
    case .noted: "its end is on origin"
    }
  }
}
