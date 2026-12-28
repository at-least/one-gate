import Foundation

/// The version every script is checked for: Debian 13's, the oldest that runs them; a Mac's is newer.
private let pythonVersion = "3.13"

/// The suffixes of Python's files, which a file's name has in any case.
let pythonSuffixes = [".py", ".pyi", ".pyw"]

func isPython(_ path: String) -> Bool {
  pythonSuffixes.contains { path.lowercased().hasSuffix($0) }
}

/// Every stable rule of ruff's on, and off only what is said here.
private let ruffConfiguration = """
  target-version = "py\(pythonVersion.replacingOccurrences(of: ".", with: ""))"
  line-length = 120

  [lint]
  select = ["ALL"]
  ignore = [
    # basedpyright reports the same, or more of it
    "ANN", "ARG", "SLF",
    # the layout's, which ruff format decides
    "COM812", "COM819", "D206", "D300", "E1", "E501", "ISC002", "Q", "W191",
    # a doc comment's shape and a license line
    "CPY", "D",
    # how long or branched a function is, a bare number, a flag given by position
    "C901", "FBT", "PLR09", "PLR2004",
    # a script prints, asserts, has no package around it, and keeps a note of what is to be done
    "FIX", "INP001", "S101", "T20", "TD",
    # Chinese text's own punctuation, taken for a mistyped Latin one
    "RUF001", "RUF002", "RUF003",
    # what it suspects for being there, whatever is done about it: a program started or become, a URL opened, a random
    # number
    "S310", "S311", "S404", "S603", "S606", "S607",
    # an f-string of SQL, a constant table's name too, which no other form but a dodge writes
    "S608",
    # prose with a code-like line, taken for code left in a comment
    "ERA001",
    # where a raise's message and a return of a try stand
    "EM", "TRY003", "TRY300", "TRY301",
    # an import in a function is there for what it costs: a model loaded at its first use, a package one system alone has
    "PLC0415",
    # pytest's way for a test of unittest's
    "PT009", "PT027",
  ]
  """

/// basedpyright's checks, every one on (`all`) but those named here.
private let pyrightChecksLeftOut = [
  // ruff reports the same and rewrites it
  "reportUnusedImport", "reportUnusedVariable", "reportDeprecated",
  // a result nobody reads (`list.pop()`) is seldom a fault, and one of a coroutine has a check of its own
  "reportUnusedCallResult",
  // a long message is written over lines; two strings on one line are ruff's to find
  "reportImplicitStringConcatenation",
  // the type is inferred, and an unknown one is reported
  "reportUnannotatedClassAttribute",
]

func pythonWrittenByHand(
  repository: String, frozen: Set<String>,
  whereNotRead: (NotRead) throws -> Void = { throw $0 }
) throws -> [String] {
  try scripts(
    endingIn: pythonSuffixes, runBy: ["python"], repository: repository, frozen: frozen,
    whereNotRead: whereNotRead)
}

/// Refuses Python that turns a check off in its file, that is not laid out as ruff does, that ruff reports, or that
/// basedpyright does.
func refusePythonOffTheStandard(repository: String, frozen: Set<String>) throws {
  let written = try pythonWrittenByHand(repository: repository, frozen: frozen)
  if written.isEmpty { return }
  let python = try written.filter { try textInUTF8(ofFile: "\(repository)/\($0)") != nil }
  try refuseTogether([
    {
      let unread = written.filter { !python.contains($0) }
      if !unread.isEmpty {
        throw Refused(
          "\(unread.joined(separator: " ")) is no text in UTF-8, and was checked for nothing else: write it in UTF-8"
        )
      }
    },
    { try refuseExceptionsInPython(python, repository: repository) },
    { try refuseWhatRuffReports(python, repository: repository) },
    { try refuseWhatBasedpyrightReports(python, repository: repository) },
  ])
}

private func refuseExceptionsInPython(_ python: [String], repository: String) throws {
  let directive =
    /#\s*(?:noqa|type:\s*ignore|(?:based)?pyright:|ruff:|flake8:|fmt:|yapf:|isort:|mypy:|pylint:|ty:|pyrefly:)/
  let excepted = try python.flatMap {
    try lines(matching: directive, inFile: $0, repository: repository)
  }
  let unchecked = try python.flatMap {
    try lines(
      matching: /no_type_check|not\s+(?:typing\.)?TYPE_CHECKING/, inFile: $0, repository: repository
    )
  }
  if !unchecked.isEmpty {
    throw Refused(
      "\((unchecked + excepted).joined(separator: "\n"))\nthe standard takes no exception written in a file, and no code "
        + "kept from the type checker: delete each above and mend what is then reported")
  }
  if !excepted.isEmpty {
    throw Refused(
      "\(excepted.joined(separator: "\n"))\nthe standard takes no exception written in a file: delete each comment above "
        + "and mend what ruff or basedpyright then reports; a rule that fights the design is OneGate's configuration to "
        + "change")
  }
}

private struct FindingOfRuff: Decodable {
  struct Place: Decodable { let row: Int }
  struct Fix: Decodable { let message: String? }
  /// From the repository's root, as `findingsOfRuff` gives it.
  var filename: String
  let location: Place
  let code: String?
  let message: String
  let fix: Fix?
}

/// What ruff, which the words `started` start, finds in `files` as its `options` have it look: it runs in the repository,
/// where it tells a module of the repository from an installed one by what stands there, and writes nothing.
private func findingsOfRuff(
  _ started: [String], _ options: [String], configuration: String, in files: [String],
  of repository: String
) throws -> [FindingOfRuff] {
  let root = try answer(["pwd", "-P"], in: repository).trimmingCharacters(in: .newlines)
  let words =
    started + ["check", "--config", configuration, "--no-cache", "--quiet", "--output-format=json"]
    + options
  return try portions(of: files.map(asAPath), after: words).flatMap { some in
    let (end, output, errors) = try attempt(
      words + some, in: repository, stoppingAfter: programTimeBound)
    try refuseARunThatDidNotRead(
      "ruff", (end, errors), files: some.count, openAtOnce: try openFilesAllowed())
    guard
      let findings = try? JSONDecoder().decode([FindingOfRuff].self, from: Data(output.utf8)),
      end == .exited(findings.isEmpty ? 0 : 1)
    else {
      throw Refused(
        "\(output)\n\(errors)\nruff ended with \(end.whatHappened) and no finding it reports as JSON"
      )
    }
    return findings.map { finding in
      var finding = finding
      if finding.filename.hasPrefix("\(root)/") {
        finding.filename = String(finding.filename.dropFirst(root.count + 1))
      }
      return finding
    }
  }
}

func refuseWhatRuffReports(_ python: [String], repository: String) throws {
  if python.isEmpty { return }
  try withConfiguration(ruffConfiguration, named: "ruff.toml") { configuration in
    let started = withoutVariables(startingWith: "RUFF_") + [try PinnedTool.ruff.fetched()]
    var said = try findingsOfRuff(
      started, ["--ignore-noqa"], configuration: configuration, in: python, of: repository
    ).map { finding in
      "\(finding.filename):\(finding.location.row): \(finding.message) [\(finding.code ?? "syntax")]"
        + (finding.fix?.message.map { "\n  fix: \($0)" } ?? "")
    }.sorted()
    if !said.isEmpty {
      said.append(
        "ruff reports the above; one-gate format sorts the imports (I001), and each other rule is explained at "
          + "https://docs.astral.sh/ruff/rules/<rule>")
    }
    do {
      let (laidOut, changed) = try attemptLayout(
        by: "ruff",
        started + [
          "format", "--check", "--quiet", "--color=never", "--output-format=concise", "--config",
          configuration, "--no-cache",
        ], on: python, in: repository)
      switch laidOut {
      case .exited(0): break
      case .exited(1):
        said.append(
          "\(changed)\nruff would change the layout of the files above: one-gate format rewrites it"
        )
      default:
        said.append("\(changed)\nruff cannot read a file above: mend it there")
      }
    } catch let refused as Refused {
      // beside its findings, which stand though this run did not read each file
      said.append(refused.description)
    }
    if !said.isEmpty { throw Refused(said.joined(separator: "\n")) }
  }
}

/// basedpyright reads each file with the packages of the nearest folder above it that holds a pyproject.toml, and with
/// none but Python's own where none does, so that what it finds is the same on every machine. It reads a copy of the
/// Python git lists, as a module git ignores is in no other checkout.
private func refuseWhatBasedpyrightReports(_ python: [String], repository: String) throws {
  let root = try answer(["pwd", "-P"], in: repository).trimmingCharacters(in: .newlines)
  let projects = Set(try files(named: "pyproject.toml", repository: repository).map(folderHolding))
  let locks = Set(try files(named: "uv.lock", repository: repository).map(folderHolding))
  let byProject = Dictionary(grouping: python) { nearest(of: projects, from: folderHolding($0)) }
  var said: [String] = []
  // a lock's packages are installed, or refused, once for all the projects that share it
  var locksInstalled: [String: Bool] = [:]
  try inFolder { scratch in
    // as the paths of its findings start: every link followed, macOS's /private too
    let scratch = try answer(["pwd", "-P"], in: scratch).trimmingCharacters(in: .newlines)
    let copy = "\(scratch)/files"
    try FileManager.default.createDirectory(atPath: copy, withIntermediateDirectories: true)
    let modules = try files(under: ["."], endingIn: "", repository: repository).filter(isPython)
    // a secret of git-crypt's is copied nowhere
    let secrets = try secretsOfGitCrypt(among: modules, repository: repository)
    for file in Set(modules + python).subtracting(secrets) {
      let to = URL(fileURLWithPath: "\(copy)/\(file)")
      try FileManager.default.createDirectory(
        at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
      try bytes(ofFile: "\(root)/\(file)").write(to: to)
    }
    for (project, files) in byProject.sorted(by: { ($0.key ?? "") < ($1.key ?? "") }) {
      var environment: String?
      var workspace: [String] = []
      if let project {
        guard let lock = nearest(of: locks, from: project) else {
          let place = project.isEmpty ? "the repository's root" : project
          said.append(
            "\(project.isEmpty ? "" : "\(project)/")pyproject.toml has no uv.lock beside it or above, so which packages it "
              + "means is not written: run uv lock in \(place) and commit it")
          continue
        }
        if locksInstalled[lock] == nil {
          do {
            try installPythonPackages(ofLockIn: lock, repository: repository)
            locksInstalled[lock] = true
          } catch {
            try refuseIfInterrupted()
            said.append("\(error)")
            locksInstalled[lock] = false
          }
        }
        if locksInstalled[lock] == false { continue }
        environment = lock.isEmpty ? root : "\(root)/\(lock)"
        workspace = projects.filter { nearest(of: locks, from: $0) == lock }.sorted()
      }
      said += try basedpyright(
        files, project: project, workspace: workspace, environment: environment, copy: copy,
        scratch: scratch)
    }
  }
  if !said.isEmpty {
    throw Refused("\(said.sorted().joined(separator: "\n"))\nbasedpyright reports the above")
  }
}

private func files(named name: String, repository: String) throws -> [String] {
  try files(under: ["."], endingIn: name, repository: repository)
    .filter { $0.split(separator: "/").last.map(String.init) == name }
}

/// The one of `folders` that is `folder`, a path from the repository's root, "" the root, or else the nearest above it.
private func nearest(of folders: Set<String>, from folder: String) -> String? {
  var folder = folder
  while !folders.contains(folder) {
    if folder.isEmpty { return nil }
    folder = folderHolding(folder)
  }
  return folder
}

private func basedpyright(
  _ files: [String], project: String?, workspace: [String], environment: String?, copy: String,
  scratch: String
) throws -> [String] {
  struct Report: Decodable {
    struct Finding: Decodable {
      struct Range: Decodable { let start: Place }
      struct Place: Decodable { let line: Int }
      let file: String
      let message: String
      let rule: String?
      let range: Range?
    }
    struct Summary: Decodable { let filesAnalyzed: Int }
    let generalDiagnostics: [Finding]
    let summary: Summary
  }
  func inCopy(_ folder: String) -> String { folder.isEmpty ? copy : "\(copy)/\(folder)" }
  let top = inCopy(project ?? "")
  // the project's own first, and a workspace's others, which are not installed
  let modules = ([project ?? ""] + workspace.filter { $0 != project }).map(inCopy)
    .flatMap { [$0, "\($0)/src"] }
  // an environment that holds no package, as the machine's own python would give its
  let none = "\(scratch)/none/lib/python\(pythonVersion)/site-packages"
  try FileManager.default.createDirectory(atPath: none, withIntermediateDirectories: true)
  try Data("version = \(pythonVersion)\n".utf8).write(
    to: URL(fileURLWithPath: "\(scratch)/none/pyvenv.cfg"))
  // Python finds a script's neighbours in the script's folder, the deepest folder named first as the first that holds
  // the file is taken
  let folders = Set(files.map { inCopy(folderHolding($0)) })
    .sorted { ($0.count, $0) > ($1.count, $1) }
  var configuration: [String: Any] = [
    "typeCheckingMode": "all", "pythonVersion": pythonVersion, "enableTypeIgnoreComments": false,
    "include": files.map { "\(copy)/\($0)" }, "exclude": [String](),
    "venvPath": environment ?? scratch, "venv": environment == nil ? "none" : ".venv",
    "stubPath": "\(top)/typings",
    "executionEnvironments": folders.map { ["root": $0, "extraPaths": modules] },
  ]
  for check in pyrightChecksLeftOut { configuration[check] = "none" }
  let file = "\(scratch)/pyrightconfig.json"
  try JSONSerialization.data(withJSONObject: configuration).write(to: URL(fileURLWithPath: file))
  let (end, output, errors) = try attempt(
    [
      "node", try PinnedTool.basedpyright.fetched(), "--project", file, "--outputjson",
      "--warnings",
    ], in: scratch)
  guard let start = output.firstIndex(of: "{"),
    let report = try? JSONDecoder().decode(Report.self, from: Data(output[start...].utf8)),
    !report.generalDiagnostics.isEmpty || end == .exited(0)
  else {
    throw Refused(
      "\(output)\n\(errors)\nbasedpyright ended with \(end.whatHappened) and no finding it reports as JSON"
    )
  }
  guard report.summary.filesAnalyzed >= files.count else {
    throw Refused(
      "basedpyright read \(report.summary.filesAnalyzed) of the \(files.count) files it was given, so some were not "
        + "checked\n\(files.joined(separator: "\n"))")
  }
  // a package of another system's has its types in typings/ alone
  let written = try packagesWithTypes(inTypingsOf: top)
  let findings = report.generalDiagnostics.filter { finding in
    guard finding.rule == "reportMissingModuleSource" else { return true }
    let name = finding.message.split(separator: "\"").dropFirst().first?.split(separator: ".").first
    return !written.contains(name.map(String.init) ?? "")
  }
  // a type nobody wrote makes every use of the value unknown too, so those are said once their cause is mended
  let causes = findings.filter { !($0.rule ?? "").hasPrefix("reportUnknown") }
  let isCaused = causes.contains { causesOfTheUnknown.contains($0.rule ?? "") }
  let left = isCaused ? findings.count - causes.count : 0
  let said = isCaused ? causes : findings
  let untold =
    left == 0
    ? []
    : [
      "\(project.map { $0.isEmpty ? "." : $0 } ?? "."): \(left) findings of an unknown type (reportUnknown…) are not listed, "
        + "as most come from the types missing above: they are, once those are written"
    ]
  return said.map { finding in
    let name =
      finding.file.hasPrefix("\(copy)/")
      ? String(finding.file.dropFirst(copy.count + 1)) : finding.file
    let message = finding.message.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    return
      "\(name):\((finding.range?.start.line ?? -1) + 1): \(message) [\(finding.rule ?? "syntax")]"
      + (finding.rule.flatMap { pyrightFixes[$0] }.map { "\n  fix: \($0)" } ?? "")
  } + untold
}

/// The packages whose types a project wrote in its folder `typings`, none where it has no such folder. One that is not read is
/// an error, as with no names each of those packages would be told as one that lacks its source.
func packagesWithTypes(inTypingsOf project: String) throws(NotRead) -> Set<String> {
  Set(
    (try namesIfThere(inFolder: "\(project)/typings") ?? []).map {
      $0.hasSuffix(".pyi") ? String($0.dropLast(4)) : $0
    })
}

private let causesOfTheUnknown = [
  "reportAny", "reportMissingImports", "reportMissingModuleSource", "reportMissingParameterType",
  "reportMissingTypeArgument", "reportMissingTypeStubs",
]

/// What mends a finding whose message does not say it.
private let pyrightFixes = [
  "reportMissingImports":
    "a package is named in the pyproject.toml above the file (uv add <package>, and an extra's in its dev group too, "
    + "uv add --dev <package>), or, for one of another system's, its types are written in typings/ beside it; a file of the repository is imported "
    + "by its path from the script's folder or the pyproject.toml's",
  "reportMissingModuleSource":
    "name the package in the pyproject.toml above the file: uv add <package>",
  "reportMissingTypeStubs":
    "the package has no types: write those of the names used in typings/<package>/__init__.pyi beside the pyproject.toml",
  "reportAny":
    "say the type where the value comes in, once: data = cast(\"dict[str, int]\", json.loads(text)), cast from typing",
  "reportMissingParameterType": "write the parameter's type",
  "reportMissingTypeArgument": "write what it holds: dict[str, int], not dict",
  "reportUnknownParameterType": "write the parameter's type, whole: dict[str, int], not dict",
  "reportImplicitOverride": "@override, from typing, on the line above",
]

/// The packages of uv.lock in the .venv beside it, which is never replaced when it is there: one that is not what the
/// lock names is refused, and `uv sync` is the writer's to run. The projects themselves are left out, as building one
/// writes into its folder, and their files are read as they are.
private func installPythonPackages(ofLockIn lock: String, repository: String) throws {
  let folder = lock.isEmpty ? repository : "\(repository)/\(lock)"
  let named = lock.isEmpty ? "" : "\(lock)/"
  let place = lock.isEmpty ? "the repository's root" : lock
  let uv = withoutVariables(
    startingWith: "UV_", but: ["UV_CACHE_DIR", "UV_PYTHON_INSTALL_DIR", "UV_OFFLINE"])
  // an environment of the shell's is not the project's
  let environment = ProgramEnvironment.ofThisProcess(adding: ["VIRTUAL_ENV": ""])
  // extras are alternatives a user picks from, and may exclude each other
  let sync = ["uv", "sync", "--locked", "--all-packages", "--all-groups", "--no-install-workspace"]
  // packages beside the lock's are the writer's, an extra's or the project itself
  func check() throws -> (end: End, log: String) {
    try attemptInOneLog(
      uv + sync + ["--inexact", "--check"], in: folder, environment: environment)
  }
  try installingOneAtATime(
    in: repository, say: say,
    isWhole: {
      try FileManager.default.fileExists(atPath: "\(folder)/.venv") && check().end == .exited(0)
    },
    lookAndInstall: {
      if FileManager.default.fileExists(atPath: "\(folder)/.venv") {
        let (end, output) = try check()
        if end == .exited(0) { return }
        let install = "\(sync.joined(separator: " ")) --inexact in \(place)"
        // uv sync says the same of a lock to make again and of a package that is not there
        let (lockEnd, lockSaid) = try attemptInOneLog(
          uv + ["uv", "lock", "--check"], in: folder, environment: environment)
        switch lockEnd {
        case .exited(0):
          throw Refused(
            "\(output)\n\(named).venv lacks what \(named)uv.lock names, which is what its pyproject.toml asks for: run "
              + install)
        case .exited(1):
          throw Refused(
            "\(lockSaid)\n\(named)uv.lock is not what its pyproject.toml asks for: run uv lock and then \(install)"
          )
        default:
          throw Refused(
            "\(lockSaid)\nwhether \(named).venv is what \(named)uv.lock names is not known, as uv lock --check ended with "
              + "\(lockEnd.whatHappened): mend what uv says above, in \(place)")
        }
      }
      guard
        try attemptInOneLog(git(["check-ignore", "--quiet", ".venv/a"]), in: folder).end
          == .exited(0)
      else {
        throw Refused(
          "\(named).venv is not in .gitignore: add .venv/ there, as the gate installs the packages whose types it reads"
        )
      }
      try installingWhole("\(folder)/.venv", named: "\(named).venv", say: say) {
        try passing(
          uv + sync, in: folder, environment: environment,
          fix: "the packages of \(named)uv.lock were not installed, for what uv says above")
      }
      say(
        .passed(
          "gate: installed \(named).venv, which was not there, from its uv.lock, the repository's own projects left out"
        ))
    })
}

/// Sorts the imports of those files and lays them out, by ruff. It tells a module of the repository from an installed one
/// by what stands in the folder it runs in, so it is asked there, where `one-gate test` runs it too, which files are to be
/// sorted, and is given those alone by their standard input: it writes nothing then, and prints what it made of the file.
/// The layout hangs on nothing beside a file, so one run lays out every copy.
func layOutPython(_ files: [String], repository: String) throws {
  try layOutCopies(of: files, in: repository, by: "ruff") { copies in
    let started = withoutVariables(startingWith: "RUFF_") + [try PinnedTool.ruff.fetched()]
    let openAtOnce = try openFilesAllowed()
    var laidOut: [String] = []
    var said: [String] = []
    var leftUnsorted: [String] = []
    try withConfiguration(ruffConfiguration, named: "ruff.toml") { configuration in
      let (toBeSorted, withoutAFix) = try filesNotSorted(
        files, started, configuration: configuration, of: repository, openAtOnce: openAtOnce)
      let refusals = try atOnce(toBeSorted) { file in
        try refusalToSort(
          file, started, configuration: configuration, copy: "\(copies)/\(file)", in: repository,
          openAtOnce: openAtOnce)
      }
      said = refusals.compactMap(\.self)
      let notSorted = Set(zip(toBeSorted, refusals).filter { $1 != nil }.map(\.0))
      let sorted = files.filter { !notSorted.contains($0) }
      // told to be quiet, it says nothing of a file it cannot read
      let run = try attemptLayout(
        by: "ruff",
        started + ["format", "--color=never", "--config", configuration, "--no-cache"],
        on: sorted, in: copies)
      if run.end == .exited(0) {
        laidOut = sorted
      } else {
        said.append("\(run.text)\nruff ended with \(run.end.whatHappened)")
        let named = filesNamed(by: run.text, among: sorted)
        let leftOut = Set(named.joined())
        laidOut = sorted.filter { !leftOut.contains($0) }
        said += Set(named.filter { $0.count > 1 }).map {
          "\($0.joined(separator: ", ")): what ruff says above fits each of these files, so none of them was laid out"
        }.sorted()
      }
      leftUnsorted = withoutAFix.filter(laidOut.contains)
    }
    var refusals: [String] = []
    if !said.isEmpty {
      refusals.append(
        "\(said.joined(separator: "\n"))\n"
          + (laidOut.isEmpty
            ? "no Python file was laid out: mend what ruff says above"
            : "ruff laid out the other files: mend those above"))
    }
    if !leftUnsorted.isEmpty {
      refusals.append(
        "\(leftUnsorted.joined(separator: "\n"))\nruff found imports in each file above that are not sorted and that it cannot "
          + "sort, as they shared a line with another statement or ended in a \\. The file is laid out, which gives each "
          + "statement a line of its own: run one-gate format again, which sorts them there")
    }
    return LayoutOfCopies(
      files: laidOut,
      refused: refusals.isEmpty ? nil : Refused(refusals.joined(separator: "\n\n")))
  }
}

/// The files whose copies `ruff format`, which ended with `said`, did not lay out, by each of its errors: it names each
/// one in an error of its own. An error fits several where the name of one goes on as the error of another does (`a:3`
/// beside line 3 of `a`): which of them it did not lay out is not told, so all are answered. Where an error names none,
/// or there is none, any may be cut short, and all of `files` are answered, each by itself.
private func filesNamed(by said: String, among files: [String]) -> [[String]] {
  var named: [[String]] = []
  // the name is looked for in all that follows, as it may hold a line feed
  for start in said.ranges(of: "error: Failed to ").map(\.upperBound)
    + (said.contains(/(?m)^error: (?!Failed to )/) ? [said.endIndex] : [])
  {
    let rest = said[start...].drop { $0 != " " }.dropFirst()
    let its = files.filter { rest.hasPrefix("\($0):") }
    if its.isEmpty { return files.map { [$0] } }
    named.append(its)
  }
  return named.isEmpty ? files.map { [$0] } : named
}

/// Those of `files` in which ruff finds imports not sorted: the ones where it can sort some, and the ones where it has no
/// fix for some, a file that holds both among each. One it cannot parse, or that is no UTF-8, is told by its layout, and
/// one that was taken away meanwhile by the look before it is written.
private func filesNotSorted(
  _ files: [String], _ started: [String], configuration: String, of repository: String,
  openAtOnce: rlim_t
) throws -> (toBeSorted: [String], withoutAFix: [String]) {
  // of a file it cannot open it says nothing where it is asked of the imports alone
  let findings = try findingsOfRuff(
    started, ["--select", "I,E902"], configuration: configuration, in: files, of: repository)
  let unread = findings.filter { finding in
    finding.code == "E902"
      && FileManager.default.fileExists(atPath: "\(repository)/\(finding.filename)")
  }
  try refuseARunThatDidNotRead(
    "ruff",
    (.exited(1), unread.map { "\($0.filename): io: \($0.message)" }.joined(separator: "\n")),
    files: files.count, openAtOnce: openAtOnce)
  let unsorted = findings.filter { $0.code == "I001" }
  let toBeSorted = Set(unsorted.filter { $0.fix != nil }.map(\.filename))
  let withoutAFix = Set(unsorted.filter { $0.fix == nil }.map(\.filename))
  return (files.filter(toBeSorted.contains), files.filter(withoutAFix.contains))
}

/// Sorts the imports of `copy`, of `file`, by ruff, which the words `started` start, and answers what it says where it
/// cannot.
private func refusalToSort(
  _ file: String, _ started: [String], configuration: String, copy: String, in repository: String,
  openAtOnce: rlim_t
) throws -> String? {
  // ruff prints a last line with no end as it exits, and exits with 0 where it could not: the layout ends that line too
  var text = try bytes(ofFile: copy)
  if let last = text.last, last != UInt8(ascii: "\n") {
    text.append(UInt8(ascii: "\n"))
    try text.write(to: URL(fileURLWithPath: copy))
  }
  return try inFolder { scratch in
    let (printed, errors) = ("\(scratch)/printed", "\(scratch)/errors")
    let whole =
      started + [
        "check", "--select", "I", "--fix", "--config", configuration, "--no-cache",
        "--stdin-filename=\(file)", "-",
      ]
    let end = try Running(
      whole, in: repository, input: copy, output: .file(printed), errors: .file(errors)
    ).wait(stoppingAfter: programTimeBound)
    let said = try OneGate.printed(by: whole, to: errors, whichEndedWith: end)
    try refuseARunThatDidNotRead(
      "ruff on \(file)", (end, said), files: 1, openAtOnce: openAtOnce)
    // with 1 it has printed the file with what it could mend, and the rest is told of the file already
    guard end == .exited(0) || end == .exited(1) else {
      return [said, "ruff on \(file) ended with \(end.whatHappened)"].filter { !$0.isEmpty }
        .joined(separator: "\n")
    }
    try FileManager.default.removeItem(atPath: copy)
    try FileManager.default.moveItem(atPath: printed, toPath: copy)
    return nil
  }
}

/// The tables of a pyproject.toml, a setup.cfg or a tox.ini that configure a tool OneGate holds the configuration of, or
/// one beside it.
func refusePythonToolsConfigured(repository: String) throws {
  // no \b after the name, as Swift's takes ruff.lint for one word
  let table =
    /^\s*\[+\s*tool\.(?:ruff|black|isort|flake8|pylint|mypy|pyright|basedpyright|ty|pyrefly|yapf)[.\]\s]/
  let section = /^\s*\[(?:flake8|mypy|isort|pylint|pycodestyle|yapf)[\]\-.:]/
  let found =
    try files(named: "pyproject.toml", repository: repository).flatMap {
      try lines(matching: table, inFile: $0, repository: repository)
    }
    + (files(named: "setup.cfg", repository: repository)
    + files(named: "tox.ini", repository: repository)).flatMap {
      try lines(matching: section, inFile: $0, repository: repository)
    }
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\nOneGate holds the one configuration of every repository: delete the tables above"
    )
  }
}
