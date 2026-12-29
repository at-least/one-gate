import Foundation

/// A tool's own program at a pinned version, one archive per system, fetched once and kept in the home folder: none is a
/// package of the repository's.
struct PinnedTool {
  let name: String
  let version: String
  /// The program's path in the archive, or its file name when the file fetched is the program.
  let program: String
  let archive: Jar

  static let tsc = Self(
    name: "typescript", version: typeScriptVersion, program: "package/lib/tsc",
    archive: ofThisSystem(
      linuxX64: npm(
        "@typescript/typescript-linux-x64", typeScriptVersion,
        "aebf2043dea481bfe914e5c5243c3cd988ab3b390a412340de0f96583938e866"),
      linuxARM64: npm(
        "@typescript/typescript-linux-arm64", typeScriptVersion,
        "4a04ab4ee5df406b2de7fa09e8c32bdb6992d759cb7d646e176e19bbd8f2d7ea"),
      macOS: npm(
        "@typescript/typescript-darwin-arm64", typeScriptVersion,
        "2b7fe05be9042551561fe37c9e5e9056d2dd44682593e236246a99c45698e673")))

  /// oxlint's reader of TypeScript's types, which the rules that need them run in.
  static let tsgolint = Self(
    name: "tsgolint", version: tsgolintVersion, program: "package/tsgolint",
    archive: ofThisSystem(
      linuxX64: npm(
        "@oxlint-tsgolint/linux-x64", tsgolintVersion,
        "c8343c10e1c5ac6ca883cd68d4a3a5c93f5c622d561de7724fe85cca1ad31f44"),
      linuxARM64: npm(
        "@oxlint-tsgolint/linux-arm64", tsgolintVersion,
        "a7343c5fc89915369c61a1dad10bfaefe645b12ec0e69cf31e8c9eeaef1843f6"),
      macOS: npm(
        "@oxlint-tsgolint/darwin-arm64", tsgolintVersion,
        "76bd672197280bf2f3e0abbc32444700636db15627c197f9ee48355011fd0b7a")))

  static let oxlint = Self(
    name: "oxlint", version: oxlintVersion,
    program: ofThisSystem(
      linuxX64: "oxlint-x86_64-unknown-linux-gnu", linuxARM64: "oxlint-aarch64-unknown-linux-gnu",
      macOS: "oxlint-aarch64-apple-darwin"),
    archive: ofThisSystem(
      linuxX64: oxc(
        "x86_64-unknown-linux-gnu",
        "d2164b6549c2caf308ea755ca5aeab486fe7a0132e1bdc7f29d5f9423d1c559f"),
      linuxARM64: oxc(
        "aarch64-unknown-linux-gnu",
        "4698e95af76f890d10b1f0df689eec041071329cfc71520e9d4fb358ff9f88fc"),
      macOS: oxc(
        "aarch64-apple-darwin",
        "4502b0981bdcb2baf3742da4a360dd27698e203b71efc40356967bbb5e9297e4")))

  /// Holds the rules oxlint has none for, each a pattern of the syntax.
  static let astGrep = Self(
    name: "ast-grep", version: astGrepVersion, program: "package/ast-grep",
    archive: ofThisSystem(
      linuxX64: npm(
        "@ast-grep/cli-linux-x64-gnu", astGrepVersion,
        "a2030b4b2751ae86be87c8943ae8d136c0ca4756b5ebf47e9fd23f5a5f386826"),
      linuxARM64: npm(
        "@ast-grep/cli-linux-arm64-gnu", astGrepVersion,
        "51cc8733302461990b4297230da01dd29757d5d7bf4ded10581fd65b6eac0156"),
      macOS: npm(
        "@ast-grep/cli-darwin-arm64", astGrepVersion,
        "717053758399b8602bbd7743151a31f0d8b68e232aebcd0a4e335f8cf942d465")))

  static let biome = Self(
    name: "biome", version: biomeVersion,
    program: ofThisSystem(
      linuxX64: "biome-linux-x64", linuxARM64: "biome-linux-arm64", macOS: "biome-darwin-arm64"),
    archive: ofThisSystem(
      linuxX64: biomeFile(
        "linux-x64", "c94c3ec02725db5bbeef2904990238f0321e8ba7c6a9f98b94f294719b0d3173"),
      linuxARM64: biomeFile(
        "linux-arm64", "d79702c12ec362865d8865a0ab4932797bb337bf3ab71377180bd7a174a0057e"),
      macOS: biomeFile(
        "darwin-arm64", "d8242c51befc5685867cf6d103455e67a54a3de203f2287887806a95352f3f2b")))

  static let ruff = Self(
    name: "ruff", version: ruffVersion,
    program: ofThisSystem(
      linuxX64: "ruff-x86_64-unknown-linux-gnu/ruff",
      linuxARM64: "ruff-aarch64-unknown-linux-gnu/ruff", macOS: "ruff-aarch64-apple-darwin/ruff"),
    archive: ofThisSystem(
      linuxX64: ruffFile(
        "x86_64-unknown-linux-gnu",
        "1dedddb9cf7cf14b1e15192a5b8fc916a0fcab9517ada3a1a861f9cbcdd3a3cf"),
      linuxARM64: ruffFile(
        "aarch64-unknown-linux-gnu",
        "e89128ab7eee13d3d641b40098146ad7d4171f70bbb11a358838dc019a9dede3"),
      macOS: ruffFile(
        "aarch64-apple-darwin",
        "85eeaf4bebec0a151e030f923096612a2a4eb6b55c676a8842f407ad2fac5ccf")))

  /// Run by node, one package for every system.
  static let basedpyright = Self(
    name: "basedpyright", version: basedpyrightVersion, program: "package/index.js",
    archive: npm(
      "basedpyright", basedpyrightVersion,
      "5d1073a0e61a1adc6b40b2bed4489017aa5c1336aa8e6fdcb7157b9bf26f3fab"))

  static let shellcheck = Self(
    name: "shellcheck", version: shellcheckVersion,
    program: "shellcheck-v\(shellcheckVersion)/shellcheck",
    archive: ofThisSystem(
      linuxX64: shellcheckFile(
        "linux.x86_64", "11b3672390576d2dc9d7172d52d51a90f917100b07e0f840a1a96bcc6bc9294e"),
      linuxARM64: shellcheckFile(
        "linux.aarch64", "67c620344c90f87fe229844d537bc45499c9e6bb93efeb136d0ccf05b6f51aed"),
      macOS: shellcheckFile(
        "darwin.aarch64", "c014f7e5f766d68c9ce6f2cd322f8c2b7e531dc7ad7f008b30ec76b6d606a307")))

  static let shfmt = Self(
    name: "shfmt", version: shfmtVersion,
    program: ofThisSystem(
      linuxX64: "shfmt_v\(shfmtVersion)_linux_amd64",
      linuxARM64: "shfmt_v\(shfmtVersion)_linux_arm64",
      macOS: "shfmt_v\(shfmtVersion)_darwin_arm64"),
    archive: ofThisSystem(
      linuxX64: shfmtFile(
        "linux_amd64", "f2492d84c0608cccadabf7b1f94f0b669352f17c5d19ecac5f1418b6835f5e41"),
      linuxARM64: shfmtFile(
        "linux_arm64", "80d76b688845a088c186a33842ab92678de473535e8c4a52a8777d0c69bd435a"),
      macOS: shfmtFile(
        "darwin_arm64", "f47c095e05b61181986ae2043ff5025b6b7232ac194a75f519ab3f8e364653a9")))

  /// The program's path in `folder`, fetched and unpacked there by the first run. What is kept there was checked when
  /// it was kept.
  func fetched(into folder: String = toolsFolder) throws -> String {
    let home = "\(folder)/\(name)-\(version)"
    return try kept(program, in: home) { unpacking in
      // into this run's own folder, as another run beside it may be at the same
      let file = try archive.fetched(into: unpacking)
      guard file.hasSuffix(".gz") || file.hasSuffix(".tgz") else {
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file)
        return
      }
      try passing(
        ["tar", "-xzf", file, "-C", unpacking], fix: "\(file) does not unpack: delete it")
      try FileManager.default.removeItem(atPath: file)
    }
  }
}

/// The folder under a user's home that the pinned tools are kept in.
let toolsFolderInHome = ".cache/one-gate/tools"

private let toolsFolder = "\(NSHomeDirectory())/\(toolsFolderInHome)"

/// Stylelint's program, which node runs: it is published as packages alone, installed here from OneGate's lock.
func stylelintFetched(
  into folder: String = toolsFolder
) throws -> String {
  try installedFromALock(
    "node_modules/stylelint/bin/stylelint.mjs", in: try stylelintHome(in: folder),
    package: stylelintPackage, lock: stylelintLock, install: npmInstall,
    tool: "Stylelint, which checks the CSS,")
}

/// The folder Stylelint is installed in from `package` and `lock`, named for their hash: a lock made anew, for the same
/// Stylelint too, is installed beside the folder an older one filled, which a machine that ran once holds.
func stylelintHome(
  in folder: String, package: String = stylelintPackage, lock: String = stylelintLock
) throws -> String {
  try home(of: "stylelint", in: folder, package: package, lock: lock)
}

/// svelte-check's program in the folder that holds the packages of its lock.
let svelteCheckProgram = "svelte-check/bin/svelte-check"

/// The node_modules that holds svelte-check, the content mapper of components and the TypeScript both read with, installed
/// as Stylelint is. `svelte`, which each asks for beside itself, is left out: the repository's is read.
func svelteCheckFetched(into folder: String = toolsFolder) throws -> String {
  let program = try installedFromALock(
    "node_modules/\(svelteCheckProgram)",
    in: try home(
      of: "svelte-check", in: folder, package: svelteCheckPackage, lock: svelteCheckLock),
    package: svelteCheckPackage, lock: svelteCheckLock,
    install: npmInstall + ["--legacy-peer-deps"],
    tool: "svelte-check, which checks Svelte's components,")
  return String(program.dropLast("/\(svelteCheckProgram)".count))
}

private func home(of tool: String, in folder: String, package: String, lock: String) throws
  -> String
{
  let hash = try inFolder { scratch in
    let both = "\(scratch)/package-and-lock"
    try Data((package + lock).utf8).write(to: URL(fileURLWithPath: both))
    return try sha256(of: both)
  }
  return "\(folder)/\(tool)-\(hash.prefix(16))"
}

private func installedFromALock(
  _ program: String, in home: String, package: String, lock: String, install: [String], tool: String
) throws -> String {
  try kept(program, in: home) { unpacking in
    try Data(package.utf8).write(to: URL(fileURLWithPath: "\(unpacking)/package.json"))
    try Data(lock.utf8).write(to: URL(fileURLWithPath: "\(unpacking)/package-lock.json"))
    try passing(
      install, in: unpacking,
      fix: "\(tool) was not installed: the first run needs npm on the PATH and the network")
  }
}

/// npm's install of what the lock names and nothing else, no package's script run. The last three go before what a .npmrc
/// of the repository says: a package comes from the place that the lock names and from no registry named in its stead, one
/// that npm's cache holds is asked for again, as npm takes it by its digest alone, which the lock may give to a package of
/// another name, and the git that npm runs is the machine's.
let npmInstall = [
  "npm", "ci", "--ignore-scripts", "--no-audit", "--no-fund", "--replace-registry-host=never",
  "--prefer-online", "--git=git",
]

/// The file `program` of `home/unpacked`, which `unpack` fills once, in a folder beside it that takes that name when
/// whole, so a run ended on the way leaves none half filled.
func kept(_ program: String, in home: String, unpack: (_ folder: String) throws -> Void)
  throws -> String
{
  let files = FileManager.default
  let kept = "\(home)/unpacked/\(program)"
  if files.fileExists(atPath: kept) { return kept }
  let unpacking = "\(home)/\(UUID().uuidString)"
  try files.createDirectory(atPath: unpacking, withIntermediateDirectories: true)
  defer { try? files.removeItem(atPath: unpacking) }
  try unpack(unpacking)
  do { try files.moveItem(atPath: unpacking, toPath: "\(home)/unpacked") } catch {
    // another run may have filled it meanwhile, with the same
    if try attributesIfThere(at: "\(home)/unpacked") == nil {
      throw Refused(
        "\(home)/unpacked, which is to hold \(program), cannot be made of what was unpacked beside it: "
          + "\(systemsWords(of: error)): mend that, as the rights to \(home), and run again")
    }
  }
  guard files.fileExists(atPath: kept) else {
    throw Refused("\(home)/unpacked holds no \(program): delete \(home) and run again")
  }
  return kept
}

let typeScriptVersion = "7.1.2"
private let tsgolintVersion = "7.0.2009"
private let oxlintVersion = "1.98.0"
private let biomeVersion = "2.6.11"
private let astGrepVersion = "0.51.4"
private let ruffVersion = "0.17.7"
private let basedpyrightVersion = "1.40.2"
private let shellcheckVersion = "0.12.0"
private let shfmtVersion = "3.15.0"

private func ofThisSystem<Value>(linuxX64: Value, linuxARM64: Value, macOS: Value) -> Value {
  #if os(macOS)
    macOS
  #elseif arch(arm64)
    linuxARM64
  #else
    linuxX64
  #endif
}

private func npm(_ package: String, _ version: String, _ sha256: String) -> Jar {
  let name = package.split(separator: "/").last ?? ""
  return Jar(
    url: "https://registry.npmjs.org/\(package)/-/\(name)-\(version).tgz", sha256: sha256)
}

private func oxc(_ system: String, _ sha256: String) -> Jar {
  Jar(
    url:
      "https://github.com/oxc-project/oxc/releases/download/oxlint_v\(oxlintVersion)/oxlint-\(system).tar.gz",
    sha256: sha256)
}

private func biomeFile(_ system: String, _ sha256: String) -> Jar {
  Jar(
    url:
      "https://github.com/biomejs/biome/releases/download/%40biomejs%2Fbiome%40\(biomeVersion)/biome-\(system)",
    sha256: sha256)
}

private func ruffFile(_ system: String, _ sha256: String) -> Jar {
  Jar(
    url: "https://github.com/astral-sh/ruff/releases/download/\(ruffVersion)/ruff-\(system).tar.gz",
    sha256: sha256)
}

private func shellcheckFile(_ system: String, _ sha256: String) -> Jar {
  Jar(
    url:
      "https://github.com/koalaman/shellcheck/releases/download/v\(shellcheckVersion)/shellcheck-v\(shellcheckVersion).\(system).tar.gz",
    sha256: sha256)
}

private func shfmtFile(_ system: String, _ sha256: String) -> Jar {
  Jar(
    url:
      "https://github.com/mvdan/sh/releases/download/v\(shfmtVersion)/shfmt_v\(shfmtVersion)_\(system)",
    sha256: sha256)
}
