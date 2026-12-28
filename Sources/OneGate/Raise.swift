import Foundation

/// The kind of a finding that a project which uses the repository raised by `one-gate review raise`.
let kindOfFeedback = "feedback"

/// The fields of the header of a point of a library's users, each `<raiser> <value>` and once for each raiser.
private let fieldOfRaisers = "raised-by"
private let fieldOfPlaces = "raised-where"
private let fieldOfWorkarounds = "worked-around"

private let headingOfHandling = "\n## How to handle it\n"

/// A project that raised a point of a library, as the point's header has it.
struct RaiserOfAPoint: Equatable {
  let name: String
  let commit: String
  /// Its places in its own files, as it wrote them, joined by commas.
  let places: String
  /// Where it works around the fault, or `nowhere`.
  let around: String

  fileprivate var header: [String] {
    [
      "\(fieldOfRaisers): \(name) at \(commit)", "\(fieldOfPlaces): \(name) \(places)",
      "\(fieldOfWorkarounds): \(name) \(around)",
    ]
  }
}

extension Finding {
  /// The projects that raised it, in the order they did: none of a finding of a review.
  var raisers: [RaiserOfAPoint] {
    guard self["kind"] == kindOfFeedback else { return [] }
    func value(_ field: String, of name: String) -> String {
      all(field).first { $0.hasPrefix("\(name) ") }.map { String($0.dropFirst(name.count + 1)) }
        ?? "not written"
    }
    return all(fieldOfRaisers).compactMap { line in
      guard let at = line.range(of: " at ") else { return nil }
      let name = String(line[..<at.lowerBound])
      guard isAName(name) else { return nil }
      return RaiserOfAPoint(
        name: name, commit: String(line[at.upperBound...]),
        places: value(fieldOfPlaces, of: name), around: value(fieldOfWorkarounds, of: name))
    }
  }

  /// Whether it is no point of a review of the repository's code but what one repository told the other, so that the files it names
  /// may be another repository's.
  var isBetweenRepositories: Bool { [kindOfFeedback, kindOfAnAnswer].contains(self["kind"]) }

  /// What was said as it was closed last, nil where its text does not tell.
  var wordsOfItsClosing: String? {
    guard let closed = self["closed"],
      let heading = text.range(of: "\n\n## Closed at \(closed)\n\n", options: .backwards)
    else { return nil }
    return String(text[heading.upperBound...])
  }
}

/// What a project tells a library, with what the program itself writes of the project.
private struct PointToRaise {
  let library: String
  let title: String
  let text: RaisedText
  let raiser: RaiserOfAPoint

  /// The words of this raiser, under a heading of their own, as told at `time`.
  private func said(at time: String) -> String {
    """

    ## What \(raiser.name) says

    At its commit \(raiser.commit), at \(time) on \(shortHostName()), as "\(title)":

    \(text.whole)

    """
  }

  /// The finding of a new point; `before` is the one that it raises again.
  func finding(_ id: String, at time: String, again before: Finding?) throws -> Finding {
    let was =
      before.map {
        """

        It was raised before as `\($0.id)`, which \(library) closed as \($0["outcome"] ?? "no outcome") at \
        \($0["closed"] ?? "a time not written"), and \(raiser.name) does not agree. What was answered then:

        \($0.wordsOfItsClosing ?? "Its text does not tell.")

        """
      } ?? ""
    return try findingWritten(
      id,
      """
      ---
      state: open
      kind: \(kindOfFeedback)
      repository: \(library)
      \(raiser.header.joined(separator: "\n"))
      machine: \(shortHostName())
      raised: \(time)\(before.map { "\nagain: \($0.id)" } ?? "")
      ---
      # \(title)

      A point of a project that uses \(library), in its own words. Its files and commits are that project's, and not \
      \(library)'s.
      \(was)\(said(at: time))\(headingOfHandling)
      - It is what a user met, and not a verdict: verify it in the code or by a test before it counts.
      - It is private, and \(library) may be public: a commit there tells the fault in \(library)'s own words and names no \
      project that raised it, and a test made of it holds no code and no path of theirs.
      - Close it: \(closingCommands(id)).

      """)
  }

  /// `finding`, an open point, with this raiser as one more of it.
  func added(to finding: Finding, at time: String) throws -> Finding {
    let more = finding.adding(raiser.header) { text in
      var text = text
      // the last one, as nothing follows it in an open point and a raiser's own text may hold such a line
      let end = text.range(of: headingOfHandling, options: .backwards)?.lowerBound ?? text.endIndex
      text.insert(contentsOf: said(at: time), at: end)
      return text
    }
    return try findingWritten(finding.id, more.file)
  }
}

/// What the words after the title ask for, beside a new point where the library has none open.
private enum HowToRaise: Equatable {
  case new
  /// A new one, the caller having seen every open one up to that id.
  case after(String)
  case sameAs(String)
  /// A new one in the place of that one, which the library closed and the caller finds wrongly answered.
  case again(String)
}

/// The words of `one-gate review raise`, but its text.
struct WordsOfARaise {
  static let after = "--after"
  static let again = "--again"
  static let sameAs = "--same-as"
  static let newRepository = "--new-repository"

  let library: String
  let title: String
  fileprivate private(set) var how = HowToRaise.new
  /// The address of a library that the findings know nothing of yet.
  private(set) var address: String?

  init(_ words: [String]) throws {
    let usage = "write one-gate review \(usageOfRaise)"
    guard words.count >= 2, !words[0].hasPrefix("-") else {
      throw Refused("nothing raised: a library and a title are wanted: \(usage)")
    }
    library = words[0]
    title = words[1].trimmingCharacters(in: .whitespaces)
    guard isAName(library) else {
      throw Refused(
        "nothing raised: \(library) is no repository's name, which is the last part of its origin's address, without .git: "
          + usage)
    }
    guard !title.isEmpty, !title.hasPrefix("--"), !title.contains(where: \.isNewline) else {
      throw Refused(
        "nothing raised: the title is \(title.isEmpty ? "empty" : "no line of words"): say the fault in one line: \(usage)"
      )
    }
    var rest = words.dropFirst(2)
    while let flag = rest.popFirst() {
      guard [Self.after, Self.sameAs, Self.again, Self.newRepository].contains(flag) else {
        throw Refused("nothing raised: one-gate review raise takes no \(flag): \(usage)")
      }
      guard let value = rest.popFirst(), !value.isEmpty, !value.hasPrefix("-") else {
        throw Refused(
          "nothing raised: \(flag) takes \(flag == Self.newRepository ? "the address of the library's origin" : "an id"): \(usage)"
        )
      }
      if flag == Self.newRepository {
        address = value
        continue
      }
      let (repository, id) = try idOfAFinding(value)
      guard repository == library else {
        throw Refused(
          "nothing raised: \(id) is a finding of \(repository), and the point is for \(library): give one of \(library)"
        )
      }
      guard how == .new else {
        throw Refused(
          "nothing raised: \(Self.after), \(Self.sameAs) and \(Self.again) say how one point is raised, so one of them is given, once: \(usage)"
        )
      }
      how = flag == Self.after ? .after(id) : flag == Self.again ? .again(id) : .sameAs(id)
    }
  }

  /// The command again, to go on as `flag` says.
  func command(_ flag: String, _ id: String) -> String {
    "one-gate review raise \(library) \(quotedForTheShell(title)) \(flag) \(id) < <the text>"
  }
}

/// `one-gate review raise <library> "<title>" [--new-repository <address>] [--after <id>|--same-as <id>|--again <id>]`, given the words after
/// raise and, on `input`, the text (`PartOfARaisedText`): the point written as an open finding of the library, or its raiser added
/// to one that stands. Nothing is written before all of it is looked at.
func raise(
  _ words: [String], in folder: String, home: String, input: FileHandle, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let asked = try WordsOfARaise(words)
  let checkout = try ReviewedCheckout(holding: folder)
  guard asked.library != checkout.name else {
    throw Refused(
      "nothing raised: \(asked.library) is this checkout's own repository: mend the fault here, as a point is raised for "
        + "another repository alone")
  }
  let point = try pointToRaise(asked, textRaised(on: input), from: checkout)
  let origin = try ReviewMachineFile(home: home).findingsOrigin()
  if let address = asked.address { try refuseUnlessThere(address, named: asked.library) }
  var raised = ""
  let pushed = try changeFindings(
    at: origin, home: home, nothing: "nothing raised", atMost: boundOfAClosingsPushes, say: say
  ) { standing in
    if asked.address == nil { try standing.refuseUnlessKnown(asked.library) }
    let time = timestamp()
    if case .sameAs(let id) = asked.how {
      raised = id
      return ChangeOfFindings(
        [try point.added(to: standing.toAddTo(id, raisedBy: checkout.name), at: time)],
        message: "\(kindOfFeedback): \(id) raised by \(checkout.name) too")
    }
    raised = try standing.freeId("\(asked.library)/\(kindOfFeedback)-\(checkout.name)")
    if case .again(let id) = asked.how {
      let (old, answer) = try standing.toRaiseAgain(id, by: checkout.name)
      let closed = [answer].compactMap { $0?.closed(.raisedAgain(as: raised), at: time) }
      return ChangeOfFindings(
        [try point.finding(raised, at: time, again: old)] + closed,
        message: "\(kindOfFeedback): \(raised) raised by \(checkout.name), which was \(id)")
    }
    try standing.refuseOnesNotSeen(by: asked)
    return ChangeOfFindings(
      [try point.finding(raised, at: time, again: nil)],
      message: "\(kindOfFeedback): \(raised) raised by \(checkout.name)")
  }
  guard let pushed else { return }
  say(
    .passed(
      "one-gate review: raised \(raised), pushed to \(origin) as \(pushed): the sessions of \(asked.library) are shown it "
        + "before the points of reviews (\(seconds(since: began))s)"))
}

/// The point that `asked` and `text` say, refused with all that is wrong of the two and of the places they name.
private func pointToRaise(
  _ asked: WordsOfARaise, _ text: String, from checkout: ReviewedCheckout
) throws -> PointToRaise {
  func refusal(_ wrong: [String]) -> Refused {
    Refused("nothing raised: \(wrong.joined(separator: "\n"))")
  }
  // a review's points have a key masked, as nobody can ask the reviewer; here its writer takes it out
  let keys =
    keysOfServices(in: asked.title.utf8).map { "the title holds \($0.kind)" }
    + keysByLine(in: text).map { "line \($0.line) of the text holds \($0.kind)" }
  guard keys.isEmpty else {
    throw refusal(
      keys.map {
        "\($0), which would be pushed to the findings: write in its place what it is a key of"
      })
  }
  var wrong: [String] = []
  guard let read = RaisedText(text, wrong: &wrong) else {
    throw refusal(wrong + ["The whole text is these six parts:\n\(PartOfARaisedText.form)"])
  }
  guard
    let head = try commitNamed(
      "HEAD", whichTells: "nothing raised: the commit that is checked out", in: checkout.root)
  else {
    throw refusal([
      "\(checkout.root) has no commit yet, by which the places are found: commit first"
    ])
  }
  wrong = try (read.places + read.around).compactMap { try $0.whyNotCommitted(in: checkout.root) }
  guard wrong.isEmpty else { throw refusal(wrong) }
  func joined(_ places: [PlaceInAFile]) -> String {
    places.map(\.description).joined(separator: ", ")
  }
  return PointToRaise(
    library: asked.library, title: asked.title, text: read,
    raiser: RaiserOfAPoint(
      name: checkout.name, commit: head, places: joined(read.places),
      around: read.around.isEmpty ? nowhere : joined(read.around)))
}

/// Refuses an address at which git finds no repository, or one whose findings would not be filed as `library`. No refusal
/// shows a password of the address.
private func refuseUnlessThere(_ address: String, named library: String) throws {
  let shown = withoutAPassword(address)
  guard nameOfARepository(at: address) == library else {
    throw Refused(
      "nothing raised: the findings of \(shown) are filed by the last part of it, which is not \(library): give the name "
        + "and the address of one repository")
  }
  let (end, log) = try attemptInOneLog(
    git(["ls-remote", "--heads", "--", address]),
    environment: .ofThisProcess(adding: askingNobody),
    stoppingAfter: networkBound)
  guard end == .exited(0) else {
    // git, and the ssh it starts, may print the address or a part of it in any form
    let said =
      shown == address
      ? why(log)
      : "git's own words are left out, as they may hold the password of the address: run git ls-remote --heads with it to "
        + "read them"
    throw Refused(
      "nothing raised: whether there is a repository at \(shown) is not known, as git ls-remote ended with "
        + "\(end.whatHappened): \(said); give the address that git clone takes: a path, or one of file, http, https, ssh or git, as "
        + "which git@host:path is ssh")
  }
}

/// The environment of a git that asks an origin of another repository, by an address that anybody may have written. It asks
/// nobody for a name or a password, for which a session would wait. It takes no address by which git starts another
/// program (`<x>::…`, `fd::`, `ext::`), and this variable alone holds that whatever the user's settings say, in the later
/// fetches of a clone too.
var askingNobody: [String: String] {
  ["GIT_TERMINAL_PROMPT": "0", "GIT_ALLOW_PROTOCOL": "file:http:https:ssh:git"]
}

extension FindingsClone {
  /// The ids of all points that the users of `library` raised, open or closed, the one that came last first: by the history of
  /// the findings, as each machine writes the time of its own clock, and one that is pushed later may name an earlier time.
  func feedbackAsItCame(for library: String) throws -> [String] {
    let added = try answer(
      git([
        "-C", clone, "log", "--format=", "--name-only", "--no-renames", "--diff-filter=A", "HEAD",
        "--", "\(library)/\(kindOfFeedback)-*.md",
      ]))
    var seen: Set<String> = []
    return added.split(separator: "\n").map { String($0.dropLast(3)) }.filter {
      seen.insert($0).inserted
    }
  }

  /// An id that begins with `prefix`, goes on with the time and is no finding's yet, nor one of `taken`.
  func freeId(_ prefix: String, besides taken: Set<String> = []) throws -> String {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = TimeZone(secondsFromGMT: 0)
    format.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
    let id = "\(prefix)-\(format.string(from: Date()))"
    var (free, number) = (id, 1)
    while try taken.contains(free) || finding(free) != nil {
      number += 1
      free = "\(id)-\(number)"
    }
    return free
  }

  /// The repositories that have a folder here.
  func repositories() throws -> [String] {
    try names(inFolder: clone).filter { isAName($0) && isFolder("\(clone)/\($0)") }.sorted()
  }

  fileprivate func refuseUnlessKnown(_ library: String) throws {
    let known = try repositories()
    guard !known.contains(library) else { return }
    throw Refused(
      "nothing raised: the findings know no repository \(library), but "
        + "\(known.isEmpty ? "none at all" : known.joined(separator: ", ")): give one of these, or, for one that nothing was "
        + "raised of yet, add \(WordsOfARaise.newRepository) <the address of its origin>")
  }

  /// The open point `id`, refused where `raiser` cannot be added to it.
  fileprivate func toAddTo(_ id: String, raisedBy raiser: String) throws -> Finding {
    let another = "raise it as a point of its own, without \(WordsOfARaise.sameAs)"
    guard let finding = try finding(id), finding["kind"] == kindOfFeedback else {
      throw Refused(
        "nothing raised: \(id) is no point that a user of the repository raised, in \(origin) at \(tip): \(another)"
      )
    }
    guard finding.isOpen else {
      throw Refused(
        "nothing raised: \(id) was closed as \(finding["outcome"] ?? "no outcome") at "
          + "\(finding["closed"] ?? "a time not written"): \(another)")
    }
    guard !finding.raisers.contains(where: { $0.name == raiser }) else {
      throw Refused(
        "nothing raised: \(raiser) is a raiser of \(id) already: where there is more to say than stands there, \(another)"
      )
    }
    return finding
  }

  /// The id of the point by which `raiser` raised the point `id` again, nil where it did not: by the point that names it, as an
  /// answer that its project had closed takes no mark of it.
  func raisedAgain(_ id: String, by raiser: String) throws -> String? {
    try of(idOfAFinding(id).repository, named: kindOfFeedback).first { other in
      other["again"] == id && other.raisers.contains { $0.name == raiser }
    }?.id
  }

  /// The closed point `id`, which `raiser` raises again, and the answer to it that is open in the raiser's list, nil where it closed
  /// that itself or an older OneGate wrote none.
  fileprivate func toRaiseAgain(_ id: String, by raiser: String) throws -> (
    point: Finding, answer: Finding?
  ) {
    let new = "raise it as a new point, without \(WordsOfARaise.again)"
    guard let point = try finding(id), point.raisers.contains(where: { $0.name == raiser }) else {
      throw Refused(
        "nothing raised: \(id) is no point that \(raiser) raised, in \(origin) at \(tip): \(new)")
    }
    guard !point.isOpen else {
      throw Refused(
        "nothing raised: \(id) is open still, so nothing was answered to it yet: wait for the answer, which comes into the "
          + "list of \(raiser)")
    }
    if let again = try raisedAgain(id, by: raiser) {
      throw Refused("nothing raised: \(id) was \(raisedAgainOutcome)\(again) already: \(new)")
    }
    let answer = try answerGiven(to: id, of: raiser)
    return (point, answer?.isOpen == true ? answer : nil)
  }

  /// Refuses a new point while the library has open ones of its users that the caller was not shown, as one may be the same: all of
  /// them where none was, and those that came after the one it names.
  fileprivate func refuseOnesNotSeen(by asked: WordsOfARaise) throws {
    let came = try feedbackAsItCame(for: asked.library)
    let findings = try of(asked.library).filter(\.isOpen)
    let points = findings.filter { $0["kind"] == kindOfFeedback }
    let seen: Set<String>
    if case .after(let id) = asked.how {
      guard let at = came.firstIndex(of: id) else {
        throw Refused(
          "nothing raised: \(id) is no point that a user of \(asked.library) raised, in \(origin) at \(tip): run the command "
            + "without \(WordsOfARaise.after), which shows them")
      }
      seen = Set(came[at...])
    } else {
      seen = []
    }
    let place = Dictionary(uniqueKeysWithValues: came.enumerated().map { ($1, $0) })
    let toSee = points.filter { !seen.contains($0.id) }
      .sorted { (place[$0.id] ?? -1, $0.id) < (place[$1.id] ?? -1, $1.id) }
    guard let last = toSee.first else { return }
    let lines = toSee.map { point in
      (["- \(point.id) (\(saidOf(point))): \(point.title)"]
        + point.raisers.map { "  Where, in \($0.name): \($0.places)" }).joined(separator: "\n")
    }
    let ofReviews = findings.count - points.count
    let others =
      ofReviews == 0
      ? ""
      : "\nBeside them \(asked.library) has \(ofReviews) open finding\(ofReviews == 1 ? "" : "s") of reviews: one-gate review "
        + "findings lists them in a checkout of it."
    throw Refused(
      """
      nothing raised yet: users of \(asked.library) raised \(toSee.count) point\(toSee.count == 1 ? "" : "s")\
      \(seen.isEmpty ? "" : " more since \(came.first { seen.contains($0) } ?? "")") that \(toSee.count == 1 ? "is" : "are") \
      open, the last one first, each the file \(clone)/<id>.md:
      \(lines.joined(separator: "\n"))
      Where one of them is this point, add this project to it: \(asked.command(WordsOfARaise.sameAs, "<its id>"))
      Where none is, raise it as a new one: \(asked.command(WordsOfARaise.after, last.id))\(others)
      """)
  }
}
