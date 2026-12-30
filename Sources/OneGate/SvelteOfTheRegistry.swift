import Foundation

/// Where every package that a tool runs of a repository comes from: what a package there is named, npm's registry alone
/// gives, whatever the repository writes.
private let registry = "https://registry.npmjs.org/"

/// What a .npmrc writes to have packages from elsewhere than the registry that the lock names, or to believe another that
/// it is that registry: a cache that is filled, a way there and what is trusted on it, and another file of the same. What
/// names a registry is not among them, as `npmInstall` has npm take the lock's.
private let keysOfNpmsSources = [
  "cache", "proxy", "https-proxy", "http-proxy", "strict-ssl", "ca", "cafile", "userconfig",
  "globalconfig", "prefix",
]

/// What node loads before each program that reads a component, tsc's content mapper as those that one-gate starts: whoever
/// asks for `svelte`, and from wherever, has the one that is at `svelte`, which `refuseASvelteOfAnotherThanTheRegistry` has
/// looked at. By itself node takes the nearest one above the file that asks, or above a component: one that stands beside
/// a component, or in a folder above the repository, one-gate's tools or the folder of the run, is looked at by nobody.
func programThatFinds(svelte: String?) throws -> String {
  let place = try svelte.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
  return """
    const { realpathSync } = require("node:fs");
    const { createRequire, registerHooks } = require("node:module");
    const { sep } = require("node:path");
    const { pathToFileURL } = require("node:url");

    const svelte = \(place ?? "null");
    let isAsking = false;

    function found(asked) {
      if (svelte === null) {
        const error = new Error(`${asked} is asked for, and no node_modules of the repository beside the tsconfig.json or above it has svelte`);
        error.code = "MODULE_NOT_FOUND";
        throw error;
      }
      // a package that asks for its own name has itself
      const file = createRequire(`${svelte}/package.json`).resolve(asked);
      if (!file.startsWith(realpathSync(svelte) + sep)) {
        throw new Error(`${asked} is found at ${file}, which is not of the svelte that was looked at, ${svelte}`);
      }
      return file;
    }

    registerHooks({
      resolve(asked, context, next) {
        if (isAsking || (asked !== "svelte" && !asked.startsWith("svelte/"))) return next(asked, context);
        isAsking = true;
        try {
          return { url: pathToFileURL(found(asked)).href, shortCircuit: true };
        } finally {
          isAsking = false;
        }
      },
    });

    """
}

/// Refuses a `svelte` that the tools would run and that npm's registry did not give, and so each package that it needs:
/// what they load from `folders`, those of the tsconfig.json files, upward (`programThatFinds` has them find no other). Of
/// a node_modules that npm made its own list of what it installed is believed, and no file is looked at.
func refuseASvelteOfAnotherThanTheRegistry(lookedForFrom folders: [String], root: String) throws {
  let listed = try files(under: ["."], endingIn: "", repository: root)
  try refuseNodeModules(among: listed)
  func installed(_ name: String, from folder: String) throws -> String? {
    var above = folder
    while true {
      let place = "\(above.isEmpty ? "" : "\(above)/")node_modules/\(name)"
      // as node, which looks in no node_modules of a node_modules
      if !isNodeModules((above as NSString).lastPathComponent),
        try attributesIfThere(at: "\(root)/\(place)") != nil
      {
        return place
      }
      if above.isEmpty { return nil }
      above = folderHolding(above)
    }
  }
  var left = try Set(folders).sorted().compactMap { try installed("svelte", from: $0) }
  var seen: Set<String> = []
  while let package = left.popLast() {
    guard seen.insert(package).inserted else { continue }
    try refuseUnlessOfTheRegistry(package, listed: listed, root: root)
    for needed in try packagesNeeded(by: package, root: root) {
      guard let place = try installed(needed, from: package) else {
        throw Refused("\(package) needs \(needed), which is not installed: run npm ci")
      }
      left.append(place)
    }
  }
}

private func isNodeModules(_ name: some StringProtocol) -> Bool {
  // a Mac's disk takes one spelling for the other
  name.lowercased() == "node_modules"
}

/// A node_modules that git holds stands in the place of the one that npm makes of the lock.
private func refuseNodeModules(among listed: [String]) throws {
  let held = Set(
    listed.compactMap { file -> String? in
      let parts = file.split(separator: "/")
      return parts.firstIndex(where: isNodeModules).map {
        parts[...$0].joined(separator: "/")
      }
    }
  ).sorted()
  if held.isEmpty { return }
  throw Refused(
    "\(held.joined(separator: "\n"))\ngit holds the above or would add it, and what checks a component runs the svelte it "
      + "finds there, which npm did not install: write node_modules/ in .gitignore, and run\n  git rm -r --cached "
      + "--ignore-unmatch \(held.map(asAWordOfAShell).joined(separator: " "))")
}

private func asAWordOfAShell(_ text: String) -> String {
  "'\(text.replacingOccurrences(of: "'", with: "'\\''"))'"
}

/// The packages that an installed one names in `dependencies`.
private func packagesNeeded(by package: String, root: String) throws -> [String] {
  struct Written: Decodable { let dependencies: [String: String]? }
  let file = "\(package)/package.json"
  guard let written = try bytesIfThere(ofFile: "\(root)/\(file)") else {
    throw Refused("\(file) is not there: run npm ci")
  }
  do {
    return try JSONDecoder().decode(Written.self, from: written).dependencies?.keys.sorted() ?? []
  } catch let error as DecodingError {
    throw Refused("\(file) cannot be read (\(error)): run npm ci")
  }
}

/// Of a package in a lock of npm's what says where it is from.
private struct SourceOfAPackage: Decodable {
  let resolved: String?
  let integrity: String?
  let name: String?
  let link: Bool?

  /// What says that it is of another source than npm's registry under `name`, nil where it is of that.
  func another(than name: String) -> String? {
    if link == true { return "is a link to \(told(resolved ?? "no place"))" }
    if let other = self.name, other != name { return "is the package \(told(other))" }
    guard let resolved else { return "has no resolved" }
    let ofItsName = "\(registry)\(name)/-/"
    guard resolved.hasPrefix(ofItsName),
      resolved.dropFirst(ofItsName.count).wholeMatch(of: /[\w.+\-]+\.tgz/) != nil
    else { return "is from \(told(resolved))" }
    guard let integrity else { return "has no integrity" }
    // of several npm takes any one that fits
    guard integrity.wholeMatch(of: /sha512-[A-Za-z0-9+\/]{86}==/) != nil else {
      return "has the integrity \(told(integrity))"
    }
    return nil
  }
}

private func told(_ text: String) -> String { cutWithoutKeys(text, to: .firstCharacters(200)).text }

private func refuseUnlessOfTheRegistry(_ package: String, listed: [String], root: String) throws {
  let parts = package.split(separator: "/").map(String.init)
  let first = parts.firstIndex(of: "node_modules") ?? 0
  let last = parts.lastIndex(of: "node_modules") ?? 0
  let name = parts[(last + 1)...].joined(separator: "/")
  // the lock of a workspace stands above its packages, each with a node_modules of its own
  var folder = parts[..<first].joined(separator: "/")
  func path(_ file: String) -> String { folder.isEmpty ? file : "\(folder)/\(file)" }
  while !folder.isEmpty,
    try attributesIfThere(at: "\(root)/\(path("package-lock.json"))") == nil
  {
    folder = folderHolding(folder)
  }
  let lock = path("package-lock.json")
  let key = folder.isEmpty ? package : String(package.dropFirst(folder.count + 1))
  let run = folder.isEmpty ? "in the repository's root" : "in \(folder)"
  let why =
    "what checks a component runs svelte and each package it needs, so each is of npm's registry, "
    + "\(registry)\(name)/-/, under its own name and with an integrity of sha512"
  let again = Set([name, "svelte"]).sorted().joined(separator: " ")
  let packages: [String: SourceOfAPackage]? = try packagesOfTheLock(lock, root: root)
  guard let locked = packages?[key] else {
    throw Refused(
      "\(lock) names no package \(key), which is there: \(why): delete that folder, and run npm ci \(run)"
    )
  }
  if let another = locked.another(than: name) {
    throw Refused(
      "\(lock): \(key) \(another): \(why): take \(name) out of the overrides of package.json where it is there, and in "
        + "the folder of the package.json that names svelte run\n  npm uninstall \(again) && npm install --save-dev "
        + "svelte")
  }
  let ofNpm = path("node_modules/.package-lock.json")
  let packagesInstalled: [String: SourceOfAPackage]? = try packagesOfTheLock(ofNpm, root: root)
  let installed = packagesInstalled?[key]
  if installed?.resolved != locked.resolved || installed?.integrity != locked.integrity
    || installed?.another(than: name) != nil
  {
    let found =
      installed.map {
        $0.resolved == locked.resolved
          ? "was installed with the integrity \(told($0.integrity ?? "of none"))"
          : "was installed from \(told($0.resolved ?? "no place"))"
      } ?? "is not among what npm installed"
    throw Refused("\(key) \(found), by \(ofNpm), and not as \(lock) names it: run npm ci \(run)")
  }
  if try attributesIfThere(at: "\(root)/\(package)")?[.type] as? FileAttributeType
    != .typeDirectory
  {
    throw Refused(
      "\(package) is a link and no folder, which npm did not make of \(lock): delete it, and run npm ci \(run)"
    )
  }
  try refuseANpmrcOfOtherSources(
    listed.filter {
      ($0 as NSString).lastPathComponent == ".npmrc"
        && (folderHolding($0).isEmpty || "\(folder)/".hasPrefix("\(folderHolding($0))/"))
    }, root: root)
}

/// Refuses what a .npmrc of the repository beside the lock, or above it, says of where npm has a package from.
private func refuseANpmrcOfOtherSources(_ files: [String], root: String) throws {
  for file in files {
    let lines = try textOfAll(ofFile: "\(root)/\(file)").split(
      omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    for (number, line) in lines.enumerated() {
      let key = line.prefix { $0 != "=" }.trimmingCharacters(in: .whitespaces)
      if key.isEmpty || key.hasPrefix(";") || key.hasPrefix("#") { continue }
      let plain = key.hasSuffix("[]") ? String(key.dropLast(2)) : key
      // npm reads a key between quotes, and one with a variable of the environment in it
      if plain.wholeMatch(of: /[\w@.:\/\-]+/) == nil || keysOfNpmsSources.contains(plain) {
        throw Refused(
          "\(file):\(number + 1): \(told(key)): what checks a component runs the svelte that npm installs, so no .npmrc "
            + "of the repository says where a package is from or whom npm trusts (\(keysOfNpmsSources.joined(separator: ", "))), "
            + "nor writes a key otherwise than by its letters: delete the line, or write it in the .npmrc of your home"
        )
      }
    }
  }
}
