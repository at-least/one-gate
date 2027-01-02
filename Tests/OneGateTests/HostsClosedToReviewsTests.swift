import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func description(closing list: String) -> String {
  "{\n  \"systems\": [\"linux\"],\n  \"hosts-closed-to-reviews\": \(list)\n}\n"
}

private func closing(_ list: String) throws -> [String] {
  try hostsClosedToReviews(ofTheDescription: Data(description(closing: list).utf8))
}

/// The machine's reviewer, which itself cannot work without `hosts`.
private func reviewer(needing hosts: [String] = []) -> Reviewer {
  Reviewer(
    name: "fake", model: "a-model", program: "/bin/sh", words: ["{prompt}"], copied: [],
    marks: [], environment: [:], planPrompt: "/dev/null", rangePrompt: "/dev/null",
    quotaSpent: "QUOTA SPENT", needsHosts: hosts, tell: ["true", "{repository}", "{message}"],
    atOnce: 1)
}

/// A mistaken entry closes nothing, as the file that a sandbox finds a host by knows names alone, each whole, so it is refused
/// with the text to write.
@Test(
  arguments: [
    (
      "API.Example.com", "in small letters, with no scheme, port or path: write \"api.example.com\""
    ),
    ("https://api.example.com", "with no scheme, port or path: write \"api.example.com\""),
    ("https://me@api.example.com:8443/v1?a=b", "path: write \"api.example.com\""),
    ("api.example.com:443", "path: write \"api.example.com\""),
    ("api.example.com/v1", "path: write \"api.example.com\""),
    ("api.example.com.", "path: write \"api.example.com\""),
    (" api.example.com", "path: write \"api.example.com\""),
    ("*.example.com", "knows no *: write each host that it stands for by its whole name"),
    ("*", "knows no *: write each host"),
    ("203.0.113.7", "which is an address, and"), ("203.0.113.7:443", "which is an address, and"),
    ("https://203.0.113.7/v1", "which is an address, and"), ("127.1", "which is an address, and"),
    ("0x7f000001", "which is an address, and"), ("2001:db8::7", "which is an address, and"),
    ("https://[2001:db8::7]:443", "which is an address, and"),
    ("localhost", "which is the sandbox itself"), ("localhost:8080", "which is the sandbox itself"),
    ("api example.com", "write its name as DNS has it"), ("api..example.com", "write its name as"),
    ("-api.example.com", "write its name as DNS has it"), ("kité.example", "write its name as"),
    ("https://", "write its name as DNS has it"),
    (String(repeating: "a", count: 64) + ".example", "write its name as DNS has it"),
  ])
func anEntryThatIsNoHostsNameIsRefusedWithTheTextToWrite(entry: String, said: String) throws {
  let refused = #expect(throws: Refused.self) { _ = try closing("[\"\(entry)\"]") }
  let text = refused?.description ?? ""
  #expect(
    text.hasPrefix("one-gate.json:3: \"hosts-closed-to-reviews\" of the file names \"\(entry)\", "),
    "\(text)")
  #expect(text.contains(said), "\(text)")
  // by the same reader, so that no spelling of a host comes to one list alone, as in great letters or with a dot at its end
  let needed = #expect(throws: Refused.self) { _ = try needing([entry]) }
  let its = needed?.description ?? ""
  #expect(
    its.hasPrefix("review.json's reviewer fake names in its needs-hosts \"\(entry)\", "), "\(its)")
  #expect(its.contains(said), "\(its)")
  #expect(!its.contains("hosts-closed-to-reviews"), "\(its)")
}

/// A text that is no host's by its length alone is told by that length: to look at one of so many combining marks took seconds, and
/// a refusal that repeats it is read by nobody. One that is an address of some length is told how to be shortened all the same.
@Test func aHostThatIsTooLongIsRefusedByItsLengthAndNotRepeated() throws {
  let marks = "a" + String(repeating: "\u{301}\u{316}", count: 30000)
  let says = "a host by a text of 120001 bytes, which is too long: write its name as DNS has it, "
  let closed = #expect(throws: Refused.self) { _ = try closing("[\"a.example\", \"\(marks)\"]") }
  let text = closed?.description ?? ""
  #expect(
    text.contains("\"hosts-closed-to-reviews\" of the file names \(says)"), "\(text.prefix(500))")
  #expect(text.utf8.count < 1000)
  let needed = #expect(throws: Refused.self) { _ = try needing(["a.example", marks]) }
  let its = needed?.description ?? ""
  #expect(its.contains(" names in its needs-hosts \(says)"), "\(its.prefix(500))")
  #expect(its.utf8.count < 1000)
  let address = "https://api.example.com/" + String(repeating: "a", count: 1900)
  let shortened = #expect(throws: Refused.self) { _ = try closing("[\"\(address)\"]") }
  #expect(shortened?.description.hasSuffix(": write \"api.example.com\"") == true)
}

/// The hosts that the entry of a machine's file with `hosts` as its `needs-hosts` gives, nil where it has no such key.
private func needing(_ hosts: [String]?) throws -> [String] {
  var entry: [String: Any] = [
    "name": "fake", "model": "a-model", "program": "/x", "words": ["{prompt}"], "copied": [],
    "marks": [], "environment": [:], "plan-prompt": "/p", "range-prompt": "/r", "quota-spent": "q",
    "tell": ["{repository}", "{message}"], "at-once": 1,
  ]
  entry["needs-hosts"] = hosts
  let agent = try #require(try Reviewer(entry, number: 1, in: "review.json").agent)
  return agent.needsHosts
}

@Test func theHostsThatAReviewerNeedsAreThoseOfItsEntry() throws {
  #expect(try needing(nil) == [])
  #expect(try needing(["a.example", "b.example"]) == ["a.example", "b.example"])
  let twice = #expect(throws: Refused.self) { _ = try needing(["a.example", "a.example"]) }
  #expect(
    twice?.description
      == "review.json's reviewer fake names in its needs-hosts \"a.example\" twice: delete one")
}

/// A reviewer reviews nothing where the default branch closes a host that it needs, a name being that very host alone, and the
/// refusal names both places and what to do.
@Test(arguments: [
  (needs: ["a.example"], closed: "a.example"), (["b.example", "c.example"], "b.example"),
  (["b.example", "a.example"], "b.example, a.example"), ([], nil),
  (["api.a.example", "example", "not-a.example"], nil),
])
func aReviewerThatNeedsAClosedHostReviewsNothing(needs: [String], closed: String?) throws {
  try withAClone(of: ["one-gate.json": description(closing: "[\"a.example\", \"b.example\"]")]) {
    clone, folder in
    let its = reviewer(needing: needs)
    let held = try reviewersWithAHostClosed([its], in: clone)
    guard let closed else {
      #expect(held == [:])
      let its = try closedHosts(
        of: clone, to: its, machinesHosts: "\(folder)/hosts", lookupOrder: "\(folder)/order",
        on: .linux
      ) { _ in }
      #expect(its?.hosts == ["a.example", "b.example"])
      return
    }
    let refused = #expect(throws: Refused.self) {
      _ = try closedHosts(of: clone, to: its, lookupOrder: "\(folder)/order", on: .linux) { _ in }
    }
    let text = refused?.description ?? ""
    #expect(
      text.contains(
        "it cannot work without \(closed), by \"needs-hosts\" of its entry in the machine's file .config/one-gate/review.json, and "
          + "\"hosts-closed-to-reviews\" of one-gate.json of refs/remotes/origin/main at "),
      "\(text)")
    #expect(text.contains("take \(closed) out of \"hosts-closed-to-reviews\" there"), "\(text)")
    #expect(text.contains("give its reviews to a reviewer that does not need"), "\(text)")
    #expect(held == ["fake": text])
  }
}

/// An entry given twice, and a list that is none, are refused, each at its own line and all at once.
@Test(arguments: [
  (
    "[\n\"a.example\",\n\"b.example\",\n\"a.example\"]",
    "one-gate.json:6: \"hosts-closed-to-reviews\" of the file names \"a.example\" twice: delete one"
  ),
  ("[]", "one-gate.json:3: \"hosts-closed-to-reviews\" of the file is a list, empty, and takes"),
  ("\"a.example\"", "is the string \"a.example\", and takes a list that is not empty: write it as"),
  ("[\"a.example\", \"\"]", "holds the string \"\", empty, and takes a list of hosts' names"),
  ("[1,\n\"localhost\"]", "holds the number 1, and takes a list of hosts' names, none empty"),
  ("[1,\n\"localhost\"]", "\none-gate.json:4: "),
])
func aListOfHostsWrittenWrongIsRefused(list: String, said: String) throws {
  let refused = #expect(throws: Refused.self) { _ = try closing(list) }
  #expect(refused?.description.contains(said) == true, "\(refused?.description ?? "")")
}

/// Each host is told in the reviewer's prompt, one word of a command, which the system bounds: a list that could pass that is
/// refused where it is written, and not by a sandbox that does not start, which would be the commits' failure. The mistakes of
/// its entries are not told beside that.
@Test func aListOfMoreHostsThanAPromptHoldsIsRefused() throws {
  let most = (1...hostsClosedToReviewsAtMost).map { "h\($0).example" }
  func list(_ hosts: [String]) -> String {
    "[\(hosts.map { "\"\($0)\"" }.joined(separator: ", "))]"
  }
  #expect(try closing(list(most)) == most)
  let refused = #expect(throws: Refused.self) { _ = try closing(list(["*"] + most)) }
  let text = refused?.description ?? ""
  #expect(
    text.hasPrefix(
      "one-gate.json:3: \"hosts-closed-to-reviews\" of the file names \(most.count + 1) hosts, and takes \(most.count) at the "
        + "most, as a reviewer is told each in its prompt, one word of a command"), "\(text)")
  #expect(!text.contains("\n"), "\(text)")
}

/// The gate's own reader refuses what the reviews do, so that no such list comes to a default branch by a gate that passed.
@Test func theGateRefusesAMistakenHostToo() {
  let text = description(closing: "[\"*.example.com\"]")
  let refused = #expect(throws: Refused.self) {
    _ = try OneGateSteps.description(reading: Data(text.utf8), files: [])
  }
  #expect(
    refused?.description.contains("one-gate.json:3: \"hosts-closed-to-reviews\" of the file names ")
      == true, "\(refused?.description ?? "")")
}

/// The machine's lines stay as they are, in whatever encoding, but for a closed host's name, whose address there the resolver
/// would give beside the one that closes it: of a line that gives other names too those stay.
@Test func theHostsFileOfASandboxHasTheMachinesLinesAndClosesEachHost() {
  let machines =
    Data(
      """
      # the machine's own
      127.0.0.1\tlocalhost
      ::1 localhost ip6-localhost

      192.0.2.1  API.Example.com   other  other.example # api.example.com stands here
      192.0.2.2 api.example.com
      192.0.2.3 api.example.com.
      192.0.2.4 not-api.example.com api.example.com.other

      """.utf8) + [0x23, 0xE9, 0x0A] + Data("192.0.2.5\tb.example\r".utf8)
  let made = hostsFile(of: machines, closing: ["api.example.com", "b.example"])
  let wanted =
    Data(
      """
      # the machine's own
      127.0.0.1\tlocalhost
      ::1 localhost ip6-localhost

      192.0.2.1 other other.example # api.example.com stands here
      192.0.2.4 not-api.example.com api.example.com.other

      """.utf8) + [0x23, 0xE9, 0x0A]
    + Data(
      """
      0.0.0.0 api.example.com api.example.com.
      :: api.example.com api.example.com.
      0.0.0.0 b.example b.example.
      :: b.example b.example.

      """.utf8)
  #expect(made == wanted, "\(String(decoding: made, as: UTF8.self))")
}

/// A machine's file with no end of its last line, one with, and none at all: nothing of it is joined to a line that closes.
@Test(arguments: [("192.0.2.1 a", "192.0.2.1 a\n"), ("192.0.2.1 a\n", "192.0.2.1 a\n"), ("", "")])
func theLinesThatCloseAHostStandAlone(machines: String, kept: String) {
  let made = hostsFile(of: Data(machines.utf8), closing: ["b.example"])
  #expect(
    String(decoding: made, as: UTF8.self)
      == "\(kept)0.0.0.0 b.example b.example.\n:: b.example b.example.\n")
}

/// The file holds a host only where nothing else is asked before it, nor after it once it answered.
@Test(
  arguments: [
    ("hosts: files dns", nil),
    ("  hosts :\tfiles mdns4_minimal [NOTFOUND=return] dns # dns first", nil),
    ("passwd: files\nhosts: files\n", nil),
    ("hosts: dns files", "says hosts: dns files"),
    ("hosts: resolve [!UNAVAIL=return] files dns", "says hosts: resolve"),
    ("hosts: files [SUCCESS=continue] dns", "says hosts: files ["),
    ("hosts: files[SUCCESS=continue] dns", "says hosts: files["),
    ("hosts: files dns\nhosts: dns files", "says hosts: dns files"),
    ("hosts:", "says hosts:"), ("hosts: # files", "says hosts:"),
    ("hosts files dns", nil), ("hosts\t: :files", nil), ("HOSTS: dns\nhosts: files", nil),
    ("hosts dns files", "says hosts dns files"),
    ("hosts: files dns\nhosts dns files", "says hosts dns files"),
    ("hosts dns\r\nhosts: files\r\n", "says hosts dns"), ("hostsx: files", "has no line of hosts"),
    ("#hosts: files dns\nnetworks: files", "has no line of hosts"), (nil, "is not there"),
  ] as [(String?, String?)])
func aResolverThatAsksAnythingBeforeTheHostsFileIsTold(order: String?, said: String?) {
  let why = whyTheHostsFileIsNotAskedFirst(by: order)
  if let said { #expect(why?.hasPrefix(said) == true, "\(why ?? "")") } else { #expect(why == nil) }
}

/// What `closedHosts` says as it reads the lists.
private final class Said {
  var lines: [String] = []
  func say(_ line: Line) {
    switch line {
    case .passed(let text), .failed(let text): lines.append(text)
    }
  }
  var text: String { lines.joined(separator: "\n") }
}

/// `work` is given a clone whose origin has `files` on its default branch, and a folder for the machine's own files.
private func withAClone(
  of files: [String: String], _ work: (_ clone: String, _ folder: String) throws -> Void
) throws {
  try inRepository(files.merging(["README.md": "a\n"]) { $1 }) { clone in
    let folder = "\(clone)/.."
    let origin = "\(folder)/origin.git"
    try git(["clone", "--quiet", "--bare", clone, origin], in: clone)
    try git(["remote", "add", "origin", origin], in: clone)
    try git(["fetch", "--quiet", "origin"], in: clone)
    try git(["remote", "set-head", "origin", "main"], in: clone)
    try write(["hosts": "192.0.2.1 a.example kite\n", "order": "hosts: files dns\n"], in: folder)
    try work(clone, folder)
  }
}

/// A repository that closes no host is reviewed as before, whatever the machine's resolver asks, and the run says at which
/// branch and commit it read so, as a clone may hold an older default branch than origin's.
@Test(arguments: [[:], ["one-gate.json": "{\n  \"systems\": [\"linux\"]\n}\n"]])
func aRepositoryWithNoListClosesNoHost(files: [String: String]) throws {
  try withAClone(of: files) { clone, folder in
    try write(["order": "hosts: dns files\n"], in: folder)
    let said = Said()
    #expect(
      try closedHosts(
        of: clone, to: reviewer(), lookupOrder: "\(folder)/order", on: .linux, say: said.say)
        == nil)
    let tip = try gitAnswer(["rev-parse", "refs/remotes/origin/main"], in: clone)
    #expect(said.lines.count == 1, "\(said.text)")
    #expect(
      said.text.contains(
        "one-gate review: no host is closed to this review, as none is listed in one-gate.json of refs/remotes/origin/main at "
          + tip.prefix(12)), "\(said.text)")
  }
}

/// The list is origin's default branch's: what the checkout's files and its own commits say, of which one may be under review,
/// counts for nothing. The reviewer is told the hosts, that nothing answers by intent, and what to do with a point that hangs on
/// one.
@Test func theHostsAreThoseOfOriginsDefaultBranch() throws {
  try withAClone(of: ["one-gate.json": description(closing: "[\"a.example\", \"b.example\"]")]) {
    clone, folder in
    try write(["one-gate.json": description(closing: "[\"b.example\"]")], in: clone)
    try commit("A host is taken out", in: clone)
    let said = Said()
    let closed = try #require(
      try closedHosts(
        of: clone, to: reviewer(), machinesHosts: "\(folder)/hosts", lookupOrder: "\(folder)/order",
        on: .linux,
        say: said.say))
    #expect(closed.hosts == ["a.example", "b.example"])
    #expect(
      said.text.contains(
        "closed to this review are the hosts a.example, b.example, by one-gate.json of refs/remotes/origin/main at "
      ),
      "\(said.text)")
    #expect(
      String(decoding: closed.file, as: UTF8.self)
        == "192.0.2.1 kite\n0.0.0.0 a.example a.example.\n:: a.example a.example.\n"
        + "0.0.0.0 b.example b.example.\n:: b.example b.example.\n")
    for said in [
      "on its default branch: a.example, b.example. ", "nothing answers at their names, by intent",
      "Run no test and no script against them in another way", "is reported as not checked",
    ] { #expect(closed.told.contains(said), "\(closed.told)") }
  }
}

/// On a machine whose resolver asks DNS first the sandbox's file would hold nothing, so no review begins there.
@Test(arguments: ["hosts: dns files\n", nil])
func aMachineWhoseResolverDoesNotAskTheFilesFirstBeginsNoSuchReview(order: String?) throws {
  try withAClone(of: ["one-gate.json": description(closing: "[\"a.example\"]")]) { clone, folder in
    let file = "\(folder)/order"
    try FileManager.default.removeItem(atPath: file)
    if let order { try write(["order": order], in: folder) }
    let refused = #expect(throws: Refused.self) {
      _ = try closedHosts(of: clone, to: reviewer(), lookupOrder: file, on: .linux) { _ in }
    }
    let text = refused?.description ?? ""
    #expect(
      text.contains("so none is begun: \(file) \(order == nil ? "is not" : "says")"), "\(text)")
    #expect(text.contains("closes a.example to the reviews of \(clone)"), "\(text)")
    #expect(text.contains("as hosts: files dns"), "\(text)")
  }
}

/// A file of the machine's that stands and is not read is told by its name, and that no review was begun: what it holds could
/// be what opens a closed host.
@Test(arguments: ["hosts", "order"])
func aFileOfTheMachineThatIsNotReadBeginsNoSuchReview(name: String) throws {
  try withAClone(of: ["one-gate.json": description(closing: "[\"a.example\"]")]) { clone, folder in
    let file = "\(folder)/\(name)"
    try FileManager.default.removeItem(atPath: file)
    // a folder is read by nobody, by root neither
    try FileManager.default.createDirectory(atPath: file, withIntermediateDirectories: false)
    let refused = #expect(throws: Refused.self) {
      _ = try closedHosts(
        of: clone, to: reviewer(), machinesHosts: "\(folder)/hosts", lookupOrder: "\(folder)/order",
        on: .linux
      ) { _ in }
    }
    let text = refused?.description ?? ""
    #expect(text.contains("so no review was begun: \(file) was not read, as the system"), "\(text)")
    #expect(text.contains("so mend what keeps this process from it"), "\(text)")
  }
}

/// Takes the object that holds `one-gate.json` of `commit` out of the clone.
private func loseTheList(of commit: String, in clone: String) throws {
  let lost = try gitAnswer(["rev-parse", "\(commit):one-gate.json"], in: clone)
  try FileManager.default.removeItem(
    atPath: "\(clone)/.git/objects/\(lost.prefix(2))/\(lost.dropFirst(2))")
}

/// What git cannot read is the clone's fault: to mend the branch and push it would change nothing.
@Test func aListThatGitDoesNotReadIsToldAsTheClonesFault() throws {
  try withAClone(of: ["one-gate.json": description(closing: "[\"a.example\"]")]) { clone, folder in
    try loseTheList(of: "origin/main", in: clone)
    let refused = #expect(throws: Refused.self) {
      _ = try closedHosts(of: clone, to: reviewer(), lookupOrder: "\(folder)/order", on: .linux) {
        _ in
      }
    }
    let text = refused?.description ?? ""
    #expect(
      text.contains(
        "so none is begun, as git does not read one-gate.json of refs/remotes/origin/main at "),
      "\(text)")
    #expect(text.contains("git fsck run there names what the clone lacks"), "\(text)")
    #expect(!text.contains("mend it on that branch"), "\(text)")
  }
}

/// `work` is given a clone whose origin has `later` in its one-gate.json, and the commit before that, which has `first`.
private func withARange(
  from first: String, to later: String,
  _ work: (_ clone: String, _ folder: String, _ begins: String) throws -> Void
) throws {
  try withAClone(of: ["one-gate.json": first]) { clone, folder in
    let begins = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try write(["one-gate.json": later], in: clone)
    try commit("The list is another", in: clone)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: clone)
    try git(["fetch", "--quiet", "origin"], in: clone)
    try work(clone, folder, begins)
  }
}

/// A list written wrong where a range begins stays so for good, and would keep each later commit from its review: it is passed
/// over, and said. Where git does not read it nothing is known of it, and the clone can be mended.
@Test func aListWrittenWrongWhereARangeBeginsIsPassedOverAndSaid() throws {
  try withARange(
    from: description(closing: "[\"*.example\"]"), to: description(closing: "[\"a.example\"]")
  ) { clone, folder, begins in
    let said = Said()
    func closed() throws -> ClosedHosts? {
      try closedHosts(
        of: clone, to: reviewer(), beginsAfter: [begins], machinesHosts: "\(folder)/hosts",
        lookupOrder: "\(folder)/order", on: .linux, say: said.say)
    }
    #expect(try closed()?.hosts == ["a.example"])
    #expect(
      said.text.contains(
        "one-gate.json of \(begins.prefix(12)), where the range begins, closes no host to this review, as no later commit could "
          + "mend it: "), "\(said.text)")
    #expect(said.text.contains("names \"*.example\""), "\(said.text)")
    try loseTheList(of: begins, in: clone)
    let refused = #expect(throws: Refused.self) { _ = try closed() }
    #expect(
      refused?.description.contains("git does not read one-gate.json of \(begins.prefix(12))")
        == true,
      "\(refused?.description ?? "")")
  }
}

/// A host that the reviewer needs is closed by the default branch's list alone, or a list that was mended would keep each range that
/// begins before that from its review for good. Every other host stays closed by both.
@Test(arguments: [
  (needs: ["a.example"], closed: ["c.example", "b.example"], opened: "a.example"),
  (["a.example", "b.example"], ["c.example"], "a.example, b.example"),
  ([], ["c.example", "a.example", "b.example"], nil),
])
func aNeededHostThatWasClosedWhereTheRangeBeginsIsOpen(
  needs: [String], closed: [String], opened: String?
) throws {
  try withARange(
    from: description(closing: "[\"a.example\", \"b.example\"]"),
    to: description(closing: "[\"c.example\"]")
  ) { clone, folder, begins in
    let said = Said()
    let its = try closedHosts(
      of: clone, to: reviewer(needing: needs), beginsAfter: [begins],
      machinesHosts: "\(folder)/hosts", lookupOrder: "\(folder)/order", on: .linux, say: said.say)
    #expect(its?.hosts == closed)
    let line =
      "closed them where the range begins, at \(begins.prefix(12)), are the hosts \(opened ?? ""), as fake cannot work without them"
    #expect(said.text.contains(line) == (opened != nil), "\(said.text)")
  }
}

/// The lists of a range's two ends together may be longer than one may be: the prompt, one word of a command, names no more
/// than one list holds, and the sandbox's file has each.
@Test func thePromptNamesNoMoreHostsThanOneListHolds() throws {
  func list(_ letter: String) -> String {
    let hosts = (1...hostsClosedToReviewsAtMost).map { "\"\(letter)\($0).example\"" }
    return description(closing: "[\(hosts.joined(separator: ", "))]")
  }
  try withARange(from: list("a"), to: list("b")) { clone, folder, begins in
    let closed = try #require(
      try closedHosts(
        of: clone, to: reviewer(), beginsAfter: [begins], machinesHosts: "\(folder)/hosts",
        lookupOrder: "\(folder)/order", on: .linux
      ) { _ in })
    #expect(closed.hosts.count == 2 * hostsClosedToReviewsAtMost)
    #expect(closed.told.contains("b1.example, "))
    #expect(!closed.told.contains("a1.example"), "\(closed.told)")
    #expect(
      closed.told.contains(
        "b100.example, and 100 more, which /etc/hosts gives the address 0.0.0.0. "),
      "\(closed.told)")
    #expect(
      String(decoding: closed.file, as: UTF8.self).contains("0.0.0.0 a1.example a1.example.\n"))
  }
}

/// A file of the machine at a place that a review has a mount of its own for is bound no more, as systemd would take one of the
/// two and say nothing.
@Test func aSandboxHasOneFileOfHostsItsOwnWhereHostsAreClosed() throws {
  func words(_ mounts: [Mount]) throws -> [String] {
    try ReviewSandbox(
      unit: "one-gate-review-1-a", home: "/home/kite", mounts: mounts, workdir: "/",
      path: "/usr/bin",
      variables: [], ofTheManager: [], bound: 60
    ).words(["fake"])
  }
  func holding(_ words: [String]) -> [String] { words.filter { $0.contains("/etc/hosts") } }
  let machines = try #require(holding(try words([])).first)
  #expect(machines.hasPrefix("BindReadOnlyPaths=/usr "))
  #expect(machines.contains(" -/etc/hosts "))
  let own = Mount(on: "/a/hosts", at: "/etc/hosts", readOnly: true)
  #expect(holding(try words([own])) == ["BindReadOnlyPaths=/a/hosts:/etc/hosts"])
  #expect(try words([own]).contains(machines.replacing(" -/etc/hosts", with: "")))
  // a folder above it is another place, whose mount systemd makes first
  #expect(try words([Mount.shown("/etc"), own]).contains("BindReadOnlyPaths=/a/hosts:/etc/hosts"))
  for twice in ["/etc/hosts", "//etc/hosts", "/etc/./hosts", "/etc/hosts/"] {
    let refused = #expect(throws: Refused.self) { _ = try words([own, Mount.shown(twice)]) }
    let text = refused?.description ?? ""
    #expect(
      text.hasPrefix(
        "a review's sandbox would have two mounts at /etc/hosts, of which systemd takes one"),
      "\(text)")
    #expect(text.contains("take the path out of it"), "\(text)")
  }
  #expect(throws: Refused.self) { _ = try words([own, Mount.shown("/etc/ssl/../hosts")]) }
}

/// What each sandbox has a mount of OneGate's own at is no path of the machine's file, which is refused as it is read: of the
/// two systemd would take one and say nothing, so that a closed host could be open.
@Test(
  arguments: ReviewSandbox.Place.allCases.map(\.rawValue) + [
    "//etc/hosts", "/etc/./hosts", "/etc/hosts/",
  ])
func aShownPathThatASandboxHasByItselfIsRefusedAsTheFileIsRead(path: String) throws {
  let refused = #expect(throws: Refused.self) { _ = try machineFile(showing: [path]) }
  let text = refused?.description ?? ""
  #expect(
    text.contains("\"shown\" names \(path), where each review's sandbox has a mount"), "\(text)")
  #expect(text.hasSuffix("take the path out of \"shown\""), "\(text)")
}

@Test func aShownPathGivenTwiceIsRefusedAndAFolderAboveTheHostsFileIsNot() throws {
  #expect(try machineFile(showing: ["/etc", "/opt/a"]).shown == ["/etc", "/opt/a"])
  let refused = #expect(throws: Refused.self) {
    _ = try machineFile(showing: ["/opt/a", "/opt//a/"])
  }
  #expect(refused?.description.contains("names /opt/a twice: take one out") == true)
}

/// The home folder has a mount of the review's own as well, and is known once the machine is looked at, before a review begins.
@Test func aShownHomeFolderIsRefusedBeforeAReviewBegins() throws {
  try inFolder { home in
    let reviewer = Reviewer(
      name: "fake", model: "a-model", program: "/bin/sh", words: ["{prompt}"], copied: [],
      marks: [], environment: [:], planPrompt: "/dev/null", rangePrompt: "/dev/null",
      quotaSpent: "QUOTA SPENT", tell: ["true", "{repository}", "{message}"], atOnce: 1)
    let refused = #expect(throws: Refused.self) {
      try refuseFilesThatAreMissing(for: [reviewer], shown: ["\(home)/"], home: home)
    }
    #expect(
      refused?.description.contains("names \(home)/, the home folder, in whose place") == true,
      "\(refused?.description ?? "")")
  }
}

/// The machine's file whose reviews are shown `paths`.
private func machineFile(showing paths: [String]) throws -> ReviewMachineFile {
  try inFolder { home in
    let list = paths.map { "\"\($0)\"" }.joined(separator: ", ")
    try write([".config/one-gate/review.json": "{\"shown\": [\(list)]}\n"], in: home)
    return try ReviewMachineFile(home: home)
  }
}

/// On macOS a repository that closes a host has no review begun, which is told of its sandbox and of no file that macOS has not;
/// one that closes none is reviewed there.
@Test(arguments: [GateSystem.linux, .macOS])
func aHostIsClosedByLinuxsSandboxAloneAndRefusedOnMacOS(system: GateSystem) throws {
  func closed(by text: String) throws -> ClosedHosts? {
    var held: ClosedHosts?
    try withAClone(of: ["one-gate.json": text]) { clone, folder in
      held = try closedHosts(
        of: clone, to: reviewer(), machinesHosts: "\(folder)/hosts",
        lookupOrder: "\(folder)/no-order", on: system
      ) { _ in }
    }
    return held
  }
  #expect(try closed(by: "{\n  \"systems\": [\"linux\"]\n}\n") == nil)
  let refused = #expect(throws: Refused.self) {
    _ = try closed(by: description(closing: "[\"a.example\", \"b.example\"]"))
  }
  let text = refused?.description ?? ""
  switch system {
  case .linux: #expect(text.contains("/no-order is not"), "\(text)")
  case .macOS:
    #expect(
      text.hasPrefix(
        "\"hosts-closed-to-reviews\" of one-gate.json closes a.example, b.example to the reviews of this repository, and "
          + "macOS's sandbox-exec cannot give one review an /etc/hosts of its own"), "\(text)")
    #expect(text.hasSuffix("have it reviewed on Linux"), "\(text)")
    #expect(!text.contains("-order"), "\(text)")
  }
}
