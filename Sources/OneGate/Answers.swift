import Foundation

/// The kind of a finding by which a library tells a project what became of a point that it raised. It is the project's own to
/// handle, in its own list.
let kindOfAnAnswer = "answer"

/// The fields of an answer's header.
private let fieldOfThePoint = "answers"
private let fieldOfTheOutcome = "answered"
private let fieldOfTheLibrary = "library"
private let fieldOfTheAddress = "library-origin"
private let fieldOfTheWorkaround = "workaround"

extension Finding {
  /// What an answer's header says of the point it answers: nil of any other finding.
  var asAnAnswer: AnswerToAPoint? {
    guard self["kind"] == kindOfAnAnswer, let point = self[fieldOfThePoint],
      let outcome = self[fieldOfTheOutcome], let library = self[fieldOfTheLibrary],
      let address = self[fieldOfTheAddress], let around = self[fieldOfTheWorkaround]
    else { return nil }
    return AnswerToAPoint(
      point: point, outcome: outcome, library: library, address: address, around: around)
  }
}

struct AnswerToAPoint: Equatable {
  /// The id of the library's finding.
  let point: String
  /// As `Closing.outcome` has it.
  let outcome: String
  let library: String
  /// The address of the library's origin, as the checkout that closed the point had it.
  let address: String
  /// Where the project works around the fault, or `nowhere`.
  let around: String

  /// The commit of the library that mends the fault, nil where the library changed nothing.
  var commit: String? {
    let mended = "mended "
    return outcome.hasPrefix(mended) ? String(outcome.dropFirst(mended.count)) : nil
  }

  private var whatIsLeft: String {
    around == nowhere
      ? "no workaround is to be taken away" : "take away the workaround at \(around)"
  }

  /// What the project is to do of it, in one line, by the `version` of the library that holds the commit, nil where none is known.
  func said(in version: String?, theLibraryHasNone: Bool) -> String {
    guard let commit else { return "\(library) closed it as \(outcome), and the file says why" }
    let by = "by \(commit.prefix(12))"
    if let version { return "mended in \(version), \(by): \(whatIsLeft)" }
    return theLibraryHasNone
      ? "mended \(by), and \(library) has no versions: \(whatIsLeft)"
      : "mended \(by), in no version known yet"
  }

  /// The finding `id` of `raiser`, which tells it that the point `title` was closed as `closing` at `time`.
  func finding(
    _ id: String, to raiser: RaiserOfAPoint, title: String, closedAs closing: Closing,
    at time: String
  ) throws -> Finding {
    let work =
      commit == nil
      ? """
      - The work is this project's: \(library) changes nothing for it, and says why above. Decide what becomes of \
      \(around == nowhere ? "the code that met it" : "the workaround at \(around)"), and close this.
      - Where the answer is wrong, raise the point again with what \(library) did not see, in a text of the same form as the \
      first: `one-gate review raise \(library) \(quotedForTheShell(title)) \(WordsOfARaise.again) \(point) < <the text>`. \
      That closes this one too.
      """
      : """
      - The work is this project's: once a version of \(library) holds the commit, which `one-gate review findings` looks for and writes \
      at the end of this, take it, \
      \(around == nowhere ? "see that the fault is gone" : "take away the workaround at \(around)"), and close this.
      """
    return try findingWritten(
      id,
      """
      ---
      state: open
      kind: \(kindOfAnAnswer)
      repository: \(raiser.name)
      \(fieldOfTheLibrary): \(library)
      \(fieldOfTheAddress): \(address)
      \(fieldOfThePoint): \(point)
      \(fieldOfTheOutcome): \(outcome)
      \(fieldOfTheWorkaround): \(around)
      machine: \(shortHostName())
      raised: \(time)
      ---
      # \(title)

      The answer of \(library) to the point `\(point)`, which this project raised at its commit \(raiser.commit). \(library) \
      closed it as \(outcome):

      \(closing.words(of: kindOfFeedback))

      This project's own places, as it gave them then:

      Where: \(raiser.places)
      Worked around: \(raiser.around)

      ## How to handle it

      \(work)
      - Close it: \(closingCommandsOfAnAnswer(id)).

      """)
  }
}

/// How an answer is closed, by the words that close any finding.
private func closingCommandsOfAnAnswer(_ id: String) -> String {
  "`one-gate review close \(id) mended <commit>`, the commit of this checkout that took the workaround away, pushed, or "
    + "`one-gate review close \(id) no-fault \"<why>\"` where nothing was to be taken away, or `one-gate review close \(id) "
    + "not-taken-up \"<why>\"` where the workaround stays"
}

/// The address with no name and password in it, as a clone may be made with a token there and the findings are pushed: of
/// an address with a scheme, all before the last `@` of its host's part. An ssh one keeps a name that holds no password,
/// by which git asks there. One with no scheme (`git@host:owner/heron.git`) has no place for a password.
func withoutAPassword(_ address: String) -> String {
  address.replacing(
    /^(?<scheme>(?:[A-Za-z0-9+.\-]+::)?[A-Za-z][A-Za-z0-9+.\-]*:\/\/)(?<before>[^\/]*)@/
  ) { match in
    let (scheme, before) = (match.output.scheme, match.output.before)
    let isSSH = scheme.lowercased().contains("ssh")
    return isSSH && !before.contains(":") ? "\(scheme)\(before)@" : "\(scheme)"
  }
}

/// What closing a point writes for those who raised it.
struct AnswersOfAClosing {
  var written: [Finding] = []
  /// What is said of each answer that is left as it is.
  var left: [String] = []
}

extension Finding {
  /// What stands after the own words of an answer: each closing that its project made of it, with its time and its words.
  fileprivate var closingsOfAnAnswer: String {
    let text = textWithItsLastClosingDated
    let own =
      text.range(of: "- Close it: \(closingCommandsOfAnAnswer(id)).")?.upperBound ?? text.startIndex
    guard let first = text.range(of: "\n\n## Closed at ", range: own..<text.endIndex) else {
      return ""
    }
    // the version is the closing's before, which this one looks for anew
    return String(text[first.lowerBound...])
      .replacing(/\n\n## Its version\n\nThe fault is [^\n]*/, with: "")
  }
}

extension FindingsClone {
  /// The answer that `project` has to the point `id`, open or closed.
  func answerGiven(to id: String, of project: String) throws -> Finding? {
    try of(project, named: kindOfAnAnswer).first { $0.asAnAnswer?.point == id }
  }

  /// What each project that raised `point` is told, as the library, whose origin is at `address`, closes it as `closing`: one that was
  /// told of an earlier closing has that answer written anew, open again, with each closing of its own still in it. One that
  /// raised the point again, and has no answer to it open, is told nothing, as the point goes on as the new one. An id that is
  /// taken here is added to `taken`.
  func answers(
    to point: Finding, closedAs closing: Closing, by library: String, at address: String,
    _ time: String, besides taken: inout Set<String>
  ) throws -> AnswersOfAClosing {
    var answers = AnswersOfAClosing()
    for raiser in point.raisers {
      let before = try answerGiven(to: point.id, of: raiser.name)
      // an open point was never raised again
      if !point.isOpen, before?.isOpen != true,
        let again = try raisedAgain(point.id, by: raiser.name)
      {
        let left =
          before.map { "\($0.id) was not written anew, as its project" }
          ?? "\(raiser.name) is given no answer, as it"
        answers.left.append("\(left) raised \(point.id) again: the point goes on as \(again)")
        continue
      }
      let id =
        try before?.id
        ?? freeId("\(raiser.name)/\(kindOfAnAnswer)-\(library)", besides: taken)
      taken.insert(id)
      let anew = try AnswerToAPoint(
        point: point.id, outcome: closing.outcome, library: library, address: address,
        around: raiser.around
      ).finding(id, to: raiser, title: point.title, closedAs: closing, at: time)
      let closings = before?.closingsOfAnAnswer ?? ""
      answers.written.append(anew.adding([], changing: { $0 + closings }))
    }
    return answers
  }
}
