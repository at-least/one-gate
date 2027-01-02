#if os(macOS)
  import Foundation
  import ProcessRunner
  import Testing

  /// Whether macOS starts a sandbox here, which it does inside no other.
  private func startsASeatbelt() throws -> Bool {
    try attempt(["sandbox-exec", "-p", "(version 1)(allow default)", "/usr/bin/true"]).end
      == .exited(0)
  }

  private let whereItRuns: Comment =
    "sandbox-exec starts nothing here, as inside another sandbox: run make test outside of one"

  /// What a reviewer's script says and fails by, the folders of the machine it is held from, and how many points it says at its
  /// end that it `raises`.
  private func script(_ home: String, _ body: String, raises count: Int) -> String {
    """
    #!/bin/sh
    no() { echo "$1"; exit 1; }
    machine='\(home)'
    review=$(cd "$HOME/.." && pwd -P)
    # fails where the prompt names no such path
    named() { case $prompt in *"$1"*) ;; *) no "the prompt does not name $1: $prompt" ;; esac; }
    prompt=$1
    case $prompt in */review/*) no "the prompt names a folder of Linux's sandbox: $prompt" ;; esac
    \(body)
    echo 'Points raised: \(count)'

    """
  }

  /// A repository with a commit that waits for its review, and the machine that reviews it.
  private struct Waiting {
    let checkout: String
    let origin: String
    let home: String
    let environment: ProgramEnvironment
    /// The commit that waits, the tip of origin's main.
    let tip: String

    func reviewRange() throws -> (end: End, log: String) {
      try oneGate("review", "range", in: checkout, environment: environment)
    }

    /// `files` pushed to origin's main: their commit.
    func pushed(_ files: [String: String], _ message: String) throws -> String {
      try write(files, in: checkout)
      try commit(message, in: checkout)
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      return try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
    }

    /// The lines that are noted on `commit` at origin, of the reviewer.
    func noted(on commit: String) throws -> String {
      try attemptInOneLog([
        "git", "--git-dir", origin, "notes", "--ref", "refs/notes/commit-review/fake", "show",
        commit,
      ]).log
    }

    /// The file at `path` of the findings' main, nil where there is none.
    func findingsFile(_ path: String) throws -> String? {
      let findings = "\((home as NSString).deletingLastPathComponent)/findings.git"
      let (end, text) = try attemptInOneLog(["git", "--git-dir", findings, "show", "main:\(path)"])
      return end == .exited(0) ? text : nil
    }

    /// All that the reviewer answered, as it is kept.
    func answers() throws -> String {
      try attemptInOneLog([
        "sh", "-c", #"cat "$1"/.cache/one-gate/reviews/kite/*.txt"#, "sh", home,
      ]).log
    }

    /// What the session of the repository was told, by the words of the program that tells it; empty where nobody was.
    func told() throws -> String {
      try attemptInOneLog(["sh", "-c", #"[ ! -e "$1/told" ] || cat "$1/told""#, "sh", home]).log
    }

    /// The folders of reviews that are left, of which there is none once each has ended.
    func foldersLeft() throws -> [String] {
      try FileManager.default.contentsOfDirectory(
        atPath: "\(home)/.cache/one-gate/reviews/.running")
    }
  }

  /// `work` with a commit that waits for a review by `script`, in a home whose machine's file gives the reviewer `fake` the
  /// variable A_KEY from the command's KEY_OF_KITE and shows its folder `tools`, once `prepare` is done there. The script says at
  /// its end that it `raises` so many points.
  ///
  /// The repository's gate runs on macOS alone: one with no gate of its own is Linux's to review.
  private func withACommitThatWaits<Given>(
    for body: String, raises count: Int = 0,
    beside prepare: (_ home: String) throws -> Void = { _ in },
    _ work: (Waiting) throws -> Given
  ) throws -> Given {
    let unit = #"{"step": "unit", "run": ["true"], "always-runs": true, "fix": "mend it"}"#
    let gate = describedGate([unit], systems: "\"macOS\"")
    return try inRepository(["README.md": "kite\n", "one-gate.json": gate]) { checkout in
      let folder = (checkout as NSString).deletingLastPathComponent
      let (origin, findings) = ("\(folder)/kite.git", "\(folder)/findings.git")
      for bare in [origin, findings] {
        try git(["init", "--quiet", "--bare", "--initial-branch=main", bare], in: folder)
        try git(["push", "--quiet", bare, "main"], in: checkout)
      }
      try git(["remote", "add", "origin", origin], in: checkout)
      try git(["fetch", "--quiet", "origin"], in: checkout)
      try git(["remote", "set-head", "origin", "main"], in: checkout)
      let home = "\(folder)/home"
      try write(
        [
          "reviewer.sh": script(home, body, raises: count), "prompt.md": "Review it.\n",
          "tools/kite": "a tool\n",
          "secret": "a secret of the home\n",
          "tell.sh": "#!/bin/sh\nprintf '%s\\n' \"$@\" > '\(home)/told'\n",
          ".config/one-gate/review.json": """
          {"findings": "\(findings)",
           "reviewers": [{"name": "fake", "model": "a-model", "program": "\(home)/reviewer.sh",
            "words": ["{prompt}"], "copied": [], "marks": [], "environment": {"A_KEY": "KEY_OF_KITE"},
            "plan-prompt": "\(home)/prompt.md", "range-prompt": "\(home)/prompt.md",
            "quota-spent": "QUOTA SPENT", "tell": ["\(home)/tell.sh", "{repository}", "{message}"], "at-once": 1}],
           "shown": ["\(home)/tools"], "memory": "24G"}
          """,
        ], in: home)
      for program in ["reviewer.sh", "tell.sh"] { try makeExecutable("\(home)/\(program)") }
      try prepare(home)
      let environment = ProgramEnvironment.ofThisProcess(adding: [
        // by the second Foundation finds the home
        "HOME": home, "CFFIXED_USER_HOME": home, "KEY_OF_KITE": "the-value-of-the-key",
        "SSH_AUTH_SOCK": "\(home)/agent",
      ])
      // the first notes where the reviewer's ranges begin
      try requirePassed(try oneGate("review", "range", in: checkout, environment: environment))
      try write(["kite.txt": "a kite\n"], in: checkout)
      try commit("Add a kite", in: checkout)
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      let tip = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      return try work(
        Waiting(
          checkout: checkout, origin: origin, home: home, environment: environment, tip: tip))
    }
  }

  /// A range reviewed by `script`, as `withACommitThatWaits` has it: nil where the script came to its end, and else all that the
  /// run printed and the reviewer answered.
  private func review(
    by body: String, beside prepare: (_ home: String) throws -> Void = { _ in }
  ) throws -> String? {
    try withACommitThatWaits(for: body, beside: prepare) { waiting in
      let (end, log) = try waiting.reviewRange()
      let note = try waiting.noted(on: waiting.tip)
      let passed = end == .exited(0) && note.hasSuffix("\(waiting.tip) 0")
      return passed ? nil : "\(log)\n\(note)\n\(try waiting.answers())"
    }
  }

  /// The reviewer reads its copy and what is shown, writes where its review is to, and is given its own variable alone, which
  /// stands in the words of no program.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func aReviewInASeatbeltReadsItsCopyAndWritesItsFolders() throws {
    let wrong = try review(
      by: """
        [ "$(pwd -P)" = "$review/repository/kite" ] || no "it runs in $(pwd -P)"
        [ "$(cat kite.txt)" = "a kite" ] || no "its copy holds $(ls)"
        [ "$(git log --format=%s | head -1)" = "Add a kite" ] || no "its history is $(git log 2>&1)"
        echo built > built || no "its copy is not written"
        [ "$(cat "$machine/tools/kite")" = "a tool" ] || no "what is shown is not read"
        mkdir "$review/found/a" && rmdir "$review/found/a" || no "the folder of its points is not written"
        [ "$TMPDIR" = "$review/tmp" ] || no "its TMPDIR is $TMPDIR"
        echo x > "$TMPDIR/x" && echo x > "$HOME/x" || no "its TMPDIR or its home is not written"
        [ "$CFFIXED_USER_HOME" = "$HOME" ] || no "Foundation finds the home $CFFIXED_USER_HOME"
        [ "$A_KEY" = the-value-of-the-key ] || no "its own variable is not given"
        given='HOME|CFFIXED_USER_HOME|TMPDIR|PATH|LANG|USER|LOGNAME|SHELL|A_KEY|PWD|OLDPWD|SHLVL|_|__CF_USER_TEXT_ENCODING'
        others=$(env | cut -d= -f1 | grep -v -x -E "$given")
        [ -z "$others" ] || no "it is given the variables $others"
        words=$(ps -axww -o command=) || no "ps does not run"
        case $words in *sandbox-exec*|*reviewer.sh*) ;; *) no "ps lists no program of the review" ;; esac
        case $words in *"$A_KEY"*) no "the value stands in the words of a program" ;; esac
        """)
    #expect(wrong == nil)
  }

  /// It reads and writes nothing else of the home, reads no other review, writes nothing that it may read alone, moves none of
  /// its folders out of its place, and has neither launchd nor a daemon of the user's do it for it.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func aReviewInASeatbeltReachesNothingElseOfTheHome() throws {
    var listens: String?
    defer { if let listens { _ = try? attempt(["kill", "-9", listens]) } }
    let wrong = try review(
      by: """
        ! cat "$machine/secret" 2>/dev/null || no "a file of the home is read"
        ! ls "$machine" 2>/dev/null || no "the home is listed"
        ! touch "$machine/written" 2>/dev/null || no "a file is made in the home"
        ! echo x 2>/dev/null > "$machine/secret" || no "a file of the home is written"
        ! rm "$machine/secret" 2>/dev/null || no "a file of the home is deleted"
        ! ls "$review/.." 2>/dev/null || no "the reviews that run are listed"
        ! cat "$review/../other/secret" 2>/dev/null || no "another review is read"
        ! touch "$review/../other/x" 2>/dev/null || no "another review is written"
        ! echo x 2>/dev/null > "$machine/tools/kite" || no "what is shown is written"
        ! echo x 2>/dev/null > "$review/seatbelt/profile.sb" || no "its walls are written"
        ! echo x 2>/dev/null > "$review/seatbelt/tools/swift" || no "its tools are written"
        ! rmdir "$review/found" 2>/dev/null || no "the folder of its points is deleted"
        copy=$(pwd -P)
        for kept in "$review/found" "$HOME" "$TMPDIR" "$copy"; do
          to=$copy
          [ "$kept" != "$copy" ] || to=$review/found
          ! mv "$kept" "$to/moved" 2>/dev/null || no "$kept is moved"
          [ -d "$kept" ] || no "$kept is not there any more"
        done
        /bin/launchctl version >/dev/null 2>&1
        [ $? = 126 ] || no "launchctl is started"
        ! (cd "$machine" && nc -U -w 1 agent </dev/null >/dev/null 2>&1) || no "a socket of the home is reached"
        """
    ) { home in
      // no name of a program's, so it is held for no review that was left
      try write(["other/secret": "another's\n"], in: "\(home)/.cache/one-gate/reviews/.running")
      let program = try answer([
        "sh", "-c",
        // by a name in its folder, as the whole path is longer than a socket's may be
        """
        cd "$1" || exit 1
        nc -klU agent >/dev/null 2>&1 &
        echo $!
        for _ in 1 2 3 4 5 6 7 8 9 10; do [ ! -S agent ] || break; sleep 0.2; done
        nc -U -w 1 agent </dev/null >/dev/null
        """, "sh", home,
      ])
      listens = program
    }
    #expect(wrong == nil)
  }

  /// A reviewer's script whose interpreter stands in the home and is not shown could not start in the walls, though the machine can
  /// run it: that is refused before a review is begun, and not noted as one that failed.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func anInterpreterThatASeatbeltHidesIsRefusedBeforeAReview() throws {
    try withACommitThatWaits(for: "") { waiting in
      let interpreter = "\(waiting.home)/bin/interpreter"
      try write(
        [
          "bin/interpreter": "#!/bin/sh\nexec /bin/sh \"$@\"\n",
          "reviewer.sh": "#!\(interpreter)\necho 'Points raised: 0'\n",
        ], in: waiting.home)
      for program in [interpreter, "\(waiting.home)/reviewer.sh"] { try makeExecutable(program) }
      let refs = ["git", "--git-dir", waiting.origin, "for-each-ref"]
      let before = try answer(refs)
      let (end, log) = try waiting.reviewRange()
      #expect(end != .exited(0), "\(log)")
      #expect(
        log.contains(
          "first line names \(interpreter) to run it, which is not in a review's sandbox"), "\(log)"
      )
      #expect(!log.contains("reviews in the sandbox of"), "\(log)")
      #expect(try answer(refs) == before, "the refused review is noted on origin")
    }
  }

  /// A program of the reviewer's finds a keychain of the review's own, open, and so none asks the user at the screen; the swift it
  /// finds is the one that makes no sandbox of its own.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func aReviewInASeatbeltHasAKeychainAndASwiftOfItsOwn() throws {
    let wrong = try review(
      by: """
        chain=$(security default-keychain) || no "it has no keychain"
        case $chain in
          *"$HOME/Library/Keychains/review.keychain-db"*) ;;
          *) no "its keychain is $chain" ;;
        esac
        security add-generic-password -a kite -s kite -w a-word || no "its keychain is not written"
        [ "$(security find-generic-password -a kite -s kite -w)" = a-word ] || no "its keychain is not read"
        [ "$(command -v swift)" = "$review/seatbelt/tools/swift" ] || no "its swift is $(command -v swift)"
        said=$(swift --version 2>&1) || no "swift ended with $?: $said"
        case $said in *"Swift version"*) ;; *) no "swift says $said" ;; esac
        """)
    #expect(wrong == nil)
  }

  /// A plan is reviewed in the tree of its commit, which is read alone, without the paths that may hold secrets or an agent's own
  /// rules; its points are noted on origin and told to the session, and the answer alone is kept.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func aPlanIsReviewedInASeatbeltNotedAndTold() throws {
    try withACommitThatWaits(
      for: """
        [ "$(pwd -P)" = "$review/tree" ] || no "it runs in $(pwd -P)"
        named plans/a.md
        [ -f plans/a.md ] || no "the plan is not there"
        for left in secrets .claude; do
          [ ! -e "$left" ] || no "$left is given"
        done
        ! touch plans/b.md 2>/dev/null || no "the tree is written"
        ! echo more 2>/dev/null >> plans/a.md || no "the plan is written"
        ! cat "$machine/secret" 2>/dev/null || no "a file of the home is read"
        printf '### 1. The kite has no string\\n\\nIt flies away.\\n\\n'
        """, raises: 1
    ) { waiting in
      _ = try waiting.pushed(
        ["secrets/key": "a secret\n", ".claude/settings.json": "{}\n"], "What no review is given")
      let plan = try waiting.pushed(["plans/a.md": "# A plan\n\nBuild the kite.\n"], "A plan")
      let (end, log) = try oneGate(
        "review", "plan", "HEAD", in: waiting.checkout, environment: waiting.environment)
      let answers = try waiting.answers()
      try #require(end == .exited(0), "\(log)\n\(answers)")
      #expect(try waiting.noted(on: plan) == "fake a-model plan \(plan)^..\(plan) 1", "\(log)")
      let told = try waiting.told()
      #expect(told.hasPrefix("kite\nA review of the plan plans/a.md of kite"), "\(told)")
      #expect(told.contains("### 1. The kite has no string"), "\(told)")
      let kept = try FileManager.default.subpathsOfDirectory(
        atPath: "\(waiting.home)/.cache/one-gate/reviews")
      #expect(kept.sorted() == [".running", "kite", "kite/\(plan)-plan-fake.txt"], "\(log)")
    }
  }

  /// The points of a range are findings that name the system they were made on, with their regular proofs and without a link, and
  /// the file that one names by its path in the review's copy is known for the repository's by the list of findings.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func aRangeIsReviewedInASeatbeltItsPointsWrittenAsFindings() throws {
    try withACommitThatWaits(
      for: """
        [ "$(pwd -P)" = "$review/repository/kite" ] || no "it runs in $(pwd -P)"
        named "$review/repository/kite"
        named "$review/found"
        mkdir "$review/found/1" || no "the folder of its points is not written"
        printf '# The kite has no string\\n\\nWhere: %s\\n' "$(pwd -P)/kite.txt" > "$review/found/1.md"
        echo 'grep -q string kite.txt' > "$review/found/1/proof.sh"
        ln -s /etc/passwd "$review/found/1/passwd"
        """, raises: 1
    ) { waiting in
      let start = try answer(["git", "-C", waiting.checkout, "rev-parse", "HEAD^"])
      let (end, log) = try waiting.reviewRange()
      let answers = try waiting.answers()
      try #require(end == .exited(0), "\(log)\n\(answers)")
      let tip = waiting.tip
      #expect(try waiting.noted(on: tip) == "fake a-model range-macos \(start)..\(tip) 1", "\(log)")
      let id = "kite/range-\(tip.prefix(12))-fake-1"
      let finding = try #require(try waiting.findingsFile("\(id).md"), "\(log)")
      #expect(finding.contains("\nsystem: macos\n"), "\(finding)")
      #expect(finding.contains("\n# The kite has no string\n"), "\(finding)")
      #expect(
        finding.contains("found/1/passwd, which is no regular file, or a repository of its own"),
        "\(finding)")
      #expect(try waiting.findingsFile("\(id)/proof.sh") == "grep -q string kite.txt")
      #expect(try waiting.findingsFile("\(id)/passwd") == nil)
      #expect(try waiting.foldersLeft() == [], "\(log)")

      _ = try waiting.pushed(
        [
          "one-gate.json": """
          {
            "systems": ["macOS"],
            "not-reviewed": [
              {
                "path": "kite.txt",
                "why": "the kite stands still"
              }
            ],
            "parts": [
              {
                "part": "app",
                "steps": [
                  {
                    "step": "unit",
                    "run": ["true"],
                    "always-runs": true,
                    "fix": "mend it"
                  }
                ]
              }
            ]
          }

          """
        ], "The kite is not reviewed")
      let list = try oneGate(
        "review", "findings", "--not-reviewed", in: waiting.checkout,
        environment: waiting.environment)
      #expect(list.end == .exited(0), "\(list.log)")
      #expect(list.log.contains("- \(id) ("), "\(list.log)")
    }
  }

  /// A range that is named is reviewed in the same folders as one that the command finds.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func aRangeThatIsNamedIsReviewedInASeatbelt() throws {
    try withACommitThatWaits(
      for: """
        [ "$(pwd -P)" = "$review/repository/kite" ] || no "it runs in $(pwd -P)"
        named "$review/repository/kite"
        named "$review/found"
        """
    ) { waiting in
      let start = try answer(["git", "-C", waiting.checkout, "rev-parse", "HEAD^"])
      let range = "\(start)..\(waiting.tip)"
      let (end, log) = try oneGate(
        "review", "one", "--reviewer", "fake", "range", range, in: waiting.checkout,
        environment: waiting.environment)
      let answers = try waiting.answers()
      #expect(end == .exited(0), "\(log)\n\(answers)")
      #expect(try waiting.noted(on: waiting.tip) == "fake a-model range-macos \(range) 0", "\(log)")
      #expect(try waiting.foldersLeft() == [], "\(log)")
    }
  }

  /// A part of the repository's files is listed beside the copy. A file that the reviewer says it did not read, by its path in the
  /// copy, is the repository's, so it is left to a later turn, and the point raised all the same is a finding of this system.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func aPartIsReadInASeatbeltAndAFileLeftUnreadIsKnownByItsPathThere() throws {
    try withACommitThatWaits(
      for: """
        [ "$(pwd -P)" = "$review/repository/kite" ] || no "it runs in $(pwd -P)"
        named "$review/repository/kite"
        named "$review/part/files.txt"
        [ "$(cat "$review/part/files.txt")" = "$(printf 'README.md\\nkite.txt')" ] || no "its part is $(ls "$review/part")"
        ! echo x 2>/dev/null >> "$review/part/files.txt" || no "the list of its part is written"
        printf '# The kite has no string\\n\\nWhere: kite.txt\\n' > "$review/found/1.md"
        echo "Not read: $review/repository/kite/kite.txt"
        """, raises: 1
    ) { waiting in
      try requirePassed(
        try oneGate(
          "review", "baseline", "--reviewer", "fake", in: waiting.checkout,
          environment: waiting.environment))
      let (end, log) = try oneGate(
        "review", "one", "--reviewer", "fake", "part", "./", waiting.tip, "1-of-1",
        in: waiting.checkout, environment: waiting.environment)
      let answers = try waiting.answers()
      #expect(end != .exited(0), "a file is left unread: \(log)")
      #expect(
        log.contains("it did not read 1 of the 2 files"), "\(log)\n\(answers)")
      let id = "kite/read-\(waiting.tip.prefix(12))-fake-1"
      let finding = try #require(try waiting.findingsFile("\(id).md"), "\(log)")
      #expect(finding.contains("\nkind: path\n"), "\(finding)")
      #expect(finding.contains("\nsystem: macos\n"), "\(finding)")
      #expect(try waiting.foldersLeft() == [], "\(log)")
    }
  }
#endif
