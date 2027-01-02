import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

@Test(arguments: [
  ("Co-Authored-By: agy (gemini-4-neon high)", "agy", true),
  ("co-authored-by:AGY", "agy", true),
  ("Co-Authored-By: Gemini 4 Neon <a@example.com>", "gemini", true),
  ("Co-Authored-By: Agyness <a@example.com>", "agy", false),
  ("Co-Authored-By: agy_2", "agy", false),
  ("Co-Authored-By: Claude of agy", "agy", false),
  ("Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>", "Claude Opus", true),
  ("Co-Authored-By:", "agy", false),
])
func anAttributionLineNamesAWriterByTheWholeWordsItsNameBeginsWith(
  line: String, word: String, isNamed: Bool
) {
  #expect(names(line, writer: word) == isNamed)
}

/// Of a message's last paragraph alone, however few of its lines are trailers, as the body may quote such a line.
@Test func theAttributionLinesOfACommitAreThoseOfItsLastParagraph() throws {
  let agy = "Co-Authored-By: agy (gemini-4-neon high)"
  let messages = [
    "One\n\n\(agy)", "Two\n\n\(agy)\n\nThe body quotes it.", "Three",
    "Four\n\nGate: one-gate test\nWords that are no trailer,\nand more of them,\nand more\n\(agy)\nCo-authored-by: Claude",
  ]
  try inRepository(["a.txt": "a\n"]) { checkout in
    let commits = try messages.map { message in
      try git(["commit", "--quiet", "--allow-empty", "--message", message], in: checkout)
      return try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    }
    let read = try attributed(commits, in: checkout)
    #expect(read.map(\.commit) == commits)
    #expect(read.map(\.lines) == [[agy], [], [], [agy, "Co-authored-by: Claude"]])
  }
}

/// A line of a commit's message is held to `bytesOfALineOfAMessage` bytes and the attribution lines of a commit to
/// `attributionLinesOfACommit`, whatever stands in the repository, and the name of a writer, which stands at the beginning of
/// its line, is read from a cut line as from a whole one. A line of combining marks is read by its bytes: a text's `hasPrefix`
/// walks such a line in time that grows with the square of its length, so the bound of time holds where that is not so.
@Test func anOversizedMessageIsReadInBoundedMemoryAndInLittleTime() throws {
  let agy = "Co-Authored-By: agy (gemini-4-neon high)"
  let huge = "Co-Authored-By: xxx (a-model " + String(repeating: "x", count: 20 * 1024 * 1024)
  let marks = "a" + String(repeating: "\u{0327}\u{0301}", count: 240_000)
  let many = (1...(attributionLinesOfACommit + 1)).map { "Co-Authored-By: writer\($0)" }
  try inRepository(["a.txt": "a\n"]) { checkout in
    // by a file, as Linux starts no program with a word of 128 KiB
    func committed(_ message: String) throws -> String {
      let file = "\(checkout)/.git/message"
      try Data(message.utf8).write(to: URL(fileURLWithPath: file))
      try git(["commit", "--quiet", "--allow-empty", "--file", file], in: checkout)
      return try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    }
    let commits = try [
      committed("\(marks)\n\n\(agy)"),
      committed("Two\n\n\(huge)\n\(agy)\nCo-Authored-By: Gemini"),
      committed("Three\n\n\(many.joined(separator: "\n"))"),
    ]
    let began = ContinuousClock.now
    let read = try attributed(commits, in: checkout)
    let took = ContinuousClock.now - began
    #expect(took < .seconds(10), "attributed took \(took)")
    #expect(read.map(\.commit) == commits)
    #expect(read[0].lines == [agy])
    let cut = try #require(read[1].lines.first)
    #expect(cut.utf8.count == bytesOfALineOfAMessage)
    #expect(cut.hasPrefix("Co-Authored-By: xxx (a-model xxxx"))
    #expect(read[1].lines.dropFirst() == [agy, "Co-Authored-By: Gemini"])
    #expect(read[1].line(ofAWriterIn: ["xxx"]) == cut)
    #expect(read[1].line(ofAWriterIn: ["agy"]) == agy)
    #expect(read[2].lines.count == attributionLinesOfACommit)
    #expect(read[2].lines.last == "Co-Authored-By: writer\(attributionLinesOfACommit)")
    #expect(read[2].line(ofAWriterIn: ["writer\(attributionLinesOfACommit + 1)"]) == nil)
  }
}

/// Where no start stands, one is noted by the first of the machine's file that does not stand by, whatever of them makes the
/// review: one that stands by notes none. Where each stands by, which a file refuses, none is noted and that is refused.
@Test func aStartIsNotedByTheFirstOfTheFileThatDoesNotStandBy() throws {
  try cloneWithCommits(["two"]) { clone, commits in
    func reviewer(_ name: String) -> Reviewer {
      Reviewer(
        name: name, model: "m", program: "/bin/true", words: ["{prompt}"], copied: [], marks: [],
        environment: [:], planPrompt: "/dev/null", rangePrompt: "/dev/null", quotaSpent: "q",
        tell: ["true"], atOnce: 1)
    }
    var standby = reviewer("standby")
    standby.writers.standsByFor = [
      EntryItStandsByFor(name: "fake", neverReviewed: [], systems: [.linux])
    ]
    let fake = reviewer("fake")
    /// The lines `reviewer` noted on `commit`, as origin has them.
    func notedOnOrigin(by reviewer: String, on commit: String) throws -> [String] {
      let (end, text) = try gitAttempt(
        [
          "--git-dir", "\(clone)/../origin.git", "notes", "--ref",
          "refs/notes/commit-review/\(reviewer)", "show", commit,
        ], in: clone)
      return end == .exited(0) ? text.split(separator: "\n").map(String.init) : []
    }
    let refused = #expect(throws: (any Error).self) {
      try noteAStartWhereNoneStands(in: clone, among: [standby], again: "this") { _ in }
    }
    #expect(
      "\(refused.map { "\($0)" } ?? "")".contains(
        "as each of the machine's file's reviewers stands by"),
      "\(String(describing: refused))")
    #expect(try notedOnOrigin(by: "standby", on: commits[1]) == [])
    for _ in 1...2 {
      // as reviewBranch has origin's notes fetched before it looks
      try fetchReviewNotes(repository: clone, bound: .seconds(60)) { _ in }
      try noteAStartWhereNoneStands(in: clone, among: [standby, fake], again: "this") { _ in }
      let fakeLines = try notedOnOrigin(by: "fake", on: commits[1])
      #expect(fakeLines == ["fake m start \(commits[1])"], "\(fakeLines)")
      #expect(try notedOnOrigin(by: "standby", on: commits[1]) == [])
    }
  }
}

private func machineFile(_ entries: [String]) -> Data {
  let list = entries.enumerated().map { index, keys in
    "{\"name\": \"r\(index)\", \"model\": \"m\", \"at-once\": 1, \"given-to\": [\"send\"]\(keys)}"
  }
  return Data(
    "{\"findings\": \"/f.git\", \"reviewers\": [\(list.joined(separator: ", "))]}".utf8)
}

@Test func theMachinesFileSaysWhomAReviewerIsKeptFromAndWhichOneStandsBy() throws {
  let file = try ReviewMachineFile(
    machineFile([
      "", ", \"never-reviews-commits-written-by\": [\"agy\", \"Gemini\"]",
      ", \"stands-by-for-commits-no-other-entry-may-review\": true",
    ]), at: "/review.json")
  #expect(
    file.reviewers.map(\.writers) == [
      WritersOfAReviewer(), WritersOfAReviewer(neverReviewed: ["agy", "Gemini"]),
      WritersOfAReviewer(standsByFor: [
        EntryItStandsByFor(name: "r0", neverReviewed: [], systems: [.linux]),
        EntryItStandsByFor(name: "r1", neverReviewed: ["agy", "Gemini"], systems: [.linux]),
      ]),
    ])
}

@Test(arguments: [
  ([", \"never-reviews-commits-written-by\": []"], "name a writer in it or take the key out"),
  ([", \"never-reviews-commits-written-by\": [\"(agy)\"]"], "which names no writer"),
  ([", \"never-reviews-commits-written-by\": [\"\"]"], "never-reviews-commits-written-by"),
  ([", \"never-reviews-commits-written-by\": \"agy\""], "never-reviews-commits-written-by"),
  (["", ", \"stands-by-for-commits-no-other-entry-may-review\": false"], "write true there"),
  (["", ", \"stands-by-for-commits-no-other-entry-may-review\": 1"], "write true there"),
  (
    [", \"stands-by-for-commits-no-other-entry-may-review\": true"],
    "in each of \"reviewers\", so nobody would review what anybody may"
  ),
])
func aMachinesFileThatSaysNoWriterOrLetsNobodyReviewIsRefused(entries: [String], says: String) {
  let refused = #expect(throws: (any Error).self) {
    try ReviewMachineFile(machineFile(entries), at: "/review.json")
  }
  #expect("\(refused.map { "\($0)" } ?? "")".contains(says), "\(String(describing: refused))")
}
let byClaude = "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
let byGemini = "Co-Authored-By: Gemini 4 Neon <g@example.com>"
let byAgy = "Co-Authored-By: agy (gemini-4-neon high)"

/// An entry may have both keys: it is kept from what its own words name, whoever else may not have it, and from what another
/// entry may review, so that it has alone those commits that name none of its writers and that no other entry may have. The
/// file gives it, as one that stands by, the words of each entry that does not.
@Test func anEntryWithBothKeysIsKeptFromItsWritersAndFromWhatOthersMayReview() throws {
  let file = try ReviewMachineFile(
    machineFile([
      ", \"never-reviews-commits-written-by\": [\"Claude\"]",
      ", \"never-reviews-commits-written-by\": [\"Gemini\"], \"stands-by-for-commits-no-other-entry-may-review\": true",
    ]), at: "/review.json")
  try #require(file.reviewers.count == 2)
  let (claude, both) = (file.reviewers[0], file.reviewers[1])
  #expect(
    file.reviewers.map(\.writers) == [
      WritersOfAReviewer(neverReviewed: ["Claude"]),
      WritersOfAReviewer(
        neverReviewed: ["Gemini"],
        standsByFor: [
          EntryItStandsByFor(name: "r0", neverReviewed: ["Claude"], systems: [.linux])
        ]),
    ])
  func commit(_ lines: [String]) -> [AttributedCommit] {
    [AttributedCommit(commit: "c", lines: lines)]
  }
  // its own words keep it from a commit, whoever else may not have it
  #expect(both.whyNotIts(commit([byGemini]), on: .linux) == .writtenBy(commit: "c", line: byGemini))
  #expect(
    both.whyNotIts(commit([byClaude, byGemini]), on: .linux)
      == .writtenBy(commit: "c", line: byGemini))
  #expect(
    claude.whyNotIts(commit([byClaude, byGemini]), on: .linux)
      == .writtenBy(commit: "c", line: byClaude))
  // what another entry may have is that one's
  #expect(both.whyNotIts(commit([byAgy]), on: .linux) == .standsBy(another: "r0"))
  #expect(both.whyNotIts(commit([byClaude, byAgy]), on: .linux) == nil)
  // what no other entry may have, and its own words name not, is its
  #expect(both.whyNotIts(commit([byClaude]), on: .linux) == nil)
  #expect(
    claude.whyNotIts(commit([byClaude]), on: .linux) == .writtenBy(commit: "c", line: byClaude))
  #expect(
    WhyNotItsToReview.standsBy(another: "r0").said.contains(
      "it stands by, by \"stands-by-for-commits-no-other-entry-may-review\" of its entry in the machine's file, for what no "
        + "other entry may review, and r0 may review this"))
}

/// An entry stands by for those that have a review made on the system of this one: one that has Linux's made alone may
/// review nothing of macOS's, so what waits there is not left to it. A plan is no system's.
@Test func anEntryStandsByForThoseThatHaveReviewsMadeOnTheSystem() throws {
  func standby(besides command: String) throws -> Reviewer {
    try ReviewMachineFile(
      Data(
        """
        {"findings": "/f.git", "reviewers": [
          {"name": "primary", "model": "m", "at-once": 1, "given-to": [\(command)]},
          {"name": "standby", "model": "m", "at-once": 1, "given-to": ["send", "{system}"],
           "stands-by-for-commits-no-other-entry-may-review": true}]}
        """.utf8), at: "/review.json"
    ).reviewers[1]
  }
  let commits = [AttributedCommit(commit: "c", lines: [byAgy])]
  let isThePrimarys = WhyNotItsToReview.standsBy(another: "primary")
  let besideLinuxs = try standby(besides: #""send""#)
  #expect(besideLinuxs.whyNotIts(commits, on: .macOS) == nil)
  #expect(besideLinuxs.whyNotIts(commits, on: .linux) == isThePrimarys)
  #expect(besideLinuxs.whyNotIts(commits, on: nil) == isThePrimarys)
  let besideBoths = try standby(besides: #""send", "{system}""#)
  for system in GateSystem.allCases {
    #expect(besideBoths.whyNotIts(commits, on: system) == isThePrimarys, "\(system)")
  }
}
