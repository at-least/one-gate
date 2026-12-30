import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A Gradle started by its own words would build with the project's own detekt configuration and compiler options.
@Test func gradleIsStartedByGradleAlone() throws {
  let ours = gradle([":app:detektDebug"])
  for words in [
    ["./gradlew", ":app:detektDebug"], ["android/gradlew", "test"], ["gradle", "build"],
    ["env", "JAVA_HOME=/j", "./gradlew", "build"], ["env", "-u", "GIT_DIR", "./gradlew", "build"],
    [
      "./gradlew", "--init-script", "/elsewhere/.cache/one-gate/\(oneGateVersion)/one-gate.gradle",
      "build",
    ],
    ["sh", "-c", "cd android && ./gradlew build"], ["bash", "-c", "gradle build"],
  ] {
    #expect(
      gradleRefusal(words)?.contains("start it by \"run\": [\"one-gate\", \"gradle\"") == true,
      "\(words)")
    #expect(throws: Refused.self) { try attemptInOneLog(words) }
  }
  #expect(gradleRefusal(ours) == nil)
  // a word that names gradlew is no start of it
  for words in [
    ["swift", "build"], ["git", "grep", "-n", "x", "--", ":!*/gradlew"],
    ["git", "ls-files", "--", "android/gradle"],
    ["shellcheck", "android/gradlew"],
  ] {
    #expect(gradleRefusal(words) == nil, "\(words)")
  }
  for later in [
    ["-I", "/elsewhere/later.gradle", "build"], ["--init-script=/elsewhere/later.gradle"],
  ] {
    #expect(
      gradleRefusal(gradle(later))?.hasSuffix(
        "after OneGate's, which could set the project's settings back: leave it out") == true)
  }
}

/// detekt's own program is run with OneGate's configuration alone, and no baseline.
@Test func detektsProgramIsRunWithOneGatesConfigurationAlone() throws {
  let configuration = "\(NSHomeDirectory())/.cache/one-gate/\(oneGateVersion)/detekt.yml"
  let jar = "/home/x/.cache/one-gate/jars/detekt-cli-2.0.0-alpha.8-all.jar"
  let run = [
    "java", "-jar", jar, "--input", "src", "--analysis-mode", "full", "--config", configuration,
    "--build-upon-default-config", "--all-rules", "--classpath", "a.jar", "--jdk-home", "/jdk",
    "--jvm-target",
    "17",
  ]
  #expect(gradleRefusal(run) == nil)
  #expect(gradleRefusal(run + ["--debug"]) == nil)
  // detekt(reading:…)'s own words are the shape allowed; their jar is named where it is kept and fetched as the program
  // starts (writeStandardFiles(namedIn:)), so no test that reads the words fetches it
  let ours = detekt(reading: "src", classpath: "a.jar", jdkHome: "/jdk", jvmTarget: "17")
  #expect(ours[2] == Jar.detekt.kept(in: jarFolder))
  #expect(gradleRefusal(ours) == nil)
  for words in [
    ["java", "-jar", jar, "--input", "src", "--config", "detekt.yml"],
    ["java", "-jar", jar, "--input", "src"],
    run + ["--config", "detekt-local.yml"], run + ["--baseline", "baseline.xml"],
    run + ["--excludes", "**/A.kt"],
    run + ["--all-rules"], run + ["-Xplugin=x.jar"], Array(run.dropLast(2)),
  ] {
    #expect(
      gradleRefusal(words)?.contains("write the entry as \"detekt\": {") == true,
      "\(words)")
  }
}

/// The tests that read or remove OneGate's files in the cache, one at a time.
@Suite(.serialized) struct StandardFiles {
  /// gradle(_:)'s words name the init script, which is written as they start a program.
  @Test func theInitScriptIsWrittenAsGradleIsStarted() throws {
    let script = gradle([])[2]
    try? FileManager.default.removeItem(atPath: script)
    let (end, _) = try attemptInOneLog(["test", "-f", script])
    #expect(end == .exited(0))
  }

  @Test func gradlesInitScriptGivesOneGatesDetektConfiguration() throws {
    let words = gradle(["build"])
    // the words name the files, written as the words start a program
    try writeStandardFiles(namedIn: words)
    #expect(words.first == "./gradlew")
    #expect(words.last == "build")
    let script = try String(contentsOfFile: words[2], encoding: .utf8)
    let configuration = words[2].replacingOccurrences(of: "one-gate.gradle", with: "detekt.yml")
    #expect(script.contains("def detektConfig = \"\(configuration)\""))
    #expect(FileManager.default.contents(atPath: configuration) == Data(detektConfiguration.utf8))
    // each value held, so a project's later change fails the build
    for held in [
      "hold(options.allWarningsAsErrors, true)", "hold(options.extraWarnings, true)",
      "hold(options.suppressWarnings, false)", "hold(task.ignoreFailures, false)",
      "hold(task.disableDefaultRuleSets, false)", "hold(task.buildUponDefaultConfig, true)",
      "hold(task.allRules, true)",
      "task.baseline.disallowChanges()", "task.config.disallowChanges()", "task.setExcludes([])",
      "String.valueOf(kotlin.explicitApi) != \"Strict\"",
      "it.name() == \"Error\"", "-Xsuppress-warning", "-Xsuppress-version-warnings",
    ] {
      #expect(script.contains(held), "\(held)")
    }
  }
}

/// A quote in a character, escaped in a string or inside a raw string opens no string, so a `/*` in a string after it
/// starts no comment that would hide a suppression.
@Test(arguments: [#"val c = '"'"#, #"val e = "\"""#, #"val r = """one " quote""""#])
func aQuoteThatOpensNoStringHidesNoSuppression(quoted: String) {
  let text = """
    \(quoted)
    val g = "a/*"
    @Suppress("MagicNumber") fun f() {}
    val h = "*/"
    """
  #expect(suppressions(in: text) == ["3: MagicNumber"])
}

/// A block comment inside another, as Kotlin reads one, hides what both hold.
@Test func aBlockCommentInsideAnotherHidesWhatBothHold() {
  #expect(suppressions(in: #"/* /* @Suppress("Inner") */ @Suppress("Outer") */"#).isEmpty)
}

@Test func aRuleSuppressedInAFileIsRefusedInEveryWayItIsWrittenAndACompilerWarningIsNot() throws {
  let text = """
    @file:Suppress("detekt:MagicNumber", "DEPRECATION")
    package app
    class A {
        @Suppress("TooGenericExceptionCaught")
        fun f() {}
        @Suppress(
            "SwallowedException",
            "UNCHECKED_CAST",
        )
        fun g() {}
        @get:Suppress("FunctionNaming") val h = 1
        @kotlin.Suppress(names = ["LongMethod"]) fun i() {}
        @[Suppress("ReturnCount")] fun j() {}
        @Suppress(RULE) fun k() {}
        @SuppressWarnings("unused") fun l() {}
        @Suppress("DEPRECATION") @Suppress("MagicNumber") fun m() {}
        @Suppress(names = ["DEPRECATION"]) fun n() {}
        // @Suppress("InAComment")
        /* @Suppress("InABlock") */
        val suppress = 1
    }
    """
  #expect(
    suppressions(in: text) == [
      "1: detekt:MagicNumber", "4: TooGenericExceptionCaught", "6: SwallowedException",
      "11: FunctionNaming",
      "12: LongMethod", "13: ReturnCount", "14: a name given by RULE", "15: unused",
      "16: MagicNumber",
    ])
  _ = try inRepository([
    "app/A.kt": "fun f() {\n    @Suppress(\"TooGenericExceptionCaught\")\n    val a = 1\n}\n",
    "app/Api.generated.kt":
      "// Code generated by OneRPC. DO NOT EDIT.\n@file:Suppress(\"MagicNumber\")\n",
  ]) { folder in
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)".hasPrefix(
        "app/A.kt:2: TooGenericExceptionCaught\nthe standard takes no rule suppressed in a file")
    }
  }
}

/// detekt's configuration leaves out a file by its name, so a file of that name is a generator's.
@Test func aFileNamedGeneratedThatSaysNothingOfItIsRefused() throws {
  _ = try inRepository(["app/Api.generated.kt": "package app\n"]) { folder in
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)".hasPrefix("app/Api.generated.kt: a file named .generated.kt is a generator's")
    }
  }
}

/// A run of detekt's program is refused for a finding, and for an analysis that could not resolve some lines though
/// it found nothing; a clean run passes.
@Test func aDetektRunIsRefusedForAFindingAndForABlindAnalysis() {
  #expect(detektRunRefusal(end: .exited(0), text: "", linesByHand: "type this") == nil)
  #expect(
    detektRunRefusal(
      end: .exited(2), text: "A.kt:1:1 println is forbidden. [ForbiddenMethodCall]",
      linesByHand: "type this")?
      .hasSuffix(
        "detekt ended with exit status 2, reporting the lines above: mend each as its rule asks")
      == true)
  #expect(
    detektRunRefusal(
      end: .exited(0), text: "There were 3 compiler errors found during analysis.",
      linesByHand: "type this")?
      .hasPrefix(
        "There were 3 compiler errors found during analysis.\ndetekt's type-resolving rules are blind"
      ) == true)
}

/// Where no Java runs, Gradle and detekt's program are refused as they start, naming that, and nothing else is.
@Test func gradleWhereNoJavaRunsIsRefusedNamingIt() {
  let none = "The operation couldn't be completed. Unable to locate a Java Runtime."
  #expect(
    javaRefusal(gradle(["lintDebug"]), java: { _ in none })?.contains(
      "needs a Java runtime, and none runs here (The operation couldn't be completed. Unable to locate a Java Runtime.)"
    )
      == true)
  #expect(
    javaRefusal(["java", "-jar", "/j/detekt-cli-2.0.0-alpha.8-all.jar"], java: { _ in none }) != nil
  )
  #expect(javaRefusal(gradle(["lintDebug"]), java: { _ in nil }) == nil)
  #expect(javaRefusal(["java", "-version"], java: { _ in none }) == nil)
  #expect(javaRefusal(["swift", "build"], java: { _ in none }) == nil)
}

/// gradle(_:)'s words started by `env` start Gradle as they do alone, which needs Java as much.
@Test func gradleStartedByEnvWhereNoJavaRunsIsRefused() {
  #expect(
    javaRefusal(
      ["env", "-u", "GIT_DIR"] + gradle(["build"]), java: { _ in "no java is on the PATH" }) != nil
  )
}

/// A shell given the wrapper as its script starts Gradle with the project's own settings.
@Test func gradleRunAsAShellsScriptIsRefused() {
  #expect(
    gradleRefusal(["sh", "./gradlew", "build"])?.contains(
      "start it by \"run\": [\"one-gate\", \"gradle\"") == true)
  #expect(
    gradleRefusal(["bash", "android/gradlew", "build"])?.contains(
      "start it by \"run\": [\"one-gate\", \"gradle\"") == true)
}

/// `-lc` and `-ec` give a shell its command as `-c` does.
@Test func gradleInAShellGivenItsCommandByCombinedFlagsIsRefused() {
  #expect(
    gradleRefusal(["bash", "-lc", "./gradlew build"])?.contains(
      "start it by \"run\": [\"one-gate\", \"gradle\"") == true)
  #expect(
    gradleRefusal(["sh", "-ec", "./gradlew build"])?.contains(
      "start it by \"run\": [\"one-gate\", \"gradle\"") == true)
}

/// A shell command that ends in `gradle` starts it as one that goes on does.
@Test func gradleAtTheEndOfAShellCommandIsRefused() {
  #expect(
    gradleRefusal(["sh", "-c", "cd android && gradle"])?.contains(
      "start it by \"run\": [\"one-gate\", \"gradle\"") == true)
}

/// env's `-C` takes a folder, as `-u` takes a name: the program comes after it.
@Test func gradleStartedByEnvInAnotherFolderIsRefused() {
  #expect(
    gradleRefusal(["env", "-C", "android", "./gradlew", "build"])?.contains(
      "start it by \"run\": [\"one-gate\", \"gradle\"") == true)
}

/// detekt's program started by its main class reads the words after it as it does by `-jar`.
@Test func detektStartedByItsMainClassIsRunWithOneGatesConfigurationAlone() {
  let jar = "/home/x/.cache/one-gate/jars/detekt-cli-2.0.0-alpha.8-all.jar"
  #expect(
    gradleRefusal([
      "java", "-cp", jar, "dev.detekt.cli.Main", "--input", "src", "--baseline", "baseline.xml",
    ])?.contains("write the entry as \"detekt\": {") == true)
}

/// The plant is one file, DetektPlant.kt: a source whose name ends so is a source beside it.
@Test func aFindingInAFileWhoseNameEndsInDetektPlantIsBesideThePlant() {
  let line =
    "e: /src/app/NoDetektPlant.kt:3:1 This expression contains a magic number. [MagicNumber]"
  #expect(findingsBesideThePlant(line) == [line])
}

/// A refused run names every finding it reports, as `refuseADetektThatMissesThePlant`'s run does, so one round mends
/// them all.
@Test func aDetektRunsRefusalNamesEveryFinding() {
  let findings = (1...40).map {
    "e: /src/A.kt:\($0):1 The method is forbidden. [ForbiddenMethodCall]"
  }
  let text = (findings + ["", "Analysis failed with 40 issues."]).joined(separator: "\n")
  #expect(
    detektRunRefusal(end: .exited(2), text: text, linesByHand: "type this")?.contains(
      "e: /src/A.kt:1:1 ") == true)
}

/// A wrapper that runs the words after its line (`exec "$@"`) starts them: Gradle there is refused, another program
/// is not, and neither is a shell given a script of the gate's.
@Test func wordsAShellRunsAfterItsLineAreReadAsStarted() {
  let wrapper = ["sh", "-c", #"ulimit -v 4194304 && exec "$@""#, "sh"]
  #expect(gradleRefusal(wrapper + gradle(["build"])) == nil)
  #expect(
    gradleRefusal(wrapper + ["./gradlew", "build"])?.contains(
      "start it by \"run\": [\"one-gate\", \"gradle\"") == true)
  #expect(gradleRefusal(wrapper + ["./fuzz", "5"]) == nil)
  #expect(
    gradleRefusal(["sh", "-c", #"exec ${*}"#, "sh", "./gradlew"])?.contains(
      "start it by \"run\": [\"one-gate\", \"gradle\"")
      == true)
  #expect(gradleRefusal(["bash", "-s", "./gradlew"]) == nil)
  #expect(gradleRefusal(["env", "-u", "ONERPC_UPDATE", "sh", "-e", "commands.sh"]) == nil)
  #expect(
    gradleRefusal(["sh", "-c", "java -jar detekt-cli-2.0.0-alpha.8-all.jar --input src"])?.contains(
      "runs detekt in a shell") == true)
}

/// Gradle's wrapper runs the JAVA_HOME given to its start, or set by `env` (before a shell that runs it too), and
/// detekt's words the java on the PATH: each is the Java asked.
@Test func eachStartAsksTheJavaItRuns() {
  var asked: [String?] = []
  let ask = { (home: String?) -> String? in
    asked.append(home)
    return nil
  }
  _ = javaRefusal(gradle(["build"]), environment: ["JAVA_HOME": "/given"], java: ask)
  _ = javaRefusal(["env", "JAVA_HOME=/set"] + gradle(["build"]), java: ask)
  _ = javaRefusal(
    ["env", "JAVA_HOME=/through", "sh", "-c", "exec \"$@\"", "sh"] + gradle(["build"]), java: ask)
  _ = javaRefusal(
    ["java", "-jar", "/j/detekt-cli-2.0.0-alpha.8-all.jar"], environment: ["JAVA_HOME": "/given"],
    java: ask)
  #expect(asked == ["/given", "/set", "/through", nil])
  #expect(javaAnswer(home: "/nowhere") == "JAVA_HOME /nowhere holds no bin/java")
}

/// Told that no java is there, its reader would install one beside it.
@Test func aJavaThatIsThereAndDoesNotStartOrFailsIsToldAsThat() throws {
  try inFolder { folder in
    let environment = ProgramEnvironment.only(["PATH": folder])
    #expect(answerOfTheJava(onThePathOf: environment) == "no java is on the PATH")
    let java = "\(folder)/java"
    try write(["java": "#!/nowhere/at/all\n"], in: folder)
    try makeExecutable(java)
    let answer = try #require(answerOfTheJava(onThePathOf: environment))
    #expect(answer.hasPrefix("cannot start java -version: "), "\(answer)")
    try write(["java": "#!/bin/sh\nexit 3\n"], in: folder)
    try makeExecutable(java)
    #expect(
      answerOfTheJava(onThePathOf: environment) == "java -version ended with exit status 3: ")
    try write(["java": "#!/bin/sh\n"], in: folder)
    try makeExecutable(java)
    #expect(answerOfTheJava(onThePathOf: environment) == nil)
  }
}

/// detekt's main class starts detekt's program whatever its jar is named.
@Test func detektsMainClassFromARenamedJarIsRefused() {
  #expect(
    gradleRefusal(["java", "-cp", "/j/lint.jar", "dev.detekt.cli.Main", "--input", "src"])?
      .contains(
        "write the entry as \"detekt\": {") == true)
}

/// one-gate gradle runs a Gradle task by hand as a gate runs it, OneGate's init script first, so a run by hand shows what
/// one-gate test shows: Gradle's own status is the command's. The folder is the root's, or a whole path. Where no Java runs
/// (a Mac with none), the start is refused as a gate's is.
@Test(arguments: [false, true])
func gateGradleRunsTheProjectsWrapperWithOneGatesInitScript(wholePath: Bool) throws {
  try inRepository(["android/settings.gradle.kts": "\n"]) { folder in
    let gradlew = "#!/bin/sh\nprintf '%s\\n' \"$@\" > given\nexit 3\n"
    try write(["android/gradlew": gradlew], in: folder)
    try makeExecutable("\(folder)/android/gradlew")
    var said: [Line] = []
    // an empty word is Gradle's to take, as gradle(_:) gives it
    let words = ["testDebugUnitTest", "--offline", ""]
    let status = gateRun(
      ["gradle", wholePath ? "\(folder)/android" : "android"] + words, on: [.linux, .macOS],
      repository: folder, say: { said.append($0) }
    ) { [] }
    if let noJava = javaRefusal(gradle(words)) {
      #expect(status == 1)
      #expect(said == [.failed("gate: \(noJava)")])
      return
    }
    #expect(status == 3, "\(said)")
    let given = try String(contentsOfFile: "\(folder)/android/given", encoding: .utf8)
    let script = gradle([])[2]
    #expect(given == "--init-script\n\(script)\ntestDebugUnitTest\n--offline\n\n")
  }
}

/// A folder that holds no gradlew is no Gradle project to run, and is refused with what to name.
@Test(arguments: [[], ["ios"], ["android"]])
func gateGradleRefusesWhereNoProjectIsNamed(words: [String]) throws {
  try inRepository(["android/settings.gradle.kts": "\n", "ios/a.txt": "a\n"]) { folder in
    var said: [Line] = []
    let status = gateRun(
      ["gradle"] + words, on: [.linux], repository: folder, say: { said.append($0) }
    ) { [] }
    #expect(status == 1)
    let refused = said.map { "\($0)" }.joined()
    #expect(
      refused.contains(
        "one-gate gradle takes the folder of a Gradle project, one that holds gradlew, and the words for it"
      ),
      "\(said)")
  }
}
