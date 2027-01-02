import Foundation

/// A part of a path while a reviewer has its turn of it.
struct PartUnderReview {
  let read: PathBeingRead
  let part: OpenPart
  let clone: String
  let repository: String
  let reviewer: Reviewer
  let agent: Agent
  let closed: ClosedHosts?
  /// The titles of the points that earlier turns of the part raised.
  let raised: [String]
  /// The file its answer is kept in, and after it what a turn that was cut short left unread.
  let answer: String

  var words: String { read.words(of: part.part) }
}

extension PathBeingRead {
  /// `part 3 of 12 of port/ at 1234567890ab`, or `part 3 of 12 of the baseline at 1234567890ab`
  fileprivate func words(of part: RangePart) -> String {
    "part \(part.index) of \(part.of) of \(called) at \(commit.prefix(12))"
  }
}

/// How a turn of a part ended, and what of it its findings are written from.
struct PartAnswered {
  var end: PartEnd
  var given = FoundAnswer(points: [], leftOut: [])
  /// Why it failed, in full, which is said to whoever runs the command: the note is on origin, which may be public.
  var failure = ""
}

/// How `files.txt` beside the copy of a part, `files-to-review.txt` beside that of a range and a reviewer name a file: by
/// its path, or as a JSON string where a line cannot hold that.
func nameOnALine(_ file: String) throws -> String {
  if PathNotReviewed.fitsALine(file) { return file }
  let encoder = JSONEncoder()
  encoder.outputFormatting = .withoutEscapingSlashes
  return String(decoding: try encoder.encode(file), as: UTF8.self)
}

/// What a prompt says of the commits that changed the files of a part while nobody reviewed them.
private func saidOf(_ passedOver: CommitsPassedOver, in layout: ReviewSandboxLayout) -> String {
  let count = passedOver.commits.count
  let changes =
    count == 0
    ? "The notes of the reviews name no commit that changed these files while nobody reviewed them."
    : "\(layout.part)/commits holds what changed these files while nobody reviewed them, a <n>-<commit>.patch for each of "
      + "\(count) commit\(count == 1 ? "" : "s") with its message, the oldest first: they say how the files came "
      + "to be as they are."
      + (passedOver.leavesOutOlder
        ? " Those are the newest: older ones changed these files too, and are in no patch." : "")
  if passedOver.notKnownBefore.isEmpty { return changes }
  return changes
    + " What was reviewed before \(passedOver.notKnownBefore.map { String($0.prefix(12)) }.joined(separator: ", ")) "
    + "the notes do not say, so these files may hold changes from before it that nobody reviewed and that are in no patch."
}

/// The prompt of a part: the machine's words for a range, then what the part is, what is given of it, and how to answer.
/// `passedOver` is nil of a baseline, which has none.
func partPrompt(
  own: String, _ review: PartUnderReview, _ passedOver: CommitsPassedOver?,
  layout: ReviewSandboxLayout, on system: GateSystem = .current, bound: Int
) throws -> String {
  let (read, part) = (review.read, review.part)
  func counted(_ count: Int, _ thing: String) -> String {
    "\(count) \(thing)\(count == 1 ? "" : "s")"
  }
  let isWhole = part.files.count == read.parts[part.part.index - 1].count
  let what: String
  let others: String
  let changes: String
  if let passedOver {
    what =
      "Its path \(read.path) was reviewed by nobody while \"\(DescriptionKey.notReviewed.rawValue)\" of \(descriptionFile) "
      + "named it. It is reviewed again, and so it is read whole, once, as it stands at \(read.commit), in "
      + "\(counted(read.parts.count, "part"))."
    others =
      "each of which an earlier turn read or an entry names again, or a read of the whole repository has"
    changes = " " + saidOf(passedOver, in: layout)
  } else {
    what =
      "The daily reviews read each commit that lands, and what stood before the first of them was read by nobody. So the "
      + "whole repository is read once, as it stands at \(read.commit), in \(counted(read.parts.count, "part"))."
    others =
      "each of which an earlier turn read, or is left out of this read, as one that is no text or is made by a program"
    changes = ""
  }
  let again =
    isWhole ? "" : " The part holds other files too, \(others): they are not yours."
  let raised =
    review.raised.isEmpty
    ? ""
    : " \(layout.part)/raised.txt holds the titles of the points that earlier turns raised of the part: raise none of them "
      + "again."
  return own.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + """
    The repository is \(review.repository), and what you review is no range of its commits. \(what) Yours \
    is part \(part.part.index): \(counted(part.files.count, "file")), which \(layout.part)/files.txt lists, a path a \
    line.\(again) What is said above of a range's commits holds of these files. Your working folder, \
    \(layout.repository), is the whole tree of that commit; the paths that may hold secrets are left \
    out (\(leftOutOfAReview.joined(separator: " "))).\(changes)\(raised)

    Read each file of the list from its first line to its last. A tool that prints a file may cut it short and say so in \
    a line alone: look at how many lines a file has, and go on until you have had them all. Then raise what is wrong in \
    them as they stand. A file that is no text is read once you have looked at what it is.

    \(try howToReviewInACopy(
      of: read.commit, in: review.clone, layout: layout, on: system, closed: review.closed, bound: bound))

    The last lines of your answer say what you did not read: a line `Not read: <path>`, by its path as the list has it, \
    for each file of the list that you did not read from its first line to its last, or the one line `Not read: none`. \
    A file named so is given to a reviewer again, which costs little; one that was not read and is not named is read by \
    nobody. After them the very last line is `Points raised: <n>`, the number of point files you wrote (0 for nothing \
    found).
    """
}

/// Those of `files` that an answer whose last line is `Points raised: <n>` says were not read, by the lines `Not read:`
/// before that: a folder stands for each file in it. nil where it has no such line, or one that names none of `files`, as then
/// what was read is not known. `repositoryPath` is where the reviewer had its copy of `repository`.
func filesNotRead(
  _ answer: String, of files: [String], repository: String, repositoryPath: String? = nil
) throws -> [String]? {
  let lines = answer.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }.dropLast()
  let names = lines.reversed().map { $0.wholeMatch(of: /\s*Not read:\s*(.*\S)\s*/)?.output.1 }
    .prefix { $0 != nil }.compactMap { $0 }
  guard !names.isEmpty else { return nil }
  let named = try files.map { (file: $0, name: try nameOnALine($0)) }
  var unread: Set<String> = []
  for given in names where given != "none" {
    var name = given
    if name.count > 1, name.hasPrefix("`"), name.hasSuffix("`") {
      name = name.dropFirst().dropLast()
    }
    name = withoutSandboxRepositoryPrefix(name, repository: repository, at: repositoryPath)
    if name.hasPrefix("./") { name = name.dropFirst(2) }
    let folder = name.hasSuffix("/") ? String(name) : "\(name)/"
    let meant = named.filter { $0.name == name || $0.file.hasPrefix(folder) }
    guard !meant.isEmpty else { return nil }
    unread.formUnion(meant.map(\.file))
  }
  return files.filter(unread.contains)
}

extension PartUnderReview {
  /// The reviewer run on the part. Any error but a signal's and `NotSignedIn` is the turn's failure, and one from the reviewer's start on
  /// leaves each file unread. The points of a turn that was cut short are kept, each that can be read.
  func answered(
    shown: [String], home: String, folder: String, bound: Int, say: (Line) -> Void
  ) throws -> PartAnswered {
    let found = "\(folder)/found"
    let values = agent.values()
    var hasRun = false
    do {
      let layout = ReviewSandboxLayout(of: repository, in: try folderInSandbox(folder))
      // in a folder of its own, as a repository may have the name of a folder beside it, found or part
      let copy = "\(folder)/repository/\(repository)"
      let beside = "\(folder)/part"
      for made in [found, beside] {
        try FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true)
      }
      try commitTheTree(of: read.commit, in: clone, into: copy)
      var given = ["files.txt": try part.files.map(nameOnALine)]
      if !raised.isEmpty { given["raised.txt"] = raised }
      for (name, lines) in given {
        try Data((lines.joined(separator: "\n") + "\n").utf8)
          .write(to: URL(fileURLWithPath: "\(beside)/\(name)"))
      }
      let passedOver =
        read.onlyBy == nil ? try CommitsPassedOver(of: part.files, in: read, in: clone) : nil
      if let passedOver {
        say(
          .passed(
            "one-gate review: \(passedOver.commits.count) commits passed over changed those files"
              + (passedOver.leavesOutOlder ? ", and older ones that are left out" : "")))
        if !passedOver.commits.isEmpty {
          try writePatches(
            of: passedOver.commits, in: clone, into: "\(beside)/commits", ofPathsAsWritten: true,
            words: ["--"] + part.files)
        }
      }
      let prompt = try partPrompt(
        own: try textOfAll(ofFile: agent.rangePrompt), self, passedOver, layout: layout,
        bound: bound)
      let ran = try runReviewer(
        reviewer.name, as: agent, prompt: prompt, shown: shown, closed: closed,
        mounts: [
          Mount(on: copy, at: layout.repository, readOnly: false),
          Mount(on: found, at: layout.found, readOnly: false),
          Mount(on: beside, at: layout.part, readOnly: true),
        ], workdir: layout.repository, pointsAre: .files, bound: bound, home: home, folder: folder,
        say: say)
      hasRun = true
      var answerNotKept = try whyNotKept(ran.kept, in: answer)
      // so that a turn that failed keeps the points it had written
      func cutShort(_ end: PartEnd, _ failure: String) throws -> PartAnswered {
        PartAnswered(
          end: end,
          given: try foundAnswer(
            in: found, takingProofsTo: proofsTaken(in: folder), raised: nil,
            withoutValuesOf: values
          ).leavingOut(answerNotKept),
          failure: failure)
      }
      func failed(_ why: String, unread: [String], keeping kept: String? = nil) throws
        -> PartAnswered
      {
        let names = try unread.map(nameOnALine).joined(separator: "\n")
        answerNotKept = try whyNotKept(
          "\(kept ?? ran.kept)\n\nThe files of the part that this turn is taken to have left unread:\n\(names)\n",
          in: answer)
        return try cutShort(.failed(at: timestamp(), why: why, unread: unread), why)
      }
      switch ran.end {
      case .quotaSpent:
        return try cutShort(.quotaSpent(at: timestamp()), "\(reviewer.name)'s quota is spent")
      case .failed(let why): return try failed(why, unread: part.files)
      case .points(let count):
        guard
          let unread = try filesNotRead(
            ran.kept, of: part.files, repository: repository, repositoryPath: layout.repository)
        else {
          return try failed(
            "its answer has no line that says which files of the part it did not read, or one that names none of them",
            unread: part.files)
        }
        guard unread.isEmpty else {
          return try failed(
            "it did not read \(unread.count) of the \(part.files.count) files it was given",
            unread: unread)
        }
        if let answerNotKept { throw Refused(answerNotKept) }
        do {
          return PartAnswered(
            end: .points(count),
            given: try foundAnswer(
              in: found, takingProofsTo: proofsTaken(in: folder), raised: count,
              withoutValuesOf: values))
        } catch let error as Refused {
          // what it says of its points is wrong, so what it says of the files is not taken either
          let why = said(of: error, withoutValuesOf: values)
          return try failed(
            "what it wrote in found/ is not what its last line says", unread: part.files,
            keeping: ran.keptOfAFailure
          ).because(why)
        }
      }
    } catch {
      try refuseIfInterrupted()
      if error is NotSignedIn { throw error }
      return failed(as: error, hasRun: hasRun || error is EndedUnread)
    }
  }

  /// The turn's failure by an error of OneGate's own, or by what the reviewer wrote that is kept nowhere.
  func failed(as error: any Error, hasRun: Bool) -> PartAnswered {
    PartAnswered(
      end: .failed(
        at: timestamp(),
        why: "OneGate could not run it, read its answer or write its points, as its run says",
        unread: hasRun ? part.files : nil),
      failure: said(of: error, withoutValuesOf: agent.values()))
  }

  /// The points of a turn as findings with their proofs, numbered after those that `standing` holds of the repository's.
  private func change(
    of answered: PartAnswered, line: String, raised: String, folder: String,
    over standing: [Finding]
  ) throws -> ChangeOfFindings {
    let prefix = prefixOfPartFindings(repository, at: read.commit, by: reviewer.name)
    let before = standing.compactMap { finding in
      finding.id.hasPrefix(prefix) ? Int(finding.id.dropFirst(prefix.count)) : nil
    }.max()
    var made: [Finding] = []
    var proofs: [(from: String, to: String)] = []
    for (index, point) in answered.given.points.enumerated() {
      let id = "\(prefix)\((before ?? 0) + index + 1)"
      made.append(
        try finding(id, of: point, line: line, raised: raised, leftOut: answered.given.leftOut))
      proofs += point.proofs.map {
        (from: "\(proofsTaken(in: folder))/\(point.number)/\($0)", to: "\(id)/\($0)")
      }
    }
    return ChangeOfFindings(
      made, proofs: proofs, message: "\(repository) \(words) by \(reviewer.name)")
  }

  /// What the turn has to write and its `line`, kept on this machine, so that neither the fetch nor the push of the
  /// findings has to succeed first. Its points are numbered from 1 there, and get free numbers as they are sent.
  func keep(
    _ answered: PartAnswered, line: String, raised: String, folder: String, say: (Line) -> Void
  ) -> KeptReview? {
    keptIfItCanBe(say: say) {
      try KeptReview.keep(
        in: KeptReview.folder(ofTheReviewAnsweredIn: answer), repository: repository,
        reviewer: reviewer.name, commit: read.commit, lines: [line],
        change: try change(of: answered, line: line, raised: raised, folder: folder, over: []))
    }
  }

  /// The points of a turn written as findings with their proofs, in one commit pushed, each with `line`, the turn's own,
  /// by which a run that ended before it noted that is completed; none where there is no point. Given is whether they, and
  /// the line after them, may be written, which is asked anew for each push.
  func writeFindings(
    of answered: PartAnswered, line: String, raised: String, findings: String, home: String,
    folder: String, mend: String, where mayBeWritten: () throws -> Bool, say: (Line) -> Void
  ) throws -> Bool {
    guard !answered.given.points.isEmpty else {
      for left in answered.given.leftOut { say(.passed("one-gate review: left out: \(left)")) }
      return try mayBeWritten()
    }
    var isLeft = false
    var isFetched = false
    var said: [String] = []
    let pushed = try changeFindings(
      at: findings, home: home,
      nothing: "the turn's findings were not written; its answer is \(answer)", mend: mend,
      say: say,
      before: {
        isLeft = try !mayBeWritten()
        if !isLeft {
          try fetchReviewNotes(repository: clone, bound: networkBound, say: say)
          isFetched = true
        }
        return !isLeft
      },
      { standing in
        let held = try standing.of(repository)
        var change = try change(
          of: answered, line: line, raised: raised, folder: folder, over: held)
        if isFetched {
          (change, said) = try withTheFailuresRead(
            change, over: held, by: { try WhereRangesBegin(in: clone, for: $0) }, at: raised)
        }
        return change
      })
    if let pushed {
      for line in said { say(.passed("one-gate review: \(line)")) }
      say(
        .passed(
          "one-gate review: \(answered.given.points.count) findings written to \(findings) as \(pushed)"
        ))
    }
    return !isLeft
  }

  /// The finding `id` of a point of the part, which was read on `system`.
  func finding(
    _ id: String, of point: FoundPoint, line: String, raised: String, leftOut: [String],
    on system: GateSystem = .current
  ) throws -> Finding {
    let proofs =
      point.proofs.isEmpty ? ["None taken."] : point.proofs.map { "- `\(id)/\($0)`" }
    let machine = shortHostName()
    let what =
      read.onlyBy == nil
      ? "`\(read.path)` of \(repository), which is read whole as it stood at \(read.commit), where it was reviewed again"
      : "\(repository), which was read whole, once, as it stood at \(read.commit)"
    let file = """
      ---
      state: open
      kind: path
      repository: \(repository)
      reviewer: \(reviewer.name)
      model: \(reviewer.model)
      reviewed: \(read.path) at \(read.commit)
      part: \(part.part.index) of \(part.part.of)
      note: \(line)
      machine: \(machine)
      system: \(system.reviewName)
      raised: \(raised)
      ---
      # \(point.title)

      A point of the review by \(reviewer.name) (\(reviewer.model)) of \(what): of part \(part.part.index) of \(part.part.of), \
      given the whole tree of that commit. The whole answer is on \(machine) at `\(answer)`.

      **The reviewer could build and run tests, and the point says what it ran, or that it ran nothing. Check it in the \
      code or by a test before anything else.**

      ## The point

      \(point.text)

      ## Its proof

      \((proofs + leftOut.map { "Left out of the answer: \($0)." }).joined(separator: "\n"))

      \(howToHandleAPoint(id, before: nil))

      """
    return try findingWritten(id, file)
  }
}

extension PartAnswered {
  /// With `failure` as what is said of why it failed.
  fileprivate func because(_ failure: String) -> PartAnswered {
    var made = self
    made.failure = failure
    return made
  }
}

/// The name of the file that keeps the answer of one turn of a part. The path is not in it, as it may be longer than a
/// file's name.
func nameOfATurnsAnswer(_ part: RangePart, at commit: String, by reviewer: String) -> String {
  nameOfAnAnswer("\(commit)-read-\(part.index)-of-\(part.of)", by: reviewer)
}

/// The name of the file that keeps the answer of one review of a range that ends at `tip`.
func nameOfARangesAnswer(endingAt tip: String, by reviewer: String) -> String {
  nameOfAnAnswer("\(tip)-range", by: reviewer)
}

/// Another at each call, as the findings of each review name their own: the time says which review it was, and the last word
/// tells two of one second apart.
private func nameOfAnAnswer(_ reviewed: String, by reviewer: String) -> String {
  "\(reviewed)-\(timestamp())-\(reviewer)-\(UUID().uuidString.prefix(8).lowercased()).txt"
}

/// What the id of each finding of a path read at `commit` begins with, a number after it that goes on through the paths and
/// parts read there.
private func prefixOfPartFindings(_ repository: String, at commit: String, by reviewer: String)
  -> String
{
  "\(repository)/read-\(commit.prefix(12))-\(reviewer)-"
}

/// What became of a clone's part that a reviewer was given its turn for.
struct PartTurn: Equatable {
  /// `part 3 of 12 of port/ at 1234567890ab`
  let words: String
  let end: PartEnd
  /// Why it failed, in full.
  let failure: String
  /// Whether the part is given no other turn until someone asks.
  let isGivenUp: Bool

  var endOfTheTurn: EndOfATurn {
    switch end {
    case .points: .done
    case .quotaSpent: .quotaSpent
    case .failed: .failed
    }
  }
}

/// The next open part of a path of `clone` read by `reviewer`, under the lock of the repository's reviews for `system`, as
/// `reviewRange` reviews a range: its points written as findings first, then its line noted on the commit the path is read
/// at. One that a spent quota ended before it had written a point is noted nowhere, as a range is not. Which part is next is
/// looked for once the lock is held (`partDueLongest`); nil where none is, which is said. A part whose files were left
/// unread by a `turnsOfAPart`th turn is told to the repository's session. How far it came is told to `reaches`. Of a part
/// that is named origin's notes are fetched again just before anything is written, as `reviewRange` does with a range: nil
/// where another machine noted a turn of it by then.
func readNextPart(
  of clone: String, by reviewer: Reviewer, as agent: Agent, shown: [String], findings: String,
  home: String, _ asked: PartsAsked, for system: GateSystem, bound: Int = rangeReviewBound,
  reaches: (StageOfATurn) -> Void = { _ in }, say: (Line) -> Void
) throws -> PartTurn? {
  let began = ContinuousClock.now
  let repository = try reviewedName(of: clone)
  return try inTurn(.rangesAndParts(system), of: repository, home: home, say: say) {
    try fetchForReviews(clone, say: say)
    // where no part is named, how far the note of such a turn came says nothing of the turn that is had after it
    let stood = try noteTheTurnsThatStand(
      of: clone, repository, by: reviewer, as: agent, findings: findings, home: home, asked,
      reaches: { if asked.isOfOne { reaches($0) } }, say: say)
    let reads = try pathsBeingRead(in: clone).reads
    guard let (read, part) = partDueLongest(reads, asked, for: reviewer) else {
      if asked.isOfOne, let stood {
        say(
          .passed(
            "one-gate review: nothing is read, as the turn whose findings stood is that of \(stood.words)"
          ))
        return stood
      }
      sayNoPart(
        of: clone,
        as: try whyNoTurn(reads, asked, for: reviewer.name, in: clone),
        say: say)
      return nil
    }
    let before = Set(try linesNoted(in: clone))
    /// What the turn has to write, kept until origin has it: said as the run leaves it, where it did not get there.
    var kept: KeptReview?
    defer { kept?.saysWhereItStays(say: say) }
    /// Whether what came of the turn may be written, as `reviewRange` asks it of a range: not of a part that was named, where
    /// another machine noted a turn of it since then or it is open no more, which is said.
    func mayBeWritten() throws -> Bool {
      if case .named(let named) = asked {
        let (new, isOpen) = try lookingAgain {
          try fetchReviewNotes(repository: clone, bound: networkBound, say: say)
          let new = try linesNoted(in: clone).first { line in
            !before.contains(line) && PartLine(line).map(named.isOf) ?? false
          }
          let reads = try pathsBeingRead(in: clone).reads
          return (new, partDueLongest(reads, asked, for: reviewer) != nil)
        }
        if new != nil || !isOpen {
          say(
            .passed(
              "one-gate review: nothing of the turn is written, as it is to be made no longer: "
                + (new.map { "another machine noted it meanwhile: \($0)" }
                  ?? "the part is not open any more")))
          kept?.remove(say: say)
          return false
        }
      }
      reaches(.writing(isOfAReviewer: true))
      return true
    }
    let raised = try withFindings(at: findings, home: home, say: say) { findings in
      try findings.of(repository).filter {
        $0["kind"] == "path"
          && $0["reviewed"] == "\(read.path) at \(read.commit)"
          && $0["part"] == "\(part.part.index) of \(part.part.of)"
      }.map(\.title)
    }
    let review = PartUnderReview(
      read: read, part: part, clone: clone, repository: repository, reviewer: reviewer,
      agent: agent, closed: try closedHosts(of: clone, to: reviewer, say: say), raised: raised,
      answer:
        "\(home)/\(reviewsFolderInHome)/\(repository)/"
        + nameOfATurnsAnswer(part.part, at: read.commit, by: reviewer.name))
    say(
      .passed(
        "one-gate review: \(review.words) of \(repository), \(part.files.count) files, by \(reviewer.name) "
          + "(\(reviewer.model))"))
    try removeWhatEndedReviewsLeft(home: home, say: say)
    func line(of answered: PartAnswered) throws -> String {
      try PartLine.written(
        reviewer, part.part, of: read.path, at: read.commit, asked: part.files, end: answered.end)
    }
    let ended: PartAnswered? = try withAReviewsFolder(home: home, say: say) { folder in
      reaches(.reviewing)
      let answered = try review.answered(
        shown: shown, home: home, folder: folder, bound: bound, say: say)
      if case .quotaSpent = answered.end, answered.given.points.isEmpty { return answered }
      let raised = timestamp()
      kept = review.keep(
        answered, line: try line(of: answered), raised: raised, folder: folder, say: say)
      do {
        let isWritten = try review.writeFindings(
          of: answered, line: try line(of: answered), raised: raised, findings: findings,
          home: home, folder: folder,
          mend: kept == nil
            ? "run the same command again" : KeptReview.sentWhereOneStands(in: repository),
          where: mayBeWritten, say: say)
        return isWritten ? answered : nil
      } catch {
        try refuseIfInterrupted()
        if error is PushOfNoKnownEnd { throw error }
        // with none of its points kept, the part is read again as it was
        return try mayBeWritten() ? review.failed(as: error, hasRun: false) : nil
      }
    }
    guard let answered = ended else { return nil }
    if case .quotaSpent = answered.end {
      let hasPoints = !answered.given.points.isEmpty
      say(
        .passed(
          "one-gate review: \(reviewer.name)'s quota is spent, so \(review.words) of \(repository) is not read to its "
            + "end, and it is due as it was: the next run tries it again; "
            + (hasPoints
              ? "the \(answered.given.points.count) points it had written by then are kept"
              : "nothing is noted, and the answer is \(review.answer) (\(seconds(since: began))s)"))
      )
      if !hasPoints {
        return PartTurn(
          words: review.words, end: answered.end, failure: answered.failure, isGivenUp: false)
      }
    }
    var unread: [String]?
    if case .failed(_, _, let files) = answered.end { unread = files }
    try note(
      try line(of: answered), of: part, in: read, leaving: unread, clone: clone, repository,
      by: reviewer, as: agent, answer: review.answer,
      again: asked.command(of: reviewer), kept: kept, reaches: reaches, say: say)
    say(
      .passed("one-gate review: the answer is \(review.answer) (\(seconds(since: began))s)"))
    // of a part that was named, its end is all that is asked for, but that a baseline is finished is said by whatever ended it
    if !asked.isOfOne || read.onlyBy != nil {
      try sayWhatIsLeft(
        of: read, in: clone, by: reviewer, asked, findings: findings, home: home, say: say)
    }
    return PartTurn(
      words: review.words, end: answered.end, failure: answered.failure,
      isGivenUp: unread != nil && part.cutShort + 1 >= turnsOfAPart)
  }
}

func sayNoPart(of clone: String, as why: String? = nil, say: (Line) -> Void) {
  say(
    .passed(
      "one-gate review: \(clone) has no part of a path to be read now\(why.map { ", as \($0)" } ?? "")"
    ))
}

/// Notes `line`, the end of a turn of `part` that left `unread`. Where that turn is the one after which the part is given no
/// other until someone asks, the repository's session is told first: a run that ends between the two has the turn, or its
/// line, again, and so the message, while a line whose message was lost would be told by nobody.
private func note(
  _ line: String, of part: OpenPart, in read: PathBeingRead, leaving unread: [String]?,
  clone: String, _ repository: String, by reviewer: Reviewer, as agent: Agent, answer: String?,
  again: String, kept: KeptReview? = nil,
  reaches: (StageOfATurn) -> Void, say: (Line) -> Void
) throws {
  var notTold: (any Error)?
  if let unread, part.cutShort + 1 == turnsOfAPart {
    do {
      try tell(
        of: unread, of: part.part, in: read, repository, by: reviewer, as: agent, answer: answer,
        say: say)
    } catch { notTold = error }
  }
  try appendNote(
    [line], on: read.commit, of: reviewer, in: clone, again: "\(again) in \(clone)",
    sending: kept?.folder, answer: answer, say: say)
  reaches(.noted)
  // a failure in place of what was found too: sent after it, the turn would have two ends
  kept?.remove(say: say)
  say(.passed("one-gate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line)"))
  if let notTold { throw notTold }
}

extension PartsAsked {
  fileprivate var isOfOne: Bool { if case .named = self { true } else { false } }

  /// Whether a turn that stands with no note is noted: each is, but where one part is named.
  fileprivate func takes(_ turn: PartLine) -> Bool {
    if case .named(let named) = self { named.isOf(turn) } else { true }
  }

  /// What is run again for a turn whose note origin did not take.
  fileprivate func command(of reviewer: Reviewer) -> String {
    guard case .named(let named) = self else { return "one-gate review range" }
    return NamedReview(reviewer: reviewer.name, kind: .part(named)).command
  }
}

/// Notes each turn whose findings stand with no line of it, as a run ended between its two pushes: each finding holds the
/// line. Where one part is named, that one's turns alone, by the notes fetched again once the findings are read. Given is one
/// that finished its part.
private func noteTheTurnsThatStand(
  of clone: String, _ repository: String, by reviewer: Reviewer, as agent: Agent, findings: String,
  home: String,
  _ asked: PartsAsked, reaches: (StageOfATurn) -> Void, say: (Line) -> Void
) throws -> PartTurn? {
  var reads = try pathsBeingRead(in: clone).reads
  guard !reads.isEmpty else { return nil }
  let standing = try withFindings(at: findings, home: home, say: say) { try $0.of(repository) }
  if asked.isOfOne {
    try fetchReviewNotes(repository: clone, bound: networkBound, say: say)
    reads = try pathsBeingRead(in: clone).reads
  }
  let noted = Set(try linesNoted(in: clone))
  var added: Set<String> = []
  var finished: PartTurn?
  for finding in standing where finding["kind"] == "path" && finding["reviewer"] == reviewer.name {
    guard let line = finding["note"], !noted.contains(line), added.insert(line).inserted,
      let turn = PartLine(line), asked.takes(turn),
      let read = reads.first(where: { $0.path == turn.path && $0.commit == turn.commit }),
      let part = read.open.first(where: { $0.part == turn.part })
    else { continue }
    say(
      .passed(
        "one-gate review: the findings of a turn stand with no note of it, as a run ended between its pushes"
      ))
    let unread: [String]? =
      switch turn.end {
      case .failed(_, .files(let files)?): files
      case .failed(_, .all?): part.files
      default: nil
      }
    reaches(.writing(isOfAReviewer: false))
    try note(
      line, of: part, in: read, leaving: unread, clone: clone, repository, by: reviewer, as: agent,
      answer: nil, again: asked.command(of: reviewer), reaches: reaches, say: say)
    if case .points(let count) = turn.end {
      finished = PartTurn(
        words: read.words(of: turn.part),
        end: .points(count), failure: "", isGivenUp: false)
      if read.onlyBy != nil {
        try sayWhatIsLeft(
          of: read, in: clone, by: reviewer, asked, findings: findings, home: home, say: say)
      }
    } else {
      // the part is open, and has another turn
      reaches(.beforeTheReviewer)
    }
  }
  if !added.isEmpty { try fetchForReviews(clone, say: say) }
  return finished
}

/// Says how much of `read` is open once a turn of it is noted, and of a baseline that is finished how many points its turns
/// raised together, each a finding, those too that were closed since. Where that cannot be told it is an error, but of a part that
/// was named, whose review came to its end all the same, a line.
private func sayWhatIsLeft(
  of read: PathBeingRead, in clone: String, by reviewer: Reviewer, _ asked: PartsAsked,
  findings: String, home: String, say: (Line) -> Void
) throws {
  let now: PathBeingRead?
  var points = 0
  do {
    try fetchForReviews(clone, say: say)
    now = try pathsBeingRead(in: clone).reads.first {
      $0.path == read.path && $0.commit == read.commit
    }
    if read.onlyBy != nil, now?.open.isEmpty ?? true {
      let repository = try reviewedName(of: clone)
      points = try withFindings(at: findings, home: home, say: say) { findings in
        try findings.of(repository).count {
          $0["kind"] == "path" && $0["reviewed"] == "\(read.path) at \(read.commit)"
        }
      }
    }
  } catch {
    try refuseIfInterrupted()
    let why =
      "the turn is noted, as said above, and how much of \(read.called) is open is not known, as \(error)"
    guard asked.isOfOne else { throw Refused(why) }
    return say(.passed("one-gate review: \(why)"))
  }
  let short = read.commit.prefix(12)
  if let reviewer = read.onlyBy {
    // where an entry took the parts that are left, no turn is to come either
    if now?.open.isEmpty ?? true {
      say(
        .passed(
          "one-gate review: the baseline of \(reviewer) at \(short) is finished: the repository is read whole as it "
            + "stood there, and its turns raised \(points) point\(points == 1 ? "" : "s") together")
      )
    }
  } else if now == nil {
    say(.passed("one-gate review: \(read.path) is read whole as it stood at \(short)"))
  }
  for line in saidOfTheParts(of: now.map { [$0] } ?? [], for: [reviewer.name]) {
    say(.passed("one-gate review: \(clone): \(line)"))
  }
}

/// Tells the repository's session that `turnsOfAPart` turns of a part left `unread`.
private func tell(
  of unread: [String], of part: RangePart, in read: PathBeingRead, _ repository: String,
  by reviewer: Reviewer, as agent: Agent, answer: String?, say: (Line) -> Void
) throws {
  let names = unread.prefix(filesTold).joined(separator: "\n- ")
  let more = unread.count - filesTold
  let place = answer.map { "the end of \($0) there names each" }
  let message = withoutKeys(
    "Part \(part.index) of \(part.of) of \(read.called) of \(repository), which is read whole as it stood at "
      + "\(read.commit.prefix(12)), had \(turnsOfAPart) turns, the last by \(reviewer.name) (\(reviewer.model)), that each left "
      + "these files unread, so it is given no other until someone asks, from one-gate review on \(shortHostName()):\n\n- \(names)"
      + (more > 0 ? "\n- and \(more) more\(place.map { ": \($0)" } ?? "")" : "")
      + "\n\nLook at why no turn reads them whole, as of a file that is too long or that no one is to read. one-gate review "
      + "range in a checkout whose tip is reviewed gives the open parts a turn each, those given up last; an entry of "
      + "\"not-reviewed\" ends them."
      + (answer.map { " The last answer is \($0) there." } ?? ""))
  let program = try tellTheSession(
    of: repository, message, by: agent, noted: "the turn",
    what: "the files that it did not read",
    mend: .sendingByHand("the names of those files", to: repository))
  say(.passed("one-gate review: the files that no turn read told by \(program)"))
}

/// How many files a message names.
private let filesTold = 20

/// Says, for each path of `paths` read at a commit, how many findings that name files of it were closed as not taken up, as
/// their points stand unweighed in a path that is reviewed again, and how to list them.
func sayPointsNotTakenUp(
  of paths: [(path: String, commit: String)], in clone: String, findings: String, home: String,
  say: (Line) -> Void
) throws {
  guard !paths.isEmpty else { return }
  let repository = try reviewedName(of: clone)
  let closed = try withFindings(at: findings, home: home, say: say) { findings in
    try findings.of(repository).filter {
      !$0.isOpen && $0["outcome"] == notTakenUp && !$0.isBetweenRepositories
    }
  }
  guard !closed.isEmpty else { return }
  for (path, commit) in paths {
    let tree = try FilesOfATree(of: commit, in: clone)
    let entry = PathNotReviewed(path: path, why: "")
    let count = closed.count { tree.named(by: $0).files.contains(where: entry.holds) }
    guard count > 0 else { continue }
    say(
      .passed(
        "one-gate review: \(path), which is reviewed again, is named by \(count) "
          + "finding\(count == 1 ? " that was" : "s that were") closed as not taken up: one-gate review findings "
          + "\(listsNotTakenUp) in the checkout lists the repository's"))
  }
}
