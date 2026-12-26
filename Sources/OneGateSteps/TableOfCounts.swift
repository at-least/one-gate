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
    5,
    "a package-lock.json that stands above no script and no stylesheet which the standard checks has its "
      + "packages installed by no run, where one whose tree had met the standard already installed them: a step "
      + "that needs them may fail now, as it did in a run that looked at the standard",
    sha256: "7b042ac4"),
  ofItsKind: {
    switch $0 {
    case .run:
      StepCount(
        2,
        "an xcodebuild of its words that is given SWIFT_WARNINGS_AS_WARNINGS_GROUPS, by which a group of warnings is kept "
          + "from being errors, is refused as it starts",
        sha256: "cbe0b12c")
    case .swiftTest:
      StepCount(
        2,
        "a test left out for a reason that quotes a recorded warning is counted as skipped, where it was taken for one that "
          + "passed: a run that skipped every test is refused then too; the list of a package's tests, by which a test that no entry "
          + "runs is refused, stands for each \"swift-test\" of the package, where the pass of one build system's list outlasted the "
          + "entry by another that was taken out of one-gate.json; "
          + "its run writes Swift Testing's event stream too, by --event-stream-output-path and --event-stream-version 6.3, into the "
          + "run's temporary folder, so one whose \"under\" lets it write nothing there fails, and one of a Swift before 6.3; "
          + "a run is judged by that stream where it is whole: each test listed has to have run, by its name, where as many as a "
          + "target has were enough, and one whose output says that a test of the list failed is refused, whatever its end; "
          + "a run that ended with 0 is refused for a failure that its event stream or its output tells of where that stream is not "
          + "whole too, where a last line that passed with as many tests as were to run was enough",
        sha256: "74f6694e")
    case .xcodebuildTest:
      StepCount(
        7,
        "a folder of the run's record tells the numbers of the processes of the bundle alone whose name stands before a "
          + "hyphen and the run's UUID, where one of a bundle that has no result counted for another whose name begins its own, "
          + "and a run passed with the numbers of that one missing",
        sha256: "a146f925")
    case .gradleTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .nodeTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .detekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .gradleDetekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .refuseLines: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    }
  })

/// The SHA-256 of what `countsOfSteps` speaks for, as the test that holds it prints it.
package let hashOfWhatRunsAStep = "ab80704f062c9931b54da0cb4b6387ab1aecd2c6815c7501b0939fbdc96661c1"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "ab80704f: "
  + "a line that waits for room at an output waits by select and not by poll, which on macOS tells nothing of the end of a pipe with a name: a run whose reader was gone waited there without end, and goes on as one with a pipe of no name does, so no step that passed is run or judged otherwise; "
  + "the first line of a file that is there and is not read is an error, which the line on who holds a lock tells with the system's words where it is of a gate inside the holder: no step is judged by one; "
  + "what is said of a holder whose number is not known to be of here says that, where it was said to be of another container or sandbox; a run that cannot tell those that wait what it does now says so, and goes on; a place that is busy and may be a mount is named among the mounts: no step is judged by one; "
  + "a run that a gate started is told that whether that one still runs is not known, where /proc does not give a process above it, and ends as it did, when it was told that the gate had ended; before it holds the checkout it is refused, and no step has begun then; "
  + "a java that is there and does not start, or ends with an error, is told as that where it was told as none on the PATH: the same starts are refused, in other words; "
  + "the record of an \"xcodebuild-test\" that is refused is said to be kept nowhere, with why, where it was left out unsaid, and a failure's output is kept nowhere for the same cause as before, which is told now: a refusal's words alone change; "
  + "which files run is asked of the system itself, with the same answers: one that this process may not look at was none before too; "
  + "a failure of a step counts whatever system, Swift and tools it came with, so a step runs again "
  + "that a pass of before had skipped: how one is run and judged is as before; a later pass that came with "
  + "the system, the Swift and the tools of a failure ends it, so a step goes then by its passes as one that "
  + "never failed does: it may be skipped, and no pass serves it that did not before; "
  + "the entries that the pass of a list of tests is kept for are those of its package, for which the count "
  + "of \"swift-test\" is raised, and no other kind lists tests; the end of a text that is not read whole has "
  + "its keys masked before what may be the rest of one is left out, by a function that what is told of a "
  + "whole run's log calls alone: what a step printed is masked as before; an old report dated anew is "
  + "accounted for by a crash shortly before its date alone, for which the count of \"xcodebuild-test\" is "
  + "raised, and no other kind asks for reports; a folder of the numbers of the tests' processes belongs to "
  + "the bundle alone that its name holds before the run's UUID, for which that count is raised twice more; "
  + "a build in a folder named swift, to which env -C "
  + "goes in a shell's line, is seen as one-gate.json is read: a description is refused by it before any step "
  + "begins, and no step is run or judged otherwise; "
  + "the processes of tests that hang are asked for their stacks one after another, in the time that all had before, and those "
  + "for which none was left are named: only a run that is refused already is asked for them; "
  + "GIT_NO_LAZY_FETCH is one more of git's variables that no program is given, for which the count of every step is raised, "
  + "and a program that is given none of it runs as before; "
  + "a row of more than five hyphens in a text that is searched for keys piece by piece is gone over to its last five, so that "
  + "a key behind it is found, which only the look at what a push would publish does: of a text that is held whole, as what a "
  + "step printed is, the same keys are found as before; "
  + "each name in a folder that is removed is looked at, whatever stays before it, and a refusal of one not all of which could be "
  + "looked at gives no command of root's: it is told as the run ends, or by the next, and fails no step; "
  + "its names are read once or twice however many there are, one that comes meanwhile is looked at too, a folder deeper than a "
  + "thousand others is left and said, where the run ended by a crash, and how the rest is removed is said by the removal "
  + "alone: more goes than did, and else a refusal's words are others; "
  + "a gate whose starter has ended before it looks for it the first time ends, as one whose starter ends later did, so it runs no step, and is refused where the system does not say which processes are above it; "
  + "a gate that a step of process 1 starts in the same checkout is refused, where it waited for itself without end, so no step passed so; "
  + "a place in the line for a lock is left where it cannot be held to the end, and of several stopped waits the first is named; "
  + "of the entries that a step left what is not known of them is said, in a line that fails nothing; "
  + "the place of a gate that ended is told as not read where its file cannot be, in a refusal that is thrown all the same; "
  + "the command that a review is given to may be given a file as its standard input, which was always empty: no step is run by that function; "
  + "a \"swift-test\"'s refusal tells the words of an issue that swift test did not print, by the event stream its count is "
  + "raised for, or the test that has none: a run is refused by it that is refused already; "
  + "what an \"xcodebuild-test\"'s refusal tells so is found by the same function, with the same answers; "
  + "the container of a whole run has a core limit of 0, soft and hard: nothing here reads a core, the machine's own shells have that "
  + "limit, and a program that crashes ends by the same signal, so no step of these kinds that passed fails by it; "
  + "how deep the removal of a folder goes may be read by the test that holds it, and nothing else changed there; "
  + "a question to the machine after a step's work, and one for the version of a tool, is given ten minutes where it had one, and the refusal of one that is ended all the same says the load of the machine: what the answers are judged by is as before, so no sound step fails by a longer wait, and a run that the time of a busy machine refused may pass; "
  + "the names in a folder are asked of the system and not of Foundation, whose error on macOS is several lines: a folder that is not read is told in one line with its path and the words of the system, one whose names may be read and whose files may not be looked at has its names read on macOS as on Linux, where it was refused, and why a failure is kept nowhere is told so too: no step that passed met one; "
  + "the library that starts programs is of a later version, by whose words an end is told with no advice that names arguments of its calls, and a program whose processes cannot be looked for as it is ended keeps its end, where it had none: a step's program has the bounds it had, a step that is ended at one is refused as before, and no log of a step's own program is bounded in length; what a tool of a step prints (detekt, git, java) is refused past 64 MiB, which none comes near in a run that passes; "
  + "what a signal's last line says of a program that may still run is told apart: that program, what it had started, or one whose end was taken elsewhere: no step is judged by a line of a run that a signal ended; "
  + "of a run that hung, the cause for which the system's processes could not be read is said once: it is refused as before, in fewer words; "
  + "a program of the cleanup is ended in the time that a signal leaves the gate, and one that is asked to end there is killed 1 s later: no step is judged by a cleanup, and one that no signal shortens has its bounds as before; "
  + "the refusal of a step of any kind that was stopped at its bound names what it may wait for and \"stops-after\", and no test to mend where none is known to have failed; a tool that printed past 64 MiB is refused in other words, and a folder of what a program printed is kept whatever its path holds: each is refused as before; "
  + "what else may run on is named beside a program that a signal killed: no step is judged by that line; "
  + "a record of a \"swift-test\"'s event stream that is longer than is held is passed over where its kind is one of which nothing is read, as a case's with a long argument: such a stream is whole, so its run is judged by it as the count of \"swift-test\" is raised for, and no longer by what was printed, and a record that is read is judged as before; "
  + "the removal of a folder goes down by a list of the folders it is in and by no call of itself, so a deep one ends no thread of a small stack: the same is removed, left and told in the same order, and no step is judged by it; "
  + "a line of macOS's log that comes twice, by the same writer of the same process and time, tells of one crash, where the whole log was refused as not read: the crashes of an \"xcodebuild-test\" are then judged by the log and no longer by their reports alone, as in each run whose log gives the line once; "
  + "a file that is opened, and a line of a run's own files that is read or written, is asked for again where a signal interrupts it, so what was told as not read then is read: a step that this refused may pass, and none fails by it; what waits for another program at a pipe with a name is given up once a signal asks the run to end, which ends it all the same; "
  + "a process that is asked for its stacks is taken for silent by a look alone that began once its time was over and saw nothing: only a run that is refused already is asked for them; "
  + "a file whose \"ships\" names an entry of the other system alone, that has a / behind the name of a file, or whose \"refuse-lines\" reads no file is refused as one-gate.json is read, the last in other words than before: no step has begun then, and none is run or judged otherwise; "
  + "a plugin that swift package dump-package writes in a form that is not known is refused, where it was taken for none: Swift 6.4.3 writes no such form, so no step that passed met one; "
  + "whoever waits for a lock says where its lines are told, where they went to the output unless something else was said: the same lines are told of the same waits, and those of a run by hand where its others are; "
  + "the counting of a package's tests that the tests of this repository alone called is taken out: no step was run or judged by it; "
  + "the library that starts programs is of its next version, which gives more of a refusal as values and lets each call name a file that the program reads: no word of a refusal changes by it and no program is run otherwise; "
  + "the folder that is left with what a program printed is taken from a value of the refusal and not looked for in its words: the same folder is kept and told of; "
  + "two calls that start a program take the path of a file that it reads, and no step gives them one: each program of a step reads what it read; "
  + "how a program ended whose answer is not given is known where that is not why, so a log of macOS that is too long is read once for the simctl that hang in a cleanup; and exit status 0 of a git whose start was refused is no longer taken for its no: no step is judged by the first, and one that met the second is refused where it was judged by an answer that git had not given; "
  + "why the processes of a run that hung could not be named is compared with the cause that its stop gives as a value, and no longer by the words: it is said once for one cause as before; "
  + "a program counts as begun also where its start is refused once it runs: so the making of a simulator that was asked for so is waited for as one with no answer, and no step is judged by it; "
  + "the names of a folder that another program fills are read up to a bound, which the reading of a review's answer alone asks for: no step reads one so; "
  + "what a program printed is read by one reading whether its length has a bound or none, and one that no bound is given for, as each step's is, is read whole as before; the end of a program is told to a caller that may refuse there, as a review's does and no step's; a file that cannot be read back is refused as it was, in fewer words; "
  + "what macOS guards of a run's folder is noted as told only where it was told: the note is of what the next run says, and fails no step; "
  + "a link that leads round in a circle is a file of no text, which \"except\" may name, where the gate ended with an error at each such link: what was looked at before is judged as it was; "
  + "the names of a folder that another program fills may be gone through one by one too, with none held, which the reading of a review's answer alone does: no step does; "
  + "an opening or a read of a file or a folder that a signal interrupts is made again after a signal that asks the run to end too, and that of a pipe or a device alone is given up then: it is the cleanup that reads so, and no step is judged by it; "
  + "what is wrong with the name of a host in a list is asked by the machine's file of the reviews too, which is written in other words than one-gate.json: of this one the same lists are refused in the same words, and no step reads either; "
  + "the library that starts programs is of its next version: whether a refused start's program ran is a value of the refusal, which was found here from two others and is the same; a program that a gate starts keeps the gate's score for the kernel's choice out of memory where that is 900 or more, where it was given 900, and no step is judged by that score; a look at the processes of a program ends where their parents go round in a circle, where it went on without end; and a refusal names what is mended in the code of a call as such, in other words for what is refused as before; "
  + "a host in a list of one-gate.json whose text is longer than any address of one is refused by its length and not looked at: such an entry was refused before too, in other words; "
  + "whether an opening that a signal interrupted may wait for another program is found with no array made for it: the answer is the same; "
  + "comments name the functions that they speak of by the names that these have now"
