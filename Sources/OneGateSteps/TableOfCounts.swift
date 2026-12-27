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
        3,
        "a line of its run's event stream that is not one whole record of a kind that is known is unread, where a short one "
          + "that is no JSON, one cut before its kind ends and a torn one with another behind it were passed over: such a "
          + "stream is not whole, so the run is judged by what swift test printed, of which SwiftPM may have dropped a piece",
        sha256: "0b580d24")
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
package let hashOfWhatRunsAStep = "4401cde9d5d28397aed92d9cb2e7bb12c967112fdcba8b937512629dea288798"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "4401cde9: "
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
  + "the refusal of a comment in a JSON file is in other words, a description's as before, so no text is read or refused "
  + "that was not; and since the hash before that, "
  + "the lines of a \"swift-test\"'s event stream that are unread are what its count is raised for; the words held of that "
  + "stream and the skips it tells of are bounded otherwise, a test left out is told apart from one of its name that "
  + "began, a refusal says of how many issues the words are lacking, and a line of XCTest's is no skip of swift test's any "
  + "more, so no run is refused by these that passed; a process that prints no stacks keeps no later one waiting, which only "
  + "a run that is refused already meets; a gate that cannot read what its numbers are counted by is refused where it waited "
  + "for the run that started it for ever; a /proc stat with no ) is refused, which the kernel writes none of; a refusal "
  + "names the first of several in order; and a wait for a time below none, which no step asks for, is over"
