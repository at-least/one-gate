import Foundation
import OneGate
import OneGateFixtures
import Testing

/// `work` is given kite, which has an open answer to a point that heron mended by the commit, pushed.
private func withAMendedPoint(
  servedBy scheme: String = "",
  _ work: (_ kite: ReviewedRepository, _ heron: ReviewedRepository, _ mend: String) throws -> Void
) throws {
  try besideALibrary { kite in
    let id = try kite.raised("heron", "It hangs")
    let heron = try kite.repository("heron")
    let origin = "\(kite.folder)/heron.git"
    try git(["config", "uploadpack.allowFilter", "true"], in: origin)
    try git(["remote", "set-url", "origin", "\(scheme)\(origin)"], in: heron.checkout)
    let mend = try heron.pushed(["Sources/Wire.swift": "mended\n"], "An empty frame is read")
    let (end, text) = try heron.review("close", id, "mended", mend)
    try #require(end == .exited(0), "\(text)")
    try work(kite, heron, mend)
  }
}

extension ReviewedRepository {
  /// The tags of `names` on `commit`, pushed.
  fileprivate func tag(_ commit: String, _ names: String...) throws {
    for name in names { try git(["tag", name, commit], in: checkout) }
    try git(["push", "--quiet", "--tags", "origin"], in: checkout)
  }

  /// The folder of the one clone that a look for versions made.
  fileprivate func cloneOfALibrary() throws -> String {
    let libraries = "\(home)/.cache/one-gate/libraries"
    let clones = try FileManager.default.contentsOfDirectory(atPath: libraries)
      .filter { FileManager.default.fileExists(atPath: "\(libraries)/\($0)/HEAD") }
    try #require(clones.count == 1, "\(clones)")
    return "\(libraries)/\(clones[0])"
  }

  fileprivate func answer() throws -> String {
    try written(try #require(try ids(of: "kite", "answer").first))
  }
}

/// An open answer to a point of `library`, mended by a commit that nobody has, whose origin is at `address`.
private func openAnswer(
  of library: String, at address: String,
  mendedBy commit: String = String(repeating: "1", count: 40)
) -> String {
  """
  ---
  state: open
  kind: answer
  repository: kite
  library: \(library)
  library-origin: \(address)
  answers: \(library)/feedback-kite-1
  answered: mended \(commit)
  workaround: nowhere
  raised: 2026-12-20T10:00:00+0800
  ---
  # It hangs

  Its words.

  """
}

/// The work is told with the version to take, and what was found is written, so that the origin is asked once.
@Test func anAnswerNamesTheOldestVersionThatHoldsTheCommit() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag("\(mend)~1", "0.29.0")
    try heron.tag(mend, "0.100.0", "0.30.0", "released")
    let said =
      "[mended in 0.30.0, by \(mend.prefix(12)): take away the workaround at Sources/Wire.swift:3]"
    let (end, first) = try kite.review("findings")
    #expect(end == .exited(0), "\(first)")
    #expect(first.contains(said), "\(first)")
    let answer = try kite.answer()
    #expect(answer.contains("\nversion: 0.30.0\n"), "\(answer)")
    #expect(answer.contains("## Its version\n\nThe fault is mended in 0.30.0, by "), "\(answer)")
    try FileManager.default.removeItem(atPath: "\(kite.folder)/heron.git")
    let second = try kite.review("findings").text
    #expect(second.contains(said), "\(second)")
    #expect(!second.contains("is not known"), "\(second)")
  }
}

/// It is no work yet, so it takes one line of the list and none of the findings' count. The origin is one that leaves out what a
/// clone asks it to, as GitHub's do: the clone has no files, and finds what comes later all the same.
@Test func anAnswerMendedInNoVersionYetIsCountedAndNotListed() throws {
  try withAMendedPoint(servedBy: "file://") { kite, heron, mend in
    try heron.tag("\(mend)~1", "v0.29.0")
    let (end, none) = try kite.review("findings")
    #expect(end == .exited(0), "\(none)")
    #expect(none.contains("no open finding of kite"), "\(none)")
    #expect(none.contains("\n1 answer is mended and in no version yet"), "\(none)")
    #expect(!none.contains("- kite/answer-"), "\(none)")
    #expect(!(try kite.answer().contains("\nversion: ")))
    try heron.tag(mend, "v0.30.0")
    let listed = try kite.review("findings").text
    #expect(listed.contains("[mended in v0.30.0, by "), "\(listed)")
    let clone = try kite.cloneOfALibrary()
    let objects = try gitAnswer(
      ["cat-file", "--batch-all-objects", "--batch-check=%(objecttype)"], in: clone)
    #expect(Set(objects.split(separator: "\n")) == ["commit"])
  }
}

@Test func anAnswerOfALibraryWithNoVersionsIsListedAtOnceWithTheCommit() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag(mend, "released")
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(
      text.contains(
        "[mended by \(mend.prefix(12)), and heron has no versions: take away the workaround at "),
      "\(text)")
    #expect(try kite.answer().contains("\nversion: none\n"))
  }
}

/// A commit that origin has no more, as of a branch that was rebased, is in no version ever: that is said.
@Test func aCommitThatTheLibraryNoLongerHasIsSaid() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag("\(mend)~1", "0.29.0")
    try git(["push", "--quiet", "--force", "origin", "\(mend)~1:main"], in: heron.checkout)
    try git(
      ["--git-dir", "\(kite.folder)/heron.git", "reflog", "expire", "--expire=now", "--all"],
      in: kite.folder)
    try git(
      ["--git-dir", "\(kite.folder)/heron.git", "gc", "--quiet", "--prune=now"], in: kite.folder)
    let text = try kite.review("findings").text
    #expect(text.contains("Of 1 mended answer it is not known"), "\(text)")
    #expect(text.contains("has no commit \(mend.prefix(12)) any more (1)"), "\(text)")
  }
}

/// A session waits for the list at its start: the bound is of all answers together, however many origins do not answer, and the
/// list is there with what it knows.
@Test func theListWaitsForOriginsThatNeverAnswerNoLongerThanItsOneBound() throws {
  let count = 40
  var findings = ["kite/range-a-fake-1.md": findingOfAReview("Of a review", of: "kite")]
  for n in 1...count {
    findings["kite/answer-heron\(n)-1.md"] = openAnswer(
      of: "heron\(n)", at: "git@example.com:owner/heron\(n).git")
  }
  try withAReviewedRepository(filesOfARaiser, findings: findings) { kite in
    let ssh = "\(kite.home)/bin/never-answers"
    try write(["bin/never-answers": "#!/bin/sh\nexec sleep 900\n"], in: kite.home)
    try makeExecutable(ssh)
    let waiting = ReviewedRepository(
      checkout: kite.checkout, home: kite.home,
      environment: kite.environment.merging(["GIT_SSH_COMMAND": ssh]) { $1 })
    let began = ContinuousClock.now
    let (end, text) = try waiting.review("findings")
    let took = ContinuousClock.now - began
    #expect(end == .exited(0), "\(text)")
    // 8 at once with a bound for each would take 50 s, and one after another 400
    #expect(took < .seconds(40), "\(took)")
    #expect(text.contains("1 open finding of kite, all shown here"), "\(text)")
    #expect(text.contains("- kite/range-a-fake-1 ("), "\(text)")
    #expect(
      text.contains(
        "\nOf \(count) mended answers it is not known whether a version holds the commit"),
      "\(text)")
    #expect(text.contains("within 10s"), "\(text)")
  }
}

/// The bound is of the writing too: a push that is under way at its end is stopped, and none is begun after it, as where a
/// library that never answers took all the time. The next list, made of origin's main again, writes what this one did not.
@Test(arguments: [false, true])
func theListWaitsForThePushOfItsVersionsNoLongerThanItsOneBound(aLibraryNeverAnswers: Bool) throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag(mend, "0.30.0")
    if aLibraryNeverAnswers {
      let answer = openAnswer(of: "osprey", at: "git@example.com:owner/osprey.git")
      try write(["osprey.md": answer], in: kite.home)
      let change = kite.anotherClone(
        "cp \"\(kite.home)/osprey.md\" kite/answer-osprey-1.md", as: "one more")
      let (end, log) = try kite.started(["sh", "-c", "set -e\n\(change)"], by: "exit 9")
      try #require(end == .exited(0), "\(log)")
    }
    try write(["bin/never-answers": "#!/bin/sh\nexec sleep 900\n"], in: kite.home)
    let ssh = "\(kite.home)/bin/never-answers"
    try makeExecutable(ssh)
    let waiting = ReviewedRepository(
      checkout: kite.checkout, home: kite.home,
      environment: kite.environment.merging(["GIT_SSH_COMMAND": ssh]) { $1 })
    try kite.others(before: .findings, ["exec sleep 60"])
    let began = ContinuousClock.now
    let (end, text) = try waiting.review("findings")
    let took = ContinuousClock.now - began
    #expect(end == .exited(0), "\(text)")
    #expect(took < .seconds(40), "\(took)")
    #expect(text.contains("[mended in 0.30.0, by "), "\(text)")
    #expect(
      text.contains(
        "The versions found are not written into the answers, so the next list looks for them again: "
      ),
      "\(text)")
    #expect(text.contains("no version written: git push to ") == !aLibraryNeverAnswers, "\(text)")
    #expect(try kite.pushes(of: .findings) == (aLibraryNeverAnswers ? 0 : 1))
    guard !aLibraryNeverAnswers else { return }
    #expect(!(try kite.answer().contains("\nversion: ")))
    let next = try waiting.review("findings").text
    #expect(!next.contains("not written into the answers"), "\(next)")
    #expect(try kite.answer().contains("\nversion: 0.30.0\n"))
  }
}

/// Another machine's push came before the one that writes the version: that is written over it, but not where the other closed
/// the answer.
@Test(arguments: [false, true])
func aVersionThatAnotherPushCameBeforeIsWrittenByWhatThenStands(theOtherClosedIt: Bool) throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag(mend, "0.30.0")
    let id = try #require(try kite.ids(of: "kite", "answer").first)
    let other =
      theOtherClosedIt
      ? "sed 's/^state: open$/state: closed/' \(id).md >x && mv x \(id).md" : "echo x >another.txt"
    try kite.others(before: .findings, [kite.anotherClone(other, as: "another")])
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(text.contains("came first, so what is written there is worked out anew"), "\(text)")
    #expect(try kite.answer().contains("\nversion: 0.30.0\n") == !theOtherClosedIt)
    #expect(try kite.pushes(of: .findings) == (theOtherClosedIt ? 1 : 2))
  }
}

/// What the findings hold as a library's origin is anybody's words to git.
@Test func anAnswersOriginThatStartsAnotherProgramIsNotAsked() throws {
  try withAReviewedRepository(
    filesOfARaiser,
    findings: ["kite/answer-heron-1.md": openAnswer(of: "heron", at: "marker::x/heron")]
  ) { kite in
    try kite.withAMarker()
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(!FileManager.default.fileExists(atPath: "\(kite.home)/started"), "\(text)")
    #expect(text.contains("transport 'marker' not allowed"), "\(text)")
  }
}

/// The version is added to the answer as it then stands: what another push wrote into its text stays.
@Test func whatAnotherPushWroteIntoAnAnswerStandsBesideItsVersion() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag(mend, "0.30.0")
    let id = try #require(try kite.ids(of: "kite", "answer").first)
    try kite.others(
      before: .findings, [kite.anotherClone("echo 'Written meanwhile.' >>\(id).md", as: "another")])
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    let answer = try kite.answer()
    #expect(answer.contains("\nversion: 0.30.0\n"), "\(answer)")
    #expect(answer.contains("\nWritten meanwhile.\n"), "\(answer)")
  }
}

/// Two addresses that are told apart by a `:` and a `/` alone are two libraries, each with commits of its own.
@Test func twoLibrariesWhoseAddressesDifferByASeparatorHaveACloneEach() throws {
  try withAReviewedRepository(filesOfARaiser) { kite in
    var mends: [String: String] = [:]
    for (number, place) in ["host/heron", "host:heron"].enumerated() {
      let origin = "\(kite.folder)/\(place).git"
      let checkout = "\(kite.folder)/of-\(number)"
      try write(["README.md": "\(number)\n"], in: checkout)
      try git(["init", "--quiet", "--initial-branch=main"], in: checkout)
      try commit("mend \(number)", in: checkout)
      try git(["tag", "0.30.\(number)"], in: checkout)
      try git(["clone", "--quiet", "--bare", checkout, origin], in: kite.folder)
      mends[origin] = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
    }
    let answers = mends.sorted { $0.key < $1.key }.enumerated().map { number, its in
      (
        "kite/answer-heron-\(number).md",
        openAnswer(of: "heron", at: its.key, mendedBy: its.value)
      )
    }
    let other = "\(kite.folder)/seed"
    try git(["clone", "--quiet", "\(kite.folder)/findings.git", other], in: kite.folder)
    try write(Dictionary(uniqueKeysWithValues: answers), in: other)
    try commit("answers", in: other)
    try git(["push", "--quiet", "origin", "main"], in: other)
    let (end, text) = try kite.review("findings")
    #expect(end == .exited(0), "\(text)")
    #expect(!text.contains("is not known"), "\(text)")
    #expect(text.contains("mended in 0.30.0, by "), "\(text)")
    #expect(text.contains("mended in 0.30.1, by "), "\(text)")
  }
}

/// A clone is used for the library whose origin it has alone.
@Test func aCloneOfAnotherOriginIsNotAskedForVersions() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag("\(mend)~1", "0.29.0")
    _ = try kite.review("findings")
    let clone = try kite.cloneOfALibrary()
    try git(["remote", "set-url", "origin", "\(kite.folder)/kite.git"], in: clone)
    let text = try kite.review("findings").text
    #expect(text.contains("is a clone of \(kite.folder)/kite.git"), "\(text)")
    #expect(text.contains("delete it, and one-gate makes it again"), "\(text)")
  }
}

/// Stands for git: a fetch into a library's clone fails while another is under way there, as git's own locks of its refs
/// have it fail. The first such fetch goes on only once the home's file `second` holds what `until` matches.
private func gitThatFetchesOnce(until: String) -> String {
  """
  #!/bin/sh
  home=${0%/bin/*}
  PATH=$(printf %s "$PATH" | sed "s#$home/bin:##g")
  export PATH
  case " $* " in *"/libraries/"*" fetch "*)
    mkdir "$home/fetching" 2>/dev/null || { echo "fatal: cannot lock ref: another git fetches here" >&2; exit 128; }
    until grep -qsE '\(until)' "$home/second"; do sleep 0.1; done
    git "$@"; status=$?
    rmdir "$home/fetching"
    exit $status ;;
  esac
  exec git "$@"

  """
}

/// What two lists say, the first `one-gate review findings` with `words`, and the second, with none, run while the first
/// fetches from the library.
private func twoListsAtOnce(
  _ kite: ReviewedRepository, theFirstBy words: String = "", waitsUntil until: String
) throws -> (first: String, second: String) {
  try write(["bin/git": gitThatFetchesOnce(until: until)], in: kite.home)
  try makeExecutable("\(kite.home)/bin/git")
  let list = "'\(try besideTheTests("one-gate"))' review findings"
  let (end, text) = try kite.started(
    [
      "sh", "-c",
      """
      \(list) \(words) >"\(kite.home)/first" 2>&1 &
      until [ -d "\(kite.home)/fetching" ]; do sleep 0.1; done
      \(list) >"\(kite.home)/second" 2>&1
      echo done >>"\(kite.home)/second"
      wait
      """,
    ], by: "exit 9")
  try #require(end == .exited(0), "\(text)")
  func said(_ file: String) throws -> String {
    try String(contentsOfFile: "\(kite.home)/\(file)", encoding: .utf8)
  }
  return (try said("first"), try said("second"))
}

/// One fetches into a library's clone at a time, and the other waits for its turn.
@Test func twoListsAtOnceBothFindTheVersion() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag("\(mend)~1", "0.29.0")
    _ = try kite.review("findings")
    try heron.tag(mend, "0.30.0")
    let (first, second) = try twoListsAtOnce(kite, waitsUntil: "waiting for|^done")
    #expect(second.contains("waiting for OneGate's clone of "), "\(second)")
    for text in [first, second] {
      #expect(!text.contains("is not known"), "\(text)")
      #expect(text.contains("mended in 0.30.0, by "), "\(text)")
    }
  }
}

/// The wait for another's look ends with the time of this one, and it is said why the version is not known. The first is
/// `--raised`, whose look has more time than the second's: it holds the clone until the second has ended.
@Test func aListWaitsForAnothersLookNoLongerThanItsOwnBound() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag("\(mend)~1", "0.29.0")
    _ = try kite.review("findings")
    try heron.tag(mend, "0.30.0")
    let (first, second) = try twoListsAtOnce(kite, theFirstBy: "--raised", waitsUntil: "^done")
    #expect(second.contains("Of 1 mended answer it is not known"), "\(second)")
    let refused =
      #/: waited [0-9]+s for OneGate's clone of [^\n]*: held since [^\n]* review findings --raised in /#
    #expect(second.contains(refused), "\(second)")
    #expect(first.contains(" in 0.30.0, closed "), "\(first)")
  }
}

/// A look that was killed in its first clone of a library leaves a part of that beside the clone's place.
@Test func whatAKilledLookLeftOfACloneIsInNoWayOfTheNext() throws {
  try withAMendedPoint { kite, heron, mend in
    try heron.tag("\(mend)~1", "0.29.0")
    _ = try kite.review("findings")
    let clone = try kite.cloneOfALibrary()
    try FileManager.default.moveItem(atPath: clone, toPath: "\(clone).new")
    try FileManager.default.removeItem(atPath: "\(clone).new/HEAD")
    try heron.tag(mend, "0.30.0")
    let text = try kite.review("findings").text
    #expect(text.contains("mended in 0.30.0, by "), "\(text)")
    #expect(try kite.cloneOfALibrary() == clone)
  }
}
