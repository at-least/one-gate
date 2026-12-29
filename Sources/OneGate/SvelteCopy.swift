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

/// The name of the TypeScript made of a component, by which `./Row.svelte` finds it.
private func made(of component: String) -> String { "\(component).ts" }

/// Copies the files of `project`'s program, `listed` by their whole paths. Every one is named in the copy's tsconfig.json,
/// so that its program is that one whatever `include`, `files` and `types` say; `paths`, `lib` and the rest it has from
/// the repository's, copied each at its own place.
func copyOfAProgram(
  _ project: ProjectOfTsc, _ ofComponents: ProjectOfComponents, listed: [String], repository: String
) throws -> CopyOfAProgram {
  let root = try whereItStands(repository)
  let inPackages = "/node_modules/"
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
    components.map { ($0, "\(folder)/\(made(of: $0))") }, tools: ofComponents.tools,
    environment: project.environment, root: root)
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
  let configuration = try CopiedConfiguration(project, root: root, in: folder)
  try configuration.write(naming: files, elements: elements)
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

/// A value of a tsconfig.json, whose comments JSONSerialization reads on macOS alone.
private enum WrittenValue: Codable {
  case truth(Bool)
  case number(Double)
  case text(String)
  case list([WrittenValue])
  case object([String: WrittenValue])
  case null

  init(from decoder: any Decoder) throws {
    let value = try decoder.singleValueContainer()
    if value.decodeNil() {
      self = .null
    } else if let truth = try? value.decode(Bool.self) {
      self = .truth(truth)
    } else if let number = try? value.decode(Double.self) {
      self = .number(number)
    } else if let text = try? value.decode(String.self) {
      self = .text(text)
    } else if let list = try? value.decode([WrittenValue].self) {
      self = .list(list)
    } else {
      self = .object(try value.decode([String: WrittenValue].self))
    }
  }

  func encode(to encoder: any Encoder) throws {
    var value = encoder.singleValueContainer()
    switch self {
    case .truth(let truth): try value.encode(truth)
    case .number(let number): try value.encode(number)
    case .text(let text): try value.encode(text)
    case .list(let list): try value.encode(list)
    case .object(let object): try value.encode(object)
    case .null: try value.encodeNil()
    }
  }
}

/// A tsconfig.json of the repository and those it extends there, copied each to its own place under another name, as the
/// copy has one tsconfig.json alone.
private struct CopiedConfiguration {
  private let folder: String
  private let project: String
  /// Each file copied, by its path in the repository.
  private var copied: [String: (name: String, paths: Paths?)] = [:]
  /// What `paths` holds, from the place of the file that writes it, which `tsc --showConfig` does not tell.
  private var paths: Paths?
  /// Whether one is extended that is not copied, as a package has it.
  private var extendsAPackage = false

  private typealias Paths = (values: [String: [String]], place: String)

  init(_ project: ProjectOfTsc, root: String, in folder: String) throws {
    self.folder = folder
    self.project = project.name
    paths = try copy(project.name, root: root)
    if !extendsAPackage { return }
    let (_, shown, _) = try attempt(
      [try PinnedTool.tsc.fetched()] + project.words + ["--showConfig"], in: root,
      environment: project.environment)
    if try ShownConfiguration(shown).options["paths"] as? [String: [String]] != paths?.values {
      throw Refused(
        "\(project.name) has its paths from a package that it extends, and oxlint reads the components in a copy of the "
          + "repository, where their places are not known: write the paths in \(project.name) itself"
      )
    }
  }

  /// Copies the file and those it extends, and gives the `paths` it has.
  private mutating func copy(_ file: String, root: String) throws -> Paths? {
    if let already = copied[file] { return already.paths }
    let place = folderHolding(file)
    let name = "\(place.isEmpty ? "" : "\(place)/")\(copied.count).of-the-repository.json"
    copied[file] = (name, nil)
    let decoder = JSONDecoder()
    // tsc takes comments and a comma after the last of a list
    decoder.allowsJSON5 = true
    var written = try decoder.decode(
      [String: WrittenValue].self, from: try bytes(ofFile: "\(root)/\(file)"))
    for key in ["contentMappers", "include", "exclude", "files", "references"] {
      written[key] = nil
    }
    var paths: Paths?
    let extended: [String] =
      switch written["extends"] {
      case .text(let one)?: [one]
      case .list(let some)?: some.compactMap { if case .text(let one) = $0 { one } else { nil } }
      default: []
      }
    if !extended.isEmpty {
      let copies = try extended.map { name in
        let whole =
          name.hasPrefix(".")
          ? URL(fileURLWithPath: "\(root)/\(place)/\(name)").standardized.path : name
        guard whole.hasPrefix("\(root)/"), !whole.contains("/node_modules/") else {
          extendsAPackage = true
          return whole
        }
        let path =
          FileManager.default.fileExists(atPath: whole) && !isFolder(whole)
          ? whole : "\(whole).json"
        let within = String(path.dropFirst(root.count + 1))
        // of two that write it, the last one's is taken
        paths = try copy(within, root: root) ?? paths
        return "\(folder)/\(copied[within]?.name ?? within)"
      }
      written["extends"] = .list(copies.map(WrittenValue.text))
    }
    if case .object(let options)? = written["compilerOptions"],
      case .object(let own)? = options["paths"]
    {
      let values = own.mapValues { places -> [String] in
        guard case .list(let some) = places else { return [] }
        return some.compactMap { if case .text(let one) = $0 { one } else { nil } }
      }
      paths = (values, place)
    }
    copied[file] = (name, paths)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    let text = String(decoding: try encoder.encode(written), as: UTF8.self)
    let copy = "\(folder)/\(name)"
    try FileManager.default.createDirectory(
      atPath: folderHolding(copy), withIntermediateDirectories: true)
    try Data(withTheProjectsPlace(text).utf8).write(to: URL(fileURLWithPath: copy))
    return paths
  }

  /// `${configDir}` is the folder of the tsconfig.json that is read, which in the copy is another.
  private func withTheProjectsPlace(_ text: String) -> String {
    let place = folderHolding(project)
    return text.replacingOccurrences(
      of: "${configDir}", with: place.isEmpty ? folder : "\(folder)/\(place)")
  }

  /// Writes the copy's tsconfig.json at its root, where every file of the program finds it.
  func write(naming files: [String], elements: String) throws {
    var all = ["svelte/elements": [elements]]
    if let paths {
      for (name, places) in paths.values where name != "svelte/elements" {
        all[name] = places.map(withTheProjectsPlace).map {
          $0.hasPrefix("/") ? $0 : "\(folder)/\(paths.place)/\($0)"
        }
      }
    }
    try JSONSerialization.data(withJSONObject: [
      "extends": "\(folder)/\(copied[project]?.name ?? project)", "files": files,
      "include": [String](),
      "compilerOptions": [
        "paths": all,
        // each file that `types` names is in the program's list
        "types": [String](),
        "allowArbitraryExtensions": true,
      ],
    ]).write(to: URL(fileURLWithPath: "\(folder)/tsconfig.json"))
  }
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
