import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let attribution = "Co-Authored-By: Claude <noreply@anthropic.com>"
private let day = "2026-11-28"

/// A repository whose origin holds its first commit, then a commit of its own for each message, not pushed.
private func withUnpushed(_ messages: [String], _ work: (String) throws -> Void) throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    for (number, message) in messages.enumerated() {
      try write(["file": "\(number)\n"], in: folder)
      try commit(message, in: folder)
    }
    try work(folder)
  }
}

private func refusal(_ folder: String) -> String? {
  do {
    try refuseMessagesWithoutTheirTrailers(repository: folder) { _ in }
    return nil
  } catch {
    return "\(error)"
  }
}

/// The trailers are read as git reads them: one last paragraph of trailers alone, a line that goes on starting with a
/// space.
@Test(arguments: [
  "Title\n\nBody.\n\nGate: swift test: 3 passed\nUntested: none\n\(attribution)",
  "Title\n\nGate: swift test: 3 passed, and the full gate\n  is left to make test\nUntested: none\n\(attribution)",
  "Title\n\nGate: swift test\nUntested: none",
  // a --- line ends no commit message, though git interpret-trailers --parse without --no-divider stops there
  "Title\n\nBody.\n---\nMore body.\n\nGate: swift test\nUntested: none\n\(attribution)",
])
func aMessageThatEndsWithItsTrailersPasses(message: String) throws {
  try withUnpushed([message]) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// The shapes of messages whose Gate: and Untested: lines git reads as no trailers: a blank line before the attribution,
/// a paragraph of prose run into them, a trailer wrapped onto a line that starts with no space, and none at all.
@Test(arguments: [
  "Title\n\nBody.\n\nGate: swift test\nUntested: none\n\n\(attribution)",
  "Title\n\nBody that goes on.\nGate: swift test\nUntested: none\n\(attribution)",
  "Title\n\nGate: a long line\nwrapped\nUntested: none\n\(attribution)",
  "Title\n\nBody.",
  "Title\n\nBody.\n\nGate: swift test\nUntested: none\n---\n\(attribution)",
])
func aMessageWhoseTrailersGitDoesNotReadIsRefused(message: String) throws {
  try withUnpushed(["Good\n\nGate: swift test\nUntested: none", message]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let said = try #require(refusal(folder))
    #expect(
      said.hasPrefix(
        "commit \(short) Title: git reads no Gate: and Untested: trailer in its message\n"),
      "\(said)")
    // the good one is not named
    #expect(!said.contains("Good"), "\(said)")
    #expect(said.contains("one last paragraph after a blank line"), "\(said)")
    #expect(
      said.contains("git interpret-trailers --parse --no-divider shows what git reads"), "\(said)")
  }
}

/// git writes a merge's message and a revert's with no trailers: the refusal says how to give each its own.
@Test func aMergeGitWritesIsRefusedWithHowToGiveItsMessage() throws {
  try withUnpushed(["Good\n\nGate: swift test\nUntested: none"]) { folder in
    try git(["checkout", "--quiet", "-b", "side", "HEAD~1"], in: folder)
    try write(["side": "1\n"], in: folder)
    try commit("Side\n\nGate: swift test\nUntested: none", in: folder)
    try git(["checkout", "--quiet", "-"], in: folder)
    try git(["merge", "--quiet", "--no-edit", "side"], in: folder)
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let said = try #require(refusal(folder))
    #expect(said.hasPrefix("commit \(short) Merge branch 'side'"), "\(said)")
    #expect(
      said.hasSuffix(
        "a merge or a revert git writes has no trailers, so give it its message: git merge -m or -F, or git "
          + "revert --no-commit, then git commit -F"), "\(said)")
  }
}

/// One commit is said as one.
@Test func oneCommitIsSaidAsOne() throws {
  try withUnpushed(["Title\n\nGate: swift test\nUntested: none"]) { folder in
    var said: [Line] = []
    try refuseMessagesWithoutTheirTrailers(repository: folder) { said.append($0) }
    let line = try #require(said.first)
    guard case .passed(let text) = line else {
      Issue.record("\(line) is no pass")
      return
    }
    #expect(
      text.hasPrefix(
        "gate: the message of the 1 commit a push would publish ends with Gate: and Untested: trailers"
      ),
      "\(text)")
  }
}

/// A branch of origin that holds a commit hides it from the gate, so the hook before the push asks of the commits alone.
@Test func theCommitsGivenAreReadForTheirTrailersWhateverOriginHolds() throws {
  try withUnpushed(["Of prose", "Of prose too", "Title\n\nGate: swift test\nUntested: none"]) {
    folder in
    try git(["push", "--quiet", "origin", "HEAD:refs/heads/aside"], in: folder)
    #expect(refusal(folder) == nil)
    let both = try #require(asked(["HEAD~2", "HEAD~1", "HEAD"], in: folder).refused)
    let named = both.split(separator: "\n").filter {
      $0.contains("git reads no Gate: and Untested: ")
    }
    #expect(named.count == 2, "\(both)")
    #expect(asked(["HEAD"], in: folder).refused == nil)
    #expect(asked(["nowhere"], in: folder).refused?.contains("nowhere names none of") == true)
    #expect(
      asked([], in: folder).refused
        == "one-gate trailers is given no commit: one-gate trailers <commit>…")
  }
}

/// Git warns of a folder of objects the clone borrows from that is gone, and names each commit all the same.
@Test func theCommitsOfACloneOfWhichGitWarnsAreReadForTheirTrailers() throws {
  try withUnpushed(["Title\n\nGate: swift test\nUntested: none"]) { folder in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try write([".git/objects/info/alternates": "\(folder)/../gone\n"], in: folder)
    let (refused, said) = asked(["HEAD"], in: folder)
    #expect(refused == nil, "\(refused ?? "")")
    #expect(said.first?.contains("the message of \(tip.prefix(12)) ends with ") == true, "\(said)")
    #expect(asked(["nowhere"], in: folder).refused?.contains("nowhere names none of") == true)
  }
}

/// A push may leave from a bare mirror, which has no work tree, as from a checkout.
@Test func commitsOfABareRepositoryAreReadForTheirTrailers() throws {
  try withUnpushed([
    "Of prose", "One\n\nGate: swift test\nUntested: none",
    "Two\n\nGate: swift test\nUntested: none",
  ]) {
    folder in
    let bare = "\(folder)/../mirror.git"
    try git(["clone", "--quiet", "--mirror", folder, bare], in: folder)
    let commits = try gitAnswer(["log", "-2", "--format=%h", "--abbrev=12"], in: folder)
      .split(separator: "\n").joined(separator: " ")
    let passed = asked(["HEAD", "HEAD~1"], in: bare)
    #expect(passed.refused == nil)
    #expect(
      passed.said.first?.contains(
        "the messages of the 2 commits \(commits) end with Gate: and Untested: trailers (") == true,
      "\(passed.said)")
    #expect(asked(["HEAD~2"], in: bare).refused?.contains("Of prose: git reads no Gate:") == true)
  }
  try inFolder { folder in
    #expect(
      asked(["HEAD"], in: folder).refused?.hasPrefix(
        "no git repository holds \(folder): run one-gate trailers in the commits'") == true)
  }
}

private func asked(_ words: [String], in folder: String) -> (refused: String?, said: [String]) {
  var said: [String] = []
  do {
    try refuseCommitsWithoutTheirTrailers(words, in: folder) { said.append("\($0)") }
    return (nil, said)
  } catch { return ("\(error)", said) }
}

/// One trailer of the two missing is named alone.
@Test func theMissingTrailerIsNamed() throws {
  try withUnpushed(["Title\n\nGate: swift test\n\(attribution)"]) { folder in
    #expect(refusal(folder)?.contains("git reads no Untested: trailer") == true)
  }
}

/// A pushed commit is origin's, and a repository whose origin's branch is not fetched has nothing known to publish.
@Test func whatOriginHoldsOrWhereNoBranchIsFetchedIsNotRead() throws {
  try withUnpushed(["Title\n\nBody."]) { folder in
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    #expect(refusal(folder) == nil)
  }
  try inRepository(["README.md": "a\n"]) { folder in
    var said: [Line] = []
    try refuseMessagesWithoutTheirTrailers(repository: folder) { said.append($0) }
    #expect(
      said == [
        .passed(
          "gate: no commit's message was read for its trailers, as origin's branch is not fetched, so what a push "
            + "would publish is not known")
      ])
  }
}

/// What `one-gate due` fetched of origin's main is origin's, though the clone's origin/main lags it: a run of the tip it
/// named, in a worktree of that clone, publishes nothing.
@Test func whatALookAtWhatIsDueFetchedOfOriginIsNotRead() throws {
  try withUnpushed([]) { folder in
    try write(["file": "pushed\n"], in: folder)
    try commit("Pushed elsewhere\n\nBody.", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    // origin/main as the clone's own last fetch left it, before the push
    try git(["update-ref", "refs/remotes/origin/main", "HEAD~1"], in: folder)
    #expect(refusal(folder) != nil)
    _ = try fetchedMain(in: folder)
    #expect(
      try gitAnswer(["rev-parse", "origin/main"], in: folder)
        == gitAnswer(["rev-parse", "HEAD~1"], in: folder))
    #expect(refusal(folder) == nil)
  }
}

/// The reasons that each refusal of a `Gate:` gives as an example, which pass.
private let reasonsForNoGate = ["none (documents only)"]
private let whereNoGateRan =
  "where no gate ran on this commit, write none with the reason (Gate: \(reasonsForNoGate[0])), and name a run that "
  + "is still to come under Untested:"

/// A message is often written before its gate ran, and reworded after it: what stands there meanwhile is no answer.
@Test(arguments: [
  ("GATE1", "none", "Gate: says GATE1"), ("to be written", "none", "Gate: says to be written"),
  ("TODO: the count", "none", "Gate: says TODO: the count"),
  ("passed", "none", "Gate: says passed"),
  ("swift test", "tbd", "Untested: says tbd"),
  ("swift test", "UNTESTED", "Untested: says UNTESTED"),
  ("swift test", "To be filled in.", "Untested: says To be filled in."),
  ("…", "none", "Gate: says …"), ("GATE1, GATE2", "none", "Gate: says GATE1, GATE2"),
  ("to be written after the run", "none", "Gate: says to be written after the run"),
  ("todo once it ran", "none", "Gate: says todo once it ran"),
  ("swift test", "to be determined", "Untested: says to be determined"),
  ("swift test", "todo later", "Untested: says todo later"),
  // marks round it that CharacterSet has for symbols, and that Markdown or a template writes
  ("<to be written>", "none", "Gate: says <to be written>"),
  ("swift test", "<TBD>", "Untested: says <TBD>"),
  ("swift test", "<TODO>", "Untested: says <TODO>"),
  ("`TODO`", "none", "Gate: says `TODO`"), ("swift test", "`TBD`", "Untested: says `TBD`"),
  ("swift test", "**TBD**", "Untested: says **TBD**"),
  ("swift test", "\u{201C}to be written\u{201D}", "Untested: says \u{201C}to be written\u{201D}"),
  ("swift test", "~TODO~", "Untested: says ~TODO~"),
  ("swift test", "=> TBD <=", "Untested: says => TBD <="),
  // a combining mark makes another letter of the last one of the name, and one word is no command all the same
  ("GATE\u{301}1", "none", "Gate: says GATE\u{301}1"),
])
func aPlaceholderIsNoTrailer(gate: String, untested: String, said: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: \(untested)\n\(attribution)"]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let refused = try #require(refusal(folder))
    #expect(refused.hasPrefix("commit \(short) Title: \(said), "), "\(refused)")
    #expect(!refused.contains("git reads no"), "\(refused)")
    let line = try #require(refused.split(separator: "\n").first)
    #expect(line.hasSuffix(whereNoGateRan) == said.hasPrefix("Gate:"), "\(line)")
  }
}

/// git reads a key with nothing after it as a trailer.
@Test(arguments: [("", "none", "Gate"), ("swift test", "", "Untested")])
func aTrailerWithNoValueIsToldAsEmpty(gate: String, untested: String, key: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: \(untested)\n\(attribution)"]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let line = try #require(refusal(folder)?.split(separator: "\n").first)
    #expect(line.hasPrefix("commit \(short) Title: \(key): is empty: write "), "\(line)")
    #expect(!line.contains("stands in place of"), "\(line)")
  }
}

@Test(arguments: [
  ("none", "none"), ("make test", "macOS"), ("<none>", "`none`"),
  ("swift test (exit 0: 12 tests)", "todo lists on iOS"),
  ("swift test (exit 0: 12 tests)", "MachineTests, to be written about nowhere"),
  ("swift test (exit 0: 12 tests)", "TODO comments in the editor"),
  ("swift test (exit 0: 12 tests)", "to be run on a Mac: the iOS tests"),
  // with a combining mark after its last letter it is not the trailer's name
  ("swift test", "UNTESTED\u{301}"), ("GATE1, GATE\u{301}2", "none"),
])
func anAnswerOfAFewWordsIsATrailer(gate: String, untested: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: \(untested)"]) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// The program before `onegate`, as the histories of its users name it. No text here names a subcommand of it in full, as
/// a reader would run it (`noTextNamesASubcommandOfTheOldProgram`).
private let old = "gate"

/// `one-gate test on builder` says that a gate ran and not how it ended. The gate's own look and `one-gate trailers` both
/// refuse it.
@Test(arguments: [
  "one-gate test", "one-gate test on builder", "one-gate test on Linux", "onegate test",
  "\(old) test",
  "onegate test on builder", "\(old) test on builder", "one-gate standard",
  "one-gate test --all", "one-gate test --all --note on Linux", "one-gate test --step fleet/unit",
  "one-gate test fleet/unit on Linux", "`one-gate test`", "`one-gate test on builder`",
  "one-gate test.",
  "`one-gate test`.", "`one-gate test.`", "one-gate test on builder.", "one-gate test -v",
  "onegate test --all on macOS", "`\(old) test`.", "one-gate\ttest",
  "`one-gate test` on builder", "`one-gate test` on `builder`.",
  // a ` with a combining mark after it is one Character, which is no "`"
  "one-gate `\u{301}test`",
  // a full stop with one after it is no full stop, and the word of a machine all the same
  "one-gate test on builder.\u{301}",
  // `passed` is a subcommand too
  "\(old) passed on Linux",
])
func oneGatesCommandWithNothingTheRunPrintedIsNoTrailer(gate: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: none\n\(attribution)"]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    for said in [refusal(folder), asked(["HEAD"], in: folder).refused] {
      let refused = try #require(said)
      #expect(
        refused.hasPrefix(
          "commit \(short) Title: Gate: says \(gate), which names the command and no line of what the run printed: "
        ), "\(refused)")
      #expect(!refused.contains("stands in place of an answer"), "\(refused)")
    }
  }
}

/// The refusal gives the line to write, made from the one it refuses where that command's run ends with the line quoted:
/// `test` alone, by `one-gate` or by `onegate`, which prints the same. Of another subcommand, a flag, a step or the
/// earliest program, whose last line is not known here, the example is said to be `one-gate test`'s (nil). Each line it
/// gives passes.
@Test(arguments: [
  ("one-gate test on builder", "one-gate test on builder"), ("`one-gate test`.", "one-gate test"),
  ("one-gate\ttest", "one-gate test"), ("`one-gate test` on builder", "one-gate test on builder"),
  ("onegate test on builder", "onegate test on builder"),
  ("\(old) test", nil), ("\(old) test on builder", nil), ("one-gate test --all on builder", nil),
  ("one-gate standard", nil), ("one-gate test fleet/unit on Linux", nil),
])
func theRefusalOfACommandAloneGivesLinesThatPass(gate: String, command: String?) throws {
  let answers =
    [
      "\(command ?? "one-gate test"): \"gate: passed, every test step ran\""
    ] + reasonsForNoGate
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: none"]) { folder in
    let line = try #require(refusal(folder)?.split(separator: "\n").first)
    let wanted =
      command == nil
      ? "write after the command the line its own run ended with, as is done here for another command, one-gate test "
        + "(Gate: \(answers[0]))"
      : "write after the command the line that tells how its run ended, as it was printed (where every step ran and "
        + "passed: Gate: \(answers[0]))"
    #expect(line.hasSuffix("printed: \(wanted); \(whereNoGateRan)"), "\(line)")
  }
  try withUnpushed(answers.map { "Title\n\nGate: \($0)\nUntested: none" }) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// Whatever says more than the command passes: an outcome, why there is none or where the gate runs is said in too many
/// ways for a list of words, and a bare word after the subcommand may be a part's name or prose.
@Test func whatSaysMoreThanOneGatesCommandIsATrailer() throws {
  let good = [
    "none (documents only)", "documents alone",
    "none of its own; the stack's run of one-gate test --all",
    "one-gate test passed", "\(old) test, passed",
    "one-gate test on Linux: passed", "one-gate test (plans alone)",
    "one-gate test on Linux, the plan's text alone changed",
    "one-gate test: \"gate: passed, every test step ran\"",
    "onegate test: \"gate: passed, every test step ran\"",
    "one-gate test --step fleet/unit: \"fleet: passed build unit\"",
    "one-gate test, macOS, on this tree: \"gate: passed, every test step ran\"",
    "one-gate test app",
    // a full stop with a combining mark after it is none at the end of a command, and "test.\u{301}" no subcommand
    "one-gate test.\u{301}",
    // a count is no step, and a dash alone no flag
    "one-gate test 733/733", "one-gate test - 730/730", "one-gate test --all 12/12",
    // nor is an address of a run
    "one-gate test https://github.com/owner/app/actions/runs/123",
    // a command of another program, one that runs OneGate's elsewhere too, or no subcommand of OneGate's
    "go mod tidy", "swift build", "elsewhere one-gate test", "\(old) green",
  ]
  // not `none`, which beside a run of one step would say more than ran
  try withUnpushed(good.map { "Title\n\nGate: \($0)\nUntested: the rest\n\(attribution)" }) {
    folder in
    #expect(refusal(folder) == nil)
    let all = good.indices.map { "HEAD~\($0)" }
    #expect(asked(all, in: folder).refused == nil)
  }
}

/// A `Gate:` written before the run whose end it is to tell: it names the run and says of nothing how it ended. Each
/// way of naming a run to come is one row.
@Test(arguments: [
  "onegate test on the merge that follows", "the whole gate, which is to follow",
  "swift test (run next)", "one-gate test, run after this push", "make test runs after the push",
  "see the next commit", "the whole gate will run", "the whole gate is still to run",
  "the full gate is left to the stack's run", "onegate test runs on this commit",
  "onegate test runs at this branch's last commit", "one-gate test on the next commit",
  "onegate test runs on the last commit of this series",
  "onegate test runs on the last commit of this branch, which holds this merge and the next",
  "one-gate test on the last commit of this series", "one-gate test on the next merge",
  "\(old) test on the stack's tip", "one-gate test on the stack\u{2019}s tip",
  "onegate test on this commit's tip", "`one-gate test` runs on the tip",
  // a command in backticks is no output quoted
  "`swift build`, then the gate on the tip",
  // the words of an end, said of no run that ended
  "one-gate test will run on the tip to verify the files meet the standard",
  "make test will run on the tip once the changes meet the requirement",
  "the gate on the tip, once both branches meet",
  "this commit changed no files; one-gate test runs on the tip",
  "this commit changed no file; one-gate test runs on the tip",
  "files changed during this run; one-gate test runs on the tip",
  "the message ends with Gate: and Untested:; the whole gate runs on the tip",
  "one-gate standard, to see that the files meet the standard; the gate on the tip",
  "one-gate standard runs on the tip: the files meet the standard",
  "one-gate format; this commit changed no file; the gate on the tip",
  "one-gate standard; one-gate format: the files meet the standard; the gate on the tip",
])
func aGateThatNamesOnlyARunToComeIsNoTrailer(gate: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: none"]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    for said in [refusal(folder), asked(["HEAD"], in: folder).refused] {
      let line = try #require(said?.split(separator: "\n").first)
      #expect(
        line
          == "commit \(short) Title: Gate: says \(gate), which names a run still to come and tells how nothing "
          + "ended: write Gate: none, and name that run under Untested: (Untested: one-gate test, which is still to "
          + "run)")
    }
  }
}

/// Beside a run to come, what tells how something ended has the line pass, and so does `none`. Each word of an end, a
/// number and a quoted output is one row.
@Test(arguments: [
  "swift test --filter X: 63 passed; then onegate test on the merge that follows",
  "swift build passes; onegate test runs on this commit", "the new test: pass; the gate on the tip",
  "tsc ok; onegate test runs on this commit", "swift build: exit; onegate test runs on this commit",
  "the plant exits as wanted; the gate on the tip", "it exited as wanted; the gate on the tip",
  "the plant fails as it should; the gate on the tip", "it failed before; the gate on the tip",
  "the old words fail now; the gate on the tip", "refuses each with its fix; the gate on the tip",
  "the plant is refused; the gate on the tip", "both refuse it; the gate on the tip",
  "format clean; the gate on the tip", "format prints nothing; the gate on the tip",
  "the tree meets the standard; the gate on the tip", "the standard is met; the gate on the tip",
  "tsc green; the gate on the tip", "the merged files built; the gate on the tip",
  "swift build --build-tests -> Build complete; onegate test runs on this commit",
  "swift build completed; the gate on the tip", "swift build succeeded; the gate on the tip",
  "swift:passed; the gate on the tip", "63 tests of X; the gate on the tip",
  "the run printed \"Compiling\"; the gate on the tip",
  "the run printed “Compiling”; the gate on the tip",
  "one-gate format changed no file; the whole gate is left to the run that lands the branch",
  "one-gate standard: the files meet the standard; the gate on the tip",
  "one-gate standard (the files meet the standard); the gate on the tip",
  "`.build/program/debug/one-gate standard`: the files meet the standard; the gate on the tip",
  "one-gate format changed no file; the gate on the tip",
  "none", "none (one-gate test runs on the last commit of this series)",
  "`none`: the whole gate follows",
])
func aRunToComeBesideAnEndIsATrailer(gate: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: the whole gate"]) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// Each way to call a subcommand whose run a `Gate:` may tell, by a repository where it passes.
private let runsAGateMayTell: [(words: [String], files: [String: String])] = [
  (["standard"], [:]), (["format"], [:]),
  (["format"], ["old.sh": "#!/bin/sh\necho  'laid out otherwise'\n"]),
  (["test"], [:]), (["test", "p"], [:]), (["test", RunByHand.step, "p/unit"], [:]),
  (["test", RunByHand.check, "p/look"], [:]), ([lookBeforeTest], [:]), (["trailers", "HEAD"], [:]),
]

/// What a subcommand prints last where it passed, `one-gate format` before the line of what it did not look at, is an end
/// in its own words, written after its command with no quotes and no number. The words are those of a run here.
@Test(arguments: runsAGateMayTell)
func whatASubcommandPrintsLastWhereItPassedTellsAnEnd(
  words: [String], files: [String: String]
) throws {
  let gate = """
    {
      "systems": ["linux", "macOS"],
      "parts": [
        {
          "part": "p",
          "checks": [
            {
              "check": "look",
              "run": ["true"],
              "fix": "none is known"
            }
          ],
          "steps": [
            {
              "step": "unit",
              "run": ["true"],
              "reads": ["a"],
              "fix": "none is known"
            }
          ]
        }
      ]
    }

    """
  var last = ""
  try inRepository([descriptionFile: gate, "a": "1\n"].merging(files) { $1 }) { folder in
    // a commit whose message has its trailers, for `trailers` to read
    try write(["b": "1\n"], in: folder)
    try commit("Title\n\nGate: swift test\nUntested: none", in: folder)
    let described = try description(
      reading: Data(gate.utf8), files: Repository(holding: folder).files())
    var said: [Line] = []
    let status: Int32
    if words.first == "trailers" {
      try refuseCommitsWithoutTheirTrailers(Array(words.dropFirst()), in: folder) {
        said.append($0)
      }
      status = 0
    } else if let byHand = try RunByHand(asked: words, of: described) {
      status = byHand.run(in: folder, lock: nil) { said.append($0) }
    } else {
      status = gateRun(
        words, on: described.systems, repository: folder, inAContainer: true,
        say: { said.append($0) }, privateRepositories: { [] }, parts: { described.gateParts() })
    }
    #expect(status == 0, "\(said)")
    guard case .passed(let text)? = said.last else {
      Issue.record("\(words) said no pass: \(said)")
      return
    }
    last = text.filter { !$0.isNumber && $0 != "\"" }
  }
  let message =
    "Title\n\nGate: one-gate \(words.joined(separator: " ")): \(last); the whole gate is left to the run that lands the branch\n"
    + "Untested: the whole gate, which runs on the branch's tip"
  try withUnpushed([message]) { folder in
    #expect(refusal(folder) == nil, "\(last)")
  }
}

/// A message states what was decided and why, as every text of the tree does: who said it and when is no reason. Read
/// wherever it stands in the message, and said by its line. A date is written apart here, as this file is held to the
/// rule too.
@Test(arguments: [
  ("Kept (user \(day): faster)\n\nGate: swift test\nUntested: none", 1, "user \(day)"),
  (
    "Title\n\nAs of the\nuser decision\n\(day).\n\nGate: swift test\nUntested: none", 4,
    "user decision \(day)"
  ),
  (
    "Title\n\nGate: swift test\nUntested: none, by the user's word of \(day)", 4,
    "user's word of \(day)"
  ),
  (
    "Title\n\nThe user\u{2019}s answer on \(day).\n\nGate: swift test\nUntested: none", 3,
    "user\u{2019}s answer on \(day)"
  ),
])
func aMessageThatGivesWhoDecidedAndWhenIsRefused(message: String, line: Int, says: String) throws {
  try withUnpushed([message]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    for said in [refusal(folder), asked(["HEAD"], in: folder).refused] {
      let refused = try #require(said)
      let first = try #require(refused.split(separator: "\n").first)
      #expect(first.hasPrefix("commit \(short) "), "\(refused)")
      #expect(first.hasSuffix(": line \(line) of its message says \(says)"), "\(refused)")
      #expect(
        refused.contains(
          "gives who decided and when as the authority: delete who and when, and keep the reason"),
        "\(refused)")
      // its trailers are sound, so nothing is said of their form
      #expect(!refused.contains("git interpret-trailers"), "\(refused)")
    }
  }
}

/// With no date it is a sentence about a program's users.
@Test func aUsersDecisionWithNoDateIsAMessage() throws {
  try withUnpushed([
    "Keep the user's decision\n\nThe user chose a folder on \(day); his word stands.\n\nGate: swift test\nUntested: none"
  ]) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// A trailer that is missing, stands in place of an answer or names only a run to come was written before its run: the
/// refusal says which comes first. A command named alone is not told so.
@Test(arguments: [
  ("Title", true), ("Title\n\nGate: TODO\nUntested: none", true),
  ("Title\n\nGate: swift test\nUntested: TBD", true),
  ("Title\n\nGate: the gate on the tip\nUntested: none", true),
  ("Title\n\nGate: none; the gate runs on the tip\nUntested: none", true),
  ("Title\n\nGate: one-gate test\nUntested: none", false),
])
func theRefusalOfATrailerWrittenBeforeItsRunSaysTheOrder(message: String, saysTheOrder: Bool) throws
{
  try withUnpushed([message]) { folder in
    let refused = try #require(refusal(folder))
    let order =
      "the run whose end a Gate: tells comes first, on the files the commit is then made of, as one-gate test reads them "
      + "as they lie and keeps its passes by the files"
    #expect(refused.contains(order) == saysTheOrder, "\(refused)")
    #expect(
      refused.contains("git merge --no-commit, the run, git commit") == saysTheOrder, "\(refused)")
  }
}

/// `Untested: none` says that all ran, which a run of a part is not, and neither is a whole run that is only announced.
@Test(arguments: [
  (
    "swift test --filter X: 22 tests of FleetTests and 16 of FleetAcceptance passed", "none",
    "--filter"
  ),
  ("swift test --skip-build --filter X: 3 passed", "`none`.", "--filter"),
  ("xcodebuild test -only-testing:AppTests: passed", "None", "-only-testing"),
  ("one-gate test --step fleet/unit: \"fleet: passed build unit\"", "none", "--step"),
  ("onegate test --step fleet/unit: passed", "none", "--step"),
  ("swift test --filter X: 3 passed; the whole gate runs on the tip", "none", "--filter"),
  ("swift test --filter X: 3 passed; one-gate test is left to the stack's run", "none", "--filter"),
  (
    "swift test --filter X: 3 passed; then onegate test on the merge that follows", "none",
    "--filter"
  ),
  ("onegate test runs on the tip, swift test --filter X: 22 passed", "none", "--filter"),
  ("swift test --filter X: 3 passed; make test-unit: passed", "none", "--filter"),
  ("swift test --filter X: 3 passed; one-gate test fleet/unit: passed", "none", "--filter"),
  ("swift test --filter X: 3 passed; swift test --skip Y: 9 passed", "none", "--filter"),
  ("swift test --filter X: 3 passed; xcodebuild build: succeeded", "none", "--filter"),
  // the end of another subcommand than a run of the tests
  (
    "swift test --filter X: 3 passed; one-gate test will run on the tip to check the files meet the standard",
    "none", "--filter"
  ),
  (
    "swift test --filter X: 3 passed; one-gate test on the tip (this commit changed no file)",
    "none",
    "--filter"
  ),
  (
    "swift test --filter X: 3 passed; one-gate test on the tip, one-gate standard: the files meet the standard",
    "none", "--filter"
  ),
  ("swift test --skip Y: 9 passed", "none", "--skip"),
  ("`swift test --skip-build --skip Y`: 9 passed", "none", "--skip"),
  ("OneGateTests-test-runner --skip X: passed", "none", "--skip"),
  ("xcodebuild test -skip-testing:AppTests: passed", "none", "-skip-testing"),
  (
    "swift test --filter X: 3 passed; xcodebuild test -skip-testing:AppTests: passed", "none",
    "--filter"
  ),
  ("swift test --skip Y: 9 passed; one-gate test --check p/look: passed", "none", "--skip"),
  ("swift test `--skip` Y: 9 passed", "none", "--skip"),
  ("swift test `--skip Y`: 9 passed", "none", "--skip"),
  ("swift test (--skip Y): 9 passed", "none", "--skip"),
  ("make test FLAGS=--skip: 9 passed", "none", "--skip"),
  ("OneGateTests --skip X: passed", "none", "--skip"),
  ("git rebase --skip and swift test --skip Y: 9 passed", "none", "--skip"),
  ("swift test --filter X: 3 passed; swift test (--skip Y): 9 passed", "none", "--filter"),
  ("swift test --filter X: 3 passed; make test --step unit: passed", "none", "--filter"),
  ("swift test --filter X: 3 passed; swift test `--skip` Y: 9 passed", "none", "--filter"),
  // an end told of the whole gate, which is not named by its command
  ("swift test --filter X: 3 passed; the whole gate: exit 0", "none", "--filter"),
  ("swift test --filter X: 3 passed; the full suite passed", "none", "--filter"),
])
func aRunOfAPartBesideUntestedNoneIsRefused(gate: String, untested: String, flag: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: \(untested)"]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    for said in [refusal(folder), asked(["HEAD"], in: folder).refused] {
      let line = try #require(said?.split(separator: "\n").first)
      #expect(
        line
          == "commit \(short) Title: Untested: says none, which is that all ran, though Gate: names a run of a part of "
          + "the tests (\(flag)) and no whole run by its command with how it ended: write Untested: the tests that \(flag) "
          + "left out, left to one-gate test, or name the whole run in Gate: by its command with the line it ended with "
          + "(Gate: …; one-gate test: \"<the line it ended with>\")")
    }
  }
}

/// `Gate: none` beside `Untested: none` says that nothing is to be tested, which a run named as still to come is not, also
/// where another run's end is told after it.
@Test(arguments: [
  "none (one-gate test runs on the last commit of this series)",
  "none (one-gate test runs on the last commit of this series); node --test x: 12 pass",
  "none by itself, a merge without a conflict; the whole gate runs on the branch's tip",
  "`none`: the whole gate follows", "none, as the whole gate is left to the stack's run",
  "none, the whole gate, which is to follow", "none; the gate on the stack\u{2019}s tip",
  "none of its own; one-gate test on the next commit", "none ran here; the gate on the tip",
  "none; make test will run once it is merged", "none; it runs on the branch's tip",
  // one run is over and another is to come
  "none of its own; the checks ran on the branch's tip; the whole gate is still to run",
  "none (one-gate test runs after this push)",
  "none; make test runs after the push",
  "none; one-gate test, on the next commit",
  "none; one-gate test, to follow",
  "none; the whole gate will run once the build passes",
  "none of its own; the checks passed, the whole gate is to follow",
  "none (one-gate test and all tests of the program run on the last commit of this series); a text alone",
  "none; the gate runs on the tip; one-gate test will check the files meet the standard",
  "<none> (one-gate test runs on the last commit of this series); node --test x: 12 pass",
  "none (documents only; notes on the gate on the branch's tip)",
  "none; the whole gate will run, once the build passes",
  "none; once the build passes the whole gate runs on the tip",
  "none, a plan alone: the gate runs on the tip",
  "none (the gate runs on the tip, a text alone)",
  "none; nothing ran here: the gate runs on the tip",
  "none; the whole gate on the tip has to pass",
  "none; one-gate test --all on the next commit",
  "none: it was not built, the gate runs on the tip",
  "none; the gate ran on the branch's tip, the whole suite is to follow",
  "none; no full gate ran; one-gate test runs on the tip",
  "none; the whole gate hasn't passed yet; one-gate test runs on the tip",
  "none; the whole gate hasn\u{2019}t passed yet; one-gate test runs on the tip",
])
func noGateWithARunToComeBesideUntestedNoneIsRefused(gate: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: none"]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    for said in [refusal(folder), asked(["HEAD"], in: folder).refused] {
      let line = try #require(said?.split(separator: "\n").first)
      #expect(
        line
          == "commit \(short) Title: Untested: says none, which is that nothing is left to run, though Gate: says "
          + "\(gate), which names a run still to come: write Untested: one-gate test, which is still to run"
      )
    }
  }
}

/// Lines that tell how something else than a whole run ended, and name the whole gate as still to come.
private let anEndAndTheWholeGateToCome = [
  "one-gate standard: the files meet the standard; one-gate test runs on the branch's tip",
  "one-gate standard (the files meet the standard); one-gate test runs on this commit next",
  "one-gate standard: the files meet the standard; one-gate test follows on the stack",
  "one-gate format: changed no file; the full gate runs on the tip of this branch",
  "swift build --build-tests: ok; one-gate standard: the files meet the standard; one-gate test runs on the branch's tip",
  "one-gate format and one-gate standard (the files meet the standard); no program reads this text; the full gate is left to the end of the branch",
  "`one-gate standard`: `gate: the files meet the standard`; the full gate is left to the run that lands the branch",
  "node --test docs/x.test.ts: 12 pass, 0 fail; the whole gate, to follow",
  "swift build: ok; once the whole gate passes, the branch lands; one-gate test runs on the tip",
  "node --test x: exit 0; one-gate test on the last commit of this series",
  "node --test x: exit 0; one-gate test on the branch's tip",
  "node --test x: exit 0; one-gate test on this branch's tip",
  "node --test x: exit 0; one-gate test on this branch tip",
  "node --test x: exit 0; one-gate test runs on this commit next",
  "node --test x: exit 0; one-gate test is run on this commit, whose result is in the report",
  "node --test x: exit 0; one-gate test has to run on this commit",
  "node --test x: exit 0; it will be run on this branch",
  "node --test x: exit 0; the whole gate runs on this commit",
  "node --test x: exit 0; one-gate test runs on this branch's last commit",
  "node --test x: exit 0; one-gate test, run next on the tip",
]

/// Whatever a `Gate:` tells the end of, `Untested: none` beside it says that nothing is left to run, which the whole gate
/// is that it names as still to come.
@Test(arguments: anEndAndTheWholeGateToCome)
func anEndWithARunToComeBesideUntestedNoneIsRefused(gate: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: none"]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    for said in [refusal(folder), asked(["HEAD"], in: folder).refused] {
      let line = try #require(said?.split(separator: "\n").first)
      #expect(
        line
          == "commit \(short) Title: Untested: says none, which is that nothing is left to run, though Gate: says "
          + "\(gate), which names a run still to come: write Untested: one-gate test, which is still to run"
      )
    }
  }
}

/// The same lines stand where `Untested:` names the run that is still to come.
@Test(arguments: anEndAndTheWholeGateToCome)
func anEndWithARunToComeStandsBesideAnUntestedThatNamesIt(gate: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: the whole gate"]) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// `none` with no more behind it than that a text alone changed says what `none` says.
@Test(arguments: [
  "none, a text alone", "none, as comments and documents alone changed", "none (documents only)",
  "none: a comment alone", "None (a document and comments only).",
])
func noneAsATextAloneChangedIsReadAsNoneBesideARunToCome(untested: String) throws {
  let gate =
    "one-gate standard: the files meet the standard; the full gate is left to the run that lands the branch"
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: \(untested)"]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let line = try #require(refusal(folder)?.split(separator: "\n").first)
    #expect(
      line
        == "commit \(short) Title: Untested: says none, which is that nothing is left to run, though Gate: says "
        + "\(gate), which names a run still to come: write Untested: one-gate test, which is still to run"
    )
  }
  // where no run is to come it stands, and a run of a part of the tests is asked of the bare `none` alone
  let good = [
    "one-gate standard: the files meet the standard", "none (documents only)",
    "swift test --filter X: 3 passed",
  ]
  try withUnpushed(good.map { "Title\n\nGate: \($0)\nUntested: \(untested)" }) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// `none` with anything else behind it may name what is still to run, and stands.
@Test(arguments: [
  "none of its own; the macOS half, left to macOS", "none on Linux; macOS before the tag",
  "none; the whole gate on the branch's tip", "none (one-gate test runs on the tip)",
  "none beyond the gate to come", "none (the drawing is built in a commit of its own)",
  "none, a text alone; the whole gate on the tip",
])
func noneWithMoreBehindItStandsBesideARunToCome(untested: String) throws {
  let gate =
    "one-gate standard: the files meet the standard; the full gate is left to the run that lands the branch"
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: \(untested)"]) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// Beside `Untested: none` a line stands that names no run to come (one that is over, what a gate does by habit), and one
/// that names it beside a whole run that ended, in another `Gate:` of the message too.
@Test(arguments: [
  "one-gate standard: the files meet the standard", "one-gate format changed no file",
  "one-gate test: exit 0; the same gate runs on the tip once more",
  "make test passed, and runs on the tip again as it lands",
  "one-gate standard: the files meet the standard; one-gate test runs on every commit of code",
  "one-gate standard: the files meet the standard; the gate runs on main by night",
  "one-gate standard: the files meet the standard; the whole gate on the branch's tip passed",
  "swift test: 1280 passed; the gate runs on the tip",
  "the whole gate: exit 0; the same gate runs on the tip once more",
  "the line is the patch of 1a2b3c4, which passed the whole gate there; the whole gate runs on the stack",
  "the line is the patch of the one before, which passed the whole gate there; the whole gate runs on the stack",
  "the whole gate (one-gate test --all): passed; the same gate runs on the tip once more",
  "the whole \(old) passed with no failure; the same gate runs on the tip once more",
  "one-gate standard: the files meet the standard; the full suite passed; the gate runs on the tip",
  "one-gate standard: the files meet the standard; the gate runs on the tip\nGate: one-gate test: exit 0",
  "none of its own; the gate runs on the tip\nGate: make test: passed",
  // where a run was made, with no verb of one to come
  "one-gate test, run on this commit before its push; node --test x: exit 0",
  "one-gate test on this commit",
  "one-gate test on this commit; \"gate: passed, every test step ran\"",
  "one-gate standard: the files meet the standard; the tests on this commit are unchanged",
  // what a run printed, quoted behind a comma
  "one-gate test on this branch, \"gate: passed, skipped p/unit, each for the reason on its line\"",
  "one-gate test on the branch's tip, \"gate: passed, skipped p/unit, each for the reason on its line\"",
  "one-gate test on the branch's tip, \u{201C}gate: passed, skipped p/unit, each for its reason\u{201D}",
])
func anEndWithNoRunLeftToComeStandsBesideUntestedNone(gate: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: none"]) { folder in
    #expect(refusal(folder) == nil, "\(gate)")
  }
}

/// A run to come beside `Untested: none` is one fault, told by one line, whichever rule refuses the message for it.
@Test(arguments: [
  ("one-gate test runs on the branch's tip", "tells how nothing ended"),
  ("TODO: one-gate test runs on the branch's tip", "stands in place of an answer"),
  (
    "swift test --filter X: 3 passed; the whole gate runs on the tip",
    "a run of a part of the tests"
  ),
  (
    "none (one-gate test runs on the tip); swift test --filter X: 3 passed",
    "a run of a part of the tests"
  ),
  ("swift build: ok; the whole gate runs on the tip", "which is that nothing is left to run"),
  (
    "swift build: ok; the whole gate has not passed yet; it runs on the tip",
    "which is that nothing is left to run"
  ),
])
func aRunToComeBesideUntestedNoneIsToldOnce(gate: String, by words: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: none"]) { folder in
    let refused = try #require(refusal(folder))
    let told = refused.split(separator: "\n").filter { $0.hasPrefix("commit ") }
    #expect(told.count == 1, "\(refused)")
    #expect(told.first?.contains(words) == true, "\(refused)")
  }
}

/// Each `Gate:` line is told for its own fault: one refused already is not read again for a run of a part of the tests or
/// a run to come, and hides neither in another line.
@Test(arguments: [
  (["swift test --filter X runs on the branch's tip"], ["tells how nothing ended"]),
  (
    ["one-gate test --step p/unit runs on the tip", "none; the whole gate runs on the tip"],
    ["tells how nothing ended", "Gate: says none; the whole gate runs on the tip, which names"]
  ),
  (
    ["TODO: one-gate test: passed", "swift test --filter X: 3 passed"],
    ["stands in place of an answer", "a run of a part of the tests (--filter)"]
  ),
])
func eachGateLineIsToldForItsOwnFault(gates: [String], by words: [String]) throws {
  let lines = gates.map { "Gate: \($0)\n" }.joined()
  try withUnpushed(["Title\n\n\(lines)Untested: none"]) { folder in
    let refused = try #require(refusal(folder))
    let told = refused.split(separator: "\n").filter { $0.hasPrefix("commit ") }
    #expect(told.count == words.count, "\(refused)")
    for (line, said) in zip(told, words) { #expect(line.contains(said), "\(refused)") }
  }
}

/// `Gate: none` beside `Untested: none` stands where it names no run to come: one that is over, wherever it ran, a change
/// or a choice that is to come, a negation, a thing that is no run, or what a gate does by habit. So it does where a whole
/// run is told to have ended.
@Test(arguments: [
  "none", "<none>", "none (documents only)",
  "none of its own; the checks and tests ran on the branch's tip",
  "none of its own, a plan alone; make test passed with it in the tree",
  "none of its own; the whole gate has passed on the branch's tip",
  "none of its own; the whole gate runs on the branch's tip; make test passed with it in the tree",
  "none of its own; the gate on the branch's tip, which holds it, passed",
  "none of its own; the tests were run on the next commit",
  "none (documents only; the code follows)", "none (a plan alone; its code is in the next commit)",
  "none (a revert of the last commit)", "none (a text alone; its wording is left to the user)",
  "none (documents only: make test runs on the Mac alone)",
  "none, a plan alone (onegate test runs no step for plans/)",
  "none ran on it; the gate on the tip: one-gate test: \"gate: passed, every test step ran\"",
  "none (documents only: the check of the links runs on each commit)",
  "none (documents only: the check of the links runs on every commit)",
  "none (documents only: the check of the links runs on each merge)",
  "none (documents only: the check of the links runs on any branch)",
  "none (documents only; one-gate test runs on every code commit)",
  "none (documents only; make test runs on a merge to main alone)",
  "none (documents only; one-gate test runs on the branch by night)",
  "none (documents only; the gate runs on main's tip by night)",
  "none (documents only; no gate runs on a commit of documents)",
  "none (documents only; no step runs on this commit)",
  "none (a plan alone; nothing runs on a plan commit)",
  "none (a text alone; the check's wording is left to the user)",
  "none (a plan alone; the test code follows)",
  "none (documents only; a new check is still to come)",
  "none of its own; one-gate test on the branch's tip: exit 0",
  "none of its own; one-gate test on the branch's tip: ok",
  "none of its own; one-gate test on the tip: \"gate: ok\"",
  "none of its own; swift test on the tip: 1280 tests",
  "none of its own; the whole gate completed on the branch's tip",
  "none of its own; the checks met the standard on the branch's tip",
  "none of its own; the checks were clean on the branch's tip",
  "none of its own; the tests built on the branch's tip",
  "none of its own; the whole gate, left to the stack's run, passed",
  "none of its own; the whole gate, which is left to the stack's run, passed",
  "none of its own; the whole gate runs on the branch's tip, and passed",
  "none of its own; the whole gate on the branch's tip, every test step ran",
  "none of its own; the whole gate on the branch's tip, exit 0",
  "none of its own; once it was merged the gate on the tip passed",
  "none (documents only; none of the steps runs on this commit)",
  "none (documents only; one-gate test runs on the tip of every branch)",
  "none (documents only; each night the gate runs on the tip)",
  "none (documents only; the gate runs on the tip of the stack alone)",
  "none (a text alone; it builds on the last commit)",
  "none (documents only; a check runs on the commit message)",
  "none of its own; make test passed with it in the tree, the whole gate runs on the branch's tip",
  "none of its own; the suite has run on the stack's tip",
  "none of its own; the whole gate is recorded on the branch's tip",
  "none of its own; the whole gate is clear on the branch's tip",
  "none of its own; the gate on the branch's tip, a pass",
  "none of its own; one-gate test done on the tip",
  "none of its own; one-gate test on the tip (exit 0: 12 tests)",
  "none of its own; the gate's record on the tip holds this tree",
])
func noGateThatNamesNoRunToComeStandsBesideUntestedNone(gate: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: none"]) { folder in
    #expect(refusal(folder) == nil, "\(gate)")
  }
}

/// A whole run that ended, or one that the syntax does not tell from it, lets `none` stand, and so does an `Untested:`
/// that names what was left out.
@Test(arguments: [
  ("swift test --filter X: 3 passed; one-gate test: \"gate: passed, every test step ran\"", "none"),
  ("swift test --filter X: 3 passed; one-gate test --all: exit 0", "none"),
  ("swift test --filter X: 3 passed, `onegate test`: passed", "none"),
  ("swift test --filter X: 3 passed, then make test passes", "none"),
  ("one-gate test --step fleet/unit: passed; .build/program/debug/one-gate test: exit 0", "none"),
  ("swift test --filter X: 3 passed; swift test --skip-build: 1280 tests passed", "none"),
  ("swift test --filter X: 3 passed; swift test of OneGateTests: 1655 tests passed", "none"),
  ("xcodebuild test -only-testing:A: passed; xcodebuild test: succeeded", "none"),
  ("swift test: 1280 passed", "none"),
  ("swift test --filter X: 3 passed", "the tests that --filter left out, left to one-gate test"),
  ("swift test --filter X: 3 passed", "none of the other tests"),
  ("git clone --filter-blob: passed", "none"),
  ("swift test --skip-build: 1280 passed", "none"),
  ("swift test --skip Y: 9 passed; swift test: 1280 passed", "none"),
  ("xcodebuild test -skip-testing:A: passed; xcodebuild test: succeeded", "none"),
  ("swift test --skip Y: 9 passed", "the tests that --skip left out, left to one-gate test"),
  // a check is no run of tests, and what of git's --skip leaves out is a commit
  ("one-gate test --check p/look: passed", "none"),
  ("swift build: passed; git rebase --skip: ok", "none"),
  ("latest build passed, git rebase --skip: ok", "none"),
  ("swift test: 1280 passed, git rebase --skip: ok", "none"),
  ("cargo test: 12 passed. git rebase --skip: ok", "none"),
  ("one-gate test: \"gate: passed, every test step ran\", git rebase --skip: ok", "none"),
  ("swift test --filter X: 3 passed; swift test: 1280 passed, git am --skip: ok", "none"),
  ("the tests ran, `git -C clone cherry-pick --skip`: ok", "none"),
  ("the tests ran, git revert `--skip`: ok", "none"),
  ("the tests ran; the tool --skip: ok", "none"),
])
func aWholeRunOrWhatIsLeftOutBesideARunOfAPartIsATrailer(gate: String, untested: String) throws {
  try withUnpushed(["Title\n\nGate: \(gate)\nUntested: \(untested)"]) { folder in
    #expect(refusal(folder) == nil, "\(gate)")
  }
}

/// It is printed as `say` prints it. A push hook runs this after the look for keys refused the commit, so a key may stand in what it quotes: a subject, or a
/// trailer.
@Test func aKeyInAMessageRefusedForItsTrailersIsToldByItsKind() throws {
  try withUnpushed([
    "Take \(madeUpToken)", "Title\n\nGate: one-gate test --only \(madeUpToken)\nUntested: none",
    "Of \(madeUpToken)\n\nGate: <\(madeUpToken)>\nUntested: none",
  ]) { folder in
    let said = Line.failed(try #require(refusal(folder))).asPrinted
    let first = try gitAnswer(["rev-parse", "--short", "HEAD~2"], in: folder)
    #expect(
      said.hasPrefix(
        "commit \(first) Take <a GitHub token>: git reads no Gate: and Untested: trailer in its message\n"
      ),
      "\(said)")
    #expect(!showsAnyOfTheToken(said))
  }
}

/// git shows an object under the id of another where refs/replace holds one for it, in this clone alone: a push sends the
/// object itself, so it is what is looked at for trailers, keys and private names, and not what stands in its place.
@Test func aCommitThatAnotherReplacesHereIsReadAsAPushSendsIt() throws {
  let trailers = "Title\n\nGate: swift test\nUntested: none\n\(attribution)"
  // put together as the tests run, as GitHub refuses the push of a key
  let key = "ghp_" + String(repeating: "q7Zk3X", count: 6)
  try withUnpushed([trailers]) { folder in
    try write(["notes.md": "of nothing\nas kite does\nby \(key)\n"], in: folder)
    try commit("Of kite", in: folder)
    let sent = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["reset", "--quiet", "--hard", "origin/main"], in: folder)
    try write(["notes.md": "of nothing\n"], in: folder)
    try commit(trailers, in: folder)
    let inItsPlace = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["reset", "--quiet", "--hard", sent], in: folder)
    try git(["replace", sent, inItsPlace], in: folder)
    #expect(
      try gitAnswer(["log", "-1", "--format=%s", "HEAD"], in: folder) == "Title",
      "git by itself shows the commit in its place")

    let refused = ": git reads no Gate: and Untested: trailer"
    #expect(asked([sent], in: folder).refused?.contains(refused) == true)
    #expect(refusal(folder)?.contains(refused) == true)
    let read = try #require(
      try keysAndPrivateNamesUnpublished(repository: folder, names: ["kite"]))
    let short = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    #expect(read.found == ["commit \(short)'s message: kite", "commit \(short), notes.md:2: kite"])
    #expect(read.keys == ["commit \(short), notes.md:3: a GitHub token"])
  }
}
