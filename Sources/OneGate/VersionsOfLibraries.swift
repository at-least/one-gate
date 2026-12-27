import Foundation

/// The folder, under the home folder, of the clones by which OneGate looks for the version of a library that holds a commit: bare, each at
/// one folder for each address (`placeOfALibrary`), with commits and tags alone where the origin can leave the files out.
let librariesFolderInHome = ".cache/one-gate/libraries"

/// How long the look for the versions of all open answers together may take while a list is made, as a session waits for it at
/// its start.
let boundOfALookForVersions: Duration = .seconds(10)

/// How many origins are asked at once.
private let librariesAtOnce = 8

private let fieldOfTheVersion = "version"
/// The version of an answer whose library has none.
private let noVersions = "none"

/// What is known of the version that brings a commit of a library.
private enum VersionOfAMend: Equatable {
  /// The lowest one that holds it, as its tag is written.
  case holds(String)
  case theLibraryHasNone
  case notYet
  case notKnown(why: String)
}

/// The oldest tag of the form 1.2.3 or v1.2.3 among `tags`, by its numbers, nil where none is of that form.
func oldestVersion(among tags: some Sequence<String>) -> String? {
  func numbers(_ tag: String) -> String { tag.hasPrefix("v") ? String(tag.dropFirst()) : tag }
  return tags.filter { $0.wholeMatch(of: /v?[0-9]+\.[0-9]+\.[0-9]+/) != nil }
    .min { numbers($0).compare(numbers($1), options: .numeric) == .orderedAscending }
}

/// The name of the folder that holds the clone of the library at `address`, among the folders of all of them: the
/// library's name, for whoever looks there, and a digest of the whole address, so that no two addresses share a folder
/// or lie one in another.
func placeOfALibrary(at address: String) throws -> String {
  let digest = try inFolder { folder in
    let file = "\(folder)/address"
    try Data(address.utf8).write(to: URL(fileURLWithPath: file))
    return try sha256(of: file)
  }
  return "\(nameOfARepository(at: address) ?? "library")-\(digest)"
}

extension Finding {
  /// The version that holds the commit of an answer, as it was found: nil where it was not yet, and of an answer of no commit.
  var versionOfTheMend: String? {
    asAnAnswer?.commit == nil
      ? nil : self[fieldOfTheVersion].flatMap { $0 == noVersions ? nil : $0 }
  }

  var isOfALibraryWithNoVersions: Bool { self[fieldOfTheVersion] == noVersions }

  /// Whether it tells of a commit of which no version is known yet, so that there is nothing to do of it.
  var waitsForAVersion: Bool { asAnAnswer?.commit != nil && self[fieldOfTheVersion] == nil }

  /// What a project is to do of an answer, in one line, nil of any other finding.
  var saidOfTheAnswer: String? {
    guard let answer = asAnAnswer else { return nil }
    return answer.said(in: versionOfTheMend, theLibraryHasNone: isOfALibraryWithNoVersions)
  }

  /// With what `found` says of its version written into it: nil where that is nothing to write.
  fileprivate func adding(_ found: VersionOfAMend) -> Finding? {
    let version: String
    switch found {
    case .holds(let tag): version = tag
    case .theLibraryHasNone: version = noVersions
    case .notYet, .notKnown: return nil
    }
    let added = adding(["\(fieldOfTheVersion): \(version)"], changing: { $0 })
    guard let said = added.saidOfTheAnswer else { return nil }
    return added.adding([], changing: { "\($0)\n\n## Its version\n\nThe fault is \(said)." })
  }
}

/// What the library at `address` has for each of `commits`, by its origin as it is now, asked until `end`.
private func versions(
  at address: String, for commits: [String], in home: String, until end: ContinuousClock.Instant,
  say: (Line) -> Void
) throws -> [String: VersionOfAMend] {
  // of a clone that holds no files git would else fetch, one by one, what it finds lacking
  let environment = ProgramEnvironment.ofThisProcess(
    adding: askingNobody.merging(["GIT_NO_LAZY_FETCH": "1"]) { $1 })
  func asked(_ words: [String]) throws -> (end: End, output: String, errors: String) {
    let left = end - .now
    guard left > .zero else { throw Refused("the time for all of them was over") }
    return try attempt(words, environment: environment, stoppingAfter: left)
  }
  func answered(_ words: [String]) throws -> [String] {
    let (ended, output, errors) = try asked(words)
    guard ended == .exited(0) else {
      throw Refused("\(named(words)) ended with \(ended.whatHappened): \(why(errors))")
    }
    return output.split(separator: "\n").map(String.init)
  }
  guard !address.isEmpty else {
    throw Refused("the answer names no address of the library's origin")
  }
  let clone = "\(home)/\(librariesFolderInHome)/\(try placeOfALibrary(at: address))"
  try FileManager.default.createDirectory(
    atPath: folderHolding(clone), withIntermediateDirectories: true)
  return try whileHolding(
    "\(clone).lock", what: "OneGate's clone of \(withoutAPassword(address))", until: end, say: say
  ) {
    try versions(inTheCloneAt: clone, of: address, for: commits, asking: asked, answered: answered)
  }
}

/// The same, of the clone of the library at `clone`, which no other process changes meanwhile; `asked` and `answered`
/// ask a git, within the look's time.
private func versions(
  inTheCloneAt clone: String, of address: String, for commits: [String],
  asking asked: ([String]) throws -> (end: End, output: String, errors: String),
  answered: ([String]) throws -> [String]
) throws -> [String: VersionOfAMend] {
  if FileManager.default.fileExists(atPath: clone) {
    let configured = try configuredOrigin(of: clone) ?? "no origin"
    guard configured == address else {
      throw Refused(
        "\(clone) is a clone of \(withoutAPassword(configured)), not of \(withoutAPassword(address)): delete it, and "
          + "one-gate makes it again")
    }
    _ = try answered(
      git([
        "-C", clone, "fetch", "--quiet", "--prune", "origin", "+refs/heads/*:refs/heads/*",
        "+refs/tags/*:refs/tags/*",
      ]))
  } else {
    // beside its place, and moved there whole, so that a killed look leaves no part of a clone in it
    let made = "\(clone).new"
    if FileManager.default.fileExists(atPath: made) {
      try FileManager.default.removeItem(atPath: made)
    }
    _ = try answered(
      gitThatMakesARepository(.cloned, ["--bare", "--filter=tree:0", "--", address, made]))
    try FileManager.default.moveItem(atPath: made, toPath: clone)
  }
  let hasVersions = oldestVersion(among: try answered(git(["-C", clone, "tag", "--list"]))) != nil
  var found: [String: VersionOfAMend] = [:]
  for commit in commits {
    let look = git(["-C", clone, "cat-file", "-e", "\(commit)^{commit}"])
    let (looked, _, errors) = try asked(look)
    guard looked == .exited(0) else {
      guard case .exited = looked else {
        throw Refused("\(named(look)) ended with \(looked.whatHappened): \(why(errors))")
      }
      found[commit] = .notKnown(why: "\(address) has no commit \(commit.prefix(12)) any more")
      continue
    }
    let holding = try answered(git(["-C", clone, "tag", "--contains", commit]))
    found[commit] =
      hasVersions
      ? oldestVersion(among: holding).map { .holds($0) } ?? .notYet : .theLibraryHasNone
  }
  return found
}

/// An answer as it was read, the version that was found for it, and the answer with that written into it.
private typealias VersionWritten = (read: Finding, found: VersionOfAMend, added: Finding)

/// The answers to be handled of those given, each with the version that holds its commit, and what is said of the
/// others, of which there is nothing to do yet.
struct AnswersWithTheirVersions {
  private(set) var toHandle: [Finding]
  private(set) var said: [String] = []

  /// `answers` are a project's, of the findings at `origin`: a closed one among them is given its version here alone. The origin of each library whose commit has no version yet
  /// is asked, and what is found is written into the findings, so that it is looked for once: all of it within `bound`.
  init(
    _ answers: [Finding], at origin: String, home: String, within bound: Duration,
    say: @escaping @Sendable (Line) -> Void
  )
    throws
  {
    let end = ContinuousClock.now + bound
    let waiting = answers.filter(\.waitsForAVersion)
    toHandle = answers.filter { !$0.waitsForAVersion }
    guard !waiting.isEmpty else { return }
    let byAddress = Dictionary(grouping: waiting) { $0.asAnAnswer?.address ?? "" }
    let asked = byAddress.sorted { $0.key < $1.key }.map { address, its in
      (address: address, commits: Set(its.compactMap { $0.asAnAnswer?.commit }).sorted())
    }
    let given = eachOnAThread(asked, atMost: librariesAtOnce) { library in
      Result {
        try versions(at: library.address, for: library.commits, in: home, until: end, say: say)
      }
    }
    try refuseIfInterrupted()
    var written: [VersionWritten] = []
    var notYet = 0
    var unknown: [(count: Int, why: String)] = []
    for (library, given) in zip(asked, given) {
      for answer in byAddress[library.address] ?? [] {
        let found: VersionOfAMend =
          switch given {
          case .success(let its):
            its[answer.asAnAnswer?.commit ?? ""] ?? .notKnown(why: "no commit is named")
          case .failure(let error): .notKnown(why: "\(library.address): \(error)")
          }
        switch found {
        case .notYet: notYet += answer.isOpen ? 1 : 0
        case .notKnown(let why):
          if let same = unknown.firstIndex(where: { $0.why == why }) {
            unknown[same].count += 1
          } else {
            unknown.append((1, why))
          }
        case .holds, .theLibraryHasNone:
          if let added = answer.adding(found) { written.append((answer, found, added)) }
        }
      }
    }
    toHandle += written.map(\.added)
    if notYet > 0 {
      said.append(
        "\(notYet) answer\(notYet == 1 ? " is" : "s are") mended and in no version yet, so there is nothing to do of "
          + "\(notYet == 1 ? "it" : "them") now.")
    }
    if !unknown.isEmpty {
      let count = unknown.reduce(0) { $0 + $1.count }
      let longer =
        bound < networkBound
        ? " (one-gate review findings \(listsRaised) takes up to \(networkBound.components.seconds)s)"
        : ""
      let whys = unknown.map { "\(onOneLineWithoutKeys($0.why)) (\($0.count))" }
      said.append(
        "Of \(count) mended answer\(count == 1 ? "" : "s") it is not known whether a version holds the commit, which was "
          + "looked for within \(bound.components.seconds)s\(longer): \(whys.joined(separator: "; "))"
      )
    }
    do {
      // nothing is written into an answer that is closed
      try keep(
        written.filter(\.read.isOpen), at: origin, home: home, until: end, say: say)
    } catch {
      try refuseIfInterrupted()
      said.append(
        "The versions found are not written into the answers, so the next list looks for them again: "
          + onOneLineWithoutKeys("\(error)"))
    }
  }

  /// Writes what was found into the findings where that is done by `end`: what is begun is stopped then, and refused.
  private func keep(
    _ written: [VersionWritten], at origin: String, home: String,
    until end: ContinuousClock.Instant, say: (Line) -> Void
  ) throws {
    guard !written.isEmpty else { return }
    let left = end - .now
    guard left > .zero else { throw Refused("the look took all the time there is") }
    _ = try changeFindings(
      at: origin, home: home, nothing: "no version written", atMost: left, until: end,
      clock: .endingAt(end), say: say
    ) { standing in
      // one that was closed, answered anew or given its version meanwhile is left as it is now, and the version is added to
      // what stands, not to what was read before
      let still = try written.compactMap { read, found, _ -> Finding? in
        guard let now = try standing.finding(read.id), now.isOpen, now.waitsForAVersion,
          now.asAnAnswer == read.asAnAnswer
        else { return nil }
        return now.adding(found)
      }
      guard !still.isEmpty else { return nil }
      return ChangeOfFindings(
        still,
        message: "versions of \(still.count) mended\n\n\(still.map(\.id).joined(separator: "\n"))")
    }
  }
}
