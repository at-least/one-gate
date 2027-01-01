import Foundation
import OneGate
import OneGateFixtures
import Testing

// What whoever starts one-gate has in its environment for git, as `git --literal-pathspecs push` gives its hook, changes
// nothing of what a look refuses or of what a reviewer is shown.

/// `one-gate private-names --commit --stdin` of the commit HEAD, as a hook runs it, with `environment` beside its own.
private func lookAtHEAD(in folder: String, given environment: [String: String]) throws -> (
  end: End, text: String
) {
  try git(["update-ref", "refs/of-the-test", "HEAD"], in: folder)
  let ran = try attemptInOneLog(
    [
      "sh", "-c", "echo refs/of-the-test | exec \"$@\"", "sh", try besideTheTests("one-gate"),
      "private-names", "--commit", "--stdin",
    ], in: folder, environment: .ofThisProcess(adding: environment))
  return (ran.end, ran.log)
}

@Test(arguments: [
  "GIT_LITERAL_PATHSPECS", "GIT_GLOB_PATHSPECS", "GIT_NOGLOB_PATHSPECS", "GIT_ICASE_PATHSPECS",
])
func aFileInPlaintextIsRefusedHoweverGitIsToldToReadPathspecs(variable: String) throws {
  try inRepository(["README.md": "a\n"]) { folder in
    try write(
      [".gitattributes": "s/** filter=git-crypt\n", "s/a": "PASSWORD=hunter2\n"], in: folder)
    try commit("Of a secret", in: folder)
    let (end, text) = try lookAtHEAD(in: folder, given: [variable: "1"])
    #expect(end == .exited(66), "\(text)")
    #expect(text.contains(" plaintext: s/a: in plaintext\n"), "\(text)")
  }
}

/// A variable that would have git leave the commit of a key out of those a push publishes, or take the file for binary.
@Test(arguments: ["GIT_ATTR_SOURCE", "GIT_GRAFT_FILE", "GIT_SHALLOW_FILE"])
func aKeyIsRefusedWhateverHistoryAndAttributesGitIsGiven(variable: String) throws {
  let gate = describedGate(describedStep("unit", "true"))
  // which nothing but the key has refused
  let trailers = "\n\nGate: none\nUntested: none\nCo-Authored-By: a <a@example.com>"
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["src/key.txt": "\(madeUpToken)\n"], in: folder)
    try commit("A key\(trailers)", in: folder)
    try write(["src/key.txt": "none\n"], in: folder)
    try commit("No key\(trailers)", in: folder)
    let head = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let value: String
    switch variable {
    case "GIT_ATTR_SOURCE":
      // a tree of attributes by which each file is binary, which no commit holds
      try write(["../attributes/.gitattributes": "* -diff\n"], in: folder)
      try git(["--work-tree=../attributes", "add", ".gitattributes"], in: folder)
      value = try gitAnswer(["write-tree"], in: folder)
      try git(["reset", "--quiet"], in: folder)
    case "GIT_GRAFT_FILE":
      // HEAD's parent is the commit that origin holds
      let origins = try gitAnswer(["rev-parse", "origin/main"], in: folder)
      try write(["../graft": "\(head) \(origins)\n"], in: folder)
      value = "\(folder)/../graft"
    default:
      // HEAD has no parent
      try write(["../shallow": "\(head)\n"], in: folder)
      value = "\(folder)/../shallow"
    }
    let (end, text) = try oneGate("test", in: folder, environment: [variable: value])
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains(", src/key.txt:1: a GitHub token\n"), "\(text)")
  }
}

/// `git --no-lazy-fetch push` gives its hook a variable by which a partial clone's git asks origin for nothing. The
/// .gitattributes that says that the file of the key is text stands in a folder that is not checked out.
@Test func aKeyIsRefusedInAPartialCloneWhoseGitIsToldToAskOriginForNothing() throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository([
    "src/a": "1", "one-gate.json": gate, "sub/.gitattributes": "*.dat diff\n",
  ]) { origin in
    try git(["config", "uploadpack.allowFilter", "true"], in: origin)
    try git(["config", "uploadpack.allowAnySHA1InWant", "true"], in: origin)
    let clone = "\(origin)/../clone"
    try git(
      ["clone", "--quiet", "--filter=blob:none", "--sparse", "file://\(origin)", clone], in: origin)
    try git(["sparse-checkout", "set", "src"], in: clone)
    try write(["sub/key.dat": "\u{0}\n\(madeUpToken)\n"], in: clone)
    let (end, text) = try oneGate(
      "test", in: clone, environment: ["GIT_NO_LAZY_FETCH": "1"])
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains("sub/key.dat:2, not committed: a GitHub token\n"),
      "\(text)")
  }
}

/// What stands in the clone, or in what git reads beside it, by which git would call a file of text binary or give a commit
/// other parents than its own, and which no reader of the repository sees. In a value, a file and a word `{given}` is the
/// folder that holds `files`, `{key}` the commit of the key and `{other}` one beside it that holds the same key.
private struct SaidBesideTheRepository: CustomTestStringConvertible {
  enum State { case committed, notCommitted }

  let testDescription: String
  var files: [String: String] = [:]
  /// Those written into the checkout, once the key is committed.
  var inTheCheckout: [String: String] = [:]
  /// Of the clone's config.
  var config: [String: String] = [:]
  /// The .gitattributes that the repository holds, in whose place no attribute of the user's stands.
  var attributes = ""
  var variables: [String: String] = [:]
  /// Those that the place reaches.
  var states: [State] = [.committed, .notCommitted]
}

private let noText = "* -diff\n"

private let saidBesideTheRepository: [SaidBesideTheRepository] = [
  .init(
    testDescription: "core.attributesFile of the user's config",
    files: ["attributes": noText, "config": "[core]\n\tattributesFile = {given}/attributes\n"],
    variables: ["GIT_CONFIG_GLOBAL": "{given}/config"]),
  .init(
    testDescription: "core.attributesFile of the clone's config", files: ["attributes": noText],
    config: ["core.attributesFile": "{given}/attributes"]),
  .init(
    testDescription: "core.attributesFile by a setting that is counted",
    files: ["attributes": noText],
    variables: [
      "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "core.attributesFile",
      "GIT_CONFIG_VALUE_0": "{given}/attributes",
    ]),
  .init(
    testDescription: "core.attributesFile by a setting of git -c", files: ["attributes": noText],
    variables: ["GIT_CONFIG_PARAMETERS": "'core.attributesfile'='{given}/attributes'"]),
  .init(
    testDescription: "the attributes file that git reads with no setting",
    files: ["git/attributes": noText], variables: ["XDG_CONFIG_HOME": "{given}"]),
  .init(
    testDescription: "core.bigFileThreshold of the user's config",
    files: ["config": "[core]\n\tbigFileThreshold = 1\n"],
    variables: ["GIT_CONFIG_GLOBAL": "{given}/config"]),
  .init(
    testDescription: "core.bigFileThreshold of the clone's config",
    config: ["core.bigFileThreshold": "1"]),
  .init(
    testDescription: "core.bigFileThreshold by a setting that is counted",
    variables: [
      "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "core.bigFileThreshold",
      "GIT_CONFIG_VALUE_0": "1",
    ]),
  .init(
    testDescription: "core.bigFileThreshold by a setting of git -c",
    variables: ["GIT_CONFIG_PARAMETERS": "'core.bigfilethreshold'='1'"]),
  .init(
    testDescription: "a setting of each file that no attribute names",
    config: ["diff.default.binary": "true"]),
  .init(
    testDescription: "a setting of the driver that the repository's own attributes name",
    config: ["diff.named.binary": "true"], attributes: "*.txt diff=named\n"),
  .init(
    testDescription: "the attributes of another tree",
    config: ["attr.tree": "attributes"]),
  .init(
    testDescription: "info/attributes of the clone",
    inTheCheckout: [".git/info/attributes": noText]),
  .init(
    testDescription: "a .gitattributes checked out that is not the commit's",
    inTheCheckout: [".gitattributes": noText], states: [.committed]),
  .init(
    testDescription: "a .gitattributes that git ignores",
    inTheCheckout: ["src/.gitattributes": noText, ".git/info/exclude": ".gitattributes\n"]),
  .init(
    testDescription: "info/grafts of the clone",
    inTheCheckout: [".git/info/grafts": "{key} {other}\n"], states: [.committed]),
]

/// What makes a file binary is the repository's own word alone, and what a commit adds is held against the parents that it
/// names: a key in a file of text is refused whatever is said beside them.
@Test(arguments: saidBesideTheRepository)
private func aKeyInATextIsRefusedWhateverIsSaidBesideTheRepository(
  given: SaidBesideTheRepository
) throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository([
    "src/a": "1", "src/tracked.txt": "none\n", "one-gate.json": gate,
    ".gitattributes": given.attributes,
  ]) { folder in
    let beside = "\(folder)/../given"
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "attributes"], in: folder)
    try write([".gitattributes": noText], in: folder)
    try commit("Attributes", in: folder)
    let key = ["src/key.txt": "\(madeUpToken)\n"]
    try git(["checkout", "--quiet", "-b", "other", "main"], in: folder)
    try write(key, in: folder)
    try commit("The same key", in: folder)
    let other = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(key.merging(["src/b": "1"]) { $1 }, in: folder)
    try commit("A key", in: folder)
    let ids = [
      "{given}": beside, "{other}": other,
      "{key}": try gitAnswer(["rev-parse", "HEAD"], in: folder),
    ]
    func filled(_ texts: [String: String]) -> [String: String] {
      texts.mapValues { text in ids.reduce(text) { $0.replacing($1.key, with: $1.value) } }
    }
    func say() throws {
      try write(filled(given.files).merging(["its": "folder\n"]) { $1 }, in: beside)
      try write(filled(given.inTheCheckout), in: folder)
      for (name, value) in filled(given.config) { try git(["config", name, value], in: folder) }
    }
    if given.states.contains(.committed) {
      try say()
      let (end, text) = try lookAtHEAD(in: folder, given: filled(given.variables))
      #expect(end == .exited(66), "\(text)")
      #expect(text.contains(" key: src/key.txt:1: a GitHub token\n"), "\(text)")
    }
    if given.states.contains(.notCommitted) {
      try git(["reset", "--quiet", "--hard", "origin/main"], in: folder)
      try say()
      try write(
        key.merging(["src/tracked.txt": "none\n\(madeUpToken)\n"]) { $1 }, in: folder)
      let (_, text) = try oneGate("test", in: folder, environment: filled(given.variables))
      #expect(
        text.contains("src/key.txt:1, not committed: a GitHub token\n"),
        "\(text)")
      #expect(
        text.contains("src/tracked.txt:2, not committed: a GitHub token\n"),
        "\(text)")
    }
  }
}

/// The parents a clone's info/grafts gives a commit leave neither the commit of a key out of those a push publishes nor a
/// secret in plaintext out of what its commit changes.
@Test func noGraftOfTheCloneTakesACommitOutOfAPush() throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository([
    "src/a": "1", "one-gate.json": gate, ".gitattributes": "s/** filter=git-crypt\n",
  ]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let origins = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let secret = ["s/a": "PASSWORD=hunter2\n"]
    try write(secret.merging(["src/key.txt": "\(madeUpToken)\n"]) { $1 }, in: folder)
    try commit("A key and a secret", in: folder)
    let held = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try write(["src/key.txt": "none\n", "s/a": ""], in: folder)
    try commit("None", in: folder)
    let none = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try write([".git/info/grafts": "\(none) \(origins)\n"], in: folder)
    let pushed = try oneGate("test", in: folder).log
    #expect(pushed.contains(", src/key.txt:1: a GitHub token\n"), "\(pushed)")
    #expect(pushed.contains(", s/a: in plaintext\n"), "\(pushed)")
    // the commit of the secret is given a parent that holds it too
    try git(["checkout", "--quiet", "-b", "other", origins], in: folder)
    try write(secret, in: folder)
    try commit("The same secret", in: folder)
    let other = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "--detach", held], in: folder)
    try write([".git/info/grafts": "\(held) \(other)\n"], in: folder)
    let (_, text) = try lookAtHEAD(in: folder, given: [:])
    #expect(text.contains("s/a: in plaintext"), "\(text)")
  }
}

/// What `one-gate test` says of a repository whose origin is `origin` and which holds GitHub's workflow, where GitHub
/// gives owner/tool as private: the look that reads origin's address.
private func lookAtTheWorkflow(
  origin: String, given environment: [String: String]
) throws -> (end: End, log: String) {
  let gate = describedGate(describedStep("unit", "true"))
  return try inRepository([
    "src/a": "1", "one-gate.json": gate, ".github/workflows/gate.yml": "name: gate\n",
  ]) { folder in
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["../bin/gh": "#!/bin/sh\nprintf 'owner/tool\\t\\n'\n"], in: folder)
    try makeExecutable("\(folder)/../bin/gh")
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    return try oneGate(
      "test", in: folder,
      environment: environment.merging(["PATH": "\(folder)/../bin:\(path)"]) { $1 })
  }
}

private let refusedAsPrivate = ".github/workflows/gate.yml is of owner/tool, a private repository"

/// `git config` alone reads GIT_CONFIG, in place of the repository's own file, which says where origin is.
@Test func originIsReadWhateverFileGitConfigIsToldToRead() throws {
  let (end, text) = try lookAtTheWorkflow(
    origin: "git@github.com:owner/tool.git", given: ["GIT_CONFIG": "/dev/null"])
  #expect(end == .exited(1), "\(text)")
  #expect(text.contains(refusedAsPrivate), "\(text)")
}

/// A setting that the user gives git by the environment reaches the git of a look, as a proxy or a credential has to: here
/// the address that origin's stands for.
@Test(arguments: [
  [
    "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "url.git@github.com:.insteadOf",
    "GIT_CONFIG_VALUE_0": "hub:",
  ],
  ["GIT_CONFIG_PARAMETERS": "'url.git@github.com:.insteadOf'='hub:'"],
])
func aSettingThatTheEnvironmentGivesGitIsTaken(environment: [String: String]) throws {
  let (end, text) = try lookAtTheWorkflow(origin: "hub:owner/tool.git", given: environment)
  #expect(end == .exited(1), "\(text)")
  #expect(text.contains(refusedAsPrivate), "\(text)")
}

/// A namespace of origin's holds the note of a review that origin itself has not.
@Test func aPlanWaitsForItsReviewWhateverNamespaceOfOriginsGitIsGiven() throws {
  let gate = describedGate(describedStep("unit", "true"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["init", "--quiet", "--bare", "--initial-branch=main", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try write(["plans/a.md": "# A plan\n"], in: folder)
    try commit("A plan", in: folder)
    try git(["push", "--quiet", "origin", "main"], in: folder)
    let plan = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(
      [
        "notes", "--ref", "refs/notes/made", "add", "--message",
        "fake a-model plan \(plan)^..\(plan) 0", plan,
      ], in: folder)
    try git(
      [
        "push", "--quiet", "origin",
        "refs/notes/made:refs/namespaces/other/refs/notes/commit-review/fake",
      ], in: folder)
    try write(["src/a": "2"], in: folder)
    let (end, text) = try oneGate("test", in: folder, environment: ["GIT_NAMESPACE": "other"])
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains(" has no finished plan review noted on it "), "\(text)")
  }
}

/// A test's own process keeps its environment as it is, and so does this program, which has not cleared it as one-gate does:
/// the git that it starts is given none of the variables all the same.
@Test func eachGitIsStartedWithoutThem() throws {
  try inRepository([".gitattributes": "s/** filter=git-crypt\n", "s/a": "PASSWORD=hunter2\n"]) {
    folder in
    let commit = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "git-crypt", commit], in: folder,
      environment: .ofThisProcess(adding: ["GIT_LITERAL_PATHSPECS": "1", "GIT_DIR": "/nowhere"]))
    #expect(end == .exited(0), "\(text)")
    #expect(text.contains(", s/a: in plaintext\n"), "\(text)")
  }
}

/// What a signal ended is told by the library that starts it, which shows a program's first twelve words: nothing stands
/// before git's own.
@Test func aGitThatASignalEndsIsNamedByItsOwnWords() throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let bin = "\(folder)/../bin"
    try write(
      [
        "git": """
        #!/bin/sh
        case "$*" in *"cat-file --batch-check"*) kill -TERM $PPID; exec sleep 900 ;; esac
        exec \(try programOnPath("git")) "$@"

        """
      ], in: bin)
    try makeExecutable("\(bin)/git")
    let path = "\(bin):\(ProcessInfo.processInfo.environment["PATH"] ?? "")"
    let (end, text) = try oneGate(
      "private-names", "--commit", "HEAD", "HEAD", in: folder, environment: ["PATH": path],
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(128 + SIGTERM), "\(text)")
    #expect(
      text.contains(" Ended: git --no-replace-objects cat-file --batch-check="),
      "\(text)")
  }
}

#if os(Linux)
  /// What a review is given, of which each form is made otherwise: a range with its history, one as its last tree, and a plan.
  enum FormOfAReview: String, CaseIterable {
    case history, lastTree, plan
  }

  /// What stands in the environment of a review for git: `variables`, in whose values `{given}` is the folder that holds `files`.
  struct GivenToAReview: CustomTestStringConvertible {
    let testDescription: String
    var files: [String: String] = [:]
    let variables: [String: String]
    /// Those that show something else where it is taken.
    var forms = FormOfAReview.allCases
  }

  private let decrypts = "sed s/CIPHER/PLAIN/"
  private let namesTheDriver = "*.enc filter=fake diff=fake\n"

  private let givenToReviews = [
    GivenToAReview(
      testDescription: "pathspecs read as files' names",
      variables: ["GIT_LITERAL_PATHSPECS": "1"], forms: [.lastTree, .plan]),
    GivenToAReview(
      testDescription: "a program that prints no difference",
      variables: ["GIT_EXTERNAL_DIFF": "true"], forms: [.lastTree]),
    GivenToAReview(
      testDescription: "a difference with no line around it",
      variables: ["GIT_DIFF_OPTS": "-u0"], forms: [.lastTree]),
    GivenToAReview(
      testDescription: "a filter by settings that are counted",
      variables: [
        "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "filter.fake.smudge",
        "GIT_CONFIG_VALUE_0": decrypts,
      ]),
    GivenToAReview(
      testDescription: "a filter by the settings of git -c",
      variables: ["GIT_CONFIG_PARAMETERS": "'filter.fake.smudge'='\(decrypts)'"]),
    GivenToAReview(
      testDescription: "a textconv by settings that are counted",
      files: ["attributes": namesTheDriver],
      variables: [
        "GIT_CONFIG_COUNT": "2", "GIT_CONFIG_KEY_0": "diff.fake.textconv",
        "GIT_CONFIG_VALUE_0": decrypts, "GIT_CONFIG_KEY_1": "core.attributesFile",
        "GIT_CONFIG_VALUE_1": "{given}/attributes",
      ], forms: [.lastTree]),
    GivenToAReview(
      testDescription: "a textconv by the settings of git -c",
      files: ["attributes": namesTheDriver],
      variables: [
        "GIT_CONFIG_PARAMETERS":
          "'diff.fake.textconv'='\(decrypts)' 'core.attributesfile'='{given}/attributes'"
      ], forms: [.lastTree]),
    GivenToAReview(
      testDescription: "a template with a filter",
      files: ["config": "[filter \"fake\"]\n\tsmudge = \(decrypts)\n"],
      variables: ["GIT_TEMPLATE_DIR": "{given}"]),
    GivenToAReview(
      testDescription: "a template with a textconv",
      files: [
        "config": "[diff \"fake\"]\n\ttextconv = \(decrypts)\n", "info/attributes": namesTheDriver,
      ], variables: ["GIT_TEMPLATE_DIR": "{given}"], forms: [.lastTree]),
    GivenToAReview(
      testDescription: "a template with a hook of a commit",
      files: ["hooks/pre-commit": "#!/bin/sh\necho HOOKED >hooked.txt\n"],
      variables: ["GIT_TEMPLATE_DIR": "{given}"], forms: [.lastTree]),
    GivenToAReview(
      testDescription: "attributes of the user's by which each file is binary",
      files: ["git/attributes": "* -diff\n"], variables: ["XDG_CONFIG_HOME": "{given}"],
      forms: [.lastTree]),
    GivenToAReview(
      testDescription: "attributes of the user's by which a line ends otherwise",
      files: ["git/attributes": "* text eol=crlf\n"], variables: ["XDG_CONFIG_HOME": "{given}"]),
    GivenToAReview(
      testDescription: "another folder that holds the clone's objects",
      variables: ["GIT_ALTERNATE_OBJECT_DIRECTORIES": "{given}/../kite.git/objects"],
      forms: [.history]),
    GivenToAReview(
      testDescription: "ids of another kind for a new repository",
      variables: ["GIT_DEFAULT_HASH": "sha256"]),
  ]

  /// Whatever the environment has for git, a reviewer is shown no file that may hold a secret, each other as committed, the
  /// difference as git prints it and the history where it is given one.
  @Test(arguments: givenToReviews.flatMap { given in given.forms.map { (given, $0) } })
  func aReviewerIsShownTheSameWhateverGitIsGiven(
    given: GivenToAReview, form: FormOfAReview
  ) throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let folder = "\(reviewed.folder)/given"
      try write(given.files.merging(["its": "folder\n"]) { $1 }, in: folder)
      for hook in given.files.keys where hook.hasPrefix("hooks/") {
        try makeExecutable("\(folder)/\(hook)")
      }
      var files = [
        ".gitattributes": namesTheDriver, "a.enc": "CIPHER\n", "README.md": "kite\nKITE\n",
      ]
      if form != .history { files["secrets/key"] = "SECRET\n" }
      var tip = try reviewed.pushed(files, "Add a kite")
      if form == .plan { tip = try reviewed.pushed(["plans/a.md": "# A plan\n"], "A plan") }
      let inIt = ReviewedRepository(
        checkout: reviewed.checkout, home: reviewed.home,
        environment: reviewed.environment.merging(
          given.variables.mapValues { $0.replacing("{given}", with: folder) }
        ) { $1 })
      let (end, text) = try inIt.review(
        "one", "--reviewer", "fake", form == .plan ? "plan" : "range",
        form == .plan ? tip : "\(start)..\(tip)",
        by: """
          # as inside the sandbox, which has nothing of this environment
          inTheCopy() { env -i PATH="$PATH" git -C "$copy" "$@"; }
          {
            find ${copy:+"$copy"} ${tree:+"$tree"} ${range:+"$range"} -name .git -prune -o -type f -exec cat {} + \
              | sed 's/\\r/RETURN/g'
            [ -z "$copy" ] || inTheCopy cat-file --batch --batch-all-objects
          } | grep -aoE 'KITE|SECRET|CIPHER|PLAIN|HOOKED|RETURN' | sort -u >"$home/shown"
          [ -z "$range" ] || cat "$range"/whole-from-* | grep -E '^[ +](kite|KITE)$' >"$home/difference"
          [ -z "$copy" ] || inTheCopy log --format=%s 2>&1 | head -1 >"$home/history"
          echo 'Not read: none'; \(findsNothing)
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.lines(of: "shown") == ["CIPHER", "KITE"], "\(text)")
      #expect(
        try reviewed.lines(of: "difference") == (form == .lastTree ? [" kite", "+KITE"] : []),
        "\(text)")
      #expect(
        try reviewed.lines(of: "history")
          == (form == .plan ? [] : [form == .history ? "Add a kite" : "The tree of \(tip)"]),
        "\(text)")
    }
  }
#endif
