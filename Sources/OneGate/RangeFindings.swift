import Foundation

/// A point of a range's review as the reviewer wrote it: `found/<n>.md`, its title line `# …` and the text after it,
/// and the proofs of `found/<n>/` taken, by their paths in that folder.
struct FoundPoint: Equatable {
  let number: Int
  let title: String
  let text: String
  let proofs: [String]
}

/// What `found/` gave: its points in their order, and each thing of it left out, in OneGate's words.
struct FoundAnswer: Equatable {
  let points: [FoundPoint]
  let leftOut: [String]

  /// With `more` left out too, where it is given.
  func leavingOut(_ more: String?) -> FoundAnswer {
    FoundAnswer(points: points, leftOut: leftOut + (more.map { [$0] } ?? []))
  }

  /// Refused where what is to be written to the findings' repository, the proofs under `taken` too, holds the value of
  /// a variable the reviewer was given.
  fileprivate func refuseAValue(of values: [String: String], under taken: String) throws {
    if let name = nameOfAValue(in: Data(leftOut.joined(separator: "\n").utf8), of: values) {
      throw Refused(
        "a name in found/ held the value of \(name), which the reviewer was given, so nothing of it is kept"
      )
    }
    for point in points {
      let proofs = point.proofs.map { "\(point.number)/\($0)" }
      let words = ([point.title, point.text] + proofs).joined(separator: "\n")
      let files = try proofs.map { try bytes(ofFile: "\(taken)/\($0)") }
      for data in [Data(words.utf8)] + files {
        guard let name = nameOfAValue(in: data, of: values) else { continue }
        throw Refused(
          "point \(point.number) or its proofs held the value of \(name), which the reviewer was given, so none of "
            + "its points are kept")
      }
    }
  }
}

/// The most points that are read of one review, by the numbers that its files `<n>.md` and folders `<n>/` have: a reviewer makes
/// any number of them, and each is held. Of a `found/` with more nothing is read, which is refused.
let pointsOfFoundBound = 100

/// The most bytes of the files of all points of a review together, as their texts are held at once, and once more in their
/// findings. The points are read in the order of their numbers, and one whose file is more than what is left is lost, with why.
let textsOfPointsBound = 4 << 20

/// The most files and folders that the proofs of all points of a review may be together. The points' folders are read in the
/// order of their numbers, and one that holds more than what is left is left out whole, with why: it takes nothing from the
/// next one.
let namesOfProofsBound = 1000

/// The most bytes that the paths of those files and folders may be together, each path from its point's folder on: at it a
/// folder is left out as at `namesOfProofsBound`. What is left of it once all are read bounds the strays and the single proofs
/// that are named as left out, each counted once for each finding that repeats it (`LeftOut`).
let pathsOfProofsBound = 1 << 20

/// What is left of the bounds that all points of a review share.
private struct LeftOfTheBounds {
  var texts = textsOfPointsBound
  var names = namesOfProofsBound
  var paths = pathsOfProofsBound
}

/// What of `found/` is left out, in OneGate's words, as each finding of the review names it all. What concerns a point is told
/// first and always, in the order of the points' numbers, which `pointsOfFoundBound` bounds and which holds no path. Of the
/// strays and the single proofs the first `named` are named, as far as `pathsOfProofsBound` has room, and the others are counted.
private struct LeftOut {
  static let named = 100

  private var ofPoints: [(number: Int, what: String)] = []
  /// Names in `found/` that are no point's, the first by their order: they come in the system's, and any number of them.
  private var strays: [String] = []
  private var countOfStrays = 0
  private var proofs: [String] = []
  private var countOfProofs = 0

  var isEmpty: Bool { ofPoints.isEmpty && countOfStrays == 0 && countOfProofs == 0 }

  /// Each thing as it is told, where `findings` repeat it and `room` bytes are left for the strays and the proofs in them all.
  func said(in findings: Int, within room: Int) -> [String] {
    var said = ofPoints.sorted { $0.number < $1.number }.map(\.what)
    var room = room
    var more = countOfStrays + countOfProofs
    for what
      in (strays.map { "found/\($0), which is no point's file <n>.md or folder <n>/" } + proofs)
      .prefix(Self.named)
    {
      let bytes = what.utf8.count * findings
      if bytes > room { continue }
      room -= bytes
      more -= 1
      said.append(what)
    }
    if more > 0 {
      let others =
        more == 1 ? "1 thing more of found/, which is" : "\(more) things more of found/, which are"
      said.append("\(others) not named here")
    }
    return said
  }

  mutating func add(ofThePoint number: Int, _ what: String) { ofPoints.append((number, what)) }

  mutating func add(aStray name: String) {
    countOfStrays += 1
    if strays.count == Self.named {
      guard let last = strays.last, name < last else { return }
      strays.removeLast()
    }
    strays.insert(name, at: strays.firstIndex { name < $0 } ?? strays.endIndex)
  }

  mutating func add(aProof what: String) {
    countOfProofs += 1
    if proofs.count < Self.named { proofs.append(what) }
  }
}

/// Where `foundAnswer` copies the proofs of a review in its `folder`: beside what the reviewer's mounts show, so that nobody
/// else writes there.
func proofsTaken(in folder: String) -> String { "\(folder)/proofs-taken" }

/// The most bytes a point's folder of proofs may hold: one past it is left out whole, and its finding says so. The proofs of the
/// other points take nothing of it, as each file is copied and held by itself. A point's own file past it is lost, with why.
let proofsBound = 1 << 20

/// The reviewer's `found/` read for an answer whose last line says `count` points. Only regular files are taken, as
/// a link would bring a file of the machine into the findings' repository: a link or anything else is left out and
/// named, and so is a name that is no point's file `<n>.md` or folder `<n>/`, a folder of proofs past `proofsBound` or past what
/// is left of `namesOfProofsBound` or `pathsOfProofsBound`, and a proof that holds a key, or whose path does
/// (`whyLeftOutForAKey`): `LeftOut` says how many of them are named. Refused, with why, where it names more points than
/// `pointsOfFoundBound`, where the point files are not `1.md` to `<count>.md`, where anything stands there beside a count of
/// 0, whose review writes no finding to name it in, or where a point's file is past `proofsBound` or what is left of
/// `textsOfPointsBound`, no UTF-8 or has no title line, as then the last line or the files are wrong: each such point is named;
/// and where any of it holds one of `values`, which the reviewer was given. With no `count`,
/// as of a turn that was cut short and whose points are kept all the same, each point's file that can be read is one, and
/// each that cannot is left out and named with why. What the system does not give of the proofs, as of a folder whose rights
/// the reviewer took away, is left out so with any count, and the point stands without it.
///
/// The files are the reviewer's, which may have left a program that writes on, so each is looked at and read by one descriptor
/// (`OpenedFolder`). The proofs are copied so to `taken`, a folder of OneGate's own that is made here, as `<n>/<path>`: what is
/// asked of them after that, and pushed, are the bytes that stand there.
func foundAnswer(
  in found: String, takingProofsTo taken: String, raised count: Int?,
  withoutValuesOf values: [String: String]
) throws -> FoundAnswer {
  if FileManager.default.fileExists(atPath: taken) { try removeFolderWithRightsTaken(taken) }
  try FileManager.default.createDirectory(atPath: taken, withIntermediateDirectories: true)
  let its = try OpenedFolder(at: found)
  var leftOut = LeftOut()
  let (files, folders) = try namesOfPoints(in: its, leavingOut: &leftOut)
  let numbers = files.keys.sorted()
  // each is 1 or more and stands once, and nothing is made as long as the count, which the reviewer gives
  if let count, numbers.count != count || numbers.last ?? 0 != count {
    throw Refused(
      "its last line says \(count) points, and found/ holds the point files "
        + (numbers.isEmpty ? "of none" : numbers.map { "\($0).md" }.joined(separator: ", ")))
  }
  var left = LeftOfTheBounds()
  var points: [FoundPoint] = []
  var lost: [String] = []
  for (number, file) in files.sorted(by: { $0.key < $1.key }) {
    let (title, body): (String, ArraySlice<String>)
    do {
      (title, body) = try titleAndText(ofThePoint: number, in: its, as: file, within: &left.texts)
    } catch {
      lost.append("\(error)")
      leftOut.add(ofThePoint: number, "\(error)")
      continue
    }
    var proofs: [String] = []
    if let folder = folders[number] {
      let given = TakenProofs(folder, of: its, to: "\(taken)/\(number)", within: left)
      if let why = given.whyNone {
        leftOut.add(ofThePoint: number, "found/\(number)/, \(why)")
      } else {
        left = given.left
        for path in given.notTaken {
          leftOut.add(
            aProof: "found/\(number)/\(path), which is no regular file, or a repository of its own")
        }
        for one in given.notRead { leftOut.add(aProof: "found/\(number)/\(one.path), \(one.why)") }
        for proof in given.taken {
          if let why = try whyLeftOutForAKey(
            proof, in: "\(taken)/\(number)", called: "found/\(number)/")
          {
            leftOut.add(aProof: why)
          } else {
            proofs.append(proof)
          }
        }
      }
    }
    points.append(
      FoundPoint(
        number: number, title: title,
        text: withoutBlankLinesAround(body).joined(separator: "\n"), proofs: proofs))
  }
  if count != nil, !lost.isEmpty { throw Refused(lost.joined(separator: "; ")) }
  for number in Set(folders.keys).subtracting(numbers) {
    leftOut.add(ofThePoint: number, "found/\(number)/, of no point")
  }
  // each point's finding repeats it, and that of a review that came to its bound
  let said = leftOut.said(in: points.count + 1, within: left.paths)
  let answer = FoundAnswer(points: points, leftOut: said)
  // before the refusal below, which names what is left out
  try answer.refuseAValue(of: values, under: taken)
  if count == 0, !leftOut.isEmpty {
    throw Refused(
      "its last line says 0 points, and found/ holds \(said.joined(separator: "; "))")
  }
  return answer
}

/// `lines` without the blank ones before the first other line and after the last one. They are left out by where those two
/// stand, as a file may hold a million blank lines, each of which a removal would move.
func withoutBlankLinesAround<Lines: BidirectionalCollection<String>>(_ lines: Lines)
  -> Lines.SubSequence
{
  func isBlank(_ line: String) -> Bool { line.allSatisfy(\.isWhitespace) }
  let begun = lines.drop(while: isBlank)
  let end = begun.lastIndex { !isBlank($0) }.map { begun.index(after: $0) }
  return begun[..<(end ?? begun.startIndex)]
}

/// The points' files `<n>.md` and folders `<n>/` in `its`, the reviewer's `found/`, by their numbers. The other names are gone
/// through one by one and `leavingOut` counts them, so that no number of them loses a point.
private func namesOfPoints(in its: borrowing OpenedFolder, leavingOut leftOut: inout LeftOut) throws
  -> (files: [Int: OpenedFolder.Name], folders: [Int: OpenedFolder.Name])
{
  // at most two of each number, as `<n>.md` and `<n>`
  var ofPoints: [Int: [OpenedFolder.Name]] = [:]
  try its.eachName { name in
    let text = name.text
    let stem = text.hasSuffix(".md") ? String(text.dropLast(3)) : text
    guard let number = Int(stem), String(number) == stem, number >= 1 else {
      leftOut.add(aStray: text)
      return true
    }
    ofPoints[number, default: []].append(name)
    return ofPoints.count <= pointsOfFoundBound
  }
  guard ofPoints.count <= pointsOfFoundBound else {
    throw Refused(
      "found/ names more than the \(pointsOfFoundBound) points that are read of one review, so nothing of it is read"
    )
  }
  var files: [Int: OpenedFolder.Name] = [:]
  var folders: [Int: OpenedFolder.Name] = [:]
  for (number, names) in ofPoints {
    for name in names.sorted(by: { $0.text < $1.text }) {
      do {
        switch (name.text.hasSuffix(".md"), try its.kind(of: name)) {
        case (true, .file): files[number] = name
        case (false, .folder): folders[number] = name
        default:
          leftOut.add(
            ofThePoint: number, "found/\(name.text), which is no regular file or folder")
        }
      } catch { leftOut.add(ofThePoint: number, "found/\(name.text), \(whyNotTaken(error))") }
    }
  }
  return (files, folders)
}

/// Why something of `found/` is left out that an error kept from being read, without the path of the review's folder.
private func whyNotTaken(_ error: any Error) -> String {
  "which cannot be read: \((error as? NotRead)?.why ?? "\(error)")"
}

/// The title and the lines after it of a point's file `found/<number>.md`, whose bytes are taken from those that are `left` for
/// the files of all points: a point that is lost takes none.
private func titleAndText(
  ofThePoint number: Int, in found: borrowing OpenedFolder, as name: OpenedFolder.Name,
  within left: inout Int
) throws -> (title: String, text: ArraySlice<String>) {
  let bytes: Data
  do {
    guard let file = try found.file(name) else {
      throw Refused("found/\(number).md is no regular file any more")
    }
    // no further than the bound, as the reviewer's program wrote the file, and nothing bounds what it writes
    guard file.size <= proofsBound, let read = try file.bytes(atMost: min(proofsBound, left)) else {
      if left >= proofsBound || file.size > proofsBound {
        throw Refused("found/\(number).md is past the \(proofsBound) bytes a point may hold")
      }
      throw Refused(
        "found/\(number).md, with which the files of all points would be more than the \(textsOfPointsBound) bytes that are "
          + "read of them")
    }
    bytes = read
  } catch let notRead as NotRead {
    throw Refused("found/\(number).md, \(whyNotTaken(notRead))")
  }
  guard let whole = String(data: bytes, encoding: .utf8) else {
    throw Refused("found/\(number).md is no UTF-8 text")
  }
  let lines = whole.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  let body = lines.drop { $0.allSatisfy(\.isWhitespace) }
  guard let title = body.first, title.hasPrefix("# "), title.count > 2 else {
    throw Refused("found/\(number).md begins with no title line # <title>")
  }
  left -= bytes.count
  return (String(title.dropFirst(2)), body.dropFirst())
}

/// Why the proof at `path` in `folder`, which the reviewer knows as `called`, is left out for a key (`kindsOfKeys`) in it or
/// in its path, with the key's kind and never the key, so no path that holds one either; nil where none is. A proof is a
/// program, pushed as it is, so nothing is written into it in the key's place, as is done in a point's own words
/// (`findingWritten`).
private func whyLeftOutForAKey(_ path: String, in folder: String, called: String) throws -> String?
{
  let why =
    "and a proof is pushed as it is, so none with a key is taken: it is kept nowhere, and the point's own words are what is "
    + "left of it"
  switch try keyOfAProof(path, in: folder) {
  case .inItsPath(let kind): return "a proof of \(called), whose path holds \(kind), \(why)"
  case .inItsBytes(let kind): return "\(called)\(path), which holds \(kind), \(why)"
  case nil: return nil
  }
}

/// Where a proof holds a key, and of which kind.
enum KeyOfAProof {
  case inItsPath(kind: String)
  case inItsBytes(kind: String)
}

/// The first key of the proof at `path` in `folder`, nil where none is.
func keyOfAProof(_ path: String, in folder: String) throws -> KeyOfAProof? {
  if let key = keysOfServices(in: path.utf8).first { return .inItsPath(kind: key.kind) }
  return keysOfServices(in: try bytes(ofFile: "\(folder)/\(path)")).first.map {
    .inItsBytes(kind: $0.kind)
  }
}

/// The regular files of a folder of proofs, copied to one of OneGate's own while they are within its bounds. A link is not
/// followed.
private struct TakenProofs {
  /// What a point's proofs may be at the most.
  private enum Bound {
    case bytes, names, paths

    var said: String {
      switch self {
      case .bytes: "which holds more than the \(proofsBound) bytes that a point's proofs may"
      case .names:
        "with which the proofs of all points would be more than the \(namesOfProofsBound) files and folders that are taken"
      case .paths:
        "with which the paths of all points' proofs would be more than the \(pathsOfProofsBound) bytes that are taken"
      }
    }
  }

  /// Their paths in the folder, sorted.
  private(set) var taken: [String] = []
  /// What is no regular file or folder, by its path, and what git gives no such name or is no text.
  private(set) var notTaken: [String] = []
  /// What an error kept from being taken, by its path, with why.
  private(set) var notRead: [(path: String, why: String)] = []
  /// Why nothing of the folder is taken: it cannot be read itself, or it is past a bound, so that nothing more of it is opened,
  /// made or gone into, and the three above are those of its beginning. Nil where it is within them all.
  private(set) var whyNone: String?
  /// What is left for the next points' once these are taken.
  private(set) var left: LeftOfTheBounds
  /// How many bytes are copied, never past its bound.
  private var bytes = 0

  /// Of the folder `name` in `found`, copied to `folder`, which is made.
  init(
    _ name: OpenedFolder.Name, of found: borrowing OpenedFolder, to folder: String,
    within left: LeftOfTheBounds
  ) {
    self.left = left
    do {
      guard let its = try found.folder(name) else {
        throw Refused("it is no folder any more")
      }
      try take(its, at: "", to: folder)
    } catch { whyNone = whyNotTaken(error) }
  }

  private mutating func pass(_ bound: Bound) { whyNone = "\(bound.said), so none of it is taken" }

  private mutating func take(_ its: borrowing OpenedFolder, at relative: String, to folder: String)
    throws
  {
    guard let given = try its.names(atMost: left.names) else { return pass(.names) }
    left.names -= given.count
    try FileManager.default.createDirectory(
      atPath: "\(folder)/\(relative)", withIntermediateDirectories: true)
    for name in given {
      let path = relative.isEmpty ? name.text : "\(relative)/\(name.text)"
      guard path.utf8.count <= left.paths else { return pass(.paths) }
      left.paths -= path.utf8.count
      // git adds no path of such a name to a repository
      guard name.isItsText, name.text.lowercased() != ".git" else {
        notTaken.append(path)
        continue
      }
      // one that cannot be read takes no other with it
      do { try take(name, of: its, at: path, to: folder) } catch {
        notRead.append((path, whyNotTaken(error)))
      }
      if whyNone != nil { return }
    }
  }

  /// What stands in `its` by the `name`, at `path` in the folder of proofs.
  private mutating func take(
    _ name: OpenedFolder.Name, of its: borrowing OpenedFolder, at path: String, to folder: String
  ) throws {
    switch try its.kind(of: name) {
    case .file:
      guard let file = try its.file(name) else {
        notTaken.append(path)
        return
      }
      // by what it held as it was opened, and by what it gives, as it may be written on since
      let room = proofsBound - bytes
      guard file.size <= room, let data = try file.bytes(atMost: room) else {
        pass(.bytes)
        return
      }
      guard
        FileManager.default.createFile(
          atPath: "\(folder)/\(path)", contents: data,
          attributes: [.posixPermissions: file.isAProgram ? 0o700 : 0o600])
      else {
        throw Refused("\(folder)/\(path), a copy of a proof in found/, could not be written")
      }
      bytes += data.count
      taken.append(path)
    case .folder:
      guard let inner = try its.folder(name) else {
        notTaken.append(path)
        return
      }
      try take(inner, at: path, to: folder)
    case .another: notTaken.append(path)
    }
  }
}

/// What a range's finding says of its range, beside its points.
struct RangeReviewed {
  let repository: String
  let range: ReviewRange
  let reviewer: Reviewer
  let form: RangeCopyForm
  /// Each commit of the range as `<short> <subject>`, the newest first.
  let commits: [String]
  /// The machine it ran on, and where its answer is kept there.
  let machine: String
  let answer: String
  let raised: String
  let stands: WhereARangeStands
  /// The system it was reviewed on.
  var system: GateSystem = .current
  /// The one that its line names (`RangeDivision.notedSystem`).
  var notedSystem: GateSystem?
  /// Why the range could not be divided among the systems, nil where nothing stood in the way.
  var whyNotDivided: String?

  var given: String {
    switch form {
    case .history: "the range's history cut at its first A"
    case .lastTree(let why):
      "the tip's tree alone, as \(why), with the difference from each A and each commit's patch beside it"
    }
  }
}

/// The id of a range's finding: `<repository>/range-<B12>-<reviewer>-<n>`, its proofs in the folder of that name.
func rangeFindingId(repository: String, tip: String, reviewer: String, number: Int) -> String {
  "\(repository)/range-\(tip.prefix(12))-\(reviewer)-\(number)"
}

extension Finding {
  /// The system whose review wrote it: Linux for one from before findings named theirs, as no other reviewed then.
  var systemOfItsReview: GateSystem {
    self["system"].flatMap(GateSystem.init(reviewName:)) ?? .linux
  }
}

/// What the id of each point begins with that was kept of a review that came to its bound,
/// `<repository>/bound-range-<B12>-<reviewer>-`, before a number that goes on through the tries of ranges that end there. It is
/// another than a finished review's, whose points with no note are taken for a range that was read whole.
private func prefixOfPointsKept(repository: String, tip: String, reviewer: String) -> String {
  "\(repository)/bound-range-\(tip.prefix(12))-\(reviewer)-"
}

/// The id of each of `points`, those that a review which ended as `end` gave, in their order. `standing` is what the
/// repository's findings hold: those of another range that ends at the same tip, or of the same one as the other system
/// reviewed it, keep their ids, and the numbers go on after them.
func idsOfThePoints(
  _ points: [FoundPoint], of review: RangeReviewed, end: RangeReviewEnd, standing: [Finding]
) -> [String] {
  let (repository, tip) = (review.repository, review.range.tip)
  let name = review.reviewer.name
  func last(_ prefix: String, where isOne: (Finding) -> Bool = { _ in true }) -> Int {
    standing.compactMap {
      $0.id.hasPrefix(prefix) && isOne($0) ? Int($0.id.dropFirst(prefix.count)) : nil
    }.max() ?? 0
  }
  guard case .atTheBound = end else {
    let before = last("\(repository)/range-\(tip.prefix(12))-\(name)-") {
      $0["reviewed"] != review.range.words || $0.systemOfItsReview != review.system
    }
    return points.map {
      rangeFindingId(
        repository: repository, tip: tip, reviewer: name, number: before + $0.number)
    }
  }
  let prefix = prefixOfPointsKept(repository: repository, tip: tip, reviewer: name)
  let before = last(prefix)
  return points.indices.map { "\(prefix)\(before + $0 + 1)" }
}

/// The key of the header of each finding of a review that came to its bound: the minutes that it had.
let minutesOfTheBound = "bound-minutes"

/// The titles of the points kept of the reviews on `system` that came to their bound and had one of the commits of `range`,
/// among the repository's findings, `written`, of whichever reviewer: a reviewer raises again what it is not told of. One
/// whose commits the clone does not hold any more, or the branch of `range` does not reach, had none of them.
func titlesKept(
  ofReviewsOfCommitsIn range: ReviewRange, among written: [Finding], in clone: String,
  for system: GateSystem = .linux
) throws -> [String] {
  var had: [String: Bool] = [:]
  return try written.filter { finding in
    guard finding["kind"] == "range", finding[minutesOfTheBound] != nil,
      finding.systemOfItsReview == system,
      let its = finding["reviewed"].flatMap(NamedRange.init(words:))
    else { return false }
    if let known = had[its.words] { return known }
    let held = try commits(
      of: its, reachedBy: range.branch, called: range.branch, in: clone)
    had[its.words] = held.map { !$0.isDisjoint(with: range.commits) } ?? false
    return had[its.words] ?? false
  }.map(\.title)
}

/// The end of a point's finding, `landing` being the branch that was reviewed before it lands, as a sentence names it, where
/// it was one.
func howToHandleAPoint(_ id: String, before landing: String?) -> String {
  let beforeItLands =
    landing.map {
      "\n- It is of \($0), reviewed before it lands: mend it there, by a commit that is pushed to it. Its commits are not "
        + "read again once they landed as they are, so nobody else finds it, and no later review closes it."
    } ?? ""
  return """
    ## How to handle it

    - It is reference, not a verdict: verify it in the code or by a test before it counts. Read a proof before you run \
    it, and run it as a test would be run; weigh a patch as one of your own, never applied unread.\(beforeItLands)
    - Close it: \(closingCommands(id)).
    - Write nothing of it in a public repository: a commit there says what it mends, in its own words.
    """
}

/// What a point's finding says of the review that raised it.
enum ReviewOfAPoint {
  /// It read the range whole, and raised so many.
  case finished(points: Int)
  /// It was ended at its bound, which `line` notes: nil where that is noted nowhere, as of a range of a branch.
  case atTheBound(minutes: Int, line: String?)
}

/// The finding `id` of `point`, as the findings' repository holds it.
func rangeFinding(
  _ id: String, of point: FoundPoint, _ of: ReviewOfAPoint, _ review: RangeReviewed,
  leftOut: [String]
) throws -> Finding {
  let (header, which, whole): (String, String, String)
  switch of {
  case .finished(let total):
    let ofAll = "\(point.number) of \(total)"
    (header, which, whole) = ("point: \(ofAll)", "Point \(ofAll)", "")
  case .atTheBound(let minutes, let line):
    header =
      "point: \(point.number)\n\(minutesOfTheBound): \(minutes)"
      + (line.map { "\nnote: \($0)" } ?? "")
    which = "Point \(point.number)"
    whole = """
      **The review was ended at its bound of \(minutes) minutes, so the range was not read whole: more points may be in it, \
      and the last file that the reviewer wrote may not have been finished.**


      """
  }
  let notDivided =
    review.whyNotDivided.map {
      "**\(saidOfARangeNotDivided(why: $0))**\n\n"
    } ?? ""
  let proofs =
    point.proofs.isEmpty
    ? ["None taken."] : point.proofs.map { "- `\(id)/\($0)`" }
  let file = """
    ---
    state: open
    kind: range
    repository: \(review.repository)
    reviewer: \(review.reviewer.name)
    model: \(review.reviewer.model)
    reviewed: \(review.range.words)
    \(header)\(review.stands.branches.map { "\nbranch: \($0)" } ?? "")
    machine: \(review.machine)
    system: \(review.system.reviewName)
    raised: \(review.raised)
    ---
    # \(point.title)

    \(which) of the review by \(review.reviewer.name) (\(review.reviewer.model)) of the range \
    `\(review.range.words)` of \(review.stands.ofItsBranches.map { "\($0) of " } ?? "")\(review.repository), given \
    \(review.given). The whole answer is on \(review.machine) at \
    `\(review.answer)`.

    \(whole)\(notDivided)**The reviewer could build and run tests, and the point says what it ran, or that it ran nothing. Check it in the \
    code or by a test before anything else.**

    The range's \(review.commits.count) commit\(review.commits.count == 1 ? "" : "s"), newest first:

    \(review.commits.map { "- \($0)" }.joined(separator: "\n"))

    ## The point

    \(point.text)

    ## Its proof

    \((proofs + leftOut.map { "Left out of the answer: \($0)." }).joined(separator: "\n"))

    \(howToHandleAPoint(id, before: review.stands.ofItsBranches))

    """
  return try findingWritten(id, file)
}

/// What a point's finding and the log of its review say of a range that `RangeDivision` left whole to Linux, as `why` tells.
func saidOfARangeNotDivided(why: String) -> String {
  "The range was not divided among the systems of the repository's gate, as \(onOneLineWithoutKeys(why)): all of it was "
    + "reviewed on Linux, where a file that macOS alone builds could be read and not built."
}

/// The id of the finding of a range's failed review on `system`: `<repository>/failed-range-<B12>-<reviewer>`, and `-macos`
/// after that where it was macOS, as the same range may fail on both.
func failedRangeFindingId(
  repository: String, tip: String, reviewer: String, system: GateSystem = .linux
) -> String {
  "\(repository)/\(nameOfAFailedRange(tip: tip, reviewer: reviewer, system: system))"
}

/// `failedRangeFindingId` without the repository.
func nameOfAFailedRange(tip: String, reviewer: String, system: GateSystem) -> String {
  "failed-range-\(tip.prefix(12))-\(reviewer)"
    + (system == .linux ? "" : "-\(system.reviewName)")
}

/// The finding of a range's review that failed as `why`, at the time `raised` names: the `failures`th failure of a
/// range ending at its tip.
func failedRangeFinding(_ review: RangeReviewed, why: String, failures: Int) throws -> Finding {
  let id = failedRangeFindingId(
    repository: review.repository, tip: review.range.tip, reviewer: review.reviewer.name,
    system: review.system)
  let tip = String(review.range.tip.prefix(12))
  let file = """
    ---
    state: open
    kind: failed
    repository: \(review.repository)
    reviewer: \(review.reviewer.name)
    model: \(review.reviewer.model)
    reviewed: \(review.range.words)
    failures: \(failures)
    machine: \(review.machine)
    system: \(review.system.reviewName)
    raised: \(review.raised)
    ---
    # Review failed (\(review.reviewer.name) \(review.reviewer.model)): the range ending at \(tip)

    The review of the range `\(review.range.words)` of \(review.repository) by \(review.reviewer.name) \
    (\(review.reviewer.model)) failed on \(review.machine) at \(review.raised), its failure \(failures) of a range ending \
    there.

    **Why:** \(onOneLineWithoutKeys(why))

    **What follows:** its commits are not counted as reviewed. It is tried again with the next range that holds \(tip): \
    a new tip once it is due, or this tip by \(review.reviewer.name) a day after \(review.raised), and at once by another \
    reviewer that has not failed on it. What the reviewer said, if it ran, is on \(review.machine) \
    at `\(review.answer)`.

    ## How to handle it

    - The failure is the review's: where its why names nothing of this repository, nothing here is to mend. It is closed \
    as reviewed once a range holding \(tip) is reviewed, or by \(closingCommands(id)).

    """
  return try findingWritten(id, file)
}

/// The finding of a range whose review came to its bound of `minutes`, which `line` notes: the `failures`th failure of a range
/// ending at its tip. `kept` are the ids of the points that are kept, `leftOut` what is not of what it had written, and `why`,
/// where it is not empty, why nothing is. `whatFollows` is what becomes of the range's commits now.
func rangeAtTheBoundFinding(
  _ review: RangeReviewed, minutes: Int, line: String, kept: [String], leftOut: [String],
  why: String, failures: Int, followedBy whatFollows: WhatFollowsTheBound
) throws -> Finding {
  let name = review.reviewer.name
  let id = failedRangeFindingId(
    repository: review.repository, tip: review.range.tip, reviewer: name, system: review.system)
  let tip = String(review.range.tip.prefix(12))
  let count = review.range.commits.count
  let commits = "\(count) commit\(count == 1 ? "" : "s")"
  let points =
    kept.isEmpty
    ? (why.isEmpty
      ? "nothing, as the reviewer had written no point that can be read"
      : onOneLineWithoutKeys(why))
    : "the points that the reviewer had written by then, \(kept.map { "`\($0)`" }.joined(separator: ", "))"
  let left = leftOut.map { " Left out of what it had written: \($0)." }.joined()
  let (follows, handling): (String, String)
  let closing =
    "it is closed as reviewed once a range holding \(tip) is reviewed, or by \(closingCommands(id))."
  let newestFirst = review.commits.map { "- \($0)" }.joined(separator: "\n")
  switch whatFollows {
  case .nobody:
    follows = """
      this range was given to a reviewer \(triesAtTheBound) times and read whole neither time. It is not given to one \
      again: the ranges begin after \(tip). The range is not reviewed, and no later review closes this finding. It holds \
      \(commits), newest first, for whoever handles the finding to read:

      \(newestFirst)
      """
    handling =
      "- Read those commits, as nobody else does, and mend what is wrong in them. Then close it, by "
      + "\(closingCommands(id))."
  case .theSameRange:
    follows = """
      the range, \(commits), is not counted as reviewed, and none that begins where it does is smaller: \(name) is given it \
      once more, a day after \(review.raised). Another reviewer may have it before that. Once it \
      came to its bound \(triesAtTheBound) times, whoever had it, it is given to nobody any more, and the ranges begin after \
      \(tip). It holds, newest first:

      \(newestFirst)
      """
    handling =
      "- Nothing here is to mend while the range is given to a reviewer: \(closing) Where one-gate review says that it is "
      + "given to nobody any more, read those commits, as nobody else does, mend what is wrong in them, and close it by the "
      + "same commands."
  case .smallerRanges:
    follows = """
      the range, \(commits), is not counted as reviewed. Until \(tip) is reviewed, each range holds \
      \(max(1, count / 2)) at the most, whoever reviews it, or its first commit alone with what that merges, and the next is \
      due at once.
      """
    handling = "- Nothing here is to mend: \(closing)"
  }
  let file = """
    ---
    state: open
    kind: failed
    repository: \(review.repository)
    reviewer: \(name)
    model: \(review.reviewer.model)
    reviewed: \(review.range.words)
    failures: \(failures)
    \(minutesOfTheBound): \(minutes)
    note: \(line)
    machine: \(review.machine)
    system: \(review.system.reviewName)
    raised: \(review.raised)
    ---
    # Review ended at its bound (\(name) \(review.reviewer.model)): the range ending at \(tip)

    The review of the range `\(review.range.words)` of \(review.repository) by \(name) (\(review.reviewer.model)) was ended \
    on \(review.machine) at \(review.raised), its failure \(failures) of a range ending there.

    **Why:** OneGate ended it at its bound of \(minutes) minutes, before the reviewer had read the range whole.

    **What is kept:** \(points).\(left) What the reviewer said is on \(review.machine) at `\(review.answer)`.

    **What follows:** \(follows)

    ## How to handle it

    \(handling)

    """
  return try findingWritten(id, file)
}

/// The finding of a file OneGate wrote, refused with the file where its own reader of findings does not read it. A key in
/// it, as in a commit's subject or in what the reviewer quotes, is told by its kind, as the file is pushed.
func findingWritten(_ id: String, _ file: String) throws -> Finding {
  let file = withoutKeys(file)
  guard let finding = Finding(id: id, file: file) else {
    throw Refused(
      "OneGate wrote a finding \(id) that it does not read (Finding's init), which is:\n\(file)")
  }
  return finding
}

/// What a review of a range that ended as `end` writes: its points, and closed as reviewed each open failure, of whichever
/// reviewer on the same system, whose range ended at a commit of this one; or its failure, as `why`, counted on from the one
/// that stands for the same tip; or, where it came to its bound, that failure and the points it had written by then; or for
/// a spent quota nothing. `standing` is what the repository's findings hold. Of a range that stood on another branch than
/// the default one its points alone are written where it did not finish: no daily review is told of its failure, which says
/// nothing of what that one has to read. Nor does it close a failure but where the range `isOnTheDefaultBranch` by now, as
/// one that landed while its review ran: a daily range that failed there is given to nobody again, as its commits count by
/// this review.
func findingsOfARange(
  _ review: RangeReviewed, end: RangeReviewEnd, why: String, given: FoundAnswer,
  isOnTheDefaultBranch: Bool, standing: [Finding]
) throws -> [Finding] {
  let name = review.reviewer.name
  let ofFailures = "\(review.repository)/failed-range-"
  let ids = idsOfThePoints(given.points, of: review, end: end, standing: standing)
  func points(_ of: ReviewOfAPoint) throws -> [Finding] {
    try zip(ids, given.points).map {
      try rangeFinding($0, of: $1, of, review, leftOut: given.leftOut)
    }
  }
  /// How many failures of a range ending at the tip there are with this one.
  func failures() -> Int {
    let id = failedRangeFindingId(
      repository: review.repository, tip: review.range.tip, reviewer: name, system: review.system)
    return (standing.first { $0.id == id }?["failures"].flatMap { Int($0) } ?? 0) + 1
  }
  switch (review.stands, end) {
  case (_, .quotaSpent), (.onBranches, .failed): return []
  case (.onBranches, .atTheBound(_, let minutes)):
    return try points(.atTheBound(minutes: minutes, line: nil))
  case (_, .failed): return [try failedRangeFinding(review, why: why, failures: failures())]
  case (.onTheDefaultBranch(let follows), .atTheBound(_, let minutes)):
    guard
      let line = rangeNoteLine(
        review.reviewer, excluded: review.range.excluded, tip: review.range.tip, end: end,
        for: review.notedSystem)
    else { return [] }
    let failed = try rangeAtTheBoundFinding(
      review, minutes: minutes, line: line, kept: ids, leftOut: given.leftOut, why: why,
      failures: failures(), followedBy: follows)
    return try points(.atTheBound(minutes: minutes, line: line)) + [failed]
  case (_, .points):
    let points = try points(.finished(points: given.points.count))
    guard isOnTheDefaultBranch else { return points }
    let mended = standing.filter { failed in
      guard failed.isOpen, failed.id.hasPrefix(ofFailures),
        failed.systemOfItsReview == review.system
      else { return false }
      let tip = failed.id.dropFirst(ofFailures.count).prefix(12)
      return review.range.commits.contains { $0.hasPrefix(tip) }
    }
    return points
      + mended.map { $0.closed(.reviewed(range: review.range.words), at: review.raised) }
  }
}

/// What `change` writes by the notes, where `begin` says the ranges of each system begin, of the failures of ranges whose
/// last commit a finished review on the failure's own system read by then: none is raised, and each that stands open in
/// `standing`, the repository's findings, is closed as reviewed, at `time`. No later range holds such a commit, so nothing
/// else would close it. Said is what that changes. `begin` is asked once at the most for each system, and for none of which
/// no failure stands open.
func withTheFailuresRead(
  _ change: ChangeOfFindings, over standing: [Finding],
  by begin: (GateSystem) throws -> WhereRangesBegin, at time: String
) throws -> (change: ChangeOfFindings, said: [String]) {
  func isAnOpenFailure(_ finding: Finding) -> Bool {
    finding["kind"] == "failed" && finding.isOpen
  }
  var begins: [GateSystem: WhereRangesBegin] = [:]
  func rangeThatRead(_ failure: Finding) throws -> NamedRange? {
    guard let failed = failure["reviewed"].flatMap(NamedRange.init(words:)) else { return nil }
    let system = failure.systemOfItsReview
    let its = try begins[system] ?? begin(system)
    begins[system] = its
    return try its.rangeThatRead(failed.tip)
  }
  var said: [String] = []
  var findings: [Finding] = []
  var closed: Set<String> = []
  for finding in change.findings {
    if isAnOpenFailure(finding), let read = try rangeThatRead(finding),
      !standing.contains(where: { $0.id == finding.id && $0.isOpen })
    {
      said.append(
        "\(finding.id) is not raised, as its last commit was reviewed in the range \(read.words)")
    } else {
      findings.append(finding)
    }
  }
  for failure in standing where isAnOpenFailure(failure) {
    // one that this change closes already is left as that has it
    guard !findings.contains(where: { $0.id == failure.id && !$0.isOpen }),
      let read = try rangeThatRead(failure)
    else { continue }
    findings.removeAll { $0.id == failure.id }
    findings.append(failure.closed(.reviewed(range: read.words), at: time))
    closed.insert(failure.id)
  }
  if !closed.isEmpty {
    said.append(
      "closed as reviewed, their last commits being reviewed by now: \(closed.sorted().joined(separator: ", "))"
    )
  }
  return (ChangeOfFindings(findings, proofs: change.proofs, message: change.message), said)
}
