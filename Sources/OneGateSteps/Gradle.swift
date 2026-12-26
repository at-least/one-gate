import Foundation

/// detekt's configuration of every Kotlin project, read on top of detekt's defaults (`--build-upon-default-config`):
/// each rule it changes, with the reason, as the /style skill chose them.
let detektConfiguration = #"""
  # OneGate's detekt \#(Jar.detektVersion) configuration of every Kotlin project, run on top of detekt's default rules
  # (--build-upon-default-config): each rule below is turned on or off against that default, with its reason. No project
  # holds one of its own: gradle(_:) and detekt(reading:...) give this file to detekt.
  #
  # Every rule set reports nothing of a *.generated.kt file, OneRPC's output, in OneRPC's own layout and held by
  # OneRPC's tests: detekt still reads it, or the hand-written files' expressions of the API's types resolve to nothing,
  # and its rules that resolve types then report a call that cannot fail as one that never returns. A rule set with no
  # other setting is here for its excludes; a rule with excludes of its own names the generated files again, as its
  # excludes replace its rule set's.
  comments:
    excludes: ['**/*.generated.kt']
  coroutines:
    excludes: ['**/*.generated.kt']
    InjectDispatcher:
      active: true
      # a test leaves its virtual-time dispatcher for a real one on purpose; the one type that provides the dispatchers
      # takes them as its constructor's defaults, which the rule allows
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**', '**/androidHostTest/**']
  empty-blocks:
    excludes: ['**/*.generated.kt']
  performance:
    excludes: ['**/*.generated.kt']
  exceptions:
    excludes: ['**/*.generated.kt']
    SwallowedException:
      active: true
      # the default also lets `catch (_: E)` pass
      allowedExceptionNameRegex: 'ignore.*|expected.*'
    TooGenericExceptionCaught:
      active: true
      # RuntimeException is caught on purpose: Android throws it across IPC, and an exception leaving a library's thread
      # ends the host app; a test may catch anything to assert on it
      exceptionNames: ['Error', 'Exception', 'Throwable']
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**']
    ThrowingExceptionsWithoutMessageOrCause:
      active: false # no source asks for it
  potential-bugs:
    excludes: ['**/*.generated.kt']
    ExitOutsideMain:
      active: true
    UnsafeCallOnNullableType:
      active: true
      # the default lets a test write !!, whose failure is a NullPointerException that names nothing:
      # checkNotNull(value) { "what" } says what was missing
      excludes: ['**/*.generated.kt']
  standard-library:
    excludes: ['**/*.generated.kt']
    DoubleMutabilityForCollection:
      active: false # no source asks for it
    UseOrEmpty:
      active: false # no source asks for it
  naming:
    excludes: ['**/*.generated.kt']
    FunctionNaming:
      active: true
      # a test's name may hold underscores and spaces between backticks; a composable is named as the type it draws
      ignoreAnnotated: ['Composable']
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**']
    ObjectPropertyNaming:
      active: true
      # the default lets a camelCase const pass
      constantPattern: '[A-Z][_A-Z0-9]*'
  complexity:
    excludes: ['**/*.generated.kt']
    TooManyFunctions:
      active: false # a threshold
    LongParameterList:
      active: false # a threshold
    LongMethod:
      active: false # a threshold
    LargeClass:
      active: false # a threshold
    CyclomaticComplexMethod:
      active: false # a threshold
  style:
    excludes: ['**/*.generated.kt']
    BracesOnIfStatements:
      active: true
      singleLine: 'consistent'
      multiLine: 'always'
    ForbiddenMethodCall:
      active: true
      # System.out.println is left to review: its rule would name java.io.PrintStream.println, which also refuses the
      # System.err line a library may write for each failure
      methods:
        - reason: 'code here writes to no standard output; a test reports through its assertions'
          value: 'kotlin.io.print'
        - reason: 'code here writes to no standard output; a test reports through its assertions'
          value: 'kotlin.io.println'
        - reason: 'a library reads only what its caller passes: take the value as a parameter'
          value: 'java.lang.System.getenv'
        - reason: 'a library reads only what its caller passes: take the value as a parameter'
          value: 'java.lang.System.getProperty'
        - reason: 'it fails as a bare AssertionError: write assertEquals(want, got), or assertTrue("what was got", condition)'
          value: 'org.junit.Assert.assertTrue(kotlin.Boolean)'
        - reason: 'it fails as a bare AssertionError: write assertEquals(want, got), or assertFalse("what was got", condition)'
          value: 'org.junit.Assert.assertFalse(kotlin.Boolean)'
        - reason: 'it fails as a bare AssertionError: name what is missing, assertNotNull("what", value)'
          value: 'org.junit.Assert.assertNotNull(kotlin.Any)'
        - reason: 'it runs only where the JVM is given -ea, and says nothing: write check(condition) { "what was got" }, or in a test assertEquals'
          value: 'kotlin.assert'
    OptionalUnit:
      active: true
    RangeUntilInsteadOfRangeTo:
      active: true
    UnusedImport:
      active: true
    WildcardImport:
      active: true
      # the default lets java.util.* pass
      excludeImports: []
    ReturnCount:
      active: false # a threshold
    ThrowsCount:
      active: false # a threshold
    MagicNumber:
      active: false # HTTP statuses and unit factors, and no source asks that each number be named
    MaxLineLength:
      # a line's width shapes text for a reader, and ktfmt lays out every line: it writes past 100 columns what it
      # cannot break (a long string, a trailing comma after one), which this rule would refuse
      active: false
    FunctionOnlyReturningConstant:
      active: false # no source asks for it
    DestructuringDeclarationWithTooManyEntries:
      active: false # a threshold
  """#

/// What Gradle runs first, given by `gradle(_:)`: OneGate's detekt configuration and compiler options set on every
/// project after its own build file, so a project neither sets nor overrides them.
private let gradleInitScript = #"""
  // OneGate's standard, set on every project of the build once every project's own build file and afterEvaluate have
  // run, each value then held so a later change fails the build: detekt reads OneGate's configuration alone, on top of
  // detekt's default rules, with no baseline, no finding let pass and nothing excluded, and every Kotlin compilation
  // reports every warning as an error.
  def detektConfig = "CONFIG"
  def isKotlinCompile = { t ->
    t.hasProperty("compilerOptions") && t.class.name.contains("Kotlin") && t.class.name.contains("Compil")
  }
  def isDetekt = { t -> t.class.name.startsWith("dev.detekt.gradle.Detekt") && !t.class.name.contains("Baseline") }
  def hold = { property, value -> property.set(value); property.disallowChanges() }
  def silencing = { arg ->
    arg == "-nowarn" || arg.startsWith("-Xsuppress-warning") || arg.startsWith("-Xwarning-level") ||
      arg == "-Xsuppress-version-warnings"
  }
  def isLibrary = { project ->
    def has = { id -> project.plugins.hasPlugin(id) }
    has("com.android.library") || has("com.android.kotlin.multiplatform.library") ||
      (has("org.jetbrains.kotlin.jvm") && !has("application"))
  }
  gradle.projectsEvaluated {
    gradle.rootProject.allprojects { project ->
      def kotlin = project.extensions.findByName("kotlin")
      if (isLibrary(project) && kotlin != null && String.valueOf(kotlin.explicitApi) != "Strict") {
        throw new GradleException("${project.buildFile}: a library module without explicitApi(), so what it " +
          "makes public by leaving the word out is not seen: write kotlin { explicitApi() }, or apply the " +
          "application plugin to a module that is a program")
      }
      project.tasks.matching(isDetekt).configureEach { task ->
        task.config.setFrom(project.files(detektConfig))
        task.config.disallowChanges()
        hold(task.buildUponDefaultConfig, true)
        hold(task.disableDefaultRuleSets, false)
        hold(task.allRules, false)
        hold(task.autoCorrect, false)
        hold(task.ignoreFailures, false)
        hold(task.failOnSeverity, task.failOnSeverity.get().class.enumConstants.find { it.name() == "Error" })
        task.baseline.set((File) null)
        task.baseline.disallowChanges()
        task.setExcludes([])
      }
      project.tasks.matching(isKotlinCompile).configureEach { task ->
        def options = task.compilerOptions
        hold(options.allWarningsAsErrors, true)
        hold(options.extraWarnings, true)
        hold(options.suppressWarnings, false)
        hold(options.freeCompilerArgs, options.freeCompilerArgs.get().findAll { !silencing(it) })
      }
    }
  }
  """#

/// Where the files `gradle(_:)` and `detekt(reading:classpath:jdkHome:jvmTarget:)` give the tools are kept, one
/// folder for each version: a path that stays the same keeps Gradle's configuration cache.
private var standardFolder: String { "\(NSHomeDirectory())/.cache/one-gate/\(oneGateVersion)" }
private var detektFile: String { "\(standardFolder)/detekt.yml" }
private var initScriptFile: String { "\(standardFolder)/one-gate.gradle" }

/// Writes the files words name that are OneGate's, as a program is started with them: the words are made before,
/// with nothing to fail.
func writeStandardFiles(namedIn words: [String]) throws {
  let files = [
    detektFile: detektConfiguration,
    initScriptFile: gradleInitScript.replacingOccurrences(
      of: "\"CONFIG\"", with: "\"\(detektFile)\""),
  ]
  for (file, text) in files
  where words.contains(file) || (file == detektFile && words.contains(initScriptFile)) {
    // one that is not read is written anew, as one that holds another text is
    if (try? bytes(ofFile: file)) == Data(text.utf8) { continue }
    try FileManager.default.createDirectory(
      atPath: standardFolder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
  }
}

/// The words that run Gradle by the project's wrapper with OneGate's init script first. `./gradlew` is the folder's
/// own, so the words start in the Gradle project's folder, never with `-p` from elsewhere. A gate starts Gradle no other way, and gives it no init script of its own.
package func gradle(_ arguments: [String]) -> [String] {
  ["./gradlew", "--init-script", initScriptFile] + arguments
}

/// The words that run detekt's own program, for a project no app builds with Gradle (a library an app takes as source):
/// OneGate's configuration, every rule resolving types against `classpath`, by the JDK at `jdkHome`. `input` and
/// `classpath` each take several paths separated by `:`, read in that order: a source set that declares what another
/// declares (a runtime source set and main) is read as Gradle compiles them, in runs of its own.
package func detekt(reading input: String, classpath: String, jdkHome: String, jvmTarget: String)
  throws
  -> [String]
{
  [
    "java", "-jar", try Jar.detekt.fetched(into: jarFolder),
    "--input", input,
    "--analysis-mode", "full", "--config",
    detektFile,
    "--build-upon-default-config", "--classpath", classpath, "--jdk-home", jdkHome, "--jvm-target",
    jvmTarget,
  ]
}

/// Whether a gate starts Gradle by `words` (`gradle(_:)`).
func startsGradle(_ words: [String]) -> Bool { words.contains(initScriptFile) }

private func initScriptGiven(_ word: String) -> Bool {
  word == "-I" || word == "--init-script" || word.hasPrefix("--init-script=")
    || (word.hasPrefix("-I") && word.count > 2)
}

/// A Gradle started by its own words would take the project's settings, and detekt's program its own configuration:
/// refused, naming how `one-gate.json` runs each.
func gradleRefusal(_ words: [String]) -> String? {
  let shown = words.joined(separator: " ")
  let byGradle =
    "start it by \"run\": [\"one-gate\", \"gradle\", \"android\", \":app:lintDebug\"], the folder that holds gradlew and then "
    + "Gradle's words, which gives every project OneGate's detekt configuration and compiler options, and its tests by "
    + "\"\(DescriptionKey.gradleTest.rawValue)\""
  let byDetekt =
    "write the entry as \(DescriptionKey.detekt.example), or as \(DescriptionKey.gradleDetekt.example) for a task of "
    + "Gradle's"
  for each in started(words) {
    switch each {
    case .command(let line):
      let named = programsNamed(in: line)
      if named.contains(where: { ["gradlew", "gradle"].contains($0) }) {
        return "\(shown) starts Gradle in a shell, with the project's own settings: \(byGradle)"
      }
      if line.contains("detekt-cli") {
        return "\(shown) runs detekt in a shell, whose words OneGate does not read: \(byDetekt)"
      }
    case .program(let name, let rest, _) where ["gradlew", "gradle"].contains(name):
      guard rest.count >= 2, rest[0] == "--init-script", rest[1] == initScriptFile else {
        return "\(shown) starts Gradle with the project's own settings: \(byGradle)"
      }
      if let other = rest.dropFirst(2).first(where: initScriptGiven) {
        return
          "\(shown) gives Gradle a second init script (\(other)) after OneGate's, which could set the "
          + "project's settings back: leave it out"
      }
    case .program(let name, let rest, _) where startsDetekt(name, rest):
      // detekt(reading:…)'s words, each value in its place; any other word (--excludes, --baseline, a second
      // --config, --all-rules, a compiler argument, a main class) changes what detekt checks
      let shape = [
        "-jar", nil, "--input", nil, "--analysis-mode", "full", "--config", detektFile,
        "--build-upon-default-config",
        "--classpath", nil, "--jdk-home", nil, "--jvm-target", nil,
      ]
      // and one that says more, by which its compiler's lines are read (attemptDetekt)
      let given = rest.last == detektDebug ? rest.dropLast() : rest[...]
      guard given.count == shape.count, zip(given, shape).allSatisfy({ $1 == nil || $0 == $1 })
      else {
        return
          "\(shown) runs detekt otherwise than OneGate's configuration alone has it: \(byDetekt)"
      }
    case .program:
      continue
    }
  }
  return nil
}

/// Whether a program and its words start detekt's: java given detekt's jar, by `-jar` or on a classpath, or its main
/// class.
private func startsDetekt(_ name: String, _ rest: [String]) -> Bool {
  name == "java" && rest.contains { $0.contains("detekt-cli") || $0.hasPrefix("dev.detekt.cli.") }
}

/// What the Java a program would run answers, nil when it runs: the one in `home` (a `JAVA_HOME`), or with none
/// the one on the PATH, asked once for the process. A Mac with no Java has a `java` that only says so, which a
/// task's failure would otherwise stand for.
func javaAnswer(home: String?) -> String? {
  guard let home else { return javaOnThePath }
  return FileManager.default.isExecutableFile(atPath: "\(home)/bin/java")
    ? nil : "JAVA_HOME \(home) holds no bin/java"
}

private let javaOnThePath: String? = answerOfTheJava(onThePathOf: .ofThisProcess())

/// Nil when the `java` on the PATH of `environment` runs. One that is there and does not start is told by why.
func answerOfTheJava(onThePathOf environment: ProgramEnvironment) -> String? {
  do {
    let (end, text) = try attemptInOneLog(["java", "-version"], environment: environment)
    return end == .exited(0) ? nil : "java -version ended with \(end.whatHappened): \(text)"
  } catch {
    if (error as? Refused)?.notOnThePath != nil { return "no java is on the PATH" }
    return "\(error)"
  }
}

/// The `JAVA_HOME` of each Java that the words start by Gradle's wrapper or detekt's words, nil for the one on the PATH.
func homesOfJava(startedBy words: [String], environment: [String: String]) -> [String?] {
  started(words).compactMap { each in
    guard case .program(let name, let rest, let setting) = each else { return nil }
    if name == "gradlew" {
      return .some(
        setting["JAVA_HOME"] ?? environment["JAVA_HOME"]
          ?? environmentOfTheGate["JAVA_HOME"])
    }
    return startsDetekt(name, rest) ? .some(nil) : nil
  }
}

/// Gradle or detekt's program started where its Java does not run: refused before it starts, as the gate's fix for a
/// failed task would point the wrong way. Gradle's wrapper runs the `JAVA_HOME` given to the start, set by `env`, or
/// the gate's own, and detekt's words the `java` on the PATH.
func javaRefusal(
  _ words: [String], environment: [String: String] = [:],
  java: (_ home: String?) -> String? = javaAnswer
) -> String? {
  let homes = homesOfJava(startedBy: words, environment: environment)
  guard let answer = homes.compactMap({ java($0) }).first else { return nil }
  return
    "\(words.joined(separator: " ")) needs a Java runtime, and none runs here (\(answer)): run this part where Java "
    + "is (a Linux machine, where a JDK is a package of the system), or skip it on this system"
}
