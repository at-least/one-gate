import Foundation

/// A tsconfig.json as it is written, with each that it extends: what tsc does not tell of one, as of an include that finds
/// nothing, or reads from the folder of the file it is given, which is OneGate's own where components are read.
struct WrittenConfiguration {
  /// In the order in which tsc lays one over another, so the tsconfig.json itself is the last.
  private let layers: [Layer]
  private struct Layer {
    /// The absolute path of the file.
    let file: String
    let written: [String: Any]
  }

  /// Whatever JSON holds, as JSONSerialization gives it, which reads no comment on Linux.
  private struct Written: Decodable {
    let value: Any

    init(from decoder: any Decoder) throws {
      let held = try decoder.singleValueContainer()
      if let list = try? held.decode([Written].self) {
        value = list.map(\.value)
      } else if let object = try? held.decode([String: Written].self) {
        value = object.mapValues(\.value)
      } else if let text = try? held.decode(String.self) {
        value = text
      } else if let truth = try? held.decode(Bool.self) {
        value = truth
      } else if held.decodeNil() {
        value = NSNull()
      } else {
        value = try held.decode(Double.self)
      }
    }
  }

  /// Reads `project` of the repository at `root`. One it extends that is not found is tsc's to tell.
  init(_ project: String, root: String) throws {
    layers = try Self.layers(of: "\(root)/\(project)", below: [], root: root)
  }

  private static func layers(of file: String, below: [String], root: String) throws -> [Layer] {
    // tsc tells one that extends itself
    if below.contains(file) { return [] }
    let named = pathInTheRepository(file, root: root)
    let written: [String: Any]
    do {
      let decoder = JSONDecoder()
      // tsc takes comments and a comma after the last of a list
      decoder.allowsJSON5 = true
      written = try decoder.decode([String: Written].self, from: try bytes(ofFile: file))
        .mapValues(\.value)
    } catch let error as DecodingError {
      throw Refused("\(named) cannot be read as a tsconfig.json (\(error)): mend it")
    }
    let extended =
      written["extends"] as? [String] ?? (written["extends"] as? String).map { [$0] } ?? []
    return try extended.compactMap { try Self.file(extended: $0, from: folderHolding(file)) }
      .flatMap { try layers(of: $0, below: below + [file], root: root) }
      + [Layer(file: file, written: written)]
  }

  /// The file that `extends` names: by its path, `.json` left out or not, or by a package's name, the file in it or not.
  private static func file(extended name: String, from folder: String) throws -> String? {
    func file(_ path: String) -> String? {
      [path, "\(path).json"].first {
        FileManager.default.fileExists(atPath: $0) && !isFolder($0)
      }
    }
    if name.hasPrefix("/") { return file(name) }
    if name.hasPrefix(".") {
      return file(URL(fileURLWithPath: "\(folder)/\(name)").standardized.path)
    }
    var above = folder
    while above.count > 1 {
      let package = "\(above)/node_modules/\(name)"
      if let found = file(isFolder(package) ? "\(package)/tsconfig.json" : package) {
        // one of a workspace is a link to its own folder, from which tsc reads what it writes
        return "\(try whereItStands(folderHolding(found)))/\((found as NSString).lastPathComponent)"
      }
      above = folderHolding(above)
    }
    return nil
  }

  /// What tsc has of a key beside compilerOptions, and the file that writes it: the last of them does.
  func last(_ key: String) -> (value: Any, file: String)? {
    layers.last { $0.written[key] != nil }.flatMap { layer in
      layer.written[key].map { ($0, layer.file) }
    }
  }

  /// tsc takes references from the tsconfig.json itself alone.
  var hasReferences: Bool { layers.last?.written["references"] != nil }

  /// What another tsconfig.json that extends this one, and stands elsewhere, has to write to mean what it means in
  /// `folder`, its own: tsc takes `${configDir}` for the folder of the tsconfig.json it is given, and looks for a file that
  /// `types` names from there too.
  func whatNamesItsFolder(_ folder: String) -> [String: Any] {
    var ours: [String: Any] = [:]
    for key in ["files", "include", "exclude"] {
      if let (value, file) = last(key), namesTheFolder(value) {
        ours[key] = inFull(value, writtenIn: file, folder: folder)
      }
    }
    var options = optionsThatHoldPaths(from: folder, where: namesTheFolder)
    // with typeRoots written tsc looks in those alone, whose places hold for each tsconfig.json
    if lastOption("typeRoots") == nil, let (types, _) = lastOption("types"),
      let names = types as? [String], names.contains(where: isRelative)
    {
      options["types"] = names.map { isRelative($0) ? "\(folder)/\($0)" : $0 }
    }
    if !options.isEmpty { ours["compilerOptions"] = options }
    return ours
  }

  /// The options of compilerOptions that hold paths, each path in full; `folder` is that of the tsconfig.json itself.
  func optionsThatHoldPaths(from folder: String, where isAsked: (Any) -> Bool = { _ in true })
    -> [String: Any]
  {
    var options: [String: Any] = [:]
    for key in optionsOfPaths {
      if let (value, file) = lastOption(key), isAsked(value) {
        options[key] = inFull(value, writtenIn: file, folder: folder)
      }
    }
    return options
  }

  /// `paths` as `tsc --showConfig` prints them of one that extends this one with what `whatNamesItsFolder` gives.
  func pathsAsShown(from folder: String) -> [String: [String]] {
    let ours = optionsThatHoldPaths(from: folder, where: namesTheFolder)["paths"]
    return (ours ?? lastOption("paths")?.value) as? [String: [String]] ?? [:]
  }

  /// What tsc has of an option, and the file that writes it; one that is null is as one not written.
  private func lastOption(_ key: String) -> (value: Any, file: String)? {
    for layer in layers.reversed() {
      if let value = (layer.written["compilerOptions"] as? [String: Any])?[key] {
        return value is NSNull ? nil : (value, layer.file)
      }
    }
    return nil
  }
}

private let variableOfTheFolder = "${configDir}"

/// The compilerOptions that tsc reads as paths, from the folder of the file that writes them.
private let optionsOfPaths = [
  "declarationDir", "outDir", "paths", "rootDir", "rootDirs", "tsBuildInfoFile", "typeRoots",
]

private func namesTheFolder(_ value: Any) -> Bool {
  switch value {
  case let path as String: path.hasPrefix(variableOfTheFolder)
  case let list as [Any]: list.contains(where: namesTheFolder)
  case let paths as [String: Any]: paths.values.contains(where: namesTheFolder)
  default: false
  }
}

/// Whether `types` names a file and no package.
private func isRelative(_ name: String) -> Bool { name.hasPrefix("./") || name.hasPrefix("../") }

private func inFull(_ value: Any, writtenIn file: String, folder: String) -> Any {
  switch value {
  case let path as String where path.hasPrefix(variableOfTheFolder):
    folder + path.dropFirst(variableOfTheFolder.count)
  case let path as String where !path.hasPrefix("/"): "\(folderHolding(file))/\(path)"
  case let list as [Any]: list.map { inFull($0, writtenIn: file, folder: folder) }
  case let paths as [String: Any]:
    paths.mapValues { inFull($0, writtenIn: file, folder: folder) }
  default: value
  }
}
