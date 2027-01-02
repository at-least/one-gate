import Foundation

extension GateSystem {
  /// How the lines of a review's note, the words of `one-gate review` and a finding name it.
  var reviewName: String { rawValue.lowercased() }

  /// The one that `reviewName` names so, and none by any other spelling.
  init?(reviewName: String) {
    guard let named = Self.allCases.first(where: { $0.reviewName == reviewName }) else {
      return nil
    }
    self = named
  }

  var other: GateSystem { self == .linux ? .macOS : .linux }
}

/// The systems that the gate of a repository runs on as of one commit, each of which has its own review of a range that ends
/// there.
struct SystemsToReview: Equatable {
  /// Linux before macOS.
  let systems: [GateSystem]
  /// Why its `one-gate.json` does not say, where there is one that does not read.
  let whyNotDivided: String?

  /// `RangeDivision.notedSystem`, which needs no look at the files.
  func notedSystem(for system: GateSystem) -> GateSystem? {
    systems == [.linux] && system == .linux ? nil : system
  }

  /// `RangeDivision.ownsNotReviewedLines`.
  func ownsNotReviewedLines(for system: GateSystem) -> Bool { systems.first == system }
}

/// How the files that a range changes are shared out among the systems that its repository's gate runs on.
enum RangeDivision: Equatable {
  /// Every file is that system's. `whyNotDivided` says why the `one-gate.json` of the range's last commit could not tell,
  /// where there is one that does not read: Linux then has files that are perhaps macOS's, which it can read and not build.
  case singleSystem(GateSystem, whyNotDivided: String?)
  /// The files of each, sorted, none of them in both.
  case dualSystem(linux: [String], macOS: [String])

  /// The system that the line of a review on `system` names: nil where the line is one for both, as of a repository that
  /// Linux alone reviews. A range that ends before its repository had a second system has nothing for that one, which its
  /// line then says of itself alone.
  func notedSystem(for system: GateSystem) -> GateSystem? { systems.notedSystem(for: system) }

  /// Whether a reviewer on `system` has anything of the range to judge.
  func hasFiles(for system: GateSystem) -> Bool {
    switch self {
    case .singleSystem(let only, _): only == system
    case .dualSystem: !files(of: system).isEmpty
    }
  }

  /// What `files-to-review.txt` names for `system`: nil where the whole range is one system's, which then needs no list.
  func filesToReview(for system: GateSystem) -> [String]? {
    guard case .dualSystem(let linux, let macOS) = self, !linux.isEmpty, !macOS.isEmpty else {
      return nil
    }
    return files(of: system)
  }

  /// What the log of a review on `system` says of it: nothing where the repository has one system and says so.
  func said(for system: GateSystem) -> [String] {
    switch self {
    case .singleSystem(_, let why): why.map { [saidOfARangeNotDivided(why: $0)] } ?? []
    case .dualSystem(let linux, let macOS):
      [
        "the files that the range changes are \(linux.count) of Linux's and \(macOS.count) of macOS's, and this review judges "
          + "\(system.rawValue)'s"
      ]
    }
  }

  var whyNotDivided: String? {
    guard case .singleSystem(_, let why) = self else { return nil }
    return why
  }

  /// Whether the review on `system` is the one that notes what was passed over by `"not-reviewed"`: one of them does, as the
  /// lines name no system.
  func ownsNotReviewedLines(for system: GateSystem) -> Bool {
    systems.ownsNotReviewedLines(for: system)
  }

  private var systems: SystemsToReview {
    switch self {
    case .singleSystem(let only, let why): SystemsToReview(systems: [only], whyNotDivided: why)
    case .dualSystem: SystemsToReview(systems: [.linux, .macOS], whyNotDivided: nil)
    }
  }

  private func files(of system: GateSystem) -> [String] {
    guard case .dualSystem(let linux, let macOS) = self else { return [] }
    return system == .macOS ? macOS : linux
  }
}

/// The system whose reviewer judges the file at `path` of a repository whose gate runs on both, as `description` has them:
/// macOS's where a step that runs on macOS alone reads it and no other step does, as no gate on Linux would notice a fault
/// in it. What no step reads is Linux's. Checks read nearly everything and build nothing, so none of them tells.
func system(ofFile path: String, in description: Description) -> GateSystem {
  // what decides for both systems is read once
  if path == descriptionFile { return .linux }
  var isReadOnMacOSAlone = false
  for part in description.parts {
    for step in part.steps where step.placesRead.contains(where: { isInside(path, folder: $0) }) {
      guard (step.onlyOn ?? part.onlyOn) == .macOS else { return .linux }
      isReadOnMacOSAlone = true
    }
  }
  return isReadOnMacOSAlone ? .macOS : .linux
}

extension DescribedEntry {
  /// The files and folders that it reads, none of one that always runs. Which folders the targets of its package have, SwiftPM
  /// alone says, by running the manifest: a commit's is not run here, so the whole of the package stands for them.
  fileprivate var placesRead: [String] {
    guard readsItsSources, case .swiftTest(let tests) = kind else { return reads ?? [] }
    let sources = tests.package == "." ? ["Package.swift", "Sources", "Tests"] : [tests.package]
    return (reads ?? []) + sources
  }
}

/// The `one-gate.json` of a commit, by git's objects alone: no tree is checked out and no program of the repository runs.
private enum DescriptionOfACommit {
  case none
  /// What it says, and every file of the commit.
  case read(Description, files: Set<String>)
  case unreadable(String)

  init(at commit: String, in clone: String) throws {
    // it fails where the clone lacks the tree, of which a git rev-parse says as of a file that is not there
    let listed = try answer(
      git(["ls-tree", "--format=%(objecttype)", commit, "--", descriptionFile]), in: clone)
    guard !listed.isEmpty else {
      self = .none
      return
    }
    let place = "\(descriptionFile) of \(commit.prefix(12))"
    guard listed == "blob" else {
      self = .unreadable("\(place) is a \(listed) and no file")
      return
    }
    let files = try answer(git(["ls-tree", "-r", "-z", "--name-only", commit]), in: clone)
      .split(separator: "\0").map(String.init)
    let text: String
    do {
      text = try answer(git(["cat-file", "blob", "\(commit):\(descriptionFile)"]), in: clone)
    } catch {
      try refuseIfInterrupted()
      // a clone that lacks it has the range fail for the system that this gives, as whoever reviews it reads the file too
      self = .unreadable("\(place) cannot be read: \(onOneLineWithoutKeys("\(error)"))")
      return
    }
    do throws(Refused) {
      let read = try description(reading: Data(text.utf8), files: files)
      self = .read(read, files: Set(files))
    } catch {
      self = .unreadable("\(place) does not read: \(onOneLineWithoutKeys("\(error)"))")
    }
  }

  /// The systems whose reviewers the repository has as of this commit.
  var systems: SystemsToReview {
    switch self {
    case .none: SystemsToReview(systems: [.linux], whyNotDivided: nil)
    case .unreadable(let why): SystemsToReview(systems: [.linux], whyNotDivided: why)
    case .read(let description, _):
      SystemsToReview(
        systems: GateSystem.allCases.filter(description.systems.contains), whyNotDivided: nil)
    }
  }
}

/// The systems that the gate of the repository runs on as of `commit`, Linux before macOS, each of which has its own review
/// of a range: Linux alone where there is no `one-gate.json`, and where there is one that does not read, which
/// `whyNotDivided` then says.
func systemsToReview(at commit: String, in clone: String) throws -> SystemsToReview {
  try DescriptionOfACommit(at: commit, in: clone).systems
}

/// How the files of `range` are shared out, those that `notReviewed` holds left out of it. They are the ones that a commit
/// of it changes and those in which its end differs from a commit it begins after, as a merge may take back what one of its
/// sides had changed.
func rangeDivision(_ range: ReviewRange, notReviewed: [PathNotReviewed], in clone: String) throws
  -> RangeDivision
{
  let atTheTip = try DescriptionOfACommit(at: range.tip, in: clone)
  let (systems, why) = (atTheTip.systems.systems, atTheTip.systems.whyNotDivided)
  guard systems.count > 1, case .read(let tip, let filesOfTheTip) = atTheTip else {
    return .singleSystem(systems.first ?? .linux, whyNotDivided: why)
  }
  var changed = Set(try filesOfEachCommit(of: range, in: clone).joined())
  for begun in range.excluded {
    changed.formUnion(try filesThatDiffer(begun, range.tip, in: clone))
  }
  changed = changed.filter { file in !notReviewed.contains { $0.holds(file) } }

  // a step that only read what is deleted goes with it, so the range's beginning is asked whose a deleted file was
  var start: (description: Description, files: Set<String>)?
  if let only = range.excluded.first, range.excluded.count == 1,
    !changed.isSubset(of: filesOfTheTip),
    case .read(let description, let files) = try DescriptionOfACommit(at: only, in: clone)
  {
    start = (description, files)
  }
  func owner(of file: String) -> GateSystem {
    guard file != descriptionFile, !filesOfTheTip.contains(file), let start,
      start.files.contains(file)
    else { return system(ofFile: file, in: tip) }
    return start.description.systems == [.macOS]
      ? .macOS : system(ofFile: file, in: start.description)
  }
  let owned = Dictionary(grouping: changed.sorted(), by: owner)
  return .dualSystem(linux: owned[.linux] ?? [], macOS: owned[.macOS] ?? [])
}

extension GateSystem {
  /// What a line has after the name of a repository, which is of its reviews on Linux where it says no more.
  var saidBesideLinux: String { self == .linux ? "" : " on \(rawValue)" }
}

extension SystemsToReview {
  /// The system whose reviewer reads the parts of the repository's paths, each once: Linux's but where the gate runs on
  /// macOS alone.
  var ofTheParts: GateSystem { systems.contains(.linux) ? .linux : .macOS }

  /// Why `ofTheParts` is that, as of `commit`, as what follows `is to be reviewed on Linux, as `.
  func whyThePartsAreOfOne(asOf commit: String) -> String {
    guard systems.count > 1 else { return whyOfOneAlone(asOf: commit) }
    return "\(ofTheParts.rawValue) reads the parts of a repository whose gate runs on "
      + "\(systems.map(\.rawValue).joined(separator: " and ")), as its gate does as of \(commit.prefix(12))"
  }

  /// Why all that is reviewed is the one system's that there is, as of `commit`.
  func whyOfOneAlone(asOf commit: String) -> String {
    whyNotDivided.map { "what its gate runs on is not known: \($0)" }
      ?? "its gate runs on no other system as of \(commit.prefix(12))"
  }
}

/// The system for which the parts of the paths of `clone` are read, by the last commit of its default branch as it was fetched.
func systemOfTheParts(of clone: String) throws -> GateSystem {
  try systemsToReview(at: defaultBranch(of: clone).tip, in: clone).ofTheParts
}
