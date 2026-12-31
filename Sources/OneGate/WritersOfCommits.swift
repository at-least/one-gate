import Foundation

/// What the machine's file says of the writers whose commits a reviewer is not given: nothing, where its entry has neither key.
struct WritersOfAReviewer: Equatable {
  /// The words by which an attribution line names a writer whose commits it never reviews.
  var neverReviewed: [String] = []
  /// Of an entry that stands by, every entry of the file that does not: it is given what each of these is kept from, and nothing
  /// else. nil for an entry that does not stand by.
  var standsByFor: [EntryItStandsByFor]?

  /// Whether it may have every commit, whoever wrote it, so that nobody has to look at who did.
  var mayHaveAll: Bool { neverReviewed.isEmpty && standsByFor == nil }
}

/// An entry of the machine's file as one that stands by looks at it.
struct EntryItStandsByFor: Equatable {
  let name: String
  let neverReviewed: [String]
}

/// A commit with the attribution lines of its message (`attributed`).
struct AttributedCommit: Equatable {
  let commit: String
  /// Each as it is written.
  let lines: [String]

  /// The first of its lines that names a writer by one of `words`.
  func line(ofAWriterIn words: [String]) -> String? {
    lines.first { line in words.contains { names(line, writer: $0) } }
  }
}

/// What an attribution line begins with, in whatever case.
let attributionAsWritten = "Co-Authored-By:"

/// Whether the name in the attribution `line` begins with `word`, as a whole word and in whatever case: `agy` names the writer
/// of `Co-Authored-By: agy (gemini-4-neon high)`, and not that of `Co-Authored-By: Agyness`.
func names(_ line: String, writer word: String) -> Bool {
  let name = line.dropFirst(attributionAsWritten.count).drop(while: \.isWhitespace)
  guard let its = name.range(of: word, options: [.caseInsensitive, .anchored]) else { return false }
  return name[its.upperBound...].first.map { !isPartOfAName($0) } ?? true
}

private func isPartOfAName(_ character: Character) -> Bool {
  character.isLetter || character.isNumber || character == "_"
}

/// Whether `word` can name a writer in the machine's file: it begins and ends with a letter or a number, so that where it ends in
/// a line is the end of a word there.
func canNameAWriter(_ word: String) -> Bool {
  guard let first = word.first, let last = word.last else { return false }
  return isPartOfAName(first) && isPartOfAName(last) && !word.contains(where: \.isNewline)
}

/// How many commits one git is asked about, whose ids are words of its command.
private let commitsAskedAtOnce = 500

/// `commits` of `clone`, in their order, each with the attribution lines of its message's last paragraph. They are read here and
/// not by git's `%(trailers)`, which takes a paragraph for no trailers where too few of its lines look like one, and would so take a
/// commit for one that nobody known wrote. The messages are read line by line, and those lines alone are kept.
func attributed(_ commits: [String], in clone: String) throws -> [AttributedCommit] {
  var lines: [String: [String]] = [:]
  for start in stride(from: 0, to: commits.count, by: commitsAskedAtOnce) {
    let some = commits[start..<min(start + commitsAskedAtOnce, commits.count)]
    var commit = ""
    var isAfterABlankLine = false
    // no message holds a NUL, as git ends one there
    let words = git([
      "log", "--no-walk=unsorted", "--no-show-signature", "--no-notes", "--no-patch",
      "--format=%x00%H%n%B",
    ])
    try eachLine(printedBy: words + some, in: clone) { line in
      if line.hasPrefix("\0") {
        commit = String(line.dropFirst())
        isAfterABlankLine = false
      } else if line.allSatisfy(\.isWhitespace) {
        isAfterABlankLine = true
      } else {
        if isAfterABlankLine { lines[commit] = nil }
        isAfterABlankLine = false
        if line.range(of: attributionAsWritten, options: [.caseInsensitive, .anchored]) != nil {
          lines[commit, default: []].append(line.trimmingCharacters(in: .whitespaces))
        }
      }
      return false
    }
  }
  return commits.map { AttributedCommit(commit: $0, lines: lines[$0] ?? []) }
}

/// Commits that are read together or not at all, which a reviewer may not have.
struct StepNotGiven: Equatable {
  /// The last one is the commit of the branch's own line, which merges the others.
  let commits: [AttributedCommit]
  let why: WhyNotItsToReview

  /// The commit that keeps the reviewer from them, the last where none does by itself.
  var firstNotGiven: String {
    if case .writtenBy(let commit, _) = why { commit } else { commits.last?.commit ?? "" }
  }
}

/// Why a reviewer may not have commits, by the machine's file.
enum WhyNotItsToReview: Equatable {
  /// Its entry keeps it from what the writer named in this line of the commit wrote.
  case writtenBy(commit: String, line: String)
  /// It stands by, and the entry of this name may have them.
  case standsBy(another: String)

  /// As what follows `, as `.
  var said: String {
    switch self {
    case .writtenBy(let commit, let line):
      "\(commit.prefix(12)) has the line \"\(onOneLineWithoutKeys(line))\", and by \"\(Reviewer.neverReviews)\" of its entry in "
        + "the machine's file it never reviews what that writer wrote"
    case .standsBy(let another):
      "it stands by, by \"\(Reviewer.standsBy)\" of its entry in the machine's file, for what no other entry may review, and "
        + "\(another) may review this"
    }
  }
}

extension Reviewer {
  /// Whether it is given only what no other entry of the machine's file may review.
  var standsBy: Bool { writers.standsByFor != nil }

  /// Why it may not have `commits` as one whole, nil where it may.
  func whyNotIts(_ commits: [AttributedCommit]) -> WhyNotItsToReview? {
    for one in commits {
      if let line = one.line(ofAWriterIn: writers.neverReviewed) {
        return .writtenBy(commit: one.commit, line: line)
      }
    }
    let another = writers.standsByFor?.first { entry in
      !commits.contains { $0.line(ofAWriterIn: entry.neverReviewed) != nil }
    }
    return another.map { .standsBy(another: $0.name) }
  }
}

/// Those of the machine's file whose turn it is where no writer keeps anyone from anything: a start line is noted by the first of
/// them, and a part of a path has its turn by them, but one of a baseline or one that is asked for by a reviewer's name.
func withoutThoseThatStandBy(_ reviewers: [Reviewer]) -> [Reviewer] {
  reviewers.filter { !$0.standsBy }
}

/// The refusal of a review that the reviewer asked for it may not make: nothing of it was begun, and the same command would be
/// refused again.
struct NotItsToReview: Error, CustomStringConvertible {
  let description: String

  /// Of `what` by `reviewer`. `instead` is the command that has it made by another, for the name of that one.
  init(
    _ what: String, by reviewer: Reviewer, _ why: WhyNotItsToReview, _ commits: [AttributedCommit],
    among all: [Reviewer], instead: (_ another: String) -> String
  ) {
    let refused = "\(reviewer.name) does not review \(what), as \(why.said)"
    if let another = all.first(where: { $0.whyNotIts(commits) == nil }) {
      description =
        "\(refused): have it reviewed by \(another.name), which may: \(instead(another.name))"
    } else {
      description = "\(refused), nor may another entry: \(mendOfWhatNobodyMayReview)"
    }
  }

  /// Of `what`, which none of `all` may have.
  init(_ what: String, byNoneOf all: [Reviewer], _ commits: [AttributedCommit]) {
    description = whyNobodyMayReview(what, among: all, commits)
  }
}

extension ReviewersAsked {
  /// Those of them that may have `commits` as one whole, each other said with why. Refused where none may: the one that
  /// `--reviewer` names with the command, `instead`, that has another make the review, which it gives for the name of that one.
  func only(
    thoseThatMayReview what: String, _ commits: [AttributedCommit],
    instead: (_ another: String) -> String, say: (Line) -> Void
  ) throws -> ReviewersAsked {
    let theirs = only { $0.whyNotIts(commits) == nil }
    guard !theirs.inOrder.isEmpty else {
      guard isOfOneName, let one = inOrder.first, let why = one.whyNotIts(commits) else {
        throw NotItsToReview(what, byNoneOf: all, commits)
      }
      throw NotItsToReview(what, by: one, why, commits, among: all, instead: instead)
    }
    for one in inOrder {
      guard let why = one.whyNotIts(commits) else { continue }
      say(
        .passed("one-gate review: \(one.name) is not asked to review \(what), as \(why.said)"))
    }
    return theirs
  }
}

/// What to write into the machine's file where no entry may have a review.
let mendOfWhatNobodyMayReview =
  "write into \"reviewers\" of the machine's file \(reviewFileInHome) an entry of a reviewer that is none of its writers, with "
  + "\"\(Reviewer.standsBy)\": true where it is to have such commits alone"

/// That no entry of `all` may have `what`, with each one's reason and the mend.
func whyNobodyMayReview(
  _ what: String, among all: [Reviewer], _ commits: [AttributedCommit]
) -> String {
  let whys = all.compactMap { one in
    one.whyNotIts(commits).map { "\(one.name) does not, as \($0.said)" }
  }
  return
    "no reviewer may review \(what): \(whys.joined(separator: "; ")): \(mendOfWhatNobodyMayReview)"
}

/// `reviewers`, all entries of the machine's file `path`, where each that stands by knows those it stands by for. Refused where
/// each one stands by, as none is left that has the ranges, the plans and the parts that anybody may review.
func standingByForEachOther(_ reviewers: [Reviewer], in path: String) throws -> [Reviewer] {
  let others = reviewers.filter { $0.writers.standsByFor == nil }.map {
    EntryItStandsByFor(name: $0.name, neverReviewed: $0.writers.neverReviewed)
  }
  guard !others.isEmpty else {
    throw Refused(
      "\(path) has \"\(Reviewer.standsBy)\" in each of \"reviewers\", so nobody would review what anybody may: take the key "
        + "out of one of them: \(reviewers.map(\.name).joined(separator: ", "))")
  }
  return reviewers.map { one in
    guard one.writers.standsByFor != nil else { return one }
    var one = one
    one.writers.standsByFor = others
    return one
  }
}
