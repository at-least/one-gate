import Foundation

/// A folder or a file of the machine as a review's sandbox has it.
struct Mount: Equatable {
  let on: String
  let at: String
  let readOnly: Bool

  /// One a sandbox shows read-only where it stands on the machine.
  static func shown(_ path: String) -> Mount { Mount(on: path, at: path, readOnly: true) }
}

/// Where a reviewer finds each folder of its review, by what its sandbox makes of the review's `folder` on the machine: on Linux
/// it is mounted in /review, and macOS mounts nothing, so it stands there where it is.
struct ReviewSandboxLayout: Equatable {
  /// The copy of the repository that it may write in.
  let repository: String
  /// Where it writes what it finds.
  let found: String
  let range: String
  let part: String
  /// The tree of a commit that adds a plan.
  let plan: String

  init(of repository: String, in folder: String, on system: GateSystem = .current) {
    let holding =
      switch system {
      case .linux: "/review"
      case .macOS: folder
      }
    self.repository = "\(holding)/repository/\(repository)"
    found = "\(holding)/found"
    range = "\(holding)/range"
    part = "\(holding)/part"
    plan =
      switch system {
      case .linux: "\(holding)/\(repository)"
      case .macOS: "\(holding)/tree"
      }
  }
}

/// The review's `folder` on the machine as `ReviewSandboxLayout` takes it: on macOS with no link in its path, as the reviewer's
/// own `pwd -P` gives it and the walls name it, so that one path stands in the prompt, in the mounts and in what it answers.
func folderInSandbox(_ folder: String, on system: GateSystem = .current) throws -> String {
  switch system {
  case .linux: folder
  case .macOS: try pathWithNoLink(folder)
  }
}

/// `word`, a path as a reviewer wrote it, from the root of `repository` where it lies in the copy that its sandbox had: at
/// `repositoryPath` where that is known, where Linux mounts it, or in any review's folder on macOS, whose path may be written
/// with a link in it. Any other word is as it was, a path of the machine and one in the folder of the points among them.
func withoutSandboxRepositoryPrefix(
  _ word: Substring, repository: some StringProtocol, at repositoryPath: String? = nil
) -> Substring {
  let onLinux = ReviewSandboxLayout(of: String(repository), in: "", on: .linux).repository
  for copy in [repositoryPath, onLinux].compactMap(\.self) where word.hasPrefix("\(copy)/") {
    return word.dropFirst(copy.count + 1)
  }
  guard word.hasPrefix("/"),
    let reviews = word.firstRange(of: "/\(reviewsFolderInHome)/\(runningReviews)/")
  else { return word }
  // after the name of the review's folder
  let inTheReview = word[reviews.upperBound...].drop { $0 != "/" }
  let inItsFolder = ReviewSandboxLayout(of: String(repository), in: "", on: .macOS).repository
  guard inTheReview.startIndex != reviews.upperBound, inTheReview.hasPrefix("\(inItsFolder)/")
  else { return word }
  return inTheReview.dropFirst(inItsFolder.count + 1)
}

/// The most memory that all reviews of the machine may take together, as the machine's file gives it.
struct MemoryOfReviews: Equatable, Sendable {
  /// As systemd writes it, `24G`.
  let written: String
  let bytes: Int64

  static let wanted =
    "\"memory\": \"<the most that all reviews of the machine may take together, a whole number and K, M, G or T, as 24G>\""

  /// nil where `written` is none: `infinity` and a share of the machine's memory are left out, as the bound is to be known.
  init?(_ written: String) {
    guard let read = written.wholeMatch(of: /([1-9][0-9]*)([KMGT])/),
      let count = Int64(read.output.1),
      let power = ["K": 10, "M": 20, "G": 30, "T": 40][read.output.2]
    else { return nil }
    let (bytes, isTooLarge) = count.multipliedReportingOverflow(by: 1 << power)
    guard !isTooLarge else { return nil }
    self.written = written
    self.bytes = bytes
  }
}

/// How much of the processors all reviews together have where the user's other services want them too, beside the 100 that
/// systemd gives `app.slice`, in which those stand: a review is waited for by nobody, and has all that they leave.
private let weightOfTheReviews = 20

/// Bounds what every review of the machine takes together, and weighs that against the user's other services, those of a call by hand too, by the slice their sandboxes stand
/// in, before the first of them starts: set for as long as the machine is up, in place of what a command before set, and
/// read back, as a file of the user's systemd may say otherwise and win. A slice that has another bound then is refused.
func boundTheReviews(to memory: MemoryOfReviews) throws {
  // where there is no systemd, no sandbox starts either, which the look for one says (`programsNotInASandbox`)
  #if os(Linux)
    let slice = ReviewSandbox.slice
    let wanted = [
      "MemoryMax=\(memory.bytes)", "MemorySwapMax=0", "CPUWeight=\(weightOfTheReviews)",
    ]
    let set: String
    do {
      _ = try answer(["systemctl", "--user", "set-property", "--runtime", slice] + wanted)
      set = try answer([
        "systemctl", "--user", "show", slice, "--property=MemoryMax", "--property=MemorySwapMax",
        "--property=CPUWeight",
      ])
    } catch {
      try refuseIfInterrupted()
      throw Refused(
        "the reviews have no bound together, so none is begun: \(error)\n\(whatASandboxNeeds)")
    }
    guard Set(set.split(separator: "\n").map(String.init)) == Set(wanted) else {
      throw Refused(
        "the slice \(slice) of the user's systemd, which every review of this machine stands in, has the bound "
          + "\(onOneLineWithoutKeys(set)) after it was set to \(wanted.joined(separator: " ")), the "
          + "\"memory\": \"\(memory.written)\" of the machine's file \(reviewFileInHome): systemctl --user cat \(slice) "
          + "shows the files that say otherwise: take the bound out of them, then run the command again"
      )
    }
  #endif
}

/// What a review runs in on Linux, as on macOS in a `ReviewSeatbelt`:
/// a unit of the user's systemd whose files are the system's own programs, `mounts`, and nothing
/// else of the machine, no other home, no socket of a daemon and no process of another session. Its network is its own,
/// by pasta: no port the machine listens on at its loopback address is reached, a production's among them; a port that
/// listens at every address of the machine is, by another of them, as is what any machine beside it reaches. A unit of the
/// user's systemd has no wall of its own for that, as `IPAddressDeny` needs root. Its devices are /dev/null and its like,
/// its shared memory and its terminals are its own, and it writes to no control group, by which the user's other
/// programs could be ended, as it runs as the same user.
struct ReviewSandbox {
  /// The slice of the user's systemd that every review's unit stands in, by whose bound they take no more memory together
  /// (`boundTheReviews`). Its name holds no -, as systemd takes what stands before one for a slice around it.
  static let slice = "one_gate_reviews.slice"

  /// The unit's name, by which it is stopped: it names the program that made it (`unitOfAReview`).
  let unit: String
  /// The home folder's path, which one of `mounts` gives.
  let home: String
  let mounts: [Mount]
  let workdir: String
  /// The PATH in it, before which the reviewer's own program stands.
  let path: String
  /// The variables given it beside HOME, PATH and LANG, by name alone: systemd-run reads each value from its own
  /// environment, as its words can be read by every user of the machine.
  let variables: [String]
  /// The names of the variables of the user's service manager, which a unit begins with: a session or a login may have
  /// given it any, a key among them.
  let ofTheManager: [String]
  /// The seconds after which systemd ends it, should the program that made it be gone.
  let bound: Int

  /// The places at which each sandbox has something of OneGate's own making, or of the machine's by OneGate's own mount.
  enum Place: String, CaseIterable {
    case root = "/"
    case sharedMemory = "/dev/shm"
    case hosts = "/etc/hosts"
    case nameServers = "/etc/resolv.conf"
    case temporary = "/tmp"
    /// What pasta makes the sandbox's own network by.
    case tunnel = "/dev/net/tun"
  }

  /// The place that `path` names, whatever `//`, `/./` and / at its end it is written with, as systemd takes it too.
  static func place(of path: String) -> String {
    "/" + path.split(separator: "/").filter { $0 != "." }.joined(separator: "/")
  }

  /// The system's own, read-only: its programs and libraries, and of /etc what a program needs to start, to find a name
  /// and to trust a certificate. A - is systemd's for one that need not be there. One of `mounts` that stands at the place of
  /// one of these takes it, as /etc/hosts of a repository that closes hosts to its reviews.
  static let system = [
    "/usr", "-/bin", "-/sbin", "-/lib", "-/lib64", "-/etc/alternatives", "-/etc/ca-certificates",
    "-/etc/debian_version", "-/etc/group", "-\(Place.hosts.rawValue)", "-/etc/ld.so.cache",
    "-/etc/ld.so.conf",
    "-/etc/ld.so.conf.d", "-/etc/localtime", "-/etc/mime.types", "-/etc/nsswitch.conf",
    "-/etc/os-release", "-/etc/passwd", "-/etc/protocols", "-/etc/services", "-/etc/ssl",
  ]

  /// The variables that a review's sandbox sets by itself on either system, which a reviewer's `environment` may not name: a
  /// machine's file is refused alike on both. Linux's sets fewer (`words`), macOS's all (`ReviewSeatbelt.environment`).
  static let itsOwnVariables = ["HOME", "CFFIXED_USER_HOME", "TMPDIR", "LANG", "PATH"]

  private static let ownTerminals =
    "mount -t devpts -o newinstance,ptmxmode=0666,mode=620 devpts /dev/pts && "
    + "mount --bind /dev/pts/ptmx /dev/ptmx && exec \"$@\""

  /// systemd-run's words, which run `program` in it.
  func words(_ program: [String]) throws -> [String] {
    let itsOwn = ["HOME=\(home)", "PATH=\(path)", "LANG=C.UTF-8"]
    // not `itsOwnVariables`: what this sandbox does not set would reach the reviewer as the manager holds it
    let given = itsOwn.map { String($0.prefix { $0 != "=" }) } + variables
    // systemd gives each unit these of the user's own, and the rest of what the manager holds is taken away
    let withheld =
      Set(ofTheManager + ["XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS"])
      .subtracting(given + ["USER", "LOGNAME", "SHELL"]).sorted()
    // systemd takes one of two mounts at one place, and says nothing of the other; one inside another's folder it makes after
    // that, so that it stands
    var taken: Set = [Place.root.rawValue, Place.sharedMemory.rawValue, Place.tunnel.rawValue]
    for mount in mounts where !taken.insert(Self.place(of: mount.at)).inserted {
      throw Refused(
        "a review's sandbox would have two mounts at \(Self.place(of: mount.at)), of which systemd takes one and says nothing of "
          + "the other, so it is not started: \"shown\" of the machine's file \(reviewFileInHome) may name what each sandbox "
          + "has by itself: take the path out of it")
    }
    let system = Self.system.filter { !taken.contains(String($0.drop { $0 == "-" })) }
    var properties = [
      // of a build's: the largest of a repository's own whole gate needs less
      "MemoryMax=16G", "MemorySwapMax=0", "OOMPolicy=continue",
      "RuntimeMaxSec=\(bound)", "TimeoutStopSec=10",
      // nothing of the machine but what is bound below
      "TemporaryFileSystem=\(Place.root.rawValue):ro \(Place.sharedMemory.rawValue)",
      "PrivatePIDs=yes", "PrivateIPC=yes",
      "ProtectControlGroups=yes", "PrivateDevices=yes", "BindPaths=\(Place.tunnel.rawValue)",
      "UnsetEnvironment=\(withheld.joined(separator: " "))",
      "BindReadOnlyPaths=\(system.joined(separator: " "))",
    ]
    for mount in mounts {
      for path in [mount.on, mount.at]
      where !isAPathOfASandbox(path) {
        throw Refused(
          "\(path) cannot be given to a review's sandbox, whose words part a path at a blank and a colon: it is a whole "
            + "path of letters, digits and / . _ @ + , = ~ -, with no .. in it")
      }
      properties.append(
        "Bind\(mount.readOnly ? "ReadOnly" : "")Paths=\(mount.on):\(mount.at)")
    }
    var words = ["systemd-run", "--user", "--quiet", "--collect", "--wait", "--pipe"]
    // a $ in the prompt is the prompt's
    words += ["--expand-environment=no", "--unit", unit, "--slice", Self.slice]
    words += ["--working-directory", workdir]
    words += properties.flatMap { ["--property", $0] }
    words += (itsOwn + variables).flatMap { ["--setenv", $0] }
    // no port of the machine is forwarded in, nor one of its loopback out, which are pasta's defaults
    words += ["pasta", "--config-net", "--no-map-gw", "--quiet"]
    words += ["-t", "none", "-u", "none", "-T", "none", "-U", "none", "--"]
    // the machine's terminals, which the user's other sessions are in, stand in /dev/pts until these stand in their place
    words += ["unshare", "--mount", "--", "sh", "-c", Self.ownTerminals, "sh"]
    // pasta makes its user root in a user namespace of its own; this one makes it the user again, with no right left
    words += ["unshare", "--user", "--map-user=\(getuid())", "--map-group=\(getgid())", "--"]
    words += ["setpriv", "--no-new-privs", "--"]
    // reaps what the reviewer's programs leave, and answers a signal's status, for which pasta alone answers 0
    return words + ["catatonit", "--"] + program
  }
}

/// The names of the variables the user's service manager holds now. It is the first thing asked of it for a sandbox, so a
/// machine with none is told here what one needs.
private func variablesOfTheManager() throws -> [String] {
  do {
    return try answer(["systemctl", "--user", "show-environment"]).split(separator: "\n").map {
      String($0.prefix { $0 != "=" })
    }
  } catch {
    try refuseIfInterrupted()
    throw Refused("\(error): \(whatASandboxNeeds)")
  }
}

/// The name of a unit of a review this program makes, which names the program, so that the next review stops one whose program
/// is gone: a systemd-run that was killed leaves its unit running.
func unitOfAReview() throws -> String {
  "\(unitsOfReviews)\(try MakerOfAThing.thisProcess().text)-\(UUID().uuidString.prefix(8).lowercased())"
}

private let unitsOfReviews = "one-gate-review-"

/// The file of the machine's name servers. The one of /etc names systemd-resolved's own address where that runs, which
/// is on the machine's loopback, so its list of the real ones is given in place.
private func nameServers() -> String {
  let real = "/run/systemd/resolve/resolv.conf"
  return FileManager.default.fileExists(atPath: real) ? real : "/etc/resolv.conf"
}

/// Refuses a path of the machine's `shown` where nothing stands, as systemd tells of one in its journal alone.
func refuseShownThatAreMissing(_ shown: [String]) throws {
  for path in shown where !FileManager.default.fileExists(atPath: path) {
    throw Refused(
      "\(path) is not on this machine, and the machine's file \(reviewFileInHome) gives it among shown, what each review's "
        + "sandbox shows of the machine's tools: take it out there, or install it")
  }
}

/// What every review's sandbox on this machine shows beside the system's own: the name servers and the machine's
/// `shown`, each of which has to stand.
private func shownMounts(_ shown: [String]) throws -> [Mount] {
  try refuseShownThatAreMissing(shown)
  return [Mount(on: nameServers(), at: ReviewSandbox.Place.nameServers.rawValue, readOnly: true)]
    + shown.map(Mount.shown)
}

/// The oldest systemd that starts a review's sandbox.
let systemdOfASandbox = 257

/// What a machine needs for a review's sandbox, a sentence of its own.
private let whatASandboxNeeds =
  "a review runs in a sandbox of the user's systemd, on Linux: it needs systemd \(systemdOfASandbox) or later, a user manager "
  + "(loginctl enable-linger), and Debian's packages catatonit, passt and util-linux"

/// Those of `programs`, each a whole path or a name of the PATH, that a review's sandbox on this machine does not hold,
/// asked in one that is started for it. Refuses a machine on which none starts, before any review is begun, as that is no
/// review's failure.
func programsNotInASandbox(_ programs: [String], shown: [String]) throws -> [String] {
  #if os(Linux)
    let wanted = whatASandboxNeeds
    let look =
      #"for program; do command -v "$program" >/dev/null || printf '%s\n' "$program"; done"#
    let (end, missing, errors) = try inFolder { temporary in
      let sandbox = ReviewSandbox(
        unit: try unitOfAReview(), home: "/tmp",
        // pasta makes its own root there before it starts the program
        mounts: [
          Mount(on: temporary, at: ReviewSandbox.Place.temporary.rawValue, readOnly: false)
        ] + (try shownMounts(shown)),
        workdir: "/", path: environmentOfTheGate["PATH"] ?? pathWhereNoneIsSet, variables: [],
        ofTheManager: try variablesOfTheManager(), bound: 60)
      let words = try sandbox.words(
        programs.isEmpty ? ["true"] : ["sh", "-c", look, "sh"] + programs)
      do { return try attempt(words, stoppingAfter: .seconds(60)) } catch {
        try refuseIfInterrupted()
        throw Refused("\(error): \(wanted)")
      }
    }
    guard end == .exited(0) else {
      throw Refused(
        "no sandbox starts on this machine, as it ended with \(end.whatHappened): \(missing)\(errors)\n\(wanted)"
      )
    }
    return missing.split(separator: "\n").map(String.init)
  #else
    // before a sandbox is started, as on Linux
    try refuseShownThatAreMissing(shown)
    return try programsNotInASeatbelt(programs, shown: shown, home: NSHomeDirectory())
  #endif
}

/// Under home, where each review's answer is kept, `<repository>/<commit>-plan-<reviewer>.txt` or, of a range or a part of a
/// path, whose findings name it, in a file of that review alone (`nameOfARangesAnswer`, `nameOfATurnsAnswer`), and
/// where one that runs has a folder of its own (`withAReviewsFolder`).
package let reviewsFolderInHome = ".cache/one-gate/reviews"

/// `work` given a folder of its own for one review, deleted after it with all that it holds, a copy of a sign-in among
/// it. Its name begins with what names this program, as no repository's folder beside it begins with a dot.
func withAReviewsFolder<Made>(
  home: String, say: (Line) -> Void, _ work: (_ folder: String) throws -> Made
) throws -> Made {
  let folder =
    "\(home)/\(reviewsFolderInHome)/\(runningReviews)/\(try MakerOfAThing.thisProcess().text)-"
    + UUID().uuidString.prefix(8).lowercased()
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  let made: Made
  do {
    defer { removeReviewsFolder(folder, saying: say) }
    made = try work(folder)
  }
  // the deletion throws for no signal, and what the caller does with the review next may start no program
  try refuseIfInterrupted()
  return made
}

/// The folder in it of those of the reviews that run.
let runningReviews = ".running"

/// Deletes what reviews left whose program was killed, by any reviewer: their units, which run on, and their folders.
/// One of a program that still runs stays. What cannot be deleted is said, and holds no review back. Under a lock of its own,
/// as each review begins with it, and two at once would fail over the files that the other deletes.
func removeWhatEndedReviewsLeft(home: String, say: (Line) -> Void) throws {
  let locks = "\(home)/\(locksFolderInHome)"
  try FileManager.default.createDirectory(atPath: locks, withIntermediateDirectories: true)
  try whileHolding(
    "\(locks)/ended-reviews.lock", what: "the deletion of what ended reviews left", say: say
  ) { try removeWhatEndedReviewsLeftWithTheLockHeld(home: home, say: say) }
}

private func removeWhatEndedReviewsLeftWithTheLockHeld(home: String, say: (Line) -> Void) throws {
  // on macOS a review has no unit that could run on
  #if os(Linux)
    let listed = try answer([
      "systemctl", "--user", "list-units", "--all", "--plain", "--no-legend", "\(unitsOfReviews)*",
    ])
    for line in listed.split(separator: "\n") {
      guard let unit = line.split(separator: " ").first,
        isLeft(
          "the unit \(unit)", by: unit.dropFirst(unitsOfReviews.count).split(separator: "-").first,
          say: say)
      else { continue }
      let (end, said) = try attemptInOneLog(["systemctl", "--user", "stop", String(unit)])
      let gone = end == .exited(0) ? "stopped \(unit)" : "found \(unit) ended before its stop"
      say(
        endsOfAStopThatLeaveNoUnit.contains(end)
          ? .passed("one-gate review: \(gone), whose program is gone")
          : .failed(
            "one-gate review: \(unit), whose program is gone, is not stopped: \(said)"))
    }
  #endif
  try removeFoldersOfEndedReviews(home: home, say: say)
}

func removeFoldersOfEndedReviews(home: String, say: (Line) -> Void) throws {
  let running = "\(home)/\(reviewsFolderInHome)/\(runningReviews)"
  guard isFolder(running) else { return }
  for name in try names(inFolder: running).sorted()
  where interruptingSignal == nil
    && isLeft("\(running)/\(name)", by: name.split(separator: "-").first, say: say)
  {
    say(.passed("one-gate review: deleting \(running)/\(name), whose program is gone"))
    removeReviewsFolder("\(running)/\(name)", saying: say)
  }
  // the deletion throws for no signal, and what follows makes a folder of its own before it starts a program
  try refuseIfInterrupted()
}

/// The statuses `systemctl stop` ends with where the unit does not run any more: it stopped it, or systemd holds none of
/// that name, as of one that has ended. With any other, as where the user's manager does not answer, it may run on.
private let endsOfAStopThatLeaveNoUnit: [End] = [.exited(0), .exited(5)]

/// Seconds that systemctl is given to stop a review's unit, which systemd kills once its `TimeoutStopSec` of 10 s is over.
private let unitStopsWithin: Duration = .seconds(60)

/// A failure is said and not thrown: the review it was of has ended.
private func removeReviewsFolder(_ folder: String, saying say: (Line) -> Void) {
  // another program may have deleted that of an ended review meanwhile
  guard FileManager.default.fileExists(atPath: folder) else { return }
  do { try removeFolderWithRightsTaken(folder) } catch {
    say(.failed("one-gate review: \(folder) cannot be deleted: \(error)"))
  }
}

/// What a reviewer gave: how its review ended, and what is kept of what its program wrote.
struct ReviewersAnswer {
  let end: ReviewEnd
  /// Whether OneGate ended its program at the bound of the review: by the end that the wait for it gives, which no program
  /// can give itself, whatever its status, nor a signal or a stop of the sandbox's unit by another's hand.
  let isAtTheBound: Bool
  /// The answer, its standard output alone, where it gave its points, as that is what is told; else `keptOfAFailure`.
  let kept: String
  /// The answer and what the program wrote on standard error, which tells why a review failed, each said where it is
  /// empty.
  let keptOfAFailure: String

  /// `output` and `errors` are what the program wrote on each stream.
  init(
    _ ended: End, output: String, errors: String, quotaSpent: String, notSignedIn: String?,
    pointsAre place: PointsOfAReview
  ) throws(NotSignedIn) {
    isAtTheBound = ended.isAtABound
    end = try reviewEnd(
      ended, answer: output, errors: errors, quotaSpent: quotaSpent, notSignedIn: notSignedIn,
      pointsAre: place)
    let answer =
      output.isEmpty
      ? "(the reviewer wrote nothing on standard output, where its answer is read)" : output
    let beside =
      errors.isEmpty
      ? "(the reviewer wrote nothing on standard error)"
      : "What the reviewer wrote on standard error, which is no part of its answer:\n\(errors)"
    keptOfAFailure = "\(answer)\n\n\(beside)\n"
    kept = if case .points = end { output } else { keptOfAFailure }
  }

  /// A failure of which `why` alone is kept, as what the program wrote may be read by nobody.
  init(_ ended: End, keepingNothingAs why: String) {
    isAtTheBound = ended.isAtABound
    (end, kept, keptOfAFailure) = (.failed(why), "\(why)\n", "\(why)\n")
  }
}

extension End {
  var isAtABound: Bool { if case .stoppedByThisProcess = self { true } else { false } }
}

/// The reviewer was run, and nothing it wrote is to be read, as what it had started may still write: its sandbox's unit was not
/// stopped, or on macOS a process of its group or one that its program had started is not known to have ended.
struct EndedUnread: Error, CustomStringConvertible {
  /// Whether OneGate ended its program at the bound of the review.
  let isAtTheBound: Bool
  let description: String
}

/// The reviewer run in a sandbox of its own, for `bound` seconds at most, in `folder`, the review's: the `mounts`, the
/// machine's `shown`, an /etc/hosts of its own where hosts are `closed` to it, and else the machine's, a home with a copy of its sign-in at the home folder's own path, where the machine's tools look for
/// their own, and a /tmp. What it wrote is kept nowhere where either stream holds the value of a variable it was given. The
/// two are read from files outside `folder`, of which the reviewer writes what its mounts show; where they cannot be
/// read, they stay in a folder this user alone can open, not looked through for such a value, which the refusal names; a
/// reviewer that was ended at the bound has come to it all the same, whatever failed after that, and its points can be read. Nothing
/// that it wrote is looked at here, nor to be read by the caller, unless the sandbox's unit runs no more (`EndedUnread`): it is
/// stopped once, as the program has ended, however it did. macOS has no unit, and there the program's own group is ended
/// (`runInSeatbelt`). Where either is past `reviewersStreamBound` the review failed, and nothing of the two is kept. One that
/// says it is not signed in gave no answer: `NotSignedIn` is thrown.
func runReviewer(
  _ reviewer: String, as agent: Agent, prompt: String, shown: [String], closed: ClosedHosts?,
  mounts: [Mount], workdir: String,
  pointsAre place: PointsOfAReview, bound: Int, home: String, folder: String, say: (Line) -> Void
) throws -> ReviewersAnswer {
  let reviewersHome = "\(folder)/home"
  let temporary = "\(folder)/tmp"
  for made in [reviewersHome, temporary] {
    try FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true)
  }
  func placed(_ file: String) throws -> String {
    let path = "\(reviewersHome)/\(file)"
    try FileManager.default.createDirectory(
      atPath: folderHolding(path), withIntermediateDirectories: true)
    return path
  }
  // the file a link names, as the link's own path is not in the sandbox
  func resolved(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().path
  }
  for file in agent.copied {
    try FileManager.default.copyItem(atPath: resolved("\(home)/\(file)"), toPath: try placed(file))
  }
  for mark in agent.marks { try Data().write(to: URL(fileURLWithPath: try placed(mark))) }
  let values = agent.values()
  let itsWords = agent.words.map { $0 == "{prompt}" ? prompt : $0 }
  #if os(macOS)
    // `closedHosts` has refused it before, and a reviewer that reached them would say nothing of it
    if let closed { throw Refused(whyMacOSClosesNoHost(closed.hosts)) }
    let (ran, endOfItsProgram) = try runInSeatbelt(
      reviewer, as: agent, saying: itsWords, values: values, shown: shown, mounts: mounts,
      workdir: workdir, bound: bound, home: home, reviewersHome: reviewersHome,
      temporary: temporary, folder: folder, say: say)
    // what follows here and in the caller starts no program
    try refuseIfInterrupted()
    return try reviewersAnswer(
      ran, end: endOfItsProgram, by: reviewer, as: agent, givenValues: values, pointsAre: place,
      say: say)
  #else
    var ofTheNames: [Mount] = []
    if let closed {
      // out of what the reviewer writes, and a mount that systemd has to make: where it cannot, the sandbox does not start
      let hosts = "\(folder)/hosts"
      try closed.file.write(to: URL(fileURLWithPath: hosts))
      ofTheNames.append(Mount(on: hosts, at: ReviewSandbox.Place.hosts.rawValue, readOnly: true))
    }
    let programs = "/review/bin"
    let sandbox = ReviewSandbox(
      unit: try unitOfAReview(), home: home,
      mounts: [
        Mount(on: temporary, at: ReviewSandbox.Place.temporary.rawValue, readOnly: false),
        Mount(on: reviewersHome, at: home, readOnly: false),
        Mount(on: resolved(agent.program), at: "\(programs)/\(reviewer)", readOnly: true),
      ] + mounts + ofTheNames + (try shownMounts(shown)),
      workdir: workdir, path: "\(programs):\(environmentOfTheGate["PATH"] ?? pathWhereNoneIsSet)",
      variables: agent.environment.keys.sorted(), ofTheManager: try variablesOfTheManager(),
      bound: bound + 60)
    let words = try sandbox.words([reviewer] + itsWords)
    say(
      .passed(
        "one-gate review: \(reviewer) reviews in the sandbox \(sandbox.unit), for \(bound / 60) minutes at most"
      ))
    let unit = "\(sandbox.unit).service"
    /// Whether the stop said that the unit runs no more, nil before it was asked for.
    var isStopped: Bool?
    /// One that a bound or a signal ended runs on, as only its systemd-run was.
    func stopTheUnit() {
      let stop = ["systemctl", "--user", "stop", unit]
      let end = attemptOfACleanup(stop, stoppingAfter: unitStopsWithin)?.end
      let isGone = endsOfAStopThatLeaveNoUnit.contains { $0 == end }
      isStopped = isGone
      if !isGone {
        tellOfWhatIsLeft(
          "the unit \(unit), where the reviewer may still run: \(stop.joined(separator: " ")) stops it",
          later: ", as a later review on this machine does once this run is gone", say: say)
      }
    }
    /// Refuses what is to be read of a reviewer that ended so where its unit may run on.
    func refuseWhereItMayRunOn(_ ended: End) throws {
      guard isStopped != true else { return }
      throw EndedUnread(
        isAtTheBound: ended.isAtABound,
        description:
          "the reviewer's program ended with \(ended.whatHappened), and its unit \(unit) is not known to be stopped, as systemctl --user "
          + "stop did not say so: the reviewer may still write, so nothing it wrote is read")
    }
    var endOfItsProgram: End?
    let ran = Result {
      try attemptTellingItsEnd(
        words, environment: .ofThisProcess(adding: values), stoppingAfter: .seconds(bound),
        readingAtMost: reviewersStreamBound,
        ended: { end in
          endOfItsProgram = end
          stopTheUnit()
          try refuseWhereItMayRunOn(end)
        })
    }
    // where the wait gave no end, as after a signal, nothing of the two was looked at
    if isStopped == nil { stopTheUnit() }
    // the stop throws for no signal, and what follows here and in the caller starts no program
    try refuseIfInterrupted()
    return try reviewersAnswer(
      ran, end: endOfItsProgram, by: reviewer, as: agent, givenValues: values, pointsAre: place,
      refusingAtAnEnd: refuseWhereItMayRunOn, say: say)
  #endif
}

/// What `ran`, the wait for the reviewer's program, gives of its review, by the rules of `runReviewer`: `endOfItsProgram` is its
/// end, where there was one, and `refusingAtAnEnd` refuses what is to be read of one that may run on, also where the wait threw
/// something else. An `EndedUnread` of the wait is thrown on, also of a reviewer that came to its bound.
func reviewersAnswer(
  _ ran: Result<(end: End, output: String, errors: String), any Error>, end endOfItsProgram: End?,
  by reviewer: String, as agent: Agent, givenValues values: [String: String],
  pointsAre place: PointsOfAReview,
  refusingAtAnEnd refuseWhereItMayRunOn: (End) throws -> Void = { _ in },
  say: (Line) -> Void
) throws -> ReviewersAnswer {
  let (ended, output, errors): (End, String, String)
  do { (ended, output, errors) = try ran.get() } catch let tooMuch as WroteTooMuch {
    return ReviewersAnswer(
      tooMuch.end, keepingNothingAs: "\(tooMuch), so nothing it wrote is kept")
  } catch let unread as EndedUnread {
    // an answer of one at its bound would have the caller read its points, which may still be written
    throw unread
  } catch {
    // whatever became of the folder of its streams after that
    guard let end = endOfItsProgram else { throw error }
    try refuseWhereItMayRunOn(end)
    guard end.isAtABound else { throw error }
    let why = "nothing that it printed is kept, as \(said(of: error, withoutValuesOf: values))"
    say(.failed("one-gate review: \(reviewer) came to the bound of its review, and \(why)"))
    return ReviewersAnswer(end, keepingNothingAs: why)
  }
  for (stream, text) in [("answer", output), ("standard error", errors)] {
    guard let name = nameOfAValue(in: Data(text.utf8), of: values) else { continue }
    let why =
      "its \(stream) held the value of \(name), which it was given, so nothing it wrote is kept"
    return ReviewersAnswer(ended, keepingNothingAs: why)
  }
  return try ReviewersAnswer(
    ended, output: output, errors: errors, quotaSpent: agent.quotaSpent,
    notSignedIn: agent.notSignedIn, pointsAre: place)
}

/// The most bytes of each of a reviewer's two streams that are read, as each is held whole in memory and nothing else bounds
/// what a reviewer's program prints: sixteen times what one point may hold.
let reviewersStreamBound = 16 << 20

/// The first of `values`' names whose value stands in `data`.
func nameOfAValue(in data: Data, of values: [String: String]) -> String? {
  values.sorted { $0.key < $1.key }.first { data.range(of: Data($0.value.utf8)) != nil }?.key
}
