import Foundation

/// A tsconfig.json's program, as tsc read it.
struct ProgramOfTsc {
  let project: ProjectOfTsc
  /// Its files by their whole paths.
  let listed: [String]
}

/// What oxlint finds in the scripts and the components written by hand, all in one refusal, each as
/// `file:line: message [rule]` with what mends it on a line of its own. The files of a program that holds a component are
/// read in a copy of it, in which each component is TypeScript; every other script where it stands.
func refuseWhatOxlintReports(
  _ scripts: [String], components: [String], of programs: [ProgramOfTsc], repository: String
) throws {
  var scripts = scripts
  let writtenByHand = Set(components)
  var components = writtenByHand
  var told: [String] = []
  for program in programs {
    guard let ofComponents = program.project.ofComponents,
      program.listed.contains(where: { $0.hasSuffix(".svelte") })
    else { continue }
    let copy = try copyOfAProgram(
      program.project, ofComponents, listed: program.listed, writtenByHand: writtenByHand,
      repository: repository)
    // one that two programs hold is told of once
    let held = scripts.filter(copy.others.contains)
    scripts.removeAll(where: copy.others.contains)
    let made = copy.components.filter { components.remove($0.value.component) != nil }
    told += try diagnosticsOfOxlint(
      in: held, configuration: oxlintConfiguration, folder: copy.folder
    )
    .map { copy.inTheRepositorysNames($0).told() }
    for isJavaScript in [false, true] {
      let some = made.filter { $0.value.isJavaScript == isJavaScript }
      let diagnostics = try diagnosticsOfOxlint(
        in: some.keys.sorted(),
        configuration: try oxlintConfigurationOfComponents(areJavaScript: isJavaScript),
        folder: copy.folder)
      told += try findings(
        diagnostics.map(copy.inTheRepositorysNames), inWhatWasMadeOf: some)
    }
  }
  if !components.isEmpty {
    throw Refused(
      "\(components.sorted().joined(separator: "\n"))\noxlint was not given the components above, so they are not checked"
    )
  }
  told += try diagnosticsOfOxlint(
    in: scripts, configuration: oxlintConfiguration, folder: repository
  ).map { $0.told() }
  if told.isEmpty { return }
  throw Refused("\(told.sorted().joined(separator: "\n"))\noxlint reports the above")
}

/// The findings of `diagnostics` that are of what a component's writer wrote, told by its own path and line.
func findings(
  _ diagnostics: [DiagnosticOfOxlint], inWhatWasMadeOf components: [String: ComponentAsTypeScript]
) throws -> [String] {
  struct Import: Hashable {
    let file: String?
    let offset: Int?
  }
  func place(_ diagnostic: DiagnosticOfOxlint) -> Import {
    Import(file: diagnostic.filename, offset: diagnostic.labels?.first?.span.offset)
  }
  // a component that shows itself, as a tree does, imports itself: svelte has no other way since 5
  let ofThemselves = Set(diagnostics.filter { $0.rule == "no-self-import" }.map(place))
  return try diagnostics.compactMap { diagnostic in
    guard let component = diagnostic.filename.map(withoutThePath).flatMap({ components[$0] }) else {
      throw Refused(
        "\(diagnostic.told())\noxlint reports the above of a file that it was not given, so what it read is not known"
      )
    }
    if diagnostic.rule == "no-self-import"
      || diagnostic.rule == "no-cycle" && ofThemselves.contains(place(diagnostic))
    {
      return nil
    }
    // of the whole file, or one it cannot read: no place tells that no one wrote it
    guard let span = diagnostic.labels?.first?.span else {
      return diagnostic.told(in: component.component, line: 0)
    }
    switch component.place(offset: span.offset, length: span.length) {
    case nil:
      throw Refused(
        "\(diagnostic.told())\n\(component.component): what svelte2tsx made of it has no such place, so the finding of "
          + "oxlint cannot be brought back")
    case .own(_, isTypedProps: true)? where diagnostic.rule == "no-unsafe-assignment":
      // svelte declares $props() to give any, whatever type stands beside it
      return nil
    case .own(let line, _)?, .around(let line)?:
      return diagnostic.told(in: component.component, line: line)
    case .ofNoOne?:
      return diagnostic.code == nil ? diagnostic.told(in: component.component, line: 0) : nil
    }
  }
}

/// What oxlint reports of `files`, by their paths in `folder`; it is not started for none.
private func diagnosticsOfOxlint(in files: [String], configuration: String, folder: String) throws
  -> [DiagnosticOfOxlint]
{
  if files.isEmpty { return [] }
  var diagnostics: [DiagnosticOfOxlint] = []
  try withConfiguration(configuration, named: "oxlint.json") { configuration in
    let words = [
      try PinnedTool.oxlint.fetched(), "--config", configuration, "--disable-nested-config",
      "--type-aware", "--no-ignore", "--format=json",
    ]
    let environment = ProgramEnvironment.ofThisProcess(adding: [
      "OXLINT_TSGOLINT_PATH": try PinnedTool.tsgolint.fetched()
    ])
    diagnostics = try portions(of: files.map(asAPath), after: words).flatMap { files in
      let (end, output, errors) = try attempt(words + files, in: folder, environment: environment)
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
  }
  return diagnostics
}

private struct OxlintReport: Decodable {
  let diagnostics: [DiagnosticOfOxlint]
  let numberOfFiles: Int

  private enum CodingKeys: String, CodingKey {
    case diagnostics
    case numberOfFiles = "number_of_files"
  }
}

/// A finding as oxlint reports it.
struct DiagnosticOfOxlint: Decodable {
  struct Label: Decodable {
    /// Counted in bytes.
    struct Span: Decodable {
      let offset: Int
      let length: Int
      let line: Int
    }
    let span: Span
  }
  var message: String
  let code: String?
  var help: String?
  let filename: String?
  let labels: [Label]?

  /// `typescript(no-explicit-any)` without its plugin.
  var rule: String { code?.split(separator: "(").last.map { String($0.dropLast()) } ?? "parse" }

  func told() -> String {
    told(in: filename.map(withoutThePath) ?? "?", line: labels?.first?.span.line ?? 0)
  }

  func told(in file: String, line: Int) -> String {
    "\(file):\(line): \(message) [\(rule)]"
      + ((oxlintFixes[rule] ?? help).map { "\n  fix: \($0)" } ?? "")
  }
}
