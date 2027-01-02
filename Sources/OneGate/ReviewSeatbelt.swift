import Foundation

/// The walls of a review on macOS: a profile of Seatbelt, the system's own sandbox, by which `sandbox-exec` starts the
/// reviewer. It hides and holds by path and mounts nothing, so a review works at the machine's own paths
/// (`ReviewSandboxLayout`). Every path of it is the one the kernel goes by, with no link in it (`pathWithNoLink`), as a rule of
/// another is held against nothing.
///
/// It is weaker than Linux's: the three folders of temporary files that macOS's programs cannot do without are shared with the
/// user's other programs, as are the network and the list of processes, and nothing bounds the memory.
struct ReviewSeatbelt {
  /// The user's home folder, of which the reviewer reads what is opened below alone.
  let home: String
  /// The folder that holds the folder of each review that runs.
  let running: String
  /// This review's own folder in it.
  let folder: String
  /// The machine's tools, by its file's `shown`.
  let shown: [String]
  /// The reviewer's program, which may stand outside `shown`; nil where none is to be reviewed by.
  let program: String?
  /// What of `folder` it may read alone.
  let readable: [String]
  /// What of `folder` it may write too.
  let writable: [String]
  /// The folders by which the gates of the machine wait for each other (`foldersGatesShare`).
  let shared: [String]

  /// The profile's text, in which the last rule that fits holds.
  func profileText() throws -> String {
    for path in [home, running, folder] + shown + [program].compactMap(\.self) + readable + writable
      + shared
    where !isAPathOfASandbox(path) {
      throw Refused(
        "\(path) cannot be given to a review's sandbox, whose rules hold it in quotes: it is a whole path of letters, digits "
          + "and / . _ @ + , = ~ -, with no .. in it")
    }
    let itsHome = ReviewSandbox.place(of: home)
    for path in shown {
      let place = ReviewSandbox.place(of: path)
      guard place == "/" || "\(itsHome)/".hasPrefix("\(place)/") else { continue }
      throw Refused(
        "\"shown\" of the machine's file \(reviewFileInHome) names \(path), which holds the home folder \(home), so each "
          + "reviewer would read all of that: take the path out of \"shown\", and name each folder of the machine's tools in it"
      )
    }
    func all(_ filter: String, _ paths: [String]) -> String {
      paths.map { "(\(filter) \"\($0)\")" }.joined(separator: " ")
    }
    let tools =
      ([all("subpath", shown)] + [program].compactMap(\.self).map { all("literal", [$0]) })
      .filter { !$0.isEmpty }.joined(separator: " ")
    // the folders between the review's own and what it is given in it, of which no other rule speaks
    let between = Set(
      (readable + writable).filter { $0.hasPrefix("\(folder)/") }.flatMap { path in
        let inside = path.dropFirst(folder.count + 1)
        return inside.indices.filter { inside[$0] == "/" }.map { "\(folder)/\(inside[..<$0])" }
      }
    ).sorted()
    var rules = [
      "(version 1)", "(allow default)", "(deny file-write*)",
      "(allow file-write* \(all("subpath", ["/private/tmp", "/private/var/tmp", "/private/var/folders", "/dev"])))",
      // after the folders of temporary files, as a home may stand in one; a path whose names are known can be followed there, but no
      // folder listed
      "(deny file-read* file-write* \(all("subpath", [home, "/Volumes"])))",
      "(allow file-read-metadata \(all("subpath", [home, "/Volumes"])))",
      // a daemon that listens at a socket there, docker's among them, would read for the reviewer what it may not, and the
      // user's ssh-agent, of which launchd keeps the socket, would sign for it
      "(deny network-outbound \(all("subpath", [home, "/Volumes"])) (literal \"/private/var/run/docker.sock\") "
        + #"(regex #"^/private/(tmp|var/run)/com\.apple\.launchd\.[^/]+/"))"#,
    ]
    if !tools.isEmpty { rules += ["(allow file-read* \(tools))", "(deny file-write* \(tools))"] }
    rules += [
      // the other reviews, after the tools, as a folder of those may hold them
      "(deny file-read* file-write* network-outbound \(all("subpath", [running])))",
      // what asks for its own path (getcwd, realpath) looks at each folder above it, and clang lists the nearest
      "(allow file-read-metadata \(all("literal", [running])))",
      "(allow file-read-metadata file-read-data \(all("literal", [folder] + between)))",
    ]
    if !readable.isEmpty {
      // one that stands in a folder of temporary files is written no more for that
      rules += [
        "(allow file-read* \(all("subpath", readable)))",
        "(deny file-write* \(all("subpath", readable)))",
      ]
    }
    // a socket of its own programs
    if !writable.isEmpty { rules.append("(allow network-outbound \(all("subpath", writable)))") }
    let written = writable + shared
    if !written.isEmpty {
      rules += [
        "(allow file-read* file-write* \(all("subpath", written)))",
        // what OneGate reads or the next gate uses stands in its place: none is deleted, renamed or made a link
        "(deny file-write-unlink \(all("literal", written)))",
      ]
    }
    rules += [
      "(deny signal)", "(allow signal (target same-sandbox))",
      // by which xcodebuild ends and resumes a test that runs outside; no rule can name whose process a signal goes to
      "(allow signal (signal-number SIGKILL) (signal-number SIGCONT))",
      // it would have launchd start a job outside these walls
      "(deny process-exec* (literal \"/bin/launchctl\"))",
      // it runs as root, which no program in a sandbox may start
      "(allow process-exec (literal \"/bin/ps\") (with no-sandbox))",
    ]
    return rules.joined(separator: "\n") + "\n"
  }

  /// What starts `program` in the walls of the file `profile`. Each user of the machine can read these words, so the values of
  /// a reviewer's variables are in `environment` alone. `sandboxExec` is the path found for it on the gate's own PATH
  /// (`sandboxExecOnPath`).
  static func words(_ sandboxExec: String, profile: String, _ program: [String]) -> [String] {
    [sandboxExec, "-f", profile, "--"] + program
  }

  /// The variables of the user's own that a reviewer is given, as a unit of systemd has them too.
  private static let ofTheUser = ["USER", "LOGNAME", "SHELL"]

  /// All the variables that a program in the walls has: nothing else of `ofTheGate` reaches it, a key or the socket of the
  /// user's ssh-agent among them. A name of `values`, the reviewer's own, that the walls set themselves is refused, as one
  /// of the two would be lost with no word of it.
  static func environment(
    home: String, temporary: String, tools: String? = nil, values: [String: String] = [:],
    ofTheGate: [String: String]
  ) throws -> [String: String] {
    let path = ofTheGate["PATH"] ?? pathWhereNoneIsSet
    let its = [
      // by the second Foundation finds the home, and by no HOME
      "HOME": home, "CFFIXED_USER_HOME": home, "TMPDIR": temporary, "LANG": "C.UTF-8",
      "PATH": tools.map { "\($0):\(path)" } ?? path,
    ]
    if let name = ReviewSandbox.itsOwnVariables.first(where: { values[$0] != nil }) {
      throw Refused(
        "\"environment\" of the machine's file \(reviewFileInHome) names \(name), which each review's sandbox sets by itself: "
          + "take it out there")
    }
    return ofTheGate.filter { ofTheUser.contains($0.key) }
      .merging(values) { _, given in given }.merging(its) { _, own in own }
  }

  /// The program that starts `program`, the swift of the machine, in place of it: SwiftPM puts the manifest and the plugins
  /// of a package in a sandbox of their own, and macOS starts none inside another.
  static func swiftTool(_ program: String) -> String {
    """
    #!/bin/sh
    # one-gate's, in a review's sandbox, inside which SwiftPM cannot make its own
    case "${1:-}" in
      build | test | run | package)
        command=$1
        shift
        exec \(quotedForTheShell(program)) "$command" --disable-sandbox "$@"
        ;;
    esac
    exec \(quotedForTheShell(program)) "$@"

    """
  }

  /// The same of xcodebuild, whose DerivedData stands in the reviewer's home too. Settings of a build are given to a build
  /// alone: they would change what -showBuildSettings answers, and test-without-building builds nothing.
  static func xcodebuildTool(_ program: String) -> String {
    let real = quotedForTheShell(program)
    return """
      #!/bin/sh
      # one-gate's, in a review's sandbox, inside which Xcode cannot make its own
      derived="-IDECustomDerivedDataLocation=$HOME/Library/Developer/Xcode/DerivedData"
      manifest=-IDEPackageSupportDisableManifestSandbox=1
      plugins=-IDEPackageSupportDisablePluginExecutionSandbox=1
      for word in "$@"; do
        case "$word" in
          -version | -showsdks)
            exec \(real) "$@" "$manifest" "$derived"
            ;;
          -showBuildSettings | -list | -showdestinations)
            exec \(real) "$@" -scmProvider system "$manifest" "$derived"
            ;;
          test-without-building)
            exec \(real) "$@" -scmProvider system "$manifest" "$plugins" "$derived"
            ;;
        esac
      done
      exec \(real) "$@" -scmProvider system "$manifest" "$plugins" "$derived" \\
        'OTHER_SWIFT_FLAGS=$(inherited) -disable-sandbox' ENABLE_USER_SCRIPT_SANDBOXING=NO

      """
  }

  /// The programs of the machine that a review has a wrapper of by the same name, before the machine's own on its PATH.
  private static let wrappers: [(name: String, text: @Sendable (_ program: String) -> String)] = [
    ("swift", swiftTool), ("xcodebuild", xcodebuildTool),
  ]

  /// Their names, which no reviewer may have, as its own program stands beside them.
  static let reservedToolNames = wrappers.map(\.name)

  /// The wrapper of each that `find` gives a path of, by its name.
  static func wrapperTexts(of find: (_ name: String) -> String?) -> [String: String] {
    var texts: [String: String] = [:]
    for (name, text) in wrappers { texts[name] = find(name).map(text) }
    return texts
  }

  /// The reviewer by its name, which the PATH in the walls finds.
  static func reviewersTool(_ program: String) -> String {
    "#!/bin/sh\nexec \(quotedForTheShell(program)) \"$@\"\n"
  }
}

/// Whether a review's sandbox takes the path: a whole one, with nothing in it that systemd's words or a profile's text would
/// read as more than a part of its name, and no `..`.
func isAPathOfASandbox(_ path: String) -> Bool {
  path.hasPrefix("/") && path.wholeMatch(of: /[A-Za-z0-9\/._@+,=~-]+/) != nil
    && !path.split(separator: "/").contains("..")
}

/// The path of what stands at `path` as the kernel has it: /private/tmp for /tmp. Of one that is not there, that of the
/// nearest folder above it that is, with the rest behind it. Not by Foundation's `resolvingSymlinksInPath`, which takes the
/// /private away.
func pathWithNoLink(_ path: String) throws -> String {
  if let real = unsafe realpath(path, nil) {
    defer { unsafe free(real) }
    return unsafe String(cString: real)
  }
  let holding = folderHolding(path)
  guard errno == ENOENT, !holding.isEmpty, holding != path else {
    throw Refused("\(path) cannot be given to a review's sandbox: \(systemsWords())")
  }
  let name = (path as NSString).lastPathComponent
  let above = try pathWithNoLink(holding)
  return above == "/" ? "/\(name)" : "\(above)/\(name)"
}

/// The folders under a user's home by which the gates of a machine wait for each other and have one simulator at work at a
/// time, one that a reviewer runs among them. OneGateSteps gives their paths to other targets by `wordsOfWhatIsShared` alone,
/// with no .cache before them, and beside them what a simulator's name begins with, which is no path.
let foldersGatesShare = wordsOfWhatIsShared.filter { $0.contains("/") }.map { ".cache/\($0)" }

/// What a Mac needs for a review's sandbox, a sentence of its own.
private let whatASeatbeltNeeds =
  "a review runs on macOS in the system's own sandbox, by sandbox-exec, which starts inside no other sandbox: run the command "
  + "outside of one, with the folder of sandbox-exec, /usr/bin, on the PATH"

/// The sandbox-exec of the gate's own PATH, as each program that OneGate starts is found, so that a test can stand in for it.
/// By its whole path from there on, as the PATH in the walls begins with programs of the review's.
private func sandboxExecOnPath(
  environment: [String: String] = environmentOfTheGate
) throws -> String {
  do { return try programOnPath("sandbox-exec", environment: .only(environment)) } catch {
    throw Refused("no sandbox starts on this machine: \(error): \(whatASeatbeltNeeds)")
  }
}

/// `programsNotInASandbox` on macOS, once each of `shown` is known to stand. `environment` is the gate's own.
func programsNotInASeatbelt(
  _ programs: [String], shown: [String], home: String,
  environment: [String: String] = environmentOfTheGate
) throws -> [String] {
  // the system tells of a program whose file it does not let be read that it stands there
  let look = #"""
    for program; do
      found=$(command -v "$program") || found=
      case $found in
        "") printf '%s\n' "$program" ;;
        /*) [ -r "$found" ] || printf '%s\n' "$program" ;;
      esac
    done
    """#
  let (end, missing, errors) = try inFolder { made in
    let temporary = try pathWithNoLink(made)
    let walls = ReviewSeatbelt(
      home: try pathWithNoLink(home),
      running: try pathWithNoLink("\(home)/\(reviewsFolderInHome)/\(runningReviews)"),
      folder: temporary, shown: try shown.map(pathWithNoLink), program: nil, readable: [],
      writable: [temporary], shared: [])
    let profile = "\(temporary)/profile.sb"
    try Data(try walls.profileText().utf8).write(to: URL(fileURLWithPath: profile))
    let words = ReviewSeatbelt.words(
      try sandboxExecOnPath(environment: environment), profile: profile,
      programs.isEmpty ? ["true"] : ["sh", "-c", look, "sh"] + programs)
    let itsOwn = try ReviewSeatbelt.environment(
      home: temporary, temporary: temporary, ofTheGate: environment)
    do {
      return try attempt(words, environment: .only(itsOwn), stoppingAfter: .seconds(60))
    } catch {
      try refuseIfInterrupted()
      throw Refused("\(error): \(whatASeatbeltNeeds)")
    }
  }
  guard end == .exited(0) else {
    throw Refused(
      "no sandbox starts on this machine, as macOS's sandbox-exec ended with \(end.whatHappened): \(missing)\(errors)\n"
        + whatASeatbeltNeeds)
  }
  return missing.split(separator: "\n").map(String.init)
}

/// A keychain of the review's own, empty and open, as the one of `home` that programs look in and write to: where a home has
/// none macOS asks for one in a window, and the user's own is not to be touched. Its password is none, as it holds what the
/// reviewer's own programs put there alone.
private func makeTheKeychain(ofHome home: String, temporary: String) throws {
  for folder in ["Keychains", "Preferences"] {
    try FileManager.default.createDirectory(
      atPath: "\(home)/Library/\(folder)", withIntermediateDirectories: true)
  }
  let keychain = "\(home)/Library/Keychains/review.keychain-db"
  let environment = ProgramEnvironment.only(
    try ReviewSeatbelt.environment(
      home: home, temporary: temporary, ofTheGate: environmentOfTheGate))
  for words in [
    ["create-keychain", "-p", "", keychain],
    // with no time after which it locks itself
    ["set-keychain-settings", keychain],
    ["list-keychains", "-d", "user", "-s", keychain],
    ["default-keychain", "-d", "user", "-s", keychain],
    ["unlock-keychain", "-p", "", keychain],
  ] {
    _ = try answer(["/usr/bin/security"] + words, environment: environment)
  }
}

/// `run`, which gives `ended` the end of a reviewer's program before it reads what that wrote, as `attemptTellingItsEnd` does.
/// `endOfItsProgram` is that end, also where `run` throws it as of a program that left what may still run: nothing is read then
/// (`EndedUnread`).
func leavingUnreadWhatMayStillBeWritten<Read>(
  telling endOfItsProgram: inout End?, _ run: (_ ended: (End) throws -> Void) throws -> Read
) throws -> Read {
  var unread: EndedUnread?
  func refuse(_ end: End, _ left: MayStillRun?) throws {
    endOfItsProgram = end
    guard let left else { return }
    let refusal = EndedUnread(
      isAtTheBound: end.isAtABound,
      description:
        "the reviewer's program ended with \(end.whatHappened), and what it had started may still write, so nothing it wrote is "
        + "read: \(left)")
    unread = refusal
    throw refusal
  }
  do {
    return try run { end in
      let left =
        if case .stoppedByThisProcess(let stop) = end { stop.mayStillRun } else {
          nil as MayStillRun?
        }
      try refuse(end, left)
    }
  } catch {
    // the folder of the two streams that cannot be removed is thrown in its place, as words with no end
    if let unread { throw EndedUnread(isAtTheBound: unread.isAtTheBound, description: "\(error)") }
    if let refused = error as? Refused, let end = refused.end, let left = refused.mayStillRun {
      try refuse(end, left)
    }
    throw error
  }
}

/// The reviewer run in the walls of `ReviewSeatbelt`, as `runReviewer` runs it on macOS, in the review's `folder`, whose
/// `home` and `tmp` are made. Answers what the wait for it gave, and its end where there was one. What is left of its group is
/// ended before either of its streams or its points are read, and where that may still run the wait's failure is an `EndedUnread`.
/// A process that went out of its group before the reviewer exited runs on, as macOS has no unit to stop; of a reviewer that
/// is ended at its bound or by a signal those are ended that it is still linked to.
func runInSeatbelt(
  _ reviewer: String, as agent: Agent, saying words: [String], values: [String: String],
  shown: [String], mounts: [Mount], workdir: String, bound: Int, home: String,
  reviewersHome: String, temporary: String, folder: String, say: (Line) -> Void
) throws -> (ran: Result<(end: End, output: String, errors: String), any Error>, end: End?) {
  try refuseShownThatAreMissing(shown)
  guard !ReviewSeatbelt.reservedToolNames.contains(reviewer) else {
    throw Refused(
      "the reviewer \(reviewer) has the name of a program that each review's sandbox has by itself: give it another in the "
        + "machine's file \(reviewFileInHome)")
  }
  let sandboxExec = try sandboxExecOnPath()
  for shared in foldersGatesShare {
    try FileManager.default.createDirectory(
      atPath: "\(home)/\(shared)", withIntermediateDirectories: true)
    // where a gate that the reviewer runs looks for it
    let link = "\(reviewersHome)/\(shared)"
    try FileManager.default.createDirectory(
      atPath: folderHolding(link), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: link, withDestinationPath: try pathWithNoLink("\(home)/\(shared)"))
  }
  let (itsHome, itsTemporary) = (
    try pathWithNoLink(reviewersHome), try pathWithNoLink(temporary)
  )
  let program = try pathWithNoLink(agent.program)
  let seatbelt = "\(try pathWithNoLink(folder))/seatbelt"
  let tools = "\(seatbelt)/tools"
  try FileManager.default.createDirectory(atPath: tools, withIntermediateDirectories: true)
  let path = environmentOfTheGate["PATH"] ?? pathWhereNoneIsSet
  var texts = ReviewSeatbelt.wrapperTexts {
    findExecutable($0, on: path, in: FileManager.default.currentDirectoryPath)
  }
  texts[reviewer] = ReviewSeatbelt.reviewersTool(program)
  for (name, text) in texts {
    let tool = "\(tools)/\(name)"
    try Data(text.utf8).write(to: URL(fileURLWithPath: tool))
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool)
  }
  try makeTheKeychain(ofHome: itsHome, temporary: itsTemporary)
  let walls = ReviewSeatbelt(
    home: try pathWithNoLink(home),
    running: try pathWithNoLink("\(home)/\(reviewsFolderInHome)/\(runningReviews)"),
    folder: try pathWithNoLink(folder), shown: try shown.map(pathWithNoLink), program: program,
    readable: [seatbelt] + (try mounts.filter(\.readOnly).map { try pathWithNoLink($0.on) }),
    writable: [itsHome, itsTemporary]
      + (try mounts.filter { !$0.readOnly }.map { try pathWithNoLink($0.on) }),
    shared: try foldersGatesShare.map { try pathWithNoLink("\(home)/\($0)") })
  let profile = "\(seatbelt)/profile.sb"
  try Data(try walls.profileText().utf8).write(to: URL(fileURLWithPath: profile))
  let environment = try ReviewSeatbelt.environment(
    home: itsHome, temporary: itsTemporary, tools: tools, values: values,
    ofTheGate: environmentOfTheGate)
  // where nothing is mounted, the folder on the machine is the one to work in
  let works = try pathWithNoLink(mounts.first { $0.at == workdir }?.on ?? workdir)
  say(
    .passed(
      "one-gate review: \(reviewer) reviews in the sandbox of \(profile), for \(bound / 60) minutes at most"
    ))
  var endOfItsProgram: End?
  let ran = Result {
    try leavingUnreadWhatMayStillBeWritten(telling: &endOfItsProgram) { ended in
      try attemptTellingItsEnd(
        ReviewSeatbelt.words(sandboxExec, profile: profile, [reviewer] + words), in: works,
        environment: .only(environment), stoppingAfter: .seconds(bound),
        readingAtMost: reviewersStreamBound, endingWhatItLeft: true, ended: ended)
    }
  }
  return (ran, endOfItsProgram)
}
