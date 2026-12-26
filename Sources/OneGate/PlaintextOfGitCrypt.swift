import Foundation

/// How many files of a commit are asked for at a time, as nothing bounds how many it holds: by two programs of git's.
private let filesAskedAtOnce = 5000

/// What each file that git-crypt encrypted begins with.
private let headerOfGitCrypt = Data("\0GITCRYPT\0".utf8)

/// The files that the commits give to git-crypt, with each that a commit publishes in plaintext though its own
/// .gitattributes gives it to git-crypt, as one committed where git-crypt was not unlocked, or where its filter was not
/// set, by which git takes the file as it is: by its path, with nothing of what it holds. Of a commit those it changes are
/// asked for, and where it changes a .gitattributes all that it holds; of a merge, those a parent does not publish so
/// already.
///
/// The attributes are those of the commit, not the checkout's nor those this clone or this machine adds, which would hide
/// a file from the look (`-filter`), and its parents those that it names (`variablesOfEachGit`). A .gitattributes that is
/// encrypted itself is one git reads nothing in where git-crypt is locked, so each file in plaintext beneath it is told; a
/// .gitattributes in plaintext is as git-crypt asks for it. An empty file holds nothing, and some versions of git-crypt
/// leave it empty.
///
/// Where no commit asked for names git-crypt in a .gitattributes, each 500 commits cost four programs. One that does costs
/// some four more, and two for each further `filesAskedAtOnce` of its files.
func filesOfGitCrypt(committedBy commits: [String], repository: String) throws -> FilesOfGitCrypt {
  var found = FilesOfGitCrypt()
  // a first push publishes a whole history, of which so many commits are held at a time
  for start in stride(from: 0, to: commits.count, by: 500) {
    let some = Array(commits[start..<min(start + 500, commits.count)])
    try inFolder { scratch in
      try LookForPlaintext(repository: repository, scratch: scratch).look(at: some, &found)
    }
  }
  return found
}

struct FilesOfGitCrypt {
  /// Of each commit that holds one in plaintext, by its id and its short id, which those are.
  fileprivate(set) var ofCommits: [(commit: String, short: String, files: PlacesOfFinds)] = []
  /// How many were asked for of each commit by its id, one that several commits hold as often.
  fileprivate(set) var askedOf: [String: Int] = [:]

  /// Each that is in plaintext, as it is told with its commit.
  var inPlaintext: [String] { ofCommits.flatMap { $0.files.told(of: $0.short) } }

  var asked: Int { askedOf.values.reduce(0, +) }

  var said: String { said(butOf: []) }

  /// Said behind what was read where none is in plaintext, `others` left out, and nothing where none was asked for.
  func said(butOf others: Set<String>) -> String {
    let asked = askedOf.filter { !others.contains($0.key) }.values.reduce(0, +)
    return asked == 0
      ? "" : " (its \(asked) file\(asked == 1 ? "" : "s") of git-crypt's encrypted or empty)"
  }
}

/// What is told of those in plaintext, each place on a line of its own.
func refusal(ofPlaintextAt places: [String]) -> String {
  places.joined(separator: "\n") + "\n" + mendOfPlaintext
}

/// Said below the places, or of a commit's line of its own.
let mendOfPlaintext =
  "each file above is one that the commit gives to git-crypt and holds in plaintext, as it was committed where "
  + "git-crypt was not unlocked or its filter was not set: take it out of each commit that is not pushed yet, by git "
  + "commit --amend for HEAD and git rebase's edit for an older one, each after git-crypt unlock and git-crypt status "
  + "-f, which stages the encrypted version of what was committed in plaintext; a later commit that encrypts it "
  + "publishes the earlier still. Where one was pushed before, the secret in it is revoked with whoever gave it, as "
  + "taking it out of the history does not undo that it was read"

private struct LookForPlaintext {
  let repository: String
  let scratch: String
  /// A repository of no attributes and no config of its own whose objects are the repository's.
  private let borrowed: String

  init(repository: String, scratch: String) throws {
    (self.repository, self.scratch) = (repository, scratch)
    borrowed = "\(scratch)/borrowed"
  }

  /// A file as a tree holds it.
  private struct File {
    let path: Data
    let id: String

    init(path: Data, id: String) { (self.path, self.id) = (path, id) }
    init(_ told: DifferenceTold) { self.init(path: told.path, id: told.id) }

    var name: String { String(decoding: path, as: UTF8.self) }
    var isOfAttributes: Bool {
      path.split(separator: UInt8(ascii: "/")).last == Data(".gitattributes".utf8)
    }
  }

  /// What the .gitattributes of a tree say of git-crypt.
  private struct Attributes {
    let tree: String
    let held: AttributesHeld
    let nameGitCrypt: Bool
    /// The folders whose .gitattributes is encrypted, each with a / at its end, and the root as nothing.
    let foldersOfEncrypted: [Data]

    var sayNothing: Bool { !nameGitCrypt && foldersOfEncrypted.isEmpty }
  }

  func look(at commits: [String], _ found: inout FilesOfGitCrypt) throws {
    let attributes = try attributes(of: commits)
    for (commit, itsOwn) in zip(commits, attributes) where !itsOwn.sayNothing {
      let parents = try answer(git(["rev-parse", "\(commit)^@"]), in: repository)
        .split(separator: "\n").map(String.init)
      // of a merge's alone, as git tells a file that it has otherwise than several of its parents once for each of them
      var askedOfTheMerge: Set<Data> = []
      try eachPortionToAsk(of: commit) { files in
        try refuseIfInterrupted()
        let given = try givenToGitCrypt(among: files, by: itsOwn).filter {
          parents.count < 2 || askedOfTheMerge.insert($0.path).inserted
        }
        if !given.isEmpty { found.askedOf[commit, default: 0] += given.count }
        let inPlaintext = try inPlaintext(among: given)
        if inPlaintext.isEmpty { return }
        let publishedByAParent = try publishedSo(inPlaintext, byAParentAmong: parents)
        let itsOwn = inPlaintext.filter { !publishedByAParent.contains($0.path) }
        if itsOwn.isEmpty { return }
        if found.ofCommits.last?.commit != commit {
          let short = try answer(git(["rev-parse", "--short", commit]), in: repository)
          found.ofCommits.append((commit, short, PlacesOfFinds()))
        }
        for file in itsOwn {
          found.ofCommits[found.ofCommits.count - 1].files.add(.file(file.name), "in plaintext")
        }
      }
    }
  }

  /// Gives `work` the regular files that the commit has otherwise than a parent, or where a .gitattributes is among them
  /// all it holds, `filesAskedAtOnce` at a time: git gives no link and no repository to a filter.
  private func eachPortionToAsk(of commit: String, _ work: ([File]) throws -> Void) throws {
    // a file of its own, as `work` has git print other lists while this one is read
    let list = "\(scratch)/files"
    let words = ["diff-tree", "-m", "-r", "--root", "-z", "--no-commit-id", "--no-renames", commit]
    try print(words, to: list)
    var changesAttributes = false
    _ = try eachDifference(in: list, printedBy: words) { told in
      if File(told).isOfAttributes { changesAttributes = true }
    }
    var some: [File] = []
    func take(_ file: File) throws {
      some.append(file)
      if some.count == filesAskedAtOnce {
        try work(some)
        some.removeAll(keepingCapacity: true)
      }
    }
    if changesAttributes {
      try eachFileHeld(by: commit, listedIn: list, take)
    } else {
      _ = try eachDifference(in: list, printedBy: words) { told in
        if told.isARegularFile { try take(File(told)) }
      }
    }
    if !some.isEmpty { try work(some) }
  }

  /// Gives `take` each regular file that the commit holds, or of those at `paths`, by a list that git writes to `list`.
  private func eachFileHeld(
    by commit: String, at paths: [Data] = [], listedIn list: String, _ take: (File) throws -> Void
  ) throws {
    let named = paths.map { String(decoding: $0, as: UTF8.self) }
    let words = ["--literal-pathspecs", "ls-tree", "-r", "-z", commit, "--"] + named
    try print(words, to: list)
    var bytes = try BytesRead(file: list, printedBy: git(words))
    while let entry = try bytes.part(endedBy: 0) {
      // mode, type and id, then the path
      let told = entry.prefix { $0 != UInt8(ascii: "\t") }
      let words = String(decoding: told, as: UTF8.self).split(separator: " ")
      guard words.count == 3, told.count < entry.count else {
        throw notReadOfAttributes(entry, of: "ls-tree")
      }
      if words[0].hasPrefix("100") {
        try take(File(path: Data(entry[(told.endIndex + 1)...]), id: String(words[2])))
      }
    }
  }

  /// Those of `files` that a commit's attributes give to git-crypt, or that an encrypted .gitattributes may give to it.
  private func givenToGitCrypt(among files: [File], by attributes: Attributes) throws -> [File] {
    var given =
      attributes.nameGitCrypt ? try pathsGivenToGitCrypt(among: files, by: attributes) : []
    for folder in attributes.foldersOfEncrypted {
      given.formUnion(files.map(\.path).filter { $0.starts(with: folder) })
    }
    return files.filter { !$0.isOfAttributes && given.contains($0.path) }
  }

  /// Those of `files` that are neither encrypted nor empty.
  private func inPlaintext(among files: [File]) throws -> [File] {
    var inPlaintext: Set<String> = []
    try eachBeginning(of: Set(files.map(\.id)), bytes: headerOfGitCrypt.count) { id, beginning in
      if !beginning.isEmpty, beginning != headerOfGitCrypt { inPlaintext.insert(id) }
    }
    return files.filter { inPlaintext.contains($0.id) }
  }

  /// The paths of `files` that a parent of the merge holds with the same bytes in plaintext, given to git-crypt there too:
  /// that is told of the parent's own commit, or origin has it. None for a commit that is no merge.
  private func publishedSo(_ files: [File], byAParentAmong parents: [String]) throws -> Set<Data> {
    if parents.count < 2 { return [] }
    var published: Set<Data> = []
    for (parent, itsOwn) in zip(parents, try attributes(of: parents)) where !itsOwn.sayNothing {
      // by paths among the words of a command, so many at a time
      for start in stride(from: 0, to: files.count, by: 500) {
        let some = files[start..<min(start + 500, files.count)]
        let ids = Dictionary(some.map { ($0.path, $0.id) }) { $1 }
        var same: [File] = []
        try eachFileHeld(by: parent, at: some.map(\.path), listedIn: "\(scratch)/printed") { file in
          if ids[file.path] == file.id { same.append(file) }
        }
        let given = try givenToGitCrypt(among: same, by: itsOwn)
        published.formUnion(try inPlaintext(among: given).map(\.path))
      }
    }
    return published
  }

  /// What each commit's .gitattributes say of git-crypt, all of them read by four programs.
  private func attributes(of commits: [String]) throws -> [Attributes] {
    let trees = try printed(
      by: ["cat-file", "--batch-check=%(objectname)"],
      reading: Data(commits.map { "\($0)^{tree}\n" }.joined().utf8)
    ).split(separator: UInt8(ascii: "\n")).map { String(decoding: $0, as: UTF8.self) }
    guard trees.count == commits.count, trees.allSatisfy({ $0.allSatisfy(\.isHexDigit) }) else {
      throw Refused(
        "whether a file that is given to git-crypt is committed in plaintext is not known, as git cat-file gives no tree of "
          + "one of the commits: \(trees.first { !$0.allSatisfy(\.isHexDigit) } ?? "fewer trees than commits")"
      )
    }
    let held = try attributesHeld(by: trees, in: repository)
    let ids = idsOfAttributes(heldBy: held)
    // one of more bytes is taken as one that names git-crypt
    let most = 1024 * 1024
    var (encrypted, nameGitCrypt): (Set<String>, Set<String>) = ([], [])
    try eachBeginning(of: ids, bytes: most) { id, text in
      if text.starts(with: headerOfGitCrypt) {
        encrypted.insert(id)
      } else if text.count == most || text.range(of: Data("git-crypt".utf8)) != nil {
        nameGitCrypt.insert(id)
      }
    }
    return trees.map { tree in
      let itsOwn = held[tree] ?? AttributesHeld()
      return Attributes(
        tree: tree, held: itsOwn,
        nameGitCrypt: itsOwn.files.values.contains(where: nameGitCrypt.contains),
        foldersOfEncrypted: itsOwn.files.filter { encrypted.contains($0.value) }
          .map { $0.key.dropLast(".gitattributes".utf8.count) })
    }
  }

  private func pathsGivenToGitCrypt(among files: [File], by attributes: Attributes) throws
    -> Set<Data>
  {
    if files.isEmpty { return [] }
    if !FileManager.default.fileExists(atPath: borrowed) {
      try makeARepository(borrowed, borrowingTheObjectsOf: repository)
    }
    let source = try attributes.held.source(
      of: attributes.tree, in: repository, writingInto: "\(borrowed)/.git/objects")
    let said: Data
    do {
      said = try printed(
        by: ["check-attr", "--source=\(source)", "--stdin", "-z", "filter"], in: borrowed,
        reading: Data(files.map(\.path).joined(separator: [0])),
        environment: .ofThisProcess(adding: noConfigOfTheUser))
    } catch let refused as Refused where refused.end == .exited(129) {
      throw Refused(
        "whether a file that is given to git-crypt is committed in plaintext is not known, as git check-attr --source is "
          + "of git 2.40 or later, and \(try answer(git(["--version"]), in: repository)) answered: install git 2.40 or later "
          + "here", end: refused.end)
    }
    // path, attribute, value, each ended by a NUL
    let words = said.split(separator: 0, omittingEmptySubsequences: false)
    guard words.count == 3 * files.count + 1 else {
      throw notReadOfAttributes(Array(words.first ?? Data()), of: "check-attr")
    }
    var given: Set<Data> = []
    for at in stride(from: 0, to: words.count - 1, by: 3)
    where isAFilterOfGitCrypt(String(decoding: words[at + 2], as: UTF8.self)) {
      given.insert(Data(words[at]))
    }
    return given
  }

  /// Gives `take` the first bytes of each blob with its id, `most` at the most. git prints each blob whole, and it is read as
  /// it comes, so that its size is held nowhere.
  private func eachBeginning(
    of ids: Set<String>, bytes most: Int, _ take: (_ id: String, _ beginning: Data) -> Void
  ) throws {
    if ids.isEmpty { return }
    let given = "\(scratch)/input"
    try Data(ids.map { "\($0)\n" }.joined().utf8).write(to: URL(fileURLWithPath: given))
    let count = try sayingWhatMends(
      repository,
      whereItIsNotKnown: "whether a file that is given to git-crypt is committed in plaintext"
    ) {
      try reading(
        whatIsPrintedBy: git(["cat-file", "--batch", "--buffer"]), in: repository, reading: given
      ) { bytes in
        var count = 0
        // id, type and size, then the blob and the end of its line
        while let line = try bytes.part(endedBy: UInt8(ascii: "\n")) {
          let words = String(decoding: line, as: UTF8.self).split(separator: " ")
          guard words.count == 3, let size = Int(words[2]) else {
            throw Refused(
              "whether a file that is given to git-crypt is committed in plaintext is not known, as git cannot read it: git "
                + "cat-file answered \(String(decoding: line, as: UTF8.self))\n\(mendOfWhatNoOriginPromised)"
            )
          }
          take(String(words[0]), Data(try bytes.take(size, keeping: most)))
          _ = try bytes.take(1, keeping: 0)
          count += 1
        }
        return count
      }
    }
    guard count == ids.count else { throw notReadOfAttributes([], of: "cat-file") }
  }

  private func printed(
    by words: [String], in folder: String? = nil, reading input: Data? = nil,
    environment: ProgramEnvironment = .ofThisProcess()
  ) throws -> Data {
    let path = "\(scratch)/printed"
    try print(words, in: folder, reading: input, to: path, environment: environment)
    return try bytes(ofFile: path)
  }

  /// By a git in the repository, where no other folder is given.
  private func print(
    _ words: [String], in folder: String? = nil, reading input: Data? = nil, to path: String,
    environment: ProgramEnvironment = .ofThisProcess()
  ) throws {
    let given = "\(scratch)/input"
    if let input { try input.write(to: URL(fileURLWithPath: given)) }
    try write(
      whatIsPrintedBy: git(words), to: path, in: folder ?? repository, environment: environment,
      reading: input == nil ? "/dev/null" : given)
  }
}
