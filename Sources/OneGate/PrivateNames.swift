package import Foundation

/// What a push would publish holds no key that gives access to a service (`kindsOfKeys`) and no file in plaintext that a
/// commit gives to git-crypt (`filesOfGitCrypt`), in any repository, as whoever may read a repository, now or on the day
/// it is opened, reads its history. It is read from git alone: each commit origin lacks, with its message, and for keys
/// what is not yet committed too. The names of private repositories are not looked for, as most are ordinary words, and
/// each ending says so. Where origin's branch is not fetched it looks for nothing and says that; a run in a container is
/// looked at by the gate that starts it, on the machine. A commit's message is read by a run made after the commit and
/// before its push, as a stack's on its tip; one committed after the run and pushed at once is read by no run.
package func refuseKeysAndPlaintext(repository: String, say: (Line) -> Void) throws {
  guard let read = try keysAndPlaintextUnpublished(repository: repository) else {
    return say(
      .passed(
        "gate: no key and no secret in plaintext was looked for, as origin's branch is not fetched, so what a push would "
          + "publish is not known"))
  }
  guard read.ofGitCrypt.inPlaintext.isEmpty, read.keys.isEmpty else {
    throw Refused(
      refusal(ofKeysAt: read.keys, inPlaintext: read.ofGitCrypt.inPlaintext, mended: commitMended))
  }
  say(
    .passed(
      "gate: what a push would publish\(read.saidOfBinary)\(read.ofGitCrypt.said) \(saidThatNoKeyIsHeld), and none of its "
        + "commits a file of git-crypt's in plaintext; \(saidOfPrivateNames)"))
}

/// Said of whatever was read, so that nobody takes a pass for more than it is, as the subcommand's name is of an older look.
let saidOfPrivateNames = "private repositories' names are not looked for"

/// Said of a commit, or of each of several, in which nothing was found.
let saidThatACommitHoldsNothing =
  "\(saidThatNoKeyIsHeld) and no file of git-crypt's in plaintext; \(saidOfPrivateNames)"

/// `one-gate private-names`, which reads what is about to be published as `one-gate test` reads a commit, for keys
/// (`kindsOfKeys`), and in a commit for files of git-crypt's in plaintext too (`filesOfGitCrypt`). It looks for no private
/// repository's name, though it is called by them: hooks and programs call it so. It needs git alone for commits, and
/// nothing for a text, and no `one-gate.json`:
/// `--commit <commit>` one commit as a push publishes it (its message, the paths it adds and the lines it adds), inside its
/// repository, which may be bare; `--commit <commit> <commit>…`, or `--commit --stdin` with any number of them on standard
/// input, one a line, for a hook before each push (a list with none, or with no line feed at its end, may be cut short, and
/// ends it with 1 before a commit is read): all of them in the same way, in one pass (`judge(commits:in:began:say:)` says
/// how each is told);
/// `--text <file>` the text of a file (`textToRead` says how), for a text about to be published where the repository's
/// readers see it, as an issue; and with `--replaced-by <words>` after it that text is printed with each key written as the
/// words, alone on standard output, and one line of JSON on standard error says how many keys of each kind were
/// (`textWithKeysReplaced`), which ends with 0 whether or not one was.
///
/// It ends with 0 where nothing is found; `keyFound` where a key is, telling each place and the kind of the key there and
/// nothing of the key itself, as `<file>:<line>: an Anthropic key`, or a file of git-crypt's in plaintext, telling its commit
/// and its path, and it says so of a commit origin holds already too, whose key is revoked with its maker, as no rewording
/// takes it back; 1 for any other refusal (other words, no such commit, no repository, no regular file, a file of no text);
/// and 128 and the signal's number where a signal ended it, which its last line tells. Each ending of a text or of one
/// commit is one line, with how long it took, and `judge` says those of several; a key in it, as in a path or a word it was
/// given, is told by its kind by the `say` of Entry.swift.
package func privateNamesMain(
  _ words: [String], in folder: String = ".", standardInput: FileHandle = .standardInput,
  say: (Line) -> Void,
  print: (_ text: String) throws -> Void = {
    try FileHandle.standardOutput.write(contentsOf: Data($0.utf8))
  }
) -> Int32 {
  let began = ContinuousClock.now
  // a signal ends it with 128 and the signal's number, whatever the work answered, as a gate's command does
  return saidWhenSignalled(say: say) {
    do {
      let isToReplace = words.count == 4 && words[0] == "--text" && words[2] == "--replaced-by"
      let isOfCommits = words.first == "--commit"
      let areFromStandardInput = words == ["--commit", "--stdin"]
      guard
        isToReplace || (words.count == 2 && words[0] == "--text")
          || (isOfCommits && words.count > 1
            && (areFromStandardInput || !words.contains("--stdin")))
      else {
        throw Refused(
          "takes --commit <commit>…, --commit --stdin alone, or --text <file> [--replaced-by <words>], and was given "
            + "\(words)")
      }
      if areFromStandardInput || (isOfCommits && words.count > 2) {
        let repository = try repositoryOfTheCommits(holding: folder)
        let given =
          areFromStandardInput
          ? try commitsGiven(on: standardInput) : Array(words.dropFirst())
        return try judge(commits: given, in: repository, began: began, say: say)
      }
      if isToReplace {
        let (text, said) = try textWithKeysReplaced(of: words[1], by: words[3], in: folder)
        try print(text)
        // on standard error, as the text stands alone on the other
        say(.failed(try said.asJSON(took: seconds(since: began))))
      } else {
        let passed =
          isOfCommits
          ? try refuseKeysAndPlaintextInTheCommit(
            of: words[1], repository: repositoryOfTheCommits(holding: folder))
          : try refuseKeysInTheText(of: words[1], in: folder)
        say(.passed("one-gate private-names: \(passed) (\(seconds(since: began))s)"))
      }
      return 0
    } catch {
      if let status = interruptedStatus { return status }
      say(
        .failed(
          "one-gate private-names: \(saidOfAnEnd(by: error)) (\(seconds(since: began))s)"))
      return error is KeyFound ? keyFound : 1
    }
  }
}

/// The repository that holds `folder`: a checkout's top folder, or a bare one's own.
private func repositoryOfTheCommits(holding folder: String) throws -> String {
  let place =
    "run one-gate private-names inside the checkout of the commit's repository, or a mirror of it (git clone --mirror)"
  let (end, answered, errors) = try attempt(
    git(["rev-parse", "--is-bare-repository", "--absolute-git-dir"]), in: folder)
  let lines = end == .exited(0) ? answered.split(separator: "\n") : []
  guard lines.count == 2 else {
    throw Refused(
      "no git repository holds \(folder): \(place) (git rev-parse ended with \(end.whatHappened): \(errors))"
    )
  }
  guard lines[0] == "true" else {
    let (end, top, errors) = try attempt(
      git(["rev-parse", "--show-toplevel"]), in: folder)
    guard end == .exited(0) else {
      throw Refused(
        "\(folder) is in no checkout's work tree: \(place) (git rev-parse --show-toplevel ended with \(end.whatHappened): "
          + "\(errors))")
    }
    return top
  }
  return String(lines[1])
}

/// One commit read as a push publishes it, as `privateNamesMain` says (`LookAtWhatIsPublished`).
func refuseKeysAndPlaintextInTheCommit(of commit: String, repository: String) throws -> String {
  let asked = "whether \(commit) is a commit"
  guard let full = try commitNamed(commit, whichTells: asked, in: repository) else {
    throw Refused("--commit takes a commit, and \(commit) names none here")
  }
  let short = try answer(git(["rev-parse", "--short", full]), in: repository)
  var look = LookAtWhatIsPublished(repository: repository)
  try look.read(commits: [full])
  let keys = look.found.flatMap(\.keysTold)
  let ofGitCrypt = try filesOfGitCrypt(committedBy: [full], repository: repository)
  guard keys.isEmpty, ofGitCrypt.inPlaintext.isEmpty else {
    let isPublished = try !keys.isEmpty && originHolds(among: [full], in: repository).contains(full)
    throw KeyFound(
      description: refusal(
        ofKeysAt: keys, inPlaintext: ofGitCrypt.inPlaintext,
        mended: isPublished ? nil : commitMended
      ))
  }
  return
    "commit \(short)\(saidOfBinary(in: look.found))\(ofGitCrypt.said) \(saidThatACommitHoldsNothing)"
}

/// Which of `commits` origin holds already, by what this repository has of origin: its branches as origin/… or
/// `mainOfALook` has them, or in a mirror the branches and tags alone, as a program that pushes from one keeps what it
/// is about to push at a ref of its own.
func originHolds(among commits: [String], in repository: String) throws -> Set<String> {
  if commits.isEmpty { return [] }
  let ofOrigin =
    try isMirror(repository) ? ["--branches", "--tags"] : whatACheckoutHasOfOrigin(repository)
  return try inFolder { scratch in
    let given = "\(scratch)/commits"
    try write(eachLineOf: commits, to: given) { $0 }
    var held = Set(commits)
    let lacking = git(["rev-list", "--not"] + ofOrigin + ["--not", "--stdin"])
    try reading(whatIsPrintedBy: lacking, in: repository, reading: given) {
      while let commit = try $0.part(endedBy: UInt8(ascii: "\n")) {
        held.remove(String(decoding: commit, as: UTF8.self))
      }
    }
    return held
  }
}

/// How many files were read by their path alone, said behind what was read, and nothing where none was.
func saidOfBinary(in found: [FoundToBePublished]) -> String {
  let files = found.reduce(into: Set<String>()) { $0.formUnion($1.binary) }.count
  let hasMore = found.contains(where: \.hasMoreBinary)
  if files == 0, !hasMore { return "" }
  let isOne = files == 1 && !hasMore
  return
    " (but for the lines of \(hasMore ? "at least " : "")\(max(files, 1)) file\(isOne ? "" : "s"), not read as "
    + "git takes \(isOne ? "it" : "them") for binary)"
}

/// A file's text read for keys, as `privateNamesMain` says; `file` is absolute or from `folder`. Each line names the file
/// with the bytes read of it, so a file written in part is seen to be.
private func refuseKeysInTheText(of file: String, in folder: String) throws -> String {
  let (text, bytes) = try textToRead(of: file, in: folder)
  let keys = keysByLine(in: text).map { "\(file):\($0.line): \($0.kind)" }
  guard keys.isEmpty else {
    throw KeyFound(description: refusal(ofKeysAt: keys, inPlaintext: [], mended: textMended))
  }
  return "\(file) (\(bytes.count) bytes) \(saidThatNoKeyIsHeld); \(saidOfPrivateNames)"
}

/// The most bytes of a text that `--text` reads, which is held whole, with `--replaced-by` some times over: two hundred
/// times what GitHub takes for an issue.
let mostBytesOfAText = 16 << 20

/// textToRead: the text of a file as `--text` reads it, and its bytes: a regular file, or a link to
/// one, read whole as bytes, each byte that is no UTF-8 read as U+FFFD, which is of no key, so a key beside one is still
/// found. A file that holds a zero byte anywhere is refused, as text in UTF-16 or UTF-32 writes a zero between a key's
/// letters, so no key would be found in it. One of more bytes than
/// `mostBytesOfAText` is refused too, as it is held whole.
func textToRead(of file: String, in folder: String) throws -> (text: String, bytes: Data) {
  let path = URL(fileURLWithPath: file.hasPrefix("/") ? file : "\(folder)/\(file)").standardized
    .path
  func refused(_ what: String) -> Refused {
    Refused(
      "--text takes a regular file that holds the text, and \(path) \(what): give the text's file, by its path from "
        + "the folder it runs in or from /, and run it again")
  }
  // of the file a link names, where FileManager's attributes are the link's own
  var held = stat()
  guard unsafe stat(path, &held) == 0 else {
    let error = errno
    guard error == ENOENT else {
      throw refused("cannot be looked at (\(systemsWords(of: error)))")
    }
    let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
    throw refused(target.map { "is a link to \($0), which leads to no file" } ?? "does not exist")
  }
  let type = held.st_mode & S_IFMT
  guard type == S_IFREG else {
    throw refused(
      type == S_IFDIR ? "is a folder" : "is no regular file (a pipe, a device, a socket)")
  }
  let bytes: Data
  do {
    let file = try fileHandle(toRead: path)
    defer { try? file.close() }
    // as long as it is when it is read, whatever stat said of it, and no further than tells that it is too long
    bytes = try file.read(upToCount: mostBytesOfAText + 1) ?? Data()
  } catch {
    throw refused("cannot be read (\(systemsWords(of: error)))")
  }
  if bytes.count > mostBytesOfAText {
    throw Refused(
      "\(path) holds more than the \(mostBytesOfAText) bytes that --text reads, as it holds the text in memory, and none "
        + "of it was looked at: give it in files of fewer bytes, each cut at a line's end")
  }
  if let zero = bytes.firstIndex(of: 0) {
    throw Refused(
      "\(path) holds a zero byte at byte \(zero - bytes.startIndex), so it is read as no text (UTF-16 or UTF-32 "
        + "writes a zero between a key's letters): write the text in UTF-8 and run it again")
  }
  return (String(decoding: bytes, as: UTF8.self), bytes)
}

/// The mending of what a push would publish, as its refusal tells it: no commit pushed may hold the key, as a later
/// one that takes it out publishes the earlier still.
let commitMended =
  "a file not yet committed is reworded before its commit, and a commit before the push, by git commit --amend for "
  + "HEAD and git rebase's edit or reword for an older one"

/// The mending of a text, as its refusal tells it.
private let textMended = "a text is reworded before it is published, and read again"

/// What is said of each place of a key, and how it is mended, nil in a commit that origin holds already, which no
/// rewording takes back: nothing here is a word of a key.
/// Both where both are found, as what mends the one leaves the other.
private func refusal(ofKeysAt keys: [String], inPlaintext: [String], mended: String?) -> String {
  ((inPlaintext.isEmpty ? [] : [refusal(ofPlaintextAt: inPlaintext)])
    + (keys.isEmpty ? [] : [refusal(ofKeysAt: keys, mended: mended)])).joined(separator: "\n")
}

private func refusal(ofKeysAt places: [String], mended: String?) -> String {
  places.joined(separator: "\n") + "\n" + mendOfAKey(mended)
}

/// Said below the places of keys, or of a commit's line of its own: `mended` is nil where origin holds the commit.
func mendOfAKey(_ mended: String?) -> String {
  let notUndone = "is revoked with its maker"
  return "each place above holds a key that gives access to a service, which whoever may "
    + "read the repository or the text, now or later, may use: "
    + (mended.map { "take it out before it is published: \($0)" }
      ?? "origin holds the commit already, so the key \(notUndone), as taking it out of the files or the history does "
      + "not undo that it was read")
    + "; a program is given its key by its environment, or from a file that git ignores or encrypts; a test puts a "
    + "made-up one together from two pieces as it runs, so that no whole one stands in its file"
    + (mended == nil
      ? ""
      : "; a key that was pushed before, or shown anywhere else, \(notUndone) too, as taking it out of the history does "
        + "not undo that it was read")
}

/// `one-gate private-names`' exit status when what it reads holds a key, or a commit a file of git-crypt's in plaintext,
/// apart from every other status of OneGate's, so that its caller reads no words.
let keyFound: Int32 = 66

struct KeyFound: Error, CustomStringConvertible {
  let description: String
}

/// What `keysAndPlaintextUnpublished` found.
struct FoundUnpublished {
  /// Each place of a key, as `<place>: <kind>`, of each commit the first `mostPlacesKept`, and how many more there are.
  let keys: [String]
  /// The files that the commits give to git-crypt.
  let ofGitCrypt: FilesOfGitCrypt
  /// How many files were read by their path alone, as git takes them for binary (`saidOfBinary(in:)`).
  let saidOfBinary: String
}

/// The keys in what a push to origin would publish: in each commit origin lacks, its message, the paths of the files it
/// adds and the lines it adds, then in what is not yet committed; and the commits' files of git-crypt's. Each is read from
/// git once and as git prints it, so that no file, commit or history is held (`LookAtWhatIsPublished`). Nil where origin has
/// no branch of HEAD's history fetched.
func keysAndPlaintextUnpublished(repository: String) throws -> FoundUnpublished? {
  guard let commits = try unpublishedCommits(repository: repository) else { return nil }
  let ofGitCrypt = try filesOfGitCrypt(committedBy: commits, repository: repository)
  var look = LookAtWhatIsPublished(repository: repository)
  try look.read(commits: commits)
  try look.readWhatIsNotCommitted(since: headOrNoFile(of: repository))
  return FoundUnpublished(
    keys: look.found.flatMap(\.keysTold), ofGitCrypt: ofGitCrypt,
    saidOfBinary: saidOfBinary(in: look.found))
}

/// The commits a push would publish, the oldest first: each of HEAD's that no branch of origin holds, as origin/… or
/// `mainOfALook` has it; every one where origin has no branch yet, and none before the first commit. Nil where
/// `publishedBranch` is.
func unpublishedCommits(repository: String) throws -> [String]? {
  guard try publishedBranch(of: repository) != nil else { return nil }
  guard try headOrNoFile(of: repository) == "HEAD" else { return [] }
  return try answer(
    git(["rev-list", "--reverse", "HEAD", "--not"] + whatACheckoutHasOfOrigin(repository)),
    in: repository
  ).split(separator: "\n").map(String.init)
}

/// origin's branches as a checkout has them, in the words of git rev-list.
private func whatACheckoutHasOfOrigin(_ repository: String) throws -> [String] {
  let (fetched, _) = try attemptInOneLog(
    git(["rev-parse", "--verify", "--quiet", mainOfALook]), in: repository)
  return ["--remotes=origin"] + (fetched == .exited(0) ? [mainOfALook] : [])
}

/// The tree that holds no file, which git knows in every repository, by the id it has in this one: that of SHA-256 ids has
/// another than that of SHA-1's.
func emptyTree(in repository: String) throws -> String {
  try answer(git(["hash-object", "-t", "tree", "/dev/null"]), in: repository)
    .trimmingCharacters(in: .newlines)
}

/// What the files not yet committed are held against: HEAD, or `emptyTree` in a repository whose first commit is not
/// made yet. The ref alone is asked for and no object: a commit git cannot read is HEAD all the same, and the command that
/// is given it refuses it by git's own words.
func headOrNoFile(of repository: String) throws -> String {
  try isThere(ref: "HEAD", in: repository, asking: "whether \(repository) has a commit yet")
    ? "HEAD" : emptyTree(in: repository)
}

/// Whether a repository has the ref, or the one it links to, as HEAD does to a branch: false where that one is not there,
/// and refused where git cannot tell, as `question` is not known then. `git rev-parse` ends with 1 and without a word for a
/// ref that is not there and also for one it cannot read (a file emptied by a full disk, or that it may not open), so
/// whether it is there is asked by itself: `git show-ref --exists` ends with 2 for one that is not, and for that alone. It
/// is asked of the ref that is meant (`refMeant`), as a link to one that is gone is there itself. The refusal of one of
/// origin's says how it is had anew (`mendOfAnUnreadRefOfOrigins`).
func isThere(ref: String, in repository: String, asking question: String) throws -> Bool {
  func notKnown(asOf unread: String, called name: String, _ why: Refused) throws -> Refused {
    Refused(
      "\(question) is not known, as git cannot read \(name): \(why)"
        + (try mendOfAnUnreadRefOfOrigins(unread, in: repository)), end: why.end)
  }
  let commit = try answerWhereItPasses(
    git(["rev-parse", "--verify", "--quiet", ref]), in: repository,
    refused: { if $0.end != .exited(1) { throw try notKnown(asOf: ref, called: ref, $0) } })
  if commit != nil { return true }
  let meant = try refMeant(by: ref, in: repository)
  let name = meant == ref ? ref : "\(meant), to which \(ref) links"
  let exists = git(["show-ref", "--exists", meant])
  let isThere = try answerWhereItPasses(
    exists, in: repository,
    refused: { refused in
      if refused.end == .exited(129) {
        throw Refused(
          "\(question) is not known, as git show-ref --exists is of git 2.43 or later, and "
            + "\(try answer(git(["--version"]), in: repository)) answered: install git 2.43 or later here"
        )
      }
      if refused.end != .exited(2) { throw try notKnown(asOf: meant, called: name, refused) }
    })
  if isThere == nil { return false }
  throw try notKnown(
    asOf: meant, called: name,
    Refused("\(named(exists)) ends with 0, as it is there, and git gives no commit of it"))
}

/// The ref that `ref` links to, or itself where it is no link. git follows a link to its last ref where it can read that,
/// even one that is not there; of one to a ref it cannot read it names the first alone.
func refMeant(by ref: String, in repository: String) throws -> String {
  for options in [["--quiet"], ["--no-recurse"]] {
    let meant = try answerWhereItPasses(git(["symbolic-ref"] + options + [ref]), in: repository)
    if let meant, !meant.isEmpty { return meant }
  }
  return ref
}

/// How a ref of origin's that git cannot read is had anew, for the end of a refusal: git neither writes nor deletes such a
/// ref, a fetch and `git remote set-head` stop at it, and its file says nothing that origin does not. Nothing where `ref` is
/// none of origin's, as a branch of the clone's own may be told by its file alone, or has no file of its own.
private func mendOfAnUnreadRefOfOrigins(_ ref: String, in repository: String) throws -> String {
  guard ref.hasPrefix("refs/remotes/origin/") else { return "" }
  let file = try answer(
    git(["rev-parse", "--path-format=absolute", "--git-path", ref]), in: repository
  ).trimmingCharacters(in: .newlines)
  guard try attributesIfThere(at: file) != nil else { return "" }
  let inIt = ["git", "-C", repository]
  return "\nits file holds only what origin has too, so delete it and fetch it again: "
    + [
      ["rm", "-f", file], inIt + ["fetch", "origin"],
      inIt + ["remote", "set-head", "origin", "--auto"],
    ].map(typedInAShell).joined(separator: " && ")
}

/// origin's branch that the push goes to: its HEAD's, else main. Where none is fetched origin is asked: one with no
/// branch, as a repository just made has, holds `emptyTree`, as the first push publishes all there is. Nil where it has
/// a branch, which is not fetched, or does not answer.
func publishedBranch(of repository: String) throws -> String? {
  if let fetched = try fetchedOriginBranch(in: repository) { return fetched }
  do {
    let branches = try answer(
      git(["ls-remote", "--heads", "origin"]), in: repository, stoppingAfter: networkBound)
    return branches.isEmpty ? try emptyTree(in: repository) : nil
  } catch let refused as Refused where refused.end != nil {
    // no origin, no network or no right to read it
    return nil
  }
}

/// origin's branch as fetched into origin/…, its HEAD or its main; nil where neither is, as where its HEAD links to a
/// branch that is gone. One that git cannot read is refused: a push from there publishes what no look then read.
private func fetchedOriginBranch(in repository: String) throws -> String? {
  for ref in ["refs/remotes/origin/HEAD", "refs/remotes/origin/main"] {
    let question = "whether origin's branch is fetched into \(repository)"
    if try isThere(ref: ref, in: repository, asking: question) { return ref }
  }
  return nil
}

/// Whether a repository is a mirror of origin, as `git clone --mirror` makes one: bare, so no commit is made in it,
/// and fetched with origin's refs as its own (remote.origin.mirror). A checkout so set is none, as its branches hold
/// its own commits.
private func isMirror(_ repository: String) throws -> Bool {
  let isBare = try answerWhereItPasses(
    git(["rev-parse", "--is-bare-repository"]), in: repository)
  return try isBare == "true" && isSetToMirrorOrigin(repository)
}

/// What the repository's config says in remote.origin.mirror.
private func isSetToMirrorOrigin(_ repository: String) throws -> Bool {
  try answerWhereItPasses(
    git(["config", "--type=bool", "--get", "remote.origin.mirror"]), in: repository) == "true"
}

/// `owner/name` of a GitHub origin, by ssh or https, with a user (a token) or a port in it; nil for any other host.
func gitHubName(ofOrigin url: String) -> String? {
  let path = url.wholeMatch(
    of:
      /(?:git@github\.com:|(?:https|ssh):\/\/(?:[^@\/]+@)?github\.com(?::[0-9]+)?\/)(.+?)(?:\.git)?\/?/
  )
  return path.map { String($0.1) }
}
