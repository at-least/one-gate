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

  /// What a reviewer's script says and fails by, and the folders of the machine it is held from.
  private func script(_ home: String, _ body: String) -> String {
    """
    #!/bin/sh
    no() { echo "$1"; exit 1; }
    machine='\(home)'
    review=$(cd "$HOME/.." && pwd -P)
    \(body)
    echo 'Points raised: 0'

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
  }

  /// `work` with a commit that waits for a review by `script`, in a home whose machine's file gives the reviewer `fake` the
  /// variable A_KEY from the command's KEY_OF_KITE and shows its folder `tools`, once `prepare` is done there.
  private func withACommitThatWaits<Given>(
    for body: String, beside prepare: (_ home: String) throws -> Void = { _ in },
    _ work: (Waiting) throws -> Given
  ) throws -> Given {
    try inRepository(["README.md": "kite\n"]) { checkout in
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
          "reviewer.sh": script(home, body), "prompt.md": "Review it.\n", "tools/kite": "a tool\n",
          "secret": "a secret of the home\n",
          ".config/one-gate/review.json": """
          {"findings": "\(findings)",
           "reviewers": [{"name": "fake", "model": "a-model", "program": "\(home)/reviewer.sh",
            "words": ["{prompt}"], "copied": [], "marks": [], "environment": {"A_KEY": "KEY_OF_KITE"},
            "plan-prompt": "\(home)/prompt.md", "range-prompt": "\(home)/prompt.md",
            "quota-spent": "QUOTA SPENT", "tell": ["true", "{repository}", "{message}"], "at-once": 1}],
           "shown": ["\(home)/tools"], "memory": "24G"}
          """,
        ], in: home)
      try makeExecutable("\(home)/reviewer.sh")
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
      let answers = try attemptInOneLog([
        "sh", "-c", #"cat "$1"/.cache/one-gate/reviews/kite/*.txt"#, "sh", waiting.home,
      ])
      let note = try attemptInOneLog([
        "git", "--git-dir", waiting.origin, "notes", "--ref", "refs/notes/commit-review/fake",
        "show", waiting.tip,
      ])
      let passed = end == .exited(0) && note.log.hasSuffix("\(waiting.tip) 0")
      return passed ? nil : "\(log)\n\(note.log)\n\(answers.log)"
    }
  }

  /// The reviewer reads its copy and what is shown, writes where its review is to, and is given its own variable alone, which
  /// stands in the words of no program.
  @Test(.enabled(whereItRuns) { try startsASeatbelt() })
  func aReviewInASeatbeltReadsItsCopyAndWritesItsFolders() throws {
    let wrong = try review(
      by: """
        case $(pwd -P) in "$review"/*) ;; *) no "it runs in $(pwd -P)" ;; esac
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
#endif
