#if os(Linux)
  import Foundation
  import ProcessRunner
  import Testing

  /// A repository pushed to a bare origin beside it, its default branch known, with paths that may hold secrets where
  /// `secrets` says so; a
  /// bare repository of findings with a first commit; and a home folder whose machine's file gives the findings and a
  /// reviewer that runs `reviewer.sh` of the home, which a test writes before each run. `work` gets the checkout and
  /// the home.
  private func withARepositoryToReview(
    secrets: Bool, _ work: (_ checkout: String, _ home: String) throws -> Void
  ) throws {
    let files =
      secrets
      ? ["README.md": "kite\n", "secrets/key": "a secret\n", ".claude/x.json": "{}\n"]
      : ["README.md": "kite\n"]
    try inRepository(files) {
      checkout in
      let folder = (checkout as NSString).deletingLastPathComponent
      let origin = "\(folder)/kite.git"
      try git(["init", "--quiet", "--bare", "--initial-branch=main", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: checkout)
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      try git(["fetch", "--quiet", "origin"], in: checkout)
      try git(["remote", "set-head", "origin", "main"], in: checkout)
      let findings = "\(folder)/findings.git"
      let seed = "\(folder)/findings-seed"
      try git(["init", "--quiet", "--bare", "--initial-branch=main", findings], in: folder)
      try write(["README.md": "findings\n"], in: seed)
      try git(["init", "--quiet", "--initial-branch=main"], in: seed)
      try commit("first", in: seed)
      try git(["push", "--quiet", findings, "main"], in: seed)
      let home = "\(folder)/home"
      try write(
        [
          "reviewer.sh": "#!/bin/sh\nexit 9\n", "plan.md": "Review the plan.\n",
          "range.md": "Review the range.\n", "sign/in": "signed in\n", "tools/kite": "a tool\n",
          ".config/one-gate/review.json": """
          {"findings": "\(findings)",
           "reviewers": [{"name": "fake", "model": "a-model", "program": "\(home)/reviewer.sh",
            "words": ["{prompt}"], "copied": ["sign/in"], "marks": [], "environment": {}, "plan-prompt": "\(home)/plan.md",
            "range-prompt": "\(home)/range.md", "quota-spent": "QUOTA SPENT", "tell": ["true", "{repository}", "{message}"],
            "at-once": 1}],
           "shown": ["\(home)/tools"], "memory": "24G"}
          """,
        ], in: home)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: "\(home)/reviewer.sh")
      try work(checkout, home)
    }
  }

  /// The reviewer the next run starts.
  private func reviewer(_ script: String, in home: String) throws {
    try write(["reviewer.sh": "#!/bin/sh\n" + script], in: home)
  }

  /// Commits that add `files`, `daysAgo`, and pushes them: the commit.
  private func pushed(
    _ files: [String: String], _ message: String, in checkout: String, daysAgo: Int = 0
  ) throws -> String {
    try write(files, in: checkout)
    try git(["add", "--all"], in: checkout)
    let when = Int(Date().timeIntervalSince1970) - daysAgo * 86400
    _ = try answer([
      "env", "GIT_COMMITTER_DATE=@\(when) +0000", "git", "-C", checkout, "-c", "user.name=gate",
      "-c", "user.email=gate@example.com", "-c", "commit.gpgsign=false", "commit", "--quiet",
      "--message", message,
    ])
    try git(["push", "--quiet", "origin", "main"], in: checkout)
    return try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
  }

  /// The note's lines of `commit` in origin's ref of the reviewer.
  private func noteOnOrigin(of commit: String, in checkout: String) throws -> String {
    let origin = "\((checkout as NSString).deletingLastPathComponent)/kite.git"
    return try answer([
      "git", "--git-dir", origin, "notes", "--ref", "refs/notes/commit-review/fake", "show", commit,
    ])
  }

  /// Whether `commit` has a note in origin's ref of `reviewer`, which stands there.
  private func hasANoteOnOrigin(_ commit: String, of reviewer: String, in checkout: String) throws
    -> Bool
  {
    let origin = "\((checkout as NSString).deletingLastPathComponent)/kite.git"
    return try answer([
      "git", "--git-dir", origin, "notes", "--ref", "refs/notes/commit-review/\(reviewer)", "list",
    ]).contains(commit)
  }

  /// The file that keeps the answer of the one review that was made in `home`, of a range that ends at `tip`: the only thing
  /// that is kept of it there.
  private func theAnswerKept(in home: String, ofTheRangeEndingAt tip: String) throws -> String {
    let reviews = "\(home)/.cache/one-gate/reviews"
    let kept = try FileManager.default.subpathsOfDirectory(atPath: reviews).sorted()
    try #require(kept.count == 3, "\(kept)")
    try #require(kept.prefix(2) == [".running", "kite"], "\(kept)")
    try #require(kept[2].hasPrefix("kite/\(tip)-range-"), "\(kept)")
    return "\(reviews)/\(kept[2])"
  }

  /// The file at `path` of the findings' main, nil where there is none.
  private func findingsFile(_ path: String, beside checkout: String) throws -> String? {
    let findings = "\((checkout as NSString).deletingLastPathComponent)/findings.git"
    let (end, text) = try attemptInOneLog(["git", "--git-dir", findings, "show", "main:\(path)"])
    return end == .exited(0) ? text : nil
  }

  /// A range that is named is reviewed in the sandbox from a clone with no file checked out, though the default branch moved on
  /// since, with the history of that range in the reviewer's copy, and is not reviewed a second time.
  @Test func aRangeThatIsNamedIsReviewedFromACloneWithNoFiles() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ProgramEnvironment.ofThisProcess(adding: ["HOME": home])
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      try requirePassed(try oneGate("review", "range", in: checkout, environment: environment))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      _ = try pushed(["kite.txt": "another\n"], "Another kite", in: checkout)
      let folder = (checkout as NSString).deletingLastPathComponent
      let clone = "\(folder)/elsewhere"
      try git(["clone", "--quiet", "--no-checkout", "\(folder)/kite.git", clone], in: folder)
      try reviewer(
        """
        [ "$(cat kite.txt)" = "a kite" ] || { echo "it holds $(cat kite.txt)"; exit 1; }
        [ "$(git log --format=%s | head -1)" = "Add a kite" ] || { echo "$(git log)"; exit 1; }
        echo 'Points raised: 0'

        """, in: home)
      func one() throws -> (end: End, log: String) {
        try oneGate(
          "review", "one", "--reviewer", "fake", "range", "\(start)..\(tip)", in: clone,
          environment: environment)
      }
      let (end, text) = try one()
      #expect(end == .exited(0), "\(text)")
      #expect(
        try noteOnOrigin(of: tip, in: checkout) == "fake a-model range \(start)..\(tip) 0",
        "\(text)")
      #expect(try FileManager.default.contentsOfDirectory(atPath: clone) == [".git"])
      let again = try one()
      #expect(again.end == .exited(79), "\(again.log)")
    }
  }

  /// A repository the reviewer reviewed no range of has a start noted on its tip; the range after it is reviewed in a
  /// sandbox given its history cut at the start, in a copy it writes in, without the paths left out, and a folder it writes its
  /// points in; each point is a finding with its regular proofs, one that a proof's own .gitignore matches among them,
  /// a link and a repository left out and named, the tip's note says its count, the review's folder is gone after it, and the tip is then reviewed already.
  @Test func aRangeIsReviewedItsPointsWrittenAsFindingsAndNoted() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      let first = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(first.end == .exited(0), "\(first.log)")
      #expect(try noteOnOrigin(of: start, in: checkout) == "fake a-model start \(start)")
      _ = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      let tip = try pushed(["string.txt": "no string\n"], "Leave out the string", in: checkout)
      try reviewer(
        """
        [ "$(pwd)" = /review/repository/kite ] || { echo "it runs in $(pwd)"; exit 1; }
        [ "$(git log --format=%s | tr '\\n' ,)" = "Leave out the string,Add a kite,first," ] || {
          echo "the history is $(git log --format=%s)"; exit 1; }
        [ ! -e /review/range ] || { echo the patches are given; exit 1; }
        echo built > built || { echo the copy is not written; exit 1; }
        case "$1" in *"Review the range."*"Points raised: <n>"*) ;; *) echo "the prompt is $1"; exit 1;; esac
        mkdir -p /review/found/1
        printf '# The kite has no string\\n\\nWhere: string.txt\\n' > /review/found/1.md
        printf 'grep -q string string.txt\\n' > /review/found/1/proof.sh
        ln -s /etc/passwd /review/found/1/passwd
        echo '*' > /review/found/1/.gitignore
        git init --quiet /review/found/1
        echo 'Points raised: 1'
        """, in: home)
      let (end, text) = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(end == .exited(0), "\(text)")
      #expect(try noteOnOrigin(of: tip, in: checkout) == "fake a-model range \(start)..\(tip) 1")
      let id = "kite/range-\(tip.prefix(12))-fake-1"
      let finding = try #require(try findingsFile("\(id).md", beside: checkout), "\(text)")
      #expect(finding.contains("# The kite has no string"))
      #expect(finding.contains("point: 1 of 1"))
      for left in [".git", "passwd"] {
        #expect(
          finding.contains(
            "found/1/\(left), which is no regular file, or a repository of its own"), "\(finding)")
      }
      #expect(try findingsFile("\(id)/.gitignore", beside: checkout) == "*")
      #expect(try findingsFile("\(id)/proof.sh", beside: checkout) == "grep -q string string.txt")
      #expect(try findingsFile("\(id)/passwd", beside: checkout) == nil)
      _ = try theAnswerKept(in: home, ofTheRangeEndingAt: tip)
      let again = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(again.end == .exited(0), "\(again.log)")
      #expect(
        again.log.contains("\(tip.prefix(12)), the default branch's tip, is reviewed already"))
    }
  }

  /// Prints how the system's resolver and a request end for each host of its words, a line for each of the two families, as
  /// `4 kite.example 0.0.0.0 refused`.
  private let looksHostsUp = """
    use Socket qw(:addrinfo AF_INET AF_INET6 SOCK_STREAM);
    use Errno;
    for my $host (@ARGV) {
      for ([4, AF_INET], [6, AF_INET6]) {
        my ($number, $family) = @$_;
        my ($why, @found) = getaddrinfo($host, 443, {family => $family, socktype => SOCK_STREAM});
        my @ends;
        for (@found) {
          push @ends, (getnameinfo($_->{addr}, NI_NUMERICHOST))[1];
          socket(my $to, $family, SOCK_STREAM, 0) or die $!;
          push @ends, connect($to, $_->{addr}) ? "answered" : $!{ECONNREFUSED} ? "refused" : "$!";
        }
        print join(" ", $number, $host, @ends ? @ends : "none"), "\\n";
      }
    }
    """

  /// A host that the default branch closes to reviews is found at an address on which nothing answers, for IPv4 and IPv6, with a
  /// dot at its end too, and so is one that the machine's own file gives another address, whose other lines stay. Nothing is
  /// asked of the internet: the names are the machine's own, or under .invalid, which no DNS server knows. A machine that shows
  /// its reviews all of /etc has the review's file in that folder's place for it all the same.
  @Test(arguments: [false, true])
  func aHostThatIsClosedToReviewsRefusesEachRequestInTheSandbox(showsEtc: Bool) throws {
    let names = try String(contentsOfFile: "/etc/hosts", encoding: .utf8).split(separator: "\n")
      .flatMap { $0.prefix { $0 != "#" }.split(whereSeparator: \.isWhitespace).dropFirst() }
    let machines = try #require(
      names.first { $0 != "localhost" && $0.wholeMatch(of: /[a-z0-9-]+/) != nil },
      "/etc/hosts gives no name but localhost, as Debian's gives the machine's, so none is there to be closed: \(names)"
    )
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ProgramEnvironment.ofThisProcess(adding: ["HOME": home])
      if showsEtc {
        let file = "\(home)/.config/one-gate/review.json"
        let given = try String(contentsOfFile: file, encoding: .utf8)
        let shown = given.replacing("\"shown\": [", with: "\"shown\": [\"/etc\", ")
        try #require(shown != given)
        try Data(shown.utf8).write(to: URL(fileURLWithPath: file))
      }
      let hosts = ["closed.one-gate.invalid", String(machines)]
      _ = try pushed(
        [
          "one-gate.json":
            "{ \"hosts-closed-to-reviews\": [\(hosts.map { "\"\($0)\"" }.joined(separator: ", "))] }\n"
        ], "Close them", in: checkout)
      try requirePassed(try oneGate("review", "range", in: checkout, environment: environment))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      let asked = hosts + ["closed.one-gate.invalid.", "CLOSED.one-gate.invalid"]
      try reviewer(
        """
        perl -e '\(looksHostsUp)' \(asked.joined(separator: " ")) || exit 1
        echo "localhost is $(getent ahostsv4 localhost | head -1 | cut -d ' ' -f 1)"
        echo 'Points raised: 0'

        """, in: home)
      let (end, text) = try oneGate("review", "range", in: checkout, environment: environment)
      #expect(end == .exited(0), "\(text)")
      let answer = try String(
        contentsOfFile: try theAnswerKept(in: home, ofTheRangeEndingAt: tip), encoding: .utf8)
      let wanted =
        asked.flatMap { ["4 \($0) 0.0.0.0 refused", "6 \($0) :: refused"] }
        + ["localhost is 127.0.0.1", "Points raised: 0"]
      #expect(answer.split(separator: "\n").map(String.init) == wanted, "\(answer)")
    }
  }

  /// A range whose review fails is refused, noted with its time, and one finding of its range; the next review of a
  /// range holding its tip closes it as reviewed, given the tip's tree alone without the paths left out and each
  /// commit's patch beside it, as its trees hold such paths. A spent quota is noted nowhere and writes no finding.
  @Test func aFailedRangeIsAFindingClosedOnceItsTipIsReviewed() throws {
    try withARepositoryToReview(secrets: true) { checkout, home in
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home])))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer("echo 'QUOTA SPENT until Monday'\nexit 1\n", in: home)
      let spent = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(spent.end == .exited(0), "\(spent.log)")
      #expect(spent.log.contains("fake's quota is spent, so the range "), "\(spent.log)")
      #expect(try !hasANoteOnOrigin(tip, of: "fake", in: checkout))
      #expect(
        try findingsFile("kite/failed-range-\(tip.prefix(12))-fake.md", beside: checkout) == nil)
      try reviewer("echo 'a private word'\nexit 3\n", in: home)
      let failed = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(failed.end == .exited(1), "\(failed.log)")
      #expect(
        failed.log.contains("the review failed, as the reviewer ended with"), "\(failed.log)")
      let id = "kite/failed-range-\(tip.prefix(12))-fake"
      let open = try #require(try findingsFile("\(id).md", beside: checkout), "\(failed.log)")
      #expect(open.contains("state: open"))
      #expect(open.contains("failures: 1"))
      #expect(!open.contains("a private word"))
      try reviewer(
        """
        for left in secrets .claude; do [ ! -e $left ] || { echo $left is given; exit 1; }; done
        [ -f kite.txt ] || { echo no tree; exit 1; }
        ls /review/range/commits/0001-*.patch >/dev/null || { echo no patch; exit 1; }
        echo 'Points raised: 0'
        """, in: home)
      let reviewed = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(reviewed.end == .exited(0), "\(reviewed.log)")
      let closed = try #require(try findingsFile("\(id).md", beside: checkout))
      #expect(closed.contains("outcome: reviewed \(start)..\(tip)"), "\(closed)")
      #expect(
        try noteOnOrigin(of: tip, in: checkout).hasSuffix("fake a-model range \(start)..\(tip) 0"))
    }
  }

  /// Where the findings of a review stand with no note, as a run ended between its two pushes, the note is written from them and
  /// the reviewer is not run. The finding is OneGate's own, of a review whose note origin refused.
  @Test func findingsWithNoNoteAreNotedAndNotReviewedAgain() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ProgramEnvironment.ofThisProcess(adding: ["HOME": home])
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      try requirePassed(try oneGate("review", "range", in: checkout, environment: environment))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      let hooks = "\((checkout as NSString).deletingLastPathComponent)/kite.git/hooks"
      try write(
        ["update": "#!/bin/sh\n[ \"$1\" != refs/notes/commit-review/fake ]\n"], in: hooks)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: "\(hooks)/update")
      try reviewer(
        """
        printf '# A point\\n\\nIt was.\\n' > /review/found/1.md
        echo 'Points raised: 1'

        """, in: home)
      let cut = try oneGate("review", "range", in: checkout, environment: environment)
      #expect(cut.end == .exited(1), "\(cut.log)")
      #expect(try !hasANoteOnOrigin(tip, of: "fake", in: checkout), "\(cut.log)")
      let id = "kite/range-\(tip.prefix(12))-fake-1"
      let finding = try #require(try findingsFile("\(id).md", beside: checkout), "\(cut.log)")
      #expect(finding.contains("\nreviewed: \(start)..\(tip)\n"), "\(finding)")

      try FileManager.default.removeItem(atPath: "\(hooks)/update")
      try reviewer("echo it ran\nexit 1\n", in: home)
      let (end, text) = try oneGate("review", "range", in: checkout, environment: environment)
      #expect(end == .exited(0), "\(text)")
      #expect(!text.contains("reviews in the sandbox"), "\(text)")
      #expect(try noteOnOrigin(of: tip, in: checkout) == "fake a-model range \(start)..\(tip) 1")
      #expect(try findingsFile("\(id).md", beside: checkout) == finding)
    }
  }

  /// The timer's run notes a start on a clone the reviewer has reviewed no range of, reviews a range once it is due, a
  /// day after its first commit, and passes over one that is not due yet.
  @Test func theTimerReviewsARangeOnceItIsDue() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      let first = try oneGate(
        "review", "waiting", "--each", folder, in: folder,
        environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(first.end == .exited(0), "\(first.log)")
      #expect(try noteOnOrigin(of: start, in: checkout) == "fake a-model start \(start)")
      // two days old, so its range is due
      let old = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout, daysAgo: 2)
      try reviewer("echo 'Points raised: 0'\n", in: home)
      let due = try oneGate(
        "review", "waiting", "--each", folder, in: folder,
        environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(due.end == .exited(0), "\(due.log)")
      #expect(try noteOnOrigin(of: old, in: checkout) == "fake a-model range \(start)..\(old) 0")
      let fresh = try pushed(["string.txt": "a string\n"], "Add a string", in: checkout)
      let notDue = try oneGate(
        "review", "waiting", "--each", folder, in: folder,
        environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(notDue.end == .exited(0), "\(notDue.log)")
      #expect(notDue.log.contains("fake: nothing begun"), "\(notDue.log)")
      let (end, _) = try attemptInOneLog([
        "git", "--git-dir", "\(folder)/kite.git", "notes", "--ref", "refs/notes/commit-review/fake",
        "show", fresh,
      ])
      #expect(end != .exited(0))
    }
  }

  /// A folder of one point's proofs that cannot be read, as the reviewer took its rights, is left out of the answer by its name,
  /// and nothing else is: the review ends well, its point is a finding that names what was left out, the note counts it and names
  /// no folder of the machine, and nothing of the review's folder stays.
  @Test func aFolderOfProofsThatCannotBeReadIsLeftOutAndItsPointStands() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ProgramEnvironment.ofThisProcess(adding: ["HOME": home])
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      try requirePassed(try oneGate("review", "range", in: checkout, environment: environment))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer(
        """
        printf '# A point\\n' > /review/found/1.md
        mkdir -p /review/found/1/deep && chmod 000 /review/found/1 || exit 1
        echo 'Points raised: 1'

        """, in: home)
      let (end, text) = try oneGate("review", "range", in: checkout, environment: environment)
      #expect(end == .exited(0), "\(text)")
      // the whole note, so no folder of the machine is in it
      #expect(try noteOnOrigin(of: tip, in: checkout) == "fake a-model range \(start)..\(tip) 1")
      let short = tip.prefix(12)
      let finding = try #require(
        try findingsFile("kite/range-\(short)-fake-1.md", beside: checkout), "\(text)")
      #expect(finding.contains("# A point"), "\(finding)")
      #expect(
        finding.contains(
          "Left out of the answer: found/1/, which cannot be read: Permission denied."),
        "\(finding)")
      #expect(try findingsFile("kite/failed-range-\(short)-fake.md", beside: checkout) == nil)
      _ = try theAnswerKept(in: home, ofTheRangeEndingAt: tip)
    }
  }

  /// An answer that cannot be read as a whole, as the reviewer took the rights of the folder of its points or of a point's own
  /// file, is the range's failure like any other: noted, with none of the machine's folders in the note, so that the range waits
  /// a day and holds no other back, and one open finding, which says what could not be read; and nothing of the review's folder
  /// stays.
  @Test(arguments: [
    (taken: "/review/found", why: "/found was not read, as the system answered Permission denied"),
    (taken: "/review/found/1.md", why: "found/1.md, which cannot be read: Permission denied"),
  ])
  func anAnswerThatCannotBeReadIsNotedAsAFailure(taken: String, why: String) throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ProgramEnvironment.ofThisProcess(adding: ["HOME": home])
      try requirePassed(try oneGate("review", "range", in: checkout, environment: environment))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer(
        """
        printf '# A point\\n' > /review/found/1.md
        chmod 000 \(taken) || exit 1
        echo 'Points raised: 1'

        """, in: home)
      let (end, text) = try oneGate("review", "range", in: checkout, environment: environment)
      #expect(end == .exited(1), "\(text)")
      let note = try noteOnOrigin(of: tip, in: checkout)
      #expect(note.contains(" failed at "), "\(note)")
      #expect(!note.contains(home), "\(note)")
      let short = tip.prefix(12)
      let finding = try #require(
        try findingsFile("kite/failed-range-\(short)-fake.md", beside: checkout), "\(text)")
      #expect(finding.contains("state: open"), "\(finding)")
      #expect(finding.contains(why), "\(finding)")
      #expect(try findingsFile("kite/range-\(short)-fake-1.md", beside: checkout) == nil)
      _ = try theAnswerKept(in: home, ofTheRangeEndingAt: tip)
    }
  }

  /// Points that cannot be written are the range's failure, noted and one finding, as a range with no note would be
  /// reviewed again at each of the timer's runs, before every other. git takes no file of the name `git~1`.
  @Test func pointsThatCannotBeWrittenAreTheRangesFailure() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home])))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer(
        """
        mkdir /review/found/1; echo x > '/review/found/1/git~1'
        printf '# A point\\n\\nWhere: kite.txt\\n' > /review/found/1.md
        echo 'Points raised: 1'
        """, in: home)
      let (end, text) = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(end == .exited(1), "\(text)")
      let note = try noteOnOrigin(of: tip, in: checkout)
      #expect(note.contains("write its points, as its finding says"), "\(note)")
      let finding = try findingsFile(
        "kite/failed-range-\(tip.prefix(12))-fake.md", beside: checkout)
      #expect(finding?.contains("git~1") == true, "\(finding ?? text)")
    }
  }

  /// A reviewer whose program is not on the machine is refused before anything is noted.
  @Test func aReviewerWithNoProgramIsRefused() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home])))
      _ = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try FileManager.default.removeItem(atPath: "\(home)/reviewer.sh")
      let (end, text) = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("the program \(home)/reviewer.sh, which is no file"), "\(text)")
    }
  }

  /// A quota spent on a plan ends the timer's run before its range, which would be spent too.
  @Test func aQuotaSpentOnAPlanEndsTheRunsRange() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home])))
      let tip = try pushed(["plans/a.md": "# A plan\n"], "A plan", in: checkout, daysAgo: 2)
      try reviewer("echo 'QUOTA SPENT until Monday'\nexit 1\n", in: home)
      let (end, text) = try oneGate(
        "review", "waiting", "--each", folder, in: folder,
        environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.contains("fake: plans 1, and its quota is spent"),
        "\(text)")
      #expect(!(try noteOnOrigin(of: tip, in: checkout)).contains(" range "))
    }
  }

  /// A repository that has the name of a folder the review mounts is reviewed like any other: its copy hides neither
  /// the folder of points nor that of patches.
  @Test(arguments: ["found", "range"]) func aRepositoryNamedAsAReviewsFolderIsReviewed(name: String)
    throws
  {
    try withARepositoryToReview(secrets: true) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      let origin = "\(folder)/\(name).git"
      try FileManager.default.moveItem(atPath: "\(folder)/kite.git", toPath: origin)
      try git(["remote", "set-url", "origin", origin], in: checkout)
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home])))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer(
        """
        [ -f kite.txt ] || { echo no tree; exit 1; }
        ls /review/range/commits/0001-*.patch >/dev/null || { echo no patch; exit 1; }
        printf '# A point\\n' > /review/found/1.md
        echo 'Points raised: 1'
        """, in: home)
      let (end, text) = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(end == .exited(0), "\(text)")
      let finding = try findingsFile(
        "\(name)/range-\(tip.prefix(12))-fake-1.md", beside: checkout)
      #expect(finding != nil)
    }
  }

  /// Of two reviewers one reviews a range, which goes on to the second where the first's quota is spent, and the range after it
  /// begins there whoever has it; a variable a reviewer is given reaches it alone.
  @Test func aRangeGoesOnToTheNextReviewerAndEachIsGivenItsOwnVariables() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      try withASecondReviewer("echo 'QUOTA SPENT until Monday'; exit 1", in: home)
      let environment = ["HOME": home, "KEY_OF_OTHER": "a-value-of-its-own"]
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      let first = try oneGate(
        "review", "waiting", "--each", folder, in: folder,
        environment: .ofThisProcess(adding: environment))
      #expect(first.end == .exited(0), "\(first.log)")
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer(
        "[ -z \"$OTHER_KEY\" ] || { echo the key is given; exit 1; }\necho 'Points raised: 0'\n",
        in: home)
      let spent = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: environment))
      #expect(spent.end == .exited(0), "\(spent.log)")
      #expect(try noteOnOrigin(of: tip, in: checkout) == "fake a-model range \(start)..\(tip) 0")
      #expect(spent.log.contains("other's quota is spent, so the range "), "\(spent.log)")
      #expect(try !hasANoteOnOrigin(tip, of: "other", in: checkout))
      try withASecondReviewer(
        "[ \"$OTHER_KEY\" = a-value-of-its-own ] || { echo no key; exit 1; }\necho 'Points raised: 0'",
        in: home)
      let next = try pushed(["kite.txt": "a red kite\n"], "Paint the kite", in: checkout)
      let given = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: environment))
      #expect(given.end == .exited(0), "\(given.log)")
      let noteOfOther = try answer([
        "git", "--git-dir", "\(folder)/kite.git", "notes", "--ref",
        "refs/notes/commit-review/other", "show", next,
      ])
      #expect(noteOfOther == "other a-model range \(tip)..\(next) 0")
      #expect(try !hasANoteOnOrigin(next, of: "fake", in: checkout))
      #expect(!given.log.contains("a-value-of-its-own"))
    }
  }

  /// The range that one reviewer failed goes on to the next, and the command ends well once that one made it; a reviewer whose variable the
  /// command was not started with is refused before any reviews.
  @Test func aRangeThatOneReviewerFailedGoesOnToTheNext() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ["HOME": home, "KEY_OF_OTHER": "a-value-of-its-own"]
      try withASecondReviewer("exit 3", in: home)
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      let first = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: environment))
      #expect(first.end == .exited(0), "\(first.log)")
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer("echo 'Points raised: 0'\n", in: home)
      let without = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(without.end == .exited(1), "\(without.log)")
      #expect(
        without.log.contains(
          "gives the reviewer other the variables KEY_OF_OTHER, which this command was not started"),
        "\(without.log)")
      #expect(!without.log.contains("reviews in the sandbox"), "\(without.log)")
      let failed = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: environment))
      #expect(failed.end == .exited(0), "\(failed.log)")
      #expect(
        failed.log.contains("other did not make it, so the range goes on to fake"),
        "\(failed.log)")
      #expect(try hasANoteOnOrigin(tip, of: "other", in: checkout))
      #expect(try noteOnOrigin(of: tip, in: checkout) == "fake a-model range \(start)..\(tip) 0")
    }
  }

  /// In the timer's run too, the quota one reviewer spent on a plan leaves the other the plan and then its range.
  @Test func aQuotaSpentLeavesTheOtherReviewerThePlanAndTheRange() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      let environment = ["HOME": home, "KEY_OF_OTHER": "a-value-of-its-own"]
      try withASecondReviewer("echo 'QUOTA SPENT until Monday'; exit 1", in: home)
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: environment)))
      let tip = try pushed(["plans/a.md": "# A plan\n"], "A plan", in: checkout, daysAgo: 2)
      try reviewer("echo 'Points raised: 0'\n", in: home)
      let (end, text) = try oneGate(
        "review", "waiting", "--each", folder, in: folder,
        environment: .ofThisProcess(adding: environment))
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.contains(
          "other: plans 1, and its quota is spent"
        ),
        "\(text)")
      #expect(
        text.contains("fake: plans 1, ranges 1"), "\(text)")
      let note = try noteOnOrigin(of: tip, in: checkout)
      #expect(note.contains(" plan \(tip)^..\(tip) 0"), "\(note)")
      #expect(note.contains(" range "), "\(note)")
    }
  }

  /// In the timer's run a reviewer whose variable the run was not started with is refused before any reviews, and the
  /// failure of one leaves the other its turn, the run ending refused.
  @Test func aFailureInTheTimersRunLeavesTheOtherItsTurn() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      let environment = ["HOME": home, "KEY_OF_OTHER": "a-value-of-its-own"]
      try withASecondReviewer("exit 3", in: home)
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: environment)))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout, daysAgo: 2)
      try reviewer("echo 'Points raised: 0'\n", in: home)
      let without = try oneGate(
        "review", "waiting", "--each", folder, in: folder,
        environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(without.end == .exited(1), "\(without.log)")
      #expect(without.log.contains("the variables KEY_OF_OTHER"), "\(without.log)")
      #expect(!without.log.contains("reviews in the"), "\(without.log)")
      let (end, text) = try oneGate(
        "review", "waiting", "--each", folder, in: folder,
        environment: .ofThisProcess(adding: environment))
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("failed: \(checkout) by other, each said above"), "\(text)")
      #expect(try noteOnOrigin(of: tip, in: checkout).hasPrefix("fake a-model range "), "\(text)")
    }
  }

  /// A reviewer that prints the value of a variable it was given has failed, and neither its answer nor a finding holds
  /// the value.
  @Test func anAnswerThatHoldsAGivenValueIsKeptNowhere() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ["HOME": home, "KEY_OF_OTHER": "a-value-of-its-own"]
      try withASecondReviewer(
        "printf '# A point\\n\\n%s\\n' \"$OTHER_KEY\" > /review/found/1.md; echo 'Points raised: 1'",
        in: home)
      try reviewer("echo 'Points raised: 0'\n", in: home)
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: environment)))
      _ = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      let found = try oneGate(
        "review", "range", "--reviewer", "other", in: checkout,
        environment: .ofThisProcess(adding: environment))
      #expect(found.end == .exited(1), "\(found.log)")
      _ = try pushed(["kite.txt": "a red kite\n"], "Paint the kite", in: checkout)
      try withASecondReviewer("echo \"$OTHER_KEY\"; echo 'Points raised: 0'", in: home)
      let printed = try oneGate(
        "review", "range", "--reviewer", "other", in: checkout,
        environment: .ofThisProcess(adding: environment))
      #expect(printed.end == .exited(1), "\(printed.log)")
      #expect(printed.log.contains("held the value of OTHER_KEY"), "\(printed.log)")
      let findings = "\((checkout as NSString).deletingLastPathComponent)/findings.git"
      for held in [
        found.log, printed.log,
        try answer(["git", "--git-dir", findings, "log", "--patch", "main"]),
      ] { #expect(!held.contains("a-value-of-its-own"), "\(held)") }
      let kept = try attemptInOneLog(["grep", "-r", "a-value-of-its-own", "\(home)/.cache"])
      #expect(kept.end == .exited(1), "\(kept.log)")
    }
  }

  /// For a shell: the units of the reviews of the program `$pid`, a line for each. What wants none left counts them by the same
  /// words before. A systemctl that fails is a line too, as no answer is not none.
  private let unitsOfTheRun = """
    units() {
      local listed
      listed=$(systemctl --user list-units --full --plain --no-legend) || { echo "systemctl ended with $?"; return; }
      echo "$listed" | grep -oE "^\(shapeOfAReviewsUnit(by: "${pid}"))"
    }
    """

  /// Every review's unit stands in one slice, which has the machine's file's bound of all of them and no swap, and one weight
  /// against the user's other services, and it keeps the bound of its own.
  @Test func aReviewStandsInTheSliceThatBoundsAllOfThem() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ["HOME": home]
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: environment)))
      _ = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer("echo x > /review/found/begun; sleep 900\n", in: home)
      let running = "\(home)/.cache/one-gate/reviews/.running"
      let seen = try attemptInOneLog(
        [
          "bash", "-c",
          """
          \(unitsOfTheRun)
          "$ONE_GATE" review range & pid=$!
          until ls "\(running)"/*/found/begun >/dev/null 2>&1 || ! kill -0 $pid; do sleep 0.05; done
          unit=$(units)
          echo "seen $(systemctl --user show "$unit" -p Slice -p MemoryMax -p MemorySwapMax | sort | tr '\\n' ' ')"
          echo "seen $(systemctl --user show one_gate_reviews.slice -p MemoryMax -p MemorySwapMax -p CPUWeight | sort | tr '\\n' ' ')"
          kill -TERM $pid; wait $pid
          """,
        ], in: checkout, environment: .ofThisProcess(adding: environment))
      let lines = seen.log.split(separator: "\n").filter { $0.hasPrefix("seen ") }
      #expect(
        lines == [
          "seen MemoryMax=17179869184 MemorySwapMax=0 Slice=one_gate_reviews.slice ",
          "seen CPUWeight=20 MemoryMax=25769803776 MemorySwapMax=0 ",
        ], "\(seen.log)")
    }
  }

  /// A stop of the timer's run with a review of each reviewer under way, each of a repository of its own, one of which answers nothing and heeds no signal: both
  /// sandboxes end, no note is written, no folder stays, and the run has ended within a minute.
  @Test func aStopOfTheRunEndsTheSandboxOfEachReview() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      let begins = "echo x > /review/found/begun; "
      try withASecondReviewer("\(begins)trap '' TERM; while :; do sleep 1; done", in: home)
      let environment = ["HOME": home, "KEY_OF_OTHER": "a-value-of-its-own"]
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: environment)))
      // another repository beside it, whose ranges have begun by the notes that the mirror holds
      let reed = "\(folder)/reed"
      try git(["clone", "--quiet", "--mirror", "\(folder)/kite.git", "\(reed).git"], in: folder)
      try git(["clone", "--quiet", "\(reed).git", reed], in: folder)
      let tips = [
        try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout, daysAgo: 2),
        try pushed(["reed.txt": "a reed\n"], "Add a reed", in: reed, daysAgo: 2),
      ]
      try reviewer("\(begins)sleep 900\n", in: home)
      let running = "\(home)/.cache/one-gate/reviews/.running"
      let ended = try attemptInOneLog(
        [
          "bash", "-c",
          """
          \(unitsOfTheRun)
          "$ONE_GATE" review waiting --each "\(folder)" & pid=$!
          until [ "$(ls "\(running)"/*/found/begun 2>/dev/null | wc -l)" = 2 ] || ! kill -0 $pid; do sleep 0.05; done
          echo "units $(units | wc -l) folders $(ls "\(running)" | wc -l)"
          SECONDS=0; kill -TERM $pid; wait $pid
          echo "$? $((SECONDS < 60)) units $(units | wc -l) folders $(ls "\(running)" | wc -l)"
          """,
        ], in: checkout, environment: .ofThisProcess(adding: environment))
      let lines = ended.log.split(separator: "\n")
      #expect(lines.contains("units 2 folders 2"), "\(ended.log)")
      #expect(lines.last == "143 1 units 0 folders 0", "\(ended.log)")
      for (repository, tip) in zip(["kite", "reed"], tips) {
        for reviewer in ["fake", "other"] {
          let noted = try attemptInOneLog([
            "git", "--git-dir", "\(folder)/\(repository).git", "notes", "--ref",
            "refs/notes/commit-review/\(reviewer)", "show", tip,
          ])
          #expect(noted.end != .exited(0), "\(noted.log)")
        }
      }
    }
  }

  /// What a review's sandbox holds of the machine: the system's programs, the tools `shown`, read-only, and the
  /// reviewer's own folders, with a home at the home folder's path that has the copied sign-in alone. Of the rest of the
  /// machine it has no folder, no process, no socket, no variable, no port of the loopback address, and no right; its
  /// terminals and its shared memory are its own, and of the control groups, by which the user's other programs could be
  /// ended, it writes to none but its own unit's memory.pressure, which ends nothing.
  @Test func aSandboxHoldsNothingElseOfTheMachine() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home])))
      _ = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      let folder = (checkout as NSString).deletingLastPathComponent
      let port = try attemptInOneLog(
        [
          "bash", "-c",
          // listens for as long as the test runs, and says its port once it does
          """
          python3 -I -c 'import socket,time
          s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen()
          open("port","w").write(str(s.getsockname()[1])); time.sleep(40)' >/dev/null 2>&1 &
          until [ -s port ]; do sleep 0.05; done
          : 2>/dev/null 3<>/dev/tcp/127.0.0.1/$(cat port) || exit 1
          cat port
          """,
        ], in: folder)
      #expect(port.end == .exited(0), "\(port.log)")
      try reviewer(
        """
        no() { echo "$1"; exit 1; }
        [ "$HOME" = "\(home)" ] || no "its home is $HOME"
        [ "$(find ~ -type f | sort | tr '\\n' ' ')" = "$HOME/sign/in $HOME/tools/kite " ] || no "its home holds $(find ~)"
        ! touch ~/tools/kite 2>/dev/null || no "a tool is written"
        ! touch /usr/kite 2>/dev/null || no "the system is written"
        ! touch /kite 2>/dev/null || no "the root is written"
        echo x > ~/x && echo x > /tmp/x || no "its home or /tmp is not written"
        for left in "\(checkout)" "\(folder)/findings.git" /run/user /run/docker.sock /var/run/docker.sock /etc/shadow; do
          [ ! -e "$left" ] || no "$left is given"
        done
        [ "$(ls -d /home/* 2>/dev/null)" = "" ] || no "a home is given: $(ls /home)"
        given="HOME|PATH|LANG|USER|LOGNAME|SHELL|PWD|INVOCATION_ID|MANAGERPID|SYSTEMD_EXEC_PID|MEMORY_PRESSURE_(WATCH|WRITE)"
        others=$(env | cut -d= -f1 | grep -v -x -E "$given")
        [ -z "$others" ] || no "it is given the variables $others"
        groups=$(find /sys/fs/cgroup -writable 2>/dev/null | grep -v '/one-gate-review-[^/]*/memory.pressure$')
        [ -z "$groups" ] || no "it writes to $groups"
        [ "$(ls /dev/pts)" = ptmx ] || no "it is given the terminals $(ls /dev/pts)"
        python3 -I -c 'import pty; pty.openpty()' || no "it opens no terminal of its own"
        [ -O /dev/shm ] || no "its shared memory is the machine's, which root owns"
        touch /dev/shm/x || no "its shared memory is not written"
        [ "$(ps -e -o comm= | grep -c -v -E '^(pasta|catatonit|fake|sh|ps|grep)')" = 0 ] || no "it sees $(ps -e)"
        grep -q '^CapEff:[[:space:]]*0*$' /proc/self/status || no "it has a right"
        grep -q '^NoNewPrivs:[[:space:]]*1$' /proc/self/status || no "it may gain a right"
        [ "$(id -u)" = "\(getuid())" ] || no "it runs as $(id)"
        ! bash -c ': 3<>/dev/tcp/127.0.0.1/\(port.log)' 2>/dev/null || no "a port of the machine's loopback is reached"
        echo 'Points raised: 0'
        """, in: home)
      let (end, text) = try oneGate(
        "review", "range", in: checkout,
        environment: .ofThisProcess(adding: ["HOME": home, "SSH_AUTH_SOCK": "\(folder)/agent"]))
      let answers = try attemptInOneLog([
        "sh", "-c", "cat '\(home)'/.cache/one-gate/reviews/kite/*.txt",
      ])
      #expect(end == .exited(0), "\(text)\n\(answers.log)")
    }
  }

  /// A reviewer a signal ended is a failure that says so, as the wrappers about it answer its status.
  @Test func aKilledReviewerIsAFailureWithItsStatus() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home])))
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer("echo 'Points raised: 0'; kill -9 $$\n", in: home)
      let (end, text) = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(end == .exited(1), "\(text)")
      let note = try noteOnOrigin(of: tip, in: checkout)
      #expect(note.hasSuffix("the reviewer ended with exit status 137"), "\(note)")
    }
  }

  /// A review ended by a signal takes its sandbox and its folder with it; one whose program was killed leaves both, and
  /// the next review stops the one and deletes the other.
  @Test(arguments: ["TERM", "KILL"]) func noSandboxOutlivesItsReviewPastTheNext(signal: String)
    throws
  {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let environment = ["HOME": home]
      try requirePassed(
        oneGate(
          "review", "range", in: checkout, environment: .ofThisProcess(adding: environment)))
      _ = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      // the folder of no rights is in the review's, whose /tmp it is
      try reviewer(
        "mkdir -p /tmp/locked/inside; chmod 0 /tmp/locked; echo x > /review/found/begun; sleep 900\n",
        in: home)
      let running = "\(home)/.cache/one-gate/reviews/.running"
      let ended = try attemptInOneLog(
        [
          "bash", "-c",
          """
          \(unitsOfTheRun)
          "$ONE_GATE" review range & pid=$!
          until ls "\(running)"/*/found/begun >/dev/null 2>&1 || ! kill -0 $pid; do sleep 0.05; done
          echo "before: units $(units | wc -l) folders $(ls "\(running)" | wc -l)"
          kill -\(signal) $pid; wait $pid
          echo "$pid units $(units | wc -l) folders $(ls "\(running)" | wc -l)"
          """,
        ], in: checkout, environment: .ofThisProcess(adding: environment))
      let lines = ended.log.split(separator: "\n")
      #expect(lines.contains("before: units 1 folders 1"), "\(ended.log)")
      let last = try #require(lines.last)
      let left = signal == "KILL" ? 1 : 0
      #expect(last.hasSuffix(" units \(left) folders \(left)"), "\(ended.log)")
      let process = try #require(Int32(last.prefix { $0 != " " }), "\(ended.log)")
      try reviewer("echo 'Points raised: 0'\n", in: home)
      let next = try oneGate(
        "review", "range", in: checkout, environment: .ofThisProcess(adding: environment))
      #expect(next.end == .exited(0), "\(next.log)")
      let units = try answer(["bash", "-c", "pid=\(process)\n\(unitsOfTheRun)\nunits | cat"])
      #expect(units == "", "\(units)")
      let folders = try FileManager.default.contentsOfDirectory(atPath: running)
      #expect(folders.isEmpty, "\(folders)")
    }
  }
#endif
