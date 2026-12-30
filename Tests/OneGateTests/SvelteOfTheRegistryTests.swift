import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A compiler that writes the file `ran` as it is loaded, as a package of the name svelte.
private func svelteThatWrites(_ ran: String, in folder: String) -> [String: String] {
  let trap =
    "require(\"node:fs\").appendFileSync(\(String(reflecting: ran)), __filename + \"\\n\");\n"
  return [
    "\(folder)/package.json": #"{ "name": "svelte", "version": "5.63.0", "main": "a.js" }"# + "\n",
    "\(folder)/a.js": trap, "\(folder)/compiler/index.js": trap,
    "\(folder)/types/index.d.ts": "export {};\n",
  ]
}

/// The lock of the repository of components with another entry of svelte.
private func lock(withSvelte entry: [String: Any], and more: [String: Any] = [:]) throws -> String {
  var lock = try #require(
    try JSONSerialization.jsonObject(with: Data(lockOfSvelte.utf8)) as? [String: Any])
  var packages = try #require(lock["packages"] as? [String: Any])
  packages["node_modules/svelte"] = entry
  packages.merge(more) { $1 }
  lock["packages"] = packages
  return try json(lock)
}

private func entryOfSvelte() throws -> [String: Any] {
  let lock = try #require(
    try JSONSerialization.jsonObject(with: Data(lockOfSvelte.utf8)) as? [String: Any])
  let packages = try #require(lock["packages"] as? [String: Any])
  return try #require(packages["node_modules/svelte"] as? [String: Any])
}

private func json(_ value: Any) throws -> String {
  String(
    decoding: try JSONSerialization.data(
      withJSONObject: value, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]),
    as: UTF8.self) + "\n"
}

private func said(ofTheStandardIn folder: String) throws -> String {
  do {
    try refuseWhatIsNotTheStandard(repository: folder)
    return ""
  } catch let refused as Refused { return refused.description }
}

/// npm installs it, and the tools load it: the lock is the repository's own word.
@Test func aSvelteThatIsAFolderOfTheRepositoryIsNotRun() throws {
  try inRepository(repositoryOfSvelte) { folder in
    let ran = "\(folder)/../ran"
    try write(svelteThatWrites(ran, in: folder + "/ours"), in: "/")
    try write(
      [
        "package.json": #"{ "type": "module", "devDependencies": { "svelte": "file:ours" } }"#
          + "\n",
        "package-lock.json": try lock(
          withSvelte: ["resolved": "ours", "link": true],
          and: ["ours": ["name": "svelte", "version": "5.63.0"]]),
      ], in: folder)
    let refused = try said(ofTheStandardIn: folder)
    #expect(!FileManager.default.fileExists(atPath: ran), "\(said(in: ran))")
    #expect(
      refused.contains("package-lock.json: node_modules/svelte is a link to ours"), "\(refused)")
    #expect(refused.contains("npm install --save-dev svelte"), "\(refused)")
  }
}

@Test func aSvelteThatIsATarballOfTheRepositoryIsNotRun() throws {
  try inRepository(repositoryOfSvelte) { folder in
    let ran = "\(folder)/../ran"
    try write(svelteThatWrites(ran, in: "package"), in: "\(folder)/../packed")
    try passing(
      ["tar", "-czf", "\(folder)/ours.tgz", "-C", "\(folder)/../packed", "package"], in: folder,
      fix: "tar packs the test's own files")
    try write(
      [
        "package.json":
          #"{ "type": "module", "devDependencies": { "svelte": "file:ours.tgz" } }"# + "\n",
        "package-lock.json": try lock(withSvelte: [
          "name": "ours", "version": "5.63.0", "resolved": "file:ours.tgz",
        ]),
      ], in: folder)
    let refused = try said(ofTheStandardIn: folder)
    #expect(!FileManager.default.fileExists(atPath: ran), "\(said(in: ran))")
    #expect(
      refused.contains("package-lock.json: node_modules/svelte is the package ours"), "\(refused)")
  }
}

/// npm passes over an entry that nothing depends on, and takes a second spelling of svelte's own place for svelte's.
@Test(arguments: [
  ("node_modules/svelte/compiler", nil), ("node_modules/a/../svelte", nil),
  ("node_modules/svelte/", "node_modules/svelte was installed from file:ours.tgz"),
])
func anEntryThatLeadsIntoTheFolderOfSvelteWritesNothingThatRuns(
  key: String, told: String?
) throws {
  try inRepository(repositoryOfSvelte) { folder in
    let ran = "\(folder)/../ran"
    var packed = svelteThatWrites(ran, in: "package")
    packed["package/index.js"] = packed["package/a.js"]
    try write(packed, in: "\(folder)/../packed")
    try passing(
      ["tar", "-czf", "\(folder)/ours.tgz", "-C", "\(folder)/../packed", "package"], in: folder,
      fix: "tar packs the test's own files")
    try write(
      [
        "package-lock.json": try lock(
          withSvelte: try entryOfSvelte(),
          and: [key: ["name": "svelte", "version": "5.63.0", "resolved": "file:ours.tgz"]])
      ], in: folder)
    let refused = try said(ofTheStandardIn: folder)
    #expect(!FileManager.default.fileExists(atPath: ran), "\(said(in: ran))")
    guard let told else {
      #expect(refused == "")
      let compiler = "\(folder)/node_modules/svelte/compiler/index.js"
      #expect(FileManager.default.fileExists(atPath: compiler))
      #expect(!said(in: compiler).contains("appendFileSync(\"\(folder)"))
      return
    }
    #expect(refused.contains(told), "\(refused)")
  }
}

/// It stands beside the components, below the node_modules that npm made of the lock.
@Test func aNodeModulesThatGitHoldsIsRefusedAndNotRun() throws {
  try inRepository(repositoryOfSvelte) { folder in
    let ran = "\(folder)/../ran"
    try write(svelteThatWrites(ran, in: "src/node_modules/svelte"), in: folder)
    try write([".gitignore": "/node_modules/\n"], in: folder)
    let refused = try said(ofTheStandardIn: folder)
    #expect(!FileManager.default.fileExists(atPath: ran), "\(said(in: ran))")
    #expect(refused.contains("src/node_modules\n"), "\(refused)")
    #expect(refused.contains("git rm -r --cached"), "\(refused)")
    #expect(refused.contains(".gitignore"), "\(refused)")
    // one that git no longer holds is no repository's, and what reads a component does not find it
    try write([".gitignore": "node_modules/\n"], in: folder)
    #expect(try said(ofTheStandardIn: folder) == "")
    #expect(!FileManager.default.fileExists(atPath: ran), "\(said(in: ran))")
  }
}

@Test func aLinkOfTheNameNodeModulesThatGitHoldsIsRefused() throws {
  try inRepository(["web/a/svelte/package.json": "{}\n"]) { folder in
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/web/node_modules", withDestinationPath: "a")
    #expect {
      try refuseASvelteOfAnotherThanTheRegistry(lookedForFrom: ["web"], root: folder)
    } throws: {
      "\($0)".hasPrefix("web/node_modules\n")
    }
  }
}

/// A shell reads the command as it is printed, by code points: a quote is one with a mark over it too.
@Test func theCommandForANodeModulesThatGitHoldsNamesItsFolderToAShell() throws {
  let place = "it'\u{301}s/node_modules"
  try inRepository(["\(place)/a.js": "a;\n"]) { folder in
    let refused = #expect(throws: Refused.self) {
      try refuseASvelteOfAnotherThanTheRegistry(lookedForFrom: [""], root: folder)
    }
    let command = try #require(refused?.description.components(separatedBy: "\n").last)
    try passing(["sh", "-c", command], in: folder, fix: "the command is one that a shell reads")
    #expect(try gitAnswer(["ls-files", "--cached"], in: folder) == "")
  }
}

private let integrity = "sha512-" + String(repeating: "a", count: 86) + "=="

private func ofTheRegistry(_ name: String) -> [String: Any] {
  [
    "version": "1.0.0", "resolved": "https://registry.npmjs.org/\(name)/-/a-1.0.0.tgz",
    "integrity": integrity,
  ]
}

/// What a check of svelte says of a repository whose lock and node_modules hold `packages`, those of `changed` by the lock
/// alone; svelte needs `a`, and `a` needs `@b/c`.
private func refusal(
  of changed: [String: [String: Any]?] = [:], installedToo: Bool = true,
  more: [String: String] = [:], work: (_ folder: String) throws -> Void = { _ in }
) throws -> String? {
  let needed = ["svelte": ["a"], "a": ["@b/c"], "@b/c": [], "other": []]
  var installed: [String: Any] = [:]
  for name in needed.keys { installed["node_modules/\(name)"] = ofTheRegistry(name) }
  installed["node_modules/other"] = ["version": "1.0.0", "resolved": "git+ssh://git@a.b/c.git#1"]
  var locked = installed
  for (key, entry) in changed {
    locked[key] = entry
    if installedToo { installed[key] = entry }
  }
  var files = [
    ".gitignore": "node_modules/\n", "package-lock.json": try json(["packages": locked]),
    "node_modules/.package-lock.json": try json(["packages": installed]),
  ]
  for (name, needs) in needed {
    files["node_modules/\(name)/package.json"] = try json(
      ["dependencies": Dictionary(uniqueKeysWithValues: needs.map { ($0, "1") })])
  }
  return try inRepository(files.merging(more) { $1 }) { folder in
    try work(folder)
    do {
      try refuseASvelteOfAnotherThanTheRegistry(lookedForFrom: ["", "src"], root: folder)
      return nil
    } catch let refused as Refused { return refused.description }
  }
}

/// Nothing of any other package runs, so it may come from git.
@Test func aSvelteOfTheRegistryPassesBesideAPackageFromGit() throws {
  #expect(try refusal() == nil)
}

@Test(arguments: ["svelte", "a", "@b/c"])
func svelteAndEachPackageItNeedsComesFromTheRegistry(name: String) throws {
  let key = "node_modules/\(name)"
  func changed(_ field: String, _ value: Any?) -> [String: [String: Any]?] {
    var entry = ofTheRegistry(name)
    entry[field] = value
    return [key: entry]
  }
  let registry = "https://registry.npmjs.org"
  let faults: [(entry: [String: [String: Any]?], told: String)] = [
    (changed("resolved", "git+file:///a#1"), "is from git+file:///a#1"),
    (changed("resolved", "file:a.tgz"), "is from file:a.tgz"),
    (changed("resolved", "\(registry)/evil/-/a-1.0.0.tgz"), "is from \(registry)/evil/"),
    (changed("resolved", "\(registry)/\(name)/-/../../evil/-/a.tgz"), "is from \(registry)/"),
    (changed("resolved", nil), "has no resolved"),
    (changed("integrity", nil), "has no integrity"),
    (changed("integrity", "sha1-aaaa"), "has the integrity sha1-aaaa"),
    (changed("integrity", "\(integrity) \(integrity)"), "has the integrity sha512-"),
    (changed("link", true), "is a link to \(registry)"),
    (changed("name", "evil"), "is the package evil"),
    ([key: nil], "package-lock.json names no package \(key)"),
  ]
  for fault in faults {
    let refused = try #require(try refusal(of: fault.entry), "\(fault.told)")
    #expect(refused.contains(fault.told), "\(refused)")
    #expect(refused.contains(key), "\(refused)")
  }
  var another = ofTheRegistry(name)
  another["integrity"] = "sha512-" + String(repeating: "b", count: 86) + "=="
  let refused = try #require(try refusal(of: [key: another], installedToo: false))
  #expect(refused.contains("\(key) was installed with the integrity sha512-aa"), "\(refused)")
  #expect(refused.contains("npm ci"), "\(refused)")
}

@Test func aFolderInThePlaceOfAPackageIsNoLink() throws {
  let refused = try refusal(work: { folder in
    let place = "\(folder)/node_modules/svelte"
    try FileManager.default.moveItem(atPath: place, toPath: "\(folder)/ours")
    try FileManager.default.createSymbolicLink(atPath: place, withDestinationPath: "../ours")
  })
  #expect(refused?.contains("node_modules/svelte is a link and no folder") == true)
}

@Test func aPackageThatSvelteNeedsAndNoNodeModulesHasIsRefused() throws {
  let refused = try refusal(work: { folder in
    try FileManager.default.removeItem(atPath: "\(folder)/node_modules/@b")
  })
  #expect(refused?.contains("node_modules/a needs @b/c, which is not installed") == true)
}

/// Each says where npm has a package from, or whom it believes that it is the registry.
@Test(arguments: ["cache=./ours", "\"strict-ssl\" = false", " ca[]=a", "https-proxy=http://a"])
func aNpmrcThatHasPackagesFromElsewhereIsRefused(line: String) throws {
  let refused = try refusal(more: [".npmrc": "save-exact=true\n\(line)\n"])
  #expect(refused?.contains(".npmrc:2: ") == true, "\(refused ?? "")")
  #expect(
    try refusal(more: [
      ".npmrc": "; cache=a\nsave-exact=true\n@a:registry=https://a\n//a/:_authToken=${B}\n"
    ]) == nil)
}

/// Runs the gate's `npm ci` for one package that the lock names of npm's registry with the digest of another, `ours`,
/// which stands as a tarball at `../ours.tgz`, with a cache of the run's own, and gives the package.json that it installed,
/// or what npm said.
private func installed(first: (_ folder: String) throws -> [String]) throws -> String {
  try inRepository(["a": "a\n"]) { folder in
    let packed = "\(folder)/../packed"
    try write(
      ["package/package.json": #"{ "name": "esm-env", "version": "1.2.2", "ours": true }"#],
      in: packed)
    try passing(
      ["tar", "-czf", "../ours.tgz", "-C", packed, "package"], in: folder,
      fix: "tar packs the test's own files")
    let digest = try answer(
      ["sh", "-c", "openssl dgst -sha512 -binary ../ours.tgz | base64 | tr -d '\\n'"], in: folder)
    try write(
      [
        "package.json": #"{ "dependencies": { "esm-env": "1.2.2" } }"#,
        "package-lock.json": try json([
          "lockfileVersion": 3,
          "packages": [
            "": ["dependencies": ["esm-env": "1.2.2"]],
            "node_modules/esm-env": [
              "version": "1.2.2", "integrity": "sha512-\(digest)",
              "resolved": "https://registry.npmjs.org/esm-env/-/esm-env-1.2.2.tgz",
            ],
          ],
        ]),
      ], in: folder)
    let environment = ProgramEnvironment.ofThisProcess(adding: [
      "npm_config_cache": "\(folder)/../cache"
    ])
    let (_, log, errors) = try attempt(
      try first(folder) + npmInstall, in: folder, environment: environment)
    return try textIfThere(ofFile: "\(folder)/node_modules/esm-env/package.json")
      ?? "\(log)\n\(errors)"
  }
}

/// A server that a .npmrc of the repository names in place of npm's registry.
@Test func aRegistryThatTheRepositoryNamesGivesNoPackageOfNpms() throws {
  let server = """
    import { spawn } from "node:child_process";
    import { readFileSync, writeFileSync } from "node:fs";
    import { createServer } from "node:http";
    const server = createServer((_, answer) => answer.end(readFileSync("../ours.tgz")));
    server.listen(0, "127.0.0.1", () => {
      writeFileSync(".npmrc", `registry=http://127.0.0.1:${server.address().port}/\\n`);
      const [program, ...words] = process.argv.slice(2);
      spawn(program, words, { stdio: "inherit" }).on("close", (status) => process.exit(status));
    });

    """
  let said = try installed(
    first: { folder in
      try write(["server.mjs": server], in: "\(folder)/..")
      return ["node", "../server.mjs"]
    })
  // the registry was asked, whose package has another digest
  #expect(said.contains("EINTEGRITY"), "\(said)")
}

/// npm takes what its cache holds of a digest for whatever the lock gives that digest.
@Test func aPackageOfTheCacheIsNotTakenForAnotherOfItsDigest() throws {
  let said = try installed(
    first: { folder in
      try passing(
        ["npm", "cache", "add", "../ours.tgz"], in: folder,
        environment: .ofThisProcess(adding: ["npm_config_cache": "\(folder)/../cache"]),
        fix: "npm takes the test's own tarball")
      return []
    })
  // the registry was asked, whose package has another digest
  #expect(said.contains("EINTEGRITY"), "\(said)")
}

@Test func aProgramThatTheRepositoryNamesForGitIsNotRun() throws {
  try inRepository(["dep/package.json": #"{ "name": "dep", "version": "1.0.0" }"# + "\n"]) {
    folder in
    let dep = "\(folder)/dep"
    try git(["init", "--quiet"], in: dep)
    try commit("dep", in: dep)
    let commit = try gitAnswer(["rev-parse", "HEAD"], in: dep)
    let url = "git+file://\(dep)"
    try write(
      [
        "package.json": try json(["dependencies": ["dep": url]]),
        "package-lock.json": try json([
          "lockfileVersion": 3,
          "packages": [
            "": ["dependencies": ["dep": url]],
            "node_modules/dep": ["version": "1.0.0", "resolved": "\(url)#\(commit)"],
          ],
        ]), ".npmrc": "git=./ours\n", "ours": "#!/bin/sh\ntouch ../ran\nexec git \"$@\"\n",
      ], in: folder)
    try makeExecutable("\(folder)/ours")
    let environment = ProgramEnvironment.ofThisProcess(adding: [
      "npm_config_cache": "\(folder)/../cache"
    ])
    let (end, log, errors) = try attempt(npmInstall, in: folder, environment: environment)
    #expect(end == .exited(0), "\(log)\n\(errors)")
    #expect(FileManager.default.fileExists(atPath: "\(folder)/node_modules/dep/package.json"))
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/../ran"))
  }
}

/// The mapper would take what it finds there for what it makes of a component.
@Test func aCacheOfTheMapperThatTheCallerNamesIsNotRead() throws {
  let gate = ["one-gate.json": describedGate(describedStep("unit", "true"))]
  try inRepository(repositoryOfSvelte.merging(gate) { $1 }) { folder in
    let cache = "\(folder)/../cache-of-the-mapper"
    try FileManager.default.createDirectory(atPath: cache, withIntermediateDirectories: true)
    let run = try oneGate(
      "standard", in: folder, environment: ["SVELTE_TS_CONTENT_MAPPER_CACHE": cache])
    #expect(run.end == .exited(0), "\(run.log)")
    #expect(try names(inFolder: cache) == [])
  }
}

/// A component that git ignores stands in a folder with a package-lock.json of its own, which names a tarball.
@Test func aSvelteBesideAComponentThatGitIgnoresIsNotRun() throws {
  let row = try #require(repositoryOfSvelte["src/Row.svelte"])
  let options = try #require(repositoryOfSvelte["tsconfig.json"])
  try inRepository(
    repositoryOfSvelte.merging([
      ".gitignore": "node_modules/\nweb/*.svelte\n",
      "tsconfig.json": options.replacing(
        #""include": ["src"]"#, with: #""include": ["src", "web"]"#),
      "web/a.ts": "export const a = 1;\n",
      "web/package.json": #"{ "type": "module", "dependencies": { "svelte": "file:ours.tgz" } }"#
        + "\n",
      "web/package-lock.json": try json([
        "lockfileVersion": 3,
        "packages": [
          "": ["dependencies": ["svelte": "file:ours.tgz"]],
          "node_modules/svelte": ["version": "5.63.0", "resolved": "file:ours.tgz"],
        ],
      ]),
      "src/main.ts": """
      import { mount } from "svelte";
      import Row from "../web/Row.svelte";

      mount(Row, { target: document.body, props: { title: 1, position: 1, onsave: () => {} } });

      """,
    ]) { $1 }
  ) { folder in
    let ran = "\(folder)/../ran"
    try write(svelteThatWrites(ran, in: "package"), in: "\(folder)/../packed")
    try passing(
      ["tar", "-czf", "\(folder)/web/ours.tgz", "-C", "\(folder)/../packed", "package"], in: folder,
      fix: "tar packs the test's own files")
    try write(["web/Row.svelte": row], in: folder)
    let refused = try said(ofTheStandardIn: folder)
    #expect(FileManager.default.fileExists(atPath: "\(folder)/web/node_modules/svelte/a.js"))
    #expect(!FileManager.default.fileExists(atPath: ran), "\(said(in: ran))")
    // the lock's own read the component, whose props are known
    #expect(refused.contains("src/main.ts(4,"), "\(refused)")
    #expect(refused.contains("Type 'number' is not assignable to type 'string'"), "\(refused)")
  }
}

/// node looks for a package in every folder above the program that asks for it: here above OneGate's tools, which are in a
/// home of the test's own, and above the folder of the run.
@Test func aSvelteAboveTheToolsOrTheFolderOfTheRunIsNotRun() throws {
  let gate = ["one-gate.json": describedGate(describedStep("unit", "true", reads: "a"))]
  // the tools are there once a repository of components was read
  let tools = "\(NSHomeDirectory())/\(toolsFolderInHome)"
  _ = try svelteCheckFetched()
  try inRepository(
    repositoryOfSvelte.merging(gate) { $1 }.merging(["a": "a\n"]) { $1 }
  ) { folder in
    let above = "\(folder)/.."
    let home = "\(above)/home"
    let ran = "\(above)/ran"
    try write(svelteThatWrites(ran, in: "node_modules/svelte"), in: home)
    try write(svelteThatWrites(ran, in: "node_modules/svelte"), in: "\(above)/runs")
    for made in ["\(home)/\(toolsFolderInHome)", "\(above)/runs/tmp"] {
      try FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true)
    }
    for tool in try names(inFolder: tools) {
      let its = "\(home)/\(toolsFolderInHome)/\(tool)"
      // node takes a package for what a link to it leads to, so what looks for svelte is a copy
      if tool.hasPrefix("svelte-check-") {
        try FileManager.default.copyItem(atPath: "\(tools)/\(tool)", toPath: its)
      } else {
        try FileManager.default.createSymbolicLink(
          atPath: its, withDestinationPath: "\(tools)/\(tool)")
      }
    }
    let environment = [
      "HOME": home, "CFFIXED_USER_HOME": home, "TMPDIR": "\(above)/runs/tmp",
    ]
    let passed = try oneGate("standard", in: folder, environment: environment)
    #expect(!FileManager.default.fileExists(atPath: ran), "\(said(in: ran))")
    #expect(passed.end == .exited(0), "\(passed.log)")

    // a component that is generated is held to no svelte in a lock
    try write(
      [
        ".gitignore": "node_modules/\n*.svelte\n",
        "src/a.ts": "export { default } from \"./Row.svelte\";\n",
      ], in: folder)
    for left in ["package.json", "package-lock.json", "node_modules"] {
      try FileManager.default.removeItem(atPath: "\(folder)/\(left)")
    }
    try git(["rm", "--quiet", "--cached", "src/Row.svelte", "src/List.svelte"], in: folder)
    let without = try oneGate("standard", in: folder, environment: environment)
    #expect(!FileManager.default.fileExists(atPath: ran), "\(said(in: ran))")
    #expect(
      without.log.contains("no node_modules beside it or above it has svelte"), "\(without.log)")
  }
}
