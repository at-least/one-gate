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
    return try extended.compactMap { Self.file(extended: $0, from: folderHolding(file)) }
      .flatMap { try layers(of: $0, below: below + [file], root: root) }
      + [Layer(file: file, written: written)]
  }

  /// The file that `extends` names: by its path, `.json` left out or not, or by a package's name, the file in it or not.
  private static func file(extended name: String, from folder: String) -> String? {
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
      if let found = file(isFolder(package) ? "\(package)/tsconfig.json" : package) { return found }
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

  /// What is written with `${configDir}`, which tsc takes for the folder of the tsconfig.json it is given, as another
  /// tsconfig.json has to write it to mean `folder`, that of this one.
  func whatNamesItsFolder(_ folder: String) -> [String: Any] {
    let variable = "${configDir}"
    func inFull(_ value: Any, from writer: String) -> Any {
      switch value {
      case let path as String where path.hasPrefix(variable):
        folder + path.dropFirst(variable.count)
      // beside one that is, so it is written in full too: a path is read from the file it stands in
      case let path as String where !path.hasPrefix("/"): "\(writer)/\(path)"
      case let list as [Any]: list.map { inFull($0, from: writer) }
      case let paths as [String: Any]: paths.mapValues { inFull($0, from: writer) }
      default: value
      }
    }
    func holds(_ value: Any) -> Bool {
      switch value {
      case let path as String: path.hasPrefix(variable)
      case let list as [Any]: list.contains(where: holds)
      case let paths as [String: Any]: paths.values.contains(where: holds)
      default: false
      }
    }
    var ours: [String: Any] = [:]
    var options: [String: Any] = [:]
    for layer in layers {
      let writer = folderHolding(layer.file)
      for key in ["files", "include", "exclude"] {
        if let value = layer.written[key] {
          ours[key] = holds(value) ? inFull(value, from: writer) : nil
        }
      }
      for (key, value) in layer.written["compilerOptions"] as? [String: Any] ?? [:] {
        options[key] = holds(value) ? inFull(value, from: writer) : nil
      }
    }
    if !options.isEmpty { ours["compilerOptions"] = options }
    return ours
  }
}
