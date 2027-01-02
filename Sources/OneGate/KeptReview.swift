import Foundation

/// What a folder's name ends with that keeps a review, and what it ends with while it is written.
private let kept = ".unsent"
private let beingWritten = ".writing"

/// The file of a kept folder that says what is in it, and the folder of it that holds the findings and their proofs, by
/// their paths in the repository of findings.
private let manifestName = "review.json"
private let findingsName = "findings"

/// The number of the form of a kept folder that is written and read, whatever version of OneGate does it: a machine gets a
/// new version within hours, and what was kept before has to be sent all the same. Raised where the folder's form changes.
private let formOfAKeptReview = 1

/// The kinds of the findings that a review raises: a point of a range or of a part of a path, and a failed review. The other
/// kinds are what one repository tells another.
private let kindsThatReviewsRaise = ["range", "path", "failed"]

/// The most findings that a kept folder may name, its points and the failed reviews that it closes: of the points
/// `pointsOfFoundBound` holds too, and a review closes one for each reviewer and commit of its range at the most.
let findingsOfAKeptReviewBound = 1000

/// The most bytes of the file of one kept finding: `proofsBound` of its point's own file, `pathsOfProofsBound` of the proofs
/// that it names and again of what was left out, and a quarter for its header, its range's commits and the words around them.
private let bytesOfAKeptFindingBound = 4 << 20

/// The most bytes of the files of all of them, which are held at once: `textsOfPointsBound`, and what each point's finding
/// says beside the point, which each says anew.
private let bytesOfKeptFindingsBound = 64 << 20

/// The most bytes of a folder's `review.json`: the paths of the proofs, `pathsOfProofsBound` at the most, of which JSON may
/// write six bytes for one, and the ids, the lines and the message beside them.
private let bytesOfAManifestBound = 16 << 20

/// `sum` and `size` together, nil where that is more than `bound`, which `sum` is not. The size is compared with what is left of
/// the bound, as one of nearly the largest Int, added first, would end the program.
func sum(of sum: Int, and size: Int, atMost bound: Int) -> Int? {
  size <= bound - sum ? sum + size : nil
}

/// What a review has to write on origin, kept on this machine until origin has it, so that one whose pushes did not get
/// through is sent by `one-gate review send` and not made anew. It is a folder beside the reviews' answers, written whole and
/// then named.
struct KeptReview {
  /// What of a manifest is read whatever its form.
  private struct Header: Decodable {
    var form: Int
    /// The one that wrote it, for the words of a refusal alone, before which a key is looked for in it.
    var version: String
  }

  private struct Manifest: Codable {
    var form: Int
    var version: String
    var repository: String
    var reviewer: String
    /// The commit whose note gets `lines`: nil where there are none.
    var commit: String?
    var lines: [String]
    /// The ids of the findings, and the paths of the proofs.
    var findings: [String]
    var proofs: [String]
    /// The message of the findings' commit.
    var message: String
    /// What the repository's session is told once the note is there: nil where nothing is.
    var tell: String?

    /// Each text of it that is written on origin or told, or that a refusal names, by what it is.
    var texts: [(what: String, text: String)] {
      [("the name of the repository", repository), ("the name of the reviewer", reviewer)]
        + lines.map { ("a line of the note", $0) } + findings.map { ("the id of a finding", $0) }
        + proofs.map { ("the path of a proof", $0) } + [("the message of the commit", message)]
        + (tell.map { [("what the session is told", $0)] } ?? [])
    }
  }

  let folder: String
  private let manifest: Manifest

  var repository: String { manifest.repository }
  var reviewer: String { manifest.reviewer }
  var commit: String? { manifest.commit }
  var lines: [String] { manifest.lines }
  var tell: String? { manifest.tell }
  var hasFindings: Bool { !manifest.findings.isEmpty }

  /// A folder for what a review whose answer the file `answer` keeps has to write: no two reviews share one, as one that was
  /// not sent holds what a later review of the same range does not.
  static func folder(ofTheReviewAnsweredIn answer: String) -> String {
    (answer.hasSuffix(".txt") ? String(answer.dropLast(4)) : answer) + "-"
      + UUID().uuidString.prefix(8).lowercased() + kept
  }

  /// Whether the last name of a path is one that `folder(ofTheReviewAnsweredIn:)` makes, or that of such a folder while it
  /// is written: any other's folder may end in `.unsent` too.
  static func isNamedAsOne(_ folder: String) -> Bool {
    folder.contains(/[^\/]-[0-9a-f]{8}\.unsent(?:\.writing)?$/)
  }

  /// `change` and `lines`, the note of `commit`, written to `folder`, where nothing stands.
  static func keep(
    in folder: String, repository: String, reviewer: String, commit: String?, lines: [String],
    change: ChangeOfFindings, tell: String? = nil
  ) throws -> KeptReview {
    let manifest = Manifest(
      form: formOfAKeptReview, version: oneGateVersion, repository: repository, reviewer: reviewer,
      commit: commit,
      lines: lines, findings: change.findings.map(\.id), proofs: change.proofs.map(\.to),
      message: change.message, tell: tell)
    let writing = folder + beingWritten
    let files = FileManager.default
    let findings = "\(writing)/\(findingsName)"
    try files.createDirectory(atPath: findings, withIntermediateDirectories: true)
    for finding in change.findings {
      try files.createDirectory(
        atPath: folderHolding("\(findings)/\(finding.id)"), withIntermediateDirectories: true)
      try Data(finding.file.utf8).write(to: URL(fileURLWithPath: "\(findings)/\(finding.id).md"))
    }
    for proof in change.proofs {
      try files.createDirectory(
        atPath: folderHolding("\(findings)/\(proof.to)"), withIntermediateDirectories: true)
      try files.copyItem(atPath: proof.from, toPath: "\(findings)/\(proof.to)")
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(manifest).write(to: URL(fileURLWithPath: "\(writing)/\(manifestName)"))
    try files.moveItem(atPath: writing, toPath: folder)
    return KeptReview(folder: folder, manifest: manifest)
  }

  private init(folder: String, manifest: Manifest) {
    (self.folder, self.manifest) = (folder, manifest)
  }

  /// The review kept in `folder`, refused where its form is not the one that is read or it is not written as that is: nothing of it is a
  /// command, and no path of it leads outside the names of its findings. The refusal says what becomes of the review and of the
  /// folder, which it gives leave to delete only where nothing is lost by that; of what is none of OneGate's by its name, or
  /// does not stand there, it says what to give in its place, and where one of `repository` lies, nil where the caller does
  /// not know the repository.
  init(at folder: String, of repository: String?) throws {
    func refused(_ why: String, _ mend: String) -> Refused {
      Refused("\(folder) is no kept review that can be sent, as \(why); \(mend)")
    }
    func notGiven(_ why: String) -> Refused {
      refused(
        why, "give the folder in which a review was kept, \(Self.whereOneLies(of: repository))")
    }
    let path = "\(folder)/\(manifestName)"
    /// Whether the folder is known to hold points that the session is told, which origin's note does not say were told.
    var holdsPointsToTell = false
    func wrong(_ why: String) -> Refused {
      // any other folder may hold anything, and nobody is told to delete it
      guard Self.isNamedAsOne(folder) else { return notGiven(why) }
      guard !holdsPointsToTell else {
        return refused(
          why,
          "nothing of it is sent, and origin may have the note of that review already, which is not made again then: look "
            + "first whether the session of the repository has the points, which stand in the \"tell\" of \(path), and only "
            + "where it has them, or got them by hand, the folder can be deleted")
      }
      return refused(
        why,
        "nothing of it is sent, the review is made again where its end is not on origin, and the folder can be deleted"
      )
    }
    try Self.refuseWhatIsNot(.typeDirectory, at: folder, called: notGiven)
    guard !folder.hasSuffix(beingWritten) else { throw wrong("it was never written whole") }
    let size = try Self.refuseWhatIsNot(.typeRegular, at: path, called: wrong)
    guard size <= bytesOfAManifestBound else {
      throw wrong("\(path) holds more than the \(bytesOfAManifestBound) bytes that are read of one")
    }
    func decoded<Read: Decodable>(_ type: Read.Type, from data: Data) throws -> Read {
      do { return try JSONDecoder().decode(type, from: data) } catch {
        throw wrong("\(path) cannot be read as one: \(error)")
      }
    }
    // where the system does not give it, the machine is to be mended, and nothing is known of the folder
    let data = try bytes(ofFile: path)
    // before the rest, which another form may write otherwise
    let header = try decoded(Header.self, from: data)
    if let key = keysOfServices(in: header.version.utf8).first {
      throw wrong("the version in \(path) holds \(key.kind)")
    }
    guard header.form == formOfAKeptReview else {
      let why = "it is of the form \(header.form), and the form \(formOfAKeptReview) is read"
      guard Self.isNamedAsOne(folder) else { throw notGiven(why) }
      throw refused(
        why,
        "nothing of it is sent here, and it may be the only place of what the review found, so keep the folder: "
          + "one-gate review send of OneGate \(header.version), which wrote it, sends it, and its findings can be read under "
          + "\(folder)/\(findingsName)/")
    }
    let manifest = try decoded(Manifest.self, from: data)
    holdsPointsToTell = manifest.tell != nil
    // before what names one of them
    for (what, text) in manifest.texts {
      if let key = keysOfServices(in: text.utf8).first {
        throw wrong("\(what) in \(path) holds \(key.kind)")
      }
    }
    guard manifest.findings.count <= findingsOfAKeptReviewBound else {
      throw wrong(
        "it names \(manifest.findings.count) findings, and a review has \(findingsOfAKeptReviewBound) at the most"
      )
    }
    guard manifest.proofs.count <= namesOfProofsBound else {
      throw wrong(
        "it names \(manifest.proofs.count) proofs, and a review has \(namesOfProofsBound) at the most"
      )
    }
    guard isAName(manifest.repository) else { throw wrong("its repository is no name") }
    guard manifest.commit.map(isAWholeHash) ?? manifest.lines.isEmpty else {
      throw wrong("its commit is no whole hash")
    }
    guard
      manifest.lines.allSatisfy({
        $0.hasPrefix("\(manifest.reviewer) ") && !$0.contains(where: \.isNewline)
      })
    else { throw wrong("a line of it is none of its reviewer's") }
    for id in manifest.findings {
      let parts = id.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
      guard parts.count == 2, parts[0] == manifest.repository, isAName(parts[1]) else {
        throw wrong("\(id) is no finding's id of \(manifest.repository)")
      }
    }
    self.folder = folder
    self.manifest = manifest
    var ofProofs: [String: Int] = [:]
    for proof in manifest.proofs {
      let parts = proof.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
      let id = parts.prefix(2).joined(separator: "/")
      guard parts.count > 2, manifest.findings.contains(id),
        parts.allSatisfy({ !["", ".", ".."].contains($0) && $0.lowercased() != ".git" })
      else { throw wrong("\(proof) is no path of a proof of one of its findings") }
      let size = try sizeOfAFile(proof, called: wrong)
      guard let withThis = sum(of: ofProofs[id, default: 0], and: size, atMost: proofsBound) else {
        throw wrong(
          "with \(folder)/\(findingsName)/\(proof) the proofs of \(id) hold more than the \(proofsBound) bytes that a "
            + "point's may")
      }
      ofProofs[id] = withThis
    }
    var ofFindings = 0
    for id in manifest.findings {
      let size = try sizeOfAFile("\(id).md", called: wrong)
      let file = "\(folder)/\(findingsName)/\(id).md"
      guard size <= bytesOfAKeptFindingBound else {
        throw wrong(
          "\(file) holds more than the \(bytesOfAKeptFindingBound) bytes that a finding may")
      }
      guard let withThis = sum(of: ofFindings, and: size, atMost: bytesOfKeptFindingsBound) else {
        throw wrong(
          "with \(file) its findings hold more than the \(bytesOfKeptFindingsBound) bytes that all of a review may"
        )
      }
      ofFindings = withThis
    }
    // each is read once the sizes of all are known, one at a time
    try refuseTheFindings(called: wrong)
    for proof in manifest.proofs {
      let id = proof.split(separator: "/").prefix(2).joined(separator: "/")
      let its = "\(folder)/\(findingsName)/\(id)"
      switch try keyOfAProof(String(proof.dropFirst(id.count + 1)), in: its) {
      case .inItsPath(let kind): throw wrong("the path of a proof of \(id) holds \(kind)")
      case .inItsBytes(let kind):
        throw wrong("\(folder)/\(findingsName)/\(proof) holds \(kind)")
      case nil: break
      }
    }
  }

  /// Refuses a finding that is none, holds a key, is open and of a kind that no review raises, or is not open otherwise than as a
  /// failed review that a review closed, and more points than one has.
  /// In a closed one no key is looked for: nothing of its text is written (`change(over:)`), and that is what stood on origin,
  /// where an older OneGate may have left a key that this one knows.
  private func refuseTheFindings(called wrong: (String) -> Refused) throws {
    var points = 0
    for id in manifest.findings {
      let path = "\(folder)/\(findingsName)/\(id).md"
      let text = try textOfAll(ofFile: path)
      guard let finding = Finding(id: id, file: text) else { throw wrong("\(path) is no finding") }
      guard finding.isOpen else {
        guard finding.closingByAReview != nil else {
          throw wrong(
            "\(path) is not open, and is no failed review closed as reviewed in a range at a time, which is all that a "
              + "review closes")
        }
        continue
      }
      if let key = keysOfServices(in: text.utf8).first {
        throw wrong("\(path) holds \(key.kind)")
      }
      let given = finding["kind"] ?? ""
      // by the bytes, as a comparison of texts takes the square of the length of a run of combining marks
      guard let kind = kindsThatReviewsRaise.first(where: { $0.utf8.elementsEqual(given.utf8) })
      else {
        let (beginning, leavesOut) = cutWithoutKeys(given, to: .firstCharacters(200))
        let told = beginning.isEmpty ? "none" : beginning + (leavesOut ? "…" : "")
        throw wrong(
          "\(path) is of the kind \(told), and a review raises findings of the kinds "
            + "\(kindsThatReviewsRaise.joined(separator: ", ")) alone")
      }
      if kind != "failed" { points += 1 }
      guard points <= pointsOfFoundBound else {
        throw wrong("it holds more than the \(pointsOfFoundBound) points that one review has")
      }
    }
  }

  /// The size of what stands at `path`, refused where that is not of the type `wanted`: a link is not followed.
  @discardableResult
  private static func refuseWhatIsNot(
    _ wanted: FileAttributeType, at path: String, called wrong: (String) -> Refused
  ) throws -> Int {
    guard let given = try attributesIfThere(at: path) else {
      throw wrong("nothing stands at \(path)")
    }
    let type = given[.type] as? FileAttributeType
    guard type == wanted else {
      let what = wanted == .typeRegular ? "file" : "folder"
      throw wrong(
        type == .typeSymbolicLink
          ? "\(path) is a link, and not the \(what) itself" : "\(path) is not the \(what) it names")
    }
    return (given[.size] as? NSNumber)?.intValue ?? 0
  }

  /// The size of the file `path` under the findings' folder, refused where it is no regular file, or leads through anything but
  /// folders.
  private func sizeOfAFile(_ path: String, called wrong: (String) -> Refused) throws -> Int {
    var here = folder
    var size = 0
    let parts = [findingsName] + path.split(separator: "/").map(String.init)
    for (index, part) in parts.enumerated() {
      here += "/\(part)"
      size = try Self.refuseWhatIsNot(
        index == parts.count - 1 ? .typeRegular : .typeDirectory, at: here, called: wrong)
    }
    return size
  }

  /// What is to be written where `standing` holds the repository's findings by now: nil where all of it is there. A finding
  /// that stands there is not written again, nor over what has become of it since. A failed review that this one closed is closed
  /// as it stands by now, where it is still open. A failure is written over an earlier one, a closed one too, as a run that
  /// fails now writes it (`findingsOfARange`), and over no finding of another kind. A point whose id another review has taken
  /// meanwhile gets the next free number.
  func change(over standing: FindingsClone) throws -> ChangeOfFindings? {
    let findings = "\(folder)/\(findingsName)"
    let there = try standing.of(manifest.repository)
    let mine = try manifest.findings.map { id in
      guard let finding = Finding(id: id, file: try textOfAll(ofFile: "\(findings)/\(id).md"))
      else { throw Refused("\(findings)/\(id).md is no finding") }
      return finding
    }
    /// The same finding of the same review, whatever its id and what was added to it since.
    func isThere(_ finding: Finding) -> Bool {
      there.contains { other in
        other["reviewer"] == finding["reviewer"] && other["raised"] == finding["raised"]
          && other["point"] == finding["point"] && other.title == finding.title
          && other.text.replacing(other.id, with: "").hasPrefix(
            finding.text.replacing(finding.id, with: ""))
      }
    }
    var taken = Set(there.map(\.id))
    var renamed: [String: String] = [:]
    var written: [Finding] = []
    for finding in mine {
      let standingNow = there.first { $0.id == finding.id }
      if !finding.isOpen {
        // the closing of a failed review, which this review read
        if let (closing, time) = finding.closingByAReview, let standingNow, standingNow.isOpen,
          standingNow["kind"] == "failed"
        {
          written.append(standingNow.closed(closing, at: time))
        }
        continue
      }
      if isThere(finding) { continue }
      if finding["kind"] == "failed" {
        // one for each tip and reviewer, which a later failure writes over
        let count = { (one: Finding) in one["failures"].flatMap { Int($0) } ?? 0 }
        if let standingNow,
          standingNow["kind"] != "failed" || count(standingNow) >= count(finding)
        {
          continue
        }
      } else if taken.contains(finding.id) {
        let prefix = String(finding.id.reversed().drop(while: \.isNumber).reversed())
        let last = taken.compactMap {
          $0.hasPrefix(prefix) ? Int($0.dropFirst(prefix.count)) : nil
        }.max()
        let id = "\(prefix)\((last ?? 0) + 1)"
        renamed[finding.id] = id
        taken.insert(id)
      } else {
        taken.insert(finding.id)
      }
      written.append(finding)
    }
    guard !written.isEmpty else { return nil }
    let changedIds = try Regex(
      "(?:" + renamed.keys.map(NSRegularExpression.escapedPattern).joined(separator: "|")
        + ")(?![0-9])")
    /// `text` with each id that changed, which no digit follows that would make it another, in one pass, as a new id may be
    /// the former one of another point.
    func renaming(_ text: String) -> String {
      guard !renamed.isEmpty else { return text }
      return text.replacing(changedIds) { match in
        let id = String(text[match.range])
        return renamed[id] ?? id
      }
    }
    let ids = Set(written.map(\.id))
    return ChangeOfFindings(
      try written.map { finding in
        // the text of one that stands there names no point of this review
        guard finding.isOpen else { return finding }
        guard
          let one = Finding(id: renamed[finding.id] ?? finding.id, file: renaming(finding.file))
        else { throw Refused("\(finding.id) of \(folder) is no finding once its id is changed") }
        return one
      },
      proofs: manifest.proofs.compactMap { path in
        let id = path.split(separator: "/").prefix(2).joined(separator: "/")
        guard ids.contains(id) else { return nil }
        return (
          from: "\(findings)/\(path)", to: (renamed[id] ?? id) + path.dropFirst(id.count)
        )
      }, message: manifest.message)
  }

  /// Deletes the folder, as origin has all of it, or another's end of the same review.
  func remove(say: (Line) -> Void) {
    do { try FileManager.default.removeItem(atPath: folder) } catch {
      say(.failed("one-gate review: \(folder), which is sent, cannot be deleted: \(error)"))
    }
  }

  /// The command that sends what is kept, as the mend of a push that failed names it, where the folder is known to stay.
  var howItIsSent: String {
    "run one-gate review send \(folder) in a checkout of \(repository) on \(shortHostName()), which starts no reviewer"
  }

  /// Where a folder of `repository` lies, for a reader who has none of the lines of the run that kept it.
  private static func whereOneLies(of repository: String?) -> String {
    "on the machine that made it, beside the review's answer in ~/\(reviewsFolderInHome)/\(repository ?? "<repository>")/, "
      + "by a name that ends in \(kept)"
  }

  /// The mend of a push after which the run may write the review as failed, in whose finding its refusal stands: the folder goes
  /// with that, and the finding is read when the run's lines are gone, so it says where a folder would lie, and gives the
  /// command on the condition that one stands there, naming none.
  static func sentWhereOneStands(in repository: String) -> String {
    "where a folder in which the review was kept stands \(whereOneLies(of: repository)), run one-gate review send "
      + "<that folder> in a checkout of \(repository) on that machine"
  }

  /// Says how what is kept is sent, where the folder is still there. A run says it as it leaves the review that did not get
  /// through, before the line by which it says how it ended, or the refusal that ended it.
  func saysWhereItStays(say: (Line) -> Void) {
    guard FileManager.default.fileExists(atPath: folder) else { return }
    say(
      .failed(
        "one-gate review: what this review has to write is kept in \(folder) on \(shortHostName()): once origin can be "
          + "written, run one-gate review send \(folder) in a checkout of \(repository) there, which starts no reviewer"
      ))
  }
}

extension Finding {
  /// How and when a review closed this one, a failed review's, nil of any other.
  fileprivate var closingByAReview: (closing: Closing, time: String)? {
    // by the bytes, as `refuseTheFindings` compares the kind
    guard self["kind"]?.utf8.elementsEqual("failed".utf8) == true, let outcome = self["outcome"],
      outcome.utf8.starts(with: "reviewed ".utf8),
      // cut off by the bytes too: a combining mark behind the space makes one character with it
      let range = NamedRange(
        words: String(Substring(outcome.utf8.dropFirst("reviewed ".utf8.count)))),
      let time = self["closed"], rangeLineTime(time) != nil
    else { return nil }
    return (.reviewed(range: range.words), time)
  }
}

/// Keeps what is to be written, where that can be done: a failure is said, and leaves the push to be tried all the same.
func keptIfItCanBe(say: (Line) -> Void, _ keep: () throws -> KeptReview) -> KeptReview? {
  do { return try keep() } catch {
    say(
      .failed(
        "one-gate review: what this review has to write is not kept on this machine, so that one whose push fails is made "
          + "anew: \(error)"))
    return nil
  }
}

/// The line of origin's notes, fetched into `clone`, by which origin has the end that `line` notes already: the line itself,
/// or a finished review of the very range, on the same system, or plan.
func lineThatEnds(_ line: String, on commit: String, in clone: String) throws -> String? {
  let lines = try linesNoted(in: clone)
  if lines.contains(line) { return line }
  if let read = RangeLine(line), read.part == nil {
    return lineOfAFinishedReview(of: read.range, among: lines, for: read.system ?? .linux)
  }
  if isOfAPlan(line) {
    return try reviewLines(of: commit, repository: clone).first(where: isAFinishedPlanReview)
  }
  return nil
}

/// `one-gate review send <folder>`, in a checkout of the repository: what a review kept there, written by what stands on
/// origin now and by the code that writes a review's own, with no reviewer started. Where origin has the end of that review
/// already nothing is sent. The folder is deleted once origin has all of it.
func sendKept(
  _ given: String, in folder: String, home: String, clock: ClockOfPushes = ClockOfPushes(),
  say: (Line) -> Void
) throws {
  let path = URL(
    fileURLWithPath: given, relativeTo: URL(fileURLWithPath: folder, isDirectory: true)
  ).standardizedFileURL.path
  // the folder's own refusal comes first, and names the repository where this is a checkout of one
  let ofCheckout = Result { try ReviewedCheckout(holding: folder) }
  let kept = try KeptReview(at: path, of: try? ofCheckout.get().name)
  let checkout = try ofCheckout.get()
  guard checkout.name == kept.repository else {
    throw Refused(
      "\(path) keeps a review of \(kept.repository), and this checkout is of \(checkout.name): run it in a checkout of "
        + "\(kept.repository)")
  }
  let machine = try ReviewMachineFile(home: home)
  guard let reviewer = machine.reviewers.first(where: { $0.name == kept.reviewer }) else {
    throw Refused(
      "\(path) keeps a review by \(kept.reviewer), whom \(machine.path) does not give: run it on the machine that made the "
        + "review")
  }
  // of a folder with none neither the repository of findings nor what a look at it needs is asked for
  let findings = kept.hasFindings ? try machine.findingsOrigin() : nil
  let root = checkout.root
  var originHasTheNote = false
  // past the note origin is not what is waited for, and a refusal says itself what is to be done with the folder
  defer { if !originHasTheNote { kept.saysWhereItStays(say: say) } }
  /// The points told, where there are any, and then the folder deleted: points that did not reach the session, or may not have,
  /// stay in it, and the refusal says what is to be done with it.
  func tellAndRemove() throws {
    originHasTheNote = true
    if let message = kept.tell {
      guard let agent = reviewer.agent else {
        throw PointsNotTold(
          description:
            "the review is noted, and its points were not told, as \(machine.path) gives \(reviewer.name) no command that "
            + "tells a session; send the \"tell\" of \(path)/\(manifestName) to the session of "
            + "\(kept.repository), and then delete the folder \(path)")
      }
      let program = try tellTheSession(
        of: kept.repository, message, by: agent, noted: "the review", what: "its points",
        mend: MendOfAMessageNotTold(
          notSent: kept.howItIsSent,
          notKnown:
            "look first whether the session of \(kept.repository) has them: where it has, delete the folder "
            + "\(path), and only where it has not, \(kept.howItIsSent)"))
      say(.passed("one-gate review: its points told by \(program)"))
    }
    kept.remove(say: say)
  }
  if let line = kept.lines.first, let commit = kept.commit {
    try fetchForReviews(root, say: say)
    if let there = try lineThatEnds(line, on: commit, in: root) {
      // the run deletes the folder before it tells the points, so of one that stands no session is known to have them
      if there == line, kept.tell != nil {
        say(.passed("one-gate review: origin has the note of this review already: \(there)"))
        return try tellAndRemove()
      }
      say(
        .passed(
          "one-gate review: nothing was to be sent, as origin has the end of that review already: \(there)"
        ))
      return kept.remove(say: say)
    }
  }
  if let findings {
    try sendFindings(
      of: kept, at: path, to: findings, notedIn: root, home: home, clock: clock, say: say)
  } else if kept.lines.isEmpty {
    say(
      .passed(
        "one-gate review: nothing was to be sent, as \(path) holds neither a finding nor a line"))
  }
  guard let line = kept.lines.first, let commit = kept.commit else { return kept.remove(say: say) }
  let ofTheRange = RangeLine(line)
  var isThere = false
  let isNoted = try appendNote(
    kept.lines, on: commit, of: reviewer, in: root, again: "one-gate review send \(path)",
    sending: path, answer: nil,
    unless: { other in
      if other == line { isThere = true }
      return other == line || isOfAPlan(line) && isAFinishedPlanReview(other)
        || ofTheRange.map {
          lineOfAFinishedReview(of: $0.range, among: [other], for: $0.system ?? .linux) != nil
        } == true
    },
    saying: { other in
      other == line
        ? "the note is not written again, as origin has this review's own line by now: \(other)"
        : saidOfAnothersNote(other)
    }, clock: clock, say: say)
  if isNoted {
    for line in kept.lines {
      say(
        .passed(
          "one-gate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line)"))
    }
  }
  guard isNoted || isThere else { return kept.remove(say: say) }
  try tellAndRemove()
}

/// The findings of `kept`, the folder at `path`, written to the repository of `findings` by what stands there and by the notes
/// of the checkout `root`.
private func sendFindings(
  of kept: KeptReview, at path: String, to findings: String, notedIn root: String, home: String,
  clock: ClockOfPushes, say: (Line) -> Void
) throws {
  var count = 0
  var said: [String] = []
  func lookAtTheNotes() throws -> Bool {
    // of the try that begins alone
    said = []
    try fetchForReviews(root, say: say)
    return true
  }
  let pushed = try changeFindings(
    at: findings, home: home, nothing: "the kept findings were not written",
    mend: "run one-gate review send \(path) again", clock: clock, say: say, before: lookAtTheNotes
  ) { standing in
    var change = try kept.change(over: standing)
    if let given = change {
      let (read, lines) = try withTheFailuresRead(
        given, over: try standing.of(kept.repository),
        by: { try WhereRangesBegin(in: root, for: $0) }, at: timestamp())
      said = lines
      change = read.findings.isEmpty ? nil : read
    }
    count = change?.findings.count ?? 0
    return change
  }
  for line in said { say(.passed("one-gate review: \(line)")) }
  if let pushed {
    say(.passed("one-gate review: \(count) findings written to \(findings) as \(pushed)"))
  } else if kept.lines.isEmpty, said.isEmpty {
    say(
      .passed("one-gate review: nothing was to be sent, as \(findings) holds the findings already"))
  }
}
