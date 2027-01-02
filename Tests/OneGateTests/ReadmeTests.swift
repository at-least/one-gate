import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

// The README says a value once by naming the code that holds it, as `name` in Sources/…/File.swift; what it must show
// (a tag, a block to paste) these tests hold to the code.

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(
  path: "../..")

private func readme() throws -> String {
  try String(contentsOf: root.appending(path: "README.md"), encoding: .utf8)
}

/// Each "`name` in <path>" the README writes, with the line it starts on: across a line's end too, and each of the
/// names a list gives one place ("`a` or `b` in <path>").
func pointers(in text: String) -> [(name: String, path: String, line: Int)] {
  let name = #"`[A-Za-z_][A-Za-z0-9_]*(?:\([^`]*\))?`"#
  let place = try? Regex(
    #"((?:"# + name + #"(?:,\s+|\s+or\s+|\s+and\s+))*"# + name
      + #")\s+in\s+((?:Sources|Tests)/[A-Za-z0-9_/.-]*[A-Za-z0-9_])"#)
  guard let place else { return [] }
  return text.matches(of: place).flatMap { found in
    let line = text[..<found.range.lowerBound].count { $0 == "\n" } + 1
    let names = String(found.output[1].substring ?? "").matches(of: /`([A-Za-z_][A-Za-z0-9_]*)/)
    let path = String(found.output[2].substring ?? "")
    return names.map { (String($0.output.1), path, line) }
  }
}

/// The pointers whose file is not there or declares no such name, each as what the README is to be mended by.
func pointersAstray(in text: String, root: URL) -> [String] {
  pointers(in: text).compactMap { name, path, line in
    guard let file = try? String(contentsOf: root.appending(path: path), encoding: .utf8) else {
      return "README.md:\(line) names \(path), which is no file: name the file that holds `\(name)`"
    }
    let declaration = try? Regex(
      #"\b(let|var|func|enum|struct|class|actor|protocol|case)\s+"# + name + #"\b"#)
    let declared =
      path.hasSuffix(".swift")
      ? declaration.map { file.contains($0) } ?? false : file.contains(name)
    return declared
      ? nil
      : "README.md:\(line) names `\(name)` in \(path), which declares none: name where it is declared"
  }
}

@Test func everyPlaceTheREADMENamesHoldsTheName() throws {
  let text = try readme()
  #expect(pointers(in: text).count >= 20)
  #expect(pointersAstray(in: text, root: root) == [])
}

/// The run that a unit stops says how its gate ended once that is over, by the longest that may take.
@Test func theTimeAUnitGivesAnUnattendedRunIsTheLongestThatTheEndOfItsGateTakes() throws {
  let longest = try Running.mostTimeToEnd(endingWithin: graceOfAGate)
  #expect(
    try readme().contains("the unit waits longer than \(longest.inSeconds)\nbefore it kills it"))
}

/// A name moved or renamed leaves the README's pointer naming nothing, which is told with its line.
@Test func aPointerToANameNoLongerThereIsTold() {
  let text =
    "a line\nas many as `slowestKept` in Sources/OneGateSteps/RunTimer.swift, and `gone` in Sources/OneGateSteps/RunTimer.swift\n"
    + "`x` in Sources/OneGate/Nowhere.swift, `slowestKept` or `away` in\n  Sources/OneGateSteps/RunTimer.swift\n"
  #expect(
    pointersAstray(in: text, root: root) == [
      "README.md:2 names `gone` in Sources/OneGateSteps/RunTimer.swift, which declares none: name where it is declared",
      "README.md:3 names Sources/OneGate/Nowhere.swift, which is no file: name the file that holds `x`",
      "README.md:3 names `away` in Sources/OneGateSteps/RunTimer.swift, which declares none: name where it is declared",
    ])
}

/// Each version of OneGate the README shows (a tag to fetch, a folder) is this one. Four numbers are an address.
@Test func everyVersionOfOneGateTheREADMEShowsIsThisOne() throws {
  let versions = try readme().matches(of: /(?:^|[^0-9.])(0\.[0-9]+\.[0-9]+)(?!\.[0-9])/).map {
    String($0.output.1)
  }
  #expect(versions.count >= 4)
  #expect(versions.filter { $0 != oneGateVersion } == [])
}

/// A path OneGate's programs share is written in one line of its sources, the constant the others take it from.
@Test func eachSharedPathIsWrittenOnceInTheSources() throws {
  let sources = try FileManager.default.subpathsOfDirectory(
    atPath: root.appending(path: "Sources").path
  )
  .filter { $0.hasSuffix(".swift") }
  let lines = try sources.flatMap { file in
    try String(contentsOf: root.appending(path: "Sources/\(file)"), encoding: .utf8)
      .split(separator: "\n").map { "\(file): \($0)" }
  }
  for path in [
    ".github/workflows/gate.yml", mainOfALook, ".local/share/swiftly/bin", toolsFolderInHome,
    jarsFolderInHome, failuresFolderInHome,
    packagesFolderInHome,
  ] {
    let writing = lines.filter { $0.contains(path) && !$0.contains("///") }
    #expect(writing.count == 1, "\(path):\n\(writing.joined(separator: "\n"))")
  }
}

/// The Package.swift the README shows has every target built as the standard asks.
@Test func theREADMEsPackageMeetsTheStandard() throws {
  let manifest = try #require(
    try blocks(of: "swift", in: try readme()).first { $0.contains("import PackageDescription") })
  let off = try inRepository([
    "Package.swift": manifest, "Sources/Server/a.swift": "let a = 1\n",
    "Tests/ServerTests/a.swift": "let b = 1\n",
  ]) { folder in
    try swiftTargetsOffTheStandard(package: folder)
  }
  #expect(off == [])
}

/// Each block of `language` the README shows, its lines from the block's own margin.
private func blocks(of language: String, in text: String) throws -> [String] {
  let fence = try Regex("(?m)^( *)```\(language)\n((?:.*\n)*?) *```")
  return text.matches(of: fence).map { found in
    let margin = found.output[1].substring?.count ?? 0
    return (found.output[2].substring ?? "").split(
      separator: "\n", omittingEmptySubsequences: false
    ).map { String($0.dropFirst(margin)) }.joined(separator: "\n")
  }
}

/// What an agent copies from the README, or from a refusal, passes the standard as it is.
@Test func theSwiftTheREADMEAndTheSettingsRefusalShowMeetTheStandard() throws {
  let shown = try blocks(of: "swift", in: try readme())
  #expect(!shown.isEmpty)
  let files = shown.enumerated().reduce(into: [
    "Settings.swift": standardSwiftSettingsWritten + "\n"
  ]) { $0["Shown\($1.offset).swift"] = $1.element }
  try inRepository(files) { folder in try refuseWhatIsNotTheStandard(repository: folder) }
}

/// The description the README begins with is read, and laid out as the standard has it.
@Test func theREADMEsDescriptionIsRead() throws {
  let shown = try #require(try blocks(of: "json", in: try readme()).first)
  #expect(
    try description(reading: Data(shown.utf8), files: ["server/Package.swift"]).parts.map(\.name)
      == [
        "server"
      ])
  #expect(laidOut(try jsonWithLines(Data(shown.utf8))) == shown)
}

/// The README's table of the keys is the one the reader takes them by.
@Test func theREADMEHoldsEachKeyOfTheDescription() throws {
  let rows = DescriptionKey.allCases.map { key in
    let places = DescribedPlace.allCases.filter(key.places.contains).map(\.rawValue)
    return "| \(places.joined(separator: ", ")) | `\(key.example)` |"
  }
  let table = (["| in | written as |", "| --- | --- |"] + rows).joined(separator: "\n")
  #expect(
    try readme().contains("\n\n\(table)\n\n"),
    "README.md's table of one-gate.json's keys is to be:\n\(table)")
}

/// The README gives the numbers and paths of one-gate review as the code has them.
@Test func theREADMEGivesWhatOneGateReviewGoesBy() throws {
  let text = try readme().replacingOccurrences(of: "\n  ", with: " ")
  for said in [
    "`one-gate review findings` lists every open finding",
    "`one-gate review findings --newest <n>`",
    "`~/\(reviewFileInHome)`", "`~/\(findingsCloneInHome)`",
  ] {
    #expect(text.contains(said), "README.md is to say: \(said)")
  }
}

/// The README gives each folder of a home's cache as the code has it, and what stands after it by a name in brackets.
@Test func theREADMEGivesEachFolderOfTheCacheAsTheCodeHasIt() throws {
  let folders = [
    findingsCloneInHome, reviewsFolderInHome, locksFolderInHome, simulatorsFolderInHome,
    toolsFolderInHome, jarsFolderInHome, failuresFolderInHome, packagesFolderInHome,
    librariesFolderInHome,
  ]
  // the install's own commands alone go by this one
  let ofTheInstall = ".cache/one-gate/source-\(oneGateVersion)"
  let given = Set(
    try readme().matches(of: /~\/(\.cache\/one-?gate\/[A-Za-z0-9._-]+)/).map {
      String($0.output.1)
    })
  #expect(given.sorted() == (folders + [ofTheInstall]).sorted())
}

/// The README gives the versions a machine needs, for who installs them, as the refusals do.
@Test func theREADMEGivesTheVersionsAMachineNeedsAsTheCodeHasThem() throws {
  let text = try readme()
  #expect(text.contains("it needs Linux, systemd \(systemdOfASandbox) or later"))
  #expect(text.contains("It needs node \(nodeOfTheTests), and"))
  let workflow = try String(
    contentsOf: root.appending(path: ".github/workflows/gate-on-github.yml"), encoding: .utf8)
  let machines = Set(workflow.matches(of: /runs-on: (\S+)/).map { String($0.output.1) })
  #expect(machines.count == 1)
  for machine in machines { #expect(text.contains("on GitHub's\n  `\(machine)`")) }
}

/// What is to be told of the install to a shell of each kind, and to what is no shell: a file that one of them does not read
/// leaves `one-gate` not found.
@Test func theREADMENamesWhereEachThatStartsOneGateFindsIt() throws {
  let text = try readme().replacing(/\s+/, with: " ")
  for said in [
    "- bash: `~/.bashrc` and `~/.profile`,", "- zsh: `~/.zshenv`,",
    "`\"$HOME/.local/bin/one-gate\" test`", "`ExecStart=%h/.local/bin/one-gate …`",
    "`Environment=PATH=%h/.local/bin:",
  ] {
    #expect(text.contains(said), "README.md is to say: \(said)")
  }
}

#if os(Linux)
  /// Each kind of bash is started with a home folder that has the one file of it: the line stands in no other. bash is in
  /// a session of its own, as an interactive one takes the terminal of the session it is in.
  @Test(arguments: [(file: ".bashrc", kind: "-ic"), (".profile", "-lc")])
  func aNewBashFindsOneGateByTheFileTheREADMENamesForIt(file: String, kind: String) throws {
    let text = try readme()
    let bash = try #require(text.split(separator: "\n").first { $0.hasPrefix("- bash: ") })
    #expect(bash.contains("`~/\(file)`"))
    let line = try #require(
      try blocks(of: "sh", in: text).first { $0.hasPrefix("export PATH=") }, "no line to write")
    try inFolder { home in
      try write([file: line, ".local/bin/one-gate": "#!/bin/sh\n"], in: home)
      try makeExecutable("\(home)/.local/bin/one-gate")
      let found = try answer([
        "env", "-i", "HOME=\(home)", "PATH=/usr/bin:/bin", "setsid", "--wait", "bash", kind,
        "command -v one-gate",
      ])
      #expect(found == "\(home)/.local/bin/one-gate")
    }
  }
#endif

/// The table of the exit statuses is held row by row, by its first column. Each other sentence that gives one is held here
/// with what it says of it, as a status that is another end's would send its reader astray; a new one is to be added.
@Test func eachSentenceOfTheREADMEGivesTheExitStatusOfWhatItTells() throws {
  let atTheSecond = passedAtTheSecondRunAlone
  var text = try readme().replacing(/\s+/, with: " ")
  for sentence in [
    "and `one-gate due` ends with \(notEachLookedAt) for it.",
    "the others are looked at, and `one-gate due` ends with \(notEachLookedAt).",
    "so there a step that changes files ends with \(atTheSecond) (above)",
    "A run that decides nothing of the commit is neither, and ends with \(atTheSecond) or \(notSurelyTheCommits) (below).",
    "With \(atTheSecond) the first try failed as a commit's failure does, and the second passed.",
    "It is \(atTheSecond) too where the second try ran nothing",
    "With \(notSurelyTheCommits) nothing is wrong with the commit for all that is known",
    "with \(notJudged) where it could not judge them all, and with \(doneWithNoNote) where it found nothing and origin "
      + "did not take its note.",
    "and so with `--unattended`: it ends with \(couldNotRun), notes nothing",
    "A Linux machine with no `strace` ends it with \(notJudged) and nothing noted",
    "One that is another's ends with \(EndOfOneReview.noReviewerStarted.status) before any reviewer is started, and the lines before say which system it needs, why,",
    "is refused on every machine: that ends with \(EndOfOneReview.refused.status), and nothing is noted",
    "A system for which no reviewer can have one has it end with \(EndOfABranchsReview.noReviewerStarted.status), once the other's is made",
  ] {
    #expect(text.contains(sentence), "README.md is to say: \(sentence)")
    text = text.replacing(sentence, with: "")
  }
  let others = text.replacing(/\| (?:6[0-9]|7[0-9]) \|/, with: "").matches(
    of: /[^.]*\b(?:6[0-9]|7[0-9])\b/
  ).map { String($0.output) }
  #expect(others == [], "hold each here by the constant it is of")
}

/// The README says once, in one table, whose a failure is at each place a gate stops at: a place that is added is refused
/// here until it has its row, and so is one whose failure becomes another's.
@Test func theREADMESaysOfEachPlaceAGateStopsAtWhoseTheFailureIs() throws {
  let places: [(said: String, stopped: WhereAGateStopped)] =
    LookBeforeTheParts.allCases.map { ($0.rawValue, .look($0)) }
    + [
      ("a check or a step", .parts(["failed at p/a"])),
      (
        "steps that failed for the crash of another repository's test program alone",
        .parts(["failed at p/a"], isOfAnothersCrash: true)
      ),
    ]
    + StopAfterTheParts.allCases.map {
      ("after the last part, as \($0.rawValue)", .afterItsLastPart($0))
    }
    + [
      (
        "nowhere it names: free memory waited for in vain, a pass it could not record, another error of the gate's own",
        .nowhereItNames
      )
    ]
  let rows = places.map { said, stopped in
    let run = GateRun(end: .exited(1), log: "", stopped: stopped)
    let failure = Failure(key: "", told: "", isSaidByItsOutput: false, run: run)
    let whose = isOfTheCommit([failure]) ? "the commit's" : "not surely the commit's"
    return "| \(said) | \(whose) |"
  }
  let table = (["| where a try stopped | whose failure it is |", "| --- | --- |"] + rows)
    .joined(separator: "\n")
  #expect(
    try readme().contains("\n\n\(table)\n\n"),
    "README.md's table of whose a failure is is to be:\n\(table)"
  )
}

/// The README speaks of each subcommand the program has and of what stands in one's place, and of no other.
@Test func theREADMENamesEachSubcommand() throws {
  let named = Set(try readme().matches(of: /`one-gate ([a-z-]+)/).map { String($0.output.1) })
  #expect(named == Set(subcommands.map(\.name) + helpWords + [versionFlag]))
}

/// What a machine is to have before a gate is sent to it is what the run looks at before it begins, each and no other.
@Test func theREADMEListsEachNeedOfAnUnattendedRun() throws {
  let list = NeedOfAnUnattendedRun.allCases.map { "- \($0.rawValue)" }.joined(separator: "\n")
  #expect(
    try readme().contains("no failure of the commit:\n\n\(list)\n\n"),
    "README.md's list of what an unattended run needs is to be:\n\(list)")
}

/// Another program reads what `one-gate due` prints and how it and an unattended run end, by the README's tables.
@Test func theREADMESaysEachKeyOfWhatIsDueAndEachExitStatus() throws {
  func rows(under heading: String) throws -> [String] {
    let table = try #require(
      try readme().components(separatedBy: "\n\(heading)\n").dropFirst().first)
    return table.split(separator: "\n", omittingEmptySubsequences: false).dropFirst()
      .prefix { $0.hasPrefix("| ") }.compactMap {
        $0.split(separator: "|").first?.trimmingCharacters(in: CharacterSet(charactersIn: " `"))
      }
  }
  let every = Due(
    repository: "r", origin: "o", commit: "c", system: "s", run: "r", failedOnGitHub: "f",
    noEndOnGitHub: "n", failedOnOwnMachine: "f", undecidedOnOwnMachine: "u", lastPassed: "p",
    lastPassedAt: "t")
  let printed = try JSONSerialization.jsonObject(with: Data(try every.line().utf8))
  #expect(
    try rows(under: "| key | what it holds |").sorted()
      == #require(printed as? [String: String]).keys.sorted())
  #expect(
    try rows(under: "| exit status | how it ended | noted on the commit |")
      == [
        0, doneWithNoNote, 1, passedAtTheSecondRunAlone, notSurelyTheCommits, couldNotRun,
      ].map(String.init) + ["128 and a signal's number"])
  #expect(try readme().contains(", or `\(Due.noPass)` where no commit of main has one"))
  for command in [Due.wholeGate, Due.reads] {
    #expect(try readme().contains("`\(command)`"), "\(command)")
  }
  for ref in [failuresRef, undecidedFolder, readsRef] {
    #expect(try readme().contains("`\(ref)"), "\(ref)")
  }
}

/// Another program reads how one review that it sent to a machine ended, by the README's table, and names it by its usages.
@Test func theREADMESaysHowOneReviewIsNamedAndEachWayItEnds() throws {
  let rows =
    EndOfOneReview.allCases.map { "| \($0.status) | \($0.said) |" }
    + [
      "| 128 and a signal's number | a signal ended it, and the last lines say what of it is on origin |"
    ]
  let table = (["| exit status | how it ended |", "| --- | --- |"] + rows).joined(separator: "\n")
  #expect(
    try readme().contains("\n\n\(table)\n\n"),
    "README.md's table of how one review ends is to be:\n\(table)")
  let usages = usagesOfOneReview.map { "one-gate review \($0)" }.joined(separator: "\n")
  #expect(
    try readme().contains("```\n\(usages)\n```"), "README.md is to name one review as:\n\(usages)")
  #expect(
    Set(EndOfOneReview.allCases.map(\.status)).count == EndOfOneReview.allCases.count,
    "a status says one end")
}

/// Whoever asks for the review of a branch, a program as a rule, reads its end by the README's table.
@Test func theREADMESaysHowTheReviewOfABranchIsAskedForAndEachWayItEnds() throws {
  let rows =
    EndOfABranchsReview.allCases.map { "| \($0.status) | \($0.said) |" }
    + [
      "| 128 and a signal's number | a signal ended it, and the last line says what of it is on origin |"
    ]
  let table = (["| exit status | how it ended |", "| --- | --- |"] + rows).joined(separator: "\n")
  #expect(
    try readme().contains("\n\n\(table)\n\n"),
    "README.md's table of how the review of a branch ends is to be:\n\(table)")
  #expect(try readme().contains("```\none-gate review \(usageOfABranchsReview)\n```"))
  #expect(try readme().contains("\(taskBound) bytes"))
  #expect(
    Set(EndOfABranchsReview.allCases.map(\.status)).count == EndOfABranchsReview.allCases.count)
}

/// A command that is given reviews ends with the statuses of the review and with those that the README gives it beside them.
@Test func theREADMESaysWhichStatusesACommandThatIsGivenReviewsHasOfItsOwn() throws {
  let rows = EndOfTheCommand.allCases.map { "| \($0.status) | \($0.said) |" }
  let table = (["| exit status | what the command says by it |", "| --- | --- |"] + rows)
    .joined(separator: "\n")
  #expect(try readme().contains("\n\n\(table)\n\n"), "README.md's table is to be:\n\(table)")
  #expect(try readme().contains("\"\(Reviewer.givenTo)\": ["))
}

@Test func theREADMENamesTheKeysOfWhoseCommitsAReviewerIsGiven() throws {
  for key in [Reviewer.neverReviews, Reviewer.standsBy] {
    #expect(try readme().contains("`\"\(key)\""), "\(key)")
  }
}

@Test func theREADMENamesTheDescriptionOfARepositoryThatHasNotMoved() throws {
  #expect(
    try readme().contains("A repository with an `\(formerDescriptionFile)` has not moved to"))
}

/// What a person or an agent is told to run is this program's: a program named `gate` is on no machine.
@Test func noTextNamesASubcommandOfTheOldProgram() throws {
  let files = try Repository(holding: root.path).files().filter {
    !$0.hasPrefix("plans/") && !$0.hasSuffix("/ReadmeTests.swift")
      // git lists one that is deleted and not committed
      && FileManager.default.fileExists(atPath: root.appending(path: $0).path)
  }
  // a name may stand at the end of a line of text, or after a line's end written in a string
  let old = try Regex(
    "(?:^|[^A-Za-z0-9_\\-./]|\\\\n)(gate)[ \\n](?: *(?:///?|#) )? *(\(subcommands.map(\.name).joined(separator: "|")))\\b"
  )
  let found = try files.flatMap { file in
    let text = try String(contentsOf: root.appending(path: file), encoding: .utf8)
    return try text.matches(of: old).map { match in
      // its line is the word's, as the character matched before it may be the end of the line above
      let word = try #require(match.output[1].range).lowerBound
      let line = text[..<word].count { $0 == "\n" } + 1
      return "\(file):\(line): \(text[word..<match.range.upperBound])"
    }
  }
  #expect(found == [], "write one-gate <subcommand>")
  let gone = ["gate-launcher", "gateMain"]
  #expect(
    try files.filter { file in
      let text = try String(contentsOf: root.appending(path: file), encoding: .utf8)
      return gone.contains { text.contains($0) }
    } == [], "no machine has it: write what one-gate has in its place")
}

/// The program that `one-gate` takes the place of is named by what concerns it alone: a line of a branch from before the
/// new name brings the old one along.
@Test func whatNamesTheFormerProgramStandsInFewFiles() throws {
  let files = try Repository(holding: root.path).files().filter {
    !$0.hasPrefix("Tests/") && !$0.hasPrefix("plans/")
      && FileManager.default.fileExists(atPath: root.appending(path: $0).path)
  }
  let names = [formerProgram, formerProgram.uppercased()]
  let naming = try files.filter { file in
    let text = try String(contentsOf: root.appending(path: file), encoding: .utf8)
    return names.contains { file.contains($0) || text.contains($0) }
  }
  #expect(
    naming.sorted()
      == [
        "README.md", "Sources/OneGate/FormerProgram.swift",
        "Sources/OneGateSteps/SharedByBothPrograms.swift",
      ],
    "write one-gate, and ONE_GATE in a variable's name")
}

/// Other repositories link to a heading of the README, and so does what the program prints: a heading that is worded
/// anew ends each such link. The first is linked to from outside alone, the others stand in the code named here.
@Test func theREADMEHasTheHeadingsThatAreLinkedToFromOutsideIt() throws {
  // as GitHub makes a link of a heading: in small letters, a hyphen for each space, its other marks left out
  let headings = Set(
    try readme().split(separator: "\n").filter { $0.hasPrefix("#") }.map { line in
      line.drop { $0 == "#" }.dropFirst().lowercased().replacing(" ", with: "-")
        .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    })
  var linked = ["install-one-gate"]
  for (file, count) in [("RunOfASubcommand", 1), ("Workflow", 1)] {
    let code = try String(
      contentsOf: root.appending(path: "Sources/OneGate/\(file).swift"), encoding: .utf8)
    let found = code.matches(of: /https:\/\/github\.com\/at-least\/one-gate#([a-z-]+)/)
    #expect(found.count == count, "\(file).swift links to \(found.count) headings of the README")
    linked += found.map { String($0.output.1) }
  }
  #expect(linked == ["install-one-gate", "the-subcommands", "where-the-full-gate-runs"])
  #expect(linked.filter { !headings.contains($0) } == [], "the README has no such heading")
}

/// The README shows the settings a project.yml writes, as the refusal prints them.
@Test func theREADMEHoldsTheXcodeSettingsOfTheStandard() throws {
  let indented = standardXcodeSettingsWritten.split(separator: "\n").map { "  \($0)" }.joined(
    separator: "\n")
  #expect(try readme().contains("```yaml\n\(indented)\n  ```"))
}

/// The README's list of OneGate's own rules on Swift's syntax is the list the rules hold.
@Test func theREADMENamesEachRuleOnSwiftsSyntax() throws {
  let said = try readme().matches(of: /\n  - `([a-z-]+)`(?:,|:)/).map { String($0.output.1) }
  #expect(said == SwiftRule.allCases.map(\.rawValue))
}

/// A rule that `one-gate test` refuses nothing by yet is said to be coming, and no other is.
@Test func theREADMESaysWhichRulesAreComing() throws {
  let said = try readme().matches(of: /\n  - `([a-z-]+)`, which is coming/).map {
    String($0.output.1)
  }
  #expect(said == SwiftRule.of(.coming).map(\.rawValue))
  let ofSchemes = try readme().matches(of: /\n- `([a-z-]+)`, which is coming/).map {
    String($0.output.1)
  }
  #expect(ofSchemes == SchemeRule.of(.coming).map(\.rawValue))
}

@Test func theREADMEGivesEachKindOfExceptionToOneOwnerAndWhatItIsFor() throws {
  let text = try readme().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  for kind in KindOfException.allCases {
    let said = "- `\(kind.rawValue)`: \(kind.isFor)."
    #expect(text.contains(said), "README.md is to say: \(said)")
  }
}

/// GitHub's workflow tries the push of a note again on the status a pass whose note was not pushed ends with.
@Test func theWorkflowTriesAgainOnTheStatusOfANoteNotPushed() throws {
  let workflow = try String(
    contentsOf: root.appending(path: ".github/workflows/gate-on-github.yml"), encoding: .utf8)
  #expect(workflow.contains("if ((status != \(doneWithNoNote))); then break; fi"))
}

/// The hook that README.md shows, run by git at a push: it stops one that publishes a key, though this clone alone hides its
/// commit, and one whose commits cannot be listed, and lets one pass that publishes none, or no commit.
@Test func theHookOfTheReadmeStopsAPushThatPublishesAKey() throws {
  let begun = try #require(readme().components(separatedBy: "\n```bash\n#!/bin/bash\n").last)
  let hook = try "#!/bin/bash\n" + #require(begun.components(separatedBy: "```\n").first)
  try inRepository(["README.md": "a tool\n"]) { folder in
    let bin = "\(folder)/../bin"
    try write(
      [
        ".git/hooks/pre-push": hook,
        "../bin/one-gate": "#!/bin/sh\nexec '\(try folderOfOneGate())/one-gate' \"$@\"\n",
      ], in: folder)
    try makeExecutable("\(folder)/.git/hooks/pre-push")
    try makeExecutable("\(bin)/one-gate")
    try git(["init", "--quiet", "--bare", "../origin.git"], in: folder)
    try git(["remote", "add", "origin", "\(folder)/../origin.git"], in: folder)
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    func push(_ words: String...) throws -> (end: End, text: String) {
      let ran = try attemptInOneLog(
        ["env", "PATH=\(bin):\(path)", "git", "push", "origin"] + words, in: folder)
      return (ran.end, ran.log)
    }
    let first = try push("main")
    #expect(first.end == .exited(0), "\(first)")
    #expect(first.text.contains("one-gate private-names: the one commit given holds"), "\(first)")
    let branch = try push("main:other")
    #expect(branch.end == .exited(0), "\(branch)")
    let deleted = try push(":other")
    #expect(deleted.end == .exited(0), "\(deleted)")
    // not by the program's name alone, as git's line `To <origin>` has the path of the folder these tests are in
    let itsLine = "one-gate private-names:"
    #expect(
      !"\(branch)\(deleted)".contains(itsLine), "neither publishes a commit: \(branch)\(deleted)")

    try write(["a.txt": "\(madeUpToken)\n"], in: folder)
    try commit("One", in: folder)
    let key = try push("main")
    #expect(key.end == .exited(1), "\(key)")
    #expect(key.text.contains(" key: a.txt:1: a GitHub token\n"), "\(key)")
    // a push sends the parents that a commit names, whatever this clone alone gives it for one
    try write(["a.txt": "none\n"], in: folder)
    try commit("None", in: folder)
    try git(["replace", "--graft", "HEAD", "origin/main"], in: folder)
    let hidden = try push("main")
    #expect(hidden.end == .exited(1), "\(hidden)")
    #expect(hidden.text.contains(" key: a.txt:1: a GitHub token\n"), "\(hidden)")
    // a commit that is not here, as git push itself gives none: git rev-list fails, and nothing is taken for its list
    let absent = String(repeating: "1234567890", count: 4)
    let notListed = try attemptInOneLog(
      [
        "sh", "-c", "echo refs/heads/main \(absent) refs/heads/main 0 | exec \"$@\"", "sh", "env",
        "PATH=\(bin):\(path)", ".git/hooks/pre-push", "origin", "../origin.git",
      ], in: folder)
    #expect(notListed.end == .exited(128), "\(notListed.log)")
    #expect(!notListed.log.contains(itsLine), "\(notListed.log)")
  }
}
