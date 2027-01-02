import Foundation

/// One of the reviewers that the machine's file gives in `reviewers`: what its notes name it by, how much it has under way
/// at once, and what makes its reviews.
struct Reviewer: Equatable {
  /// What makes a reviewer's reviews.
  enum MadeBy: Equatable {
    /// An agent, on this machine.
    case agent(Agent)
    /// The start of a command, a program and its words, in which `{repository}` is the repository's name and `{system}` the
    /// system whose machine the review is for: it is given the words of `one-gate review one` for each review
    /// (`NamedReview`), and where it has that made is its own matter.
    case command([String])
  }

  /// Its name, which its notes' ref and their lines carry: `refs/notes/commit-review/<name>`.
  let name: String
  /// The model, which each note's line names, of no blank.
  let model: String
  /// How many of its reviews of ranges and plans a run of `one-gate review waiting` has under way at the most.
  let atOnce: Int
  /// The most commits that one range of it holds (`rangeToReview`): `rangeCommitsBound` where the file gives none.
  let rangeCommits: Int
  let madeBy: MadeBy
  /// Whose commits it is not given, which stands here and in no note, as it is the machine's to say.
  var writers = WritersOfAReviewer()

  /// The agent of one that reviews on this machine, nil for one whose reviews are given to a command.
  var agent: Agent? {
    guard case .agent(let agent) = madeBy else { return nil }
    return agent
  }

  /// The word of a command in whose place `linux` or `macos` stands.
  static let systemWord = "{system}"

  /// Whether it is told of each review which system it is for. A command that is told of none is for Linux alone, as each was
  /// before macOS had reviews of its own.
  var givesSystem: Bool {
    guard case .command(let words) = madeBy else { return false }
    return words.contains(Self.systemWord)
  }

  /// Whether a review on `system` can be given to it: an agent reviews on this machine, and so on its system.
  func canReview(on system: GateSystem) -> Bool {
    switch madeBy {
    case .agent: system == .current
    case .command: system == .linux || givesSystem
    }
  }
}

/// What reviews on this machine, run in a sandbox of its own for each review. What is one user's (its program, its words, its
/// sign-in, the prompt, the program that tells a session) is the machine's to give, and this repository names none of it.
struct Agent: Equatable {
  /// The program on the machine, which its sandbox shows read-only by the reviewer's name.
  let program: String
  /// Its words, in which `{prompt}` is the prompt. A limit of its own time among them is longer than each bound of OneGate's
  /// (`rangeReviewBound`, a part's too, and `reviewBound`, a plan's) or is left out: by a shorter one the program ends itself, a
  /// failure like any other, of which no point is kept and after which the same range is given to it again.
  let words: [String]
  /// Files under the home folder, copied into the reviewer's home before the review, a link's file in its place, and
  /// deleted with it: its sign-in, which an agent writes anew by a rename that a mounted file refuses, and its
  /// instructions, which the machine's own home holds as a link to another agent's. None is copied back: a sign-in that the
  /// program renews in its sandbox is gone with that, as the reviewer runs the code of others there, which could so change what
  /// every later review signs in with.
  let copied: [String]
  /// The variables the reviewer is given, each by the name of the variable of one-gate's own environment its value is
  /// read from, so that a sign-in given as a key stands in no file of the machine's and in no word of a command. For an
  /// agent whose sign-in is renewed in use, a copy of which would end the machine's own.
  let environment: [String: String]
  /// Empty files made in the reviewer's home, which the agent looks for beside its sign-in.
  let marks: [String]
  /// The file of the own words of a plan's prompt; OneGate adds what is reviewed and how to answer.
  let planPrompt: String
  /// The file of the own words of a range's prompt.
  let rangePrompt: String
  /// Words of the reviewer's output that say its quota is spent.
  let quotaSpent: String
  /// Words of the reviewer's output that say it is not signed in, nil where the entry gives none: a review that ends by them
  /// read nothing (`NotSignedIn`), and without them is one that failed.
  let notSignedIn: String?
  /// The hosts without which the reviewer itself cannot work, as that of its sign-in and that of its model, by their names as
  /// `"hosts-closed-to-reviews"` of a repository has them: none where the entry says nothing of it. A repository that closes one
  /// of them has no review by this reviewer (`whyClosedTo`).
  let needsHosts: [String]
  /// The program that tells a repository's session: `{repository}` and `{message}` in its words.
  let tell: [String]

  /// The variables it is given with their values, from the environment one-gate was started with (`refuseWhatIsMissing`).
  func values() -> [String: String] {
    environment.mapValues { environmentOfTheGate[$0] ?? "" }
  }
}

extension Reviewer {
  /// The key of an entry whose reviews are given to a command.
  static let givenTo = "given-to"
  /// The key of the most commits of a range, which an entry may leave out.
  private static let mostCommitsOfARange = "range-commits"
  /// The key of the words by which a reviewer is known for one that is not signed in, which an entry may leave out.
  private static let notSignedIn = "not-signed-in"
  /// The key of the hosts that a reviewer needs itself, which an entry may leave out.
  static let needsHosts = "needs-hosts"
  /// The key of the words that name the writers whose commits a reviewer never reviews, which an entry may leave out.
  static let neverReviews = "never-reviews-commits-written-by"
  /// The key of an entry that is given what no other entry may review and nothing else, which one may leave out.
  static let standsBy = "stands-by-for-commits-no-other-entry-may-review"
  /// The keys of an entry of either kind.
  private static let keysOfEach = [
    "name", "model", "at-once", mostCommitsOfARange, neverReviews, standsBy,
  ]
  /// Those of one that reviews on this machine.
  private static let keysOfAnAgent = [
    "program", "words", "copied", "marks", "environment", "plan-prompt", "range-prompt",
    "quota-spent", notSignedIn, needsHosts, "tell",
  ]

  private static let wantedOfEach =
    "\"name\": \"<name>\", \"model\": \"<model>\", \"at-once\": <how many reviews of ranges and plans it has under way at "
    + "the most, from 1 on>, and, where it is to be another number than \(rangeCommitsBound), \"\(mostCommitsOfARange)\": <the "
    + "most commits that one range of it holds, from 1 on>, and, where it is not to review what some writers wrote, "
    + "\"\(neverReviews)\": [\"<what the name in such a writer's \(attributionAsWritten) line begins with>\", …], and, where "
    + "it is to have those commits alone that no other entry may review, \"\(standsBy)\": true"

  static let wanted =
    "{\(wantedOfEach), \"program\": \"<absolute path>\", \"words\": [\"<word>\", …, "
    + "\"{prompt}\"], \"copied\": [\"<path under the home>\", …], \"marks\": [\"<path under the home>\", …], "
    + "\"environment\": {\"<variable>\": \"<the variable of one-gate's environment that holds it>\", …}, "
    + "\"plan-prompt\": \"<absolute path>\", \"range-prompt\": \"<absolute path>\", \"quota-spent\": \"<words of its output>\", \"tell\": [\"<program>\", …, "
    + "\"{repository}\", \"{message}\"]}, and, where it is to be known, \"\(notSignedIn)\": \"<words of its output that say it is "
    + "not signed in>\", and, where a repository may close them to its reviews, \"\(needsHosts)\": "
    + "[\"<name of a host that the reviewer itself cannot work without>\", …], where it reviews on this machine, or {\(wantedOfEach), "
    + "\"\(givenTo)\": [\"<program>\", \"<word>\", …]} where that command is given each review, by the words of `one-gate review "
    + "one` after its own, among which {repository} is the repository's name, and {system}, which may be left out, linux or macos, the system of the "
    + "machine that is to make the review: without it the command is given the reviews on Linux alone"

  /// The `number`th of the list that `path` gives.
  init(_ value: Any, number: Int, in path: String) throws {
    let wanted = "write each of \"reviewers\" as \(Self.wanted) in \(path)"
    guard let object = value as? [String: Any] else {
      throw Refused("number \(number) of \(path)'s reviewers is no object: \(wanted)")
    }
    let which =
      "\(path)'s reviewer " + (object["name"].flatMap { $0 as? String } ?? "number \(number)")
    let isGivenOut = object[Self.givenTo] != nil
    for key in object.keys.sorted() where key != Self.givenTo && !Self.keysOfEach.contains(key) {
      guard Self.keysOfAnAgent.contains(key) else {
        throw Refused(
          "\(which) has the key \(key), which one-gate review does not read: \(wanted)")
      }
      guard !isGivenOut else {
        throw Refused(
          "\(which) has \(key) beside \(Self.givenTo), which would do nothing here: its reviews are made where that command "
            + "has them made, and the program, the prompts, the sign-in and the rest are in the file of that machine: take "
            + "\(key) out of this entry, or \(Self.givenTo), where this machine is to review: \(wanted)"
        )
      }
    }
    func text(_ key: String) throws -> String {
      guard let given = object[key] as? String, !given.isEmpty else {
        throw Refused("\(which) gives no \(key): \(wanted)")
      }
      return given
    }
    func texts(_ key: String) throws -> [String] {
      guard let given = object[key] as? [String] else {
        throw Refused("\(which) gives no \(key) as a list of words: \(wanted)")
      }
      return given
    }
    name = try text("name")
    model = try text("model")
    guard name.wholeMatch(of: /[a-z0-9-]+/) != nil, model.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil
    else {
      throw Refused(
        "\(which) has the name \(name) and the model \(model): a name is of a-z, 0-9 and -, and a model of "
          + "letters, digits, ., _ and -, as each stands as one word in a note's line")
    }
    guard !ReviewSeatbelt.reservedToolNames.contains(name) else {
      throw Refused(
        "\(which) has the name of a program that each review's sandbox on macOS has by itself, so a review there would start that "
          + "program in place of the reviewer: give it another name: \(wanted)"
      )
    }
    if isGivenOut {
      let command = try texts(Self.givenTo)
      guard command.first?.isEmpty == false else {
        throw Refused("\(which) names no program in \(Self.givenTo): \(wanted)")
      }
      madeBy = .command(command)
    } else {
      let words = try texts("words")
      let tell = try texts("tell")
      guard words.contains("{prompt}") else {
        throw Refused("\(which) has no {prompt} among its words: \(wanted)")
      }
      guard tell.contains("{repository}"), tell.contains("{message}") else {
        throw Refused(
          "\(which) has no {repository} and {message} among the words of tell: \(wanted)")
      }
      let inHome = try texts("copied") + texts("marks")
      if let outside = inHome.first(where: {
        $0.hasPrefix("/") || $0.split(separator: "/").contains("..")
      }) {
        throw Refused(
          "\(which) names \(outside), which is no path under the home folder: \(wanted)")
      }
      guard let environment = object["environment"] as? [String: String] else {
        throw Refused("\(which) gives no environment as an object of variables: \(wanted)")
      }
      func isAVariable(_ name: String) -> Bool { name.wholeMatch(of: /[A-Z_][A-Z0-9_]*/) != nil }
      let givenTwice = ReviewSandbox.itsOwnVariables.filter { environment[$0] != nil }
      guard givenTwice.isEmpty else {
        throw Refused(
          "\(which) has \(givenTwice.joined(separator: ", ")) in its environment, which each sandbox gives by itself: "
            + "take it out there: \(wanted)")
      }
      guard environment.allSatisfy({ isAVariable($0.key) && isAVariable($0.value) }) else {
        // not repeated, as a key written there in place of a name would be printed by every command that reads the file
        throw Refused(
          "\(which) has in its environment a word that is no variable's name, of A-Z, 0-9 and _: each value is read from "
            + "the environment one-gate is started with, and stands in no file: \(wanted)")
      }
      let needsHosts = object[Self.needsHosts] == nil ? [] : try texts(Self.needsHosts)
      guard object[Self.needsHosts] == nil || !needsHosts.isEmpty else {
        throw Refused(
          "\(which) has an empty \(Self.needsHosts): name a host in it or take the key out: \(wanted)"
        )
      }
      for (index, host) in needsHosts.enumerated() {
        let wrong = whatIsWrong(
          ofTheHost: host, after: Array(needsHosts[..<index]),
          example: "\"\(Self.needsHosts)\": [\"api.example.com\"]")
        if let wrong {
          throw Refused("\(which) names in its \(Self.needsHosts) \(wrong)")
        }
      }
      madeBy = .agent(
        Agent(
          program: try text("program"), words: words, copied: try texts("copied"),
          environment: environment, marks: try texts("marks"), planPrompt: try text("plan-prompt"),
          rangePrompt: try text("range-prompt"), quotaSpent: try text("quota-spent"),
          notSignedIn: object[Self.notSignedIn] == nil ? nil : try text(Self.notSignedIn),
          needsHosts: needsHosts, tell: tell))
    }
    /// The text JSON writes `given` as, since its true passes for the number 1.
    func asWritten(_ given: Any) throws -> String {
      String(
        decoding: try JSONSerialization.data(withJSONObject: given, options: .fragmentsAllowed),
        as: UTF8.self)
    }
    func count(_ key: String) throws -> Int? {
      guard let given = object[key] else { return nil }
      let written = try asWritten(given)
      guard written.wholeMatch(of: /[1-9][0-9]*/) != nil, let count = Int(written) else {
        throw Refused(
          "\(which) has the \(key) \(written), which is no whole number from 1 on: \(wanted)")
      }
      return count
    }
    guard let atOnce = try count("at-once") else {
      throw Refused("\(which) gives no at-once: \(wanted)")
    }
    self.atOnce = atOnce
    rangeCommits = try count(Self.mostCommitsOfARange) ?? rangeCommitsBound
    let never = object[Self.neverReviews] == nil ? [] : try texts(Self.neverReviews)
    guard object[Self.neverReviews] == nil || !never.isEmpty else {
      throw Refused(
        "\(which) has an empty \(Self.neverReviews): name a writer in it or take the key out: \(wanted)"
      )
    }
    if let nobody = never.first(where: { !canNameAWriter($0) }) {
      throw Refused(
        "\(which) names in its \(Self.neverReviews) \"\(nobody)\", which names no writer: write what the name in the writer's "
          + "\(attributionAsWritten) lines begins with, from a letter or a digit to a letter or a digit, as \"agy\" for "
          + "\"\(attributionAsWritten) agy (<model>)\"")
    }
    if let given = object[Self.standsBy] {
      let written = try asWritten(given)
      guard written == "true" else {
        throw Refused(
          "\(which) has the \(Self.standsBy) \(written): write true there, or take the key out of an entry that does not stand "
            + "by")
      }
    }
    writers = WritersOfAReviewer(
      neverReviewed: never, standsByFor: object[Self.standsBy] == nil ? nil : [])
  }
}
