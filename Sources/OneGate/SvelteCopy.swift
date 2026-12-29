import Foundation

/// A copy of one tsconfig.json's program in the run's own folder, in which each component is the TypeScript made of it,
/// for oxlint, whose reader of types knows no content mapper.
struct CopyOfAProgram {
  let folder: String
  /// By their paths in the copy.
  let components: [String: ComponentAsTypeScript]
  /// The program's other files, by their paths in the copy as in the repository.
  let others: Set<String>
}

private let inPackages = "/node_modules/"

/// The name of the TypeScript made of a component, by which `./Row.svelte` finds it.
private func made(of component: String) -> String { "\(component).ts" }

/// Copies the files of `project`'s program, `listed` by their whole paths. Every one is named in the copy's tsconfig.json,
/// so that its program is that one whatever `include`, `files` and `types` say; `lib` and the rest it has from the
/// repository's.
func copyOfAProgram(
  _ project: ProjectOfTsc, _ ofComponents: ProjectOfComponents, listed: [String],
  writtenByHand: Set<String>, repository: String
) throws -> CopyOfAProgram {
  let root = try whereItStands(repository)
  let own = listed.filter { $0.hasPrefix("\(root)/") && !$0.contains(inPackages) }
    .map { String($0.dropFirst(root.count + 1)) }
  let components = own.filter { $0.hasSuffix(".svelte") }
  let others = own.filter { !$0.hasSuffix(".svelte") }
  try refuseAModuleNamedAsAComponent(components, among: others)

  let ofOneGate = folderHolding(ofComponents.configuration)
  // beside it, as the TypeScript that is OneGate's stands there, which a repository's file does not import
  let folder = "\(ofOneGate)-as-typescript"
  for place in Set(own.map(folderHolding)) {
    try FileManager.default.createDirectory(
      atPath: "\(folder)/\(place)", withIntermediateDirectories: true)
  }
  // a copy and no link, as a link is followed, and what the file imports is looked for where it leads
  for file in others {
    try FileManager.default.copyItem(atPath: "\(root)/\(file)", toPath: "\(folder)/\(file)")
  }
  let translated = try componentsAsTypeScript(
    components.map { ($0, "\(folder)/\(made(of: $0))") }, writtenByHand: writtenByHand,
    tools: ofComponents.tools, environment: project.environment, root: root)
  for component in components {
    // where nodenext looks for the types of `./Row.svelte`, and every other resolution before all else
    let name = String((component as NSString).lastPathComponent)
    try Data("export * from \"./\(name).ts\";\nexport { default } from \"./\(name).ts\";\n".utf8)
      .write(to: URL(fileURLWithPath: "\(folder)/\(declaration(of: component))"))
  }
  try copyPackages(of: own, root: root, in: folder)

  var files = own.map { $0.hasSuffix(".svelte") ? made(of: $0) : $0 }.map { "\(folder)/\($0)" }
  files += listed.filter { $0.hasPrefix("\(root)/") && $0.contains(inPackages) }
    .filter { $0.contains(/\.d\.[cm]?ts$/) }
  for shims in ["svelte-shims-v4.d.ts", "svelte-jsx-v4.d.ts"] {
    let shim = "\(ofOneGate)/\(shims)"
    try FileManager.default.copyItem(
      atPath: "\(ofComponents.tools)/svelte2tsx/\(shims)", toPath: shim)
    files.append(shim)
  }
  let elements = "\(ofOneGate)/elements.d.ts"
  try Data(try elementsWhoseHandlersGiveNothing(svelte: "\(ofOneGate)/node_modules/svelte").utf8)
    .write(to: URL(fileURLWithPath: elements))
  try writeConfiguration(
    of: project, ofComponents.written, root: root, in: folder, naming: files, elements: elements)
  return CopyOfAProgram(
    folder: folder,
    components: Dictionary(uniqueKeysWithValues: translated.map { (made(of: $0.component), $0) }),
    others: Set(others))
}

private func declaration(of component: String) -> String {
  "\(component.dropLast(".svelte".count)).d.svelte.ts"
}

/// A module `list.svelte.ts` stands where the TypeScript of `list.svelte` is made, and `./list.svelte` is either to who
/// reads the import. The letters' case does not tell them apart either, as on macOS's disk one takes the other's place.
func refuseAModuleNamedAsAComponent(_ components: [String], among files: [String]) throws {
  let modules = Dictionary(grouping: files) { $0.lowercased() }
  let named = components.flatMap { component in
    [made(of: component), "\(component).js", declaration(of: component)]
      .flatMap { modules[$0.lowercased()] ?? [] }.map { "\($0): beside \(component)" }
  }
  if named.isEmpty { return }
  throw Refused(
    "\(named.sorted().joined(separator: "\n"))\na module above has the name of a component with an ending more, so an "
      + "import of ./list.svelte may read either: rename the module, for what it holds (list.svelte.ts to "
      + "list-state.svelte.ts), and the imports of it")
}

/// Gives the copy each package.json above a file and each node_modules, its packages linked. One that is a folder of the
/// repository itself, as a workspace links it, is the copy's, so that its components are read there too.
private func copyPackages(of files: [String], root: String, in folder: String) throws {
  var above: Set<String> = [""]
  for file in files {
    var place = folderHolding(file)
    while above.insert(place).inserted { place = folderHolding(place) }
  }
  for place in above {
    let (from, to) = place.isEmpty ? (root, folder) : ("\(root)/\(place)", "\(folder)/\(place)")
    if FileManager.default.fileExists(atPath: "\(from)/package.json") {
      try FileManager.default.copyItem(
        atPath: "\(from)/package.json", toPath: "\(to)/package.json")
    }
    try linkEach(of: "\(from)/node_modules", in: "\(to)/node_modules") { package in
      guard try isLink(package), isFolder(package) else { return package }
      let stands = try whereItStands(package)
      guard stands.hasPrefix("\(root)/"), !stands.contains("/node_modules/") else { return package }
      let name = String(stands.dropFirst(root.count + 1))
      return above.contains(name) ? "\(folder)/\(name)" : package
    }
  }
}

/// `svelte/elements` with the handler of an event declared to give nothing. Svelte declares it `=> any`, which takes one
/// that gives a promise, and nothing awaits it.
func elementsWhoseHandlersGiveNothing(svelte: String) throws -> String {
  let file = "\(svelte)/elements.d.ts"
  let text = try textOfAll(ofFile: file)
  let line = "\n) => any;\n"
  if text.ranges(of: line).count == 1 {
    return text.replacingOccurrences(of: line, with: "\n) => void;\n")
  }
  struct Package: Decodable { let version: String }
  let version = try JSONDecoder().decode(
    Package.self, from: try bytes(ofFile: "\(svelte)/package.json")
  ).version
  throw Refused(
    "node_modules/svelte/elements.d.ts of svelte \(version) does not hold the line `) => any;` once, the end of its type "
      + "EventHandler, so an event's handler that gives a promise nobody awaits would pass: where the file is not as npm "
      + "installed it, delete node_modules and run npm ci; else svelte declares its handlers another way, which "
      + "elementsWhoseHandlersGiveNothing in OneGate's Sources/OneGate/SvelteCopy.swift has to follow: until it does, "
      + "keep svelte at the version before")
}

/// Writes the copy's tsconfig.json at its root, where every file of the program finds it. It extends the repository's own,
/// and each path of its compilerOptions is the same place in the copy, or in a package where that stands.
private func writeConfiguration(
  of project: ProjectOfTsc, _ written: WrittenConfiguration, root: String, in folder: String,
  naming files: [String], elements: String
) throws {
  func placed(_ value: Any) -> Any {
    switch value {
    case let path as String:
      let whole = URL(fileURLWithPath: path).standardized.path
      guard whole == root || whole.hasPrefix("\(root)/"), !whole.contains(inPackages) else {
        return whole
      }
      return folder + whole.dropFirst(root.count)
    case let list as [Any]: return list.map(placed)
    case let paths as [String: Any]: return paths.mapValues(placed)
    default: return value
    }
  }
  let place = folderHolding(project.name)
  var options = written.optionsThatHoldPaths(from: place.isEmpty ? root : "\(root)/\(place)")
    .mapValues(placed)
  var paths = options["paths"] as? [String: Any] ?? [:]
  paths["svelte/elements"] = [elements]
  options["paths"] = paths
  // each file that `types` names is in the program's list
  options["types"] = [String]()
  options["allowArbitraryExtensions"] = true
  try JSONSerialization.data(withJSONObject: [
    "extends": "\(root)/\(project.name)", "contentMappers": [String](), "files": files,
    "include": [String](), "compilerOptions": options,
  ]).write(to: URL(fileURLWithPath: "\(folder)/tsconfig.json"))
}

extension CopyOfAProgram {
  /// The finding with its words about the TypeScript made of a component said of the component.
  func inTheRepositorysNames(_ diagnostic: DiagnosticOfOxlint) -> DiagnosticOfOxlint {
    func name(_ path: String) -> String { (path as NSString).lastPathComponent }
    let made = Set(components.keys.map(name)).subtracting(others.map(name))
    func named(_ words: String) -> String {
      words.replacingOccurrences(of: "\(folder)/", with: "")
        .replacing(/[^\s"'`()\/]+\.svelte\.ts\b/) { found in
          made.contains(String(found.output)) ? found.output.dropLast(3) : found.output
        }
    }
    var diagnostic = diagnostic
    diagnostic.message = named(diagnostic.message)
    diagnostic.help = diagnostic.help.map(named)
    return diagnostic
  }
}
