import Foundation
import OneGate
import OneGateFixtures
import Testing

#if os(Linux)
  @Test func aSimulatorIsRefusedOnLinuxNamingWhereItIsMade() {
    #expect {
      try withSimulator("iPhone 17 Pro", iOS: .newest) { _ in }
    } throws: {
      "\($0)".hasPrefix("a simulator of iPhone 17 Pro is made on macOS alone")
    }
  }
#endif

/// An xcrun whose simulators are files of a folder, each named by its id and holding its name, and listed as booted while
/// a file `on-<id>` is there. A file `<verb>-signals` has that verb signal the gate, once: the work's is ended by that, a
/// create after the simulator is made, and the cleanup's goes on a second later. A file `<verb>-late`, of create or
/// clone, has that verb end with no answer, once: the service it asked makes the simulator after the gate has listed the
/// devices as many times more as the file says, and never where the file is empty, for the test to move the file `asked`
/// into `devices` itself. A file `<verb>-does` has that verb run its lines first. A file `hangs-<verb>` has that verb
/// never end. A file `boots-nothing` has the next bootstatus answer that it is up and boot nothing. One that is booted
/// while another is on is told of in the file `two`, and one that is shut down or deleted while no run holds the turn in
/// the file `turn-free`.
private let standIn = """
  #!/bin/sh
  state=${0%/*}
  echo "$*" >>"$state/calls"
  [ "$1" = simctl ] || exit 0
  verb=$2
  [ ! -e "$state/hangs-$verb" ] || exec sleep 900
  signals() {
    [ -e "$state/$verb-signals" ] || return 0
    rm "$state/$verb-signals"
    kill -TERM $PPID
    sleep 1
  }
  late() {
    [ -e "$state/$verb-late" ] || return 0
    mv "$state/$verb-late" "$state/late"
    echo "$1" >"$state/asked"
    signals
    kill -KILL $$
  }
  [ ! -e "$state/$verb-does" ] || . "$state/$verb-does"
  case $verb in
    shutdown | delete)
      ! perl -e 'use Fcntl ":flock"; open(F, "+<", $ARGV[0]) && flock(F, LOCK_EX | LOCK_NB) or exit 1' \
        "$state/holds-turn/one simulator.lock" || echo "$verb $3" >>"$state/turn-free" ;;
  esac
  case "$verb $3" in
    bootstatus*)
      [ ! -e "$state/boots-nothing" ] || { rm "$state/boots-nothing"; exit 0; }
      for on in "$state"/on-*; do
        [ ! -e "$on" ] || [ "$on" = "$state/on-$3" ] || echo "$3 beside $on" >>"$state/two"
      done
      : >"$state/on-$3" ;;
    shutdown*)
      rm -f "$state/on-$3" ;;
    "list runtimes")
      echo '{"runtimes": [{"identifier": "r", "version": "27.2", "platform": "iOS", "isAvailable": true,
        "supportedDeviceTypes": [{"name": "iPhone 17 Pro", "identifier": "t"}]}]}' ;;
    "list "*)
      signals
      echo '{"devices": {"r": ['
      comma=
      for one in "$state"/devices/*; do
        [ -e "$one" ] || continue
        on=Shutdown
        [ ! -e "$state/on-${one##*/}" ] || on=Booted
        echo "$comma{\\"udid\\": \\"${one##*/}\\", \\"name\\": \\"$(cat "$one")\\",
          \\"deviceTypeIdentifier\\": \\"t\\", \\"isAvailable\\": true, \\"dataPath\\": \\"$state\\",
          \\"state\\": \\"$on\\", \\"lastUsedAt\\": \\"$(cat "$state/booted" 2>/dev/null || echo today)\\"}"
        comma=,
      done
      echo ']}}'
      [ -s "$state/late" ] || exit 0
      echo look >>"$state/looks"
      [ "$(grep -c look "$state/looks")" -lt "$(cat "$state/late")" ] && exit 0
      rm "$state/late"
      mv "$state/asked" "$state/devices/late" ;;
    clone*)
      late "$4"
      echo "$4" >"$state/devices/id-$$"
      signals
      [ ! -e "$state/no-clone" ] || { echo "remained in Creating state" >&2; exit 22; }
      echo "id-$$" ;;
    rename*)
      signals
      echo "$4" >"$state/devices/$3" ;;
    create*)
      late "$3"
      echo "$3" >"$state/devices/id-$$"
      signals
      echo "id-$$" ;;
    delete*)
      signals
      [ ! -e "$state/stuck-$3" ] || { echo "stuck" >&2; exit 5; }
      rm -f "$state/on-$3"
      rm "$state/devices/$3" ;;
  esac
  """

/// A ps that lists each simulator's launchd_sim, its CPU time a second more on each look until `busy` looks are over.
private let standInForPs = """
  #!/bin/sh
  state=${0%/*}
  echo "ps" >>"$state/calls"
  looks=$(grep -c '^ps$' "$state/calls")
  busy=$(cat "$state/busy" 2>/dev/null || echo 0)
  [ "$looks" -lt "$busy" ] || looks=$busy
  for one in "$state"/devices/*; do echo "7 1 0:$looks.00 launchd_sim ${one##*/}"; done
  """

/// A log that prints the file `macos-log`. A file `log-signals` has it signal the gate first, once: the work's is ended by
/// that and prints nothing, and the cleanup's goes on a second later. A file `log-is-too-long` has it print a byte more than is read.
private let standInForLog = """
  #!/bin/sh
  state=${0%/*}
  echo "log $*" >>"$state/calls"
  if [ -e "$state/log-signals" ]; then
    rm "$state/log-signals"
    kill -TERM $PPID
    sleep 1
  elif [ -e "$state/log-is-too-long" ]; then
    exec head -c 67108865 /dev/zero
  fi
  cat "$state/macos-log"
  """

/// macOS's log of a question that nobody answered.
private let questionThatWaits =
  "2026-12-22 12:18:59.298 Df tccd[1:a] [com.apple.TCC:access] AUTHREQ_PROMPTING: msgID=9.1, "
  + "service=kTCCServiceCamera, subject=Sub:{com.example.runner}Resp:{TCCDProcess: pid=7}, \n"

private let settled = "onegate-settled-iPhone 17 Pro 27.2"

/// For a `<verb>-does`: the verb hangs, once.
private func hangsOnce(_ verb: String) -> String { #"rm "$state/\#(verb)-does"; exec sleep 900"# }

/// For a `<verb>-does`: as if the hours between had passed.
private let agesHolds = #"touch -t 202001010000 "$state"/holds/*"#

private struct Ran {
  let end: End
  let text: String
  let log: String
  /// The names of the simulators left, the settled one apart.
  let left: [String]
  /// The files of the holds left.
  let holds: [String]
}

/// Gives the work a repository and the folder in it that holds the stand-in and what it keeps.
private func besideTheStandIn<Result>(
  files: [String: String] = ["a": "a"], _ work: (_ folder: String, _ state: String) throws -> Result
) throws -> Result {
  try inRepository(files) { folder in
    let state = "\(folder)/state"
    try write(
      [
        "xcrun": standIn, "ps": standInForPs,
        "log": standInForLog,
        "macos-log": "", "calls": "", "devices/.keep": "", "holds/.keep": "",
      ], in: state)
    try FileManager.default.removeItem(atPath: "\(state)/holds/.keep")
    for program in ["xcrun", "ps", "log"] {
      try makeExecutable("\(state)/\(program)")
    }
    return try work(folder, state)
  }
}

/// Its temporary folder is of the test, as one with no file left to open leaves what it made there.
private func environment(of state: String) -> [String: String] {
  ["PATH": "\(state):\(ProcessInfo.processInfo.environment["PATH"] ?? "")", "TMPDIR": state]
}

/// Runs the words as `one-gate simulator` does, or as another `place` of the test program, on the stand-in, after what is
/// planted in its folder.
private func onTheStandIn(
  _ words: [String], place: String = "simulator",
  stoppingAfter bound: Duration = .seconds(secondsUntilATestGivesUp),
  plant: (String) throws -> Void = { _ in }
) throws -> Ran {
  try besideTheStandIn { folder, state in
    try plant(state)
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), place, "\(state)/holds"] + words, in: folder,
      environment: .ofThisProcess(adding: environment(of: state)), stoppingAfter: bound)
    let left = try FileManager.default.contentsOfDirectory(atPath: "\(state)/devices")
      .filter { $0 != ".keep" }
      .map { try String(contentsOfFile: "\(state)/devices/\($0)", encoding: .utf8) }
      .filter { $0 != "\(settled)\n" }
    return Ran(
      end: end, text: text,
      log: try String(contentsOfFile: "\(state)/calls", encoding: .utf8),
      left: left, holds: try FileManager.default.contentsOfDirectory(atPath: "\(state)/holds"))
  }
}

@Test func aProgramIsGivenTheSimulatorsIdAndItsEndIsTheCommands() throws {
  let passed = try onTheStandIn(["sh", "-c", "echo \"ran on {udid} {udid}\"; exit 7", "{udid}"])
  #expect(passed.end == .exited(7), "\(passed.text)")
  #expect(passed.text.contains(/ran on id-(\d+) id-\1\n/))
  #expect(passed.text.contains("simulator: deleted one-gate-repository-repository-"))
  #expect(passed.left.isEmpty)
  #expect(try onTheStandIn(["sh", "-c", "kill -KILL $$", "{udid}"]).end == .exited(128 + SIGKILL))
}

/// It prints once and then nothing, as a test that waits for ever does under xcodebuild. The clock is the test's, which
/// passes the silence it may fall in at each look, so also after the one that reads that line.
@Test func aProgramThatFallsSilentIsEndedWithItsCommandAndItsSimulatorDeleted() throws {
  let ran = try onTheStandIn(
    ["sh", "-c", "echo began $NSUnbufferedIO; : >printed; exec sleep 900", "{udid}"],
    place: "simulator-with-a-silence-at-each-look")
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.split(separator: "\n").contains("began YES"), "\(ran.text)")
  #expect(ran.text.contains("sh -c echo began"), "\(ran.text)")
  #expect(
    ran.text.contains(
      "printed nothing for \(secondsOfSilenceOnASimulator) s, so one-gate simulator ended it as hung"
    ),
    "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
}

/// How long another project's tests hold the Mac's screen is no time of this program's: more silences go by than it may have,
/// and more than the hour that it has in all, and it ends by itself.
@Test func aProgramThatWaitsForAnotherProjectsTestsIsEndedByNoBound() throws {
  let longer = Int(programTimeBound / .seconds(secondsOfSilenceOnASimulator)) + 3
  let work = """
    echo "waiting for another project's macOS UI tests to finish"; : >printed
    until [ "$(wc -c <asked)" -ge \(longer) ]; do sleep 0.05; done; exit 7
    """
  let ran = try onTheStandIn(
    ["sh", "-c", work, "{udid}"], place: "simulator-with-a-silence-at-each-look")
  #expect(ran.end == .exited(7), "\(ran.text)")
}

/// The command's own two streams are two files here, as in `one-gate simulator … 2>errors`.
@Test func aProgramsErrorsArePassedOnToTheCommandsStandardErrorWhereThatIsAnotherFile() throws {
  try besideTheStandIn { folder, state in
    let (end, output, errors) = try attempt(
      [
        try besideTheTests("interrupted-gate"), "simulator", "\(state)/holds", "sh", "-c",
        "echo an answer; echo a warning >&2", "{udid}",
      ], in: folder, environment: .ofThisProcess(adding: environment(of: state)),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(0), "\(output)\n\(errors)")
    let (ofOutput, ofErrors) = (output.split(separator: "\n"), errors.split(separator: "\n"))
    #expect(ofOutput.contains("an answer"), "\(output)")
    #expect(!ofOutput.contains("a warning"), "\(output)")
    #expect(ofErrors.contains("a warning"), "\(errors)")
    #expect(!ofErrors.contains("an answer"), "\(errors)")
  }
}

#if os(Linux)
  /// The disk that holds the stream has room again by the command's next line, so that the refusal is read. macOS has no
  /// /dev/full, to which a write ends as on a full disk.
  @Test(arguments: [
    ("standard output", "1", "echo an answer", ""),
    ("standard error", "2", "echo a warning >&2", ""),
    ("standard output and standard error", "1,2", "echo an answer", "2>&1"),
  ])
  func whatCannotBePassedOnIsToldWithItsProgramAndItsStream(
    streams: String, full: String, program: String, asOne: String
  ) throws {
    try besideTheStandIn { folder, state in
      let (end, output, errors) = try attempt(
        [
          "sh", "-c", "exec \"$@\" \(asOne)", "sh", try besideTheTests("interrupted-gate"),
          "simulator-with-a-disk-full-for-a-while", "\(state)/holds", full, "sh", "-c", program,
          "{udid}",
        ], in: folder, environment: .ofThisProcess(adding: environment(of: state)),
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      let text = output + errors
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("what sh -c \(program) id-"), "\(text)")
      #expect(
        text.contains(
          " printed on its \(streams) could not be written to this command's \(streams): No space "
            + "left on device: mend what holds this command's \(streams) (df says whether its disk is full)"
        ),
        "\(text)")
    }
  }
#endif

/// Those in the line read the holder's file: it says from when on the program has printed nothing, of a later line too, and
/// no more once it has ended, while the simulator is deleted and the turn still held; for the command and for a step on a
/// simulator alike, with no bound of silence of its own. A minute goes by on the clock of the bounds once the program has
/// printed its line, so that it is told of at the next look.
@Test(arguments: ["simulator-a-minute-later", "steps-on-simulators-a-minute-later"])
func theFileOfTheTurnSaysWhenTheHoldersProgramPrintedLast(place: String) throws {
  let holder = "state/holds-turn/one simulator.holder"
  let program = """
    told() { grep -o '"printedAt":[0-9.e+-]*' '\(holder)' | cut -d : -f 2; }
    began=$(told); echo "$began" >state/began
    echo a line; : >state/printed
    looks=0
    until later=$(told); [ -n "$later" ] && [ "$later" != "$began" ]; do
      looks=$((looks + 1)); [ $looks -lt 1200 ] || { echo "no later line was told of"; exit 9; }
      sleep 0.05
    done
    echo "$later" >state/later
    """
  let file = """
    {"systems": ["macOS"], "parts": [{"part": "p", "steps": [
      {"step": "reads", "simulator": "iPhone 17 Pro", "always-runs": true, "fix": "mend it",
       "run": ["sh", "program.sh", "{udid}"]}]}]}
    """
  try besideTheStandIn(
    files: [".gitignore": "state\n", "one-gate.json": file, "program.sh": program]
  ) { folder, state in
    try write(["delete-does": "cat '\(holder)' >\"$state/as-it-is-deleted\""], in: state)
    let before = Date()
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), place, "\(state)/holds", "\(state)/printed"]
        + (place == "simulator-a-minute-later" ? ["sh", "program.sh", "{udid}"] : []), in: folder,
      environment: .ofThisProcess(adding: environment(of: state)),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(0), "\(text)")
    func time(_ name: String) throws -> Date {
      let told = said(in: "\(state)/\(name)").trimmingCharacters(in: .newlines)
      return Date(timeIntervalSinceReferenceDate: try #require(Double(told), "\(name): \(told)"))
    }
    let (began, later) = (try time("began"), try time("later"))
    #expect((before...Date()).contains(began), "\(before) \(began)")
    #expect((began...Date()).contains(later), "\(began) \(later)")
    let afterwards = said(in: "\(state)/as-it-is-deleted")
    #expect(afterwards.contains("\"process\":"), "\(text)")
    #expect(!afterwards.contains("printedAt"), "\(afterwards)")
  }
}

/// A signal at each act on the simulator, and in the work: the work does not go on, and none is left.
@Test(arguments: ["list", "create", "rename", "clone", "delete", "work", "abandoned"])
func aSignalLeavesNoSimulatorWhereverItComes(at: String) throws {
  let work = at == "work" ? "kill -TERM $PPID; sleep 900" : "echo worked"
  let ran = try onTheStandIn(["sh", "-c", "\(work)", "{udid}"]) { state in
    if at == "abandoned" {
      try write(["devices/old": "one-gate-a-b-1\n", "holds/one-gate-a-b-1": ""], in: state)
    }
    if at != "work" {
      try write([at == "abandoned" ? "list-signals" : "\(at)-signals": ""], in: state)
    }
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
  #expect(ran.text.split(separator: "\n").contains("worked") == (at == "delete"), "\(ran.text)")
  #expect(ran.text.contains("gate: SIGTERM, sent by process "), "\(ran.text)")
  let last = try #require(ran.text.split(separator: "\n").last)
  #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(last)")
  #expect(last.contains(" Left: nothing it knows of."), "\(last)")
  // that line tells of the end alone
  #expect(!ran.text.contains("was not started"), "\(ran.text)")
  #expect(!ran.text.contains("is not known"), "\(ran.text)")
  // the deletion that the signal came in went on to its end, and no other was begun
  if at == "delete" {
    #expect(
      ran.log.split(separator: "\n").count { $0.hasPrefix("simctl delete ") } == 1, "\(ran.log)")
    #expect(!ran.text.contains("simulator: try "), "\(ran.text)")
  }
  // the one asked for was seen or none was asked for, so none can come
  #expect(ran.holds == [], "\(ran.text)")
  if at == "work" {
    #expect(last.contains(" s into the program sh -c kill -TERM $PPID; sleep 900 id-"), "\(last)")
    #expect(last.contains("Deleted: the simulator one-gate-repository-repository-"), "\(last)")
    #expect(ran.log.contains(/simctl shutdown (id-\d+)\nsimctl delete \1\n/), "\(ran.log)")
  }
}

/// What killed gates left half made is deleted before the work: the deletion under way as the signal comes is done to its
/// end, and none is begun after it.
@Test func noDeletionOfAnotherHalfMadeSimulatorIsBegunAfterASignal() throws {
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) {
    try write(
      [
        "devices/one": "onegate-settled-a being made\n",
        "devices/two": "onegate-settled-b being made\n", "delete-signals": "",
      ], in: $0)
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(ran.left == ["onegate-settled-b being made\n"], "\(ran.text)")
  #expect(!ran.text.split(separator: "\n").contains("worked"), "\(ran.text)")
}

/// The signal comes as the settled one's half made before is looked for, to be deleted, which goes on: none is made after it.
@Test func noSettledSimulatorIsSaidToBeMadeAfterASignal() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) {
    // the first looks are for what killed gates left half made and for the settled one
    let third =
      #"[ "$(grep -c '^simctl list devices' "$state/calls")" != 3 ] || { kill -TERM $PPID; sleep 1; }"#
    try write(["list-does": third], in: $0)
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(!ran.text.contains("simulator: makes "), "\(ran.text)")
  #expect(ran.holds == [], "\(ran.text)")
}

/// Its simulator is not made, as simctl refuses the settled one it would be a copy of, by an answer.
@Test func aRunWhoseSimulatorWasNeverAskedForLeavesNoHold() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) {
    try write(["create-does": "echo no >&2; exit 5"], in: $0)
  }
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.holds == [], "\(ran.text)")
  #expect(!ran.text.contains("may be left"), "\(ran.text)")
}

/// The signal comes as what a refused copy left is deleted, which is done to its end: simctl is then not started for the
/// next copy, so it was asked for none that may come yet.
@Test func aSimctlThatASignalKeptFromItsStartIsNotTakenForOneThatGaveNoAnswer() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["no-clone": "", "clone-does": #": >"$state/list-signals""#], in: state)
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(ran.log.split(separator: "\n").count { $0.hasPrefix("simctl clone ") } == 1, "\(ran.log)")
  #expect(ran.left.isEmpty, "\(ran.text)")
  #expect(!ran.text.contains("may be left"), "\(ran.text)")
  let last = try #require(ran.text.split(separator: "\n").last)
  #expect(last.contains(" Left: nothing it knows of."), "\(last)")
}

/// A run's own, made by create where the settled one is not copied, and the settled one where none is kept.
@Test(arguments: [(true, "one-gate-repository-repository-"), (false, "\(settled) being made")])
func aSimulatorMadeAfterTheSignalEndedItsMakerIsDeletedToo(isOneKept: Bool, name: String) throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    if isOneKept { try plantASettled(in: state) }
    try write(["no-clone": "", "create-late": "2", "create-signals": ""], in: state)
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
  #expect(ran.text.contains(" Deleted: the simulator \(name)"), "\(ran.text)")
  // two clones were refused before the run's own create had no answer, and the one seen may be of either
  let left = isOneKept ? "another simulator \(name)" : "nothing it knows of."
  #expect(ran.text.contains(" Left: \(left)"), "\(ran.text)")
}

/// Runs `one-gate simulator` once more in a folder of the stand-in's.
private func runOfTrue(in folder: String, _ state: String) throws -> (
  end: End, log: String
) {
  try attemptInOneLog(
    [try besideTheTests("interrupted-gate"), "simulator", "\(state)/holds", "true", "{udid}"],
    in: folder, environment: .ofThisProcess(adding: environment(of: state)))
}

/// The gate has ended by then, so it says that one may come, and the next finds it by its hold, which is kept though the
/// making of the settled one before it, or simctl's own work until it ended with no answer, took longer than a hold
/// whose simulator never came is kept.
@Test(arguments: [nil, "rename", "clone"])
func aSimulatorMadeAfterTheGateEndedIsSaidByItAndDeletedByTheNext(verbThatTakesHours: String?)
  throws
{
  try besideTheStandIn { folder, state in
    // the making of the settled one ends with its rename
    if verbThatTakesHours != "rename" { try plantASettled(in: state) }
    if let verb = verbThatTakesHours { try write(["\(verb)-does": agesHolds], in: state) }
    try write(["clone-late": "", "clone-signals": ""], in: state)
    let (end, text) = try runOfTrue(in: folder, state)
    #expect(end == .exited(128 + SIGTERM), "\(text)")
    let name = said(in: "\(state)/asked").trimmingCharacters(in: .newlines)
    #expect(name.hasPrefix("one-gate-repository-repository-"), "\(text)")
    let last = try #require(text.split(separator: "\n").last)
    #expect(
      last.contains(
        " Left: the simulator \(name), if Apple's service still makes it: "),
      "\(last)")

    try FileManager.default.moveItem(atPath: "\(state)/asked", toPath: "\(state)/devices/late")
    let (next, told) = try runOfTrue(in: folder, state)
    #expect(next == .exited(0), "\(told)")
    #expect(
      told.contains("simulator: deleted \(name), which is of a gate that has ended"),
      "\(told)")
    #expect(!FileManager.default.fileExists(atPath: "\(state)/devices/late"), "\(told)")
    #expect(!FileManager.default.fileExists(atPath: "\(state)/holds/\(name)"), "\(told)")
  }
}

/// It notes nothing once it is killed, so its hold's time is of the ask, hours after the hold was made: the run between,
/// which finds no simulator yet, keeps the hold.
@Test func aSimulatorMadeLongAfterItsGateWasKilledIsDeletedThoughARunLookedBefore() throws {
  try besideTheStandIn { folder, state in
    let kills =
      #"rm "$state/clone-does"; echo "$4" >"$state/asked"; kill -KILL $PPID; exit 1"#
    try write(["rename-does": agesHolds, "clone-does": kills], in: state)
    let (end, text) = try runOfTrue(in: folder, state)
    #expect(end == .signaled(SIGKILL), "\(text)")
    let name = said(in: "\(state)/asked").trimmingCharacters(in: .newlines)
    #expect(name.hasPrefix("one-gate-repository-repository-"), "\(text)")
    let (between, before) = try runOfTrue(in: folder, state)
    #expect(between == .exited(0), "\(before)")

    try FileManager.default.moveItem(atPath: "\(state)/asked", toPath: "\(state)/devices/late")
    let (next, told) = try runOfTrue(in: folder, state)
    #expect(next == .exited(0), "\(told)")
    #expect(
      told.contains("simulator: deleted \(name), which is of a gate that has ended"),
      "\(told)")
    #expect(!FileManager.default.fileExists(atPath: "\(state)/devices/late"), "\(told)")
  }
}

/// Each look ages the hold here, as if the looks had taken hours.
@Test func aSimulatorThatNoRunLooksForAnyMoreIsSaidAsThat() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    // the first list is of the runtimes, when there is no hold yet
    let ages = #"[ "$3" = runtimes ] || "# + agesHolds
    try write(["clone-late": "", "clone-signals": "", "list-does": ages], in: state)
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(ran.holds == [], "\(ran.text)")
  let last = try #require(ran.text.split(separator: "\n").last)
  #expect(last.contains(" Left: the simulator one-gate-repository-repository-"), "\(last)")
  #expect(last.contains("and no run looks for it any more, as that was more than "), "\(last)")
  #expect(!last.contains("deletes it"), "\(last)")
}

/// None can come any more for the first, and one may for the second.
@Test func aHoldWhoseSimulatorNeverCameIsForgottenOnceItIsOld() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["holds/one-gate-a-b-1": "", "holds/one-gate-a-b-2": ""], in: state)
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: 0)],
      ofItemAtPath: "\(state)/holds/one-gate-a-b-1")
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.holds == ["one-gate-a-b-2"], "\(ran.text)")
}

/// Its own hold's file is gone by the first look after it was made, and the settled one is copied all the same.
@Test func aRunWhoseHoldsAreClearedCopiesTheSettledSimulatorAndKeepsIt() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["list-does": #"[ "$3" = runtimes ] || rm -f "$state"/holds/*"#], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.log.contains("simctl clone kept one-gate-repository-"), "\(ran.log)")
  #expect(!ran.log.contains("simctl create"), "\(ran.log)")
  #expect(!ran.log.contains("simctl delete kept"), "\(ran.log)")
  // the time of the hold is, as its file is open
  #expect(!ran.text.contains("is not set"), "\(ran.text)")
}

/// The settled one's, which has no hold of its own name.
@Test func aSimctlThatEndsWithNoAnswerInARunNoSignalEndedIsSaid() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { try write(["create-late": ""], in: $0) }
  #expect(ran.end == .exited(1), "\(ran.text)")
  let line =
    "simulator: may be left: the simulator \(settled) being made, if Apple's service still makes it: "
    + "simctl gave no answer when asked for it, it was not there when last looked for, and the first run on a "
    + "simulator on this Mac that finds it deletes it"
  #expect(ran.text.contains(line), "\(ran.text)")
}

/// The first run makes the one kept, waits until it is quiet, and copies it, deleting what a killed gate left half made;
/// a later run makes none and copies.
@Test func aSimulatorIsACopyOfTheSettledOneMadeOnce() throws {
  let first = try onTheStandIn(["true", "{udid}"]) { state in
    try write(["busy": "5", "devices/half": "\(settled) being made\n"], in: state)
  }
  #expect(first.end == .exited(0), "\(first.text)")
  let acts = first.log.split(separator: "\n").map {
    $0.split(separator: " ").dropFirst().first ?? $0
  }
  .filter { $0 != "list" && $0 != "simctl" }
  #expect(
    acts == ["shutdown", "delete", "create", "bootstatus"] + Array(repeating: "ps", count: 7)
      + ["shutdown", "rename", "clone", "bootstatus", "shutdown", "delete"], "\(first.log)")
  #expect(first.text.contains("quiet by then"))

  let later = try onTheStandIn(["true", "{udid}"], plant: plantASettled)
  #expect(later.end == .exited(0), "\(later.text)")
  #expect(later.log.contains("simctl clone kept one-gate-repository-"))
  #expect(!later.log.contains("simctl create"))
}

private func plantASettled(in state: String) throws {
  try write(["devices/kept": "\(settled)\n", "holds-settled/\(settled)": "today"], in: state)
}

/// The turn alone is waited for: a run that has it and finds the settled one's file held says so and ends.
@Test func aSettledSimulatorsFileHeldWhileTheRunHasTheTurnIsRefusedAtOnce() throws {
  try besideTheStandIn { folder, state in
    try plantASettled(in: state)
    let held = "\(state)/holds-settled/\(settled)"
    let holding = try takeTheLock(held)
    defer { close(holding) }
    // the test holds the file throughout, so a run that waited for it without end would not end with this refusal
    let (end, text) = try runOfTrue(in: folder, state)
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains("\(held) is held by another process, though this run has"),
      "\(text)")
    #expect(text.contains("lsof '\(held)' names the process"), "\(text)")
  }
}

/// What a person did on it would be in every copy.
@Test func aSettledSimulatorThatAnotherBootedIsMadeAgain() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["booted": "since"], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.text.contains(
      "is not as it was left: 1 of that name, the first Shutdown, available, last booted since, and by OneGate today"
    ))
  #expect(ran.log.contains("simctl delete kept"))
  #expect(ran.log.contains("simctl create \(settled) being made"))
}

@Test func aRunWhoseSettledSimulatorIsNotCopiedHasANewOneAndSaysSo() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["no-clone": ""], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.text.contains("is not copied, so it is tried once more: remained in Creating state"))
  #expect(ran.text.contains("this run has a new one, slow for its first minutes"))
  #expect(ran.log.contains("simctl create one-gate-repository-"))
  #expect(ran.log.contains("simctl delete kept"))
  #expect(ran.left.isEmpty)
  // simctl refused each, which is an answer
  #expect(!ran.text.contains("may be left"), "\(ran.text)")
}

/// `simctl bootstatus -b` once answered that a new one was up, which simctl then held as off: the work is given one
/// that simctl lists as booted, and the run is refused, naming what simctl listed.
@Test func aSimulatorBootstatusAnsweredForButListedOffIsNotGivenToTheWork() throws {
  // the stand-in's folder is the first of the PATH
  let work = "test -e \"${PATH%%:*}/on-$0\" || { echo given off; exit 9; }"
  let ran = try onTheStandIn(["sh", "-c", work, "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["boots-nothing": ""], in: state)
  }
  let said = /simctl bootstatus -b answered that id-[0-9]+ is up, and simctl lists it as Shutdown/
  #expect(ran.text.contains(said), "\(ran.text)")
  #expect(ran.text.contains("look at the end of ~/Library/Logs/CoreSimulator/"), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
  #expect(ran.end != .exited(0), "\(ran.text)")
  #expect(!ran.text.contains("given off"), "\(ran.text)")
}

/// One the work leaves off, or that went off in it, is said once the work has ended, as what failed in the work may be that.
@Test func aSimulatorTheWorkEndedWithOffIsSaid() throws {
  let ran = try onTheStandIn(["sh", "-c", "rm \"${PATH%%:*}/on-$0\"", "{udid}"])
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.text.contains(
      /simulator: one-gate-repository-repository-[0-9A-F]+ was Shutdown when the work ended/),
    "\(ran.text)")
}

/// Of another device or iOS too, which no later run may ask for.
@Test func aSimulatorLeftHalfMadeIsDeletedByTheNextRunOfAnyDevice() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["devices/half": "onegate-settled-iPad Air 18.4 being made\n"], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
}

/// After a signal only the cleanup's programs start: none that makes, copies or boots one.
@Test(arguments: ["list", "create", "rename", "clone"])
func nothingIsMadeOrBootedAfterASignal(at: String) throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { try write(["\(at)-signals": ""], in: $0) }
  let acts = ran.log.split(separator: "\n").map(String.init)
  let signalled = try #require(
    acts.firstIndex { $0.hasPrefix("simctl \(at == "list" ? "list devices" : at)") })
  let after = acts[(signalled + 1)...].filter { act in
    ["create", "clone", "bootstatus", "rename"].contains { act.hasPrefix("simctl \($0)") }
  }
  #expect(after.isEmpty, "\(ran.log)")
}

/// The run has its own by another try, of the same name, and deletes that one alone.
@Test func aSimulatorOfATryWithNoAnswerMadeAfterTheRunIsDeletedByTheNext() throws {
  try besideTheStandIn { folder, state in
    try plantASettled(in: state)
    try write(["clone-late": ""], in: state)
    let (end, text) = try runOfTrue(in: folder, state)
    #expect(end == .exited(0), "\(text)")
    let name = said(in: "\(state)/asked").trimmingCharacters(in: .newlines)
    #expect(text.contains("simulator: deleted \(name)"), "\(text)")
    let another = "another simulator \(name), if Apple's service still makes it: "
    #expect(text.contains("simulator: may be left: \(another)"), "\(text)")

    try FileManager.default.moveItem(atPath: "\(state)/asked", toPath: "\(state)/devices/late")
    let (next, told) = try runOfTrue(in: folder, state)
    #expect(next == .exited(0), "\(told)")
    #expect(!FileManager.default.fileExists(atPath: "\(state)/devices/late"), "\(told)")
    #expect(!FileManager.default.fileExists(atPath: "\(state)/holds/\(name)"), "\(told)")
  }
}

/// Of two tries with no answer, the second's simulator is there, or the first's.
@Test func aSignalAfterTwoTriesWithNoAnswerSaysThatAnotherSimulatorMayCome() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(
      ["clone-does": #"rm "$state/clone-does"; kill -KILL $$"#, "clone-signals": ""], in: state)
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
  let name = try #require(ran.holds.first, "\(ran.text)")
  let last = try #require(ran.text.split(separator: "\n").last)
  #expect(last.contains(" Deleted: the simulator \(name). "), "\(last)")
  let another = "another simulator \(name), if Apple's service still makes it: "
  #expect(last.contains(" Left: \(another)"), "\(last)")
}

/// The reader of a gate's lines that ends first (`| head`) leaves no simulator either.
@Test func aGateWhoseReaderIsGoneDeletesItsSimulator() throws {
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) { state in
    try plantASettled(in: state)
    // the gate starts once the reader is gone, and its first line is that its simulator is made
    let script = """
      {
        (trap '' PIPE; while echo x 2>/dev/null; do sleep 0.01; done)
        exec "$0" simulator "$1/holds" true '{udid}'
      } | true
      echo "${PIPESTATUS[0]}"
      """
    let (_, text) = try attemptInOneLog(
      ["bash", "-c", script, try besideTheTests("interrupted-gate"), state],
      environment: .ofThisProcess(adding: environment(of: state)))
    #expect(text.hasSuffix("\(128 + SIGPIPE)"), "\(text)")
    // its reader wanted no more
    #expect(!text.contains("gate: SIGPIPE, "), "\(text)")
    #expect(text.contains("gate: ended by SIGPIPE, exit status 141, "), "\(text)")
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: "\(state)/devices").sorted()
        == [".keep", "kept"])
    #expect(said(in: "\(state)/calls").contains("simctl delete id-"), "\(text)")
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
}

/// A question for a permission that waits on the Mac's screen may be what Apple's service stands still behind: what
/// hangs then names it, and one that was answered is none, nor is one whose tccd has ended.
@Test func aSimctlThatHangsNamesTheQuestionThatWaitsOnTheScreen() throws {
  func asked(_ id: String, _ program: String, by tccd: String = "1") -> String {
    "2026-12-22 12:18:59.298 Df tccd[\(tccd):a] [com.apple.TCC:access] AUTHREQ_PROMPTING: msgID=9.\(id), "
      + "service=kTCCServiceSystemPolicyRemovableVolumes, subject=Sub:{\(program)}Resp:{TCCDProcess: pid=7}, \n"
  }
  let answered =
    "2026-12-22 12:19:01.100 Df tccd[1:a] [com.apple.TCC:access] AUTHREQ_RESULT: msgID=9.1, authValue=2, \n"
  func said(of log: String) throws -> String {
    try onTheStandIn(["one-gate-a-b-1"], place: "deletes-simulator") {
      try write(
        [
          "devices/stuck": "one-gate-a-b-1\n", "delete-does": hangsOnce("delete"), "macos-log": log,
        ], in: $0)
    }.text
  }
  let waits = try said(
    of: asked("1", "com.example.first") + answered + asked("12", "com.example.runner"))
  #expect(
    waits.contains(
      "macOS asks on this Mac's screen, since 2026-12-22 12:18:59.298 whether com.example.runner may have "
        + "kTCCServiceSystemPolicyRemovableVolumes, and its log tells of no answer"), "\(waits)")
  #expect(waits.contains("launchctl kickstart -k "), "\(waits)")
  let unread = try onTheStandIn(["one-gate-a-b-1"], place: "deletes-simulator") {
    try write(
      ["devices/stuck": "one-gate-a-b-1\n", "delete-does": hangsOnce("delete")], in: $0)
    try FileManager.default.removeItem(atPath: "\($0)/macos-log")
  }.text
  #expect(unread.contains("is not known, as its log was not read: "), "\(unread)")
  let none = try said(
    of: asked("1", "com.example.first") + answered
      + asked("2", "com.example.gone", by: "2147483000"))
  #expect(
    none.contains("macOS's log tells of no question that waits on this Mac's screen"), "\(none)")
}

/// Two tccd run at once, the system's and the user's, and each counts for itself what it asks: a result of the one answers
/// no question of the other.
@Test func anotherTccdsResultOfTheSameNumberAnswersNoQuestion() throws {
  let ran = try onTheStandIn(["one-gate-a-b-1"], place: "deletes-simulator") {
    try write(
      [
        "devices/stuck": "one-gate-a-b-1\n", "delete-does": hangsOnce("delete"),
        "macos-log": questionThatWaits
          + "2026-12-22 12:19:01.100 Df tccd[2:a] [com.apple.TCC:access] AUTHREQ_RESULT: msgID=9.1, authValue=2, \n",
      ], in: $0)
  }
  #expect(
    ran.text.contains("whether com.example.runner may have kTCCServiceCamera, "), "\(ran.text)")
}

/// The same of one that hangs once a signal came, in the deletion that is the cleanup.
@Test func aSimctlThatHangsAfterASignalNamesTheQuestionToo() throws {
  let ran = try onTheStandIn(["one-gate-a-b-1"], place: "deletes-simulator") {
    try write(
      [
        "devices/stuck": "one-gate-a-b-1\n", "list-signals": "",
        "delete-does": hangsOnce("delete"), "macos-log": questionThatWaits,
      ], in: $0)
  }
  #expect(ran.text.contains("gate: SIGTERM, sent by process "), "\(ran.text)")
  #expect(
    ran.text.contains("whether com.example.runner may have kTCCServiceCamera, "), "\(ran.text)")
}

/// The log is read as the shutdown hangs, and a signal comes in that reading, which is the cleanup's and goes on: the
/// deletion that hangs next is told what was found.
@Test func aCleanupsReadingOfTheLogGoesOnAsASignalComesAndIsDoneOnce() throws {
  let ran = try onTheStandIn(["one-gate-a-b-1"], place: "deletes-simulator") {
    try write(
      [
        "devices/stuck": "one-gate-a-b-1\n", "shutdown-does": hangsOnce("shutdown"),
        "delete-does": hangsOnce("delete"), "log-signals": "", "macos-log": questionThatWaits,
      ], in: $0)
  }
  #expect(ran.text.contains("gate: SIGTERM, sent by process "), "\(ran.text)")
  #expect(
    ran.text.contains("whether com.example.runner may have kTCCServiceCamera, "), "\(ran.text)")
  #expect(!ran.text.contains("is not known, as its log was not read"), "\(ran.text)")
  #expect(ran.log.split(separator: "\n").count { $0.hasPrefix("log show ") } == 1, "\(ran.log)")
}

/// A signal ends the reading for a simctl of the work's that hung, so nothing was found: the cleanup's that hangs next has
/// the log read again.
@Test func aWorksReadingOfTheLogASignalCutOffIsDoneAgainForTheCleanup() throws {
  let ran = try onTheStandIn([], place: "asks-why-simctl-hangs") {
    try write(["log-signals": "", "macos-log": questionThatWaits], in: $0)
  }
  let lines = ran.text.split(separator: "\n")
  let works = try #require(lines.first { $0.hasPrefix("the work's: ") }, "\(ran.text)")
  #expect(works.contains("is not known, as its log was not read: "), "\(works)")
  let cleanups = try #require(lines.first { $0.hasPrefix("the cleanup's: ") }, "\(ran.text)")
  #expect(
    cleanups.contains("whether com.example.runner may have kTCCServiceCamera, "), "\(cleanups)")
  #expect(ran.log.split(separator: "\n").count { $0.hasPrefix("log show ") } == 2, "\(ran.log)")
}

/// The log of which more is printed than is read, by a program that ended by itself, would be so again: the next that hangs in
/// the cleanup is told what the one before was, and the log is not read for it.
@Test func aCleanupsReadingOfALogThatIsTooLongIsDoneOnceThoughASignalCame() throws {
  let ran = try onTheStandIn([], place: "asks-why-simctl-hangs") {
    try write(["log-signals": "", "log-is-too-long": ""], in: $0)
  }
  let lines = ran.text.split(separator: "\n")
  for whose in ["the cleanup's: ", "the next of the cleanup's: "] {
    let told = try #require(lines.first { $0.hasPrefix(whose) }, "\(ran.text)")
    #expect(
      told.contains("is not known, as its log was not read: it ended with exit status 0"),
      "\(told)")
  }
  #expect(ran.log.split(separator: "\n").count { $0.hasPrefix("log show ") } == 2, "\(ran.log)")
}

/// No signal ends a list of the deletion's that hangs, so it has a bound of its own, and the try after it deletes.
@Test func aListOfTheDeletionThatHangsIsEndedAtItsBound() throws {
  let ran = try onTheStandIn(["one-gate-a-b-1", "list=5", "act=60"], place: "deletes-simulator") {
    try write(["devices/stuck": "one-gate-a-b-1\n", "list-does": hangsOnce("list")], in: $0)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.text.contains("simctl list devices -j ended with \(End.pastItsBound(of: 5).whatHappened)"),
    "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
}

#if os(Linux)
  /// What the list started cannot be looked for then: that is said beside the bound it was given and why it hangs.
  @Test func aListThatHangsWithNoFileLeftToOpenIsToldAsEndedAtItsBound() throws {
    let ran = try onTheStandIn(
      ["one-gate-a-b-1", "list=1", "whole=1", "no-file-left"], place: "deletes-simulator"
    ) {
      try write(["devices/stuck": "one-gate-a-b-1\n", "list-does": hangsOnce("list")], in: $0)
    }
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      ran.text.contains(
        "simctl list devices -j ended with \(End.pastItsBound(of: 1).whatHappened). What the program "
      ),
      "\(ran.text)")
    #expect(
      ran.text.contains(" had started may still run, which is not known, as "), "\(ran.text)")
    #expect(ran.text.contains(": Apple's CoreSimulatorService"), "\(ran.text)")
  }
#endif

/// A service stuck over one simulator answers neither its shutdown nor its deletion: the gate does not hold the Mac's
/// turn for tries that each wait anew.
@Test func aDeletionThatIsNeverAnsweredIsGivenUpInSecondsAndSaid() throws {
  // no further try is begun after 2 s, which its shutdown and its deletion take by the second each is given
  let ran = try onTheStandIn(["one-gate-a-b-1", "whole=2"], place: "deletes-simulator") {
    try write(
      ["devices/stuck": "one-gate-a-b-1\n", "hangs-shutdown": "", "hangs-delete": ""], in: $0)
  }
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains("simulator: try 1 of 6 to delete one-gate-a-b-1 failed: "), "\(ran.text)")
  #expect(ran.text.contains("no further try is made, as 1 took "), "\(ran.text)")
  // its shutdown hangs and its deletion, for one cause, which macOS's log since the Mac's start is read for once
  #expect(ran.log.split(separator: "\n").count { $0.hasPrefix("log show --last boot ") } == 1)
  #expect(
    ran.text.contains("simulator: reads macOS's log for a question that waits"), "\(ran.text)")
  #expect(ran.left == ["one-gate-a-b-1\n"])
  // one was ended at its own bound, and not by itself, and none was asked for again: on a busy machine the second may be
  // over before the stand-in has noted that it was asked
  #expect(ran.text.contains("ended with \(End.pastItsBound(of: 1).whatHappened)"), "\(ran.text)")
  let calls = ran.log.split(separator: "\n")
  for act in ["shutdown", "delete"] {
    #expect(calls.count { $0 == "simctl \(act) stuck" } <= 1, "\(ran.log)")
  }
  // the log is read as soon as an act was stopped at its bound, so before the deletion only if the shutdown was
  if let deletion = calls.firstIndex(of: "simctl delete stuck") {
    #expect(calls[..<deletion].contains { $0.hasPrefix("log show ") }, "\(ran.log)")
  }
}

/// The deletion takes longer than the second another test gives it, as on a busy machine, and has the time it needs.
@Test func aSimulatorWhoseShutdownIsNeverAnsweredIsDeletedAllTheSame() throws {
  let ran = try onTheStandIn(["one-gate-a-b-1", "act=5"], place: "deletes-simulator") {
    try write(
      ["devices/stuck": "one-gate-a-b-1\n", "hangs-shutdown": "", "delete-does": "sleep 1.5"],
      in: $0)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
}

/// One of a gate that is gone is deleted by its name; one a running gate holds, and one with no hold, are not OneGate's
/// to delete, and one that cannot be deleted is said and hinders no other.
@Test func onlyASimulatorWhoseGateIsGoneIsDeletedByTheNext() throws {
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) { state in
    try write(
      [
        "devices/gone": "one-gate-a-b-2\n", "holds/one-gate-a-b-2": "",
        "devices/stuck": "one-gate-a-b-1\n", "holds/one-gate-a-b-1": "", "stuck-stuck": "",
        "devices/ours": "one-gate-polish-2026-11-29\n",
      ], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.text.contains("simulator: deleted one-gate-a-b-2, which is of a gate that has ended"))
  #expect(
    ran.text.contains(
      "the simulator one-gate-a-b-1 is left, for the next run on one to delete: stuck"))
  #expect(ran.left.sorted() == ["one-gate-a-b-1\n", "one-gate-polish-2026-11-29\n"])
}

/// Where the hold of a killed gate cannot be opened, here as a folder stands in its place, whether one holds it is not
/// known, so its simulator stays, and that is said with the path.
@Test func aHoldThatCannotBeOpenedIsSaidAndHindersNoRun() throws {
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) { state in
    try write(
      ["devices/other": "one-gate-a-b-5\n", "holds/one-gate-a-b-5/x": ""], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.text.contains(#/simulator: \/.*\/holds\/one-gate-a-b-5, by which .* Is a directory/#),
    "\(ran.text)")
  #expect(ran.left == ["one-gate-a-b-5\n"])
}

@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user"))
func aFolderOfHoldsThatCannotBeReadIsSaidAndHindersNoRun() throws {
  let ran = try onTheStandIn([
    "sh", "-c", "chmod 0700 \"${PATH%%:*}/holds\"; echo worked", "{udid}",
  ]) { state in
    // the making of one looks through the folder, of which the stand-in says that it is the simulator's
    try plantASettled(in: state)
    // a run may make its own hold in it still
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o300], ofItemAtPath: "\(state)/holds")
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.text.contains(#/simulator: \/.*\/holds, by which .* Permission denied/#), "\(ran.text)")
}

/// `onegate` and the program that takes its place run on one machine, and what a killed run of either left goes by its
/// file and not by how its name begins.
@Test(arguments: ["onegate-a-b-4", "one-gate-a-b-4"])
func aSimulatorThatEitherProgramLeftIsDeletedByTheNextRun(name: String) throws {
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) { state in
    try write(["devices/gone": "\(name)\n", "holds/\(name)": ""], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.text.contains("simulator: deleted \(name), which is of a gate that has ended"),
    "\(ran.text)")
  #expect(ran.left == [])
  #expect(ran.holds == [])
}

@Test func aSimulatorARunningGateHoldsIsKept() throws {
  var held: Int32 = -1
  defer { close(held) }
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) { state in
    try write(["devices/other": "one-gate-a-b-3\n"], in: state)
    held = try takeTheLock("\(state)/holds/one-gate-a-b-3")
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.left == ["one-gate-a-b-3\n"])
}

// MARK: One at a time

private let waits =
  "one-gate: waiting for this Mac's turn for an iOS simulator ("

/// Holds the turn of the stand-in's simulators, as another run would, until the descriptor it answers is closed.
private func turnHeld(in state: String) throws -> Int32 {
  try takeTheLock("\(state)/holds-turn/one simulator.lock")
}

/// The second is started while the first's simulator is on, and the first ends once the second waits, or has booted one
/// beside it. The settled one is gone by then, so the second boots two, one after the other.
@Test(
  arguments: [
    ("exit 0", .exited(0)), ("exit 7", .exited(7)), ("kill -KILL $PPID", .signaled(SIGKILL)),
  ] as [(String, End)])
func twoRunsAtOnceNeverHaveTwoSimulatorsOn(first: String, end: End) throws {
  try besideTheStandIn { folder, state in
    try plantASettled(in: state)
    let gate = [try besideTheTests("interrupted-gate"), "simulator", "\(state)/holds"]
    let work = """
      state=${PATH%%:*}
      rm "$state/devices/kept"
      : >"$state/first-works"
      tries=0
      until [ -e "$state/two" ] || grep -qsF "$1" "$state/second"; do
        [ $((tries += 1)) -lt 18000 ] || exit 9
        sleep 0.05
      done
      \(first)
      """
    let one = try Running(
      gate + ["sh", "-c", work, "{udid}", waits], in: folder,
      environment: .ofThisProcess(adding: environment(of: state)),
      output: .file("\(state)/first"), errors: .file("\(state)/first"))
    try wait { FileManager.default.fileExists(atPath: "\(state)/first-works") }
    let other = try Running(
      gate + ["sh", "-c", "echo worked", "{udid}"], in: folder,
      environment: .ofThisProcess(adding: environment(of: state)), output: .file("\(state)/second"),
      errors: .file("\(state)/second"))
    #expect(try one.wait() == end, "\(said(in: "\(state)/first"))")
    #expect(try other.wait() == .exited(0), "\(said(in: "\(state)/second"))")
    #expect(said(in: "\(state)/two") == "")
    let second = said(in: "\(state)/second")
    #expect(
      second.contains("\(waits)\(state)/holds-turn/one simulator.lock): held since "), "\(second)")
    // the first, by where it is and by what it does as the second waits; its command begins with paths, at which it may
    // be cut
    #expect(
      second.contains(
        #/, by [^\n]* in \/[^\n]*, process [0-9]+[^\n]* it has been in the program sh -c [^\n]*\. A bound/#
      ),
      "\(second)")
    #expect(second.contains(/one-gate: waited \d+s for this Mac's turn/), "\(second)")
    #expect(second.split(separator: "\n").contains("worked"), "\(second)")
    #expect(said(in: "\(state)/calls").contains("simctl create \(settled) being made"))
  }
}

/// The next would else boot its own beside one that is still on. How the work ended is told where the simulator is left, as
/// the end of the command is then its own.
@Test(
  arguments: [
    ("exit 0", .exited(0), nil), ("exit 7", .exited(7), nil),
    (#": >"${PATH%%:*}/stuck-$0""#, .exited(1), 0),
    (#": >"${PATH%%:*}/stuck-$0"; exit 7"#, .exited(1), 7),
  ] as [(String, End, Int?)])
func theTurnIsHeldUntilTheSimulatorIsDeletedOrCouldNotBe(work: String, end: End, itsOwn: Int?)
  throws
{
  try besideTheStandIn { folder, state in
    try plantASettled(in: state)
    let (ended, text) = try attemptInOneLog(
      [
        try besideTheTests("interrupted-gate"), "simulator", "\(state)/holds", "sh", "-c", work,
        "{udid}",
      ], in: folder, environment: .ofThisProcess(adding: environment(of: state)))
    #expect(ended == end, "\(text)")
    if let itsOwn {
      #expect(
        text.contains(
          " had ended with exit status \(itsOwn) before this: the work on the simulator had ended, and no error of it is "
            + "this: the simulator one-gate-repository-repository-"), "\(text)")
    }
    #expect(said(in: "\(state)/calls").contains("simctl delete "), "\(text)")
    #expect(said(in: "\(state)/turn-free") == "")
  }
}

@Test func aSignalEndsOneThatWaitsForItsTurnAtOnceAndItLeavesNothing() throws {
  try besideTheStandIn { folder, state in
    let turn = try turnHeld(in: state)
    defer { close(turn) }
    let script = """
      "$1" simulator "$2/holds" touch "$2/worked" "{udid}" >"$2/said" 2>&1 &
      pid=$!
      until grep -qsF "$3" "$2/said" || ! kill -0 $pid 2>/dev/null; do sleep 0.05; done
      kill -TERM $pid
      wait $pid
      """
    let (end, text) = try attemptInOneLog(
      ["bash", "-c", script, "bash", try besideTheTests("interrupted-gate"), state, waits],
      in: folder, environment: .ofThisProcess(adding: environment(of: state)),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    let all = said(in: "\(state)/said")
    #expect(end == .exited(128 + SIGTERM), "\(text)\n\(all)")
    #expect(all.contains(" s into the wait for this Mac's turn for an iOS simulator"), "\(all)")
    #expect(all.contains("gate: ended by SIGTERM, exit status 143, "), "\(all)")
    #expect(all.contains(" Left: nothing it knows of."), "\(all)")
    #expect(!FileManager.default.fileExists(atPath: "\(state)/worked"), "\(all)")
    let calls = said(in: "\(state)/calls")
    #expect(!calls.contains(/simctl (?:create|clone|bootstatus)/), "\(calls)")
    #expect(try FileManager.default.contentsOfDirectory(atPath: "\(state)/devices") == [".keep"])
  }
}

/// By a stand-in's simulators, as a Mac's own test of `inOneTurnForSimulators` cannot tell who else had the turn between.
@Test func twoSimulatorsOfOneTurnAreMadeOneAfterTheOtherAndTheTurnIsHeldBetweenThem() throws {
  try besideTheStandIn { folder, state in
    try plantASettled(in: state)
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "two-simulators-of-one-turn", "\(state)/holds"],
      in: folder, environment: .ofThisProcess(adding: environment(of: state)),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(0), "\(text)")
    #expect(text.contains("held between them: true"), "\(text)")
    #expect(said(in: "\(state)/two") == "")
    #expect(said(in: "\(state)/turn-free") == "")
    let calls = said(in: "\(state)/calls").split(separator: "\n")
    #expect(calls.count { $0.hasPrefix("simctl clone ") } == 2, "\(calls)")
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: "\(state)/devices").sorted()
        == [".keep", "kept"])
  }
}

private let inWorkThatHasOne = "this runs in work that has the simulator id-"

/// It would wait for itself.
@Test func aProgramOnASimulatorThatAsksForAnotherIsRefusedAtOnce() throws {
  let nested = #""$0" simulator "${PATH%%:*}/holds" echo worked "$1""#
  let ran = try onTheStandIn(
    ["sh", "-c", nested, try besideTheTests("interrupted-gate"), "{udid}"],
    stoppingAfter: .seconds(secondsUntilATestGivesUp))
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(ran.text.contains(inWorkThatHasOne), "\(ran.text)")
  #expect(ran.text.contains("use the one the work was given, whose id {udid} "), "\(ran.text)")
  #expect(!ran.text.split(separator: "\n").contains("worked"), "\(ran.text)")
  #expect(!ran.text.contains(waits), "\(ran.text)")
}

/// A repository of one step on a simulator, which runs the script with the simulator's id as its first word.
private func stepOnASimulator(
  _ script: String, _ more: String = "", device: String = "iPhone 17 Pro"
) -> [String: String] {
  [
    "a": "a", ".gitignore": "state/\n",
    "one-gate.json": """
    {"systems": ["macOS"], "parts": [{"part": "p", "steps": [{"step": "screens", "simulator": "\(device)",
      \(more)"run": ["sh", "-c", \(quotedInJSON(script)), "sh", "{udid}"], "reads": ["a"], "fix": "mend it"}]}]}
    """,
  ]
}

@Test func aStepOnASimulatorIsRunWithTheSimulatorsIdFilledIn() throws {
  let script = "echo \"$1 $A\" >seen"
  var files = stepOnASimulator(script, #""environment": {"A": "{udid}"}, "#)
  files[".gitignore"] = "state/\nseen\n"
  try besideTheStandIn(files: files) { folder, state in
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "steps-on-simulators", "\(state)/holds"], in: folder,
      environment: .ofThisProcess(adding: environment(of: state)),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(0), "\(text)")
    let seen = try String(contentsOfFile: "\(folder)/seen", encoding: .utf8)
    #expect(seen.wholeMatch(of: /id-(\d+) id-\1\n/) != nil, "\(seen)\(text)")
  }
}

/// The build, the listing of its tests and their run are each given the entry's variables. What the run left is asked of
/// the stand-in of xcrun, which holds no record, so the step does not pass.
@Test func everyXcodebuildOfAStepOnASimulatorIsGivenItsIdInTheVariables() throws {
  let gate = """
    {"systems": ["macOS"], "parts": [{"part": "p", "steps": [{"step": "screens", "simulator": "iPhone 17 Pro",
      "environment": {"A": "{udid}"}, "reads": ["a"], "fix": "mend it", "xcodebuild-test": {
        "project": "Kite.xcodeproj", "scheme": "Kite", "destination": "id={udid}", "derived-data": "dd"}}]}]}
    """
  let xcodebuild = """
    #!/bin/sh
    for word; do
      case $word in
        id=*) of=${word#id=} ;;
        build-for-testing | -enumerate-tests | -resultBundlePath) does=$word ;;
        *.json)
          echo '{"errors": [], "values": [{"enabledTests": [{"identifier": "KiteTests/flies()"}], "disabledTests": []}]}' >"$word" ;;
      esac
    done
    echo "$does $of $A" >>"${0%/*}/given"
    """
  try besideTheStandIn(files: ["a": "a", ".gitignore": "state/\ndd/\n", "one-gate.json": gate]) {
    folder, state in
    try write(["xcodebuild": xcodebuild], in: state)
    try makeExecutable("\(state)/xcodebuild")
    let (_, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "steps-on-simulators", "\(state)/holds"], in: folder,
      environment: .ofThisProcess(adding: environment(of: state)),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    let given = try String(contentsOfFile: "\(state)/given", encoding: .utf8)
    #expect(
      given.wholeMatch(
        of: /build-for-testing (id-\d+) \1\n-enumerate-tests \1 \1\n-resultBundlePath \1 \1\n/)
        != nil, "\(given)\(text)")
  }
}

@Test func aStepOnASimulatorWhoseScriptAsksForAnotherIsRefusedAtOnce() throws {
  let gate = try besideTheTests("interrupted-gate")
  let script = "\"\(gate)\" simulator \"${PATH%%:*}/holds\" echo worked \"$1\""
  try besideTheStandIn(files: stepOnASimulator(script)) { folder, state in
    let (end, text) = try attemptInOneLog(
      [gate, "steps-on-simulators", "\(state)/holds"], in: folder,
      environment: .ofThisProcess(adding: environment(of: state)),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains(inWorkThatHasOne), "\(text)")
    #expect(!text.contains(waits), "\(text)")
  }
}

@Test func aDeviceTheMacHasNotIsRefusedBeforeTheWaitForATurn() throws {
  try besideTheStandIn(files: stepOnASimulator("echo \"ran on $1\"", device: "iPhone 9")) {
    folder, state in
    let turn = try turnHeld(in: state)
    defer { close(turn) }
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "steps-on-simulators", "\(state)/holds"], in: folder,
      environment: .ofThisProcess(adding: environment(of: state)),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(1), "\(text)")
    #expect(text.contains("no simulator iPhone 9 runs on iOS 27.2"), "\(text)")
    #expect(!text.contains(waits), "\(text)")
  }
}

/// The line of the step tells the wait from the work, too. By the clock of the step's bounds a minute goes by while the turn is held, and none while its program runs, however long
/// the machine takes to start that.
@Test func theWaitForASimulatorIsNotTakenFromTheStepsBounds() throws {
  let files = stepOnASimulator(
    "echo \"ran on $1\"", #""stops-after": 2, "stops-when-silent": 2, "says": "ran on ", "#)
  try besideTheStandIn(files: files) { folder, state in
    let turn = try turnHeld(in: state)
    let output = "\(state)/said"
    let gate = try Running(
      [
        try besideTheTests("interrupted-gate"), "steps-on-simulators-a-minute-later",
        "\(state)/holds", "\(state)/a-minute-later",
      ],
      in: folder, environment: .ofThisProcess(adding: environment(of: state)),
      output: .file(output), errors: .file(output))
    do {
      defer { close(turn) }
      try wait { said(in: output).contains(waits) }
      try write(["a-minute-later": ""], in: state)
    }
    #expect(try gate.wait() == .exited(0), "\(said(in: output))")
    #expect(said(in: output).contains("ran on id-"), "\(said(in: output))")
    // that minute was the turn's, and the step's work took none of the clock's time
    #expect(
      said(in: output).contains(
        "p: screens passed (0s, after a wait of 60s for this Mac's turn for an iOS simulator)"),
      "\(said(in: output))")
  }
}

/// So an agent's one-gate test waits for no run that gives way and itself waits for a simulator.
@Test func aRunThatGivesWayDoesSoWhileItWaitsForASimulator() throws {
  let name = "test-\(UUID().uuidString)"
  defer { removeTheLock(ofTheGate: name) }
  try besideTheStandIn(files: stepOnASimulator("echo \"ran on $1\"")) { folder, state in
    let turn = try turnHeld(in: state)
    defer { close(turn) }
    let output = "\(state)/said"
    let givingWay = try Running(
      [try besideTheTests("interrupted-gate"), "steps-on-simulators", "\(state)/holds", name],
      in: folder, environment: .ofThisProcess(adding: environment(of: state)),
      output: .file(output), errors: .file(output))
    try wait { said(in: output).contains(waits) }
    // bounded, as the run that gives way would wait for as long as the turn is held here
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "holds-lock", name, "\(state)/ready"],
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(0), "\(text)")
    #expect(
      try givingWay.wait(stoppingAfter: .seconds(secondsUntilATestGivesUp)) == .exited(143),
      "\(said(in: output))")
    #expect(
      said(in: output).contains(
        "another run waits for the lock of the gate \(name), so this one gives way and ends"))
  }
}
