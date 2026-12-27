import Foundation
import SwiftParser
import SwiftSyntax

/// A Swift package as `swift package describe` tells it, as far as it says what a target is built of.
struct SwiftPackage: Decodable {
  struct Target: Decodable {
    let name: String
    /// The name its module is imported by.
    let c99name: String
    let type: String
    let moduleType: String
    let path: String
    let sources: [String]
    let targetDependencies: [String]?
    let productDependencies: [String]?

    /// Whether a target that depends on this one does so to import it: a program is there to be started, a macro is
    /// named by its declaration and a plugin is run, and what a binary's module is called stands in no source.
    var isThereToBeImported: Bool { ["library", "system-target", "test"].contains(type) }
  }
  struct Product: Decodable {
    let name: String
    let targets: [String]
  }
  struct Dependency: Decodable {
    let identity: String
    let type: String
    let path: String?
  }
  let path: String
  let targets: [Target]
  let products: [Product]
  let dependencies: [Dependency]

  /// The package in `folder`, of which nothing is resolved or fetched, and in which nothing is written. Every trait is
  /// on, as a dependency under one is among a target's only where the trait is on.
  static func described(in folder: String) throws -> SwiftPackage {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let words = ["--enable-all-traits", "describe", "--type", "json"]
    return try decoder.decode(
      SwiftPackage.self, from: Data(try answerOfSwiftPackage(words, in: folder).utf8))
  }
}

/// What SwiftPM said of each package it was asked of, with every trait: the standard's look at the dependencies, of a package
/// and of those it takes by their folders, and the look at what is coming ask of the same ones, one after the other, and
/// SwiftPM takes a second for each. All of them ask by it, so that none is asked of twice in a run. One thread uses it: a
/// group of the standard, which runs beside the others, has one of its own, which begins with the answers of the run's.
package final class PackagesDescribed: ~Sendable {
  /// How many packages SwiftPM is asked of at the same time.
  let most: Int
  /// By the package's folder. A failure is kept too, as SwiftPM would only say it again.
  private(set) var answers: [String: Result<SwiftPackage, any Error>]

  package convenience init(atMost most: Int = ProcessInfo.processInfo.activeProcessorCount) {
    self.init(atMost: most, knowing: [:])
  }

  init(atMost most: Int, knowing answers: [String: Result<SwiftPackage, any Error>]) {
    self.most = most
    self.answers = answers
  }

  func learn(_ others: [String: Result<SwiftPackage, any Error>]) {
    answers.merge(others) { known, _ in known }
  }

  /// Asks of those of `folders` that it was not asked of yet.
  func ask(of folders: [String]) {
    var left: Set<String> = []
    let asked = folders.filter { answers[key(of: $0)] == nil && left.insert(key(of: $0)).inserted }
    let given = atOnce(asked, atMost: most) { folder in
      Result { try SwiftPackage.described(in: folder) }
    }
    for (folder, answer) in zip(asked, given) { answers[key(of: folder)] = answer }
  }

  func package(in folder: String) throws -> SwiftPackage {
    ask(of: [folder])
    guard let answer = answers[key(of: folder)] else {
      fatalError("SwiftPM was asked of \(folder), and no answer was kept")
    }
    return try answer.get()
  }

  /// A package takes one in a folder by a way (`app/../words`), which the repository has as `words`.
  private func key(of folder: String) -> String {
    URL(fileURLWithPath: folder).standardizedFileURL.path
  }
}

/// Refuses a target of the packages of `manifests` that imports what it does not depend on, or depends on what none of
/// its files imports. A package that cannot be judged is refused beside what the others are refused for.
///
/// SwiftPM's own check, `swift build --explicit-target-dependency-import-check error`, does not stand in for it. In Swift
/// 6.4.3 the default build system takes the option and checks nothing. The deprecated `--build-system native` refuses an
/// import of a target or a product that the target does not depend on, and passes one that a dependency brings along,
/// and neither tells of a dependency nobody imports. The imports are SwiftPM's to refuse, and this half of the check
/// goes, once the default build system refuses those that a dependency brings along too.
func refuseDependenciesOffTheImports(
  _ manifests: [String], repository: String, describedBy packages: PackagesDescribed
) throws {
  packages.ask(
    of: manifests.map(folderHolding).map { $0.isEmpty ? repository : "\(repository)/\($0)" })
  try refuseIfInterrupted()
  var off: [String] = []
  var notJudged: [String] = []
  for manifest in manifests {
    do {
      off += try dependenciesOffTheImports(
        ofPackage: manifest, repository: repository, describedBy: packages
      ).map { "\(manifest): \($0)" }
    } catch let refused as Refused {
      try refuseIfInterrupted()
      notJudged.append(
        "\(manifest): what its targets depend on is not judged, as SwiftPM did not answer: \(refused)"
      )
    }
  }
  if !off.isEmpty {
    off.append(
      "a target's dependencies are what its files import, no more and no less. SwiftPM orders a build by them alone: an "
        + "import they do not name is found where something else had its module built in time, and is no such module "
        + "where nothing had. Where no file of a target imports what it needs (code a plugin writes does), one of its "
        + "files imports it too")
  }
  let refused = (off.isEmpty ? [] : [off.joined(separator: "\n")]) + notJudged
  if !refused.isEmpty { throw Refused(refused.joined(separator: "\n\n")) }
}

/// Each import of the package of `manifest`, a path in `repository`, that its target does not depend on, and each
/// dependency no file of its target imports, with the mend of each, by the targets' names. `kept` is the folder of
/// `PackagesKept`, and `program` the start of the hash of the program that reads and writes them.
func dependenciesOffTheImports(
  ofPackage manifest: String, repository: String, describedBy packages: PackagesDescribed,
  keptIn kept: String = packagesKeptFolder, by program: Result<String, any Error> = hashOfTheProgram
) throws -> [String] {
  let within = folderHolding(manifest)
  let folder = within.isEmpty ? repository : "\(repository)/\(within)"
  let package = try packages.package(in: folder)
  // SwiftPM itself has a snippet depend on every library of the package
  let targets = package.targets.filter { $0.type != "snippet" }.sorted { $0.name < $1.name }
  let modules = try package.modulesOfTargets(in: folder)
  let own = targets.map { (target: $0, modules: modules[$0.name] ?? []) }
  let swiftTargets = targets.filter { $0.moduleType == "SwiftTarget" }
  let imports = try importsOfTargets(
    swiftTargets, inPackage: within.isEmpty ? "" : "\(within)/", repository: repository)
  let hasConditions =
    try textInUTF8(ofFile: "\(repository)/\(manifest)")?.contains(/(?m)^\s*#if\s/) ?? false

  func told(by products: [ProductTaken], entries: [String: [Manifest.Entry]]) -> [String] {
    let taken = swiftTargets.map { target in
      productsTaken(
        by: target, entries: entries[target.name] ?? [], among: products,
        beside: own.filter { target.targetDependencies?.contains($0.target.name) == true }
          .flatMap(\.modules))
    }
    // a module of the toolchain is a package's only where a target says so by depending on a product that holds it
    let ofTheToolchain = modulesOfTheToolchain.subtracting(taken.joined().flatMap(\.modules))
    return zip(zip(swiftTargets, taken), imports).flatMap { of, imports in
      offTheImports(
        of.0, imports: imports, own: own, ofTheToolchain: ofTheToolchain, products: products,
        productsOfIt: of.1, manifestHasConditions: hasConditions)
    }
  }
  guard !package.dependencies.isEmpty,
    let why = whyItsPackagesAreResolved(
      swiftTargets, imports: imports, own: Set(own.flatMap(\.modules)))
  else { return told(by: [], entries: [:]) }

  let manifestGiven = try Manifest.text(in: folder)
  let entries = Dictionary(
    try Manifest(parsing: manifestGiven).targets.map { ($0.name, $0.dependencies) },
    uniquingKeysWith: { first, _ in first })
  let taken = try PackagesKept.packages(
    takenBy: manifestGiven, in: folder, resolvedAs: why, keptIn: kept, by: try program.get(),
    describedBy: packages)
  return told(
    by: taken.flatMap { package in package.products.map { ProductTaken($0, of: package) } },
    entries: entries)
}

/// What Swift code imports with no package: the modules of a toolchain, the C libraries of its systems and what most apps
/// import of Apple's. A package may hold one of the same name (swift-testing's Testing, a SQLite3 for Linux), which only
/// another package then takes. A module missing here is looked for in the packages, and is no finding where none holds it:
/// that costs the look alone.
private let modulesOfTheToolchain: Set = [
  "AVFoundation", "Android", "AppKit", "Combine", "CommonCrypto", "CoreData", "CoreFoundation",
  "CoreGraphics", "CryptoKit", "Cxx", "CxxStdlib", "Darwin", "Dispatch", "Distributed",
  "Foundation",
  "FoundationEssentials", "FoundationInternationalization", "FoundationNetworking", "FoundationXML",
  "Glibc", "Musl", "Network", "Observation", "OSLog", "RegexBuilder", "SQLite3", "Security",
  "StoreKit", "Swift", "SwiftData", "SwiftUI", "Synchronization", "Testing", "UIKit",
  "UniformTypeIdentifiers", "UserNotifications", "WebKit", "WidgetKit", "WinSDK", "XCTest", "os",
  "zlib",
]

/// Why the modules of the products a package takes are to be known, nil where each product is imported by its own name,
/// as most are, which is no other module's too, and nothing else is imported but modules of the package's `own` targets and
/// of the toolchain: SwiftPM tells a product's modules only of a package it has resolved.
private func whyItsPackagesAreResolved(
  _ targets: [SwiftPackage.Target], imports: [ImportsOfTarget], own: Set<String>
) -> String? {
  let known = modulesOfTheToolchain.union(own)
  for (target, imports) in zip(targets, imports) {
    let products = target.productDependencies ?? []
    if let product = products.first(where: { own.contains(moduleName(ofProduct: $0)) }) {
      return
        "target \(target.name) depends on the product \(product), whose name is that of a module of the package's own"
    }
    if let product = products.first(where: {
      modulesOfTheToolchain.contains(moduleName(ofProduct: $0))
    }) {
      return
        "target \(target.name) depends on the product \(product), whose name is that of a module of the toolchain"
    }
    if let product = products.first(where: { name in products.count { $0 == name } > 1 }) {
      return
        "target \(target.name) names the product \(product) more than once, as of two packages that each have one"
    }
    if let product = products.first(where: { imports.places[moduleName(ofProduct: $0)] == nil }) {
      return
        "target \(target.name) depends on the product \(product) and imports no module of that name"
    }
    let declared = Set(products.map(moduleName(ofProduct:)))
    if let module = imports.places.keys.sorted().first(where: {
      !known.contains($0) && !declared.contains($0)
    }) {
      return
        "target \(target.name) imports \(module), which no target of the package and no product it depends on is named "
        + "for"
    }
  }
  return nil
}

/// What a target imports and does not depend on, and what it depends on and does not import, each with its mend.
/// `products` are those whose modules are known: none of a product they lack is told.
private func offTheImports(
  _ target: SwiftPackage.Target, imports: ImportsOfTarget,
  own: [(target: SwiftPackage.Target, modules: [String])], ofTheToolchain: Set<String>,
  products: [ProductTaken], productsOfIt: [ProductTaken], manifestHasConditions: Bool
) -> [String] {
  let productNames = target.productDependencies ?? []
  let ownOnes = own.filter { target.targetDependencies?.contains($0.target.name) == true }
  let notKnown = productNames.filter { name in !productsOfIt.contains { $0.name == name } }
  let declared = Set(
    [target.c99name] + ownOnes.flatMap(\.modules) + productsOfIt.flatMap(\.modulesBrought)
      + notKnown.map(moduleName(ofProduct:)))

  var toAdd: [String] = []
  // of products the target has, which are not told as unused beside it
  var byTheOldName: Set<String> = []
  for module in imports.places.keys.sorted() where !declared.contains(module) {
    let renamed = productsOfIt.compactMap { product in
      product.newNames[module].map { "\($0), the one of \(product.written)" }
    }
    if !renamed.isEmpty {
      byTheOldName.insert(module)
      toAdd.append(
        "target \(target.name) imports \(module) (\(imports.places[module] ?? "")), and its dependencies give each module of "
          + "that name another: import \(renamed.joined(separator: ", or "))")
      continue
    }
    var mend: String
    let underACondition: String
    if let found = own.first(where: { $0.modules.contains(module) })?.target {
      mend = "add \"\(found.name)\" to its dependencies"
      underACondition = ".target(name: \"\(found.name)\", condition: .when(platforms: [.macOS]))"
    } else if !ofTheToolchain.contains(module),
      let found = products.filter({ $0.modulesBrought.contains(module) }).min(by: isTakenBefore)
    {
      mend = "add \(found.written) to its dependencies"
      if let entry = found.packageToAdd { mend += " and \(entry) to the package's" }
      underACondition =
        ".product(name: \"\(found.name)\", package: \"\(found.package)\", condition: .when(platforms: [.macOS]))"
    } else {
      continue
    }
    if manifestHasConditions {
      mend +=
        "; where an #if of the manifest gives it to another system alone, write \(underACondition) there, with the "
        + "systems it is for and in no #if, so that each system reads it"
    }
    toAdd.append(
      "target \(target.name) imports \(module) (\(imports.places[module] ?? "")) and does not depend on it: \(mend)"
    )
  }

  // a file that is no text in UTF-8 may import any of them, and is refused by the rules on Swift's syntax
  guard imports.areWhole else { return toAdd }
  func nothingImports(_ modules: [String]) -> Bool {
    !modules.contains { imports.places[$0] != nil }
  }
  func told(_ dependency: String, of modules: [String], delete written: String) -> String {
    "target \(target.name) depends on \(dependency), and none of its files imports "
      + "\(modules.sorted().joined(separator: " or ")): delete \(written) from its dependencies"
  }
  return toAdd
    + ownOnes.filter { $0.target.isThereToBeImported && nothingImports($0.modules) }.map {
      told("the target \($0.target.name)", of: $0.modules, delete: "\"\($0.target.name)\"")
    }
    + productsOfIt.filter {
      $0.isThereToBeImported && nothingImports($0.modulesBrought)
        && byTheOldName.isDisjoint(with: $0.newNames.keys)
    }.map {
      told(
        "the product \($0.name) of the package \($0.package)", of: $0.modules, delete: $0.written)
    }
}

extension SwiftPackage {
  /// The modules each target is imported by, by the target's name: one of C is named by the module map beside its public
  /// headers, and a system library by its own, where they have one. `folder` is the package's.
  fileprivate func modulesOfTargets(in folder: String) throws -> [String: [String]] {
    // describe does not tell which folder of a target holds its public headers
    let manifest =
      targets.contains { $0.moduleType == "ClangTarget" }
      ? try Manifest(parsing: Manifest.text(in: folder)).targets : []
    var modules: [String: [String]] = [:]
    for target in targets {
      let holder: String? =
        switch target.moduleType {
        case "ClangTarget":
          "\(target.path)/\(manifest.first { $0.name == target.name }?.publicHeadersPath ?? "include")"
        case "SystemLibraryTarget": target.path
        default: nil
        }
      let map = holder.map { "\(folder)/\($0)/module.modulemap" }
      var declared: [String] = []
      if let map, FileManager.default.fileExists(atPath: map) {
        // clang reads a comment in any encoding, and a name is ASCII
        declared = modulesDeclared(inMap: String(decoding: try bytes(ofFile: map), as: UTF8.self))
      }
      modules[target.name] = declared.isEmpty ? [target.c99name] : declared
    }
    return modules
  }

  /// The targets of this package that those named `first` are built of, themselves among them.
  fileprivate func targets(neededBy first: [String]) -> [Target] {
    var left = first
    var seen: Set<String> = []
    while let name = left.popLast() {
      guard seen.insert(name).inserted else { continue }
      left += targets.first { $0.name == name }?.targetDependencies ?? []
    }
    return targets.filter { seen.contains($0.name) }
  }
}

/// What a manifest says that `swift package describe` leaves out.
struct Manifest: Decodable {
  struct Target: Decodable {
    let name: String
    let publicHeadersPath: String?
    let dependencies: [Entry]
  }
  /// An entry of a target's dependencies, all nil or empty where it names no product of a package it gives.
  struct Entry: Decodable {
    let product: String?
    let package: String?
    /// The name each module it renames is given, by its own.
    let aliases: [String: String]

    private enum Kind: CodingKey { case product }

    init(from decoder: any Decoder) throws {
      let entry = try decoder.container(keyedBy: Kind.self)
      guard entry.contains(.product) else {
        (product, package, aliases) = (nil, nil, [:])
        return
      }
      // [name, package, aliases, condition]
      var written = try entry.nestedUnkeyedContainer(forKey: .product)
      product = try written.decode(String.self)
      package = try written.decodeIfPresent(String.self)
      aliases = try written.decodeIfPresent([String: String].self) ?? [:]
    }
  }
  let targets: [Target]

  /// All that the manifest in `folder` gives here, as SwiftPM read it: what it reads of the environment or of another file
  /// is in it.
  static func text(in folder: String) throws -> String {
    try answerOfSwiftPackage(["dump-package"], in: folder)
  }

  init(parsing text: String) throws {
    self = try JSONDecoder().decode(Manifest.self, from: Data(text.utf8))
  }
}

/// Those of `products` that `target` depends on, each once, with the names that the entry of its own package gives its
/// modules. A product of a name that several packages have is of those its entries name. `own` are the modules of the
/// package's own targets that `target` depends on.
///
/// SwiftPM builds a target that a module renamed comes to with the old name for the new, so that it is imported by the old
/// and the compiler refuses the new. Where another module of the old name comes to the target too, that name is the
/// other's, or nobody's where that one is renamed as well, and the module has the new name alone.
private func productsTaken(
  by target: SwiftPackage.Target, entries: [Manifest.Entry], among products: [ProductTaken],
  beside own: [String]
) -> [ProductTaken] {
  let names = target.productDependencies ?? []
  let taken = names.enumerated().filter { !names[..<$0.offset].contains($0.element) }
    .flatMap { _, name -> [(product: ProductTaken, aliases: [String: String])] in
      let named = products.filter { $0.packageToAdd == nil && $0.name == name }
      let ofIt = entries.filter { $0.product == name }
      let ofTheirPackages = named.compactMap { product in
        ofIt.first { $0.package?.lowercased() == product.package }.map { (product, $0.aliases) }
      }
      return ofTheirPackages.isEmpty
        ? named.map { ($0, ofIt.first?.aliases ?? [:]) } : ofTheirPackages
    }
  return taken.map { product, aliases in
    let others =
      own
      + taken.filter { $0.product.package != product.package }
      .flatMap(\.product.modulesBrought)
    var product = product
    product.newNames = aliases.filter {
      product.modulesBrought.contains($0.key) && others.contains($0.key)
    }
    let newNames = product.newNames
    product.modules = product.modules.map { newNames[$0] ?? $0 }
    // of one renamed alone the new name counts too, whose import the compiler refuses with the name to write
    product.modulesBrought = product.modulesBrought.flatMap { module in
      newNames[module].map { [$0] } ?? [module] + [aliases[module]].compactMap(\.self)
    }
    return product
  }
}

/// The modules a module map declares, without those inside another (`module zip { module io { … } }`), which alone may be
/// `explicit`, as clang refuses that of one at the top. A brace in a comment, of either form, or in the name of a file is
/// none.
private func modulesDeclared(inMap text: String) -> [String] {
  let words = text.matches(of: /\/\*(?s:.*?)(?:\*\/|\z)|\/\/.*|(".*?"|\w+|[{}])/).compactMap(
    \.output.1)
  var depth = 0
  var modules: [String] = []
  for (word, next) in zip(words, words.dropFirst() + [""]) {
    switch word {
    case "{": depth += 1
    case "}": depth -= 1
    case "module" where depth == 0:
      if let name = next.wholeMatch(of: /"?(\w+)"?/)?.output.1 { modules.append(String(name)) }
    default: break
    }
  }
  return modules
}

/// A product as its package describes it.
private struct ProductDescribed: Codable {
  let name: String
  let modules: [String]
  /// `modules`, and those that its targets need and its package holds in no product, so that no other entry names them.
  let modulesBrought: [String]
  /// Whether all it holds is.
  let isThereToBeImported: Bool

  /// The products of the package in `folder`.
  static func all(
    ofPackageIn folder: String, describedBy packages: PackagesDescribed
  ) throws -> [ProductDescribed] {
    let package = try packages.package(in: folder)
    let modules = try package.modulesOfTargets(in: folder)
    let ofAProduct = Set(package.products.flatMap(\.targets))
    return package.products.map { product in
      let targets = package.targets.filter { product.targets.contains($0.name) }
      let imported = targets.filter(\.isThereToBeImported)
      // a binary's module has a name no source holds, which is most often one of these
      let ofBinaries = targets.filter { $0.type == "binary" }
        .flatMap { [$0.c99name, moduleName(ofProduct: product.name)] }
      let held = imported.flatMap { modules[$0.name] ?? [] } + ofBinaries
      let ofNoProduct = package.targets(neededBy: product.targets).filter {
        $0.isThereToBeImported && !ofAProduct.contains($0.name)
      }
      return ProductDescribed(
        name: product.name, modules: held,
        modulesBrought: held + ofNoProduct.flatMap { modules[$0.name] ?? [] },
        isThereToBeImported: imported.count == targets.count)
    }
  }
}

/// A product of a package that SwiftPM resolved.
private struct ProductTaken {
  let name: String
  let package: String
  /// The entry of the package for the dependencies of the one judged, nil where that has it.
  let packageToAdd: String?
  /// `ProductDescribed`'s, by the names that the target judged imports them by.
  var modules: [String]
  /// `ProductDescribed`'s, with the names an entry gives them.
  var modulesBrought: [String]
  /// The name an entry gives a module, by the old one, where the target cannot import it by that.
  var newNames: [String: String] = [:]
  let isThereToBeImported: Bool

  init(_ product: ProductDescribed, of package: PackageTaken) {
    (name, modules, modulesBrought) = (product.name, product.modules, product.modulesBrought)
    isThereToBeImported = product.isThereToBeImported
    self.package = package.identity
    packageToAdd = package.takenBy.map {
      entry(ofPackageAt: package.place, version: package.version, takenBy: $0)
    }
  }

  var written: String { ".product(name: \"\(name)\", package: \"\(package)\")" }
}

/// Whether a target that needs a module both bring is told to depend on `one`: the package judged takes its package
/// itself, or it brings fewer modules along.
private func isTakenBefore(_ one: ProductTaken, _ other: ProductTaken) -> Bool {
  (one.packageToAdd == nil ? 0 : 1, one.modules.count, one.name)
    < (other.packageToAdd == nil ? 0 : 1, other.modules.count, other.name)
}

/// Where a package is: at a URL, or in a folder, by its way from the folder of the package judged, or by its path from the
/// root where a manifest names it by that.
enum PlaceOfAPackage: Codable, Equatable {
  case url(String)
  case folder(String)

  /// Its folder where it is in one, for the package judged in `folder`.
  func path(from folder: String) -> String? {
    guard case .folder(let way) = self else { return nil }
    return way.hasPrefix("/") ? way : "\(folder)/\(way)"
  }
}

/// The way from `folder` to `path`, `../words`.
func way(from folder: String, to path: String) -> String {
  let (from, to) = (folder.split(separator: "/"), path.split(separator: "/"))
  let shared = zip(from, to).prefix { $0 == $1 }.count
  let steps = Array(repeating: "..", count: from.count - shared) + to.dropFirst(shared)
  return steps.joined(separator: "/")
}

/// The entry of a package for the dependencies of the one judged, as SwiftPM resolved it for the package `other`.
func entry(ofPackageAt place: PlaceOfAPackage, version: String, takenBy other: String) -> String {
  switch place {
  case .folder(let way): return ".package(path: \"\(way)\")"
  case .url(let url):
    // it is said of a branch and of a revision too
    if version == "unspecified" {
      return
        ".package(url: \"\(url)\", …), with the requirement that the manifest of the package \(other) gives it,"
    }
    return ".package(url: \"\(url)\", from: \"\(version)\")"
  }
}

/// A package that the one judged is resolved with.
private struct PackageTaken: Codable {
  let identity: String
  let place: PlaceOfAPackage
  let version: String
  /// The package that takes it, nil where the one judged does so itself.
  let takenBy: String?
  /// The SHA-256 of the manifest of one in a folder, whose files change with no version of theirs.
  let manifest: String?
  var products: [ProductDescribed]
}

/// The folder under a user's home where `PackagesKept` are, each in a file named by what it is of.
let packagesFolderInHome = ".cache/one-gate/packages"

let packagesKeptFolder = "\(NSHomeDirectory())/\(packagesFolderInHome)"

/// What SwiftPM resolved for a package, kept so that a look at the same package resolves nothing again: to describe the
/// packages a server takes is seconds, and to fetch them for a clone that was never built many more.
///
/// It is of all the package's manifest gives here, of its Package.resolved, by both of which SwiftPM resolves it, and of
/// the Swift and the OneGate that read them, this one by its program's hash, as two builds of one version may read a
/// package otherwise. It holds for `secondsKept`, as a package that has no pin, where git ignores the
/// Package.resolved or a trait that is off takes it, is resolved at its newest version. A package in a folder is described
/// at each look, as its files change with no version, and one whose manifest changed has all resolved again, as it may
/// take others.
struct PackagesKept: Codable {
  fileprivate let packages: [PackageTaken]

  static let secondsKept: TimeInterval = 7 * 24 * 3600

  /// The packages that the package in `folder`, whose manifest gives `manifest`, is resolved with. `why` is what they are
  /// resolved for.
  fileprivate static func packages(
    takenBy manifest: String, in folder: String, resolvedAs why: String, keptIn kept: String,
    by program: String, describedBy asked: PackagesDescribed
  ) throws -> [PackageTaken] {
    let pins = "\(folder)/Package.resolved"
    let isPinned = FileManager.default.fileExists(atPath: pins)
    let name = try inFolder { scratch in
      // it names the package's own folder, and another clone's is of the same packages
      let given = manifest.replacingOccurrences(of: "\"\(folder)\"", with: "\".\"")
      var of = Data(
        "OneGate \(program)\n\(try toolchain())\n\(given)\n\(isPinned ? "" : "not ")pinned\n".utf8)
      if isPinned { of += try bytes(ofFile: pins) }
      try of.write(to: URL(fileURLWithPath: "\(scratch)/of"))
      return try sha256(of: "\(scratch)/of")
    }
    let file = "\(kept)/\(name).json"
    if try !isOver(file), let read = try reading(file),
      try read.packages.allSatisfy({ try $0.hasItsManifest(from: folder) })
    {
      return try describingFolders(read.packages, from: folder, describedBy: asked)
    }
    return try inACopy(ofPackage: folder, resolvedAs: why) { copy in
      let resolved = try PackageResolved.forThePackage(in: copy)
      let all =
        resolved.dependencies.map { (package: $0, by: String?.none) }
        + resolved.takenByOthersAlone()
      // the copy stands at the package's own path under a folder that is gone when a mend is read
      let own = try realPath(folder)
      let copied = resolved.path.hasSuffix(own) ? "\(resolved.path.dropLast(own.count))/" : nil
      asked.ask(of: all.map(\.package).filter { $0.url != $0.path }.map(\.path))
      let packages = try all.map { package, by in
        // one taken by its folder has that folder for its URL
        guard package.url == package.path else {
          // SwiftPM makes a path in the copy of a URL that is one from the manifest's folder (`../words`)
          let isInTheCopy = copied.map(package.url.hasPrefix) ?? false
          let url = isInTheCopy ? way(from: resolved.path, to: package.url) : package.url
          return PackageTaken(
            identity: package.identity, place: .url(url), version: package.version,
            takenBy: by, manifest: nil,
            products: try ProductDescribed.all(ofPackageIn: package.path, describedBy: asked))
        }
        // both as SwiftPM names them, as macOS's temporary folder has two paths; one outside the copy was named from the
        // root, and the way to it from the copy leads elsewhere from the package's own folder
        let isInTheCopy = copied.map(package.path.hasPrefix) ?? true
        let place = PlaceOfAPackage.folder(
          isInTheCopy ? way(from: resolved.path, to: package.path) : package.path)
        return PackageTaken(
          identity: package.identity, place: place, version: package.version, takenBy: by,
          manifest: try place.path(from: folder).map { try sha256(of: "\($0)/Package.swift") },
          products: [])
      }
      try FileManager.default.createDirectory(atPath: kept, withIntermediateDirectories: true)
      try deleteThoseOver(in: kept)
      // whole or not at all, as another run may read it now
      try JSONEncoder().encode(PackagesKept(packages: packages))
        .write(to: URL(fileURLWithPath: file), options: .atomic)
      return try describingFolders(packages, from: folder, describedBy: asked)
    }
  }

  /// Nil where the file is not there, as another gate that found it over its time may have deleted it since it was looked
  /// for.
  static func reading(_ file: String) throws -> PackagesKept? {
    guard let held = try bytesIfThere(ofFile: file) else { return nil }
    do {
      return try JSONDecoder().decode(PackagesKept.self, from: held)
    } catch {
      throw Refused(
        "\(file), which holds the packages SwiftPM resolved before, cannot be read: \(error): delete it, and they are "
          + "resolved again: rm \(file)")
    }
  }

  /// Whether the file is of no use any more, as is one that is not there.
  static func isOver(_ file: String) throws -> Bool {
    let made = try attributesIfThere(at: file)?[.modificationDate] as? Date
    return made.map { Date().timeIntervalSince($0) > secondsKept } ?? true
  }

  private static func deleteThoseOver(in folder: String) throws {
    for name in try names(inFolder: folder) {
      do {
        let file = "\(folder)/\(name)"
        if try isOver(file) { try FileManager.default.removeItem(atPath: file) }
      } catch let error as CocoaError
        where [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code)
      {
        // another gate deleted it meanwhile
        continue
      }
    }
  }

  private static func describingFolders(
    _ packages: [PackageTaken], from folder: String, describedBy asked: PackagesDescribed
  ) throws -> [PackageTaken] {
    asked.ask(
      of: packages.compactMap { $0.place.path(from: folder) })
    return try packages.map { package in
      guard let its = package.place.path(from: folder) else { return package }
      var package = package
      package.products = try ProductDescribed.all(ofPackageIn: its, describedBy: asked)
      return package
    }
  }
}

extension PackageTaken {
  /// Whether it is as it was when it was resolved, for one in a folder, whose way starts at `folder`.
  func hasItsManifest(from folder: String) throws -> Bool {
    guard let its = place.path(from: folder) else { return true }
    let path = "\(its)/Package.swift"
    return try FileManager.default.fileExists(atPath: path) && sha256(of: path) == manifest
  }
}

/// A package as SwiftPM resolved it, and those it takes.
private struct PackageResolved: Decodable {
  let identity: String
  let url: String
  let version: String
  let path: String
  let dependencies: [PackageResolved]

  /// SwiftPM writes the build folder and the Package.resolved of the package in `folder` for it.
  static func forThePackage(in folder: String) throws -> PackageResolved {
    let words = [
      "swift", "package", "--enable-all-traits", "show-dependencies", "--format", "json",
    ]
    return try JSONDecoder().decode(
      PackageResolved.self, from: Data(try answer(words, in: folder).utf8))
  }

  /// The packages that those this one takes take in turn and it does not itself, each once, with one that takes it.
  func takenByOthersAlone() -> [(package: PackageResolved, by: String?)] {
    var seen = Set(dependencies.map(\.identity))
    var found: [(package: PackageResolved, by: String?)] = []
    var left = dependencies[...]
    while let next = left.popFirst() {
      for package in next.dependencies where seen.insert(package.identity).inserted {
        found.append((package, next.identity))
        left.append(package)
      }
    }
    return found
  }
}

/// Gives `work` a copy of the package in `folder` for SwiftPM to resolve, which writes its build folder and its
/// Package.resolved beside the manifest. The manifest and the Package.resolved it has are copied, and of its build folder
/// what SwiftPM fetched, without which it asks each package's remote again. All else is a link: what the package holds,
/// and what stands beside each folder on the way to it, by which a manifest may name another package (`../words`). The way
/// is the real one, as git names a repository, so that a path SwiftPM tells is the reader's own once the copy's folder is
/// taken off: URL's `standardizedFileURL` would take macOS's `/private` off it too. `why` is what the packages are
/// resolved for, told where SwiftPM does not answer.
private func inACopy<Result>(
  ofPackage folder: String, resolvedAs why: String, _ work: (_ copy: String) throws -> Result
) throws -> Result {
  try inFolder { scratch in
    func link(_ names: [String], in original: String) throws {
      for name in names {
        try FileManager.default.createSymbolicLink(
          atPath: "\(scratch)\(original)/\(name)", withDestinationPath: "\(original)/\(name)")
      }
    }
    var at = ""
    for next in try realPath(folder).split(separator: "/").map(String.init) {
      // of a folder this user may pass through and not list, SwiftPM says which package it then does not find
      if FileManager.default.isReadableFile(atPath: "\(at)/") {
        let beside = try names(inFolder: "\(at)/")
        try link(beside.filter { $0 != next }, in: at)
      }
      at += "/\(next)"
      try FileManager.default.createDirectory(
        atPath: "\(scratch)\(at)", withIntermediateDirectories: false)
    }
    let written = ["Package.swift", "Package.resolved"]
    let held = try names(inFolder: at)
    try link(held.filter { !written.contains($0) && $0 != ".build" }, in: at)
    for name in held where written.contains(name) {
      try bytes(ofFile: "\(at)/\(name)").write(to: URL(fileURLWithPath: "\(scratch)\(at)/\(name)"))
    }
    let build = "\(at)/.build"
    let fetched = ["workspace-state.json", "checkouts", "artifacts"].filter {
      FileManager.default.fileExists(atPath: "\(build)/\($0)")
    }
    try FileManager.default.createDirectory(
      atPath: "\(scratch)\(build)", withIntermediateDirectories: false)
    for name in fetched {
      try FileManager.default.copyItem(
        atPath: "\(build)/\(name)", toPath: "\(scratch)\(build)/\(name)")
    }
    do {
      return try work("\(scratch)\(at)")
    } catch let refused as Refused {
      try refuseIfInterrupted()
      throw Refused(
        "\(why), so SwiftPM was asked to resolve the packages it takes, which tells the modules of their products: "
          + withoutTheFolder(scratch, in: refused.description))
    }
  }
}

/// The name a product's module is imported by where it is the product's own, as most are: what no identifier holds is
/// an underscore there.
private func moduleName(ofProduct product: String) -> String {
  String(product.map { $0.isLetter || $0.isNumber ? $0 : "_" })
}

private struct ImportsOfTarget {
  /// The first place each module is imported at, as `file:line`.
  var places: [String: String] = [:]
  /// Whether every file of the target was text to read them in.
  var areWhole = true
}

/// What the files of each of `targets` import, in every clause of an `#if`, whichever is built. `package` is what the
/// path of its folder in `repository` starts a file's with.
private func importsOfTargets(
  _ targets: [SwiftPackage.Target], inPackage package: String, repository: String
) throws -> [ImportsOfTarget] {
  let files = targets.enumerated().flatMap { index, target in
    target.sources.sorted().map { (target: index, path: "\(package)\(target.path)/\($0)") }
  }
  let found = try fromEachText(files.map(\.path), in: repository) { _, text in
    let tree = Parser.parse(source: text)
    let imports = Imports(tree: tree)
    imports.walk(tree)
    return imports.found
  }
  var imports = targets.map { _ in ImportsOfTarget() }
  for (file, found) in zip(files, found) {
    guard let found else {
      imports[file.target].areWhole = false
      continue
    }
    for each in found where imports[file.target].places[each.module] == nil {
      imports[file.target].places[each.module] = "\(file.path):\(each.line)"
    }
  }
  return imports
}

private final class Imports: SyntaxVisitor {
  private(set) var found: [(module: String, line: Int)] = []
  private let converter: SourceLocationConverter

  init(tree: SourceFileSyntax) {
    converter = SourceLocationConverter(fileName: "", tree: tree)
    super.init(viewMode: .sourceAccurate)
  }

  override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
    if let module = node.path.first?.name.identifier?.name {
      found.append(
        (module, converter.location(for: node.positionAfterSkippingLeadingTrivia).line))
    }
    return .skipChildren
  }
}
