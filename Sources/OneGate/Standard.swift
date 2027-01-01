import Foundation

/// swift-format's configuration of every repository, the /style skill's: no layout option, so swift-format's defaults,
/// and every rule on but the two that ask a doc comment for a human reader's shape. Written whole, as a `rules` object
/// that names some rules turns the rest off. A test holds it to every rule the installed swift-format has.
let swiftFormatConfiguration = """
  {
    "rules": {
      "AllPublicDeclarationsHaveDocumentation": false,
      "AlwaysUseLiteralForEmptyCollectionInit": true,
      "AlwaysUseLowerCamelCase": true,
      "AmbiguousTrailingClosureOverload": true,
      "AvoidRetroactiveConformances": true,
      "BeginDocumentationCommentWithOneLineSummary": false,
      "DoNotUseSemicolons": true,
      "DontRepeatTypeInStaticProperties": true,
      "FileScopedDeclarationPrivacy": true,
      "FullyIndirectEnum": true,
      "GroupNumericLiterals": true,
      "IdentifiersMustBeASCII": true,
      "NeverForceUnwrap": true,
      "NeverUseForceTry": true,
      "NeverUseImplicitlyUnwrappedOptionals": true,
      "NoAccessLevelOnExtensionDeclaration": true,
      "NoAssignmentInExpressions": true,
      "NoBlockComments": true,
      "NoCasesWithOnlyFallthrough": true,
      "NoEmptyLinesOpeningClosingBraces": true,
      "NoEmptyTrailingClosureParentheses": true,
      "NoLabelsInCasePatterns": true,
      "NoLeadingUnderscores": true,
      "NoParensAroundConditions": true,
      "NoPlaygroundLiterals": true,
      "NoVoidReturnOnFunctionSignature": true,
      "OmitExplicitReturns": true,
      "OneCasePerLine": true,
      "OneVariableDeclarationPerLine": true,
      "OnlyOneTrailingClosureArgument": true,
      "OrderedImports": true,
      "ReplaceForEachWithForLoop": true,
      "ReturnVoidInsteadOfEmptyTuple": true,
      "TypeNamesShouldBeCapitalized": true,
      "UseEarlyExits": true,
      "UseExplicitNilCheckInConditions": true,
      "UseLetInEveryBoundCaseVariable": true,
      "UseShorthandTypeNames": true,
      "UseSingleLinePropertyGetter": true,
      "UseSynthesizedInitializer": true,
      "UseTripleSlashForDocumentationComments": true,
      "UseWhereClausesInForLoops": true,
      "ValidateDocumentationComments": true
    },
    "version": 1
  }
  """

/// What every Swift target of every package is built with, as `swift package dump-package` writes each setting: every
/// check the compiler has that no target needs to be without.
let standardSwiftSettings = [
  #"{"treatAllWarnings":{"_0":"error"}}"#, #"{"enableUpcomingFeature":{"_0":"ExistentialAny"}}"#,
  #"{"enableUpcomingFeature":{"_0":"MemberImportVisibility"}}"#,
  #"{"enableUpcomingFeature":{"_0":"InternalImportsByDefault"}}"#, #"{"strictMemorySafety":{}}"#,
]

/// How a manifest writes each setting the standard names or takes, for a refusal in the manifest's own words.
private let manifestSpelling = [
  #"{"treatAllWarnings":{"_0":"error"}}"#: ".treatAllWarnings(as: .error)",
  #"{"enableUpcomingFeature":{"_0":"ExistentialAny"}}"#:
    #".enableUpcomingFeature("ExistentialAny")"#,
  #"{"enableUpcomingFeature":{"_0":"MemberImportVisibility"}}"#:
    #".enableUpcomingFeature("MemberImportVisibility")"#,
  #"{"enableUpcomingFeature":{"_0":"InternalImportsByDefault"}}"#:
    #".enableUpcomingFeature("InternalImportsByDefault")"#,
  #"{"strictMemorySafety":{}}"#: ".strictMemorySafety()",
  #"{"unsafeFlags":{"_0":["-O"]}}"#: #".unsafeFlags(["-O"])"#,
  #"{"treatWarning":{"_0":"ExplicitSendable","_1":"error"}}"#:
    #".treatWarning("ExplicitSendable", as: .error)"#,
  #"{"unsafeFlags":{"_0":["-Xfrontend","-warn-long-expression-type-checking=500"]}}"#:
    #".unsafeFlags(["-Xfrontend", "-warn-long-expression-type-checking=500"])"#,
]

private func spelled(_ settings: [String]) -> String {
  settings.map { manifestSpelling[$0] ?? $0 }.joined(separator: ", ")
}

/// What a manifest writes for them, for the refusal's fix.
let standardSwiftSettingsWritten = """
  let strict: [SwiftSetting] = [
    .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .strictMemorySafety(),
  ]
  """

/// Where a package with none of the settings stands, as `filesWrittenByHand` reads nothing there: elsewhere nothing
/// would tell it from one that forgot them, and a mark that says so would be an exception a file writes for itself.
let plainConsumerWritten =
  "a package that a test builds to show what a consumer with none of these settings sees is data of that test: put it in a "
  + "folder named testdata, as testdata/Consumer/Package.swift, where the standard reads nothing"

/// Has the compiler ask of each public type whether it is Sendable. A type that does not say so compiles in its own
/// package and is refused where another first shares it, which its author never sees.
private let explicitSendable = #"{"treatWarning":{"_0":"ExplicitSendable","_1":"error"}}"#

/// What a target's refusal says where a library's lacks it, which the refusal of its package then follows with a build.
private let lacksExplicitSendable = "is a library's and lacks \(spelled([explicitSendable]))"

/// The words that build the package in `package` with every public type that does not say whether it is Sendable named
/// as a warning, so in every target at once: the native build system gives `-Xswiftc` after the target's own settings.
/// The default one gives it before them, so the target's error stands, and stops at the first target that fails: with
/// Swift 6.4.3, of two targets with three such types each, it named the first one's three, and native named all six.
/// So native stays here, though SwiftPM 6.4 says it is deprecated, until the default one can name them all.
func typesThatDoNotSaySendable(package: String) -> [String] {
  [
    "swift", "build", "--package-path", package, "--build-system", "native", "-Xswiftc",
    "-Wwarning",
    "-Xswiftc", "ExplicitSendable",
  ]
}

/// The settings a target may add to the standard: each adds to what the compiler does and takes no check away. `-O`
/// builds a target optimized in every configuration, for code whose depth fits the stack only optimized.
/// `ExplicitSendable`, which a library's targets must have (`targetsOfLibraries`), any may. The long expression is one the
/// compiler takes half a second to type-check, as nested markup may; a package taken by URL may have no such flag on
/// a target its products hold, as SwiftPM refuses unsafe flags there.
let settingsBeyondTheStandard = [
  #"{"unsafeFlags":{"_0":["-O"]}}"#,
  explicitSendable,
  #"{"unsafeFlags":{"_0":["-Xfrontend","-warn-long-expression-type-checking=500"]}}"#,
]

/// A configuration a repository would keep beside OneGate's, which is the one.
private let configurationsOfTheStandard = [
  ".swift-format", swiftFormatIgnore, ".swiftformat", ".swiftlint.yml", "detekt.yml",
  "detekt-local.yml",
  "detekt-baseline.xml", "biome.json", "biome.jsonc", ".biome.json", ".biome.jsonc", "sgconfig.yml",
  ".oxlintrc.json", ".oxlintrc.jsonc", ".eslintignore", ".prettierignore", ".stylelintignore",
  "ruff.toml", ".ruff.toml", "pyrightconfig.json", "mypy.ini", ".mypy.ini", ".flake8", ".pylintrc",
  "pylintrc", ".isort.cfg", ".style.yapf", "ty.toml", "pyrefly.toml", ".shellcheckrc",
  "shellcheckrc",
]

/// The names that start with one of these, whatever they end in (`eslint.config.js`, `.prettierrc.json`).
private let configurationsOfTheStandardByStart = [
  "oxlint.config.", "eslint.config.", ".eslintrc", "prettier.config.", ".prettierrc",
  "stylelint.config.", ".stylelintrc",
]

/// The files a repository's writers write in a language, every one git lists whose name ends in a suffix given, but
/// those no one writes by hand: a new file of `writeWhole`'s, one whose first line says so (`isGenerated`), one in a hidden folder (a worktree, a tool's
/// state), one in a `testdata` folder (data a test reads as it is) and a script or a stylesheet published minified
/// (`.min.js`, `.min.css`), a submodule or a clone within, which git lists as one name, nor one of `frozen`, which no mend may change, nor a secret of git-crypt's, a line of which
/// a refusal would print where the checkout is unlocked.
func filesWrittenByHand(
  endingIn suffixes: [String], repository: String, frozen: Set<String>,
  inHiddenFoldersToo: Bool = false
) throws -> [String] {
  let listed = try suffixes.flatMap {
    try files(under: ["."], endingIn: $0, repository: repository)
  }
  let secrets = try secretsOfGitCrypt(among: listed, repository: repository)
  return
    listed.filter { path in
      // one is made and gone while a run of one-gate format goes on
      if isANewFile(path) { return false }
      // before anything opens the file
      if secrets.contains(path) || isFolder("\(repository)/\(path)") { return false }
      return !frozen.contains(path)
        && !isInAFolderLeftOut(path, hiddenFoldersRead: inHiddenFoldersToo)
        && !path.hasSuffix(".min.js") && !path.hasSuffix(".min.css")
        && !isGenerated("\(repository)/\(path)")
        // the file it names is listed by its own name, where it is the repository's
        && (try? FileManager.default.destinationOfSymbolicLink(atPath: "\(repository)/\(path)"))
          == nil
    }
    .sorted()
}

/// Whether the path is in a folder the standard reads nothing of: a testdata folder, and a hidden one unless
/// `hiddenFoldersRead`.
func isInAFolderLeftOut(_ path: String, hiddenFoldersRead: Bool) -> Bool {
  path.split(separator: "/").dropLast().contains {
    ($0.hasPrefix(".") && !hiddenFoldersRead) || $0 == "testdata"
  }
}

/// The filter of a key with a name (`git-crypt init -k me`) is `git-crypt-me`.
func isAFilterOfGitCrypt(_ filter: some StringProtocol) -> Bool {
  filter == "git-crypt" || filter.hasPrefix("git-crypt-")
}

func secretsOfGitCrypt(among paths: [String], repository: String) throws -> Set<String> {
  try filesOf("filter", among: paths, repository: repository) { isAFilterOfGitCrypt($0) }
}

/// Those of `paths` whose attribute `name` has a value `isAsked` takes, by the .gitattributes of the files checked out alone,
/// or with what this clone and the user's settings add to them. Either is enough, as `.git/info/attributes` and
/// core.attributesFile overrule a repository that gives a file to git-crypt, whose secret would be printed then, and a file
/// that they alone give to it is a secret too. The first are asked for in a repository that has neither, with the checkout
/// for its files and no index, so a .gitattributes that is staged and not on the disk counts by the second alone. Asked
/// of git for each path, as its pathspec of an attribute lists no file that is not added yet.
func filesOf(
  _ name: String, among paths: [String], repository: String, where isAsked: (Substring) -> Bool
) throws -> Set<String> {
  if paths.isEmpty { return [] }
  return try withCommittedBytes(of: repository) { made, environment in
    let ofTheFilesAlone = environment.merging([
      "GIT_DIR": "\(made)/.git", "GIT_WORK_TREE": repository,
    ]) { $1 }
    var found: Set<String> = []
    let words = git(["check-attr", "-z", name, "--"])
    for variables in [[:], ofTheFilesAlone] {
      for some in portions(of: paths, after: words) {
        // path, attribute, value, each ended by a NUL
        let said = try answer(
          words + some, in: repository, environment: .ofThisProcess(adding: variables)
        ).split(separator: "\0", omittingEmptySubsequences: false)
        for at in stride(from: 0, to: said.count - 2, by: 3)
        where isAsked(said[at + 2]) { found.insert(String(said[at])) }
      }
    }
    return found
  }
}

/// One that is not read is none, so that it is listed, and refused by whoever reads the files of the list.
private func isGenerated(_ file: String) -> Bool {
  let lines: [Substring]
  do throws(NotRead) { lines = try firstLines(ofFile: file) } catch { return false }
  // a script's first line names what runs it
  let first = (lines.first?.hasPrefix("#!") == true ? lines.dropFirst().first : lines.first) ?? ""
  // the Go convention's `// Code generated … DO NOT EDIT.`, and protoc-gen-swift's line alone; a comment that only
  // speaks of not editing (`// DO NOT EDIT. the order below …`) is a writer's, and checked
  return first == "// DO NOT EDIT."
    || ((first.hasPrefix("// Code generated ") || first.hasPrefix("# Code generated "))
      && first.hasSuffix(" DO NOT EDIT."))
    // CSS has no line comment; Tailwind's CLI writes its own line
    || (first.hasPrefix("/* Code generated ") && first.hasSuffix(" DO NOT EDIT. */"))
    || first.hasPrefix("/*! tailwindcss v")
}

/// How long a check of the standard may take before its time is said.
package let checkToldOver: Duration = .seconds(1)

/// Refuses what is not the standard every gate holds a repository to, in `one-gate test`: a configuration of its own,
/// an exception a file writes for itself, what a language's tools or OneGate's own rules report of it, a package or a
/// Swift target built without the standard settings, a Swift target whose dependencies are not what its files import, a
/// Package.resolved made from another manifest than the one beside it, an Xcode project held but as a project.yml, and
/// on macOS an Xcode target that resolves to other settings. README's section on the standard lists them.
///
/// `frozen` is `one-gate.json`'s: those files are held to their SHA-256 and to nothing else. `simulatorKeepers` is
/// its `simulator-keepers`, which the rule on simulators leaves, and `systems` its `systems`. A check that took longer
/// than `limit` is said with its time, whether it refused or not, as a total tells nobody where to look. `packages` keeps
/// what SwiftPM said of each package, for a look after this one.
///
/// The groups run side by side, as many at once as `ProgramsAtOnce` gives a machine of `processors`, and what each took
/// and refuses is said in the order of the list once all have ended; that packages are installed first is said as it
/// begins. Each reads the repository's files alone, but for the packages that a lock names and that are not installed
/// yet, each kind of which is one group's, as each tool is that OneGate keeps in the home folder. What two would share is
/// one group's work, one after another.
package func refuseWhatIsNotTheStandard(
  repository: String, systems: [GateSystem] = GateSystem.allCases,
  frozen sums: [String: String] = [:], simulatorKeepers: [String] = [],
  tellingOver limit: Duration = checkToldOver,
  describedBy packages: PackagesDescribed = PackagesDescribed(),
  processors: Int = ProcessInfo.processInfo.activeProcessorCount,
  say: @escaping (Line) -> Void = { _ in }
) throws {
  let frozen = Set(sums.keys)
  let most = ProgramsAtOnce(processors: processors)
  let known = packages.answers
  let groups: KeyValuePairs<String?, @Sendable (_ group: GroupAtWork) throws -> Void> = [
    "the frozen files": { _ in try refuseFrozenFilesChanged(sums, repository: repository) },
    "\(descriptionFile)'s layout": { _ in try refuseADescriptionNotLaidOut(repository: repository)
    },
    "the files a \"refuse-lines\" reads": { _ in
      try refuseRulesOnLinesOfNoText(repository: repository)
    },
    "what a killed run left": { _ in try refuseNewFilesLeft(repository: repository) },
    "\(containerFile)": { _ in try refuseADockerfileThatCopies(repository: repository) },
    "\(containerFile)'s Swift": { _ in try refuseASwiftImageThatMoves(repository: repository) },
    "configurations of a repository's own": { _ in
      try refuseConfigurationsOfItsOwn(repository: repository)
    },
    "instructions of one agent": { _ in try refuseInstructionsOfOneAgent(repository: repository) },
    "decisions told by who made them": { _ in
      try refuseDecisionsToldByWhoMadeThem(repository: repository, frozen: frozen)
    },
    // it says the times of what it holds itself, as that of the packages' settings does
    nil: { group in
      try refuseSwiftOffTheStandard(
        repository: repository, frozen: frozen, systems: systems, times: group.times)
    },
    "Kotlin": { _ in try refuseKotlinOffTheStandard(repository: repository, frozen: frozen) },
    "TypeScript, JavaScript and CSS": { _ in
      try refuseTypeScriptAndCSSOffTheStandard(repository: repository, frozen: frozen)
    },
    "configurations of Python's tools": { _ in
      try refusePythonToolsConfigured(repository: repository)
    },
    "tests left out with no reason": { _ in
      // while the rule is coming, `placesLeft` alone tells of it
      if SwiftRule.skipSaysWhy.stage == .coming { return }
      let found = try testsOfOtherLanguagesLeftOutWithNoWords(
        repository: repository, frozen: frozen)
      if !found.isEmpty { throw Refused(found.joined(separator: "\n")) }
    },
    "Python": { _ in try refusePythonOffTheStandard(repository: repository, frozen: frozen) },
    "shell": { _ in try refuseShellOffTheStandard(repository: repository, frozen: frozen) },
    nil: { group in
      try refusePackagesOffTheStandard(
        repository: repository, frozen: frozen, systems: systems, times: group.times,
        describedBy: group.packages)
    },
    "the Package.resolved files": { _ in
      try refusePinsOfAnotherManifest(repository: repository, frozen: frozen)
    },
    "Xcode projects": { _ in
      try refuseXcodeProjectsOffTheStandard(repository: repository, frozen: frozen)
    },
    "the schemes that steps test": { _ in
      try refuseWhatTheSchemeRulesFind(repository: repository, frozen: frozen)
    },
    "GitHub's workflow": { _ in
      try refuseAGateWorkflowOffTheStandard(repository: repository, systems: systems)
    },
    "simulators of a repository's own": { _ in
      try refuseSimulatorsOfItsOwn(
        repository: repository, frozen: frozen, keepers: simulatorKeepers)
    },
  ]
  let ran = eachOnAThread(Array(groups), atMost: most.groups) { name, check in
    let group = GroupAtWork(
      times: CheckTimes(limit: limit),
      packages: PackagesDescribed(atMost: most.packages, knowing: known))
    let result = Result {
      if let name { try group.times.taking(name) { try check(group) } } else { try check(group) }
    }
    return (said: group.times.said, answers: group.packages.answers, result: result)
  }
  for group in ran { packages.learn(group.answers) }
  for line in ran.flatMap(\.said) { say(line) }
  do { try refuseTogether(ran.map { group in { try group.result.get() } }) } catch let error
    as RefusedAsFilesWent
  {
    throw Refused(error.told(in: repository))
  }
}

/// What a group of the standard has of its own as it runs beside the others, read once all have ended.
private struct GroupAtWork: ~Sendable {
  let times: CheckTimes
  let packages: PackagesDescribed
}

/// How long each check of one group of the standard took, of those that took longer than `limit`: said once every group
/// has ended, as they run side by side.
private final class CheckTimes: ~Sendable {
  private let limit: Duration
  private(set) var said: [Line] = []

  init(limit: Duration) { self.limit = limit }

  func taking<Result>(_ check: String, _ work: () throws -> Result) rethrows -> Result {
    let began = ContinuousClock.now
    defer {
      let took = ContinuousClock.now - began
      if took > limit {
        let seconds = (took / .seconds(1)).formatted(
          .number.precision(.fractionLength(1)).grouping(.never).locale(Locale(identifier: "en_US"))
        )
        said.append(.passed("gate: the standard: \(check) took \(seconds) s"))
      }
    }
    return try work()
  }
}

/// Every check runs whatever another refused, and one refusal holds what each said, so that one run shows all there
/// is to mend.
func refuseTogether(_ checks: [() throws -> Void]) throws {
  var refused: [Refused] = []
  var gone: Set<String> = []
  for check in checks {
    do {
      try check()
    } catch let error as NotRead {
      // the other checks read the same files, and would say the same; one deleted meanwhile hides nothing of theirs, as
      // they may have read it before
      if !error.isGone { throw error }
      gone.insert(error.path)
    } catch let error as RefusedAsFilesWent {
      refused += error.refused
      gone.formUnion(error.gone)
    } catch let refusal as Refused {
      refused.append(refusal)
    } catch {
      refused.append(Refused("\(error)"))
    }
    // what a signal ended says nothing of the files
    try refuseIfInterrupted()
  }
  if !gone.isEmpty { throw RefusedAsFilesWent(refused: refused, gone: gone) }
  if refused.count == 1, let only = refused.first { throw only }
  if !refused.isEmpty {
    throw Refused(refused.map(\.description).joined(separator: "\n\n"))
  }
}

/// What checks refused beside the files that were deleted once one of them had listed them, each of which is told once,
/// however many checks met it.
struct RefusedAsFilesWent: Error, CustomStringConvertible {
  let refused: [Refused]
  /// Their paths.
  let gone: Set<String>

  var description: String { told(in: "") }

  /// Each file by its path in `folder`.
  func told(in folder: String) -> String {
    let files = gone.map {
      $0.hasPrefix("\(folder)/") ? String($0.dropFirst(folder.count + 1)) : $0
    }
    let one = files.count == 1
    let told =
      "\(files.sorted().joined(separator: " ")) \(one ? "was" : "were") deleted while the files were looked at, so what "
      + "\(one ? "it" : "they") held is not judged: run the command again"
    return (refused.map(\.description) + [told]).joined(separator: "\n\n")
  }
}

private func refuseConfigurationsOfItsOwn(repository: String) throws {
  let listed = try files(under: ["."], endingIn: "", repository: repository)
  // the root's are read from the folder too, as one git ignores configures a tool all the same; swift-format reads its
  // own in every folder above a file
  let ignoring = foldersAbove(listed).map { "\($0)/\(swiftFormatIgnore)" }
    .filter { FileManager.default.fileExists(atPath: "\(repository)/\($0)") }
  let own =
    try (listed + ignoring + names(inFolder: repository)).filter {
      file in
      let name = (file as NSString).lastPathComponent
      return configurationsOfTheStandard.contains(name)
        || configurationsOfTheStandardByStart.contains { name.hasPrefix($0) }
    }
  if !own.isEmpty {
    throw Refused(
      "\(Set(own).sorted().joined(separator: " ")): OneGate holds the one configuration of every repository, which "
        + "one-gate test, one-gate format and one-gate gradle give the tools: delete these, and a build file's line "
        + "that names one")
  }
}

/// A repository's instructions are AGENTS.md files, which Claude Code and other agents read alike; a CLAUDE.md anywhere
/// above the folder Claude Code works in makes it read no AGENTS.md at all.
private func refuseInstructionsOfOneAgent(repository: String) throws {
  // the root's is read from the folder too, as Claude Code reads one git ignores all the same
  let named = Set(
    try
      (files(under: ["."], endingIn: "CLAUDE.md", repository: repository)
      + names(inFolder: repository)).filter {
        ($0 as NSString).lastPathComponent == "CLAUDE.md"
      })
  guard named.isEmpty else {
    // .claude/CLAUDE.md is the instructions of the folder that holds .claude
    let homes = named.sorted().map { file -> String in
      let folder = folderHolding(file)
      let home =
        (folder as NSString).lastPathComponent == ".claude"
        ? folderHolding(folder) : folder
      return "\(file) to \(home.isEmpty ? "" : "\(home)/")AGENTS.md"
    }
    throw Refused(
      "\(named.sorted().joined(separator: " ")): Claude Code reads no AGENTS.md below a CLAUDE.md, and AGENTS.md is the "
        + "one file of instructions every agent reads: move the text of \(homes.joined(separator: ", ")) (git mv where "
        + "there is none), and change each text that names it")
  }
}

/// Who said a decision and when, in a text of any length that is read piece by piece: "user", "audit" or 使用者 and a
/// date, or "user's word of" and one (a decision, a report or an answer, of or on it), the words on one line or broken
/// over two, a comment's marks between them. Of one place no more than `longest`
/// is read: a date that stands further behind the word is not taken for its own.
struct DecisionsToldByWhoMadeThem {
  /// Each by its line, and what stands there on one line.
  private(set) var found: [(line: Int, says: String)] = []
  private let tag: NSRegularExpression
  private let longest = 4096
  private var held = ""
  /// What is held up to there was looked through; the character before it is held, as it tells whether a word begins
  /// there.
  private var lookedThrough = "".startIndex
  /// Of the beginning of what is held.
  private var line = 1

  init() throws {
    tag = try NSRegularExpression(
      pattern:
        #"(?:(?:\b(?:user|audit)(?:,|\s+(?:decision|report))?|\buser['’]s\s+(?:word|decision|report|answer)\s+(?:of|on))\s+|使用者(?:的?決[策定])?[\s,，(（]*)(?:(?://[/!]?|#+|\*|>|--)\s+)?20\d\d-\d\d-\d\d"#,
      options: .caseInsensitive)
  }

  mutating func read(_ piece: String, isTheLast: Bool) {
    let from = held.unicodeScalars.distance(from: held.startIndex, to: lookedThrough)
    held += piece
    lookedThrough = held.unicodeScalars.index(held.startIndex, offsetBy: from)
    // one that begins before it ends in what is held
    let end =
      isTheLast
      ? held.endIndex
      : held.unicodeScalars.index(
        held.endIndex, offsetBy: -longest, limitedBy: lookedThrough) ?? lookedThrough
    let places = tag.matches(
      in: held, options: .withTransparentBounds, range: NSRange(lookedThrough..., in: held))
    for place in places.compactMap({ Range($0.range, in: held) }) where place.lowerBound < end {
      found.append(
        (
          line + lineFeeds(before: place.lowerBound),
          held[place].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        ))
      lookedThrough = place.upperBound
    }
    lookedThrough = max(lookedThrough, end)
    guard lookedThrough > held.startIndex else { return }
    let kept = held.unicodeScalars.index(before: lookedThrough)
    line += lineFeeds(before: kept)
    held = String(held[kept...])
    lookedThrough = held.unicodeScalars.index(after: held.startIndex)
  }

  private func lineFeeds(before place: String.Index) -> Int {
    held.utf8[..<place].count { $0 == UInt8(ascii: "\n") }
  }
}

/// A text states a decision as the design it made: who said it and when is no reason a reader can weigh. Read in every
/// text git lists, by `DecisionsToldByWhoMadeThem`.
private func refuseDecisionsToldByWhoMadeThem(repository: String, frozen: Set<String>) throws {
  // a hidden folder's too, as it holds rules an agent reads
  let texts = try filesWrittenByHand(
    endingIn: [""], repository: repository, frozen: frozen, inHiddenFoldersToo: true)
  let found = try texts.flatMap { file -> [String] in
    var decisions = try DecisionsToldByWhoMadeThem()
    var characters = WholeCharacters()
    var isText = true
    func read(_ bytes: [UInt8], isTheLast: Bool) {
      let text = String(validating: bytes, as: UTF8.self)
      isText = text != nil
      if let text { decisions.read(text, isTheLast: isTheLast) }
    }
    try eachPiece(ofFile: "\(repository)/\(file)") { piece in
      read(characters.with(piece), isTheLast: false)
      return isText
    }
    if isText { read(characters.with([], isTheLast: true), isTheLast: true) }
    // what is no text holds no words: a picture, a database
    return isText ? decisions.found.map { "\(file):\($0.line): \($0.says)" } : []
  }
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\neach place above gives who decided and when as the authority: delete it and keep "
        + "the rule, and a reason beside it stays, as \"(user <date>: why)\" becomes \"(why)\"; a log of what was done puts the date first"
    )
  }
}

private func refuseSwiftOffTheStandard(
  repository: String, frozen: Set<String>, systems: [GateSystem], times: CheckTimes
) throws {
  let swift = try times.taking("the list of the Swift files") {
    try filesWrittenByHand(endingIn: [".swift"], repository: repository, frozen: frozen)
  }
  let ignoring = try times.taking("swift-format-ignore") {
    try swift.flatMap { file in
      // one that is no UTF-8 is told by the rules on Swift's syntax
      let text = try textInUTF8(ofFile: "\(repository)/\(file)") ?? ""
      if !text.contains("swift-format-ignore") { return [String]() }
      return
        text
        .split(separator: "\n", omittingEmptySubsequences: false).enumerated()
        .filter {
          // the directive swift-format obeys, a line comment of its own, with any space in it
          $0.element.prefixMatch(of: /\s*\/\/\/?\s*swift-format-ignore/) != nil
        }.map { "\(file):\($0.offset + 1)" }
    }
  }
  try refuseTogether([
    {
      if !ignoring.isEmpty {
        throw Refused(
          "\(ignoring.joined(separator: "\n"))\nthe standard takes no exception written in a file: delete each "
            + "swift-format-ignore and mend what swift-format then reports")
      }
    },
    {
      try times.taking("swift-format") {
        try refuseWhatSwiftFormatReports(swift, repository: repository)
      }
    },
    {
      try times.taking("the rules on Swift's syntax") {
        try refuseWhatTheSwiftRulesFind(
          swift, repository: repository, builtOnMacOS: systems.contains(.macOS),
          builtOnLinux: systems.contains(.linux))
      }
    },
  ])
}

func refuseWhatSwiftFormatReports(_ swift: [String], repository: String) throws {
  if !swift.isEmpty { try refuseAnIgnoreFileOfSwiftFormats(above: repository) }
  try withConfiguration(swiftFormatConfiguration, named: ".swift-format") { configuration in
    if !swift.isEmpty {
      let (end, output) = try attemptLayout(
        by: "swift-format",
        ["swift", "format", "lint", "--strict", "--parallel", "--configuration", configuration],
        on: swift, in: repository)
      guard end == .exited(0), output.isEmpty else {
        throw Refused(
          "\(output)\nthe files above are not as swift-format's standard has them: one-gate format rewrites the layout, "
            + "and a finding it leaves, its rule in brackets, is mended by hand as the rule asks")
      }
    }
  }
}

func refuseKotlinOffTheStandard(repository: String, frozen: Set<String>) throws {
  let handKotlin = try filesWrittenByHand(
    endingIn: [".kt", ".kts"], repository: repository, frozen: frozen)
  // detekt's configuration leaves a file of that name out, as generated
  let misnamed = handKotlin.filter { $0.hasSuffix(".generated.kt") }
  if !misnamed.isEmpty {
    throw Refused(
      "\(misnamed.joined(separator: " ")): a file named .generated.kt is a generator's, which detekt reads no rule "
        + "of, yet its first line does not say it is generated: give its generator's first line "
        + "(// Code generated … DO NOT EDIT.), or name a file written by hand another way")
  }
  let suppressing = try handKotlin.flatMap { file in
    // one that is no UTF-8 is told below
    suppressions(in: try textInUTF8(ofFile: "\(repository)/\(file)") ?? "").map {
      "\(file):\($0)"
    }
  }
  let (given, notGiven) = try givenToKtfmt(handKotlin, in: repository)
  try refuseTogether([
    { if let notGiven { throw notGiven } },
    {
      if !suppressing.isEmpty {
        throw Refused(
          "\(suppressing.joined(separator: "\n"))\nthe standard takes no rule suppressed in a file: delete each name above "
            + "and mend what its tool (detekt, Android lint) then reports; a rule that fights the design is OneGate's "
            + "configuration to change, and a compiler warning is named in capitals")
      }
    },
    {
      // none on macOS
      let kotlin = try kotlinWrittenByHand(repository: repository, frozen: frozen)
        .filter(Set(given).contains)
      if kotlin.isEmpty { return }
      let words = try ktfmtWords(options: ["--dry-run", "--set-exit-if-changed"])
      let run = try attemptLayout(by: "ktfmt", words, on: kotlin, in: repository)
      if let changed = try ktfmtChanged(run, files: kotlin) {
        throw Refused(
          "\(changed)\nktfmt would change the files above: one-gate format rewrites them")
      }
    },
  ])
}

/// The settings of each package, and the dependencies of those that SwiftPM reads: one that it does not is told once, beside
/// what the others are refused for.
private func refusePackagesOffTheStandard(
  repository: String, frozen: Set<String>, systems: [GateSystem], times: CheckTimes,
  describedBy packages: PackagesDescribed
) throws {
  let manifests = try times.taking("the list of the packages") {
    try filesWrittenByHand(endingIn: ["Package.swift"], repository: repository, frozen: frozen)
      .filter { ($0 as NSString).lastPathComponent == "Package.swift" }
  }
  let settings = try times.taking("the packages' settings") {
    try atOnce(manifests, atMost: packages.most) { manifest -> Result<[String], Refused> in
      let folder = folderHolding(manifest)
      let off: [String]
      do {
        off = try swiftTargetsOffTheStandard(package: "\(repository)/\(folder)", systems: systems)
          .map { "\(manifest): \($0)" }
      } catch let refused as Refused {
        return .failure(refused)
      }
      guard off.contains(where: { $0.contains(lacksExplicitSendable) }) else {
        return .success(off)
      }
      return .success(
        off + [
          "\(manifest): a target is compiled only once those it takes compile, so a build with "
            + "\(spelled([explicitSendable])) names the types of the first target that fails alone: "
            + "\(typesThatDoNotSaySendable(package: folder.isEmpty ? "." : folder).joined(separator: " ")) names those "
            + "of every target at once, as warnings"
        ])
    }
  }
  let off = settings.flatMap { (try? $0.get()) ?? [] }
  let read = zip(manifests, settings).filter { (try? $1.get()) != nil }.map(\.0)
  try refuseTogether(
    settings.map { package in { _ = try package.get() } } + [
      {
        if !off.isEmpty {
          throw Refused(
            "\(off.joined(separator: "\n"))\nevery Swift target is built with the standard settings alone, "
              + "unconditioned, in Swift 6, written once:\n\(standardSwiftSettingsWritten)\n\(plainConsumerWritten)"
          )
        }
      },
      {
        try times.taking("the packages' dependencies") {
          try refuseDependenciesOffTheImports(
            read, repository: repository, describedBy: packages)
        }
      },
    ])
}

private func refuseXcodeProjectsOffTheStandard(repository: String, frozen: Set<String>) throws {
  let projects = try xcodeProjectsHeld(repository: repository, frozen: frozen)
  if !projects.isEmpty {
    throw Refused(
      "\(projects.joined(separator: " ")): an Xcode project is written as XcodeGen's project.yml alone, which OneGate "
        + "generates to read and a build generates to build: write its targets and settings there, delete these, "
        + "and leave the generated project to .gitignore")
  }
  let misnamedSpecs = try xcodeSpecsMisnamed(repository: repository, frozen: frozen)
  if !misnamedSpecs.isEmpty {
    throw Refused(
      "\(misnamedSpecs.joined(separator: " ")): an Xcode project's spec is named project.yml, the one name OneGate reads: "
        + "rename it")
  }
  let xcode = try xcodeProjectsOffTheStandard(repository: repository, frozen: frozen)
  if !xcode.isEmpty {
    throw Refused(
      "\(xcode.joined(separator: "\n"))\nevery target of an Xcode project resolves to the standard settings in every "
        + "configuration, best written once at the top of its project.yml, with no target or configuration setting "
        + "them otherwise:\n\(standardXcodeSettingsWritten)")
  }
}

/// `one-gate format`: what is written by hand laid out as the standard has it, Swift by swift-format, Kotlin by ktfmt,
/// TypeScript, JavaScript and CSS by Biome, Python by ruff and shell by shfmt; before that, a Swift stop that prints no
/// message in a release build is written as one that does (`withStopsThatSayWhy`).
/// Then the linters of each language's layout look at it by the functions `refuseWhatIsNotTheStandard` calls, and what they
/// report, which no formatter mends, is refused: the files stay as they were written. ktfmt has no more to report, as its
/// layout ends with a pass that changed nothing, which is the standard's look, or is refused. The rest of the standard, as
/// the tools that read types and the rules on syntax, is not looked at.
///
/// Answers the files that changed, as their bytes before and after tell; `say` is told of each stop it wrote, as that
/// changes the code and not its layout alone, and once of what to do with them. A run that ends in an error tells `say`
/// of the files that changed before it throws, as one language's error leaves the others laid out, and of the linters that
/// did not look, as the layout before them was refused.
package func rewriteToTheStandard(
  repository: String, frozen: Set<String> = [], say: @escaping (Line) -> Void = { _ in }
) throws -> [String] {
  let swift = try filesWrittenByHand(endingIn: [".swift"], repository: repository, frozen: frozen)
  let kotlin = try kotlinWrittenByHand(repository: repository, frozen: frozen)
  let web = try scriptsAndStylesheets(repository: repository, frozen: frozen)
  // none of a file that is not read, which the layout of its own language tells: the others are laid out all the same
  func held(_ file: String) -> HashOfBytes? {
    (try? bytes(ofFile: "\(repository)/\(file)")).map { HashOfBytes($0) }
  }
  // by their paths, as both lists ask each file for its first line; one of a language above is told by its own layout
  var notKnownToBeScripts: [String: NotRead] = [:]
  let ofTheOthers = Set((swift + kotlin + web).map { "\(repository)/\($0)" })
  let note = { (error: NotRead) in
    if !ofTheOthers.contains(error.path) { notKnownToBeScripts[error.path] = error }
  }
  let python = try pythonWrittenByHand(repository: repository, frozen: frozen, whereNotRead: note)
  let shell = try shellWrittenByHand(repository: repository, frozen: frozen, whereNotRead: note)
  let all = swift + kotlin + web + python + shell
  let before = Dictionary(
    all.map { ($0, held($0)) }, uniquingKeysWith: { first, _ in first })
  var describedAnew = false
  func changed() -> [String] {
    all.filter { before[$0] != held($0) } + (describedAnew ? [descriptionFile] : [])
  }
  var notAsked: [String] = []
  /// A layout that was refused is told by its formatter, whose linter would say the same of the same files once more.
  func layingOut(
    _ files: [String], _ layOut: () throws -> Void, thenAsking linters: String,
    _ look: () throws -> Void
  ) throws {
    if files.isEmpty { return }
    do { try layOut() } catch {
      notAsked.append(linters)
      throw error
    }
    try look()
  }
  // a file one tool cannot parse leaves the other languages laid out
  do {
    try refuseTogether([
      {
        try layingOut(
          swift, { try layOutSwift(swift, repository: repository, say: say) },
          thenAsking: "swift-format's linter",
          { try refuseWhatSwiftFormatReports(swift, repository: repository) })
      },
      {
        if !kotlin.isEmpty {
          let words = try ktfmtWords(options: ["--set-exit-if-changed"])
          try layOutCopies(of: kotlin, in: repository, by: "ktfmt") { copies in
            try layOutByKtfmt(kotlin, copies: copies, words: words)
          }
        }
      },
      {
        try layingOut(
          web, { try layOut(web, repository: repository) }, thenAsking: "Biome's check",
          { try refuseWhatBiomeReports(web, repository: repository) })
      },
      {
        try layingOut(
          python, { try layOutPython(python, repository: repository) }, thenAsking: "ruff's linter",
          { try refuseWhatRuffReports(python, repository: repository) })
      },
      {
        try layingOut(
          shell, { try layOutShell(shell, repository: repository) },
          thenAsking: "shfmt's list and shellcheck",
          { try refuseWhatTheLintersOfShellReport(shell, repository: repository) })
      },
      { describedAnew = try layOutTheDescription(repository: repository) },
      {
        let said = notKnownToBeScripts.values.map(\.description).sorted()
        if !said.isEmpty { throw Refused(said.joined(separator: "\n")) }
      },
    ])
  } catch {
    let files = changed()
    if !files.isEmpty { say(.passed(whatChanged(files))) }
    if !notAsked.isEmpty, interruptingSignal == nil {
      say(
        .passed(
          "gate: not asked what the layout leaves to be mended by hand, as the layout before it was refused: "
            + "\(notAsked.joined(separator: ", ")): run one-gate format again once that is mended"))
    }
    throw error
  }
  return changed()
}

/// What a run of `one-gate format` says of the files that changed, one that is refused and one that passes: another may
/// save a file once it is laid out, so not that they are laid out.
func whatChanged(_ files: [String]) -> String {
  "gate: changed during this run, by the layout or by another's save: \(files.joined(separator: " "))"
}

/// The file by which swift-format leaves out what stands in its folder and those below: it looks for one in every folder
/// above a file, and says nothing of what it leaves out.
private let swiftFormatIgnore = ".swift-format-ignore"

/// Every folder that `paths`, none with a slash at its beginning, stand in, but the root they are written from.
private func foldersAbove(_ paths: [String]) -> Set<String> {
  var folders: Set<String> = []
  for path in paths {
    var folder = folderHolding(path)
    while !folder.isEmpty, folders.insert(folder).inserted { folder = folderHolding(folder) }
  }
  return folders
}

/// Refuses the file by which swift-format would leave out what stands in one of `places`, in any folder above it: it is of
/// no repository, whose own `refuseConfigurationsOfItsOwn` refuses, and `one-gate test`, which reads the files where they
/// stand, and `one-gate format`, which lays out copies in the temporary folder, would go by different ones.
private func refuseAnIgnoreFileOfSwiftFormats(above places: String...) throws {
  var found: Set<String> = []
  for place in places {
    var above = try realPath(place)
    while above != "/" {
      above = folderHolding(above)
      let file = above == "/" ? "/\(swiftFormatIgnore)" : "\(above)/\(swiftFormatIgnore)"
      if FileManager.default.fileExists(atPath: file) { found.insert(file) }
    }
  }
  if !found.isEmpty {
    throw Refused(
      "\(found.sorted().joined(separator: " ")): swift-format leaves out what this file names, as it looks for one in every folder "
        + "above a file: remove it, as one-gate test and one-gate format would else judge by different files"
    )
  }
}

/// The stops of a file are written in its copy, with a mark at each (`StopsWritten`), before swift-format lays the copies
/// out. Where it refuses one, no file with a stop is replaced: whether it laid that one's copy out, its marks do not tell.
/// The next run finds the stops of each file left.
private func layOutSwift(
  _ files: [String], repository: String, say: @escaping (Line) -> Void
) throws {
  var places: [String: [(line: Int, message: String)]] = [:]
  var isAStopNamed = false
  defer { if isAStopNamed { say(.passed(whatToDoWithTheStopsNamed)) } }
  func sayStops(of file: String) {
    for (line, message) in places[file] ?? [] {
      say(
        .passed(
          "gate: \(file):\(line): written as a fatalError, its message carried over: \(message)")
      )
      isAStopNamed = true
    }
  }
  // each file's before the next is written, as no later run finds a stop that is written
  try layOutCopies(
    of: files, in: repository, by: "swift-format", written: sayStops
  ) { copies in
    try refuseAnIgnoreFileOfSwiftFormats(above: repository, copies)
    func text(ofCopy file: String) throws -> String {
      String(
        decoding: try bytes(ofFile: "\(copies)/\(file)"), as: UTF8.self)
    }
    let marked = try atOnce(files) { file -> (file: String, stops: StopsWritten)? in
      let copy = URL(fileURLWithPath: "\(copies)/\(file)")
      guard let text = try textInUTF8(ofFile: "\(copies)/\(file)"),
        let (marked, stops) = withStopsThatSayWhy(text)
      else { return nil }
      try Data(marked.utf8).write(to: copy)
      return (file, stops)
    }.compactMap(\.self)
    var refused: Refused?
    // it runs in the repository, where a file may choose the toolchain
    try withConfiguration(swiftFormatConfiguration, named: ".swift-format") { configuration in
      refused = try refusalOfALayout(
        by: "swift-format",
        [
          "swift", "format", "format", "--in-place", "--parallel", "--configuration", configuration,
        ],
        on: files, in: repository, copies: copies,
        fix: "mend what swift-format says above")
    }
    if let refused, !marked.isEmpty {
      let withStops = Set(marked.map(\.file))
      return LayoutOfCopies(
        files: files.filter { !withStops.contains($0) },
        // the other files are laid out, so nothing else would tell that these are not
        refused: Refused(
          "\(refused)\n\(marked.map(\.file).joined(separator: " ")): left as before, not laid out and with no precondition "
            + "or preconditionFailure written, as that is done only once swift-format has laid out every Swift file: mend "
            + "the above and run one-gate format again", end: refused.end))
    }
    for (file, stops) in marked {
      let laidOut = try text(ofCopy: file)
      places[file] = try stops.places(in: laidOut, of: file)
      try Data(stops.withoutMarks(laidOut).utf8).write(
        to: URL(fileURLWithPath: "\(copies)/\(file)"))
    }
    return LayoutOfCopies(files: files, refused: refused)
  }
}

/// `one-gate format` judges no message, as nothing in one tells whether it says what holds or what was broken.
private let whatToDoWithTheStopsNamed =
  "gate: each place above was a precondition or preconditionFailure, whose message a release build does not print. Many "
  + "such messages say what holds, as they stood beside a condition. A crash now prints each, so each has to say what was "
  + "found broken: read each, and reword one that says what holds, as \"a bitmap context makes its image\" becomes "
  + "\"Core Graphics made no image of a bitmap context\""

/// Kotlin is laid out on Linux alone, where Java and Android's builds run; on macOS it is none.
private func kotlinWrittenByHand(repository: String, frozen: Set<String>) throws -> [String] {
  #if os(Linux)
    try filesWrittenByHand(endingIn: [".kt", ".kts"], repository: repository, frozen: frozen)
  #else
    []
  #endif
}

/// A tool's configuration written to a file of that name for the work, which is given its path.
func withConfiguration(_ text: String, named name: String, _ work: (String) throws -> Void) throws {
  try inFolder { folder in
    let configuration = "\(folder)/\(name)"
    try Data(text.utf8).write(to: URL(fileURLWithPath: configuration))
    try work(configuration)
  }
}

/// ktfmt's words before the files. It reads an `.editorconfig` only where it is told to, so what it makes of a file is the
/// same wherever that stands.
private func ktfmtWords(options: [String]) throws -> [String] {
  ["java", "-jar", try Jar.ktfmt.fetched(into: jarFolder), "--kotlinlang-style"] + options
}

/// Each Swift target of the package in `package` built with other settings than the standard's, as why: one missing,
/// one under a condition, or one beyond them and not in `settingsBeyondTheStandard`. A target of C alone (no Swift file
/// in its folder) takes no Swift setting, nor does a plugin, which SwiftPM gives none. `systems` are the gate's.
func swiftTargetsOffTheStandard(
  package: String, systems: [GateSystem] = GateSystem.allCases
) throws -> [String] {
  let dump = try Manifest.text(in: package)
  guard let described = try JSONSerialization.jsonObject(with: Data(dump.utf8)) as? [String: Any],
    let targets = described["targets"] as? [[String: Any]]
  else {
    throw Refused(
      "swift package dump-package in \(package) printed no targets: "
        + cutWithoutKeys(dump, to: .firstCharacters(200)).text
    )
  }
  var off: [String] = []
  if let modes = described["swiftLanguageVersions"] as? [String], modes != ["6"] {
    off.append(
      "the package sets swiftLanguageModes [\(modes.joined(separator: ", "))]: delete it, as a tools 6 package "
        + "builds in Swift 6")
  }
  let shared = targetsOfLibraries(described["products"] as? [[String: Any]] ?? [], targets: targets)
  off += try systemsOffTheStandard(
    described["platforms"] as? [[String: Any]] ?? [], targets: targets, package: package,
    gateRunsOnLinuxAlone: systems == [.linux])
  return try off
    + targets.compactMap { target -> String? in
      let name = target["name"] as? String ?? "?"
      let type = target["type"] as? String ?? ""
      guard ["regular", "executable", "test", "macro"].contains(type) else { return nil }
      if try swiftFiles(of: target, package: package).isEmpty { return nil }
      let given = (target["settings"] as? [[String: Any]] ?? []).filter {
        $0["tool"] as? String == "swift"
      }
      let written = try given.map { setting in
        String(
          decoding: try JSONSerialization.data(
            withJSONObject: setting["kind"] ?? [:], options: [.sortedKeys, .withoutEscapingSlashes]),
          as: UTF8.self)
      }
      var why: [String] = []
      let missing = standardSwiftSettings.filter { !written.contains($0) }
      if !missing.isEmpty {
        why.append("lacks \(spelled(missing)): give it swiftSettings: strict")
      }
      if shared.contains(name), !written.contains(explicitSendable) {
        why.append(
          "\(lacksExplicitSendable): give it swiftSettings: strict + "
            + "[\(spelled([explicitSendable]))], and each public type the compiler then names : Sendable, or : ~Sendable "
            + "where it is not to cross threads")
      }
      let beyond = written.filter {
        !standardSwiftSettings.contains($0) && !settingsBeyondTheStandard.contains($0)
      }
      if !beyond.isEmpty {
        why.append(
          "adds \(spelled(beyond)): delete it, as \(spelled(settingsBeyondTheStandard)) alone may be added"
        )
      }
      if given.contains(where: { $0["condition"] != nil }) {
        why.append("gives a setting under .when(…): drop the condition")
      }
      return why.isEmpty ? nil : "target \(name) \(why.joined(separator: "; "))"
    }
}

/// The targets another package may take: those a `.library` product names, and the package's own that these depend on.
/// A macro's types are the compiler's plugin's, which no package takes.
private func targetsOfLibraries(_ products: [[String: Any]], targets: [[String: Any]]) -> Set<
  String
> {
  var left = products.filter { ($0["type"] as? [String: Any])?["library"] != nil }
    .flatMap { $0["targets"] as? [String] ?? [] }
  var reached: Set<String> = []
  while let name = left.popLast() {
    guard let target = targets.first(where: { $0["name"] as? String == name }),
      target["type"] as? String != "macro", reached.insert(name).inserted
    else { continue }
    left += (target["dependencies"] as? [[String: Any]] ?? []).compactMap {
      // [name, condition]
      (($0["byName"] ?? $0["target"]) as? [Any])?.first as? String
    }
  }
  return reached
}

/// The lowest system each may be written for, the first that has Synchronization's Mutex, without which what threads
/// share could not be held to the compiler's check.
let lowestSystems: KeyValuePairs = ["macOS": 15, "iOS": 18]

/// Why a package's `platforms` are off the standard. One not written is the oldest system the toolchain knows, so macOS,
/// which every package is built on, is always written, but where the gate runs on Linux alone, which never builds it there:
/// nothing holds what `platforms` then says of macOS, so one older than the lowest is no fault either; and iOS where a
/// target's Swift is written for it.
private func systemsOffTheStandard(
  _ platforms: [[String: Any]], targets: [[String: Any]], package: String,
  gateRunsOnLinuxAlone: Bool
) throws -> [String] {
  try lowestSystems.compactMap { system, lowest in
    if system == "macOS", gateRunsOnLinuxAlone { return nil }
    let written = platforms.first {
      ($0["platformName"] as? String)?.lowercased() == system.lowercased()
    }
    if let version = written?["version"] as? String {
      return isAtLeast(lowest, version)
        ? nil
        : "the package is for \(system) \(version): write .\(system)(.v\(lowest)) or newer in its place in platforms"
    }
    let fix = "add .\(system)(.v\(lowest)) or newer to its platforms: [ … ]"
    if system == "macOS" { return "the package names no macOS it is for: \(fix)" }
    guard let file = try firstFileForIOS(targets, package: package) else { return nil }
    return "the package names no iOS it is for, and \(file) is written for it: \(fix)"
  }
}

/// The first file of a target that asks whether it is compiled for iOS, or imports what iOS alone has.
private func firstFileForIOS(_ targets: [[String: Any]], package: String) throws -> String? {
  for target in targets
  where ["regular", "executable"].contains(target["type"] as? String ?? "") {
    let files = try swiftFiles(of: target, package: package)
    let isForIOS = try atOnce(files) { file in
      try textOfAll(ofFile: "\(package)/\(file)")
        .split(whereSeparator: \.isNewline).contains {
          $0.contains(/^\s*(?:#(?:if|elseif)\s.*\bos\(iOS\)|(?:\w+\s+)?import\s+UIKit\b)/)
        }
    }
    if let first = zip(files, isForIOS).first(where: \.1) { return first.0 }
  }
  return nil
}

func isAtLeast(_ lowest: Int, _ version: String?) -> Bool {
  (version?.split(separator: ".").first).flatMap { Int($0) }.map { $0 >= lowest } ?? false
}

/// The Swift files of a target, from the package's folder: in its `path`, else in the first of the folders SwiftPM looks
/// in that exists. A target in no folder is refused, as reading it as one of C would let it pass unchecked.
private func swiftFiles(of target: [String: Any], package: String) throws -> [String] {
  let name = target["name"] as? String ?? "?"
  let roots =
    target["type"] as? String == "test"
    ? ["Tests", "Sources", "Source", "src", "srcs"] : ["Sources", "Source", "src", "srcs"]
  let candidates = (target["path"] as? String).map { [$0] } ?? roots.map { "\($0)/\(name)" }
  guard let folder = candidates.first(where: { isFolder("\(package)/\($0)") }) else {
    throw Refused(
      "target \(name) of \(package)/Package.swift is in none of \(candidates.joined(separator: ", ")): give it the "
        + "path its files are in")
  }
  let walk = FileManager.default.enumerator(atPath: "\(package)/\(folder)")
  var found: [String] = []
  while let file = walk?.nextObject() as? String {
    if file.hasSuffix(".swift") { found.append("\(folder)/\(file)") }
  }
  return found.sorted()
}

/// Each suppression a Kotlin file writes that takes away a rule's finding, as `line: what it names`: an `@Suppress`,
/// `@SuppressWarnings` or `@kotlin.Suppress`, of any use-site target (`@file:`, `@get:`), its names on one line or
/// more, given as strings or `names = [...]`. A name the compiler gives a warning of, in capitals (`DEPRECATION`), is
/// the code's to keep, as warnings as errors leaves it; any other (a detekt rule, Android lint's, `unused`) and a name
/// given by a constant are named. Comments are left out.
func suppressions(in text: String) -> [String] {
  let code = withoutComments(text, of: .kotlin)
  guard
    let annotation = try? NSRegularExpression(
      pattern: #"@\[?\s*(?:[a-z]+:)?(?:kotlin\.)?Suppress(?:Warnings)?\s*\("#)
  else { return [] }
  let whole = NSRange(code.startIndex..., in: code)
  return annotation.matches(in: code, range: whole).compactMap { match in
    guard let start = Range(match.range, in: code) else { return nil }
    var depth = 1
    var end = start.upperBound
    while end < code.endIndex, depth > 0 {
      if code[end] == "(" { depth += 1 } else if code[end] == ")" { depth -= 1 }
      end = code.index(after: end)
    }
    let given = code[start.upperBound..<code.index(end, offsetBy: depth == 0 ? -1 : 0)]
    let named = suppressed(given)
    guard !named.isEmpty else { return nil }
    let line = code[..<start.lowerBound].filter { $0 == "\n" }.count + 1
    return "\(line): \(named.joined(separator: ", "))"
  }
}

/// The names `given` suppresses that are no compiler warning's.
private func suppressed(_ given: Substring) -> [String] {
  var named: [String] = []
  var rest = given[...]
  while let open = rest.firstIndex(of: "\"") {
    let outside = rest[..<open].replacingOccurrences(of: "names", with: "")
    if outside.contains(where: { $0.isLetter || $0.isNumber }) {
      named.append(
        "a name given by \(outside.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)))"
      )
    }
    let after = rest.index(after: open)
    let close = rest[after...].firstIndex(of: "\"") ?? rest.endIndex
    let name = String(rest[after..<close])
    if !name.allSatisfy({ $0.isUppercase || $0.isNumber || $0 == "_" }) || name.isEmpty {
      named.append(name)
    }
    rest = close < rest.endIndex ? rest[rest.index(after: close)...] : rest[rest.endIndex...]
  }
  let tail = rest.replacingOccurrences(of: "names", with: "")
  if tail.contains(where: { $0.isLetter || $0.isNumber }) {
    named.append(
      "a name given by \(tail.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)))"
    )
  }
  return named
}
