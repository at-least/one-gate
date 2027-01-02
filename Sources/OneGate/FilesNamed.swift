import Foundation

/// The files of a tree, by which the paths that a finding's words name are found.
struct FilesOfATree {
  private let files: Set<String>
  private let folders: Set<String>
  /// The files by their last name, as a point may name one by the end of its path alone.
  private let named: [Substring: [String]]
  /// Those whose path holds what ends a word in `words(of:)`, a blank say.
  private let notOneWord: [String]

  init(_ files: [String]) {
    self.files = Set(files)
    named = Dictionary(grouping: files) { $0[Self.lastName(of: $0)...] }
    folders = Set(
      files.flatMap { file in
        file.indices.filter { file[$0] == "/" }.map { String(file[..<$0]) }
      })
    notOneWord = files.filter { $0.contains(where: Self.endsAWord) }
  }

  init(of commit: String, in clone: String) throws {
    self.init(
      try answer(git(["ls-tree", "-r", "-z", "--name-only", commit]), in: clone)
        .split(separator: "\0").map(String.init))
  }

  /// What a point says is wrong, and where.
  struct Named: Equatable {
    /// The files of the tree it names; where the end of a path is all it gives, each that ends so.
    var files: Set<String> = []
    /// What else it names, or may: the folders of the tree, each with a / behind it, the paths with a file's ending that are
    /// not in the tree, and the files at its root whose name has no dot, as Makefile, which may be a word of a sentence.
    var others: Set<String> = []

    /// Whether it names a file that is there, and nothing outside `entries`. A finding of which that does not hold stays
    /// in the list, as hiding one that is somebody's costs more than showing one too many.
    func isAllIn(_ entries: [PathNotReviewed]) -> Bool {
      !files.isEmpty
        && files.union(others).allSatisfy { path in entries.contains { $0.holds(path) } }
    }
  }

  /// What `finding` names, by the words of its title and of the point itself: what OneGate writes around that names the
  /// range's commits, the answer's file and the proofs.
  func named(by finding: Finding) -> Named {
    var point = finding.text[...]
    if let begins = point.range(of: "\n## The point\n") { point = point[begins.upperBound...] }
    if let ends = point.range(of: "\n## Its proof\n", options: .backwards) {
      point = point[..<ends.lowerBound]
    }
    var text = "\(finding.title)\n\(point)"
    var made = Named()
    // the longest first, and each taken out of the text, as the words it is made of name nothing
    for file in notOneWord.sorted(by: { $0.utf8.count > $1.utf8.count }) where text.contains(file) {
      made.files.insert(file)
      text = text.replacing(file, with: "\n")
    }
    var ends: [Substring] = []
    for word in words(of: text, by: finding) {
      let folder = word.last == "/" ? word.dropLast() : word
      if files.contains(String(word)) {
        made.files.insert(String(word))
      } else if folders.contains(String(folder)), word.contains("/") {
        made.others.insert("\(folder)/")
      } else {
        ends.append(folder)
      }
    }
    // not taken for a file it names, as the word may mean no file: it can keep the finding in the list alone
    made.others.formUnion(
      text.split(whereSeparator: Self.endsAWord).map(String.init).filter(files.contains))
    // after the whole paths, as one of those is what a later word means by its end
    for word in ends {
      // a diff's a/ and b/
      let inADiff = word.hasPrefix("a/") || word.hasPrefix("b/") ? String(word.dropFirst(2)) : ""
      if files.contains(inADiff) {
        made.files.insert(inADiff)
        continue
      }
      let ending = (named[word[Self.lastName(of: word)...]] ?? []).filter {
        $0.hasSuffix("/\(word)") || $0 == word
      }
      if ending.isEmpty, word.contains("/"),
        word.wholeMatch(of: /.*[^\/.][^\/]*\.[A-Za-z][A-Za-z0-9]{0,9}/) != nil
      {
        made.others.insert(String(word))
      }
      if made.files.isDisjoint(with: ending) { made.files.formUnion(ending) }
    }
    return made
  }

  /// The words of a text that may be paths of the repository. One with neither a / nor a . is taken only where it stands
  /// alone between backticks, as a file's name may be a word of any sentence.
  private func words(of text: String, by finding: Finding) -> [Substring] {
    let repository = finding.id.prefix { $0 != "/" }
    let quoted = text.matches(of: /`([^`\s]+)`/).map(\.output.1)
    let plain = text.split(whereSeparator: Self.endsAWord).filter {
      $0.contains("/") || $0.contains(".")
    }
    return (quoted + plain).compactMap { word -> Substring? in
      // of either system, as a finding is read on any machine
      var word = withoutSandboxRepositoryPrefix(word, repository: repository)
      while word.hasPrefix("./") || word.hasPrefix("../") {
        word = word.dropFirst(word.hasPrefix("./") ? 2 : 3)
      }
      while let last = word.last, ".!?".contains(last) { word = word.dropLast() }
      // a proof, and a path of the machine
      if ["/", "~", "found/", "\(finding.id)/"].contains(where: word.hasPrefix) { return nil }
      return word.isEmpty ? nil : word
    }
  }

  private static func endsAWord(_ character: Character) -> Bool {
    character.isWhitespace || "`'\"()[]{}<>,;:|=*#".contains(character)
      // the quotes and dashes of a text, as ’ and —
      || !character.isASCII && (character.isPunctuation || character.isSymbol)
  }

  private static func lastName(of path: some StringProtocol) -> String.Index {
    path.lastIndex(of: "/").map(path.index(after:)) ?? path.startIndex
  }
}
