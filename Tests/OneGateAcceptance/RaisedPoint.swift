import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The files of kite that the text of `raisedText` names.
let filesOfARaiser = [
  "README.md": "kite\n", "Sources/Wire.swift": "one\ntwo\nthree\n", "a b.txt": "one line",
]

/// The text by which a point is raised, with other words after one of its words where `changed` gives them.
func raisedText(_ changed: [String: String] = [:]) -> String {
  [
    ("Version", "0.29.0"), ("Where", "Sources/Wire.swift:2"), ("Did", "Read a frame of 0 bytes."),
    ("Came", "It waited\n\nfor ever."), ("Wanted", "An empty frame."),
    ("Worked around", "Sources/Wire.swift:3"),
  ].map { "\($0.0): \(changed[$0.0] ?? $0.1)\n" }.joined()
}

/// A finding of a review, open, of `repository`.
func findingOfAReview(_ title: String, of repository: String = "heron") -> String {
  """
  ---
  state: open
  kind: range
  repository: \(repository)
  reviewer: fake
  raised: 2099-12-20T10:00:00+0800
  ---
  # \(title)

  Its words.

  """
}

extension ReviewedRepository {
  /// Another repository of this machine, pushed to a bare origin beside its checkout.
  func repository(_ name: String, _ files: [String: String] = filesOfARaiser) throws
    -> ReviewedRepository
  {
    let (checkout, origin) = ("\(folder)/\(name)", "\(folder)/\(name).git")
    try write(files, in: checkout)
    try git(["init", "--quiet", "--initial-branch=main"], in: checkout)
    try commit("first", in: checkout)
    try git(["init", "--quiet", "--bare", "--initial-branch=main", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: checkout)
    try git(["push", "--quiet", "origin", "main"], in: checkout)
    try git(["fetch", "--quiet", "origin"], in: checkout)
    try git(["remote", "set-head", "origin", "main"], in: checkout)
    return ReviewedRepository(checkout: checkout, home: home, environment: environment)
  }

  /// `one-gate review raise` with `words` in the checkout, given `text`.
  func raise(_ words: String..., text: String = raisedText()) throws -> (end: End, text: String) {
    try raise(by: words, given: Data(text.utf8))
  }

  /// The same, by words that are a list and a text that is any bytes.
  func raise(by words: [String], given text: Data) throws -> (end: End, text: String) {
    let input = "\(folder)/text-raised"
    try text.write(to: URL(fileURLWithPath: input))
    let (end, log) = try attemptInOneLog(
      ["env"] + onThisMachine(environment) + [try besideTheTests("one-gate"), "review", "raise"]
        + words, in: checkout, environment: .ofThisProcess(adding: environment), input: input,
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    return (end, log)
  }

  /// The point raised by such a call: its id.
  func raised(_ words: String..., text: String = raisedText()) throws -> String {
    let (end, log) = try raise(by: words, given: Data(text.utf8))
    try #require(end == .exited(0), "\(log)")
    return String(
      try #require(log.firstMatch(of: #/raised ([^ ,]+), pushed to /#), "\(log)").output.1)
  }

  /// The ids in the findings of `repository` that begin with `kind`, in order.
  func ids(of repository: String, _ kind: String) throws -> [String] {
    try ofTheFindings("ls-tree", "-r", "--name-only", "main").split(separator: "\n")
      .filter { $0.hasPrefix("\(repository)/\(kind)-") && $0.hasSuffix(".md") }
      .map { String($0.dropLast(3)) }
  }

  /// The file of the finding `id`, as origin has it.
  func written(_ id: String) throws -> String { try ofTheFindings("show", "main:\(id).md") }

  func commitsOfTheFindings() throws -> String { try ofTheFindings("rev-list", "--count", "main") }
}

/// `work` is given kite's checkout, whose findings know the library heron, with one open point of a review of it.
func besideALibrary(_ work: (_ kite: ReviewedRepository) throws -> Void) throws {
  try withAReviewedRepository(
    filesOfARaiser, findings: ["heron/range-a-fake-1.md": findingOfAReview("Of a review")], work)
}
