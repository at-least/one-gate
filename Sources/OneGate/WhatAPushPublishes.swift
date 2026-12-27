import Foundation

/// What one commit publishes, or what is not committed yet, that is a key or a private name.
struct FoundToBePublished {
  /// The commit's id and its short one, nil for what is not committed.
  let commit: (id: String, short: String)?
  /// Each key, by the words of `KindOfKey`.
  fileprivate(set) var keys = PlacesOfFinds()
  fileprivate(set) var names = PlacesOfFinds()
  /// The files that git takes for binary as they are published, whose lines are not read, by their paths.
  fileprivate(set) var binary: Set<String> = []
  /// Whether it has more of them, which stood behind `mostBinaryFilesKept`.
  fileprivate(set) var hasMoreBinary = false

  var holdsNothing: Bool { keys.isEmpty && names.isEmpty }
  /// Each as `<place>: <kind>`, the place with its commit.
  var keysTold: [String] { keys.told(of: commit?.short) }
  /// Each as `<place>: <name>`.
  var namesTold: [String] { names.told(of: commit?.short) }
}

/// How many places are kept of the keys of one commit, or of what is not committed, how many of its names and how many of
/// its files in plaintext. Nothing bounds how many it holds, so what stands behind the first is counted and its place let
/// go: what is told of the commit ends with `<n> places more: <what>` for each kind of key, each name and the files, and
/// it is refused as it is for the first.
let mostPlacesKept = 20

/// How many files that git takes for binary are told apart in one look, a file that several commits change being one: past
/// them it is said that there are at least so many.
let mostBinaryFilesKept = 1000

/// The places of what was found of one kind in a commit, the first `mostPlacesKept` of them and the count of the rest.
struct PlacesOfFinds {
  private(set) var first: [(place: PlaceOfAFind, what: String)] = []
  /// By what stands there, one of the names looked for or of the kinds of key, which are few.
  private var more: [String: Int] = [:]

  var isEmpty: Bool { first.isEmpty }
  /// The rest, as places of their own: none where all are kept.
  var counted: [(place: PlaceOfAFind, what: String)] {
    more.sorted { $0.key < $1.key }.map { (.more($0.value), $0.key) }
  }

  mutating func add(_ place: PlaceOfAFind, _ what: String) {
    if first.count < mostPlacesKept {
      first.append((place, what))
    } else {
      more[what, default: 0] += 1
    }
  }

  /// Each as `<place>: <what>`, the place with its commit, by the short id, or as what is not committed.
  func told(of commit: String?) -> [String] {
    (first + counted).map { "\($0.place.told(of: commit)): \($0.what)" }
  }
}

/// Where in a commit, or in what is not committed, something was found.
enum PlaceOfAFind {
  /// The line is nil where a find is told once for the message.
  case message(line: Int?)
  case path(String)
  case line(file: String, Int)
  /// A file as a whole.
  case file(String)
  /// So many places that were not kept.
  case more(Int)

  /// For a line that names the commit once, before all its places.
  var inItsCommit: String {
    switch self {
    case .message(let line): "its message" + (line.map { ":\($0)" } ?? "")
    case .path(let path): "\(path), its path"
    case .line(let file, let line): "\(file):\(line)"
    case .file(let path): path
    case .more(let count): "\(count) place\(count == 1 ? "" : "s") more"
    }
  }

  func told(of commit: String?) -> String {
    switch (self, commit) {
    case (.message(let line), let commit?):
      "commit \(commit)'s message" + (line.map { ":\($0)" } ?? "")
    case (_, let commit?): "commit \(commit), \(inItsCommit)"
    case (.path(let path), nil): "\(path), not committed, its path"
    case (_, nil): "\(inItsCommit), not committed"
    }
  }
}

/// The look for keys and private names in what a push would publish: of each commit its message, the paths of the files
/// it adds, then the lines it adds, a merge's to every parent, and the same of what is not committed. All of it is read as
/// git prints it and nothing of it is kept but the first places of what is found (`mostPlacesKept`), so that memory
/// follows neither a file's size nor a commit's, nor how much is found in it: held is what may still be of a key (`KeysInAText`) and the word a line stands in (`NamesInALine`), and of
/// each commit its id and its tree's, and of the .gitattributes files of each tree that has others than the one before it
/// the paths and ids. The lines added to one file are looked at for keys as one text, as the body of a private key
/// stands on the line after its first, but where so many lines stand between two hunks that no key goes over them
/// (`mostLinesBeforeABodyInPEM`).
///
/// What a commit adds, and which of its files are text, is the repository's own word alone: each file's bytes, and the
/// .gitattributes that the commit holds. So git prints it in a repository that borrows the objects of this one and has none
/// of its config, its info/attributes and its info/grafts, nor any setting of the user's or the machine's
/// (`withCommittedBytes`), and is told which tree to take the attributes from, as it reads those of the files checked out
/// else, whatever commit it prints.
struct LookAtWhatIsPublished {
  private let repository: String
  private let names: Set<String>
  /// Whether a name in a commit's message is told at each of its lines, and once for the message else.
  private let tellsLinesOfAMessage: Bool
  /// Each commit read, in the order they were given.
  private var commitsRead: [String] = []
  /// Of the commits read, by their id: those in which something was found, or a binary file.
  private var ofCommits: [String: FoundToBePublished] = [:]
  private var notCommitted = FoundToBePublished(commit: nil)
  /// How many binary files are kept, of all commits.
  private var binaryKept = 0

  init(repository: String, names: Set<String>, tellsLinesOfAMessage: Bool) {
    (self.repository, self.names) = (repository, names)
    self.tellsLinesOfAMessage = tellsLinesOfAMessage
  }

  /// Of each commit that has something to tell, in the order they were given, and of what is not committed last.
  var found: [FoundToBePublished] {
    commitsRead.compactMap { ofCommits[$0] } + [notCommitted]
  }

  /// What the commits publish, each given by its whole id and once: by as many programs of git's however many they are, but
  /// for up to three more for each other set of .gitattributes that they hold (`eachSetOfAttributes`, `read(patchesOf:)`).
  mutating func read(commits: [String]) throws {
    if commits.isEmpty { return }
    commitsRead += commits
    try withCommittedBytes(of: repository) { borrowed, environment in
      try inFolder { scratch in
        let (all, some) = ("\(scratch)/commits", "\(scratch)/some")
        func list(_ commits: [String], in file: String) throws {
          try write(eachLineOf: commits, to: file) { $0 }
        }
        func reading(
          _ words: [String], of given: String, _ read: (inout BytesRead) throws -> Void
        ) throws {
          try OneGate.reading(
            whatIsPrintedBy: git(words), in: borrowed,
            environment: .ofThisProcess(adding: environment), reading: given, read)
        }
        try list(commits, in: all)
        var trees: [String] = []
        try reading(eachCommitWords + ["--format=%T %H %h%x00%B%x00"], of: all) {
          trees = try read(messages: &$0, of: commits)
        }
        let ofEach = eachCommitWords + ["--format=\(beginningOfACommit)%H %h"] + patchWords
        let patches = ofEach + mergeWords
        let held = try attributesHeld(by: trees, in: repository)
        try requireEach(of: held)
        try bringWhatAPartialCloneLacks(
          printedBy: ofEach + mergeWordsForEachParent, reading: all)
        // a path never begins with a slash
        let paths = eachCommitWords + ["--format=/%H %h"] + addedPathsWords + mergeWords
        try reading(paths, of: all) { try read(paths: &$0, of: commits) }
        for (attributes, places) in eachSetOfAttributes(of: trees, holding: held) {
          let source = try attributes.source(
            of: trees[places[0]], in: repository, writingInto: "\(borrowed)/.git/objects")
          let these = places.map { commits[$0] }
          try list(these, in: some)
          try read(
            patchesOf: these, printedBy: patches, reading: some, attributes: source, in: borrowed,
            environment: .ofThisProcess(adding: environment))
        }
      }
    }
  }

  /// What is not committed, held against `head`: of the files git tracks and of those it does not track yet. It is read as
  /// a commit of all of it would be, by the tree that this would have (`treeOfWhatIsNotCommitted`), so a file is text or
  /// binary by the .gitattributes that are about to be committed: one that git ignores is none of them.
  mutating func readWhatIsNotCommitted(since head: String) throws {
    try withCommittedBytes(of: repository) { borrowed, environment in
      let objects = "\(borrowed)/.git/objects"
      let before = try answer(git(["rev-parse", "\(head)^{tree}"]), in: repository)
      let now = try treeOfWhatIsNotCommitted(writingInto: objects)
      if now == before { return }
      let environment = ProgramEnvironment.ofThisProcess(adding: environment)
      let held = try attributesHeld(by: [now], in: borrowed)
      let patch = ["diff"] + patchWords + [before, now]
      try requireEach(of: held, knowing: objects)
      try bringWhatAPartialCloneLacks(printedBy: patch, knowing: objects)
      try reading(
        whatIsPrintedBy: git(["diff"] + addedPathsWords + [before, now]), in: borrowed,
        environment: environment
      ) {
        while let path = try $0.part(endedBy: 0) { read(path: path, of: nil) }
      }
      let source = try (held[now] ?? AttributesHeld()).source(
        of: now, in: repository, writingInto: objects)
      try read(
        patchesOf: [], printedBy: patch, attributes: source, in: borrowed, environment: environment)
    }
  }

  /// The patches of `commits`, or that of what is not committed where none is given, as `words` have git print them in the
  /// repository `borrowed` by the attributes of the tree `attributes`; and then, by two programs of git's more, each file
  /// that they tell as binary where it may be that for what it was before (`FilesToReadAsNew`): whole, as a line that was in a
  /// binary file was read in no commit.
  private mutating func read(
    patchesOf commits: [String], printedBy words: [String], reading input: String = "/dev/null",
    attributes: String, in borrowed: String, environment: ProgramEnvironment
  ) throws {
    try inFolder { scratch in
      var asNew = try FilesToReadAsNew(listedIn: scratch)
      try toldOfAnOlderGit {
        try reading(
          whatIsPrintedBy: git([takingAttributes(from: attributes)] + words), in: borrowed,
          environment: environment, reading: input
        ) { try read(patch: &$0, of: commits) { try asNew.add($0, of: $1) } }
      }
      guard let made = try asNew.made(in: borrowed, environment: environment) else { return }
      let format = "--format=" + (commits.isEmpty ? "" : "\(beginningOfACommit)%s")
      let words = [takingAttributes(from: attributes)] + eachCommitWords + [format] + patchWords
      try reading(
        whatIsPrintedBy: git(words), in: borrowed, environment: environment, reading: made
      ) {
        try read(patch: &$0, of: asNew.commits) { file, _ in
          throw notRead("git log told \(file.name) as changed in a commit that has no parent")
        }
      }
    }
  }

  /// The tree that a commit of all that is not committed would have, of the files git tracks and of those it does not track
  /// yet, written into the folder `objects` where the repository does not hold it. The repository's own git makes it, by an
  /// index of its own, with the user's settings and the clone's, as those are what the commit would be made by: a file that
  /// a filter encrypts is held encrypted, and one of another encoding (working-tree-encoding) as git would commit it. An
  /// untracked file is found by its path's bytes, which may be no UTF-8.
  /// A folder git lists with a / at its end is a repository of its own, whose path alone is read, here: git adds none that
  /// has no commit. A file removed between git's listing and its adding (an editor's swap file) ends the check with git's
  /// error naming it, and the check is run again.
  private mutating func treeOfWhatIsNotCommitted(writingInto objects: String) throws -> String {
    try inFolder { scratch in
      let (pathspecs, index) = ("\(scratch)/pathspecs", "\(scratch)/index")
      try copyTheIndex(of: repository, to: index)
      let environment = ProgramEnvironment.ofThisProcess(adding: ["GIT_OBJECT_DIRECTORY": objects])
      func add(_ words: [String]) throws {
        _ = try answer(
          git(
            [
              // they are deleted once they are read, so none is made small
              "-c", "core.looseCompression=0", "-c", "pack.compression=0",
              // a line's end that a checkout would not give back is the commit's to refuse
              "-c", "core.safecrlf=false", "--literal-pathspecs", "add",
              // a file outside a sparse checkout's cone that is on the disk is changed, new or in conflict as any other,
              // and git passes one over that is to be updated without a word, while one that is not there is not deleted
              "--sparse",
            ] + words, index: index), in: repository, environment: environment)
      }
      try add(["--update"])
      try Data().write(to: URL(fileURLWithPath: pathspecs))
      let files = try FileHandle(forWritingTo: URL(fileURLWithPath: pathspecs))
      defer { try? files.close() }
      var areFiles = false
      let listed = git(["ls-files", "-z", "--others", "--exclude-standard"])
      try reading(whatIsPrintedBy: listed, in: repository) { bytes in
        while let path = try bytes.part(endedBy: 0) {
          if path.last == UInt8(ascii: "/") {
            read(path: path, of: nil)
            continue
          }
          try files.write(contentsOf: Data(path + [0]))
          areFiles = true
        }
      }
      // each path is the file's name, never a pattern (*.md, :x)
      if areFiles { try add(["--pathspec-from-file=\(pathspecs)", "--pathspec-file-nul"]) }
      return try answer(
        git(["write-tree"], index: index), in: repository, environment: environment)
    }
  }

  /// Refuses the first of the .gitattributes that the repository's own git does not have, as git takes one that is not
  /// there for none, by which a file of text may be binary. The git of a partial clone asks origin for each here; of one that
  /// it lacks and does not ask for, as of one that a whole clone lost, it says so and ends with 0. `objects` is a folder of
  /// more objects that they are among.
  private func requireEach(
    of attributes: [String: AttributesHeld], knowing objects: String? = nil
  ) throws {
    // in one order in each run, so that of several that are not read the same one is named
    let ids = idsOfAttributes(heldBy: attributes).sorted()
    if ids.isEmpty { return }
    try inFolder { scratch in
      let given = "\(scratch)/ids"
      try write(eachLineOf: ids, to: given) { $0 }
      try sayingWhatMends(repository, whereItIsNotKnown: "which files of a commit are text") {
        try reading(
          whatIsPrintedBy: git(["cat-file", "--batch-check"]), in: repository,
          environment: knowingToo(objects), reading: given
        ) { answers in
          for id in ids {
            let answered = String(
              decoding: try answers.part(endedBy: UInt8(ascii: "\n")) ?? [], as: UTF8.self)
            let words = answered.split(separator: " ")
            if words.count == 3, words[0] == id, words[1] == "blob", Int(words[2]) != nil {
              continue
            }
            throw Refused(
              "which files of a commit are text is not known, as git cannot read the .gitattributes \(id) that it holds: git "
                + "cat-file answered \(answered.isEmpty ? "nothing" : answered)\n\(mendOfWhatNoOriginPromised)"
            )
          }
        }
      }
    }
  }

  /// Has the repository's own git print the patches that `words` ask for, of which nothing is read or kept, where it is a
  /// partial clone: it asks origin for each file that they show and the clone lacks, as no git does in the repository that
  /// borrows its objects. `objects` is a folder of more objects that the patches are of.
  private func bringWhatAPartialCloneLacks(
    printedBy words: [String], reading input: String = "/dev/null", knowing objects: String? = nil
  ) throws {
    guard try isAPartialClone(repository) else { return }
    try sayingWhatMends(repository, whereItIsNotKnown: "what the files of a commit hold") {
      try write(
        whatIsPrintedBy: git(words), to: "/dev/null", in: repository,
        environment: knowingToo(objects), reading: input)
    }
  }

  private func knowingToo(_ objects: String?) -> ProgramEnvironment {
    .ofThisProcess(adding: objects.map { ["GIT_OBJECT_DIRECTORY": $0] } ?? [:])
  }

  // MARK: What each place holds

  /// A commit whose part of what git prints is being read, by its place among those git was given.
  private struct Commit {
    let at: Int
    let id: String
    let short: String
  }

  /// The commit that git names by `<id> <short id>`, which is one of `commits` behind `last`: git prints them in the
  /// order they were given.
  private func commit(
    namedBy bytes: some Collection<UInt8>, among commits: [String], behind last: Commit?,
    mayPassSomeOver: Bool = false
  ) throws -> Commit {
    let words = String(decoding: bytes, as: UTF8.self).split(separator: " ")
    let next = (last?.at ?? -1) + 1
    let left = commits.indices.contains(next) ? commits[next...] : []
    guard words.count == 2,
      let at = mayPassSomeOver
        ? left.firstIndex(where: { $0 == words[0] })
        : left.first.map({ $0 == words[0] }) == true ? next : nil
    else {
      throw notRead(
        "git log named \(String(decoding: bytes.prefix(200), as: UTF8.self)) where "
          + "\(left.first ?? "no commit more") was to come")
    }
    return Commit(at: at, id: String(words[0]), short: String(words[1]))
  }

  /// Refused where git told of fewer commits than it was given, as one that was not read is not one that holds nothing.
  private func requireAll(_ commits: [String], readUpTo last: Commit?) throws {
    if (last?.at ?? -1) + 1 == commits.count { return }
    throw notRead("git log ended before it told of \(commits[(last?.at ?? -1) + 1])")
  }

  private mutating func note(of commit: Commit?, _ change: (inout FoundToBePublished) -> Void) {
    guard let commit else { return change(&notCommitted) }
    change(&ofCommits[commit.id, default: FoundToBePublished(commit: (commit.id, commit.short))])
  }

  /// The tree's id and the commit's two, then the message, each ended by a zero, which no message holds. Answers the trees,
  /// in the order of the commits.
  private mutating func read(messages: inout BytesRead, of commits: [String]) throws -> [String] {
    var trees: [String] = []
    var last: Commit?
    while let named = try messages.part(endedBy: 0) {
      // behind each commit git ends the line
      let named = named.drop { $0 == UInt8(ascii: "\n") }
      if named.isEmpty { break }
      let tree = named.prefix { $0 != UInt8(ascii: " ") }
      let commit = try commit(
        namedBy: named.dropFirst(tree.count + 1), among: commits, behind: last)
      trees.append(String(decoding: tree, as: UTF8.self))
      last = commit
      var message = MessageRead(names: names)
      var told: Set<String> = []
      func noteWhatIsFound() {
        let (keys, all) = message.takeFound()
        let names = all.filter { tellsLinesOfAMessage || told.insert($0.name).inserted }
        if keys.isEmpty, names.isEmpty { return }
        let tellsLines = tellsLinesOfAMessage
        note(of: commit) {
          for key in keys { $0.keys.add(.message(line: key.line), key.kind) }
          for name in names {
            $0.names.add(.message(line: tellsLines ? name.line : nil), name.name)
          }
        }
      }
      while let (bytes, isTheLast) = try messages.piece(endedBy: 0) {
        message.read(bytes)
        noteWhatIsFound()
        if isTheLast { break }
      }
      message.ends()
      noteWhatIsFound()
    }
    try requireAll(commits, readUpTo: last)
    return trees
  }

  /// Each path ended by a zero, behind a slash and its commit, of which git names none that adds no file.
  private mutating func read(paths: inout BytesRead, of commits: [String]) throws {
    var last: Commit?
    var isTheFirst = false
    while let path = try paths.part(endedBy: 0) {
      if path.first == UInt8(ascii: "/") {
        last = try commit(
          namedBy: path.dropFirst(), among: commits, behind: last, mayPassSomeOver: true)
        isTheFirst = true
        continue
      }
      // git ends the commit's line before the first path, and a merge's by a zero
      let itsOwn =
        isTheFirst && path.first == UInt8(ascii: "\n") ? Array(path.dropFirst()) : path
      isTheFirst = false
      if !itsOwn.isEmpty { read(path: itsOwn, of: last) }
    }
  }

  /// The path of a file that is added, by a commit or, where none is given, by what is not committed yet.
  private mutating func read(path bytes: [UInt8], of commit: Commit?) {
    let path = String(decoding: bytes, as: UTF8.self)
    let keys = keysOfServices(in: path.utf8)
    let names = privateNamesIn(path, among: names)
    if keys.isEmpty, names.isEmpty { return }
    note(of: commit) {
      for key in keys { $0.keys.add(.path(path), key.kind) }
      for name in names { $0.names.add(.path(path), name) }
    }
  }

  /// The lines that the patches of `commits` add, or that of what is not committed where none is given, looked at as they
  /// come, each with its file and line. `mayBeText` is given each file told as binary that was there before, with its commit.
  private mutating func read(
    patch: inout BytesRead, of commits: [String],
    mayBeText: (BinaryInAPatch, (id: String, short: String)?) throws -> Void
  ) throws {
    var keysOfTheFile = KeysInAText()
    var line = NamesInALine(among: names)
    var characters = WholeCharacters()
    var file: String?
    var commit: Commit?
    func noteKeys(of file: String) {
      let keys = keysOfTheFile.takeFound()
      if keys.isEmpty { return }
      note(of: commit) {
        for key in keys { $0.keys.add(.line(file: file, key.line), key.kind) }
      }
    }
    func endTheFile() {
      guard let ended = file else { return }
      keysOfTheFile.textEnds()
      noteKeys(of: ended)
      keysOfTheFile = KeysInAText()
      file = nil
    }
    func beginTheCommit(_ named: ArraySlice<UInt8>) throws {
      endTheFile()
      commit = try self.commit(namedBy: named, among: commits, behind: commit)
    }
    func noteBinary(_ file: BinaryInAPatch) throws {
      if !file.isNew { return try mayBeText(file, commit.map { ($0.id, $0.short) }) }
      let isKept = binaryKept < mostBinaryFilesKept
      if isKept { binaryKept += 1 }
      note(of: commit) {
        if isKept { $0.binary.insert(file.name) } else { $0.hasMoreBinary = true }
      }
    }
    try eachPieceAdded(in: &patch, commitBegins: beginTheCommit, isBinary: noteBinary) { piece in
      if file != piece.file { endTheFile() }
      file = piece.file
      if piece.beginsTheLine { keysOfTheFile.lineBegins(piece.line) }
      keysOfTheFile.read(piece.bytes)
      noteKeys(of: piece.file)
      let whole = characters.with(piece.bytes, isTheLast: piece.endsTheLine)
      line.read(String(decoding: whole, as: UTF8.self))
      if piece.endsTheLine {
        keysOfTheFile.read([UInt8(ascii: "\n")])
        let names = line.ends()
        if !names.isEmpty {
          note(of: commit) {
            for name in names { $0.names.add(.line(file: piece.file, piece.line), name) }
          }
        }
      }
    }
    endTheFile()
    try requireAll(commits, readUpTo: commit)
  }
}

private func notRead(_ what: String) -> Refused {
  Refused(
    "the look for keys and private names did not read each commit, as \(what); this is a fault of OneGate's: "
      + "report it to OneGate with this line")
}

/// A commit's message, whose lines are counted as an editor counts them (`privateNamesByLine`), of LF, CRLF and CR.
private struct MessageRead {
  private var found: [(line: Int, name: String)] = []
  private var keysRead = KeysInAText()
  private var names: NamesInALine
  private var characters = WholeCharacters()
  private var line = 1
  /// A CR that a piece ends with, as the LF of its line's end may be the next one's first.
  private var held: [UInt8] = []

  init(names: Set<String>) {
    self.names = NamesInALine(among: names)
    keysRead.lineBegins(line)
  }

  mutating func read(_ bytes: [UInt8]) {
    var come = held + bytes
    held = come.last == UInt8(ascii: "\r") ? [come.removeLast()] : []
    take(String(decoding: characters.with(come), as: UTF8.self))
  }

  /// What was found since it was last taken.
  mutating func takeFound() -> (
    keys: [(line: Int, kind: String)], names: [(line: Int, name: String)]
  ) {
    defer { found = [] }
    return (keysRead.takeFound(), found)
  }

  private mutating func take(_ text: String) {
    var rest = text[...]
    while let end = rest.firstIndex(where: \.isNewline) {
      names.read(rest[..<end])
      keysRead.read(rest[...end].utf8)
      endTheLine()
      rest = rest[rest.index(after: end)...]
    }
    names.read(rest)
    keysRead.read(rest.utf8)
  }

  mutating func ends() {
    take(String(decoding: characters.with(held, isTheLast: true), as: UTF8.self))
    endTheLine()
    keysRead.textEnds()
  }

  private mutating func endTheLine() {
    found += names.ends().map { (line, $0) }
    line += 1
    keysRead.lineBegins(line)
  }
}

/// Each of `names` that a line of any length holds, once, as `privateNamesIn` finds those of one that is held whole.
/// Held of it is a piece, and of the words that stand at its end as many as a name holds, each no longer than tells
/// whether it is one of a name's (`shortened`).
struct NamesInALine {
  private let names: Set<String>
  /// Of any name's, between dots.
  private let mostWords: Int
  private let mostCharacters: Int
  private var held = ""
  private var found: [String] = []
  private let mostHeld: Int

  init(among names: Set<String>, holding mostHeld: Int = bytesReadAtOnce) {
    self.mostHeld = mostHeld
    self.names = names
    mostWords = mostWordsOfAName(among: names)
    mostCharacters = names.map(\.count).max() ?? 0
  }

  mutating func read(_ text: some StringProtocol) {
    // of none, as in a private repository, no text is walked
    if names.isEmpty { return }
    held += text
    if held.utf8.count >= mostHeld { lookAtWhatIsWhole() }
  }

  /// Those of the line, whose end has come, and the next begins.
  mutating func ends() -> [String] {
    look(in: held)
    defer { (held, found) = ("", []) }
    return found
  }

  private mutating func look(in text: String) {
    if text.isEmpty { return }
    for name in privateNamesIn(text, among: names) where !found.contains(name) {
      found.append(name)
    }
  }

  /// Looks at all but the word at the end, which may go on, and keeps that, with what a name may hold before it.
  private mutating func lookAtWhatIsWhole() {
    // the character before the words is kept as it is, as a mark may still join it: it is none of the first word's
    let separator = held.lastIndex { !isOfARunOfWords($0) }
    let start = separator.map { held.index(after: $0) } ?? held.startIndex
    let run = held[start...]
    look(in: String(held[..<(run.lastIndex(of: ".") ?? start)]))
    let words = run.split(separator: ".", omittingEmptySubsequences: false)
    held =
      (separator.map { String(held[$0]) } ?? "")
      + words.suffix(mostWords).map(shortened).joined(separator: ".")
  }

  /// A word at whose end more may come, as one that holds a name where the word does: hyphens at its ends are none of
  /// it, and one longer than each name is none, whatever comes. A hyphen at its end stays one, as a mark that joins it
  /// ends the word there.
  private func shortened(_ word: Substring) -> String {
    let begun = word.drop { $0 == "-" }
    if begun.isEmpty { return String(word.prefix(1)) }
    let itsOwn = withoutHyphensAtItsEnds(begun)
    let hyphens = min(begun.count - itsOwn.count, mostCharacters + 1)
    return
      (itsOwn.count > mostCharacters
      ? String(repeating: "x", count: mostCharacters + 1) : String(itsOwn))
      + String(repeating: "-", count: hyphens)
  }
}

/// The places among `trees`, in their order, of those that hold the same .gitattributes, as `held` tells them, each set of
/// them once: git takes the attributes of one tree for all that one program of it prints, and nearly all commits of a push
/// hold the same.
private func eachSetOfAttributes(
  of trees: [String], holding held: [String: AttributesHeld]
) -> [(attributes: AttributesHeld, places: [Int])] {
  Dictionary(grouping: trees.indices) { held[trees[$0]] ?? AttributesHeld() }
    .sorted { $0.value[0] < $1.value[0] }.map { ($0.key, $0.value) }
}

/// The word by which git takes the attributes of `tree` for those of the files, before the command.
func takingAttributes(from tree: String) -> String { "--attr-source=\(tree)" }

/// `work`, whose git is told by `takingAttributes(from:)` where the attributes are: an older one ends as for any wrong word.
func toldOfAnOlderGit<Made>(_ work: () throws -> Made) throws -> Made {
  do { return try work() } catch let refused as Refused where refused.end == .exited(129) {
    throw Refused(
      "which files of a commit are text is not known, as git --attr-source is of git 2.41 or later, and "
        + "\(try answer(git(["--version"]))) answered: install git 2.41 or later here",
      end: refused.end)
  }
}

/// Each commit that git reads the id of on its standard input, in that order and with none of its parents, whatever the
/// user's settings: a first commit as all it holds (`log.showRoot`), and no line of a signature (`log.showSignature`).
private let eachCommitWords = [
  "log", "--stdin", "--no-walk=unsorted", "--root", "--no-show-signature",
]

/// What the line begins with that names a commit before its patch, as no line of a patch does.
private let beginningOfACommit = "\u{1}"

/// A patch as git prints it whatever the user's settings: a renamed file's lines as added, each path after a/ and b/,
/// a file's lines as git commits them, and none of a binary file's, by `gitJudgesWhatIsText`; and each file's id whole, by
/// which `FilesToReadAsNew` names it.
private let patchWords =
  [
    "--no-color", "--no-ext-diff", "--no-renames", "--src-prefix=a/", "--dst-prefix=b/",
    "--unified=0", "--full-index",
  ] + gitJudgesWhatIsText

/// gitJudgesWhatIsText: a file is text or binary as git diff judges it, in each state alike (committed, staged,
/// untracked): binary where the commit's own `.gitattributes` says so (`binary`, `-diff`), or that which is about to be
/// committed, or, with no attribute, where its first 8000 bytes hold a zero or it is of 512 MB or more; text where they
/// hold none or `.gitattributes` says `diff`. A text file's added lines are read; a binary file's are not, as a chance word
/// in compressed bytes would be refused with no fix to give, but its path is read all the same. A file is judged by git
/// itself, in its patch ("Binary files … differ" and no line), of which no setting and no attribute that the repository
/// does not hold has a say (`LookAtWhatIsPublished`), and by what is published alone, not by what the file was before or is
/// with a parent (`FilesToReadAsNew`). The words keep a textconv driver from showing a binary file as text
/// where the repository's own git prints the patch, for a partial clone; and no `--text` is ever given.
///
/// The words that origin's tree holds are read of the files that are text by the same rule, with that tree's own
/// .gitattributes (`wordsStanding` in PrivateNames.swift). So where the two sides do not read alike, a name is refused
/// that might have passed, and none passes that is not read: of a file that is binary there and text in what is
/// published, or that is a link, whose target's path git searches in no tree, no word of origin's is known.
private let gitJudgesWhatIsText = ["--no-textconv"]

/// The paths of the files a commit or a diff adds, each ended by a zero and never quoted: a renamed file as one added,
/// and a file of no line (empty, or not text), which a patch gives no `+++` header, as any other.
private let addedPathsWords = ["--no-renames", "--diff-filter=A", "--name-only", "-z"]

/// A commit shown as what it adds to every parent, whatever the user's `log.diffMerges`: a merge as git's combined
/// diff, which gives a file only where it is new to every parent and a line with a column a parent, so a line or a file
/// of one parent's is read in that parent's own commit, or not at all where origin holds it. Never given to `git diff`,
/// where it turns a path a merge left in conflict into a combined diff of its stages.
private let mergeWords = ["--diff-merges=dense-combined"]

/// A merge as a patch for each parent, by which a partial clone's git asks origin for each file that git reads for
/// `mergeWords`: for a combined diff it asks for none of a file's that the attributes it goes by call binary, and those are
/// the clone's own there.
private let mergeWordsForEachParent = ["--diff-merges=separate"]

/// A piece of a line that a patch adds, with its file and the line's number there, or all of it.
struct PieceAdded {
  let bytes: [UInt8]
  let file: String
  let line: Int
  let beginsTheLine: Bool
  let endsTheLine: Bool
}

/// Gives `take` the lines a patch adds, in pieces of `bytesReadAtOnce` at the most, as one line may hold a whole file;
/// `commitBegins` what names the commit behind `beginningOfACommit`, where the patches of several stand one behind the
/// other; and `isBinary` each file git takes for binary, but one that is deleted, which publishes nothing. The patch is read as bytes, split at each LF: a line of a CRLF file keeps its CR, which is
/// of no word, and one that begins with a mark that joins the character before it still begins with `+`. A file's
/// header (`--- a/…`, `+++ b/…`) comes only between its `diff` line and its first `@@` line, so an added line that
/// begins with `++` (`+++…`) is read as a line. A path git quotes (a letter outside ASCII, a quote, a tab) is read back
/// as git has it. A binary file gives no line (`gitJudgesWhatIsText`) and is named by itself.
///
/// A merge's combined diff marks each line with a column a parent, after a hunk header of one `@` more than the
/// parents (`@@@ -<old>,<count> -<old>,<count> +<new>,<count> @@@`): a line is added where every column is `+`, and is
/// the result's (counted for the next line's number) where no column is `-`; a line with `+` in some columns alone is
/// one of a parent's, read in that parent's own commit. A plain patch is the same with one column.
func eachPieceAdded(
  in patch: inout BytesRead, commitBegins: (ArraySlice<UInt8>) throws -> Void = { _ in },
  isBinary: (BinaryInAPatch) throws -> Void = { _ in }, _ take: (PieceAdded) throws -> Void
) throws {
  let (plus, space) = (UInt8(ascii: "+"), UInt8(ascii: " "))
  let lineFeed = UInt8(ascii: "\n")
  var file = ""
  var inHunk = false
  // one a parent: a combined diff's hunk header has one @ more than its parents
  var columns = 1
  var line = 0
  var head = HeadOfAPart()
  while let (bytes, isWhole) = try patch.piece(endedBy: lineFeed) {
    var isRead = isWhole
    /// Takes the rest of a line, of which `take` is given each piece.
    func readTheRest(_ take: ([UInt8], _ isTheLast: Bool) throws -> Void) throws {
      while !isRead, let (more, isTheLast) = try patch.piece(endedBy: lineFeed) {
        try take(more, isTheLast)
        isRead = isTheLast
      }
    }
    if bytes.starts(with: beginningOfACommit.utf8) {
      (file, inHunk) = ("", false)
      try commitBegins(bytes.dropFirst(beginningOfACommit.utf8.count))
    } else if bytes.starts(with: "diff ".utf8) {
      (file, inHunk) = ("", false)
      head = HeadOfAPart(bytes, isWhole: isWhole)
    } else if !inHunk, bytes.starts(with: "Binary files ".utf8) {
      // "Binary files a/x and b/x differ", and of a merge "Binary files differ"
      if !head.isDeleted { try isBinary(head.binary) }
    } else if !inHunk, bytes.starts(with: "+++ ".utf8) {
      guard isWhole else {
        throw Refused(
          "the look for keys and private names met a file whose path is longer than \(bytesReadAtOnce) bytes as git "
            + "writes it, which it does not read: give the file a shorter path")
      }
      // git ends the line with a tab when the path holds a space
      var path = String(decoding: bytes.dropFirst("+++ ".utf8.count), as: UTF8.self)
      if path.hasSuffix("\t") { path.removeLast() }
      path = unquoted(path)
      file = path.hasPrefix("b/") ? String(path.dropFirst(2)) : ""
    } else if bytes.starts(with: "@@".utf8),
      let ats = bytes.firstIndex(where: { $0 != UInt8(ascii: "@") }), bytes[ats] == space
    {
      // @@ -<old>,<count> +<new>,<count> @@, with a -<old>,<count> a parent
      let header = String(decoding: bytes, as: UTF8.self)
      guard
        let start = header.split(separator: " ").dropFirst().first(where: { $0.hasPrefix("+") })?
          .dropFirst().split(separator: ",").first.flatMap({ Int($0) })
      else {
        // what git writes after the header's own end is a line of the file, cut, which may be a part of a key
        let words = header.split(separator: " ", omittingEmptySubsequences: false)
        let end = words.dropFirst().firstIndex { $0.hasPrefix("@@") } ?? 0
        throw Refused(
          "the look for keys and private names read a hunk header with no +<line>,<count> it could read in \(file): "
            + "\(words[...end].joined(separator: " ")); this is a fault of OneGate's, as git writes one in each "
            + "header: report it to OneGate with this line")
      }
      (inHunk, columns, line) = (true, ats - 1, start)
    } else if inHunk {
      let marks = bytes.prefix(columns)
      // a line of a parent's that the result lacks (a - in a column), or git's "\ No newline at end of file"
      if marks.count == columns, marks.allSatisfy({ $0 == plus || $0 == space }) {
        if marks.allSatisfy({ $0 == plus }) {
          func piece(_ bytes: [UInt8], begins: Bool, ends: Bool) -> PieceAdded {
            PieceAdded(
              bytes: bytes, file: file, line: line, beginsTheLine: begins, endsTheLine: ends)
          }
          try take(piece(Array(bytes.dropFirst(columns)), begins: true, ends: isWhole))
          try readTheRest { try take(piece($0, begins: false, ends: $1)) }
        }
        line += 1
      }
    } else {
      head.read(bytes)
    }
    try readTheRest { _, _ in }
  }
}

/// A path as git quotes it, in C's way with each byte outside ASCII as three octal digits, read back to its text.
func unquoted(_ path: String) -> String {
  guard path.count >= 2, path.hasPrefix("\""), path.hasSuffix("\"") else { return path }
  var bytes: [UInt8] = []
  var rest = Substring(path.dropFirst().dropLast()).utf8[...]
  let escapes: [UInt8: UInt8] = [
    UInt8(ascii: "n"): 10, UInt8(ascii: "t"): 9, UInt8(ascii: "\""): 34, UInt8(ascii: "\\"): 92,
    UInt8(ascii: "a"): 7, UInt8(ascii: "b"): 8, UInt8(ascii: "f"): 12, UInt8(ascii: "r"): 13,
    UInt8(ascii: "v"): 11,
  ]
  while let byte = rest.popFirst() {
    guard byte == UInt8(ascii: "\\"), let next = rest.first else {
      bytes.append(byte)
      continue
    }
    let octal = rest.prefix(3)
    if octal.count == 3, octal.allSatisfy({ (48...55).contains($0) }) {
      bytes.append(octal.reduce(0) { $0 * 8 + ($1 - 48) })
      rest = rest.dropFirst(3)
    } else {
      bytes.append(escapes[next] ?? next)
      rest = rest.dropFirst()
    }
  }
  return String(decoding: bytes, as: UTF8.self)
}
