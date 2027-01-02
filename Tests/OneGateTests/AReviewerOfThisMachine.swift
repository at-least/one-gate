@testable import OneGate

extension Reviewer {
  /// One that reviews on this machine.
  init(
    name: String, model: String, program: String, words: [String], copied: [String],
    marks: [String], environment: [String: String], planPrompt: String, rangePrompt: String,
    quotaSpent: String, notSignedIn: String? = nil,
    needsHosts: [String] = [], tell: [String], atOnce: Int,
    rangeCommits: Int = rangeCommitsBound
  ) {
    self.init(
      name: name, model: model, atOnce: atOnce, rangeCommits: rangeCommits,
      madeBy: .agent(
        Agent(
          program: program, words: words, copied: copied, environment: environment, marks: marks,
          planPrompt: planPrompt, rangePrompt: rangePrompt, quotaSpent: quotaSpent,
          notSignedIn: notSignedIn, needsHosts: needsHosts, tell: tell)))
  }
}

/// A reviewer of that name which no writer of a commit keeps from anything.
private func reviewer(named name: String, commitsAtMost: Int = rangeCommitsBound) -> Reviewer {
  Reviewer(
    name: name, model: "m", atOnce: 1, rangeCommits: commitsAtMost, madeBy: .command(["true"]))
}

/// The next range of Linux, whose notes the plain `range` and `start` lines are.
func rangeToReview(in clone: String, by name: String, commitsAtMost: Int) throws -> (
  found: RangeFound, said: [String]
) {
  try rangeToReview(in: clone, by: reviewer(named: name, commitsAtMost: commitsAtMost), for: .linux)
}

func partDueLongest(_ reads: [PathBeingRead], _ asked: PartsAsked, for name: String) -> (
  read: PathBeingRead, part: OpenPart
)? {
  partDueLongest(reads, asked, for: reviewer(named: name))
}
