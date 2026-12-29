import Foundation
import RegexBuilder

/// The trailers each commit's message ends with: what the gate ran and what nothing ran.
let trailersOfACommit = ["Gate", "Untested"]

/// Each commit a push would publish (`unpublishedCommits`) ends its message with the trailers `trailersOfACommit`, as
/// git reads a commit message's trailers (the `%(trailers)` of git log, `git interpret-trailers --parse --no-divider`;
/// with no `--no-divider` it reads a mailed patch, whose message ends at a `---` line): a blank line before the last
/// paragraph, and each of its lines a trailer, so a paragraph of prose run into them, a blank line between them and the
/// attribution lines, or a trailer wrapped onto a line that starts with no space leaves git none. Read in every
/// repository, as each of the owner's commits ends so, whatever else is checked of it. Where origin's branch is not
/// fetched the check says so and passes.
package func refuseMessagesWithoutTheirTrailers(repository: String, say: (Line) -> Void) throws {
  guard let commits = try unpublishedCommits(repository: repository) else {
    say(
      .passed(
        "gate: no commit's message was read for its trailers, as origin's branch is not fetched, so what a push "
          + "would publish is not known"))
    return
  }
  try refuseWithoutTheirTrailers(commits, in: repository)
  say(
    .passed(
      commits.isEmpty
        ? "gate: no commit waits for a push, so no message was read for its trailers"
        : "gate: the "
          + (commits.count == 1
            ? "message of the 1 commit a push would publish ends"
            : "messages of the \(commits.count) commits a push would publish end")
          + " with \(trailersOfACommit.map { "\($0):" }.joined(separator: " and ")) trailers"
    ))
}

/// `one-gate trailers <commit>…`, for a hook before each push: the gate passes over a commit that any branch of origin
/// holds, as a forced push alone would mend it, so one pushed to a branch before its gate ran is refused here or nowhere.
/// `folder` may be in a bare repository, which some push from.
func refuseCommitsWithoutTheirTrailers(_ words: [String], in folder: String, say: (Line) -> Void)
  throws
{
  let began = ContinuousClock.now
  guard !words.isEmpty else {
    throw Refused("one-gate trailers is given no commit: \(usage(of: "trailers"))")
  }
  let (held, repository, errors) = try attempt(
    git(["rev-parse", "--absolute-git-dir"]), in: folder)
  guard held == .exited(0) else {
    throw Refused(
      "no git repository holds \(folder): run one-gate trailers in the commits' (git rev-parse ended with \(held.whatHappened): "
        + "\(errors))")
  }
  let commits = try words.map { word in
    let asked = "whether \(word) is a commit"
    guard let commit = try commitNamed(word, whichTells: asked, in: folder) else {
      throw Refused("one-gate trailers takes commits, and \(word) names none of \(repository)")
    }
    return commit
  }
  try refuseWithoutTheirTrailers(commits, in: folder)
  say(
    .passed(
      "one-gate trailers: the "
        + (commits.count == 1 ? "message of" : "messages of the \(commits.count) commits")
        + " \(commits.map { String($0.prefix(12)) }.joined(separator: " "))"
        + (commits.count == 1 ? " ends" : " end")
        + " with \(trailersOfACommit.map { "\($0):" }.joined(separator: " and ")) trailers (\(seconds(since: began))s)"
    ))
}

/// Whether a text out of a commit's message is `word`, by the bytes: nothing bounds a message, and a comparison of texts
/// takes the square of the length of a run of combining marks.
private func isTheWord(_ text: some StringProtocol, _ word: String) -> Bool {
  text.utf8.elementsEqual(word.utf8)
}

/// What a trailer says, lowercased and without what stands round it.
private func withoutItsMarks(_ value: String) -> String {
  value.lowercased().trimmingCharacters(
    in: .whitespaces.union(.punctuationCharacters).union(.symbols))
}

/// Whether what a trailer says stands there until its writer knows better: `GATE1`, `TODO: the count`, `to be written`.
/// Of a `Gate:` one word alone is no command with its end, nor is what begins as one yet to run; `none` is an answer to
/// either. What stands round one is no part of it, `<TBD>`: some of those marks are punctuation to Foundation (`*`, `"`),
/// the others symbols (`<`, a backtick, `~`).
private func isAPlaceholder(_ value: String, of trailer: String) -> Bool {
  let said = withoutItsMarks(value)
  if isTheWord(said, "none") { return false }
  // GATE1, or GATE1, GATE2
  let isTheTrailersName = said.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).allSatisfy {
    let withoutItsNumber = String($0.reversed().drop(while: \.isNumber).reversed())
    return isTheWord(withoutItsNumber, trailer.lowercased())
  }
  if isTheTrailersName { return true }
  if isTheWord(trailer, "Gate") {
    return !said.contains(/\s/) || said.contains(/^(?:(?:todo|tbd|fixme|xxx)\b|to be [a-z])/)
  }
  return said.contains(
    /^(?:(?:todo|tbd|fixme|xxx)(?: later)?(?::.*)?|to be (?:written|filled in|done|added|determined|decided|run))$/
  )
}

/// The clauses of what a `Gate:` says: each goes up to a `;` or the end of a sentence.
private func clauses(of said: String) -> [Substring] {
  said.split(separator: /;|\.\s/)
}

/// Whether a text, lowercased and without its backticks, tells how something ended: by one of the words of an end, or by
/// what a subcommand of OneGate prints last where it passed.
private func tellsAnEnd(_ said: String) -> Bool {
  hasAWordOfAnEnd(said) || tellsTheEndOfASubcommand(said)
}

/// Whether a text, lowercased, has a word of an end, a number, or output it quotes between double quotes. A word more here
/// lets a wrong message pass, a word less refuses a right one.
private func hasAWordOfAnEnd(_ said: String) -> Bool {
  said.contains(
    /\b(?:pass(?:es|ed)?|ok|exit(?:s|ed)?|fail(?:s|ed)?|refuse(?:s|d)?|clean|nothing|meets|met|green|built|completed?|succeeded)\b|[0-9]|"[^"]+"|“[^”]+”/
      .wordBoundaryKind(.simple))
}

/// Whether a text, lowercased and without its backticks, gives a subcommand of OneGate and behind it, in the same clause,
/// what that prints last where it passed, in words that `hasAWordOfAnEnd` does not have; a test holds by a run of each
/// subcommand that its words are known. Said of anything else such words tell no end (`this commit changed no file`), nor
/// where a run to come stands between the two, or a purpose (`one-gate standard, to see that the files meet the standard`).
private func tellsTheEndOfASubcommand(_ said: String) -> Bool {
  clauses(of: said).contains { clause in
    clause.matches(of: /(?<program>[\w-]+)\s+(?<subcommand>standard|format|trailers)(?![\w-])/)
      .contains { command in
        let behind = clause[command.range.upperBound...]
        let itsEnd =
          switch command.subcommand {
          case "standard": behind.firstRange(of: /\bmeet the standard(?!\w)/)
          case "format": behind.firstRange(of: /\bchanged (?:no file|during this run)(?!\w)/)
          default: behind.firstRange(of: /\bends? with gate:/)
          }
        guard programsOfAGate.contains(where: { isTheWord(command.program, $0) }), let itsEnd else {
          return false
        }
        let between = String(behind[..<itsEnd.lowerBound])
        return !namesARunToCome(between)
          && !between.contains(/\b(?:will|to)\b/.wordBoundaryKind(.simple))
      }
  }
}

/// The words by which a run is said to be still to come, wherever it is to run.
private var wordsOfARunToCome: Regex<Substring> {
  /follows|to follow|run next|will run|(?:is|are|still) to (?:run|come)|left to (?:the|a|one-?gate|make)/
}

/// Whether a text, lowercased and without its backticks, names a run as one that is to come.
private func namesARunToCome(_ said: String) -> Bool {
  said.contains(
    Regex {
      Anchor.wordBoundary
      ChoiceOf {
        wordsOfARunToCome
        /runs? after|see the next|runs (?:on|at) (?:this|the|that)|(?:next|last) (?:commit|merge)|(?:on|at) (?:[\w'’-]+ ){0,3}?tip/
      }
      Anchor.wordBoundary
    }.wordBoundaryKind(.simple))
}

/// Whether a `Gate:` names a run to come and tells of nothing how it ended, as it was written before the run whose end
/// it is to tell. One that begins with `none` answers that no run ended, and may name what is to come where `Untested:`
/// does too (`namesARunToComeAndNoWholeRunThatEnded`).
private func namesOnlyARunToCome(_ value: String) -> Bool {
  let said = String(value.unicodeScalars.filter { $0 != "`" }).lowercased()
  return !beginsWithNone(said) && namesARunToCome(said) && !tellsAnEnd(said)
}

/// Whether a `Gate:`, lowercased and without its backticks, answers that no run ended.
private func beginsWithNone(_ said: String) -> Bool {
  said.prefixMatch(of: /[\s*_(<]*none\b/.wordBoundaryKind(.simple)) != nil
}

/// Whether a `Gate:`, whatever it begins with, names a run to come and no whole run that ended, so that `Untested: none`
/// beside it, which says that nothing is left to run, is wrong. The end of anything else (a build, a run of one file of
/// tests, what a subcommand of OneGate prints) does not let it stand. A clause (up to a `;` or the end of a sentence)
/// that tells of a run which is over, a habit, a negation or a thing that is no run names none to come (`runsToCome`),
/// and is read for a whole run that ended; so is what stands between other commas than a run to come. Where the words do
/// not tell, the answer is no: a right message that is refused costs more than a wrong one that passes.
private func namesARunToComeAndNoWholeRunThatEnded(_ gate: String) -> Bool {
  let said = String(gate.unicodeScalars.filter { $0 != "`" }).lowercased()
  var namesOne = false
  var others: [String] = []
  for clause in clauses(of: said) {
    let toCome = runsToCome(in: clause)
    guard !toCome.isEmpty else {
      others.append(String(clause))
      continue
    }
    namesOne = true
    others += partsBetweenCommas(of: clause).filter { part in
      !toCome.contains { $0.overlaps(part.startIndex..<part.endIndex) }
    }.map { withoutConditions(String($0)) }
  }
  return namesOne && !namesAWholeRunThatEnded(others.joined(separator: ";"))
    && !others.contains(where: tellsThatTheWholeGateEnded)
}

/// Whether a text, lowercased and without its backticks, tells that the whole gate ended, where it calls it the whole or
/// the full gate or suite and does not name its command, by which alone `namesAWholeRunThatEnded` knows a run:
/// `the whole gate: exit 0`. It reads the whole part between two commas in which that name stands, what is before the name
/// too (`which passed the whole gate there`), without its conditions: the part tells that a run is over, and denies
/// nothing by `not`, `never`, a word that ends in `n't`, or `no` before the name. The rule on a run of a part of the tests
/// (`flagOfAPartOfTheTests`) does not ask this, but `namesAWholeRunThatEnded` alone.
private func tellsThatTheWholeGateEnded(_ said: String) -> Bool {
  said.split(separator: ",").contains { part in
    guard part.contains(/\b(?:whole|full) (?:gate|suite)\b/.wordBoundaryKind(.simple)) else {
      return false
    }
    let told = withoutConditions(String(part))
    return !told.contains(
      /\b(?:not|never)\b|n['’]t\b|\bno (?:whole|full)\b/.wordBoundaryKind(.simple))
      && tellsThatARunIsOver(told)
  }
}

private func partsBetweenCommas(of clause: Substring) -> [Substring] {
  clause.split(separator: ",", omittingEmptySubsequences: false)
}

/// The name of a run, with the flags it is given. A build is one only by what stands before it, as a change `builds on the
/// last commit`, too.
private var nameOfARun: Regex<Substring> {
  /\b(?:gates?|suites?|tests?|checks?|runs?|(?:the|swift|go|make|run|whole|full|all|release) builds?)(?:\s+--?[\w-]+)*(?![\w'’-])/
    .wordBoundaryKind(.simple)
}

/// A certain commit, merge, branch, series or stack, or a tip: one that its words tell from every other, by `the`, `this`,
/// `that`, `its`, `next`, `last` or the name of its owner. The tip of any branch, and what is said of a commit
/// (`the commit's files`, `the commit message`), are none.
private var aCertainCommit: Regex<Substring> {
  /(?:(?:the|this|that|its|next|last)|[^\s,:()'’]+['’]s?)\s+(?:(?!(?:an?|any|each|every|of|in|on|at|for|to|with|from|and|or|by)\s)[^\s,:()]+\s+){0,3}?(?:tip|commit|merge|branch|series|stack)(?![\w'’-])(?!\s+messages?\b)(?!\s+(?:of|to)\s+(?:an?|any|each|every)\b)/
}

/// Holds where neither `this commit` nor `this branch` follows, but for a tip of it (`this branch's tip`).
private var notThisCommitOrBranch: Regex<Substring> {
  /(?!this\s+(?:commit|branch)(?![\w'’-]|\s+tip\b))/
}

/// The places where a clause, lowercased and without its backticks, names a run that is still to come: the name of a run
/// with the words of one to come or a certain commit directly after it, or `runs on` or `runs at` a certain commit, whatever
/// runs there. `this commit` and `this branch` tell where a run was made as well (`one-gate test, run on this commit`), so
/// they name one to come behind a verb of one alone: `runs`, `is run`, `to run`. It names none where it says that nothing
/// runs, calls a check or a test new, which is something to be written, tells what is done by habit (on each commit, by
/// night, on a branch alone), or tells how that run ended.
private func runsToCome(in clause: Substring) -> [Range<Substring.Index>] {
  let named = Regex {
    nameOfARun
    /\s*,?(?:\s+(?:which|is|are|still))*\s+/
    ChoiceOf {
      Regex {
        wordsOfARunToCome
        Anchor.wordBoundary
      }
      Regex {
        /(?:on|at)\s+/
        notThisCommitOrBranch
        aCertainCommit
      }
      /runs?\s+after\s+(?:(?:the|this|that|its|next|last)\b|[^\s,:()'’]+['’])/
    }
  }.wordBoundaryKind(.simple)
  let runsThere = Regex {
    ChoiceOf {
      /\b(?:runs|(?:is|are|be|to|will)\s+run)\s+(?:on|at)\s+/
      Regex {
        /\brun\s+(?:on|at)\s+/
        notThisCommitOrBranch
      }
    }
    aCertainCommit
  }.wordBoundaryKind(.simple)
  return (clause.matches(of: named).map(\.range) + clause.matches(of: runsThere).map(\.range))
    .filter { isToCome($0, in: clause) }
}

/// Whether the run that a clause names at `place` is still to come, by what is said of it between the commas round it and
/// behind them, where no other run is named.
private func isToCome(_ place: Range<Substring.Index>, in clause: Substring) -> Bool {
  let begin = clause[..<place.lowerBound].lastIndex(of: ",").map(clause.index(after:))
  let end = clause[place.upperBound...].firstIndex(of: ",") ?? clause.endIndex
  let before = String(clause[(begin ?? clause.startIndex)..<place.lowerBound])
  let itself = String(clause[place])
  let after = String(clause[place.upperBound..<end])
  let later = partsBetweenCommas(of: clause[end...]).map(String.init).filter {
    !namesAnotherRun($0)
  }

  // what the verb of this run is said of, and no more: `not built: the gate runs on the tip` denies nothing of the gate
  let subject =
    before.split(
      separator: /[:(]|\b(?:but|as|since|because)\b/.wordBoundaryKind(.simple),
      omittingEmptySubsequences: false
    ).last.map(String.init) ?? ""
  if subject.contains(/\b(?:no|not|nothing|never|none of (?:the|them|these))\b/) { return false }
  if (subject + itself).contains(/\bnew\s+(?:[\w-]+\s+)?(?:checks?|tests?)\b/) { return false }

  let byHabit =
    /\b(?:any|each|every)\s+(?:[\w-]+\s+)?(?:commit|merge|branch|push|night)\b|\b(?:on|at|after|before|for|with)\s+an?\s+(?:[\w-]+\s+)?(?:commit|merge|branch)\b|\b(?:by|at)\s+night\b|\bnightly\b/
    .wordBoundaryKind(.simple)
  if ([subject + itself + after] + later).contains(where: { $0.contains(byHabit) }) { return false }
  // on the tip alone, on the branch of the stack alone, and not `on the tip, a text alone`
  if after.prefixMatch(of: /(?:\s+(?:of|to|in|on)(?:\s+[^\s,:()]+){1,2})*\s+alone\b/) != nil {
    return false
  }
  let said = withoutConditions(before) + withoutConditions(itself + after)
  return !([said] + later.map(withoutConditions)).contains(where: tellsThatARunIsOver)
}

/// Whether a part of a clause names a run of its own: `exit 0`, `1280 tests` and `every test step ran` are said of the one
/// before it, and a part that begins with a quotation mark is what that one printed, whatever words it has.
private func namesAnotherRun(_ part: String) -> Bool {
  if part.prefixMatch(of: /\s*["“]/) != nil { return false }
  return part.replacing(
    /\b(?:all|every|each|its|[0-9]+)\s+(?:(?:the|of|its)\s+)*(?:[\w-]+\s+)?(?:tests?|checks?|suites?)\b|\b(?:the|that)\s+run\b/
      .wordBoundaryKind(.simple), with: ""
  ).contains(nameOfARun)
}

/// A text without its conditions, as an end that stands in one tells of nothing: `once the build passes`. One goes up to a
/// `:` or a parenthesis.
private func withoutConditions(_ said: String) -> String {
  said.replacing(
    /\b(?:once|when|after|until|as soon as|if)\b[^:()]*/.wordBoundaryKind(.simple), with: "")
}

/// Whether a text, lowercased, without its backticks and its conditions, tells that a run is over: by an end or by words
/// that it ran, and not by those of an end that is to come (`has to pass`) or of what did not run (`none ran`).
private func tellsThatARunIsOver(_ said: String) -> Bool {
  let told = said.replacing(
    /\b(?:will|must|should|to)\s+(?:be\s+)?(?:pass(?:ed)?|exit|fail|refuse|clean|complete|green|built|ok)\b|\b(?:none|nothing|no [\w-]+)\s+(?:has\s+|was\s+|were\s+)?(?:ran|run)\b/
      .wordBoundaryKind(.simple), with: "")
  return tellsAnEnd(told)
    || told.contains(
      /\b(?:ran|ended|finished|(?:was|were|been|has|have|had) run)\b/.wordBoundaryKind(.simple))
}

/// The flag by which a text names a run that leaves tests out, as it was written, or nil: swift test's `--filter` and
/// `--skip`, which a program of tests started by itself takes too, xcodebuild's `-only-testing` and `-skip-testing`, and
/// `--step` of OneGate's `test`, which no other program has. This is the one list of them. `--skip-build` leaves no test
/// out, and `--skip` is another program's with no test named before it in its clause. `--check` is none, as it names a
/// check and no run of tests: beside `Untested: none` it does not tell that a test was left out.
private func flagOfAPartOfTheTests(_ value: String) -> String? {
  let said = String(value.unicodeScalars.filter { $0 != "`" })
  if said.contains(/--filter(?![\w-])/) { return "--filter" }
  if said.contains(/-only-testing(?![\w-])/) { return "-only-testing" }
  if said.contains(/one-?gate\stest\b[^;]*--step(?![\w-])/) { return "--step" }
  if clauses(of: said).contains(where: skipsTests) { return "--skip" }
  if said.contains(/-skip-testing(?![\w-])/) { return "-skip-testing" }
  return nil
}

/// Whether a clause holds a `--skip` behind a word of a test (`swift test`, `OneGateTests`, `make test FLAGS=--skip`). One
/// of git's leaves out a commit, whatever stands before it: `swift test: 1280 passed, git rebase --skip: ok`.
private func skipsTests(_ clause: Substring) -> Bool {
  clause.matches(of: /(?:^|[^\p{L}\p{N}-])--skip(?![\w-])/).contains { flag in
    let before = clause[..<flag.range.lowerBound]
    return before.contains(/test/.ignoresCase())
      && !before.contains(
        /\bgit\s(?:[^\s,:()]+\s+)*?(?:rebase|am|cherry-pick|revert)(?:\s+-[^\s,:()]+)*[\s"'“‘]*$/
          .wordBoundaryKind(.simple))
  }
}

/// Whether a `Gate:` names a run that may be of all the tests and tells how it ended: OneGate's `test` with neither a
/// step, a check nor a part, `make test`, and another program's run of its tests with no flag that leaves some out
/// (`flagOfAPartOfTheTests`; `swift test --skip-build`, a whole package or target), of which the syntax does not tell whether it was all. A run is
/// read from its command to the next one named or the next `;` or sentence, so what another run ended with is not its
/// end, and what another subcommand of OneGate prints (`tellsTheEndOfASubcommand`) is none of it. Where this cannot tell,
/// the answer is yes: a right message that is refused costs more than a wrong one that passes.
private func namesAWholeRunThatEnded(_ gate: String) -> Bool {
  let command =
    /(?:^|[^\w-])(?<name>one-?gate\stest|make test|swift test|xcodebuild|go test|npm test)(?![\w-])/
  let bare = String(gate.unicodeScalars.filter { $0 != "`" })
  for clause in clauses(of: bare) {
    let runs = clause.matches(of: command)
    for (number, run) in runs.enumerated() {
      let next = number + 1 < runs.count ? runs[number + 1].range.lowerBound : clause.endIndex
      let rest = clause[run.range.upperBound..<next]
      if flagOfAPartOfTheTests(String(clause[run.range.lowerBound..<next])) != nil { continue }
      // a check alone is no run of the tests, whole or part, and with a step's flag none is whole, whatever its program
      if rest.contains(/--(?:check|step)(?![\w-])/) { continue }
      // one-gate test fleet/unit
      if run.name.hasPrefix("one"),
        rest.prefixMatch(of: /(?:\s+--?[\w-]+)*\s+\p{L}[\w.-]*\/[\w.-]+/) != nil
      {
        continue
      }
      // xcodebuild builds, too
      if run.name == "xcodebuild", !rest.contains(/\btest\b/) { continue }
      if hasAWordOfAnEnd(rest.lowercased()) { return true }
    }
  }
  return false
}

/// The names of the program whose command a `Gate:` may give.
private let programsOfAGate = ["one-gate", formerProgram, earliestProgram]
/// The program before `formerProgram`, which users' histories write. What a run of it printed is not known here.
private let earliestProgram = "gate"

/// OneGate's own command, where a `Gate:` is that and nothing else, so that it tells no end: a program of
/// `programsOfAGate`, a subcommand the program has (`subcommands`), its flags (a letter after one or two hyphens) and
/// steps (a word that begins with a letter and holds one "/" with something on each side of it, as no name of a part or a
/// step has one: a count, `12/12`, and an address of a run say something more), and `on` with the one word of a machine or
/// a system. It is given with one space between its words, without its backticks and one full stop at its end.
/// `endsWithTheLineQuoted` is whether a run of it that ran its steps and passed ends with the line that
/// `beginningOfTheLastLineOfAPassedRun` begins: `test` with neither flag nor step, by any but the earliest program.
///
/// Whatever else the line says passes, as an outcome, or why there is none, is said in too many ways for a list of
/// words: two words after `on` are prose (`on the next commit`), and one bare word after the subcommand may be a part's
/// name or prose. The word `passed` right after the program's name is read as the subcommand it is. A command of another
/// program named alone passes too (`swift build`, or a program that runs OneGate's command elsewhere, with that command
/// after its name), which is a known limit: which of its words are a command is not known here.
private func oneGatesCommandAlone(_ value: String) -> (
  command: String, endsWithTheLineQuoted: Bool
)? {
  var bare = String(value.unicodeScalars.filter { $0 != "`" })
  if isTheWord(bare.suffix(1), ".") { bare.removeLast() }
  let words = bare.split(whereSeparator: \.isWhitespace).map(String.init)
  guard words.count >= 2, programsOfAGate.contains(where: { isTheWord(words[0], $0) }),
    subcommands.contains(where: { isTheWord(words[1], $0.name) })
  else { return nil }
  var given = words.dropFirst(2)
  if let before = given.dropLast().last, isTheWord(before, "on") { given.removeLast(2) }
  guard
    given.allSatisfy({
      $0.contains(/^--?\p{L}/) || $0.wholeMatch(of: /\p{L}[^\/]*\/[^\/]+/) != nil
    })
  else { return nil }
  return (
    words.joined(separator: " "),
    isTheWord(words[1], "test") && given.isEmpty && !isTheWord(words[0], earliestProgram)
  )
}

/// What each refusal of a `Gate:` says of a commit no gate ran on.
private let whereNoGateRan =
  "where no gate ran on this commit, write none with the reason (Gate: none (documents only)), and name a run that is "
  + "still to come under Untested:"

/// How a commit has both its trailers and its run, said by the refusal of a trailer that was written before the run.
private let theOrderOfARunAndItsCommit =
  "the run whose end a Gate: tells comes first, on the files the commit is then made of, as one-gate test reads them as "
  + "they lie and keeps its passes by the files, so the commit made of them needs no second run: of several commits made "
  + "before one whole run, each tells what ran for it alone (Gate: swift test --filter X: 3 tests passed), or Gate: "
  + "none, and names under Untested: the run that is still to come; the last is made after one-gate test has passed on "
  + "its files, and tells that. So no commit is reworded for a run that came after it (a merge too: git merge "
  + "--no-commit, the run, git commit)"

private func refuseWithoutTheirTrailers(_ commits: [String], in repository: String) throws {
  var off: [String] = []
  var toldByWhom: [String] = []
  var isWrittenBeforeItsRun = false
  for commit in commits {
    let read = try answer(
      git(["log", "-1", "--format=%h %s%x00%(trailers:only,unfold)%x00%B", commit]), in: repository)
    let parts = read.split(separator: "\0", maxSplits: 2, omittingEmptySubsequences: false)
    var decisions = try DecisionsToldByWhoMadeThem()
    decisions.read(String(parts.count == 3 ? parts[2] : ""), isTheLast: true)
    toldByWhom += decisions.found.map {
      "commit \(parts[0]): line \($0.line) of its message says \($0.says)"
    }
    let trailers = (parts.count > 1 ? parts[1] : "").split(separator: "\n").map { line in
      let said = line.split(separator: ":", maxSplits: 1).map {
        $0.trimmingCharacters(in: .whitespaces)
      }
      return (key: said.first ?? "", value: said.dropFirst().first ?? "")
    }
    let missing = trailersOfACommit.filter { key in !trailers.contains { isTheWord($0.key, key) } }
    for (key, value) in trailers
    where trailersOfACommit.contains(where: { isTheWord(key, $0) })
      && isAPlaceholder(value, of: key)
    {
      isWrittenBeforeItsRun = true
      off.append(
        "commit \(parts[0]): \(key): "
          + (value.isEmpty ? "is empty: " : "says \(value), which stands in place of an answer: ")
          + (isTheWord(key, "Gate")
            ? "write the commands that ran and the line of their output that tells how they ended (Gate: one-gate test "
              + "(exit 0: 12 tests)); \(whereNoGateRan)"
            : "write what nothing ran, or none"))
    }
    // what each `Gate:` says that is not refused yet for a run it was written before
    var answers: [String] = []
    for (key, value) in trailers where isTheWord(key, "Gate") {
      // one that stands in place of an answer is told as that alone
      if isAPlaceholder(value, of: key) { continue }
      if namesOnlyARunToCome(value) {
        isWrittenBeforeItsRun = true
        off.append(
          "commit \(parts[0]): Gate: says \(value), which names a run still to come and tells how nothing ended: write "
            + "Gate: none, and name that run under Untested: (Untested: one-gate test, which is still to run)"
        )
        continue
      }
      answers.append(value)
      guard let (command, endsWithTheLineQuoted) = oneGatesCommandAlone(value) else { continue }
      let line = "\"\(beginningOfTheLastLineOfAPassedRun(skipping: []))\""
      off.append(
        "commit \(parts[0]): Gate: says \(value), which names the command and no line of what the run printed: write "
          + "after the command the line "
          + (endsWithTheLineQuoted
            ? "that tells how its run ended, as it was printed (where every step ran and passed: Gate: \(command): \(line))"
            : "its own run ended with, as is done here for another command, one-gate test (Gate: one-gate test: \(line))")
          + "; \(whereNoGateRan)")
    }
    // `none` says that all ran
    let saysAllRan = trailers.contains {
      isTheWord($0.key, "Untested") && isTheWord(withoutItsMarks($0.value), "none")
    }
    // `none, a text alone` says no more than `none`; with any other word behind it, it may name what is still to run
    let saysNoneAsATextAloneChanged = trailers.contains {
      isTheWord($0.key, "Untested")
        && withoutItsMarks($0.value).wholeMatch(
          of: /none\s*[,:(](?:\s*\b(?:a|as|and|only|alone|changed|texts?|comments?|documents?)\b)+/
            .wordBoundaryKind(.simple)) != nil
    }
    if saysAllRan || saysNoneAsATextAloneChanged {
      let answered = answers.joined(separator: "; ")
      // a run to come beside a run of a part is the same fault, and told as that of the part alone
      if saysAllRan, let flag = flagOfAPartOfTheTests(answered), !namesAWholeRunThatEnded(answered)
      {
        off.append(
          "commit \(parts[0]): Untested: says none, which is that all ran, though Gate: names a run of a part of the tests "
            + "(\(flag)) and no whole run by its command with how it ended: write Untested: the tests that \(flag) left "
            + "out, left to one-gate test, or name the whole run in Gate: by its command with the line it ended with "
            + "(Gate: …; one-gate test: \"<the line it ended with>\")")
      } else if namesARunToComeAndNoWholeRunThatEnded(answered) {
        isWrittenBeforeItsRun = true
        off.append(
          "commit \(parts[0]): Untested: says none, which is that nothing is left to run, though Gate: says \(answered), "
            + "which names a run still to come: write Untested: one-gate test, which is still to run"
        )
      }
    }
    if !missing.isEmpty {
      isWrittenBeforeItsRun = true
      off.append(
        "commit \(parts[0]): git reads no \(missing.map { "\($0):" }.joined(separator: " and ")) trailer in its "
          + "message")
    }
  }
  var refusals: [String] = []
  if !off.isEmpty {
    refusals.append(
      "\(off.joined(separator: "\n"))\neach commit's message ends with "
        + "\(trailersOfACommit.map { "\($0):" }.joined(separator: ", ")) and the attribution lines (Co-Authored-By:) as "
        + "git trailers: one last paragraph after a blank line, with no blank line between them and each trailer on "
        + "one line (a line that goes on with no space first ends the trailers); git log -1 --format=%B <commit> | "
        + "git interpret-trailers --parse --no-divider shows what git reads"
        + (isWrittenBeforeItsRun ? ". \(theOrderOfARunAndItsCommit)" : ""))
  }
  if !toldByWhom.isEmpty {
    refusals.append(
      "\(toldByWhom.joined(separator: "\n"))\neach place above gives who decided and when as the authority: delete "
        + "who and when, and keep the reason")
  }
  guard refusals.isEmpty else {
    throw Refused(
      "\(refusals.joined(separator: "\n")). Reword each before the push: git "
        + "commit --amend for the last commit, a rebase that rewords for an earlier one; a merge or a revert git "
        + "writes has no trailers, so give it its message: git merge -m or -F, or git revert --no-commit, then git "
        + "commit -F")
  }
}
