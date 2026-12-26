import Foundation
import Yams

/// The settings as a project.yml writes them once, for every target, the text a refusal gives to paste.
let standardXcodeSettingsWritten =
  "settings:\n  base:\n"
  + standardXcodeSettings.map {
    "    \($0.key): \($0.key == "SWIFT_VERSION" ? "\"\($0.value)\"" : $0.value)"
  }
  .joined(separator: "\n")

private func lowest(_ system: String) -> Int {
  lowestSystems.first { $0.key == system }?.value ?? 0
}

private func deploymentFix(_ system: String) -> String {
  "delete it there, and write the version once, at the top of the project.yml, this one or newer:\n"
    + "options:\n  deploymentTarget:\n    \(system): \"\(lowest(system)).0\""
}

/// Why OTHER_SWIFT_FLAGS is off the standard: it holds Xcode's own flags (a test bundle's `-plugin-path` and
/// `-module-alias`) and compilation conditions (`-D NAME`) alone, as a flag may take back what the settings give.
private func flagsOffTheStandard(_ flags: String) -> [String] {
  var off: [String] = []
  var words = flags.split(whereSeparator: \.isWhitespace).map(String.init)[...]
  while let word = words.popFirst() {
    if word == "$(inherited)" || (word.hasPrefix("-D") && word.count > 2) { continue }
    if ["-plugin-path", "-module-alias", "-D"].contains(word) {
      _ = words.popFirst()
      continue
    }
    off.append(word)
  }
  return off
}

/// The settings a target resolved to in a configuration, as `xcodebuild -showBuildSettings -json` gives them.
struct ResolvedXcodeTarget: Equatable {
  let target: String
  let configuration: String
  let settings: [String: String]
}

/// Why each target of a project is not built to the standard, as `target (configuration): reason`.
func xcodeTargetsOffTheStandard(_ targets: [ResolvedXcodeTarget]) -> [String] {
  targets.flatMap { resolved in
    let named = "target \(resolved.target) (\(resolved.configuration))"
    var reasons = standardXcodeSettings.compactMap { setting -> String? in
      let value = resolved.settings[setting.key]
      let meets =
        setting.key == "SWIFT_VERSION" ? ["6", "6.0"].contains(value) : value == setting.value
      return meets
        ? nil : "\(named) resolves \(setting.key) to \(value ?? "nothing"), not \(setting.value)"
    }
    // any value but Xcode's default NO, as no spelling of it is the standard's
    if let suppress = resolved.settings["SWIFT_SUPPRESS_WARNINGS"], !["", "NO"].contains(suppress) {
      reasons.append("\(named) sets SWIFT_SUPPRESS_WARNINGS: delete it")
    }
    // Xcode gives each group as -Wwarning <group>, which takes it back where it stands after -warnings-as-errors; Xcode
    // 27.2 writes it before, where it does nothing, and an order of Xcode's own is nothing to rest on
    if let groups = resolved.settings["SWIFT_WARNINGS_AS_WARNINGS_GROUPS"], !groups.isEmpty {
      reasons.append(
        "\(named) keeps warnings from being errors by SWIFT_WARNINGS_AS_WARNINGS_GROUPS \(groups): delete the setting, "
          + "and mend what then warns")
    }
    let off = flagsOffTheStandard(resolved.settings["OTHER_SWIFT_FLAGS"] ?? "")
    if !off.isEmpty {
      reasons.append(
        "\(named) gives OTHER_SWIFT_FLAGS \(off.joined(separator: " ")): delete them, as it holds compilation "
          + "conditions (-D NAME) alone")
    }
    let platforms = (resolved.settings["SUPPORTED_PLATFORMS"] ?? "").split(separator: " ")
    for (system, setting, platform) in lowestSystemSettings
    where platforms.contains(Substring(platform)) {
      let version = resolved.settings[setting]
      if !isAtLeast(lowest(system), version) {
        reasons.append(
          "\(named) is for \(system) \(version ?? "of no version"): \(deploymentFix(system))")
      }
    }
    if let exec = resolved.settings["SWIFT_EXEC"], !exec.isEmpty {
      reasons.append("\(named) compiles Swift by SWIFT_EXEC \(exec): delete it")
    }
    return reasons
  }
}

/// An Xcode project or workspace git holds: refused, as a project is written as XcodeGen's project.yml alone, which
/// OneGate generates to read. Of the files the standard reads (`filesWrittenByHand`), as each list below.
func xcodeProjectsHeld(repository: String, frozen: Set<String>) throws -> [String] {
  try filesWrittenByHand(
    endingIn: ["/project.pbxproj", "/contents.xcworkspacedata"], repository: repository,
    frozen: frozen
  )
  .map { path in
    let parts = path.split(separator: "/")
    let bundle =
      parts.firstIndex { $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace") } ?? parts
      .endIndex - 1
    return parts[...bundle].joined(separator: "/")
  }
  .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
}

#if os(macOS)
  /// Each target of the project `spec` (a project.yml, its path whole) resolves to, in every configuration: generated
  /// by xcodegen into a folder of the run's own, the spec read where it is so its paths hold, then read by xcodebuild
  /// with its derived data in that folder too. It is asked of the project without its packages: they give no setting
  /// the standard reads, and before each answer xcodebuild resolves them, which writes the Package.resolved of a package
  /// in the repository. A Swift file's own compiler flags, which no target's settings show, are refused.
  func resolvedXcodeTargets(spec: String) throws -> [ResolvedXcodeTarget] {
    try inFolder { folder in
      try run(
        ["xcodegen", "generate", "--quiet", "--spec", spec, "--project", folder],
        output: .ofThisProcess, errors: .ofThisProcess)
      let project = try names(inFolder: folder).filter {
        $0.hasSuffix(".xcodeproj")
      }
      guard let project = project.first.map({ "\(folder)/\($0)" }) else {
        throw Refused("xcodegen made no project of \(spec): give it a project.yml that names one")
      }
      let pbxproj = "\(project)/project.pbxproj"
      guard
        let written = GeneratedXcodeProject(
          try bytes(ofFile: pbxproj))
      else {
        throw Refused(
          "xcodegen wrote a project of \(spec) that OneGate cannot read, as it is no property list of objects: read what "
            + "xcodegen generate --spec \(spec) writes")
      }
      if written.givesASwiftFileFlagsOfItsOwn {
        throw Refused(
          "\(spec) gives a Swift file compiler flags of its own (compilerFlags), which take it off the standard: "
            + "delete them")
      }
      try written.withoutPackages(
        generatedIn: folder, ofASpecIn: folderHolding(spec)
      ).propertyList().write(to: URL(fileURLWithPath: pbxproj))
      let derived = ["-IDECustomDerivedDataLocation=\(folder)/derived"]
      let listed = try answer(["xcodebuild", "-list", "-json", "-project", project] + derived)
      guard let list = try JSONSerialization.jsonObject(with: Data(listed.utf8)) as? [String: Any],
        let configurations = (list["project"] as? [String: Any])?["configurations"] as? [String],
        !configurations.isEmpty
      else { throw Refused("xcodebuild -list gave no configurations of \(spec): \(listed)") }
      return try configurations.flatMap { configuration in
        let shown = try answer(
          [
            "xcodebuild", "-showBuildSettings", "-json", "-project", project, "-alltargets",
            "-configuration",
            configuration,
          ] + derived)
        guard
          let entries = try JSONSerialization.jsonObject(with: Data(shown.utf8))
            as? [[String: Any]],
          !entries.isEmpty
        else {
          throw Refused(
            "xcodebuild -showBuildSettings gave no targets of \(spec) in \(configuration): \(shown)"
          )
        }
        return try entries.map { entry in
          guard let target = entry["target"] as? String,
            let settings = entry["buildSettings"] as? [String: String]
          else {
            throw Refused(
              "xcodebuild -showBuildSettings gave a target of \(spec) OneGate cannot read: \(entry)"
            )
          }
          return ResolvedXcodeTarget(
            target: target, configuration: configuration, settings: settings)
        }
      }
      // xcodebuild lists a target once for each scheme that builds it
      .reduce(into: [ResolvedXcodeTarget]()) { if !$0.contains($1) { $0.append($1) } }
    }
  }
#endif

/// A project.pbxproj xcodegen wrote, read as the property list it is: its objects by their ids, each naming others by
/// theirs.
struct GeneratedXcodeProject {
  private var list: [String: Any]
  private var objects: [String: [String: Any]]

  /// Nil where `pbxproj` is no property list of objects.
  init?(_ pbxproj: Data) {
    guard
      let list = try? unsafe PropertyListSerialization.propertyList(from: pbxproj, format: nil)
        as? [String: Any],
      let objects = list["objects"] as? [String: [String: Any]]
    else { return nil }
    self.list = list
    self.objects = objects
  }

  /// In XML, which xcodebuild reads as well: no Foundation writes the format xcodegen does.
  func propertyList() throws -> Data {
    try PropertyListSerialization.data(
      fromPropertyList: list.merging(["objects": objects]) { $1 }, format: .xml, options: 0)
  }

  /// Whether a Swift file is built with compiler flags no other file is.
  var givesASwiftFileFlagsOfItsOwn: Bool {
    objects.values.contains { object in
      guard object["isa"] as? String == "PBXBuildFile",
        (object["settings"] as? [String: Any])?["COMPILER_FLAGS"] != nil,
        let file = (object["fileRef"] as? String).flatMap({ objects[$0] })
      else { return false }
      return ["name", "path"].contains { (file[$0] as? String)?.hasSuffix(".swift") == true }
    }
  }

  /// The project without its packages, local and remote: their references, their products, what builds or depends on one
  /// of those, and each mention in a list. A local package's folder goes too, as xcodegen writes it as a file as well, by
  /// which xcodebuild finds the package again; it is known by the package's path alone, as a folder of an app's resources
  /// is a file of the same kind. `folder` is the one the project was generated in and `specs` the spec's: a package's path
  /// is written as the spec gives it, and its folder's from either, as xcodegen's version has it.
  func withoutPackages(generatedIn folder: String, ofASpecIn specs: String) -> Self {
    func whole(_ path: Any?, from base: String) -> String? {
      guard let path = path as? String else { return nil }
      return URL(
        fileURLWithPath: path, relativeTo: URL(fileURLWithPath: base, isDirectory: true)
      ).standardizedFileURL.path
    }
    func ids(where isOne: ([String: Any]) -> Bool) -> Set<String> {
      Set(objects.filter { isOne($0.value) }.keys)
    }
    let folders = Set(
      objects.values.filter { $0["isa"] as? String == "XCLocalSwiftPackageReference" }
        .compactMap { whole($0["relativePath"], from: specs) })
    let packages = ids { object in
      switch object["isa"] as? String {
      case "XCLocalSwiftPackageReference", "XCRemoteSwiftPackageReference",
        "XCSwiftPackageProductDependency":
        return true
      case "PBXFileReference":
        return object["sourceTree"] as? String == "SOURCE_ROOT"
          && [folder, specs].contains { base in
            whole(object["path"], from: base).map(folders.contains) == true
          }
      default: return false
      }
    }
    let gone = packages.union(
      ids { object in
        ["PBXBuildFile", "PBXTargetDependency"].contains(object["isa"] as? String)
          && ["productRef", "fileRef"].contains { key in
            (object[key] as? String).map(packages.contains) == true
          }
      })
    var left = self
    left.objects = objects.filter { !gone.contains($0.key) }.mapValues { object in
      object.mapValues { value in
        (value as? [String]).map { $0.filter { !gone.contains($0) } } ?? value
      }
    }
    return left
  }
}

/// Why a spec's text is off the standard, on every system and before xcodegen runs it: the settings are this one
/// file's, so it includes no other, names no xcconfig, runs no command and reads no environment (`${…}`), compiles
/// Swift by no build rule, and sets no guarded setting under a condition (`[sdk=…]`) or to another setting's value
/// (`$(…)`), which `xcodebuild -showBuildSettings` resolves for the default platform alone. The spec is read as xcodegen
/// reads it (`parsedYAML`, `entries(of:)`): a value is its whole node, over any lines, an alias's is its anchor's and a
/// merge key's keys are the mapping's own. Each reason names the line its key or value is written on.
func xcodeSpecOffTheStandard(_ text: String) -> [String] {
  let root: Node?
  do throws(YAMLNotParsed) {
    root = try parsedYAML(text, by: xcodegenResolver)
  } catch {
    return [
      "does not parse as YAML (\(error.said)), as OneGate reads it by libyaml, the parser xcodegen reads it by: "
        + "mend it there"
    ]
  }
  var found: [(line: Int, reason: String)] = []
  func add(_ line: Int, _ reason: String) {
    if !found.contains(where: { $0 == (line, reason) }) { found.append((line, reason)) }
  }
  func visit(_ node: Node, top: Bool) {
    switch node {
    case .sequence(let sequence):
      for each in sequence { visit(each, top: false) }
    case .mapping(let mapping):
      for entry in entries(of: mapping) {
        for (line, reason) in keyOffTheStandard(entry, top: top) { add(line, reason) }
        visit(entry.value, top: false)
      }
    case .scalar, .alias:
      break
    }
  }
  guard let root else { return [] }
  // in any key or value, as xcodegen reads the environment into each
  for scalar in scalars(in: root) where scalar.string.contains("${") {
    add(scalar.mark?.line ?? 0, "reads the environment (${…}): write the value")
  }
  visit(root, top: true)
  return found.enumerated().sorted { ($0.element.line, $0.offset) < ($1.element.line, $1.offset) }
    .map { "line \($0.element.line) \($0.element.reason)" }
}

/// The name xcodegen gives a key: KEY:REPLACE is KEY where it lays a target onto its template or a spec onto one it
/// includes.
func xcodegenName(_ entry: YAMLEntry) -> String {
  let replace = ":REPLACE"
  return entry.name.hasSuffix(replace) ? String(entry.name.dropLast(replace.count)) : entry.name
}

/// Why one key of a spec, with its value, is off the standard, at the lines they are written on. `top`: a key of the
/// spec's own mapping, where `include` is read.
private func keyOffTheStandard(_ entry: YAMLEntry, top: Bool) -> [(Int, String)] {
  let (name, at) = (xcodegenName(entry), entry.line)
  var reasons: [(Int, String)] = []
  if top, name == "include" {
    reasons.append((at, "includes another spec: write its settings here"))
  }
  if name == "configFiles" { reasons.append((at, "names an xcconfig: write its settings here")) }
  if ["preGenCommand", "postGenCommand"].contains(name) {
    reasons.append((at, "runs a command as the project is generated: delete it"))
  }
  if name == "buildRules" { reasons.append((at, "gives a build rule: delete it")) }
  for setting in guardedXcodeSettings where name.hasPrefix("\(setting)[") {
    reasons.append((at, "sets \(setting) under a condition: set it once, unconditioned"))
  }
  if name == "deploymentTarget" {
    if case .mapping(let systems) = entry.value {
      for system in entries(of: systems) {
        if let refused = versionOffTheStandard(
          system, of: xcodegenName(system), isUnderDeploymentTarget: true)
        {
          reasons.append(refused)
        }
      }
    } else if yamlString(entry.value)?.isEmpty != true {
      // a list, or a version that names no system; an empty value gives the target none
      reasons.append(
        (
          at,
          "gives a target a deploymentTarget of its own, whose system it does not name: write its system's "
            + "version once, under options, or where this target alone needs a newer one, settings: "
            + "IPHONEOS_DEPLOYMENT_TARGET (MACOSX_… for a Mac's)"
        ))
    }
  }
  let system = lowestSystemSettings.first { $0.setting == name }?.system
  let versionRefused = system.flatMap {
    versionOffTheStandard(entry, of: $0, isUnderDeploymentTarget: false)
  }
  if let versionRefused { reasons.append(versionRefused) }
  // a deployment target with no version is refused above, for that
  guard guardedXcodeSettings.contains(name), versionRefused == nil else { return reasons }
  let others = scalars(in: entry.value).filter {
    $0.string.replacingOccurrences(of: "$(inherited)", with: "").contains("$(")
  }
  if !others.isEmpty {
    reasons.append(
      (at, "gives \(name) another setting's value (\(yamlWritten(entry.value))): write the value"))
  }
  return reasons
}

/// Why the lowest system an entry gives `system` (`iOS` or `macOS`), under a `deploymentTarget` or as the setting of
/// that system, is off the standard: no version, or an older one than `lowestSystems`. The version is the one xcodegen takes
/// (`xcodegenText`), so `MACOSX_DEPLOYMENT_TARGET: 016` is macOS 14; a whole number under a `deploymentTarget` is refused,
/// as xcodegen reads a version there from a string or a float alone and leaves a whole number out. One read from
/// another setting (`$(…)`) is left to the check of a guarded setting's value.
private func versionOffTheStandard(
  _ entry: YAMLEntry, of system: String, isUnderDeploymentTarget: Bool
) -> (Int, String)? {
  guard lowestSystemSettings.contains(where: { $0.system == system }) else { return nil }
  let written = yamlString(entry.value)
  if written?.contains("$(") == true { return nil }
  if isUnderDeploymentTarget, hasTag(entry.value, .int) {
    return (
      entry.line,
      "gives \(entry.name) the whole number \(yamlWritten(entry.value)), which xcodegen leaves out of a "
        + "deploymentTarget, as it reads a version there from a string or a float alone, so the target would be for "
        + "the newest \(system) of its SDK: write the version quoted, this one or newer: \(entry.name): "
        + "\"\(lowest(system)).0\""
    )
  }
  guard let version = xcodegenText(entry.value), version.contains(/^\d+(?:\.\d+)*$/) else {
    return (
      entry.line,
      "gives \(entry.name) no version (\(yamlWritten(entry.value))): write one, as \(entry.name): "
        + "\"\(lowest(system)).0\""
    )
  }
  let readFrom = version == written ? "" : " (xcodegen reads \(written ?? "") as \(version))"
  return isAtLeast(lowest(system), version)
    ? nil : (entry.line, "is for \(system) \(version)\(readFrom): \(deploymentFix(system))")
}

/// The text xcodegen gives a scalar of a spec it reads by `xcodegenResolver`, as it writes a setting's value into the
/// project: a string as written (`"016"` stays 016), a whole number in decimal (`016` is 14, `0x12` 18, `18_0` 180)
/// and a float as Swift prints it (`018` is 18.0, `16.10` 16.1, `1e1` 10.0). Nil for any other value: a list, a
/// mapping, `true`.
func xcodegenText(_ node: Node) -> String? {
  guard case .scalar(let scalar) = node else { return nil }
  if hasTag(node, .str) { return scalar.string }
  if hasTag(node, .int) { return Int.construct(from: scalar).map { String($0) } }
  if hasTag(node, .float) { return Double.construct(from: scalar).map { String($0) } }
  return nil
}

/// Why the Xcode projects of the repository are off the standard: each spec's text, and on macOS its targets as
/// they resolve; elsewhere only macOS has Xcode.
func xcodeProjectsOffTheStandard(repository: String, frozen: Set<String>) throws -> [String] {
  let specs = try xcodeSpecs(repository: repository, frozen: frozen)
  let written = try specs.flatMap { spec in
    xcodeSpecOffTheStandard(try textOfAll(ofFile: "\(repository)/\(spec)"))
      .map {
        "\(spec): \($0)"
      }
  }
  guard written.isEmpty else { return written }
  #if os(macOS)
    return try specs.flatMap { spec in
      xcodeTargetsOffTheStandard(try resolvedXcodeTargets(spec: "\(repository)/\(spec)")).map {
        "\(spec): \($0)"
      }
    }
  #else
    return []
  #endif
}

/// A spec of XcodeGen's named otherwise than project.yml: refused, as OneGate reads that name alone.
func xcodeSpecsMisnamed(repository: String, frozen: Set<String>) throws -> [String] {
  try filesWrittenByHand(endingIn: [".yml", ".yaml"], repository: repository, frozen: frozen)
    .filter { path in
      (path as NSString).lastPathComponent != "project.yml"
    }
    .filter { path in
      guard let text = try textIfThere(ofFile: "\(repository)/\(path)") else { return false }
      let root: Node?
      do throws(YAMLNotParsed) {
        root = try parsedYAML(text, by: xcodegenResolver)
      } catch {
        // a file the parser stops in is not judged: many a .yml is no YAML (a template), and xcodegen reads none of
        // one, but for one whose only fault is a key written twice, which xcodegen takes the later of; such a spec is
        // refused once it is named project.yml
        return false
      }
      return yamlValue(of: "targets", in: root) != nil && yamlValue(of: "name", in: root) != nil
    }
}

/// The project.yml files git lists that `filesWrittenByHand` gives.
func xcodeSpecs(repository: String, frozen: Set<String>) throws -> [String] {
  try filesWrittenByHand(endingIn: ["project.yml"], repository: repository, frozen: frozen)
    .filter { path in
      (path as NSString).lastPathComponent == "project.yml"
    }
}
