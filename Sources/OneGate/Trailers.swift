import Foundation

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
  if said == "none" { return false }
  // GATE1, or GATE1, GATE2
  let isTheTrailersName = said.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).allSatisfy {
    $0.hasPrefix(trailer.lowercased()) && $0.dropFirst(trailer.count).allSatisfy(\.isNumber)
  }
  if isTheTrailersName { return true }
  if trailer == "Gate" {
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
        guard programsOfAGate.contains(String(command.program)), let itsEnd else { return false }
        let between = String(behind[..<itsEnd.lowerBound])
        return !namesARunToCome(between)
          && !between.contains(/\b(?:will|to)\b/.wordBoundaryKind(.simple))
      }
  }
}

/// Whether a text, lowercased and without its backticks, names a run as one that is to come.
private func namesARunToCome(_ said: String) -> Bool {
  said.contains(
    /\b(?:follows|to follow|run next|runs? after|see the next|will run|(?:is|are|still) to (?:run|come)|left to (?:the|a|one-?gate|make)|runs (?:on|at) (?:this|the|that)|(?:next|last) (?:commit|merge)|(?:on|at) (?:[\w'’-]+ ){0,3}?tip)\b/
      .wordBoundaryKind(.simple))
}

/// Whether a `Gate:` names a run to come and tells of nothing how it ended, as it was written before the run whose end
/// it is to tell. One that begins with `none` answers that no run ended, and may name what is to come where `Untested:`
/// does too (`answersNoneAndNamesARunToCome`).
private func namesOnlyARunToCome(_ value: String) -> Bool {
  let said = String(value.unicodeScalars.filter { $0 != "`" }).lowercased()
  return !beginsWithNone(said) && namesARunToCome(said) && !tellsAnEnd(said)
}

/// Whether a `Gate:`, lowercased and without its backticks, answers that no run ended.
private func beginsWithNone(_ said: String) -> Bool {
  said.prefixMatch(of: /[\s*_(]*none\b/.wordBoundaryKind(.simple)) != nil
}

/// Whether a `Gate:` that begins with `none` names a run to come, and no whole run that ended, so that `Untested: none`
/// beside it is wrong. What `namesARunToCome` finds is not enough here, as that is read where nothing tells an end: a
/// clause (up to a `;` or the end of a sentence) that tells of a run which is over names none to come by its place alone
/// (`the checks ran on the branch's tip`), nor does one that names no run (`its code is in the next commit`), nor one of
/// what a gate does by habit (`make test runs on the Mac alone`). Where the words do not tell, the answer is no: a right
/// message that is refused costs more than a wrong one that passes.
private func answersNoneAndNamesARunToCome(_ value: String) -> Bool {
  let said = String(value.unicodeScalars.filter { $0 != "`" }).lowercased()
  guard beginsWithNone(said) else { return false }
  let all = clauses(of: said).map(String.init)
  let others = all.filter { !isOfARunToCome(clause: $0) }
  return others.count < all.count && !namesAWholeRunThatEnded(others.joined(separator: ";"))
}

private func isOfARunToCome(clause: String) -> Bool {
  let aRun =
    /\b(?:gates?|suites?|tests?|checks?|builds?|make|runs?)\b/.wordBoundaryKind(.simple)
  let isOver =
    /\b(?:ran|pass(?:es|ed)|succeeded|failed|ended|exited|green|(?:was|were|been|has|have) run)\b/
    .wordBoundaryKind(.simple)
  let willRun =
    /\b(?:follows|to follow|run next|will run|(?:is|are|still) to (?:run|come)|left to (?:the|a|one-?gate|make))\b/
    .wordBoundaryKind(.simple)
  let runsThere =
    /\bruns (?:on|at) (?:[\w'’-]+ ){0,4}?(?:tip|commit|merge|series|branch|stack)\b/
    .wordBoundaryKind(.simple)
  let there =
    /\b(?:on|at) (?:[\w'’-]+ ){0,3}?(?:tip|(?:next|last) (?:commit|merge))\b/
    .wordBoundaryKind(.simple)
  // the whole gate, which is to follow
  let parts = clause.replacing(", which ", with: " which ").split(separator: ",")
  return parts.contains { part in
    if part.contains(there), part.contains(aRun), !clause.contains(isOver) { return true }
    if part.contains(isOver) { return false }
    return part.contains(runsThere) || part.contains(willRun) && part.contains(aRun)
  }
}

/// The flag by which a text names a run that leaves tests out, as it was written, or nil: swift test's `--filter` and
/// `--skip`, which a program of tests started by itself takes too, xcodebuild's `-only-testing` and `-skip-testing`, and
/// `--step` of OneGate's `test`. This is the one list of them. `--skip-build` leaves no test out, and `--skip` with no
/// test named before it is another program's (`git rebase --skip`). `--check` is none, as it names a check and no run of
/// tests: beside `Untested: none` it does not tell that a test was left out.
private func flagOfAPartOfTheTests(_ said: String) -> String? {
  if said.contains(/--filter(?![\w-])/) { return "--filter" }
  if said.contains(/-only-testing(?![\w-])/) { return "-only-testing" }
  if said.contains(/one-?gate\stest\b[^;]*--step(?![\w-])/) { return "--step" }
  if said.contains(/test[^;]*\s--skip(?![\w-])/) { return "--skip" }
  if said.contains(/-skip-testing(?![\w-])/) { return "-skip-testing" }
  return nil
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
      // a check alone is no run of the tests, whole or part
      if rest.contains(/--check(?![\w-])/) { continue }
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
  if bare.hasSuffix(".") { bare.removeLast() }
  let words = bare.split(whereSeparator: \.isWhitespace).map(String.init)
  guard words.count >= 2, programsOfAGate.contains(words[0]),
    subcommands.contains(where: { $0.name == words[1] })
  else { return nil }
  var given = words.dropFirst(2)
  if given.dropLast().last == "on" { given.removeLast(2) }
  guard
    given.allSatisfy({
      $0.contains(/^--?\p{L}/) || $0.wholeMatch(of: /\p{L}[^\/]*\/[^\/]+/) != nil
    })
  else { return nil }
  return (
    words.joined(separator: " "),
    words[1] == "test" && given.isEmpty && words[0] != earliestProgram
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
    let missing = trailersOfACommit.filter { key in !trailers.contains { $0.key == key } }
    for (key, value) in trailers
    where trailersOfACommit.contains(key) && isAPlaceholder(value, of: key) {
      isWrittenBeforeItsRun = true
      off.append(
        "commit \(parts[0]): \(key): "
          + (value.isEmpty ? "is empty: " : "says \(value), which stands in place of an answer: ")
          + (key == "Gate"
            ? "write the commands that ran and the line of their output that tells how they ended (Gate: one-gate test "
              + "(exit 0: 12 tests)); \(whereNoGateRan)"
            : "write what nothing ran, or none"))
    }
    for (key, value) in trailers where key == "Gate" {
      // one that stands in place of an answer is told as that alone
      if !isAPlaceholder(value, of: key), namesOnlyARunToCome(value) {
        isWrittenBeforeItsRun = true
        off.append(
          "commit \(parts[0]): Gate: says \(value), which names a run still to come and tells how nothing ended: write "
            + "Gate: none, and name that run under Untested: (Untested: one-gate test, which is still to run)"
        )
        continue
      }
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
    let gate = trailers.filter { $0.key == "Gate" }.map(\.value).joined(separator: "; ")
    let saysAllRan = trailers.contains {
      $0.key == "Untested" && withoutItsMarks($0.value) == "none"
    }
    if saysAllRan, let flag = flagOfAPartOfTheTests(gate), !namesAWholeRunThatEnded(gate) {
      off.append(
        "commit \(parts[0]): Untested: says none, which is that all ran, though Gate: names a run of a part of the tests "
          + "(\(flag)) and no whole run that ended: write Untested: the tests that \(flag) left out, left to one-gate "
          + "test, or name the whole run in Gate: with the line it ended with")
    }
    if saysAllRan {
      for (key, value) in trailers where key == "Gate" && answersNoneAndNamesARunToCome(value) {
        isWrittenBeforeItsRun = true
        off.append(
          "commit \(parts[0]): Untested: says none, which is that nothing is left to run, though Gate: says \(value), "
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
