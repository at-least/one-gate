import Foundation

/// The checkout a gate runs in, asked of git: its files, and git's folder, which holds the records.
package struct Repository {
  package let root: String

  package init(holding folder: String) throws {
    do {
      root = try answer(git(["rev-parse", "--show-toplevel"]), in: folder)
    } catch let error as Refused {
      // git ran and said no; one that cannot start, or ran past its bound, says why itself
      guard error.isOfTheProgramItself else { throw error }
      throw Refused(
        "no git repository holds \(folder): run the gate in the repository's checkout (git rev-parse: \(error))"
      )
    }
  }

  /// Written through an index of its own, so that the repository's stays as it is.
  package func writeTree() throws -> LookAtTheFiles {
    try inFolder { scratch in
      let index = "\(scratch)/index"
      try copyTheIndex(of: root, to: index)
      // every file git can add is added, so the tree is written of the rest; one outside a sparse checkout's cone that is
      // on the disk too, whose change git passes over without a word else
      let (end, said) = try attemptInOneLog(
        git(
          ["-c", "advice.addEmbeddedRepo=false", "add", "--all", "--sparse", "--ignore-errors"],
          index: index), in: root)
      let id = try read(["write-tree"], index: index)
      let staged = paths(try read(["ls-files", "--stage", "-z"], index: index))
      let tagged = paths(try read(["ls-files", "-v", "-z"], index: index))
      return (id, untrustedBecause(added: (end, said), staged: staged, tagged: tagged))
    }
  }

  /// The tree of `commit`, nil when it names no commit.
  package func tree(of commit: String) throws -> String? {
    try readWhereItPasses(["rev-parse", "--verify", "--quiet", "\(commit)^{commit}^{tree}"])
  }

  /// The id of each file and folder of the tree, by its path; before one that can be run or is a link its mode, as a
  /// script no longer to be run is another file, though it holds the same.
  func ids(in tree: String) throws -> [String: String] {
    var ids: [String: String] = [:]
    for line in paths(try read(["ls-tree", "-r", "-t", "-z", tree])) {
      let halves = line.split(separator: "\t", maxSplits: 1)
      if halves.count == 2, let id = halves[0].split(separator: " ").last {
        let mode = halves[0].prefix { $0 != " " }
        ids[String(halves[1])] = ["100644", "040000"].contains(mode) ? String(id) : "\(mode) \(id)"
      }
    }
    return ids
  }

  /// In git's own folder, which every worktree of this clone shares and no commit holds.
  package func recordFile(of tree: String) throws -> String {
    "\(try recordFolder())/\(tree)"
  }

  package func recordFolder() throws -> String {
    "\(try read(["rev-parse", "--path-format=absolute", "--git-common-dir"]))/gate-records"
  }

  /// Every path a step may read is one of them or a folder of them. One that git lists and the checkout lacks, as it is
  /// deleted and that not yet committed, or left out of a sparse checkout, is none.
  package func files() throws -> [String] {
    try paths(try read(["ls-files", "--cached", "--others", "--exclude-standard", "-z"]))
      // a link that leads nowhere is there
      .filter { try attributesIfThere(at: "\(root)/\($0)") != nil }
  }

  /// A failure is named by its git words, not by what runs git.
  @discardableResult
  package func read(
    _ words: [String], index: String? = nil, stoppingAfter bound: Duration = programTimeBound
  ) throws -> String {
    do {
      return try answer(git(words, index: index), in: root, stoppingAfter: bound)
    } catch {
      throw failure(of: words, error)
    }
  }

  /// What git answers a question, nil where it refuses it, as of a commit or a note there is none of. It throws where git
  /// gave no answer, as `answerWhereItPasses` has it: once a signal came no git is started, and that is no "there is none".
  package func readWhereItPasses(_ words: [String]) throws -> String? {
    do {
      return try answerWhereItPasses(git(words), in: root)
    } catch {
      try refuseIfInterrupted()
      throw failure(of: words, error)
    }
  }

  private func failure(of words: [String], _ error: any Error) -> Refused {
    Refused(
      "git \(words.joined(separator: " ")) failed in \(root): \(error)",
      end: (error as? Refused)?.end)
  }

  package func paths(_ output: String) -> [String] {
    output.split(separator: "\0").map(String.init)
  }
}

/// The index of the checkout `root` copied to `path`, for a git that is to write to it, where it has one. A copy keeps what
/// git knows of each file's times, so files that did not change are not read again.
package func copyTheIndex(of root: String, to path: String) throws {
  let own = try answer(
    git(["rev-parse", "--path-format=absolute", "--git-path", "index"]), in: root)
  if FileManager.default.fileExists(atPath: own) {
    // with its time: git reads again a file written in the second its index was, which a newer copy would hide. By
    // cp, as Foundation rounds a time in a second's last microsecond to one the system refuses
    try passing(["cp", "-p", own, path], fix: "git's index \(own) cannot be copied")
  }
}

/// The tree of the files as git wrote it, and why it may not be them. Each such look reads every file git does not know or
/// knows as another whole, so one look is handed to what asks next to it.
package typealias LookAtTheFiles = (id: String, untrustedBecause: UntrustedTree?)

/// Why the tree git wrote may not be the files.
package enum UntrustedTree: Equatable, CustomStringConvertible {
  /// `git add` ended otherwise than with 0, so the tree lacks what it had not come to.
  case notAdded(by: End, said: String)
  case repositoryAmongTheFiles(said: String)
  case takenAsUnchanged(said: String)

  package var description: String {
    switch self {
    case .notAdded(_, let said), .repositoryAmongTheFiles(let said), .takenAsUnchanged(let said):
      said
    }
  }
}

/// Whether a step changed files of a run that began with `tree`, as git looks at them once it has ended. A `git add` ends
/// with 1 for a file it cannot read, which a step then made so; ended otherwise, as by the kernel for memory, it says
/// nothing of the files, and nor does a tree written after it.
package func haveFilesChanged(
  since tree: String, now: String, untrustedBecause untrusted: UntrustedTree?
)
  -> Bool
{
  switch untrusted {
  case .notAdded(let end, _): end == .exited(1)
  case .repositoryAmongTheFiles: true
  case .takenAsUnchanged, nil: now != tree
  }
}

func untrustedBecause(
  added: (end: End, text: String), staged: [String], tagged: [String]
) -> UntrustedTree? {
  guard added.end == .exited(0) else {
    // one that a signal ended may have printed nothing
    let said = added.text.isEmpty ? "git add ended with \(added.end.whatHappened)" : added.text
    return .notAdded(by: added.end, said: "git cannot add every file to the tree: \(said)")
  }
  if let inner = staged.first(where: { $0.hasPrefix("160000 ") }) {
    let path = inner.split(separator: "\t").last ?? ""
    return .repositoryAmongTheFiles(
      said:
        "\(path) is a repository inside the files, whose files no tree holds (where a tool left it, remove it: rm -rf "
        + "\(path); where it is to stay, ignore it in .gitignore)")
  }
  if let unread = tagged.first(where: { $0.first.map { $0.isLowercase || $0 == "S" } == true }) {
    return .takenAsUnchanged(
      said:
        "git is told to take \(unread.dropFirst(2)) as unchanged (assume-unchanged or skip-worktree; undone by git "
        + "update-index --no-assume-unchanged --no-skip-worktree \(unread.dropFirst(2)))")
  }
  return nil
}

/// The variables by which whoever starts OneGate, a git hook or a shell, would have git answer of something else than the
/// repository as it is. `preparedEnvironment` takes them from what the program itself was started with, and no program is
/// started with one (`ofAGate` in Programs.swift), a git of the tests' fixtures neither, but where the call gives it.
///
/// Not among them are those that give git settings, `GIT_CONFIG_COUNT` with its keys and values, and
/// `GIT_CONFIG_PARAMETERS`, by which `git -c` hands its own on to a hook: a setting may be one that the user's git needs here
/// (safe.directory, a proxy, a credential). A git whose answer one of them would change, as by core.attributesFile or
/// core.bigFileThreshold a file is binary, has them kept out by `noConfigOfTheUser`, with those of the user's own file, in
/// a repository that has none of the clone's either (`withCommittedBytes`): the look at what a push would publish reads
/// its patches there. Nor is `GIT_TEMPLATE_DIR`, as `gitThatMakesARepository` takes no template.
package let gitVariablesThatChangeItsAnswers = [
  // another repository than the folder's, as a hook has them
  "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY",
  // objects that are not the repository's: one that is made of another's takes none that stands there, and lacks it after
  "GIT_ALTERNATE_OBJECT_DIRECTORIES",
  // an object that a partial clone lacks told as missing, and not asked of origin: `git --no-lazy-fetch push` gives it its hook
  "GIT_NO_LAZY_FETCH",
  // a pathspec read as the name of a file, or as another pattern: `git --literal-pathspecs push` gives its hook the first
  "GIT_LITERAL_PATHSPECS", "GIT_GLOB_PATHSPECS", "GIT_NOGLOB_PATHSPECS", "GIT_ICASE_PATHSPECS",
  // a commit with other parents than its own, or with none: OneGate's own git is given the first anew (`variablesOfEachGit`)
  "GIT_GRAFT_FILE", "GIT_SHALLOW_FILE",
  // the attributes of another tree, by which a file may be binary
  "GIT_ATTR_SOURCE",
  // another program's words in a difference's place, and other lines around a change than the command asks for
  "GIT_EXTERNAL_DIFF", "GIT_DIFF_OPTS",
  // the refs that a part of origin holds, where origin is a folder
  "GIT_NAMESPACE",
  // another file for the repository's settings, which `git config` alone reads
  "GIT_CONFIG",
  // ids of another kind in a repository that is made, which reads none of another's objects then
  "GIT_DEFAULT_HASH",
]

/// The one place where a git of OneGate's is written. An object is read as it is and not as refs/replace has it in this
/// clone alone, as a push sends the object itself; for the same reason it is started with `variablesOfEachGit`. With an
/// `index` of OneGate's own it writes to that alone: no hook of the user's is run for it (post-index-change), and nothing of
/// it is put into the repository's git folder, as core.splitIndex would have the most of it there, for weeks.
package func git(_ words: [String], index: String? = nil) -> [String] {
  guard let index else { return wordsOfEachGit + words }
  return ["env", "\(namesAnIndex)\(index)"] + wordsOfEachGit
    + ["-c", "core.hooksPath=/dev/null", "-c", "core.splitIndex=false"] + words
}

private let wordsOfEachGit = ["git", "--no-replace-objects"]
private let namesAnIndex = "GIT_INDEX_FILE="

/// Whether `words` are those that `git(_:index:)` writes.
func isAGitOfOneGates(_ words: [String]) -> Bool {
  words.drop { $0 == "env" || $0.hasPrefix(namesAnIndex) }.starts(with: wordsOfEachGit)
}

/// What each git of OneGate's is started with (`ofAGate` in Programs.swift), as no word of git's says it: a commit has the
/// parents that it names, and not those that the clone's info/grafts gives it, by which a push would be read as publishing
/// other commits than it does, and a commit as adding other lines. The file named here is one that cannot be there, as
/// /dev/null is no folder: of one that is there, though empty, git warns each time.
package let variablesOfEachGit = ["GIT_GRAFT_FILE": "/dev/null/no-grafts"]

package enum HowARepositoryIsMade: String {
  case initialized = "init"
  case cloned = "clone"
}

/// The one place where the git is written that makes a repository. It takes no template, whose config, attributes and hooks
/// git would copy into it, from the folder that `GIT_TEMPLATE_DIR` names, a setting of the user's or the machine: they would
/// be the repository's own then, by which a filter writes other bytes than the committed and a hook runs at a commit.
package func gitThatMakesARepository(
  _ how: HowARepositoryIsMade, _ words: [String]
) -> [String] {
  git([how.rawValue, "--quiet", "--template="] + words)
}

/// The line and its newline in one write at the file's end (`O_APPEND`), as another gate, of this worktree or another,
/// may write its own line at the same time: a seek to the end and a write after it would write over the other's line.
package func append(_ line: String, to path: String) throws {
  try FileManager.default.createDirectory(
    at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
  let descriptor = unsafe openUninterrupted(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    throw Refused("cannot open \(path): \(systemsWords())")
  }
  defer { close(descriptor) }
  let bytes = Array("\(line)\n".utf8)
  guard unsafe writeUninterrupted(descriptor, bytes, bytes.count) == bytes.count else {
    throw Refused("cannot write \(path): \(systemsWords())")
  }
}
