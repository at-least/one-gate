import Foundation

/// The package that makes of a component what tsc reads, by the name a tsconfig.json gives it.
private let contentMapper = "@sveltejs/ts-content-mapper"

/// What a tsconfig.json whose program holds a component writes beside its compilerOptions.
let contentMappersOfComponents = "\"contentMappers\": [{ \"package\": \"\(contentMapper)\" }]"

/// The Svelte components written by hand.
func componentsWrittenByHand(repository: String, frozen: Set<String>) throws -> [String] {
  try filesWrittenByHand(endingIn: [".svelte"], repository: repository, frozen: frozen)
}

/// A tsconfig.json with what tsc is given to read it, whatever it is asked.
struct ProjectOfTsc {
  /// Its path in the repository.
  let name: String
  let words: [String]
  let environment: ProgramEnvironment
  /// Of a repository with components alone.
  let ofComponents: ProjectOfComponents?
}

/// What reads the components of a tsconfig.json's program.
struct ProjectOfComponents {
  /// OneGate's own tsconfig.json, which extends the repository's.
  let configuration: String
  let svelteConfiguration: String
  /// The folder that has the packages of OneGate's lock.
  let tools: String
  /// Whether a node_modules at or above the tsconfig.json has `svelte`.
  let hasSvelte: Bool
  /// The packages of the contentMappers that tsc has of the repository's tsconfig.json, one it extends asked too, nil
  /// where none is written.
  let mappers: [String]?
  /// The repository's tsconfig.json.
  let written: WrittenConfiguration
}

/// Gives `work` each tsconfig.json as tsc reads it: by itself where the repository has no component written by hand and no
/// tsconfig.json with contentMappers, which one of generated components alone has too. Where it has one, tsc reads a
/// tsconfig.json of OneGate's that extends it, in a folder of this run's own, as what reads a component is looked for from
/// the folder of the tsconfig.json: the content mapper and TypeScript are found there as OneGate's, `svelte` and every
/// other package as the repository's, and in place of its vite.config.ts and svelte.config.js, which would be run, a
/// configuration that sets nothing. So of a repository's packages `svelte` alone runs, with those it needs itself.
func withProjectsOfTsc(
  _ projects: [String], components: [String], repository: String,
  _ work: ([ProjectOfTsc]) throws -> Void
) throws {
  let root = try whereItStands(repository)
  // one that cannot be read is tsc's to tell where nothing else is asked of it
  let hasMappers = projects.contains { project in
    (try? WrittenConfiguration(project, root: root))?.last("contentMappers") != nil
  }
  if components.isEmpty, !hasMappers {
    try work(
      projects.map {
        ProjectOfTsc(
          name: $0, words: ["--project", $0], environment: .ofThisProcess(), ofComponents: nil)
      })
    return
  }
  let written = try projects.map { project in
    let written = try WrittenConfiguration(project, root: root)
    return (
      project: project, itself: written, mappers: try mappers(of: written, in: project, root: root)
    )
  }
  let tools = try svelteCheckFetched()
  try refuseASvelteOfAnotherThanTheRegistry(lookedForFrom: projects.map(folderHolding), root: root)
  // tsc has the types of svelte that stand nearest to the file that imports it
  let importing =
    try projects + components + files(under: ["."], endingIn: ".svelte", repository: root)
  try takeOutTheDeclarationOfEveryComponent(
    ofEachSvelteAbove: importing.map(folderHolding), root: root)
  try inFolder { folder in
    let scratch = try whereItStands(folder)
    // the one of a folder above a tsconfig.json is read in place of every other
    let svelteConfiguration = "\(scratch)/svelte.config.mjs"
    try Data("export default {};\n".utf8).write(to: URL(fileURLWithPath: svelteConfiguration))
    try work(
      written.enumerated().map { number, written in
        try projectOfComponents(
          written.project, writing: written.itself, mappers: written.mappers,
          in: "\(scratch)/\(number)",
          svelteConfiguration: svelteConfiguration,
          tools: tools, root: root)
      })
  }
}

/// The path of a folder with every link followed, macOS's /private too, as tsc tells a file by its path from the folder it
/// runs in.
func whereItStands(_ folder: String) throws -> String {
  try answer(["pwd", "-P"], in: folder).trimmingCharacters(in: .newlines)
}

private func projectOfComponents(
  _ project: String, writing itself: WrittenConfiguration, mappers: [String]?, in folder: String,
  svelteConfiguration: String, tools: String, root: String
) throws -> ProjectOfTsc {
  let ofProject = folderHolding(project)
  let packages = "\(folder)/node_modules"
  try FileManager.default.createDirectory(atPath: packages, withIntermediateDirectories: true)
  for ours in ["typescript", contentMapper] { try link("\(tools)/\(ours)", as: ours, in: packages) }
  var above = ofProject
  while true {
    try linkEach(
      of: above.isEmpty ? "\(root)/node_modules" : "\(root)/\(above)/node_modules", in: packages)
    if above.isEmpty { break }
    above = folderHolding(above)
  }
  let svelte = "\(packages)/svelte"
  let hasSvelte = FileManager.default.fileExists(atPath: "\(svelte)/package.json")
  // beside the folder, as a tsconfig.json with no include takes what stands below it
  let findsSvelte = "\(folder)-finds-svelte.cjs"
  try Data(programThatFinds(svelte: hasSvelte ? svelte : nil).utf8).write(
    to: URL(fileURLWithPath: findsSvelte))
  let configuration = "\(folder)/tsconfig.json"
  let folderOfProject = ofProject.isEmpty ? root : "\(root)/\(ofProject)"
  var written = itself.whatNamesItsFolder(folderOfProject)
  written["extends"] = "\(root)/\(project)"
  written["contentMappers"] = [["package": contentMapper]]
  func write() throws {
    try JSONSerialization.data(withJSONObject: written).write(
      to: URL(fileURLWithPath: configuration))
  }
  try write()
  let (end, shown, _) = try attempt(
    [try PinnedTool.tsc.fetched(), "--project", configuration, "--showConfig"], in: root)
  if end != .exited(0), shown.contains("error TS18003:") {
    if let (names, file) = itself.last("include") ?? itself.last("files") {
      let writer = pathInTheRepository(file, root: root)
      throw Refused(
        "\(project): no file is found by its include, \(names)\(writer == project ? "" : " in \(writer)"), so its program "
          + "holds none: have it name a folder that holds one (\"src\" and not \"src/**/*.ts\", which takes no component)"
      )
    }
    // one that writes neither takes what is below its own folder, which here is not the repository's
    written["include"] = ["\(folderOfProject)/**/*"]
    try write()
  }
  return ProjectOfTsc(
    name: project, words: ["--project", configuration, "--runExternalCode"],
    environment: environmentOfComponents([
      "NODE_OPTIONS": nodeOptions(loading: findsSvelte),
      // tsc takes the folder it runs in from this one, which may be a link's
      "PWD": root,
      "SVELTE_CONTENT_MAPPER_TYPESCRIPT": "\(tools)/typescript",
      "SVELTE_TS_CONTENT_MAPPER_CONFIG": svelteConfiguration,
      // as svelte-check has it: a component that cannot be read is an error, and not read in part
      "SVELTE_TS_CONTENT_MAPPER_EMIT_ON_TEMPLATE_ERROR": "false",
    ]),
    ofComponents: ProjectOfComponents(
      configuration: configuration, svelteConfiguration: svelteConfiguration, tools: tools,
      hasSvelte: hasSvelte, mappers: mappers, written: itself))
}

private let svelteTypes = "node_modules/svelte/types/index.d.ts"

/// svelte's own types declare every `*.svelte`, there or not, as a component of no known props. svelte-check blanks that
/// declaration in node_modules as it runs, its lines kept; tsc runs before it, and would find an import of a component
/// that is not there right at the first run and wrong at the next. So it is blanked before both, in the same way.
private func takeOutTheDeclarationOfEveryComponent(
  ofEachSvelteAbove folders: [String], root: String
) throws {
  let above = folders.reduce(into: Set([""])) { above, folder in
    var folder = folder
    while !folder.isEmpty, above.insert(folder).inserted { folder = folderHolding(folder) }
  }
  for folder in above.sorted() {
    let file = folder.isEmpty ? svelteTypes : "\(folder)/\(svelteTypes)"
    let place = "\(root)/\(file)"
    guard let text = try textIfThere(ofFile: place) else { continue }
    let blanked = text.replacing(/declare module (['"])\*\.svelte\1 \{[\s\S]*?\n\}/) { found in
      String(found.output.0.map { $0.isNewline ? $0 : " " })
    }
    if blanked.contains(/declare\s+module\s*['"]\*\.svelte['"]/) {
      throw Refused(
        "\(file) declares every *.svelte, there or not, in other words than those one-gate takes out, so an import of a "
          + "component that is not there would pass: run npm ci, and where it is npm's own file, take the svelte of "
          + "another version")
    }
    if blanked == text { continue }
    let new = "\(folderHolding(place))/\(beginningOfANewFile)\(UUID().uuidString)"
    do {
      let mode = try attributesIfThere(at: place)?[.posixPermissions]
      try makeFile(new, holding: Data(blanked.utf8))
      try FileManager.default.setAttributes(
        mode.map { [.posixPermissions: $0] } ?? [:], ofItemAtPath: new)
      if unsafe rename(new, place) != 0 { throw Refused(systemsWords()) }
    } catch {
      // one that was never made is not there to remove
      try? FileManager.default.removeItem(atPath: new)
      throw Refused(
        "\(file) cannot be written: \(systemsWords(of: error)): it declares every *.svelte, there or not, and one-gate "
          + "takes that out, as svelte-check does: let this user write in its folder")
    }
    say(
      .passed(
        "gate: took the declaration of every *.svelte out of \(file), as svelte-check does, so that an import of a "
          + "component that is not there is refused"))
  }
}

/// The options that node has of this process's environment, and one to load `program` before its own. Between the quotes
/// that a path with a space needs, node reads a backslash as a sign that what follows stands for itself.
private func nodeOptions(loading program: String) -> String {
  let path = program.replacing(/["\\]/) { "\\\($0.output)" }
  return ([environmentOfTheGate["NODE_OPTIONS"], "--require=\"\(path)\""] as [String?])
    .compactMap(\.self).joined(separator: " ")
}

/// This process's own with `ours`, without NODE_PATH, which names more folders where a tool looks for a package, and no
/// other variable of Svelte's tools: one names a folder that the mapper reads what it takes a component for from.
private func environmentOfComponents(_ ours: [String: String]) -> ProgramEnvironment {
  .ofThisProcess(
    adding: ours,
    leavingOut: environmentOfTheGate.keys.filter {
      $0 == "NODE_PATH" || $0.hasPrefix("SVELTE_") && ours[$0] == nil
    }.sorted())
}

/// Links each package of a node_modules, if there is one, into `packages`, but one that has a package of its name already.
/// `leading` gives the place that a package's link leads to, from its path in `nodeModules`.
func linkEach(
  of nodeModules: String, in packages: String,
  leading: (String) throws -> String = { package in package }
) throws {
  guard isFolder(nodeModules) else { return }
  for name in try names(inFolder: nodeModules) where !name.hasPrefix(".") {
    if !name.hasPrefix("@") {
      try link(try leading("\(nodeModules)/\(name)"), as: name, in: packages)
      continue
    }
    for scoped in try names(inFolder: "\(nodeModules)/\(name)") {
      try link(
        try leading("\(nodeModules)/\(name)/\(scoped)"), as: "\(name)/\(scoped)", in: packages)
    }
  }
}

private func link(_ package: String, as name: String, in packages: String) throws {
  let place = "\(packages)/\(name)"
  if try attributesIfThere(at: place) != nil { return }
  try FileManager.default.createDirectory(
    atPath: folderHolding(place), withIntermediateDirectories: true)
  try FileManager.default.createSymbolicLink(atPath: place, withDestinationPath: package)
}

/// The packages of the contentMappers that tsc has of a tsconfig.json, nil where none is written. A mapper is a program that
/// tsc runs, so another than OneGate's own is refused.
private func mappers(
  of written: WrittenConfiguration, in project: String, root: String
) throws -> [String]? {
  guard let (value, file) = written.last("contentMappers") else { return nil }
  let named = (value as? [[String: Any]])?.map { $0["package"] as? String ?? "one of no name" }
  if named == [contentMapper] { return named }
  let what = named.map { $0.isEmpty ? "no package" : $0.joined(separator: ", ") } ?? "no list"
  let writer = pathInTheRepository(file, root: root)
  throw Refused(
    "\(writer): contentMappers names \(what)\(writer == project ? "" : ", and \(project) extends it"), and tsc runs what "
      + "it names: the one the gate takes is that of Svelte's components, which it runs at its own version:\n"
      + "  \(contentMappersOfComponents)")
}

/// A path as it stands in the repository, or as it is where it is of no file there.
func pathInTheRepository(_ path: String, root: String) -> String {
  path.hasPrefix("\(root)/") ? String(path.dropFirst(root.count + 1)) : path
}

/// Refuses a tsconfig.json whose program holds a component, as `listed`, its files, tells, and that does not say so to tsc
/// run by hand, or that has no `svelte`.
func refuseAProjectThatCannotReadItsComponents(
  _ project: ProjectOfTsc, listed: [String], repository: String
) throws {
  guard let ofComponents = project.ofComponents,
    let component = listed.first(where: { $0.hasSuffix(".svelte") })
  else { return }
  let root = try whereItStands(repository)
  let held = pathInTheRepository(component, root: root)
  if ofComponents.mappers == nil {
    throw Refused(
      "\(project.name): its program holds the component \(held), and without contentMappers tsc and an editor find no "
        + "type of its props: write beside its compilerOptions\n  \(contentMappersOfComponents)\nand name \(contentMapper) "
        + "in devDependencies for tsc run by hand, which takes --runExternalCode; the gate runs its own"
    )
  }
  if !ofComponents.hasSvelte {
    throw Refused(
      "\(project.name): its program holds the component \(held), and no node_modules beside it or above it has svelte, "
        + "which reads one: write the tsconfig.json beside the package.json that names svelte")
  }
}

/// Refuses the components that no package-lock.json gives a `svelte`: their types and the compiler's warnings are its.
func refuseComponentsWithoutSvelte(_ components: [String], repository: String) throws {
  struct Package: Decodable {}
  if components.isEmpty { return }
  let package = "node_modules/svelte"
  let holding = try foldersOfTheLocks(above: components, repository: repository).flatMap { folder in
    let above = folder.isEmpty ? "" : "\(folder)/"
    let packages: [String: Package]? = try packagesOfTheLock(
      "\(above)package-lock.json", root: repository)
    // one of a workspace may stand in the workspace's own folder
    return (packages ?? [:]).keys.filter { $0 == package || $0.hasSuffix("/\(package)") }
      .map { above + $0.dropLast(package.count) }
  }
  let without = components.filter { component in !holding.contains { component.hasPrefix($0) } }
  if without.isEmpty { return }
  throw Refused(
    "\(without.joined(separator: "\n"))\nno package-lock.json above the components above names svelte, whose types and "
      + "compiler they are checked by: in the folder of their package.json run npm install --save-dev svelte, and "
      + "commit package.json and package-lock.json")
}

/// What svelte-check found, with `file` as it stands in the repository and `line` and `column` from 1.
struct FindingOfSvelteCheck: Equatable {
  let file: String
  let line: Int
  let column: Int
  let message: String
  let rule: String

  /// `file:line: message [rule]`, with what mends it on a line of its own where that is known.
  var told: String {
    "\(file):\(line): \(message) [\(rule)]" + (svelteFixes[rule].map { "\n  fix: \($0)" } ?? "")
  }

  /// How tsc begins the same finding.
  var asTscBegins: String { "\(file)(\(line),\(column)): error \(rule):" }
}

/// What mends a finding whose own words do not say it.
private let svelteFixes = [
  "non_reactive_update": "let name = $state(…), so the markup follows it",
  "state_referenced_locally":
    "read it in $derived(…), which follows it; what is read in <script> is read once",
  "css_unused_selector": "delete the rule, or give the class to what it is for",
]

/// svelte-check over a program that holds components: what tsc finds in them, and the compiler's warnings.
func findingsOfSvelteCheck(
  in project: ProjectOfComponents, name: String, files: Int, environment: ProgramEnvironment,
  repository: String
) throws -> [FindingOfSvelteCheck] {
  let root = try whereItStands(repository)
  let (end, output, errors) = try attempt(
    [
      "node", "\(project.tools)/\(svelteCheckProgram)", "--workspace", root, "--tsconfig",
      project.configuration, "--config", project.svelteConfiguration, "--output",
      "machine-verbose", "--fail-on-warnings",
    ], in: root, environment: environment)
  return try findingsOfSvelteCheck(
    printed: output, errors: errors, end: end, project: name, files: files)
}

/// The findings svelte-check printed, each on a line of its own after the time. One it does not end as it does when it read
/// all, or that is not understood, is refused: with nothing found it would pass for a clean one.
func findingsOfSvelteCheck(
  printed output: String, errors: String, end: End, project: String, files: Int
) throws -> [FindingOfSvelteCheck] {
  struct Printed: Decodable {
    struct Place: Decodable {
      let line: Int
      let character: Int
    }
    enum Code: Decodable {
      case named(String)
      init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        // the compiler of Svelte names its rules, and TypeScript counts them
        if let number = try? value.decode(Int.self) {
          self = .named("TS\(number)")
        } else {
          self = .named(try value.decode(String.self))
        }
      }
    }
    let filename: String
    let start: Place
    let message: String
    let code: Code?
  }
  func refused(_ why: String) -> Refused {
    Refused(
      "\(output)\n\(errors)\nsvelte-check over \(project) ended with \(end.whatHappened) and \(why), so its components are "
        + "not checked")
  }
  var findings: [FindingOfSvelteCheck] = []
  var read: (files: Int, findings: Int)?
  for line in output.split(separator: "\n") {
    let said = line.drop { $0.isNumber }.drop { $0 == " " }
    if said.hasPrefix("START ") { continue }
    if let whole = said.wholeMatch(
      of: /COMPLETED (\d+) FILES (\d+) ERRORS (\d+) WARNINGS \d+ FILES_WITH_PROBLEMS/)
    {
      guard let files = Int(whole.1), let faults = Int(whole.2), let warnings = Int(whole.3) else {
        throw refused("a count that is no number")
      }
      read = (files, faults + warnings)
      continue
    }
    guard let finding = try? JSONDecoder().decode(Printed.self, from: Data(said.utf8)) else {
      throw refused("a line that is not understood: \(said)")
    }
    var rule = "svelte-check"
    if case .named(let name) = finding.code { rule = name }
    findings.append(
      FindingOfSvelteCheck(
        file: finding.filename, line: finding.start.line + 1, column: finding.start.character + 1,
        // the page of the rule, whose name is told
        message: finding.message.replacing(/\nhttps:\/\/svelte\.dev\/e\/\w+$/, with: ""), rule: rule
      ))
  }
  guard let read else { throw refused("no line that says it read all") }
  guard read.findings == findings.count, (end == .exited(0)) == findings.isEmpty else {
    throw refused("\(findings.count) findings read of the \(read.findings) it counts")
  }
  guard read.files == files else {
    throw refused("\(read.files) files read of the \(files) that tsc reads")
  }
  return findings
}
