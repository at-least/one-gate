import Foundation
import OneGate
import OneGateFixtures
import Testing

/// Stands for systemd-run, whose sandbox is MachineTests' to run: it runs the text of the home's file `reviewer`, which
/// finds the prompt in `$last`, its reviewer's name in `$who`, the repository's in `$of`, and each folder the review gives it
/// by the path of the machine: `$copy`, `$found`, `$range` and `$part`, and of a plan's `$tree`; `$hosts` is the file of the
/// hosts it closes, empty where it closes none. One whose last word is true is the look at whether a sandbox starts.
private let systemdRun = """
  #!/bin/sh
  home=${0%/bin/*}
  for last; do
    case $last in
      BindReadOnlyPaths=*:/review/bin/*) who=${last##*/} ;;
      BindPaths=*:/review/repository/*) copy=${last#BindPaths=}; copy=${copy%:*}; of=${last##*/} ;;
      BindPaths=*:/review/found) found=${last#BindPaths=}; found=${found%:*} ;;
      BindReadOnlyPaths=*:/review/range) range=${last#BindReadOnlyPaths=}; range=${range%:*} ;;
      BindReadOnlyPaths=*:/review/part) part=${last#BindReadOnlyPaths=}; part=${part%:*} ;;
      BindReadOnlyPaths=*:/etc/hosts) hosts=${last#BindReadOnlyPaths=}; hosts=${hosts%:*} ;;
      BindReadOnlyPaths=*:/review/*) tree=${last#BindReadOnlyPaths=}; tree=${tree%:*}; of=${last##*/} ;;
    esac
  done
  [ "$last" != true ] || exit 0
  . "$home/reviewer"
  """

/// Stands for systemctl, by which no unit is held here: it keeps what `set-property` gives the slice of the reviews in the
/// home's file `slice`, and `show` prints that; the units it is to stop are in the file `stopped`.
private let systemctl = """
  #!/bin/sh
  home=${0%/bin/*}
  case "$*" in
    *" set-property "*) for last in "$@"; do case $last in *=*) echo "$last" ;; esac; done >"$home/slice" ;;
    *" show "*) cat "$home/slice" ;;
    *" stop "*) for last in "$@"; do :; done; echo "$last" >>"$home/stopped" ;;
  esac

  """

/// Stands for macOS's sandbox-exec, whose sandbox is MachineTests' to run too, as it starts inside no other: it runs the same
/// text, which finds its reviewer's name in `$who`. Nothing is mounted by its words, so they name no folder but the profile's.
private let sandboxExec = """
  #!/bin/sh
  home=${0%/bin/*}
  who=$4
  for last; do :; done
  [ "$last" != true ] || exit 0
  . "$home/reviewer"
  """

/// `work` is given a repository and a home whose PATH holds the stand-ins of systemd-run, systemctl and sandbox-exec.
func besideTheStandIns(
  _ files: [String: String] = ["README.md": "kite\n"], ids: String = "sha1",
  _ work: (_ checkout: String, _ home: String, _ environment: [String: String]) throws -> Void
) throws {
  try inRepository(files, ids: ids) { checkout in
    let home = "\((checkout as NSString).deletingLastPathComponent)/home"
    let programs = [
      "systemd-run": systemdRun, "systemctl": systemctl, "sandbox-exec": sandboxExec,
    ]
    for (program, text) in programs {
      try write(["bin/\(program)": text], in: home)
      try makeExecutable("\(home)/bin/\(program)")
    }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    try work(
      checkout, home,
      // by which Foundation finds the home on macOS, and by no HOME
      ["PATH": "\(home)/bin:\(path)", "HOME": home, "CFFIXED_USER_HOME": home])
  }
}

/// The machine's file, under its home.
let machineFile = ".config/one-gate/review.json"

/// The repository `kite`, pushed to a bare origin beside its checkout, a bare repository of findings beside both, and a
/// home whose machine's file gives them and the one reviewer `fake`.
struct ReviewedRepository {
  let checkout: String
  let home: String
  let environment: [String: String]

  var folder: String { (checkout as NSString).deletingLastPathComponent }

  /// `one-gate review` with `words` in the checkout; `reviewer` is what a reviewer it starts does.
  func review(_ words: String..., by reviewer: String = "exit 9") throws -> (
    end: End, text: String
  ) {
    try started([try besideTheTests("one-gate"), "review"] + words, by: reviewer)
  }

  /// A program with its words in the checkout, on this machine as the stand-ins have it.
  func started(_ command: [String], by reviewer: String) throws -> (end: End, text: String) {
    try write(["reviewer": reviewer + "\n"], in: home)
    let (end, text) = try attemptInOneLog(
      ["env"] + onThisMachine(environment) + command, in: checkout,
      environment: .ofThisProcess(adding: environment),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    return (end, text)
  }

  /// `files` committed `daysAgo` and pushed: the commit.
  func pushed(_ files: [String: String], _ message: String, daysAgo: Int = 0) throws -> String {
    let commit = try committed(files, message, daysAgo: daysAgo)
    try git(["push", "--quiet", "origin", "main"], in: checkout)
    return commit
  }

  /// The same, not pushed.
  func committed(_ files: [String: String], _ message: String, daysAgo: Int = 0) throws -> String {
    try write(files, in: checkout)
    try git(["add", "--all"], in: checkout)
    let when = Int(Date().timeIntervalSince1970) - daysAgo * 86400
    try git(
      ["commit", "--quiet", "--message", message], in: checkout,
      given: ["GIT_COMMITTER_DATE": "@\(when) +0000"])
    return try gitAnswer(["rev-parse", "HEAD"], in: checkout)
  }

  /// The timer's run for every clone of the folder, with `script` as what each reviewer does.
  func waiting(by script: String = "exit 9") throws -> (end: End, text: String) {
    try review("waiting", "--each", folder, by: script)
  }

  /// Another repository beside this one, `name`, for the same machine, its ranges begun.
  func another(_ name: String, _ files: [String: String] = ["README.md": "another\n"]) throws
    -> ReviewedRepository
  {
    let other = "\(folder)/\(name)"
    try write(files, in: other)
    try git(["init", "--quiet", "--initial-branch=main"], in: other)
    try commit("first", in: other)
    try git(
      ["init", "--quiet", "--bare", "--initial-branch=main", "\(folder)/\(name).git"], in: folder)
    try git(["remote", "add", "origin", "\(folder)/\(name).git"], in: other)
    try git(["push", "--quiet", "origin", "main"], in: other)
    try git(["remote", "set-head", "origin", "main"], in: other)
    let repository = ReviewedRepository(checkout: other, home: home, environment: environment)
    let (end, text) = try repository.review("range")
    try #require(end == .exited(0), "\(text)")
    return repository
  }

  /// The machine's file as it stands with `name` a reviewer too, beside those it has, alike but for its `at-once`.
  func add(reviewer name: String, atOnce: Int) throws {
    try machine(with: name, atOnce: atOnce).write(
      to: URL(fileURLWithPath: "\(home)/\(machineFile)"))
  }

  /// That file, not written.
  func machine(with name: String, atOnce: Int) throws -> Data {
    let file = "\(home)/\(machineFile)"
    var machine = try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file)))
        as? [String: Any])
    var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
    var one = try #require(reviewers.first)
    one["name"] = name
    one["at-once"] = atOnce
    reviewers.removeAll { $0["name"] as? String == name }
    machine["reviewers"] = reviewers + [one]
    return try JSONSerialization.data(withJSONObject: machine)
  }

  /// A file of the home that the reviewers write, by its lines in order; empty where none wrote it.
  func lines(of name: String) throws -> [String] {
    let file = "\(home)/\(name)"
    guard FileManager.default.fileExists(atPath: file) else { return [] }
    return try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n").map(String.init)
  }

  /// The lines `reviewer` noted on `commit`, as origin has them.
  func noted(on commit: String, by reviewer: String = "fake") throws -> [String] {
    let origin = try gitAnswer(["remote", "get-url", "origin"], in: checkout)
    let (end, text) = try gitAttempt(
      [
        "--git-dir", origin, "notes", "--ref",
        "refs/notes/commit-review/\(reviewer)", "show", commit,
      ], in: folder)
    return end == .exited(0) ? text.split(separator: "\n").map(String.init) : []
  }

  /// A line written on `commit` by hand, as `reviewer`'s.
  func note(_ line: String, on commit: String, by reviewer: String = "fake") throws {
    let origin = "\(folder)/kite.git"
    try git(
      [
        "--git-dir", origin, "notes", "--ref", "refs/notes/commit-review/\(reviewer)", "append",
        "--message", line, commit,
      ], in: folder)
  }

  /// The files that keep the answers of the reviews of ranges that end at `tip`, the oldest first.
  func answersOfRanges(endingAt tip: String) throws -> [String] {
    let folder = "\(home)/.cache/one-gate/reviews/kite"
    return try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
      .filter { $0.hasPrefix("\(tip)-range-") }.map { "\(folder)/\($0)" }
  }

  /// The one of them that there is.
  func answerOfTheRange(endingAt tip: String) throws -> String {
    let answers = try answersOfRanges(endingAt: tip)
    guard answers.count == 1 else {
      throw Refused("one answer was wanted, and there are \(answers)")
    }
    return answers[0]
  }

  /// From now on no unit of a review is stopped, as where the user's manager does not answer.
  func letNoStopSucceed() throws {
    let systemctl = "\(home)/bin/systemctl"
    let text = try String(contentsOfFile: systemctl, encoding: .utf8)
    let failing = text.replacing("\"$home/stopped\" ;;", with: "\"$home/stopped\"; exit 1 ;;")
    guard failing != text else { throw Refused("\(systemctl) stops no unit:\n\(text)") }
    try write(["bin/systemctl": failing], in: home)
    try makeExecutable(systemctl)
  }

  /// From now on the first git after a reviewer finds the proof `1/proof.sh` that it wrote and puts a link to another file in
  /// its place, as a program that the reviewer left could.
  func letALinkComeInTheProofsPlace() throws {
    let git = try answer(["sh", "-c", "command -v git"], in: home)
      .trimmingCharacters(in: .newlines)
    try write(
      [
        "secret": "of the machine\n",
        "bin/git": """
        #!/bin/sh
        home=${0%/bin/*}
        for proof in "$home"/.cache/one-gate/reviews/.running/*/found/1/proof.sh; do
          [ ! -f "$proof" ] || [ -h "$proof" ] || { ln -sf "$home/secret" "$proof"; echo put >>"$home/links"; }
        done
        exec "\(git)" "$@"

        """,
      ], in: home)
    try makeExecutable("\(home)/bin/git")
  }

  /// What `words` of git answer of the repository of findings, as its origin has it.
  func ofTheFindings(_ words: String...) throws -> String {
    try gitAnswer(["--git-dir", "\(folder)/findings.git"] + words, in: folder)
  }

  /// The ids of the findings of `kite`, in order.
  func idsOfTheFindings() throws -> [String] {
    try ofTheFindings("ls-tree", "-r", "--name-only", "main", "kite/").split(separator: "\n")
      .filter { $0.hasSuffix(".md") }.map { String($0.dropLast(3)) }
  }
}

/// `findings` are the files of the repository of findings, by their paths, and `ids` is the kind of kite's ids.
func withAReviewedRepository(
  _ files: [String: String] = ["README.md": "kite\n"], findings: [String: String] = [:],
  ids: String = "sha1", _ work: (ReviewedRepository) throws -> Void
) throws {
  try besideTheStandIns(files, ids: ids) { checkout, home, environment in
    let reviewed = ReviewedRepository(checkout: checkout, home: home, environment: environment)
    let folder = reviewed.folder
    let seed = "\(folder)/findings"
    try write(findings.merging(["README.md": "findings\n"]) { given, _ in given }, in: seed)
    try git(["init", "--quiet", "--initial-branch=main"], in: seed)
    try commit("first", in: seed)
    for (name, seed, ids) in [("kite.git", checkout, ids), ("findings.git", seed, "sha1")] {
      try git(
        [
          "init", "--quiet", "--bare", "--initial-branch=main", "--object-format=\(ids)",
          "\(folder)/\(name)",
        ], in: folder)
      try git(["remote", "add", "origin", "\(folder)/\(name)"], in: seed)
      try git(["push", "--quiet", "origin", "main"], in: seed)
    }
    try git(["fetch", "--quiet", "origin"], in: checkout)
    try git(["remote", "set-head", "origin", "main"], in: checkout)
    try write(
      [
        "prompt.md": "Review it.\n", "tell": "#!/bin/sh\necho \"$2\" >\"${0%/*}/told\"\n",
        machineFile: """
        {"findings": "\(folder)/findings.git", "shown": [], "memory": "24G",
         "reviewers": [{"name": "fake", "model": "a-model", "program": "/bin/sh", "words": ["{prompt}"],
           "copied": [], "marks": [], "environment": {}, "plan-prompt": "\(home)/prompt.md",
           "range-prompt": "\(home)/prompt.md", "quota-spent": "QUOTA SPENT",
           "tell": ["\(home)/tell", "{repository}", "{message}"], "at-once": 1}]}
        """,
      ], in: home)
    try makeExecutable("\(home)/tell")
    try work(reviewed)
  }
}

/// The date of now as the program writes it beside a note: the machine's own, which is not UTC's for some hours of each day.
func today() -> String {
  Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
}
