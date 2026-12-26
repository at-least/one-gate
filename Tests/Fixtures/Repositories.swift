import Foundation
package import OneGate

/// The repository sits a folder deep, so a worktree can go beside it. Its ids are of the kind `ids`, sha1 or sha256.
public func inRepository<Result>(
  _ files: [String: String], ids: String = "sha1", _ work: (String) throws -> Result
) throws -> Result {
  try inFolder { folder in
    let repository = "\(folder)/repository"
    try FileManager.default.createDirectory(atPath: repository, withIntermediateDirectories: false)
    try git(
      ["init", "--quiet", "--initial-branch=main", "--object-format=\(ids)"], in: repository)
    try write(files, in: repository)
    try commit("first", in: repository)
    return try work(repository)
  }
}

/// Named by -C as well as started there: a fault of OneGate's folder would otherwise commit in the checkout that
/// runs the tests. `variables` are those of its environment beside the test's own, as the date of a commit.
public func git(
  _ words: [String], in folder: String, given variables: [String: String] = [:]
) throws {
  try run(
    gitWords(words, in: folder), in: folder, environment: .ofThisProcess(adding: variables),
    output: .ofThisProcess, errors: .ofThisProcess)
}

public func gitAnswer(_ words: [String], in folder: String) throws -> String {
  try answer(gitWords(words, in: folder), in: folder)
}

/// How a git ended that is to stop with work left, as at a conflict.
package func gitAttempt(
  _ words: [String], in folder: String
) throws -> (end: End, log: String) {
  try attemptInOneLog(gitWords(words, in: folder), in: folder)
}

private func gitWords(_ words: [String], in folder: String) -> [String] {
  ["git", "-C", folder, "-c", "user.name=gate", "-c", "user.email=gate@example.com"]
    + ["-c", "commit.gpgsign=false"] + words
}

/// Gives a repository an origin at GitHub, in place of the one it has, that git cannot ask: no test asks the network. What
/// is judged by the origin's address reads it, and a question of git's to it ends at once, unanswered.
public func setOriginOnGitHub(
  _ address: String = "git@github.com:owner/tool.git", in folder: String
) throws {
  let has = try gitAnswer(["remote"], in: folder).split(whereSeparator: \.isNewline)
    .contains("origin")
  try git(["remote", has ? "set-url" : "add", "origin", address], in: folder)
  try git(["config", "core.sshCommand", "false"], in: folder)
  try git(["config", "protocol.https.allow", "never"], in: folder)
}

public func commit(_ message: String, in folder: String) throws {
  try git(["add", "--all"], in: folder)
  try git(["commit", "--quiet", "--message", message], in: folder)
}

public func write(_ files: [String: String], in folder: String) throws {
  for (path, text) in files {
    let file = URL(fileURLWithPath: "\(folder)/\(path)")
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
  }
}

/// One whose name is refused in a public repository, by its `owner/name`.
extension PrivateRepository: ExpressibleByStringLiteral {
  public init(stringLiteral name: String) { self.init(name, nameMayBeSaid: false) }
}
