import Foundation

private let typeScript = [".ts", ".tsx", ".mts", ".cts"]
/// What a file of tests of the compiler's refusals ends in: each line of it that tsc is to refuse stands under an
/// `@ts-expect-error`, which tsc reports when the line compiles.
private let refusedByTsc = ".refused.ts"
private let javaScript = [".js", ".jsx", ".mjs", ".cjs"]

/// Whether oxlint skips a file for its name, whatever it is given.
private func isMinifiedToOxlint(_ file: String) -> Bool {
  file.contains(/[.\-_]min\.[cm]?jsx?$/)
}

/// Refuses TypeScript, JavaScript and CSS that is not the standard's: an exception a file writes for itself, another
/// layout than Biome's, CSS Stylelint reports, a tsconfig.json without the standard's options, TypeScript tsc does not
/// check or reports, and what oxlint reports. Nothing else in a repository compiles TypeScript, as node and Playwright
/// run it with its types stripped, so it is checked here.
func refuseTypeScriptAndCSSOffTheStandard(repository: String, frozen: Set<String>) throws {
  let typed = try filesWrittenByHand(endingIn: typeScript, repository: repository, frozen: frozen)
  let all = try scriptsAndStylesheets(repository: repository, frozen: frozen)
  let components = try componentsWrittenByHand(repository: repository, frozen: frozen)
  let scripts = all.filter { !$0.hasSuffix(".css") }
  if all.isEmpty, components.isEmpty { return }
  let misnamed = scripts.filter(isMinifiedToOxlint)
  if !misnamed.isEmpty {
    throw Refused(
      "\(misnamed.joined(separator: " ")): oxlint reads no file of such a name, as minified: name one published "
        + "minified *.min.js, and one written by hand another way")
  }
  var excepted: [String] = []
  var importing: [String] = []
  for file in all + components {
    guard let text = try textInUTF8(ofFile: "\(repository)/\(file)") else {
      throw Refused("\(file) is no text in UTF-8: write it in UTF-8")
    }
    var written = exceptions(in: text)
    if file.hasSuffix(refusedByTsc) {
      let asserted = written.filter { $0.hasSuffix(" @ts-expect-error") }
      if asserted.isEmpty {
        throw Refused(
          "\(file): a \(refusedByTsc) file holds what tsc is to refuse, each line under a // @ts-expect-error, and this "
            + "one holds none: name it another way, or write them")
      }
      written.removeAll(where: asserted.contains)
    }
    excepted += written.map { "\(file):\($0)" }
    importing += namesOfRefused(in: text).map { "\(file):\($0)" }
  }
  let stylesheets = all.filter { $0.hasSuffix(".css") }
  let linted = scripts.filter { !$0.hasSuffix(refusedByTsc) }
  try refuseTogether([
    {
      if !excepted.isEmpty {
        throw Refused(
          "\(excepted.joined(separator: "\n"))\nthe standard takes no exception written in a file: delete each comment "
            + "above and mend what tsc, oxlint or Stylelint then reports; a rule that fights the design is OneGate's "
            + "configuration to change, and a test that tsc refuses a line is written in a file named *\(refusedByTsc)"
        )
      }
    },
    {
      if !importing.isEmpty {
        throw Refused(
          "\(importing.joined(separator: "\n"))\na \(refusedByTsc) file holds only what tsc is to refuse, which oxlint does "
            + "not read, so no other file names one: move what is used to another file")
      }
    },
    { if !all.isEmpty { try refuseWhatBiomeReports(all, repository: repository) } },
    {
      try refuseComponentsWithoutSvelte(components, repository: repository)
      try installPackages(for: all + components, repository: repository)
      try refuseTogether([
        {
          if !stylesheets.isEmpty {
            try refuseWhatStylelintReports(stylesheets, repository: repository)
          }
        },
        {
          let importingModules = try scripts.filter { file in
            guard javaScript.contains(where: file.hasSuffix) else { return false }
            return importsAModule(
              try textOfAll(ofFile: "\(repository)/\(file)"))
          }
          if !typed.isEmpty || !importingModules.isEmpty || !components.isEmpty {
            try refuseWhatTscReports(
              typed, javaScriptThatImports: importingModules, components: components,
              repository: repository, frozen: frozen)
          }
          // after tsc alone: a value it refuses has no type, which the rules that read types would report too
          if !linted.isEmpty { try refuseWhatOxlintReports(linted, repository: repository) }
        },
        { if !linted.isEmpty { try refuseWhatAstGrepReports(linted, repository: repository) } },
      ])
    },
  ])
}

func refuseWhatBiomeReports(_ files: [String], repository: String) throws {
  let findings = try withCopies(of: files, in: repository, for: "Biome") { copies, _ in
    try findingsOfBiome(in: files, copies: copies, words: ["check", "--max-diagnostics=none"])
  }
  if !findings.isEmpty {
    throw Refused(
      "\(findings.map(\.said).joined(separator: "\n"))\none-gate format rewrites the layout and sorts the imports"
    )
  }
}

/// Each finding as `file:line: message [rule]` with what mends it on a line of its own.
private func refuseWhatOxlintReports(_ files: [String], repository: String) throws {
  try withConfiguration(oxlintConfiguration, named: "oxlint.json") { configuration in
    let words = [
      try PinnedTool.oxlint.fetched(), "--config", configuration, "--disable-nested-config",
      "--type-aware", "--no-ignore", "--format=json",
    ]
    let environment = ProgramEnvironment.ofThisProcess(adding: [
      "OXLINT_TSGOLINT_PATH": try PinnedTool.tsgolint.fetched()
    ])
    let diagnostics = try portions(of: files.map(asAPath), after: words).flatMap { files in
      let (end, output, errors) = try attempt(
        words + files, in: repository, environment: environment)
      let report = output.firstIndex(of: "{").map { Data(output[$0...].utf8) } ?? Data()
      guard let read = try? JSONDecoder().decode(OxlintReport.self, from: report),
        !read.diagnostics.isEmpty || end == .exited(0)
      else {
        throw Refused(
          "\(output)\n\(errors)\noxlint ended with \(end.whatHappened) and no finding it reports as JSON"
        )
      }
      guard !read.diagnostics.isEmpty || read.numberOfFiles == files.count else {
        throw Refused(
          "oxlint read \(read.numberOfFiles) of the \(files.count) files it was given, so some were not checked: it "
            + "skips some by their names\n\(withoutThePath(files.joined(separator: "\n")))")
      }
      return read.diagnostics
    }
    if diagnostics.isEmpty { return }
    let findings = diagnostics.map { finding in
      // `typescript(no-explicit-any)`
      let rule = finding.code?.split(separator: "(").last?.dropLast() ?? "parse"
      let fix = oxlintFixes[String(rule)] ?? finding.help
      return
        "\(finding.filename.map(withoutThePath) ?? "?"):\(finding.labels?.first?.span.line ?? 0): \(finding.message) [\(rule)]"
        + (fix.map { "\n  fix: \($0)" } ?? "")
    }
    throw Refused("\(findings.sorted().joined(separator: "\n"))\noxlint reports the above")
  }
}

private func refuseWhatAstGrepReports(_ files: [String], repository: String) throws {
  struct Finding: Decodable {
    struct Range: Decodable { let start: Place }
    struct Place: Decodable { let line: Int }
    let text: String
    let range: Range
    let file: String
    let message: String
    let ruleId: String
  }
  let ignored = ["hidden", "dot", "exclude", "global", "parent", "vcs"].flatMap {
    ["--no-ignore", $0]
  }
  let words =
    [try PinnedTool.astGrep.fetched(), "scan", "--inline-rules", astGrepRules, "--json=compact"]
    + ignored
  let findings = try portions(of: files.map(asAPath), after: words).flatMap { some in
    let (end, output, errors) = try attempt(words + some, in: repository)
    guard let findings = try? JSONDecoder().decode([Finding].self, from: Data(output.utf8)) else {
      throw Refused(
        "\(output)\n\(errors)\nast-grep ended with \(end.whatHappened) and no report of its findings as JSON"
      )
    }
    return findings
  }
  if findings.isEmpty { return }
  let shown = findings.map { finding in
    // each rule's id is its name and the language it reads, `assert-with-a-message-tsx`
    let rule = astGrepFixes.keys.first { finding.ruleId.hasPrefix("\($0)-") } ?? finding.ruleId
    return
      "\(withoutThePath(finding.file)):\(finding.range.start.line + 1): \(finding.text): \(finding.message) [\(rule)]"
      + (astGrepFixes[rule].map { "\n  fix: \($0)" } ?? "")
  }
  throw Refused("\(shown.sorted().joined(separator: "\n"))\nast-grep reports the above")
}

private struct OxlintReport: Decodable {
  struct Diagnostic: Decodable {
    struct Label: Decodable {
      struct Span: Decodable { let line: Int }
      let span: Span
    }
    let message: String
    let code: String?
    let help: String?
    let filename: String?
    let labels: [Label]?
  }
  let diagnostics: [Diagnostic]
  let numberOfFiles: Int

  private enum CodingKeys: String, CodingKey {
    case diagnostics
    case numberOfFiles = "number_of_files"
  }
}

/// Stylelint reads the files with every other stylesheet that may define what they name: the repository's, generated
/// ones too, and those an `@import` reaches, a package's among them.
private func refuseWhatStylelintReports(_ stylesheets: [String], repository: String) throws {
  let all = try files(under: ["."], endingIn: ".css", repository: repository)
  // as node names its working folder, which a finding's path starts with: every link followed, macOS's /private too
  let root = try answer(["pwd", "-P"], in: repository).trimmingCharacters(in: .newlines)
  let reached = try importedStylesheets(from: all.map { "\(root)/\($0)" })
  guard
    var configuration = try JSONSerialization.jsonObject(with: Data(stylelintConfiguration.utf8))
      as? [String: Any]
  else { throw Refused("OneGate's configuration of Stylelint is no JSON object") }
  configuration["referenceFiles"] = reached
  let text = String(
    decoding: try JSONSerialization.data(withJSONObject: configuration), as: UTF8.self)
  try withConfiguration(text, named: "stylelint.json") { configuration in
    let words = [
      "node", try stylelintFetched(), "--config", configuration, "--formatter", "unix",
      "--disable-default-ignores",
    ]
    let refused = try portions(of: stylesheets.map(asAPath), after: words).compactMap { some in
      let run = try attemptInOneLog(words + some, in: repository)
      return run.end == .exited(0) ? nil : run
    }
    if let end = refused.first?.end {
      let output = refused.map(\.log).joined(separator: "\n")
      throw Refused(
        "\(output.replacingOccurrences(of: "\(root)/", with: ""))\nStylelint ended with \(end.whatHappened): each finding above is "
          + "what a browser drops with no word; a custom property no stylesheet defines, as a script or a style "
          + "attribute sets it, is declared with @property")
    }
  }
}

/// The files and every file their `@import`s reach: a path from the file's folder, or a package's of the nearest
/// node_modules, its `index.css` when no file is named. One that is not there is left out, as a build may write it, and so
/// is a folder that has the name of an import. One that is there and is not read is an error: without it, Stylelint would
/// refuse the custom properties that it defines.
func importedStylesheets(from files: [String]) throws -> [String] {
  var reached: Set<String> = []
  var left = files
  while let file = left.popLast() {
    guard !reached.contains(file), !isFolder(file), let text = try textIfThere(ofFile: file) else {
      continue
    }
    reached.insert(file)
    let folder = folderHolding(file)
    for name in imports(in: text) where !name.contains("://") {
      if name.hasPrefix(".") || name.hasPrefix("/") {
        // standardizedFileURL would name a file below macOS's /private by another path than its folder has
        left.append(URL(fileURLWithPath: "\(folder)/\(name)").standardized.path)
        continue
      }
      left.append("\(folder)/\(name)")
      var above = folder
      while above.count > 1 {
        let package = "\(above)/node_modules/\(name)"
        left.append(name.hasSuffix(".css") ? package : "\(package)/index.css")
        above = folderHolding(above)
      }
    }
  }
  return reached.sorted()
}

private func imports(in text: String) -> [String] {
  guard
    let path = try? NSRegularExpression(pattern: #"@import\s+(?:url\(\s*)?["']([^"']+)["']"#)
  else { return [] }
  return path.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
    Range($0.range(at: 1), in: text).map { String(text[$0]) }
  }
}

/// The TypeScript, JavaScript and CSS written by hand.
func scriptsAndStylesheets(repository: String, frozen: Set<String>) throws -> [String] {
  try filesWrittenByHand(
    endingIn: typeScript + javaScript + [".css"], repository: repository, frozen: frozen)
}

/// Lays out those files as Biome does, and sorts their imports.
func layOut(_ files: [String], repository: String) throws {
  try layOutCopies(of: files, in: repository, by: "Biome") { copies in
    let findings = try findingsOfBiome(
      in: files, copies: copies, words: ["check", "--write", "--max-diagnostics=none"])
    if findings.isEmpty { return LayoutOfCopies(files: files, refused: nil) }
    let refused = Set(findings.map(\.file))
    return LayoutOfCopies(
      // one that names no file may be of any
      files: refused.contains(nil) ? [] : files.filter { !refused.contains($0) },
      refused: Refused(
        "\(findings.map(\.said).joined(separator: "\n"))\nBiome cannot lay out the files above: mend them"
      ))
  }
}

/// What Biome finds in `files`, which stand in `copies`, a folder of them alone. It is given its configuration at the
/// root of that folder: given one from elsewhere it reads no Tailwind directive, and says so only of CSS that has one.
private func findingsOfBiome(
  in files: [String], copies: String, words: [String]
) throws -> [(file: String?, said: String)] {
  let program = try PinnedTool.biome.fetched()
  try Data(biomeConfiguration.utf8).write(to: URL(fileURLWithPath: "\(copies)/biome.json"))
  return try inFolder { scratch in
    let report = "\(scratch)/report.json"
    let words = [program] + words + ["--reporter=json", "--reporter-file=\(report)"]
    // each command writes a report of its own
    return try portions(of: files.map(asAPath), after: words).flatMap { files in
      let (end, output) = try attemptInOneLog(words + files, in: copies)
      // its report is in a file of its own, so what it prints is told to a reader alone
      try refuseARunThatDidNotRead(
        "Biome", (end, output), files: files.count, openAtOnce: try openFilesAllowed())
      guard let written = try bytesIfThere(ofFile: report),
        let read = try? JSONDecoder().decode(BiomeReport.self, from: written)
      else {
        throw Refused(
          "\(output)\nbiome ended with \(end.whatHappened) and no report of its findings as JSON")
      }
      let findings = read.diagnostics.map {
        (
          file: $0.location?.path,
          said: "\($0.location?.path ?? "?"):\($0.location?.start?.line ?? 0): "
            + ($0.category == "format" ? "not laid out as Biome does" : $0.message)
            + " [\($0.category ?? "biome")]"
        )
      }
      // its report alone holds a file it could not open
      try refuseARunThatDidNotRead(
        "Biome", (end, findings.map(\.said).joined(separator: "\n")), files: files.count,
        openAtOnce: try openFilesAllowed())
      if findings.isEmpty, end != .exited(0) {
        throw Refused("\(output)\nbiome ended with \(end.whatHappened) and reported nothing")
      }
      try FileManager.default.removeItem(atPath: report)
      return findings
    }
  }
}

private struct BiomeReport: Decodable {
  struct Diagnostic: Decodable {
    struct Location: Decodable {
      struct Start: Decodable { let line: Int }
      let path: String?
      let start: Start?
    }
    let category: String?
    let message: String
    let location: Location?
  }
  let diagnostics: [Diagnostic]
}

/// tsc over each tsconfig.json, which must write the standard's options, and svelte-check over each whose program holds a
/// component; a TypeScript file or a component in none's program is refused, as nothing would check it.
private func refuseWhatTscReports(
  _ typed: [String], javaScriptThatImports importing: [String], components: [String],
  repository given: String, frozen: Set<String>
) throws {
  // tsc and svelte-check both name a file by its path from here, and through a link each by another
  let repository = try whereItStands(given)
  let projects = try filesWrittenByHand(
    endingIn: ["tsconfig.json"], repository: repository, frozen: frozen
  )
  .filter { ($0 as NSString).lastPathComponent == "tsconfig.json" }
  try withProjectsOfTsc(projects, components: components, repository: repository) { projects in
    let tsc = try PinnedTool.tsc.fetched()
    try refuseOptionsOffTheStandard(of: projects, typed: typed, tsc: tsc, repository: repository)
    try refuseWhatTscReports(
      of: projects, typed: typed, javaScriptThatImports: importing, components: components,
      tsc: tsc,
      repository: repository, frozen: frozen)
  }
}

private func refuseOptionsOffTheStandard(
  of projects: [ProjectOfTsc], typed: [String], tsc: String, repository: String
) throws {
  var withoutDeclarations: [String] = []
  let off = try projects.flatMap { project in
    let (end, shown, errors) = try attempt(
      [tsc] + project.words + ["--showConfig"], in: repository, environment: project.environment)
    guard end == .exited(0) else {
      // tsc writes what it finds wrong on its output
      throw Refused("\(shown)\n\(errors)\ntsc cannot read \(project.name): mend it")
    }
    let shownOptions = try ShownConfiguration(shown)
    if shownOptions.options["skipLibCheck"] as? Bool == true {
      withoutDeclarations.append(project.name)
    }
    // which no tsconfig.json has from one it extends
    if shownOptions.hasReferences || project.ofComponents?.hasReferences == true {
      throw Refused(
        "\(project.name) has references, which tsc takes of a program that writes its output alone, and here none does: "
          + "delete them, as a file a program imports is in that program")
    }
    return shownOptions.offTheStandard().map { "\(project.name): \($0)" }
  }
  if !off.isEmpty {
    let written = standardCompilerOptions.map { "    \"\($0.key)\": \($0.value)" }
    throw Refused(
      "\(off.joined(separator: "\n"))\nevery tsconfig.json writes these compilerOptions beside its own (module, "
        + "target, lib, types):\n\(written.joined(separator: ",\n"))")
  }
  let declarations = typed.filter {
    $0.hasSuffix(".d.ts") || $0.hasSuffix(".d.mts") || $0.hasSuffix(".d.cts")
  }
  if !withoutDeclarations.isEmpty, !declarations.isEmpty {
    throw Refused(
      "\(declarations.joined(separator: "\n"))\ntsc checks none of the declarations above, as "
        + "\(withoutDeclarations.joined(separator: " ")) writes \"skipLibCheck\": true: delete it there, as a fault in a "
        + "package's own declarations is not reported here")
  }
}

private func refuseWhatTscReports(
  of projects: [ProjectOfTsc], typed: [String], javaScriptThatImports importing: [String],
  components: [String], tsc: String, repository: String, frozen: Set<String>
) throws {
  func resolved(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().path
  }
  func isToMend(_ file: String) -> Bool { !isOfAPackage(file) && !frozen.contains(file) }
  // tsc reads what a tsconfig.json includes, whatever the standard leaves
  let scripts = try files(under: ["."], endingIn: "", repository: repository).filter { file in
    (typeScript + javaScript + [".json", ".svelte"]).contains { file.hasSuffix($0) }
  }
  let secrets = try secretsOfGitCrypt(among: scripts, repository: repository)
  var read: Set<String> = []
  var reported: [String] = []
  for project in projects {
    let (end, output, errors) = try attempt(
      [tsc] + project.words + ["--pretty", "false", "--listFiles"], in: repository,
      environment: project.environment)
    // --listFiles prints each file of the program by its absolute path, and a finding starts with a relative one
    let lines = output.split(separator: "\n").map(String.init)
    let listed = lines.filter { $0.hasPrefix("/") }
    read.formUnion(listed.map(resolved))
    // told before any finding, as one prints a value it found wrong, of a file that imports the secret too
    let shown = secrets.filter { read.contains(resolved("\(repository)/\($0)")) }.sorted()
    if !shown.isEmpty {
      throw Refused(
        "\(shown.joined(separator: "\n"))\n\(project.name)'s program holds the secrets above, which git-crypt keeps, and "
          + "tsc prints the values of what it reports: leave them out of it (exclude, and no import), and have the "
          + "program read them as it runs")
    }
    try refuseAProjectThatCannotReadItsComponents(
      project, listed: listed, repository: repository)
    let findings =
      end == .exited(0) ? [] : findingsOfTsc(printed: lines.filter { !$0.hasPrefix("/") })
    if end != .exited(0), findings.isEmpty {
      reported.append(
        "tsc --project \(project.name) ended with \(end.whatHappened)\(errors.isEmpty ? "" : ": \(errors)")"
      )
    }
    // svelte-check tells such a one of the tsconfig.json it was given, and counts that among the files
    let ofNoFileRead = findings.filter { finding in
      !(finding.file.map { read.contains(resolved("\(repository)/\($0)")) } ?? false)
    }
    var ofComponents: [FindingOfSvelteCheck] = []
    var isLeftOut = false
    if let itself = project.ofComponents, listed.contains(where: { $0.hasSuffix(".svelte") }) {
      isLeftOut = !ofNoFileRead.isEmpty
      if !isLeftOut {
        ofComponents = try findingsOfSvelteCheck(
          in: itself, name: project.name, files: listed.count, environment: project.environment,
          repository: repository)
      }
    }
    // a package's own fault is not the repository's to mend; a file two programs hold is reported by both
    let told = findings.filter { finding in
      guard let file = finding.file else { return true }
      // svelte-check tells those of a component in its words, but none of one whose script is in CoffeeScript
      return isToMend(file)
        && !(file.hasSuffix(".svelte") && ofComponents.contains { $0.file == file })
    }.map { finding in
      finding.file == nil && project.ofComponents != nil
        ? "\(project.name): \(finding.told)" : finding.told
    }
    reported += told.filter { !reported.contains($0) }
    if isLeftOut {
      reported.append(
        "\(project.name): svelte-check did not run, as a fault above is of no file of the program: what it finds is "
          + "told once that is mended")
    }
    // it asks tsc of the whole program again
    reported += ofComponents.filter { finding in
      isToMend(finding.file)
        && !reported.contains { $0.hasPrefix(finding.asTscBegins) || $0 == finding.told }
    }.map(\.told)
  }
  if !reported.isEmpty {
    let reporting =
      projects.contains { $0.ofComponents != nil } ? "tsc and svelte-check report" : "tsc reports"
    throw Refused("\(reported.joined(separator: "\n"))\n\(reporting) the above: mend the code")
  }
  let unreadImporting = importing.filter { !read.contains(resolved("\(repository)/\($0)")) }
  if !unreadImporting.isEmpty {
    throw Refused(
      "\(unreadImporting.joined(separator: "\n"))\nno tsconfig.json's program holds the JavaScript above, so oxlint "
        + "knows no type of what it imports and passes a promise not awaited: include it in one that writes "
        + "\"allowJs\": true, and \"types\": [\"node\"] where node runs it")
  }
  if !importing.isEmpty {
    let untyped = try projects.flatMap {
      try findingsInJavaScript(
        of: importing, codes: /: error TS(2307|2580|2591|2792|2882|7016):/, project: $0, tsc: tsc,
        repository: repository)
    }
    if !untyped.isEmpty {
      throw Refused(
        "\(Set(untyped).sorted().joined(separator: "\n"))\noxlint knows no type of what is imported above, so it passes "
          + "a promise not awaited: name the package in the package.json beside the file, with its package-lock.json "
          + "(@types/node for node's own modules), or mend the path")
    }
    let untypedParameters = try projects.flatMap {
      try findingsInJavaScript(
        of: importing, codes: /: error TS(7006|7019|7031):/, project: $0, tsc: tsc,
        repository: repository)
    }
    if !untypedParameters.isEmpty {
      throw Refused(
        "\(Set(untypedParameters).sorted().joined(separator: "\n"))\noxlint knows no type of the parameters above, so it "
          + "passes a promise of theirs not awaited\n  fix: the type in a comment above the function: "
          + "/** @param {import(\"playwright\").Page} page */")
    }
  }
  let unreadComponents = components.filter { !read.contains(resolved("\(repository)/\($0)")) }
  if !unreadComponents.isEmpty {
    throw Refused(
      "\(unreadComponents.joined(separator: "\n"))\nno tsconfig.json's program holds the components above, so nothing "
        + "checks them: have the include of one take them (\"src\" and not \"src/**/*.ts\"), and write in it beside its "
        + "compilerOptions\n  \(contentMappersOfComponents)")
  }
  let unread = typed.filter { !read.contains(resolved("\(repository)/\($0)")) }
  if !unread.isEmpty {
    throw Refused(
      "\(unread.joined(separator: "\n"))\nno tsconfig.json's program holds the TypeScript above, so nothing checks "
        + "its types: include it in one")
  }
}

/// What tsc reports, reading the JavaScript too, by these codes: an import it finds no module or no types for, a
/// parameter of no type. The rest it says of JavaScript is of types written in comments, which few of it has. A URL is the
/// browser's to resolve.
private func findingsInJavaScript(
  of importing: [String], codes: some RegexComponent, project: ProjectOfTsc, tsc: String,
  repository: String
) throws -> [String] {
  let (_, output, _) = try attempt(
    [tsc] + project.words + ["--checkJs", "--pretty", "false"], in: repository,
    environment: project.environment)
  return output.split(separator: "\n").map(String.init).filter { line in
    importing.contains { line.hasPrefix("\($0)(") }
      && line.firstMatch(of: codes) != nil
      && !line.contains(/^[^']*'(https?:\/|\/)/)
  }
}

/// Whether JavaScript imports a module, at its head or as it runs.
func importsAModule(_ text: String) -> Bool {
  text.contains(
    /(?m)^\s*import\b\s*["'{*\w]|\bfrom\s+["'][^"']+["'];?$|\bimport\(|\brequire\(/)
}

/// What tsc found, as it prints it, with the lines that go on with it.
struct FindingOfTsc: Equatable {
  /// Nil for one that is of no file, as of a package that `types` names.
  let file: String?
  var told: String
}

/// Each finding begins with its place, `src/(app)/a.ts(4,14): `, or where it has none with `error TS`. A line that begins
/// otherwise goes on with the one before it.
func findingsOfTsc(printed lines: [String]) -> [FindingOfTsc] {
  lines.reduce(into: []) { findings, line in
    let place = line.hasPrefix(" ") ? nil : line.firstMatch(of: /^(.+?)\(\d+,\d+\):[ ]/)
    if place == nil, !line.hasPrefix("error TS"), var last = findings.popLast() {
      last.told += "\n\(line)"
      findings.append(last)
    } else {
      findings.append(FindingOfTsc(file: place.map { String($0.1) }, told: line))
    }
  }
}

private func isOfAPackage(_ file: String) -> Bool {
  file.split(separator: "/").contains("node_modules")
}

/// A tsconfig.json as `tsc --showConfig` resolves it, what it extends read.
private struct ShownConfiguration {
  let options: [String: Any]
  let hasReferences: Bool

  init(_ shown: String) throws {
    guard let read = try JSONSerialization.jsonObject(with: Data(shown.utf8)) as? [String: Any]
    else {
      throw Refused(
        "tsc --showConfig printed no configuration: "
          + cutWithoutKeys(shown, to: .firstCharacters(200)).text)
    }
    options = read["compilerOptions"] as? [String: Any] ?? [:]
    hasReferences = read["references"] != nil
  }

  /// Each option it lacks of the standard's or writes otherwise.
  func offTheStandard() -> [String] {
    let missing = standardCompilerOptions.filter { options[$0.key] as? Bool != $0.value }
      .map { "lacks \"\($0.key)\": \($0.value)" }
    let loosening = optionsThatLoosen.sorted { $0.key < $1.key }
      .filter { option in options[option.key].map { $0 as? Bool != option.value } ?? false }
      .map { "writes \"\($0.key)\": \(!$0.value), which takes a check away: delete it" }
    return missing + loosening
  }
}

/// The packages npm installs for the standard, and no others, installed where the standard itself is not looked at, as its
/// pass is the tree's and they are the checkout's: a step may run one in a worktree made of a tree that passed. Python's
/// need none of this, as `uv run` installs them.
func installPackagesOfTheLocks(repository: String, frozen: Set<String>) throws {
  try installPackages(
    for: scriptsAndStylesheets(repository: repository, frozen: frozen)
      + componentsWrittenByHand(repository: repository, frozen: frozen), repository: repository)
}

/// The folder of each package-lock.json that stands above one of `checked`, the root's as "".
func foldersOfTheLocks(above checked: [String], repository: String) throws -> [String] {
  try files(under: ["."], endingIn: "package-lock.json", repository: repository)
    .filter { ($0 as NSString).lastPathComponent == "package-lock.json" }
    .map(folderHolding)
    .filter { folder in checked.contains { folder.isEmpty || $0.hasPrefix("\(folder)/") } }
}

/// The packages that a lock of npm's names, by the folder of each, nil where there is no such lock or it names none: the
/// one a repository holds, or the one that npm keeps in node_modules of what it installed.
func packagesOfTheLock<Package: Decodable>(_ file: String, root: String) throws
  -> [String: Package]?
{
  guard let text = try bytesIfThere(ofFile: "\(root)/\(file)") else { return nil }
  do {
    return try JSONDecoder().decode(LockOfNpms<Package>.self, from: text).packages
  } catch let error as DecodingError {
    let ofNpm = (file as NSString).lastPathComponent == ".package-lock.json"
    let folder = ofNpm ? folderHolding(folderHolding(file)) : folderHolding(file)
    throw Refused(
      "\(file) cannot be read as a lock of npm's (\(error)): run npm "
        + "\(ofNpm ? "ci" : "install --package-lock-only") in \(folder.isEmpty ? "the repository's root" : folder)"
    )
  }
}

private struct LockOfNpms<Package: Decodable>: Decodable { let packages: [String: Package]? }

/// Installs the packages whose types and stylesheets are read, from each package-lock.json above a file checked, the
/// root's too, whose folder has no node_modules, and says so. One that is there is never replaced, as a package's script
/// may have built in it what another step runs: one that is not what the lock names is refused, with the command.
private func installPackages(for checked: [String], repository: String) throws {
  for folder in try foldersOfTheLocks(above: checked, repository: repository) {
    let path = folder.isEmpty ? repository : "\(repository)/\(folder)"
    let named = folder.isEmpty ? "" : "\(folder)/"
    try installingOneAtATime(
      in: repository, say: say,
      isWhole: {
        try FileManager.default.fileExists(atPath: "\(path)/node_modules")
          && packagesOffTheLock(in: folder, repository: repository).isEmpty
      },
      lookAndInstall: {
        if FileManager.default.fileExists(atPath: "\(path)/node_modules") {
          let off = try packagesOffTheLock(in: folder, repository: repository)
          if off.isEmpty { return }
          throw Refused(
            "\(off.joined(separator: "\n"))\n\(named)node_modules is not what \(named)package-lock.json names: run npm ci in "
              + (folder.isEmpty ? "the repository's root" : folder))
        }
        guard
          try attemptInOneLog(git(["check-ignore", "--quiet", "node_modules/a"]), in: path).end
            == .exited(0)
        else {
          throw Refused(
            "\(named)node_modules is not in .gitignore: add node_modules/ there, as the gate installs the packages whose "
              + "types it reads")
        }
        try installingWhole("\(path)/node_modules", named: "\(named)node_modules", say: say) {
          try passing(
            npmInstall, in: path,
            fix: "the packages of \(named)package-lock.json were not installed")
        }
        say(
          .passed(
            "gate: installed \(named)node_modules, which was not there, from its package-lock.json, no package's script run"
          ))
      })
  }
}

/// Each package node_modules holds at another version than the lock's, holds beyond it or lacks, read from the lock
/// npm keeps of what it installed. One for another system is not lacking.
func packagesOffTheLock(in folder: String, repository: String) throws -> [String] {
  struct Package: Decodable {
    let version: String?
    let optional: Bool?
    let devOptional: Bool?
  }
  func packages(_ file: String) throws -> [String: Package]? {
    let named: [String: Package]? = try packagesOfTheLock(
      folder.isEmpty ? file : "\(folder)/\(file)", root: repository)
    return named?.filter { $0.key.hasPrefix("node_modules/") }
  }
  guard let installed = try packages("node_modules/.package-lock.json") else {
    return ["npm did not write it, as it holds no .package-lock.json"]
  }
  let locked = try packages("package-lock.json") ?? [:]
  return Set(installed.keys).union(locked.keys).sorted().compactMap { name in
    switch (installed[name], locked[name]) {
    case (let installed?, let locked?) where installed.version != locked.version:
      "\(name) is \(installed.version ?? "a link"), and the lock names \(locked.version ?? "a link")"
    case (_?, nil): "\(name) is there, and the lock names none"
    case (nil, let locked?) where locked.optional != true && locked.devOptional != true:
      "\(name) is not there"
    default: nil
    }
  }
}

/// Each comment that turns a check off in its file, as `line: what it writes`: one that starts a comment, after
/// blank lines and stars too, or a line of a block comment.
func exceptions(in text: String) -> [String] {
  let directive =
    #"(@ts-(?:ignore|expect-error|nocheck)|biome-ignore(?:-\w+)?|ast-grep-ignore|(?:eslint|oxlint|stylelint)-disable(?:-[\w-]+)?)"#
  let whole = NSRange(text.startIndex..., in: text)
  guard let starting = try? NSRegularExpression(pattern: #"(?://+|/\*)[ \t*]*"# + directive),
    let block = try? NSRegularExpression(pattern: #"/\*[\s\S]*?\*/"#),
    let lineOfBlock = try? NSRegularExpression(
      pattern: #"^[\s*]*"# + directive, options: .anchorsMatchLines)
  else { return [] }
  let found =
    starting.matches(in: text, range: whole)
    + block.matches(in: text, range: whole).flatMap {
      lineOfBlock.matches(in: text, range: $0.range)
    }
  let starts = Dictionary(
    found.map { ($0.range(at: 1).location, $0.range(at: 1)) },
    uniquingKeysWith: { first, _ in first })
  return starts.sorted { $0.key < $1.key }.compactMap { _, range in
    Range(range, in: text).map { "\(line(of: $0.lowerBound, in: text)): \(text[$0])" }
  }
}

/// Each place that names a file of what tsc refuses between quotes, however it would be imported, as `line: the path`.
private func namesOfRefused(in text: String) -> [String] {
  guard
    let path = try? NSRegularExpression(
      pattern: #"["'`]([^"'`\n]*\.refused(?:\.[cm]?[jt]s)?)["'`]"#)
  else { return [] }
  return path.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
    Range($0.range(at: 1), in: text).map { "\(line(of: $0.lowerBound, in: text)): \(text[$0])" }
  }
}

func line(of place: String.Index, in text: String) -> Int {
  text.utf8[..<place].filter { $0 == UInt8(ascii: "\n") }.count + 1
}
