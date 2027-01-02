// The counts a step's pass is of, and the hash of the sources they speak for. This file and Version.swift are left out of
// that hash, and hold nothing else.
//
// A change of any other file of this target, of what Package.swift says of how it is built, or of the version of a package
// it is built of is refused by the test `aChangeOfWhatRunsAStepIsCountedOrSaidToBeNone`, which names the commands that show
// it, until one of two things is done here:
// - Where a step that passed before could fail now, or is run otherwise, its count is raised by one, with what is stricter
//   now in place of the words that stand there, and the digits of those words' SHA-256 that their test prints:
//   `everyStep` for what each step goes through, whatever it runs (its environment, its simulator, the program it is
//   `"under"`, how a program is started, bounded and ended, how its entry is read, the form of the records), and a kind's
//   own for what is done of that kind (its words, and how what it printed or wrote is judged), or each one's where several
//   share it, as Detekt's. Then the hash is written anew too, with its sentence. Every pass of those steps is void with it,
//   and of each that rests on one of them (`kinds(of:)` in DescribedParts.swift).
// - Where no step that passed before could fail now and none is run otherwise, as for a refusal's words, the hash alone is
//   written anew, with the sentence that says so of the change (`whyNoOtherCountIsRaised`).
//
// What of a step's surroundings is not in this target, so that no test asks for a count when it changes: how the container
// of a whole run gets its files, its user, its devices and its place among the machine's cgroups, and which units a booted
// one leaves out (`Inside`, `started`, `standingOfAContainer` and `unitsOfAMachine` in Sources/OneGate/Container.swift),
// and the packages of a package-lock.json that the standard installs before the first step (`npmInstall` in
// PinnedTool.swift and `installPackagesOfTheLocks` in TypeScript.swift there). Whoever changes one of them so that a step
// that passed before could fail, or runs otherwise, raises `everyStep`, as a step of any kind may see it.
//
// A count left as it was by mistake is met by the next `one-gate test --all` that runs, whose own pass is of one version
// alone. A new version starts none: one-gate due leaves a commit of main that has a run's end noted, one of a machine of
// one's own or of GitHub's, whatever version ran it, so the next comes once main moves or somebody starts it.

package let countsOfSteps = CountsOfSteps(
  everyStep: StepCount(
    6,
    "a program that one-gate simulator runs, as a step's own or one that its words start, is ended where it prints "
      + "nothing for secondsOfSilenceOnASimulator, where it had the hour of any program: a step that ran it may fail now",
    sha256: "4cbf0e26"),
  ofItsKind: {
    switch $0 {
    case .run:
      StepCount(
        3,
        "an xcodebuild of its words that runs tests and is not given -test-timeouts-enabled YES is refused as the file "
          + "is read",
        sha256: "f58e7c41")
    case .swiftTest:
      StepCount(
        8,
        "a swift-test held to the silence of its tests has the run's temporary folder as every program of a step has it, "
          + "with the variable of the system's folders on macOS, where it had a folder of its call's own by TMPDIR: its "
          + "tests are answered with the run's folders, and what they leave in TMPDIR is said of",
        sha256: "bc5ae188")
    case .xcodebuildTest:
      StepCount(
        8,
        "the run of a scheme's tests is given -test-timeouts-enabled YES, so a test that runs past xcodebuild's allowance "
          + "for one test fails, where it passed as long as the run was within its bound",
        sha256: "abb2077a")
    case .gradleTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .nodeTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .detekt:
      StepCount(
        2,
        "detekt runs with every rule on but what OneGate's configuration says off with its reason (--all-rules), and each "
          + "rule the pinned detekt ships is stated there, so a step that passed before may fail now by a rule that was off "
          + "by detekt's default",
        sha256: "c479c96b")
    case .gradleDetekt:
      StepCount(
        2,
        "a detekt task runs with every rule on but what OneGate's configuration says off with its reason (allRules held "
          + "true), and each rule the pinned detekt ships is stated there, so a step that passed before may fail now by a "
          + "rule that was off by detekt's default",
        sha256: "de67cc0b")
    case .refuseLines: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    }
  })

/// The SHA-256 of what `countsOfSteps` speaks for, as the test that holds it prints it.
package let hashOfWhatRunsAStep = "70219f4c6d76e6f0c908a12ddb90eb1ab18cd51efda261e31f15123491ee9637"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "70219f4c: "
  + "what an entry of a description reads, and whether it reads its sources, is open to the package, as the reviews divide the "
  + "files of a range among the systems by it: no step is described, run or judged otherwise, so none that passed before could "
  + "fail now; and since the hash before that, "
  + "afb98594: "
  + "an \"xcodebuild-test\" tells TimeOfAStep how many tests it ran, the skipped among them, after its last refusal, where it "
  + "told it before the reports of crashes were read, so that a step refused for a crash of what it built after every test passed "
  + "keeps no count with its times, as a step whose tests failed keeps none: every step that passed runs and is judged as before, "
  + "and no step that passed before could fail now nor runs otherwise; and since the hash before that, "
  + "a33849b8: "
  + "the run of an \"xcodebuild-test\"'s tests is given -test-timeouts-enabled YES, as a \"run\"'s xcodebuild is asked to "
  + "give, so a test past xcodebuild's allowance fails where it passed, which raises the count of \"xcodebuild-test\" alone, "
  + "as no other kind's words are changed: the build and the listing are started as before; and since the hash before that, "
  + "16814a3b: "
  + "attemptTellingItsEnd takes endingWhatItLeft, by which what a program left in its group is ended before its end is told. It is "
  + "false where it is not given, and then the program is started and waited for as before; the function is called for the "
  + "reviewer of a review alone, by one-gate review, and by no step, so no step that passed before could fail now nor runs "
  + "otherwise; and since the hash before that, "
  + "e2ada76d: "
  + "a swift-test held to the silence of its tests is given no temporary folder of its call's own: it has the run's, by "
  + "TMPDIR and, on macOS, the variable of the system's folders, unless its entry names a TMPDIR, and each product's stream "
  + "is read in the folder TMPDIR names, where a folder of SwiftPM's that stood there before is passed over; the step is "
  + "run otherwise, which raises the count of \"swift-test\" alone, as no other kind's step reads a stream or was given a "
  + "folder of its own; and since the hash before that, "
  + "ed144064: "
  + "a \"swift-test\" that attemptInOneLog ends by the silence of its tests or by a record of their stream that was not read "
  + "tells the warnings its tests recorded, or that there was none, as any other end of the step does: what the program "
  + "printed is given to tellingWarningsOf before the refusal, as nothing of it comes back to the entry then, and the "
  + "refusal ends with the entry's \"fix\", as each refusal of the step's own does. What is said of such an end changes "
  + "alone, as no program is started and nothing is read or judged otherwise, so no step that passed before could fail now "
  + "nor runs otherwise; and since the hash before that, "
  + "a13ca32e: "
  + "TestsUnderWay.read counts a record that begins as one does and is neither whole nor the beginning of one too long to be "
  + "held as torn, so as not read, whatever kinds it holds, where by their kinds alone it passed over one that a process ended "
  + "within before its payload's kind, with another's whole record after it on the same line, took one of a case's start cut "
  + "within it, with the beginning of another's after it, as the case's beginning, and passed over one cut before its payload's "
  + "kind as a line of no record; whether a record is whole is asked of EventStreamOfARun.isOneWholeRecord, which "
  + "LineOfTheStream keeps for the reader after the run, and what is said of such an end names a torn record. Such a record is "
  + "the last a process wrote, and without its newline it is not given out to the read while the run goes on, as 2d4e3e27 "
  + "below says, and every record Swift Testing writes of the version asked for is whole, so no step that passed before could "
  + "fail now nor runs otherwise; and since the hash before that, "
  + "26013651: "
  + "detekt's configuration gives ElseCaseInsteadOfExhaustiveWhen ignoredSubjectTypes: "
  + "['kotlinx.serialization.descriptors.SerialKind'], a sealed class, which kotlinx.serialization ships, so that a `when` "
  + "over it with an `else` case is no longer refused: code generated or shipped as source is compiled against whichever "
  + "version of the library its user has, and a `when` made exhaustive over one stops compiling once the library adds a "
  + "subtype. The rule stays on and finds less by this alone, nothing else is judged otherwise, and detekt and a detekt task "
  + "of Gradle are started by the same words, so no step that passed before could fail now nor runs otherwise; and since the "
  + "hash before that, "
  + "3b020421: "
  + "each runner of tests, a \"swift-test\", a \"gradle-test\", a \"node-test\" and an \"xcodebuild-test\", tells "
  + "TimeOfAStep how many tests it ran, the skipped among them, where it says so itself, after its last refusal; "
  + "RunTimes.Step keeps the count with the step's times and one-gate times says it, where a step that failed before it "
  + "counted keeps none. The numbers are those the runner counted already, so no program is started, nothing is read or "
  + "judged otherwise, and no step that passed before could fail now nor runs otherwise; and since the hash before that, "
  + "fc8328b5: "
  + "the comment of keysByLine says how the lines of a text are counted, where it named a function that is gone, so nothing "
  + "is judged otherwise; and since the hash before that, "
  + "5e8aa3e7: "
  + "a record of Swift Testing's event stream too long to be held, of a case's start, is given out as its beginning by the "
  + "follower and taken as the case's beginning by TestsUnderWay.read, which decodes no record of a case, where the step was "
  + "ended on every record too long to be held: OneGate's own step \"unit\" holds a case whose argument is of 3.5 MB, in "
  + "CrashLogTests, so that rule ended it at every run. A step that passed before met no such record, as it was ended on it, "
  + "and the records of the other kinds, which need their whole, end the step as they did; nothing else is judged otherwise, "
  + "so no step that passed before could fail now nor runs otherwise; and since the hash before that, "
  + "63b80d99: "
  + "a swift-test held to the silence of its tests is given the temporary folder `tmp` of its call's own again, by TMPDIR, "
  + "and each product's stream is read there, where the count before this one was raised for a mend that gave it the run's "
  + "temporary folder as every program of a step has it and read each stream where SwiftPM keeps it in that folder: that "
  + "did not hold on macOS, where the stream of each product was not found and a test that hung was not ended by the "
  + "silence, so the mend is taken back whole; the step is run otherwise, which raises the count of \"swift-test\" alone, "
  + "as no other kind's step reads a stream, and no other is started otherwise; and since the hash before that, "
  + "a4947037: "
  + "the refusal of a \"swift-test\" whose \"stops-when-silent\" is not under its \"stops-after\" of 1 s, and what a step of that "
  + "kind without the key is told, name a value that OneGate takes where each named one it refuses, 0 under 1 s and 120 under "
  + "2 s: words alone, so nothing is judged otherwise; and since the hash before that, "
  + "6dd4b782: "
  + "a swift-test is ended where a record of Swift Testing's event stream too long to be held was passed over as the run "
  + "went on, from the first record of a test on, and such a record is passed over wherever its end comes and counted once, "
  + "which raises the count of \"swift-test\" alone, as no other kind's step reads a stream; and since the hash before that, "
  + "2d4e3e27: "
  + "TestsUnderWay.read counts a record that tells of a test and is torn, with the beginning of another's after it on the "
  + "same line, or cut within its kind, as not read where it passed it over unread, so that the step is ended as for one not "
  + "of the event's form; a torn record is the last a process wrote, and without its newline it is not given out to the read "
  + "while the run goes on, so no step that passed before fails now nor runs otherwise; and since the hash before that, "
  + "5ded4b13: "
  + "the doc comment of wait(for:at:upTo:) says what is given to it, a standard stream or the pipe a program prints "
  + "into, where it said a standard stream alone, so nothing is judged otherwise; and since the hash before that, "
  + "575e63f7: "
  + "the wait for what a program prints at a descriptor past what select knows, which poll makes, refuses a descriptor "
  + "that is none by EBADF where it answered .ready, as poll tells of it by POLLNVAL and counts it as one; the program "
  + "holds that descriptor open for as long as it waits at it, so no step that passed before fails now nor runs otherwise; "
  + "and since the hash before that, "
  + "2a6b8edc: "
  + "what a program prints into a pipe with a name is waited for by select on both systems and no longer by poll, as on "
  + "macOS poll slept its whole bound of 100 ms though bytes stood in the pipe, so a reader ahead of its program came at 8 KB "
  + "for each 100 ms; a descriptor of 1024 or more, which select knows not, is waited for by poll still. The same bytes are "
  + "read and judged as before, and only the commands read a program's output through that wait (a step reads its output "
  + "from its file), so no step that passed before fails now nor runs otherwise; and since the hash before that, "
  + "OneGate's detekt, its version and detekt's configuration are names the targets share, which the test that holds the "
  + "configuration to the rules the pinned detekt ships reads from the target of the step \"acceptance\", and the jar is "
  + "named where it is kept in detekt(reading:…)'s words and fetched as detekt's program starts "
  + "(writeStandardFiles(namedIn:)) rather than as its words are made, so that no test of the step \"unit\" fetches it: a "
  + "step fetches the same jar before the same program starts and is refused in the same words where the fetch fails, so "
  + "no step that passed before fails now nor runs otherwise; and since the hash before that, "
  + "detekt and a detekt task of Gradle run with every rule on but what OneGate's configuration says off with its reason, "
  + "and each rule the pinned detekt ships is stated in it, which raises the counts of \"detekt\" and \"gradle-detekt\" "
  + "alone, as no step of another kind runs detekt; and since the hash before that, "
  + "an entry of the kind \"swift-test\" with no \"stops-when-silent\" is no longer refused as the file is read, as 0.58.0, "
  + "installed, refuses the key on a \"swift-test\", so no description could pass from one version to the other: this version "
  + "takes the key and its absence, a step with it runs as before, and one without it, which no version with the silence "
  + "passed, runs as under 0.58.0, bounded by \"stops-after\" alone, and says what to write as it begins and once more where it "
  + "came to that bound, so no step that passed before fails now nor runs otherwise; the next version refuses the entry "
  + "without it, as plans/one-gate-binary.md says; and since the hash before that, "
  + "a \"swift-test\" is ended where no test, or case of one, began or ended for \"stops-when-silent\" seconds in Swift "
  + "Testing's event stream, read as the run goes on from the first record of a test on, and an entry of that kind without "
  + "the key is refused as the file is read, which raises that kind's count alone, as no other kind's step reads a stream; "
  + "and since the hash before that, "
  + "the descriptors that a removal of a folder holds are closed by the end of what holds them, where a line closed "
  + "each, at the same places, so the same is removed and left; and since the hash before that, "
  + "a comment tells which check holds that no array is made where a file is opened, so nothing is judged otherwise; "
  + "and since the hash before that, "
  + "the files that hold what a program of one-gate simulator prints have other names within their own folder, which "
  + "no one is told, so nothing is judged otherwise; and since the hash before that, "
  + "the silence of a program goes by one word in the code, and no caller gives a bound to a program of one-gate "
  + "simulator, which goes by the one it had, so nothing is judged otherwise; and since the hash before that, "
  + "the refusal of an output of one-gate simulator that cannot be passed on names the program and the stream, where "
  + "the run was refused as before; and since the hash before that, "
  + "those in line for a simulator are told of a later line by the clock of the bounds, which is the system's but in "
  + "a test, so what is told, and when, is as it was; and since the hash before that, "
  + "the look for keys carries on whether it stands within a colour, passes over a number of it however long, and tells of "
  + "a private key whose body begins at the end of what is held, so a key is masked that was printed, which changes the "
  + "words of a refusal alone; and since the hash before that, "
  + "an escape before the `[` of a colour is told by its bytes, and by its end where the rest is held no longer, so a key "
  + "behind it is masked that was printed, which changes what is told alone; and since the hash before that, "
  + "a \"refuse-lines\" judges its files piece by piece and refuses one with a line longer than mostBytesOfALine, which the "
  + "standard refuses by the same reading before a pass of any step is looked at, its own pass being of one version, so "
  + "no pass of such a check stands for that file; it drops a mark of the order of bytes before the first line, as "
  + "Foundation did; and what it masks of a line it prints, or takes for a colour's numbers before a key, changes the "
  + "words of a refusal alone; and since the hash before that, "
  + "the plugins of a package's targets are read from swift package describe alone, which lists each that its dump "
  + "did, so a step's reads are held to the same paths and one start of a program fewer is made; and since the hash "
  + "before that, "
  + "the refusal of a package that holds no test on this system is in other words, where it was refused before; and "
  + "since the hash before that, "
  + "a file that is to be left unchanged and cannot be read is told in other words, after the program that hashes it "
  + "has failed as before; and since the hash before that, "
  + "the files that are to be left unchanged are divided among the programs that hash them by the bound of every other "
  + "program of many files, so each is hashed as before; and since the hash before that, "
  + "a \"detekt\" is made of its source sets, its jars, its JVM target and the place of the set that takes the plant, "
  + "as the reader of one-gate.json asks for each and refuses an entry without it, so no file is read or refused "
  + "otherwise; and since the hash before that, "
  + "the function that takes the SHA-256 of what \"leaves-unchanged\" names is called by that name, so no step is run "
  + "otherwise; and since the hash before that, "
  + "a wait for a lock may be given an end, which no step's wait is given, so each waits as before; and since the hash "
  + "before that, "
  + "a function of the reader of JSON has a name that says it moves, and no step runs otherwise; and since the hash "
  + "before that, "
  + "the plant of a \"detekt\" and of a \"gradle-detekt\" is in the type of each, as the reader of one-gate.json asks "
  + "for it, so no file is read or refused otherwise; and since the hash before that, "
  + "what \"leaves-unchanged\" names is told apart by the SHA-256 of each file, where its bytes were held, and a "
  + "\"refuse-lines\" keeps the lines it prints and counts the others, so each passes and refuses what it did; and "
  + "since the hash before that, "
  + "what a \"swift-test\"'s package is built of is read by one-gate reads too, which lets a dependency outside the "
  + "repository be, where a step is refused for it as before, so what a step's \"reads\" are held to is as it was; "
  + "and since the hash before that, "
  + "a comment alone says why the reading of a folder's names is ended by whoever began it, so what is run is as it was; "
  + "and since the hash before that, "
  + "a \"run\" whose xcodebuild tests with no bound of a test is refused, for which its count is raised; and since the "
  + "hash before that, "
  + "one-gate simulator ends a program that falls silent, for which everyStep is raised; the bounds of a step's program "
  + "count as they did, by one type that both now use; a step on a simulator is waited for in looks, by which those in "
  + "line are told of its silence, and it is ended and judged as before, which no release had without the raise above; "
  + "and since the hash before that, "
  + "the refusal of a comment in a JSON file is in other words, a description's as before, so no text is read or refused "
  + "that was not; and since the hash before that, "
  + "the lines of a \"swift-test\"'s event stream that are unread are what its count is raised for; the words held of that "
  + "stream and the skips it tells of are bounded otherwise, a test left out is told apart from one of its name that "
  + "began, a refusal says of how many issues the words are lacking, and a line of XCTest's is no skip of swift test's any "
  + "more, so no run is refused by these that passed; a process that prints no stacks keeps no later one waiting, which only "
  + "a run that is refused already meets; a gate that cannot read what its numbers are counted by is refused where it waited "
  + "for the run that started it for ever; a /proc stat with no ) is refused, which the kernel writes none of; a refusal "
  + "names the first of several in order; and a wait for a time below none, which no step asks for, is over"
