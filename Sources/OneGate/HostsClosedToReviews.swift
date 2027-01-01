import Foundation

/// What keeps a review in its sandbox from the hosts that the repository closes to every review: the sandbox's /etc/hosts is a
/// file of the review's own, by which the system's resolver gives each of them an address on which nothing answers.
struct ClosedHosts: Equatable {
  /// Their names, one at the least: those that origin's default branch lists, then those listed only where the range begins.
  let hosts: [String]
  /// The commits that a range begins after whose list was read too; none for a plan and a part.
  let rangeBeginsAfter: [String]
  /// The bytes of the sandbox's /etc/hosts.
  let file: Data

  /// What a reviewer is told of them, whatever it reviews, a paragraph of its prompt. A prompt is one word of a command, so of
  /// the lists of several commits together it names no more than one list may hold.
  var told: String {
    let named = hosts.prefix(hostsClosedToReviewsAtMost).joined(separator: ", ")
    let more = hosts.count - hostsClosedToReviewsAtMost
    return """
      These hosts are closed to every review of this repository, by "\(DescriptionKey.hostsClosedToReviews.rawValue)" of \
      \(descriptionFile) on its default branch\(rangeBeginsAfter.isEmpty ? "" : ", as it is or as it was where the range begins"): \
      \(named)\(more > 0 ? ", and \(more) more, which \(ReviewSandbox.Place.hosts.rawValue) gives the address 0.0.0.0" : ""). In \
      your sandbox nothing answers at their names, by intent: that is no fault of what you review. Run no test and no script \
      against them in another way either, as by an address, by a DNS server that you ask yourself, or through a host in between. \
      A point that only a request to one of them could settle is reported as not checked, with that reason.
      """
  }
}

/// Why `reviewer` reviews nothing of a repository whose list on its default branch, read at `readAt`, closes the hosts `closed`:
/// nil where it needs none of them. Both lists have a host by one spelling alone (`whatIsWrong`), so the same text is the same
/// host. A host that is needed by its address stands in neither. Nothing is opened for it, as the list is the repository's.
private func whyClosedTo(_ reviewer: Reviewer, _ closed: [String], readAt: String) -> String? {
  let needed = (reviewer.agent?.needsHosts ?? []).filter(closed.contains)
  guard !needed.isEmpty else { return nil }
  let hosts = needed.joined(separator: ", ")
  let key = DescriptionKey.hostsClosedToReviews.rawValue
  return
    "\(reviewer.name) reviews nothing of this repository, as it cannot work without \(hosts), by \"\(Reviewer.needsHosts)\" of its "
    + "entry in the machine's file \(reviewFileInHome), and \"\(key)\" of \(descriptionFile) of \(readAt) closes "
    + "\(hosts) to every review: take \(hosts) out of \"\(key)\" there and push it, or, where the repository means it, give its "
    + "reviews to a reviewer that does not need \(needed.count == 1 ? "that host" : "those hosts")"
}

/// Of `reviewers` those that review nothing of `clone`'s repository, each by its name with why, as origin's default branch was
/// fetched last. None where that branch's list is written wrong, which is each review's to say as it begins.
func reviewersWithAHostClosed(_ reviewers: [Reviewer], in clone: String) throws -> [String: String]
{
  guard reviewers.contains(where: { $0.agent?.needsHosts.isEmpty == false }) else { return [:] }
  let (branch, tip) = try defaultBranch(of: clone)
  let readAt = "\(branch) at \(tip.prefix(12))"
  guard case .success(let closed) = try hostsListed(at: tip, called: readAt, in: clone) else {
    return [:]
  }
  var held: [String: String] = [:]
  for reviewer in reviewers { held[reviewer.name] = whyClosedTo(reviewer, closed, readAt: readAt) }
  return held
}

/// Why no review of a repository that closes `hosts` begins on macOS: a name is looked up there in the machine's own /etc/hosts,
/// over which its sandbox puts no other, so the reviewer would reach them.
func whyMacOSClosesNoHost(_ hosts: [String]) -> String {
  "\"\(DescriptionKey.hostsClosedToReviews.rawValue)\" of \(descriptionFile) closes \(hosts.joined(separator: ", ")) to the reviews of this repository, and "
    + "macOS's sandbox-exec cannot give one review an /etc/hosts of its own, by which they would be closed: no review of it is "
    + "begun on macOS: have it reviewed on Linux"
}

/// The hosts that `clone`'s repository closes to its reviews, for a review by `reviewer` that is about to begin there, once origin
/// was fetched: nil where it closes none. Which list was read is said either way, by its branch and commit. It is that of origin's
/// default branch as it is now, and for a range those of the commits that it `beginsAfter` too, as that branch holds each commit
/// of a range: so none of them frees itself by the entry that it takes out, which stands until the next range. Of a host that the
/// reviewer needs itself the default branch's list as it is now decides alone, and it is said where one was closed at the
/// beginning: without it no review of that range could be made, and a list that was mended would keep it so for good. The commit
/// under review is asked for none.
///
/// Refused, so that no review begins, where the branch closes a host that the reviewer needs itself (`whyClosedTo`); where the
/// branch's file is no JSON or its list is written wrong, as that is a fault of the
/// default branch and none of what is to be reviewed, whose failure would be noted on origin and wait a day though the list was
/// mended; where git cannot read it in the clone; and where this machine's resolver would not go by the sandbox's file, or one
/// of the machine's own files is not read. A list written wrong where a range begins is passed over, and said, as no later
/// commit could mend it. On macOS, by `system`, a list that closes a host lets no review begin (`whyMacOSClosesNoHost`).
/// `machinesHosts` and `lookupOrder` are the machine's own files.
func closedHosts(
  of clone: String, to reviewer: Reviewer, beginsAfter: [String] = [],
  machinesHosts: String = "/etc/hosts",
  lookupOrder: String = "/etc/nsswitch.conf", on system: GateSystem = .current,
  say: (Line) -> Void
) throws -> ClosedHosts? {
  let (branch, tip) = try defaultBranch(of: clone)
  let readAt = "\(branch) at \(tip.prefix(12))"
  var hosts: [String]
  switch try hostsListed(at: tip, called: readAt, in: clone) {
  case .success(let listed): hosts = listed
  case .failure(let wrong):
    throw Refused(
      "which hosts are closed to the reviews of \(clone) is not known, so none is begun, as \(descriptionFile) of \(readAt) "
        + "does not say: \(wrong)\nmend it on that branch and push it, then run the command again")
  }
  if let why = whyClosedTo(reviewer, hosts, readAt: readAt) { throw Refused(why) }
  /// Whether the default branch has opened a host since the range began that the reviewer needs.
  func isOpenedSince(_ host: String) -> Bool {
    !hosts.contains(host) && reviewer.agent?.needsHosts.contains(host) == true
  }
  var opened: [String] = []
  var readWhereItBegins: [String] = []
  for commit in beginsAfter {
    let begins = "\(commit.prefix(12)), where the range begins"
    switch try hostsListed(at: commit, called: begins, in: clone) {
    case .success(let listed):
      opened += listed.filter { isOpenedSince($0) && !opened.contains($0) }
      hosts += listed.filter { !hosts.contains($0) && !isOpenedSince($0) }
      readWhereItBegins.append(commit)
    case .failure(let wrong):
      say(
        .passed(
          "one-gate review: \(descriptionFile) of \(begins), closes no host to this review, as no later commit could mend it: "
            + onOneLineWithoutKeys(wrong.description)))
    }
  }
  let begins = readWhereItBegins.map { String($0.prefix(12)) }.joined(separator: ", ")
  if !opened.isEmpty {
    say(
      .passed(
        "one-gate review: open to this review, though \(descriptionFile) closed them where the range begins, at \(begins), are the hosts "
          + "\(opened.joined(separator: ", ")), as \(reviewer.name) cannot work without them, by \"\(Reviewer.needsHosts)\" of its "
          + "entry in the machine's file, and \(readAt) closes them no more"))
  }
  guard !hosts.isEmpty else {
    say(
      .passed(
        "one-gate review: no host is closed to this review, as none is listed in \(descriptionFile) of \(readAt)"
          + (begins.isEmpty
            ? "" : ", nor \(opened.isEmpty ? "" : "another ")where the range begins, at \(begins)"))
    )
    return nil
  }
  if system == .macOS { throw Refused(whyMacOSClosesNoHost(hosts)) }
  func ofTheMachine(_ path: String) throws -> Data? {
    do throws(NotRead) { return try bytesIfThere(ofFile: path) } catch {
      throw Refused(
        "\(readAt) closes hosts to the reviews of \(clone), for which this machine's \(path) is read, so no review was begun: "
          + "\(error)")
    }
  }
  let order = try ofTheMachine(lookupOrder).map { String(decoding: $0, as: UTF8.self) }
  if let why = whyTheHostsFileIsNotAskedFirst(by: order) {
    throw Refused(
      "\(readAt) closes \(hosts.joined(separator: ", ")) to the reviews of \(clone), by the file /etc/hosts of a review's "
        + "sandbox, and on this machine that would hold nothing, so none is begun: \(lookupOrder) \(why): write its line of hosts "
        + "with files first and no [ ] after it, as hosts: files dns")
  }
  let file = hostsFile(of: try ofTheMachine(machinesHosts) ?? Data(), closing: hosts)
  say(
    .passed(
      "one-gate review: closed to this review are the hosts \(hosts.joined(separator: ", ")), by \(descriptionFile) of "
        + readAt + (begins.isEmpty ? "" : " and of where the range begins, at \(begins)")))
  return ClosedHosts(hosts: hosts, rangeBeginsAfter: readWhereItBegins, file: file)
}

/// The list as `commit` of `clone` has it, none where that has no `one-gate.json`, or what is wrong with the file. Refused where
/// git does not read it, as nothing is known of the file then, and the clone is to be mended.
private func hostsListed(at commit: String, called name: String, in clone: String) throws
  -> Result<[String], Refused>
{
  let text: String
  do {
    // it fails where the clone lacks the tree, of which a git rev-parse says as of a file that is not there
    let listed = try answer(
      git(["ls-tree", "--format=%(objecttype)", commit, "--", descriptionFile]), in: clone)
    if listed.isEmpty { return .success([]) }
    guard listed == "blob" else {
      return .failure(Refused("\(descriptionFile) is a \(listed) and no file"))
    }
    text = try answer(git(["cat-file", "blob", "\(commit):\(descriptionFile)"]), in: clone)
  } catch {
    try refuseIfInterrupted()
    throw Refused(
      "which hosts are closed to the reviews of \(clone) is not known, so none is begun, as git does not read "
        + "\(descriptionFile) of \(name) in that clone: \(error)\n\(try mendOfWhatIsLacking(in: clone))"
    )
  }
  return Result { () throws(Refused) in
    try hostsClosedToReviews(ofTheDescription: Data(text.utf8))
  }
}

/// Why a resolver that goes by `order`, the text of /etc/nsswitch.conf, may give a host of /etc/hosts another address than that
/// file does; nil where the file is asked before anything else and what it answers is the end of it. Whatever stands before it
/// could answer first, and an action in brackets after it can have the next be asked all the same. A line is read as the C
/// library reads it: its first word is the database, and the colon after that may be left out.
func whyTheHostsFileIsNotAskedFirst(by order: String?) -> String? {
  guard let order else { return "is not there" }
  let lines = order.unicodeScalars.split(separator: "\n").map {
    String($0.prefix { $0 != "#" }).trimmingCharacters(in: .whitespacesAndNewlines)
  }.filter { $0.prefix { !$0.isWhitespace && $0 != ":" } == "hosts" }
  if lines.isEmpty { return "has no line of hosts" }
  // of several each, so that it is all one which of them the resolver goes by
  let wrong = lines.first { line in
    let asked = line.dropFirst("hosts".count).drop { $0.isWhitespace || $0 == ":" }
      .replacing("[", with: " [").split(whereSeparator: \.isWhitespace)
    return asked.first != "files" || asked.dropFirst().first?.hasPrefix("[") == true
  }
  return wrong.map { "says \($0)" }
}

/// The machine's /etc/hosts, `machines`, with `hosts` closed: its lines as they are, but for the names of those hosts, as the
/// resolver gives the address of an earlier line too; and after them each host at 0.0.0.0 and at ::. The name stands there with
/// a dot at its end too, by which it is the same host, and which the resolver looks for as it is written.
func hostsFile(of machines: Data, closing hosts: [String]) -> Data {
  let closed = Set(hosts.flatMap { [$0, "\($0)."] })
  let lineEnd = UInt8(ascii: "\n")
  var made = Data()
  // by bytes, as a comment may be of any encoding
  for line in machines.split(separator: lineEnd, omittingEmptySubsequences: false) {
    guard let kept = withoutNames(closed, in: line) else { continue }
    made.append(kept)
    made.append(lineEnd)
  }
  // what follows the last line's end is no line
  if machines.isEmpty || machines.last == lineEnd { made.removeLast() }
  for host in hosts {
    for address in ["0.0.0.0", "::"] { made.append(Data("\(address) \(host) \(host).\n".utf8)) }
  }
  return made
}

/// `line` of a hosts file without the names that are `closed`, in letters of either case: as it is where it has none of them, nil
/// where it gives no other name.
private func withoutNames(_ closed: Set<String>, in line: Data) -> Data? {
  let end = line.firstIndex(of: UInt8(ascii: "#")) ?? line.endIndex
  // the C library's isspace
  let words = line[..<end].split { $0 == 32 || (9...13).contains($0) }
  let names = words.dropFirst()
  let kept = names.filter { !closed.contains(String(decoding: $0, as: UTF8.self).lowercased()) }
  if kept.count == names.count { return line }
  guard !kept.isEmpty else { return nil }
  let comment = line[end...]
  return Data((words.prefix(1) + kept).joined(separator: [32]))
    + (comment.isEmpty ? comment : [32] + comment)
}
