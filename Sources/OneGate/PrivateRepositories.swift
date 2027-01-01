import Foundation

/// A private repository as GitHub lists it, by which a gate knows whether its own repository is private, as its workflow goes
/// by that (Workflow.swift).
package struct PrivateRepository: Sendable {
  /// `owner/name`
  let name: String
  /// Which its readers alone see on GitHub, so it may say the names the repository had (`formerNames`).
  let description: String

  package init(_ name: String, description: String = "") {
    self.name = name
    self.description = description
  }

  /// The names it had before it was renamed, with no owner, as its description ends with them: `(formerly <name>)`, or
  /// `(formerly <name>, <name>)`. `(formerly`, in any case and with any space after the parenthesis, stands in a
  /// description in that form alone, at its very end: anywhere else, or written otherwise, it is refused, as a name that
  /// was meant would be read by nobody, and a clone with its address be taken for a public repository's.
  func formerNames() throws(Refused) -> [String] {
    guard let first = description.firstRange(of: /(?i)\(\s*formerly/) else { return [] }
    if let exact = description[first.lowerBound...].wholeMatch(of: /\(formerly ([^()]*)\)/) {
      let names = exact.output.1.components(separatedBy: ", ")
      if names.allSatisfy(isARepositorysName) { return names }
    }
    let mend =
      if let (names, others) = formerNamesMeant() {
        "where the names are \(names.joined(separator: " and ")), run "
          + editing(others + ["(formerly \(names.joined(separator: ", ")))"])
      } else {
        "which names are meant cannot be read there: run "
          + editing(["<what it is>", "(formerly <name>)"])
          + " with what the repository is and the name it had in their places"
      }
    throw Refused(
      "the description of the private repository \(name) on GitHub is \"\(description)\", where (formerly may stand in one "
        + "form alone, at the very end, for the names the repository had: (formerly <name>) or (formerly <name>, "
        + "<name>), each of letters, digits, ., _ and -, with a letter or a digit among them and neither . nor .git at its "
        + "end, so that a clone with an old address is known for the private repository's: \(mend); where no former name is "
        + "meant, say it in other words than (formerly")
  }

  /// The names that a description with `(formerly` in another form or place says, and its other words, none where there
  /// are none; nil where what is a name, or what the other words are, cannot be told.
  private func formerNamesMeant() -> (names: [String], others: [String])? {
    // each with the space before it, and with the punctuation after it where the description ends there: one that is
    // joined to a word, or to a name by formerly itself, is not read
    let said = /(?i)\s*\(\s*formerly(?![a-z0-9._-])([^()]*)(?:\)+(?:[\s.,;:]*$|(?=\s))|$)/
    let owner = "\(name.prefix { $0 != "/" })/".lowercased()
    let aroundAName = /(?i)^[\s:]+|(?:\.git|[\s.])+$/
    let names = description.matches(of: said).flatMap { $0.output.1.split { ",;".contains($0) } }
      .map { String($0).replacing(aroundAName, with: "") }.filter { !$0.isEmpty }
      .map { $0.lowercased().hasPrefix(owner) ? String($0.dropFirst(owner.count)) : $0 }
    let others = description.replacing(said, with: "").replacing(/^\s+/, with: "")
    guard !names.isEmpty, names.allSatisfy(isARepositorysName),
      others.firstRange(of: /(?i)\(\s*formerly/) == nil,
      // a parenthesis around one leaves its other half
      others.count(where: { $0 == "(" }) == others.count(where: { $0 == ")" })
    else { return nil }
    return (names, others.isEmpty ? [] : [others])
  }

  private func editing(_ parts: [String]) -> String {
    typedInAShell(["gh", "repo", "edit", name, "--description", parts.joined(separator: " ")])
  }
}

/// One of a dot, `_` or `-` alone is none, and one that ends with a dot is a sentence's end. Nor is `kite.git` one: GitHub
/// gives no repository a name that ends so, in any case. One may begin with a dot, as `.github`.
private func isARepositorysName(_ word: some StringProtocol) -> Bool {
  let word = String(word)
  return word.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil && word.contains(/[A-Za-z0-9]/)
    && !word.hasSuffix(".") && !word.lowercased().hasSuffix(".git")
}

/// The private repository that `name`, the `owner/name` of an origin, is of: by its name now, or by one it had, whose
/// address a clone made before the rename still has. Throws where a description has `(formerly` otherwise than as
/// `formerNames` reads it, which is asked only where no name is `name`.
func privateRepository(named name: String, among repositories: [PrivateRepository]) throws(Refused)
  -> PrivateRepository?
{
  let name = name.lowercased()
  if let now = repositories.first(where: { $0.name.lowercased() == name }) { return now }
  for repository in repositories {
    let owner = repository.name.prefix { $0 != "/" }
    for former in try repository.formerNames() where "\(owner)/\(former)".lowercased() == name {
      return repository
    }
  }
  return nil
}

extension PrivateRepository {
  /// What `name`, by which `privateRepository(named:among:)` found it, is of this repository where it is not its name now.
  func saidOfAFormerName(_ name: String) -> String? {
    self.name.lowercased() == name.lowercased()
      ? nil : "the former name of \(self.name) by that one's description on GitHub"
  }

  /// Says that `name`, by which `privateRepository(named:among:)` found it, is private.
  func said(of name: String) -> String {
    "\(name) is private itself" + (saidOfAFormerName(name).map { ", as \($0)" } ?? "")
  }
}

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
        ".[] | [.full_name, .description] | @tsv",
      ],
      stoppingAfter: .seconds(30))
  } catch let refused as Refused where refused.end == ghIsNotSignedIn {
    throw Refused("gh is not signed in here (gh auth status tells of it)", end: refused.end)
  }
  return listed.split(separator: "\n").map { privateRepository(listedAs: $0) }
}

/// A line of jq's `@tsv`: the name, then the description, empty where it is null.
func privateRepository(listedAs line: Substring) -> PrivateRepository {
  let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
  // @tsv writes these four as a backslash and a letter
  let written: [Character: String] = ["t": "\t", "n": "\n", "r": "\r", "\\": "\\"]
  let description = (fields.dropFirst().first ?? "").replacing(/\\([tnr\\])/) {
    written[$0.output.1.first ?? "\\"] ?? ""
  }
  return PrivateRepository(fields[0], description: description)
}
