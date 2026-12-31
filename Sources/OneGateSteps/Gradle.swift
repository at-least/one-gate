import Foundation

/// detekt's configuration of every Kotlin project: detekt runs it with every rule on, on top of its defaults
/// (`--build-upon-default-config`, `--all-rules`; `allRules` in Gradle), and each rule the pinned detekt ships is stated
/// in it, on or off with its reason, as Python's rules are in Sources/OneGate/Python.swift. The test
/// `everyRuleOfThePinnedDetektIsStatedOnOrOffWithItsReason` reads detekt's own list of its rules and holds this to it.
package let detektConfiguration = #"""
  # OneGate's detekt \#(Jar.detektVersion) configuration of every Kotlin project. detekt runs it with every rule on (--all-rules; allRules
  # in Gradle) on top of its defaults (--build-upon-default-config): each rule that detekt ships is stated below under its
  # rule set, on (`active: true`) or off, with the reason on the line of its `active: false`. No project holds one of its
  # own: gradle(_:) and detekt(reading:...) give this file to detekt, and the test
  # everyRuleOfThePinnedDetektIsStatedOnOrOffWithItsReason holds it to the rules the pinned detekt ships. Whoever raises the
  # version decides on each new rule here.
  #
  # Every rule set reports nothing of a *.generated.kt file, OneRPC's output, in OneRPC's own layout and held by
  # OneRPC's tests: detekt still reads it, or the hand-written files' expressions of the API's types resolve to nothing,
  # and its rules that resolve types then report a call that cannot fail as one that never returns. A rule with excludes of
  # its own names the generated files again, as its excludes replace its rule set's. A rule that a test is not held to
  # says so in its excludes.
  #
  # Why a rule is off is said on its line: a threshold of size or count; a contradiction of another rule that is on, or of
  # ktfmt's layout; what it needs and this design has not; or what it refused by its trial, run with every rule on over the
  # Kotlin of the three repositories that have some (one-rpc's integration project, vigil's SDK, and an Android app's
  # repository, "the app", which is not named here), with the places counted and one named. A rule that finds a fault, or
  # that leaves one way to write a thing, is on, whatever places the trial found: those are mended there.

  comments:
    excludes: ['**/*.generated.kt']
    AbsentOrWrongFileLicense:
      active: false # needs a license template, which no repository's files carry: a file's header is not where a repository's license stands (its LICENSE file is), so what it would find is no fault
    DeprecatedBlockTag:
      active: true
    DocumentationOverPrivateFunction:
      active: false # by its trial refuses right code: 118 places in the app, 60 in vigil, 29 in one-rpc, as the app's `private fun attemptDownload(entry: Entry, attempt: Int)`, whose name and parameters say it: a private function's KDoc says again what the code beside it says
    DocumentationOverPrivateProperty:
      active: false # by its trial refuses right code: 45 places in the app, 29 in vigil, 13 in one-rpc, as vigil's `private const val MAX_SUMMARY_BYTES = 128`, whose name says it
    EndOfSentenceFormat:
      active: true
    KDocReferencesNonPublicProperty:
      active: false # by its trial refuses right code: 2 places in vigil and 2 in the app, each a KDoc of the design that names the private property it speaks of, as the app's `Downloader` does `[currentActive]`: a reader of the file sees it
    OutdatedDocumentation:
      active: true
      # a @param that is no parameter is a comment that lies; one missing, where the others are written, is no fault
      exhaustive: false
    UndocumentedPublicClass:
      active: false # by its trial refuses right code: 26 places in the app, 7 in one-rpc, 3 in vigil, as `class App : Application()`: a comment that says again what the name and the type say is not asked for
    UndocumentedPublicFunction:
      active: false # by its trial refuses right code: 64 places in the app, 5 in one-rpc, 1 in vigil, as the app's `fun testAccount(…)`, whose name says it
    UndocumentedPublicProperty:
      active: false # by its trial refuses right code: 54 places in the app, 14 in one-rpc, 5 in vigil, as the app's `val downloader: Downloader` in AppContainer, whose name and type say it
  complexity:
    excludes: ['**/*.generated.kt']
    CognitiveComplexMethod:
      active: false # a threshold (allowedComplexity: 15)
    ComplexCondition:
      active: true
      # a count of what one expression holds, not of a declaration's size: on, as the other counts of a shape are
    ComplexInterface:
      active: false # a threshold (allowedDefinitions: 10)
    CyclomaticComplexMethod:
      active: false # a threshold (allowedComplexity: 14)
    LabeledExpression:
      active: false # by its trial refuses right code: 44 places in the app, 5 in vigil, as `if (!shown) return@setContent`, the one way out of a lambda that goes on
    LargeClass:
      active: false # a threshold (allowedLines: 600)
    LongMethod:
      active: false # a threshold (allowedLines: 60)
    LongParameterList:
      active: false # a threshold (allowedFunctionParameters: 5)
    MethodOverloading:
      active: false # a threshold (allowedOverloads: 6)
    NamedArguments:
      active: false # a threshold (allowedArguments: 3), and by its trial refuses right code: 170 places in the app, 97 in vigil, 12 in one-rpc, as `AppNavHost(container, openWebPage, emailForHelp, enterFullscreen)`, where each argument's type names it
    NestedBlockDepth:
      active: true
      # a count of what one statement nests, not of a declaration's size: on, as the other counts of a shape are
    StringLiteralDuplication:
      active: false # a threshold (allowedDuplications: 2); the 13 places it finds are right too, as the app's `TW -> "zh-TW"` in the table of a language's tag
    TooManyFunctions:
      active: false # a threshold (allowedFunctionsPerFile: 11)
  coroutines:
    excludes: ['**/*.generated.kt']
    CoroutineLaunchedInTestWithoutRunTest:
      active: true
    GlobalCoroutineUsage:
      active: true
    InjectDispatcher:
      active: true
      # a test leaves its virtual-time dispatcher for a real one on purpose; the one type that provides the dispatchers
      # takes them as its constructor's defaults, which the rule allows
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**', '**/androidHostTest/**']
    MissingStackTraceRecoverable:
      active: false # needs what this design does not have: kotlinx.coroutines' debug agent, alone under which a stack trace is recovered by copying an exception; by its trial it refuses right code, 7 places in the app and 7 in one-rpc, as `private class ChecksumMismatch(message: String) : Exception(message)`, which keeps its message
    RedundantSuspendModifier:
      active: true
    SleepInsteadOfDelay:
      active: true
    SuspendFunInFinallySection:
      active: true
    SuspendFunSwallowedCancellation:
      active: true
    SuspendFunWithCoroutineScopeReceiver:
      active: false # by its trial refuses right code: 7 places in the app, all in tests, as `private suspend fun TestScope.signedInAsA(…)`, the way a test's helpers take runTest's scope
    SuspendFunWithFlowReturnType:
      active: true
  empty-blocks:
    excludes: ['**/*.generated.kt']
    EmptyCatchBlock:
      active: true
    EmptyClassBlock:
      active: true
    EmptyDefaultConstructor:
      active: true
    EmptyDoWhileBlock:
      active: true
    EmptyElseBlock:
      active: true
    EmptyFinallyBlock:
      active: true
    EmptyForBlock:
      active: true
    EmptyFunctionBlock:
      active: true
    EmptyIfBlock:
      active: true
    EmptyInitBlock:
      active: true
    EmptyKotlinFile:
      active: true
    EmptySecondaryConstructor:
      active: true
    EmptyTryBlock:
      active: true
    EmptyWhenBlock:
      active: true
    EmptyWhileBlock:
      active: true
  exceptions:
    excludes: ['**/*.generated.kt']
    ErrorUsageWithThrowable:
      active: true
    ExceptionRaisedInUnexpectedLocation:
      active: true
    InstanceOfCheckForException:
      active: true
    NotImplementedDeclaration:
      active: true
    ObjectExtendsThrowable:
      active: true
    PrintStackTrace:
      active: true
    RethrowCaughtException:
      active: true
    ReturnFromFinally:
      active: true
    SwallowedException:
      active: true
      # the default also lets `catch (_: E)` pass
      allowedExceptionNameRegex: 'ignore.*|expected.*'
    ThrowingExceptionFromFinally:
      active: true
    ThrowingExceptionInMain:
      active: false # it would refuse a `main` that throws, which is how a program stops and says what is wrong: no fault (0 places)
    ThrowingExceptionsWithoutMessageOrCause:
      active: true
    ThrowingNewInstanceOfSameException:
      active: true
    TooGenericExceptionCaught:
      active: true
      # RuntimeException is caught on purpose: Android throws it across IPC, and an exception leaving a library's thread
      # ends the host app; a test may catch anything to assert on it
      exceptionNames: ['Error', 'Exception', 'Throwable']
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**']
    TooGenericExceptionThrown:
      active: true
  naming:
    excludes: ['**/*.generated.kt']
    BooleanPropertyNaming:
      active: false # by its trial refuses right code: 63 places in the app, 16 in vigil, 4 in one-rpc, as `var closed = false`, whose type says it is a fact
    ClassNaming:
      active: true
    ConstructorParameterNaming:
      active: true
    EnumNaming:
      active: true
    ForbiddenClassName:
      active: false # needs a list of names to forbid, which none here has: it finds a class named as one of them, and the list is empty (0 places)
    FunctionNameMaxLength:
      active: false # a threshold (maximumFunctionNameLength: 30); by its trial it refuses right code, 620 places in the app, 129 in vigil, 104 in one-rpc, as the test `fun theSignedInUserIsBackOnTheNextLaunch()`, named for its behaviour
    FunctionNameMinLength:
      active: false # a threshold (minimumFunctionNameLength: 3); the 4 places it finds are right, as `fun of(exit: AndroidExit)`, a factory
    FunctionNaming:
      active: true
      # a test's name may hold underscores and spaces between backticks; a composable is named as the type it draws
      ignoreAnnotated: ['Composable']
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**']
    FunctionParameterNaming:
      active: true
    InvalidPackageDeclaration:
      active: true
    LambdaParameterNaming:
      active: true
    MatchingDeclarationName:
      active: true
    MemberNameEqualsClassName:
      active: true
    NoNameShadowing:
      active: true
    NonBooleanPropertyPrefixedWithIs:
      active: false # by its trial refuses right code: 23 places in the app, as `val isOnline: StateFlow<Boolean>`, named for the fact it holds
    ObjectPropertyNaming:
      active: true
      # the default lets a camelCase const pass
      constantPattern: '[A-Z][_A-Z0-9]*'
    PackageNaming:
      active: true
    TopLevelPropertyNaming:
      active: true
    VariableMaxLength:
      active: false # a threshold (maximumVariableNameLength: 64)
    VariableMinLength:
      active: false # a threshold (minimumVariableNameLength: 1)
    VariableNaming:
      active: true
  performance:
    excludes: ['**/*.generated.kt']
    SpreadOperator:
      active: true
    UnnecessaryInitOnArray:
      active: true
    UnnecessaryPartOfBinaryExpression:
      active: true
    UnnecessarySubjectlessWhen:
      active: true
    UnnecessaryTemporaryInstantiation:
      active: true
    UnnecessaryTypeCasting:
      active: true
  potential-bugs:
    excludes: ['**/*.generated.kt']
    AvoidReferentialEquality:
      active: true
    CastNullableToNonNullableType:
      active: true
    CastToNullableType:
      active: true
    Deprecation:
      active: true
    ElseCaseInsteadOfExhaustiveWhen:
      active: true
      # code that is generated or shipped as source is compiled against whichever version of a library its user has, and
      # a `when` made exhaustive over a sealed class of the library's stops compiling once the library adds a subtype:
      # there the `else` is right
      ignoredSubjectTypes: ['kotlinx.serialization.descriptors.SerialKind']
    EqualsAlwaysReturnsTrueOrFalse:
      active: true
    EqualsWithHashCodeExist:
      active: true
    EqualsWithHashCodeUseSameFields:
      active: true
    ExitOutsideMain:
      active: true
    ExplicitGarbageCollectionCall:
      active: true
    HasPlatformType:
      active: true
    IgnoredJavaDefaultMethod:
      active: true
    IgnoredReturnValue:
      active: true
    ImplicitDefaultLocale:
      active: true
    ImplicitUnitReturnType:
      active: true
    InvalidRange:
      active: true
    LateinitUsage:
      active: false # by its trial refuses right code: 3 places in the app, as `private lateinit var player: ExoPlayer` in a service, made in onCreate as Android's lifecycle asks
    MissingPackageDeclaration:
      active: true
    MissingSuperCall:
      active: true
    NullCheckOnMutableProperty:
      active: true
    NullableToStringCall:
      active: false # by its trial refuses right code: 13 places in the app, 9 in one-rpc, 6 in vigil, as the app's log line `"op=playback action=error asset=${playerController.currentAssetIdState.value}"`, where "null" is the value to print
    PropertyUsedBeforeDeclaration:
      active: false # by its trial refuses right code: 13 places in vigil, 7 in the app, as vigil's `fun random() = SpanIds(hex(TRACE_ID_BYTES), hex(SPAN_ID_BYTES))`, a function above the const it reads that runs long after the initialization
    UnconditionalJumpStatementInLoop:
      active: true
    UnnamedParameterUse:
      active: false # by its trial refuses right code: 363 places in the app, 124 in one-rpc, 102 in vigil, as the app's `moveBy(Offset(200f, 0f))` and vigil's `renameOrThrow(tmp, file)`, whose arguments say themselves
    UnnecessaryNotNullCheck:
      active: true
    UnnecessaryNotNullOperator:
      active: true
    UnnecessarySafeCall:
      active: true
    UnreachableCatchBlock:
      active: true
    UnreachableCode:
      active: true
    UnsafeCallOnNullableType:
      active: true
      # the default lets a test write !!, whose failure is a NullPointerException that names nothing:
      # checkNotNull(value) { "what" } says what was missing
      excludes: ['**/*.generated.kt']
    UnsafeCast:
      active: true
    UnusedUnaryOperator:
      active: true
    UselessPostfixExpression:
      active: true
    WrongEqualsTypeParameter:
      active: true
  standard-library:
    excludes: ['**/*.generated.kt']
    AlsoCouldBeApply:
      active: true
    ArrayPrimitive:
      active: true
    CharArrayToStringCall:
      active: true
    CouldBeSequence:
      active: false # a threshold (allowedOperations: 2)
    DontDowncastCollectionTypes:
      active: true
    DoubleMutabilityForCollection:
      active: true
    ForEachOnRange:
      active: true
    IteratorHasNextCallsNextMethod:
      active: true
    IteratorNotThrowingNoSuchElementException:
      active: true
    MapGetWithNotNullAssertionOperator:
      active: true
    MissingUseCall:
      active: false # by its trial refuses right code: 25 places in the app, 12 in vigil, as the app's `answer.body.toResponseBody(…)`, whose close is the caller's, and vigil's `out = FileOutputStream(current)`, kept open to be closed at the next batch
    MultilineRawStringIndentation:
      active: false # ktfmt's layout: it leaves the lines of a raw string as they are written, and they are the string's content (2 places in one-rpc, the `{` and `}` of a JSON template at 20 columns)
    NestedScopeFunctions:
      active: false # a threshold (allowedDepth: 1)
    RedundantHigherOrderMapUsage:
      active: true
    ReplaceSafeCallChainWithRun:
      active: false # by its trial refuses right code: 30 places in the app, 8 in vigil, 2 in one-rpc, as `offer?.logins?.map { it.kind }`, which reads as it is
    TrimMultilineRawString:
      active: true
    UnnecessaryAny:
      active: true
    UnnecessaryApply:
      active: true
    UnnecessaryFilter:
      active: true
    UnnecessaryLet:
      active: true
    UnnecessaryReversed:
      active: true
    UseAnyOrNoneInsteadOfFind:
      active: true
    UseCheckNotNull:
      active: true
    UseCheckOrError:
      active: true
    UseEmptyCounterpart:
      active: true
    UseIfEmptyOrIfBlank:
      active: true
    UseIsNullOrEmpty:
      active: true
    UseLet:
      active: true
    UseOrEmpty:
      active: true
    UseRequire:
      active: true
    UseRequireNotNull:
      active: true
    UseSumOfInsteadOfFlatMapSize:
      active: true
    UselessCallOnNotNull:
      active: true
  style:
    excludes: ['**/*.generated.kt']
    AbstractClassCanBeConcreteClass:
      active: true
    AbstractClassCanBeInterface:
      active: true
    AvoidDollarLiteralInterpolation:
      active: false # needs what this design does not have: multi-dollar interpolation, which vigil's Kotlin 2.2 gives only behind a compiler flag OneGate does not set (1 place in one-rpc, `${'$'}`)
    BracesOnIfStatements:
      active: true
      singleLine: 'consistent'
      multiLine: 'always'
    BracesOnWhenStatements:
      active: true
    CanBeNonNullable:
      active: true
    CascadingCallWrapping:
      active: false # ktfmt's layout: it decides where a chain of calls breaks
    ClassOrdering:
      active: false # by its trial refuses right code: 40 places in the app, 18 in vigil, 6 in one-rpc, as vigil's `private const val TRACE_ID_BYTES = 16` below the methods that read it
    CollapseAnnotationUseSiteTargets:
      active: true
    CollapsibleIfStatements:
      active: true
    DataClassContainsFunctions:
      active: false # by its trial refuses right code: 6 places in vigil, 2 in the app, as vigil's `data class Dropped` with its `operator fun plus` and `isEmpty()`, the value's arithmetic
    DataClassShouldBeImmutable:
      active: true
    DestructuringDeclarationWithTooManyEntries:
      active: true
    DoubleNegativeExpression:
      active: true
    DoubleNegativeLambda:
      active: true
    EqualsNullCall:
      active: true
    EqualsOnSignatureLine:
      active: false # ktfmt's layout: it decides where a signature breaks
    ExplicitCollectionElementAccessMethod:
      active: true
    ExplicitItLambdaMultipleParameters:
      active: true
    ExplicitItLambdaParameter:
      active: true
    ExpressionBodySyntax:
      active: true
    ForbiddenAnnotation:
      active: true
    ForbiddenComment:
      active: true
    ForbiddenImport:
      active: false # needs a list of imports to forbid, which none here has: it finds an import of the list, and the list is empty (0 places)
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
    ForbiddenNamedParam:
      active: false # needs a list of methods whose named parameters to forbid, which none here has (0 places)
    ForbiddenOptIn:
      active: false # needs a list of marker classes to forbid, which none here has (0 places)
    ForbiddenSuperclass:
      active: false # needs a list of parent classes to forbid, which none here has (0 places)
    ForbiddenSuppress:
      active: false # needs a list of rule names to refuse in a @Suppress, which OneGate's own look (suppressions(in:), Sources/OneGate/Standard.swift) needs not: it refuses each suppression of a detekt rule's name, whatever the list
    ForbiddenVoid:
      active: true
    FunctionOnlyReturningConstant:
      active: true
    LoopWithTooManyJumpStatements:
      active: true
      # a count of what one loop does, not of a declaration's size: on, as the other counts of a shape are
    MagicNumber:
      active: false # by its trial refuses right code: 27 places in the app, 9 in vigil, 5 in one-rpc, each a number its place names, as `response.status != 200`, `delay(1000)` and `compress(…, 85, …)`
    MandatoryBracesLoops:
      active: true
    MaxChainedCallsOnSameLine:
      active: false # ktfmt's layout: it decides whether a chain of calls fits on one line
    MaxLineLength:
      active: false # a line's width shapes text for a reader, and ktfmt lays out every line: it writes past 100 columns what it cannot break (a long string, a trailing comma after one), which this rule would refuse
    MayBeConstant:
      active: true
    ModifierOrder:
      active: true
    MultilineLambdaItParameter:
      active: false # by its trial refuses right code: 43 places in the app, 7 in vigil, 4 in one-rpc, as vigil's `batch.records.map { … }` over three lines, whose `it` is the record the receiver's type names
    NestedClassesVisibility:
      active: true
    NewLineAtEndOfFile:
      active: true
    NoTabs:
      active: true
    NullableBooleanCheck:
      active: true
    ObjectLiteralToLambda:
      active: true
    OneTopLevelClassOrObjectPerFile:
      active: false # by its trial refuses right code: 31 places in the app, 10 in vigil, 5 in one-rpc, as the app's Navigation.kt, which holds its six private route types together
    OptionalAbstractKeyword:
      active: true
    OptionalUnit:
      active: true
    ProtectedMemberInFinalClass:
      active: true
    RangeUntilInsteadOfRangeTo:
      active: true
    RedundantConstructorKeyword:
      active: true
    RedundantExplicitOperatorCall:
      active: true
    RedundantExplicitType:
      active: true
    RedundantVisibilityModifier:
      active: false # contradicts explicitApi(), which the init script asks of every library module and the compiler then asks `public` of each public declaration (19 places in one-rpc, 9 in vigil)
    ReturnCount:
      active: false # a threshold (max: 2)
    SafeCast:
      active: true
    SerialVersionUIDInSerializableClass:
      active: true
    SpacingAfterPackageAndImports:
      active: false # ktfmt's layout: it decides the blank lines around the package and the imports
    StringShouldBeRawString:
      active: true
    ThrowsCount:
      active: false # a threshold (max: 2)
    TrailingWhitespace:
      active: false # ktfmt's layout: it removes the trailing whitespace
    UnderscoresInNumericLiterals:
      active: false # by its trial refuses right code: 22 places in the app, 5 in one-rpc, as the `42000L` a test compares and one-rpc's `9007199254740992.0`, 2^53, whose digits are the point
    UnnecessaryBackticks:
      active: true
    UnnecessaryBracesAroundTrailingLambda:
      active: true
    UnnecessaryChainedSafeCall:
      active: true
    UnnecessaryCompanionObjectAccess:
      active: true
    UnnecessaryFullyQualifiedName:
      active: false # by its trial refuses right code: 45 places in one-rpc, 19 in vigil, 17 in the app, as `@file:OptIn(kotlin.time.ExperimentalTime::class)`, which takes a fully qualified name as a file annotation stands before the imports
    UnnecessaryInheritance:
      active: true
    UnnecessaryInnerClass:
      active: true
    UnnecessaryParentheses:
      active: true
      # the parentheses of an unclear precedence stay, as `(a && b) || c`: they say what the reader would else guess
      allowForUnclearPrecedence: true
    UnusedImport:
      active: true
    UnusedParameter:
      active: true
    UnusedPrivateClass:
      active: true
    UnusedPrivateFunction:
      active: true
    UnusedPrivateProperty:
      active: true
    UnusedVariable:
      active: true
    UseArrayLiteralsInAnnotations:
      active: true
    UseDataClass:
      active: false # by its trial refuses right code: 14 places in the app, 6 in vigil, 3 in one-rpc, as vigil's `private class Held(val file: File, var count: Long)`, a counter that is no value and that data would give equals
    UseIfInsteadOfWhen:
      active: true
    UtilityClassWithPublicConstructor:
      active: true
    VarCouldBeVal:
      active: true
    WildcardImport:
      active: true
      # the default lets java.util.* pass
      excludeImports: []
  """#

/// What Gradle runs first, given by `gradle(_:)`: OneGate's detekt configuration and compiler options set on every
/// project after its own build file, so a project neither sets nor overrides them.
private let gradleInitScript = #"""
  // OneGate's standard, set on every project of the build once every project's own build file and afterEvaluate have
  // run, each value then held so a later change fails the build: detekt reads OneGate's configuration alone, on top of
  // detekt's defaults and with every rule on but what it says off, with no baseline, no finding let pass and nothing
  // excluded, and every Kotlin compilation reports every warning as an error.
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
        hold(task.allRules, true)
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
/// Where OneGate's detekt is kept, which `detekt(reading:…)`'s words name.
private var detektJar: String { Jar.detekt.kept(in: jarFolder) }

/// Writes the files words name that are OneGate's, and fetches OneGate's detekt where the words name where it is kept, as
/// a program is started with them: the words are made before, with nothing to fail.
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
  if words.contains(detektJar) { _ = try Jar.detekt.fetched(into: jarFolder) }
}

/// The words that run Gradle by the project's wrapper with OneGate's init script first. `./gradlew` is the folder's
/// own, so the words start in the Gradle project's folder, never with `-p` from elsewhere. A gate starts Gradle no other way, and gives it no init script of its own.
package func gradle(_ arguments: [String]) -> [String] {
  ["./gradlew", "--init-script", initScriptFile] + arguments
}

/// The words that run detekt's own program, for a project no app builds with Gradle (a library an app takes as source):
/// OneGate's configuration on top of detekt's defaults with every rule on but what it says off, every rule resolving
/// types against `classpath`, by the JDK at `jdkHome`. `input` and `classpath` each take several paths separated by `:`,
/// read in that order: a source set that declares what another declares (a runtime source set and main) is read as
/// Gradle compiles them, in runs of its own. The jar is named where it is kept and fetched as the program starts
/// (writeStandardFiles(namedIn:)), so the words are made with nothing to fail, as `gradle(_:)`'s are.
package func detekt(reading input: String, classpath: String, jdkHome: String, jvmTarget: String)
  -> [String]
{
  [
    "java", "-jar", detektJar,
    "--input", input,
    "--analysis-mode", "full", "--config",
    detektFile,
    "--build-upon-default-config", "--all-rules", "--classpath", classpath, "--jdk-home", jdkHome,
    "--jvm-target", jvmTarget,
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
      // --config, a compiler argument, a main class) changes what detekt checks
      let shape = [
        "-jar", nil, "--input", nil, "--analysis-mode", "full", "--config", detektFile,
        "--build-upon-default-config", "--all-rules",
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
