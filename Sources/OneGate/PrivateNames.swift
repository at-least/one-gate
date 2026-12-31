package import Foundation

/// What a push would publish holds no key that gives access to a service (`kindsOfKeys`) and no file in plaintext that a
/// commit gives to git-crypt (`filesOfGitCrypt`), in any repository, as whoever may
/// read a repository, now or on the day it is opened, reads its history; and a public repository names none of its owner's
/// private ones: not in a file, a path or a commit's message. GitHub
/// gives the names at each run (`privateRepositories`), so no list of them is written anywhere. The private repository itself
/// says there which it had before (`PrivateRepository.formerNames`), each looked for as its name is, and whether they may
/// be said, by the topic `topicOfANameThatMayBeSaid`;
/// what a push would publish (each commit origin lacks, with its message, and what is not yet committed) is read for
/// both at once, and a key is refused before a name and wherever the names are not known, as it needs neither gh nor an
/// origin on GitHub. A name that stands in origin's tree already, in a file or a path, is taken as a word of the repository's own (a common word
/// that names a repository too). Where the names cannot be had, as on GitHub's machines, the check says
/// so and passes, and where origin's branch is not fetched it looks for neither and says that; a run in a container is looked at by the gate that starts it, on the machine. A commit's message is read by a run made after the commit and before its push, as a stack's on its
/// tip; one committed after the run and pushed at once is read by no run.
package func refuseKeysAndPrivateNames(
  repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) throws {
  // asked for before the commits, so that each is read once for both; what they could not be had for is told once no
  // key is found
  let asked = Result {
    try namesSought(repository: repository, privateRepositories: listed)
  }
  try refuseIfInterrupted()
  let sought: Set<String> =
    if case .success(.sought(_, let names)) = asked { names.all } else { [] }
  guard let read = try keysAndPrivateNamesUnpublished(repository: repository, names: sought)
  else {
    return say(
      .passed(
        "gate: no key, no secret in plaintext and no private repository's name was looked for, as origin's branch is not fetched, so what a "
          + "push would publish is not known"))
  }
  guard read.ofGitCrypt.inPlaintext.isEmpty, read.keys.isEmpty else {
    throw Refused(
      refusal(ofKeysAt: read.keys, inPlaintext: read.ofGitCrypt.inPlaintext, mended: commitMended))
  }
  let holdsNoKey =
    "gate: what a push would publish\(read.saidOfBinary)\(read.ofGitCrypt.said) \(saidThatNoKeyIsHeld)"
  func skipped(_ why: String) {
    say(.passed("\(holdsNoKey); no private repository's name was looked for, as \(why)"))
  }
  let (name, names): (String, NamesOfPrivateRepositories)
  switch try asked.get() {
  case .notNeeded(let why), .notKnown(let why): return skipped(why)
  case .offGitHub: return skipped(originOffGitHub)
  case .sought(let own, let sought): (name, names) = (own, sought)
  }
  guard read.found.isEmpty else {
    throw Refused(
      "\(read.found.joined(separator: "\n"))\n\(names.saidOfTheFormer(in: read.found))"
        + namedPrivately(name, mended: commitMended))
  }
  say(
    .passed(
      "\(holdsNoKey) and names \(names.saidThatNoneIsNamed)"
        + butFor(read.ordinary) + saidOfNamesThatMayBeSaid(names.mayBeSaid)))
}

/// `one-gate private-names`, run inside the repository the words go to, which reads them as `one-gate test`
/// reads a commit, for keys (`kindsOfKeys`) in every repository, and in a commit for files of git-crypt's in plaintext
/// (`filesOfGitCrypt`), and for private repositories' names in a public one:
/// `--commit <commit>` one commit as a push publishes it (its message, the paths it adds and
/// the lines it adds); `--commit <commit> <commit>…`, or `--commit --stdin` with any number of them on standard input, one
/// a line, for a hook before each push (a list with none, or with no line feed at its end, may be cut short, and ends it
/// with 1 before a commit is read): all of them in the same way, in one pass, GitHub and origin's tree asked once
/// (`judge(commits:in:began:say:privateRepositories:)` says how each is told);
/// `--text <file>` the text of a file (`textToRead` says how), for a text about to be published where the repository's
/// readers see it, as an issue; and with `--replaced-by <words>` after it that text is printed with each key and each name written
/// as the words, alone on standard output, and one line of JSON on standard error says how many places of each name and
/// how many keys of each kind were (`textWithKeysAndPrivateNamesReplaced`), which ends with 0 whether or not one was. The repository is a checkout, a
/// mirror of origin (`git clone --mirror`, bare), whose HEAD stands for origin's branch, or a bare repository with
/// origin's branch fetched into origin/… (`originsBranch`). It needs git and gh alone, so a repository with no
/// `one-gate.json` is read too. Several commits end it with the first of these statuses that one of them meets:
/// `keyFound`, `privateNameFound`, `notJudged`, 0. They are those of one commit, so a hook acts on the status alone however
/// many it gave; and one that was found is not hidden behind names that could not be looked for, which is said all the
/// same. It ends with 0 where no key is found and no name is or none need be looked for (origin is a private
/// repository, or, for a commit, no repository on GitHub), saying which; `keyFound` where a key is found, before any name is
/// looked for, telling each place and the kind of the key there and nothing of the key itself, as `<file>:<line>: an Anthropic key`;
/// it says so of a commit origin holds already too, whose key is revoked with its maker, as no rewording takes it back,
/// and it ends so too where a file of git-crypt's is in plaintext, telling its commit and its path;
/// `privateNameFound` naming each name found at
/// its line, as `<file>:<line>: <name>` or `commit <short>'s message:<line>: <name>`; `notJudged` where no key is found and GitHub gives no
/// list or origin's branch is not fetched, saying why (a worktree of a mirror, which has no origin/…, is told what to
/// run instead, and a mirror whose HEAD names no commit how to name origin's branch); 1 for any other refusal (other
/// words, a private repository's description that `formerNames` refuses, no such commit, no regular file, a file of no text, no checkout or mirror, and a text whose repository's
/// origin is no repository on GitHub, as a clone of a mirror's is: the mirror's folder); and 128 and the signal's
/// number where a signal ended it, which its last line tells. Each ending of a text or of one commit is one line, with how long it took, and `judge` says those of several; a key in
/// it, as in a path or a word it was given, is told by its kind by the `say` of Entry.swift.
package func privateNamesMain(
  _ words: [String], in folder: String = ".", standardInput: FileHandle = .standardInput,
  say: (Line) -> Void,
  print: (_ text: String) throws -> Void = {
    try FileHandle.standardOutput.write(contentsOf: Data($0.utf8))
  },
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) -> Int32 {
  let began = ContinuousClock.now
  // a signal ends it with 128 and the signal's number, whatever the work answered, as a gate's command does: a git
  // or a gh it ended would otherwise read as no origin on GitHub, a pass, or as no list, not judged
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
      let goesTo = isOfCommits ? commitsRepository : textsRepository
      let repository = try repositoryRead(in: folder, goesTo: goesTo)
      if areFromStandardInput || (isOfCommits && words.count > 2) {
        let given =
          areFromStandardInput
          ? try commitsGiven(on: standardInput) : Array(words.dropFirst())
        return try judge(
          commits: given, in: repository, began: began, say: say, privateRepositories: listed)
      }
      if isToReplace {
        let (text, said) = try textWithKeysAndPrivateNamesReplaced(
          of: words[1], by: words[3], in: folder, repository: repository,
          privateRepositories: listed)
        try print(text)
        // on standard error, as the text stands alone on the other
        say(.failed(try said.asJSON(took: seconds(since: began))))
      } else {
        let passed =
          isOfCommits
          ? try refuseKeysAndPrivateNamesInTheCommit(
            of: words[1], repository: repository, privateRepositories: listed)
          : try refuseKeysAndPrivateNamesInTheText(
            of: words[1], in: folder, repository: repository, privateRepositories: listed)
        say(.passed("one-gate private-names: \(passed) (\(seconds(since: began))s)"))
      }
      return 0
    } catch {
      if let status = interruptedStatus { return status }
      say(
        .failed(
          "one-gate private-names: \(saidOfAnEnd(by: error)) (\(seconds(since: began))s)"))
      return switch error {
      case is NotJudged: notJudged
      case is KeyFound: keyFound
      case is PrivateNameFound: privateNameFound
      default: 1
      }
    }
  }
}

private func placeToRunIt(goesTo: String) -> String {
  "run one-gate private-names inside the checkout of \(goesTo), or a mirror of it (git clone --mirror)"
}

/// The repository that holds `folder`: a checkout's top folder, or a bare one's own.
private func repositoryRead(in folder: String, goesTo: String) throws -> String {
  let place = placeToRunIt(goesTo: goesTo)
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

/// A bare repository is a mirror, whose branches are origin's, or has origin's branch fetched into origin/…
/// (`originsBranch`): one with neither is refused, as what origin holds is not known there.
private func refuseABareRepositoryThatDoesNotSayWhatOriginHolds(
  _ repository: String, goesTo: String
) throws {
  let isBare = try answer(git(["rev-parse", "--is-bare-repository"]), in: repository) == "true"
  guard try !isBare || isMirror(repository) || fetchedOriginBranch(in: repository) != nil else {
    throw Refused(
      "\(repository) is a bare repository but no mirror of origin, and origin's branch is not fetched into it, so "
        + "what origin holds is not known: fetch it there (git config remote.origin.fetch "
        + "'+refs/heads/*:refs/remotes/origin/*', then git fetch origin), or \(placeToRunIt(goesTo: goesTo))"
    )
  }
}

/// One commit read as a push publishes it, as `privateNamesMain` says (`LookAtWhatIsPublished`). It is read from git
/// again for the names, as they are asked for once no key is found, and nothing bounds what a commit adds.
func refuseKeysAndPrivateNamesInTheCommit(
  of commit: String, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) throws -> String {
  let asked = "whether \(commit) is a commit"
  guard let full = try commitNamed(commit, whichTells: asked, in: repository) else {
    throw Refused("--commit takes a commit, and \(commit) names none here")
  }
  let short = try answer(git(["rev-parse", "--short", full]), in: repository)
  func look(for names: Set<String>) throws -> LookAtWhatIsPublished {
    var look = LookAtWhatIsPublished(
      repository: repository, names: names, tellsLinesOfAMessage: true)
    try look.read(commits: [full])
    return look
  }
  let read = try look(for: []).found
  let keys = read.flatMap(\.keysTold)
  let ofGitCrypt = try filesOfGitCrypt(committedBy: [full], repository: repository)
  let isPublished = try !keys.isEmpty && originHolds(among: [full], in: repository).contains(full)
  // a commit read in a repository off GitHub is published nowhere a public repository on GitHub is
  return try refuseKeysAndPrivateNames(
    at: "commit \(short)", read: saidOfBinary(in: read) + ofGitCrypt.said,
    goesTo: commitsRepository,
    mended: commitMended, offGitHub: nil, repository: repository, privateRepositories: listed,
    placesOfKeys: keys, inPlaintext: ofGitCrypt.inPlaintext,
    mendedOfAKey: isPublished ? nil : commitMended
  ) { sought in try look(for: sought).found.flatMap(\.namesTold) }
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

/// The repository commits are read in, as the words that name a place to run it in call it.
let commitsRepository = "the commit's repository"

/// The repository a text is read for, as the words that name a place to run it in call it.
let textsRepository = "the repository the text goes to"

/// What to do where origin, of the repository a text is read for, is not on GitHub.
let offGitHubFix =
  "run one-gate private-names --text inside the checkout of the repository the text goes to, or a mirror of it (git clone "
  + "--mirror), whose origin is its address on GitHub: a clone of a mirror has the mirror's folder for its origin"

/// A file's text read for keys and names, as `privateNamesMain` says; `file` is absolute or from `folder`. Each line names
/// the file with the bytes read of it, so a file written in part is seen to be.
private func refuseKeysAndPrivateNamesInTheText(
  of file: String, in folder: String, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws -> String {
  let (text, bytes) = try textToRead(of: file, in: folder)
  return try refuseKeysAndPrivateNames(
    at: file, read: " (\(bytes.count) bytes)", goesTo: textsRepository,
    mended: textMended,
    offGitHub: offGitHubFix,
    repository: repository, privateRepositories: listed,
    placesOfKeys: keysByLine(in: text).map { "\(file):\($0.line): \($0.kind)" },
    mendedOfAKey: textMended
  ) { sought in
    privateNamesByLine(in: text, among: sought).map { "\(file):\($0.line): \($0.name)" }
  }
}

/// The most bytes of a text that `--text` reads, which is held whole, with `--replaced-by` some times over: two hundred
/// times what GitHub takes for an issue.
let mostBytesOfAText = 16 << 20

/// textToRead: the text of a file as `--text` reads it, and its bytes: a regular file, or a link to
/// one, read whole as bytes, each byte that is no UTF-8 read as U+FFFD, which is of no word, so a name beside one is still found, as a
/// commit's message and a patch's lines are read. A file that holds a zero byte anywhere is refused, as text in UTF-16
/// or UTF-32 writes a zero between a name's letters, so no name would be found in it. One of more bytes than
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
        + "writes a zero between a name's letters): write the text in UTF-8 and run it again")
  }
  return (String(decoding: bytes, as: UTF8.self), bytes)
}

/// The mending of what a push would publish, as its refusal tells it: no commit pushed may name it, a later one that
/// takes the name out publishing the earlier still.
let commitMended =
  "a file not yet committed is reworded before its commit, and a commit before the push, by git commit --amend for "
  + "HEAD and git rebase's edit or reword for an older one"

/// The mending of a text, as its refusal tells it.
private let textMended = "a text is reworded before it is published, and read again"

/// What is looked for in the words of a public repository, or why nothing is.
enum PrivateNamesLookedFor {
  case nothing(why: String)
  /// `ordinary` are those of `names` that origin's tree holds, taken as words of the repository's own and not looked for.
  case names(repository: String, names: NamesOfPrivateRepositories, ordinary: [String])
}

/// `place` names the words for what is thrown, and `offGitHub` is nil where a repository whose origin is off GitHub has
/// nothing looked for, else the fix of its refusal. Throws `NotJudged` where the names, or the words origin's tree holds,
/// are not known.
func privateNamesLookedFor(
  in place: String, goesTo: String, offGitHub: String?, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws -> PrivateNamesLookedFor {
  try refuseABareRepositoryThatDoesNotSayWhatOriginHolds(repository, goesTo: goesTo)
  let (name, names): (String, NamesOfPrivateRepositories)
  switch try namesSought(repository: repository, privateRepositories: listed) {
  case .notNeeded(let why): return .nothing(why: why)
  case .offGitHub(let url):
    guard let fix = offGitHub else { return .nothing(why: originOffGitHub) }
    throw Refused(
      "no private repository's name was looked for in \(place), as origin "
        + (url.map { "(\($0)) is no repository on GitHub" } ?? "is not set") + ": \(fix)")
  case .notKnown(let why):
    throw NotJudged(
      description: "no private repository's name was looked for in \(place), as \(why)")
  case .sought(let own, let sought): (name, names) = (own, sought)
  }
  guard let published = try originsBranch(in: repository) else {
    if try isMirror(repository) {
      let head =
        try answerWhereItPasses(git(["symbolic-ref", "--quiet", "HEAD"]), in: repository)
        ?? "detached at \(answer(git(["rev-parse", "HEAD"]), in: repository))"
      throw NotJudged(
        description:
          "no private repository's name was looked for in \(place), as the mirror \(repository) names no commit by "
          + "its HEAD (\(head)), which stands for origin's branch, so the words its tree holds are not known: once "
          + "origin has a branch, git fetch there, then git symbolic-ref HEAD refs/heads/<origin's branch>"
      )
    }
    if let mirror = try mirrorOfTheWorktree(repository) {
      throw NotJudged(
        description:
          "no private repository's name was looked for in \(place), as it is run in a worktree of the mirror "
          + "\(mirror), which has no origin/… for origin's branch: run it in a clone of the mirror whose origin is "
          + "set to its address on GitHub (git clone --shared --no-checkout \(mirror) <folder>, then git -C <folder> "
          + "remote set-url origin git@github.com:\(name).git), or in the mirror itself")
    }
    throw NotJudged(
      description:
        "no private repository's name was looked for in \(place), as origin's branch is not fetched, so the "
        + "words its tree holds are not known")
  }
  let ordinary = try wordsStanding(in: published, among: names.all, repository: repository)
  return .names(repository: name, names: names, ordinary: ordinary.sorted())
}

/// A commit or a text read for keys, then for the names, as `privateNamesMain` says: `named` names it, `read` says how much was read of it (the
/// bytes of a file, the files of a commit whose lines were not), a name found is told as `<place>:<line>: <name>`, as a compiler tells a place, and `mended` is how
/// it is reworded, `mendedOfAKey` too where it is read for a key, nil where origin holds it already. Given is what is said where none is found.
private func refuseKeysAndPrivateNames(
  at named: String, read: String, goesTo: String, mended: String, offGitHub: String?,
  repository: String, privateRepositories listed: () throws -> [PrivateRepository],
  placesOfKeys keys: [String], inPlaintext: [String] = [], mendedOfAKey: String?,
  placesOfNames: (Set<String>) throws -> [String]
) throws -> String {
  guard inPlaintext.isEmpty, keys.isEmpty else {
    throw KeyFound(
      description: refusal(ofKeysAt: keys, inPlaintext: inPlaintext, mended: mendedOfAKey))
  }
  let place = named + read
  let looked: PrivateNamesLookedFor
  do {
    looked = try privateNamesLookedFor(
      in: place, goesTo: goesTo, offGitHub: offGitHub, repository: repository,
      privateRepositories: listed)
  } catch let notJudged as NotJudged {
    throw NotJudged(description: "\(place) \(saidThatNoKeyIsHeld); \(notJudged)")
  } catch let refused as Refused {
    throw Refused("\(place) \(saidThatNoKeyIsHeld); \(refused)", end: refused.end)
  }
  switch looked {
  case .nothing(let why):
    return
      "\(place) \(saidThatNoKeyIsHeld); no private repository's name was looked for in it, as \(why)"
  case .names(let name, let names, let ordinary):
    let found = try placesOfNames(names.without(ordinary).all)
    guard found.isEmpty else {
      throw PrivateNameFound(
        description: found.joined(separator: "\n") + "\n" + names.saidOfTheFormer(in: found)
          + namedPrivately(name, mended: mended))
    }
    return
      "\(place) \(saidThatNoKeyIsHeld) and names \(names.saidThatNoneIsNamed)" + butFor(ordinary)
      + saidOfNamesThatMayBeSaid(names.mayBeSaid)
  }
}

/// What is said of each place of a key, and how it is mended, nil in a commit that origin holds already, which no
/// rewording takes back: nothing here is a word of a key.
/// Both where both are found, as what mends the one leaves the other.
private func refusal(ofKeysAt keys: [String], inPlaintext: [String], mended: String?) -> String {
  ((inPlaintext.isEmpty ? [] : [refusal(ofPlaintextAt: inPlaintext)])
    + (keys.isEmpty ? [] : [refusal(ofKeysAt: keys, mended: mended)])).joined(separator: "\n")
}

private func refusal(ofKeysAt places: [String], mended: String?) -> String {
  places.joined(separator: "\n") + "\n" + mendOfAKey(mended)
    + "; private repositories' names are looked for once no key is found"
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

/// `one-gate private-names`' exit status when what it reads holds a key, or a commit a file of git-crypt's in plaintext, apart from `privateNameFound`, whose caller takes
/// the words after a place for a name to replace, and from every other status of OneGate's.
let keyFound: Int32 = 66

struct KeyFound: Error, CustomStringConvertible {
  let description: String
}

/// `one-gate private-names`' exit status when the words it reads name a private repository, apart from 1, any other
/// refusal (a word that names no commit, no file), so its caller reads no words: sysexits' EX_DATAERR.
let privateNameFound: Int32 = 65

struct PrivateNameFound: Error, CustomStringConvertible {
  let description: String
}

/// A common word GitHub may give as a repository's name, never looked for: everyone calls the repository of their
/// settings so, and the word tells nothing of whose it is.
let commonWordNeverLookedFor = "dotfiles"

/// What is looked for in a repository: nothing where it need not be or cannot be, each saying why, else the names of
/// the owner's private repositories but the common word, with the repository's own `owner/name`.
private enum NamesSought {
  case notNeeded(String)
  /// origin's URL, nil where it has none
  case offGitHub(String?)
  case notKnown(String)
  case sought(repository: String, names: NamesOfPrivateRepositories)
}

/// Throws where a signal ended what it asked: that is no answer that origin is elsewhere, which would pass. Throws too
/// where a private repository's description is one that `formerNames` refuses, as a name meant there would pass.
private func namesSought(
  repository: String, privateRepositories listed: () throws -> [PrivateRepository]
)
  throws -> NamesSought
{
  guard let name = try originOnGitHub(of: repository) else {
    return .offGitHub(try configuredOrigin(of: repository))
  }
  let privateRepositories: [PrivateRepository]
  do {
    privateRepositories = try listed()
  } catch {
    try refuseIfInterrupted()
    return .notKnown("GitHub did not give them: \(saidOfAnEnd(by: error))")
  }
  if let itself = try privateRepository(named: name, among: privateRepositories) {
    return .notNeeded(itself.said(of: name))
  }
  return .sought(repository: name, names: try .init(of: privateRepositories))
}

/// Why nothing is looked for in a repository off GitHub, where its words are passed.
let originOffGitHub = "origin is no repository on GitHub"

func namedPrivately(_ repository: String, mended: String) -> String {
  "each place above names a private repository of the owner's, which \(repository), a public one, must not: say "
    + "what it is in general words (an app, a user's report, a server); \(mended); a word that is said here as an "
    + "ordinary one may stand once the private repository's owner lets its name be said, which is the owner's to decide: "
    + "gh repo edit <owner>/<name> --add-topic \(topicOfANameThatMayBeSaid)"
}

func butFor(_ ordinary: [String]) -> String {
  ordinary.isEmpty
    ? ""
    : ", but for \(ordinary.joined(separator: " ")), taken as words of the repository's own as origin's tree "
      + "holds them: one that names the private repository there is mended in the tree"
}

func saidOfNamesThatMayBeSaid(_ names: [String]) -> String {
  names.isEmpty
    ? ""
    : "; not counted: \(names.joined(separator: " ")), which may be said, by the topic \(topicOfANameThatMayBeSaid) of "
      + "the repository on GitHub"
}

/// The topic, on GitHub, of a private repository whose names, now and before, may stand in a public one, for its owner to
/// decide.
let topicOfANameThatMayBeSaid = "name-may-be-said"

/// gh's exit status where a command needs a login and there is none, and for nothing else (`gh help exit-codes`).
private let ghIsNotSignedIn = End.exited(4)

/// Each private repository the user gh is logged in as can see, of every owner; a network that stalls ends it in
/// seconds, as each run asks it. That gh is not signed in is said in words of our own: gh's are advice, of several lines
/// for a workflow, which a run that goes on would seem to order. What else gh ends with is told by its words.
package func privateRepositoriesGitHubGives() throws -> [PrivateRepository] {
  guard (try? programOnPath("gh")) != nil else {
    throw Refused("this machine has no gh, which asks GitHub for them")
  }
  let listed: String
  do {
    listed = try answer(
      [
        "gh", "api", "--paginate", "user/repos?visibility=private&per_page=100", "--jq",
        ".[] | [.full_name, .description] + .topics | @tsv",
      ],
      stoppingAfter: .seconds(30))
  } catch let refused as Refused where refused.end == ghIsNotSignedIn {
    throw Refused("gh is not signed in here (gh auth status tells of it)", end: refused.end)
  }
  return listed.split(separator: "\n").map { privateRepository(listedAs: $0) }
}

/// A line of jq's `@tsv`: the name, the description, empty where it is null, then each topic.
func privateRepository(listedAs line: Substring) -> PrivateRepository {
  let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
  // @tsv writes these four as a backslash and a letter
  let written: [Character: String] = ["t": "\t", "n": "\n", "r": "\r", "\\": "\\"]
  let description = (fields.dropFirst().first ?? "").replacing(/\\([tnr\\])/) {
    written[$0.output.1.first ?? "\\"] ?? ""
  }
  return PrivateRepository(
    fields[0], description: description,
    nameMayBeSaid: fields.dropFirst(2).contains(topicOfANameThatMayBeSaid))
}

/// What `keysAndPrivateNamesUnpublished` found.
struct FoundUnpublished {
  /// Each place of a key, as `<place>: <kind>`, of each commit the first `mostPlacesKept`, and how many more there are.
  var keys: [String] = []
  /// The files that the commits give to git-crypt.
  var ofGitCrypt = FilesOfGitCrypt()
  /// Each place of a name, as `<place>: <name>`, as the keys'.
  var found: [String] = []
  /// Those of the names that origin's tree holds, which are not looked for.
  let ordinary: [String]
  /// How many files were read by their path alone, as git takes them for binary (`saidOfBinary(in:)`).
  var saidOfBinary = ""
}

/// The keys, and each of `names`, in what a push to origin would publish: in each commit origin lacks, its message, the
/// paths of the files it adds and the lines it adds, then in what is not yet committed. Each is read from git once and
/// as git prints it, so that no file, commit or history is held (`LookAtWhatIsPublished`). Nil where origin has no
/// branch of HEAD's history fetched.
func keysAndPrivateNamesUnpublished(repository: String, names: Set<String>) throws
  -> FoundUnpublished?
{
  guard let published = try publishedBranch(of: repository),
    let commits = try unpublishedCommits(repository: repository)
  else { return nil }
  let ordinary = try wordsStanding(in: published, among: names, repository: repository)
  var all = FoundUnpublished(ordinary: ordinary.sorted())
  all.ofGitCrypt = try filesOfGitCrypt(committedBy: commits, repository: repository)
  var look = LookAtWhatIsPublished(
    repository: repository, names: names.subtracting(ordinary), tellsLinesOfAMessage: false)
  try look.read(commits: commits)
  try look.readWhatIsNotCommitted(since: headOrNoFile(of: repository))
  let read = look.found
  (all.keys, all.found) = (read.flatMap(\.keysTold), read.flatMap(\.namesTold))
  all.saidOfBinary = saidOfBinary(in: read)
  return all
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

/// origin's branch as `one-gate private-names` reads its words: in a mirror of origin (`isMirror`), which has no
/// origin/…, HEAD, as its fetch (+refs/*:refs/*) sets each branch to origin's; in a checkout `publishedBranch`.
private func originsBranch(in repository: String) throws -> String? {
  guard try isMirror(repository) else { return try publishedBranch(of: repository) }
  let (end, _) = try attemptInOneLog(
    git(["rev-parse", "--verify", "--quiet", "HEAD^{commit}"]), in: repository)
  return end == .exited(0) ? "HEAD" : nil
}

/// The mirror a worktree is of (`git worktree add` in a mirror): its config is the mirror's, which says
/// remote.origin.mirror, and it has no origin/…; nil for any other repository. The mirror itself, whose config is the
/// same, is not asked about.
private func mirrorOfTheWorktree(_ repository: String) throws -> String? {
  guard try isSetToMirrorOrigin(repository) else { return nil }
  return try answer(
    git(["rev-parse", "--path-format=absolute", "--git-common-dir"]), in: repository)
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

/// Those of `names` that stand as words in the tree of `ref`, in a file or a path: in what git prints of the tree alone,
/// as what it warns of may hold a name too, in a folder's path. Of a file that is binary by its bytes or by the tree's own
/// .gitattributes the path alone is read, and nothing beside the repository has a say in that, as in the look itself
/// (`gitJudgesWhatIsText`): a name that stands in compressed bytes by chance is no word of the repository's. Refused where
/// git cannot search the tree, as which names are the repository's own words is not known then.
private func wordsStanding(in ref: String, among names: Set<String>, repository: String) throws
  -> Set<String>
{
  guard !names.isEmpty else { return [] }
  // one alternation, not a pattern a name: git grep -i -F with 46 patterns took 39 s over a tree an alternation reads
  // in under half of one. Without -w, as -w with an alternation tries the longest name at a place alone (kite.js at
  // kite.json) and leaves the line; the lines hold every place a name may stand, and privateNamesIn reads the word
  let alternation = names.sorted().map { name in
    // by scalars, as grep reads the pattern
    name.unicodeScalars.map {
      "\\.[]()*+?{}|^$".unicodeScalars.contains($0) ? "\\\($0)" : "\($0)"
    }.joined()
  }.joined(separator: "|")
  func notSearched(_ refused: Refused) throws -> Refused {
    Refused(
      "which of the private names origin's branch holds already is not known, as \(ref) of \(repository) cannot be "
        + "searched: \(refused)\n\(try mendOfWhatIsLacking(in: repository))", end: refused.end)
  }
  // the id of the commit and not of its tree, as git grep goes by no attribute in a tree given by itself; that of a tree
  // where `ref` is one, the empty one that an origin with no branch holds
  let commit = try answer(git(["rev-parse", "--verify", ref]), in: repository)
  if try isAPartialClone(repository) {
    // its own git asks origin for all that it lacks of these files, and for a link's words too, in one go before it counts
    // their lines, as no git does in the repository that borrows them
    _ = try answerWhereItPasses(
      git([
        "diff", "--shortstat", "--no-renames", "--no-ext-diff", "--no-textconv",
        emptyTree(in: repository), commit,
      ]), in: repository, refused: { throw try notSearched($0) })
  }
  let lines = try withCommittedBytes(of: repository) { borrowed, environment in
    let environment = ProgramEnvironment.ofThisProcess(adding: environment)
    // that each object of the tree is there, as git grep passes over a file whose object is not and ends as it does of the rest
    _ = try answerWhereItPasses(
      git(["rev-list", "--objects", "--no-walk", "--quiet", commit]), in: borrowed,
      environment: environment, refused: { throw try notSearched($0) })
    let tree = try answer(git(["rev-parse", "\(commit)^{tree}"]), in: borrowed)
    let attributes = try attributesHeld(by: [tree], in: borrowed)[tree] ?? AttributesHeld()
    let source = try attributes.source(
      of: tree, in: repository, writingInto: "\(borrowed)/.git/objects")
    let words = ["grep", "-I", "-h", "-i", "-E", "-e", "(\(alternation))", commit]
    return try toldOfAnOlderGit {
      try answerWhereItPasses(
        git([takingAttributes(from: source)] + words), in: borrowed, environment: environment,
        refused: { refused in
          // 1 is where no line matches, and 129 where git knows no --attr-source
          if refused.end == .exited(129) { throw refused }
          if refused.end != .exited(1) { throw try notSearched(refused) }
        })
    }
  }
  let paths = try answer(git(["ls-tree", "-r", "-z", "--name-only", ref]), in: repository)
    .replacingOccurrences(of: "\0", with: "\n")
  return Set(privateNamesIn(paths, among: names)).union(
    privateNamesIn(lines ?? "", among: names))
}

/// Whether a character is of a word as a name is read: a letter or a digit of any script, `_` or `-`.
func isOfAWord(_ character: Character) -> Bool {
  character.isLetter || character.isNumber || character == "_" || character == "-"
}

/// Each of `names` that `text` holds as a word of its own, in any case, once, in the order they first stand: a word
/// runs over letters, digits, `_` and `-`, so a name inside a longer word or a longer hyphened name is not it. A name
/// that holds a dot, as GitHub allows (`kite.js`, `.github`), is words joined by dots: a run of words and dots is read
/// for each of its words and each stretch of them joined by its dots, of as many words as a name holds, so `kite.md`
/// holds `kite` and `kite.json` no `kite.js`.
func privateNamesIn(_ text: String, among names: Set<String>) -> [String] {
  var found: [String] = []
  var held: Set<String> = []
  eachPlaceOfAPrivateName(in: text, among: names) { name, _ in
    if held.insert(name).inserted { found.append(name) }
  }
  return found
}

/// What a word that stands between hyphens is read as, `kite` in `--kite`.
func withoutHyphensAtItsEnds(_ word: Substring) -> Substring {
  let begun = word.drop(while: { $0 == "-" })
  guard let last = begun.lastIndex(where: { $0 != "-" }) else { return begun }
  return begun[...last]
}

/// `name` as `eachPlaceOfAPrivateName` reads it where a text holds it, each of its words between dots without the hyphens at
/// its ends: looked for with them, `kite-` would be found nowhere. One of nothing but hyphens and dots stays as it is, and
/// is found nowhere, as what is left of it stands wherever two dots do.
func asReadInAText(_ name: some StringProtocol) -> String {
  let read = String(name).split(separator: ".", omittingEmptySubsequences: false)
    .map(withoutHyphensAtItsEnds).joined(separator: ".")
  return read.allSatisfy { $0 == "." } ? String(name) : read
}

/// Of how many words between dots the name of the most is.
func mostWordsOfAName(among names: Set<String>) -> Int {
  1 + (names.map { $0.count(where: { $0 == "." }) }.max() ?? 0)
}

/// Whether a character is of words that stand joined by dots.
func isOfARunOfWords(_ character: Character) -> Bool { isOfAWord(character) || character == "." }

/// How many times longer than a name, in bytes of UTF-8, a word may be that is read as it: `KITE` with the sign of kelvin
/// for its K, of three bytes, is `kite` in small letters, and no letter is written in more for one of a byte.
private let mostBytesForOneOfAName = 3

/// Whether a byte of ASCII is of a word as `isOfAWord` reads a character of it: a letter or a digit, `_` or `-`. A byte
/// of ASCII is a scalar on its own, and of it a character, as no mark that joins the one before it is of ASCII. The bytes
/// are written as numbers, which a debug build reads without a call each.
func isOfAWord(_ byte: UInt8) -> Bool {
  // a-z, A-Z, 0-9, `_`, `-`
  (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x41 && byte <= 0x5A)
    || (byte >= 0x30 && byte <= 0x39) || byte == 0x5F || byte == 0x2D
}

/// Gives `found` each place where `privateNamesIn` finds one, by the word it begins with, and of those of one word the
/// shorter first. Two may share a word, as those of `kite` and of `kite.js`. Held are as many words as a name has: neither
/// a list of a text's words, which may be a stranger's, nor of its finds, and no word is copied that is longer than a name.
///
/// The text is passed over once, by its bytes, and each byte costs a few compares: a byte of ASCII is a character on its
/// own and is told by its value, and a stretch of words that is of ASCII alone is compared with the names of as many bytes,
/// each lowered as ASCII lowers, without a word being written out. A character that holds a byte outside ASCII is read by
/// the String, which joins the marks after a letter into its character and reads a character's kind from its first scalar
/// (`isOfAWord`), and a stretch with any of them is written out and lowered (`lowercased()`), as every stretch was, which
/// finds a name outside ASCII. A line of millions of words costs its bytes and nothing a word.
func eachPlaceOfAPrivateName(
  in text: String, among names: Set<String>,
  _ found: (_ name: String, _ at: Range<String.Index>) -> Void
) {
  let mostWords = mostWordsOfAName(among: names)
  let mostBytes = mostBytesForOneOfAName * (names.map(\.utf8.count).max() ?? 0)
  // the names of ASCII alone by how many bytes they hold, in small letters as GitHub gives them, for a stretch of ASCII to
  // be told by each of as many; none is longer than `mostBytes`
  var namesOfASCII = [[(name: String, bytes: [UInt8])]](repeating: [], count: mostBytes + 1)
  for name in names where name.utf8.allSatisfy({ $0 < 0x80 }) {
    namesOfASCII[name.utf8.count].append((name, Array(name.utf8)))
  }
  // the text's bytes, read at each byte with no index of the String: a copy of the text, which the caller holds already
  let bytes = Array(text.utf8)
  let utf8 = text.utf8
  // `.`, `-` and CR: in ASCII
  let (dot, hyphen, carriageReturn): (UInt8, UInt8, UInt8) = (0x2E, 0x2D, 0x0D)

  /// The kind of a character of the text, as the look tells them apart.
  enum Kind { case separator, word, dot }

  /// A word of the text: its bytes, with the hyphens at its ends left out, and whether it is of ASCII alone.
  struct Word {
    var bytes: Range<Int>
    var isASCII: Bool
  }

  /// The place in `text` of the byte at `at`, which begins a character.
  func index(_ at: Int) -> String.Index {
    guard let place = String.Index(utf8.index(utf8.startIndex, offsetBy: at), within: text) else {
      fatalError(
        "the look for private names takes byte \(at) for a character's first, and it begins none: this is a fault of "
          + "OneGate's, report it to OneGate with this line")
    }
    return place
  }

  /// The character that begins at `at`, and where the next begins. A byte of ASCII with none outside ASCII after it is a
  /// character on its own, but a carriage return, which a line feed after it makes one character with it. Any other is
  /// read by the String: a mark outside ASCII joins the character before it, and a character of more than one scalar is
  /// neither `_` nor `-`.
  func character(at position: Int) -> (kind: Kind, end: Int) {
    let byte = bytes[position]
    if byte < 0x80, byte != carriageReturn,
      position + 1 == bytes.count || bytes[position + 1] < 0x80
    {
      return (byte == dot ? .dot : isOfAWord(byte) ? .word : .separator, position + 1)
    }
    let begins = index(position)
    let character = text[begins]
    guard let next = text.index(after: begins).samePosition(in: utf8) else {
      fatalError(
        "the look for private names finds no byte after the character that begins at byte \(position) of a text of "
          + "\(bytes.count) bytes: this is a fault of OneGate's, report it to OneGate with this line"
      )
    }
    return (
      character == "." ? .dot : isOfAWord(character) ? .word : .separator,
      utf8.distance(from: utf8.startIndex, to: next)
    )
  }

  /// The word that begins at `start`, empty where a character of no word stands, and where it ends: a character of no
  /// word ends it, a dot too. The hyphens at its ends are none of it where each is a character of its own: one that stands in
  /// a character with the letter before it, `\u{0D4E}-`, is of the word, as `asReadInAText` reads it. A hyphen read by its
  /// byte is a character of its own, as none of ASCII joins what comes before it, and one read with the letter before it by
  /// the String is not; so the word's end is the end of the last character that is not a hyphen by itself.
  func word(from start: Int) -> (Word, Int) {
    var (at, isASCII) = (start, true)
    var end = start
    while at < bytes.count {
      let byte = bytes[at]
      if byte >= 0x80 || (at + 1 < bytes.count && bytes[at + 1] >= 0x80) {
        let (kind, endOfCharacter) = character(at: at)
        guard kind == .word else { break }
        (at, isASCII, end) = (endOfCharacter, false, endOfCharacter)
        continue
      }
      guard isOfAWord(byte) else { break }
      at += 1
      if byte != hyphen { end = at }
    }
    // a hyphen at a word's beginning is a character of its own, whatever follows it: a character of more than one scalar that
    // begins with one is neither a letter nor `-` by its first scalar, so it is of no word
    var begins = start
    while begins < end, bytes[begins] == hyphen { begins += 1 }
    return (Word(bytes: begins..<end, isASCII: isASCII), at)
  }

  /// Whether a stretch of words of ASCII alone, each lowered as ASCII lowers and the dots between them, is the name of
  /// `its` bytes: compared byte by byte, so that the stretch is not written out. `words` are the stretch's, in a ring of
  /// `mostWords` places from `head`.
  func isName(_ its: [UInt8], in words: [Word], from head: Int, count: Int) -> Bool {
    var at = 0
    for place in 0..<count {
      let word = words[(head + place) % mostWords]
      if place > 0 {
        guard its[at] == dot else { return false }
        at += 1
      }
      for position in word.bytes {
        let byte = bytes[position]
        // A-Z lowered: ASCII lowers by 32
        let lowered = byte >= 0x41 && byte <= 0x5A ? byte + 32 : byte
        guard its[at] == lowered else { return false }
        at += 1
      }
    }
    return true
  }

  /// The name that is a stretch of `count` words from `head` in a ring of `mostWords`, where there is one: told by its
  /// bytes with each name of ASCII of as many where all are of ASCII, else written out, lowered and looked for among
  /// `names`, as every stretch was before the bytes were read.
  func name(in words: [Word], from head: Int, count: Int) -> String? {
    var (length, isASCII) = (count - 1, true)
    for place in 0..<count {
      let word = words[(head + place) % mostWords]
      length += word.bytes.count
      if !word.isASCII { isASCII = false }
    }
    if isASCII {
      for (name, its) in namesOfASCII[length] where isName(its, in: words, from: head, count: count)
      {
        return name
      }
      return nil
    }
    var written = ""
    for place in 0..<count {
      if place > 0 { written += "." }
      written += String(decoding: bytes[words[(head + place) % mostWords].bytes], as: UTF8.self)
    }
    let lowered = written.lowercased()
    return names.contains(lowered) ? lowered : nil
  }

  /// The run that begins at `start`, a word's first character or a dot: `mostWords` of its words at once in `words`, a
  /// ring from `head`, each word with a dot between it and the next, and each stretch of them that begins with the first
  /// compared with the names as `privateNamesIn` reads it, the shorter first. Answers where the look goes on: past the
  /// character that ended the run, neither of a word nor a dot, or at the text's end.
  func run(from start: Int, words: inout [Word]) -> Int {
    var (head, count) = (0, 0)
    var (at, isRunOver) = (start, false)
    var after = bytes.count
    repeat {
      while !isRunOver, count < mostWords {
        let (word, end) = word(from: at)
        words[(head + count) % mostWords] = word
        count += 1
        at = end
        // a dot goes on with the run
        if at == bytes.count {
          isRunOver = true
        } else {
          let next = character(at: at)
          if next.kind == .dot {
            at = next.end
          } else {
            (isRunOver, after) = (true, next.end)
          }
        }
      }
      var counted = 0
      for last in 0..<count {
        counted += words[(head + last) % mostWords].bytes.count + (last > 0 ? 1 : 0)
        if counted > mostBytes { break }
        if let name = name(in: words, from: head, count: last + 1) {
          let begins = words[head % mostWords].bytes.lowerBound
          let ends = words[(head + last) % mostWords].bytes.upperBound
          found(name, index(begins)..<index(ends))
        }
      }
      head += 1
      count -= 1
    } while count > 0 || !isRunOver
    return after
  }

  /// Passes over the bytes: a run begins at a word's first character or at a dot, and what stands before is passed over.
  func read() {
    var words = [Word](repeating: Word(bytes: 0..<0, isASCII: true), count: mostWords)
    var at = 0
    while at < bytes.count {
      let (kind, end) = character(at: at)
      at = kind == .separator ? end : run(from: at, words: &words)
    }
  }

  read()
}

/// Each of `names` that each line of `text` holds, as `privateNamesIn` reads a line, with the line's number from 1, in
/// the order they stand: a line ends at each newline (LF, CRLF, CR), as an editor counts them.
func privateNamesByLine(in text: String, among names: Set<String>) -> [(line: Int, name: String)] {
  var found: [(line: Int, name: String)] = []
  var (rest, line) = (text[...], 1)
  while !rest.isEmpty {
    let end = rest.firstIndex(where: \.isNewline) ?? rest.endIndex
    found += privateNamesIn(String(rest[..<end]), among: names).map { (line, $0) }
    rest = end == rest.endIndex ? "" : rest[rest.index(after: end)...]
    line += 1
  }
  return found
}

/// `owner/name` of a GitHub origin, by ssh or https, with a user (a token) or a port in it; nil for any other host.
func gitHubName(ofOrigin url: String) -> String? {
  let path = url.wholeMatch(
    of:
      /(?:git@github\.com:|(?:https|ssh):\/\/(?:[^@\/]+@)?github\.com(?::[0-9]+)?\/)(.+?)(?:\.git)?\/?/
  )
  return path.map { String($0.1) }
}
