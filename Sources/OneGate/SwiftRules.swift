import Foundation
import SwiftParser
import SwiftSyntax

/// What the syntax of a Swift file answers and neither the compiler nor swift-format asks, each finding as
/// `file:line: what is there [rule]` with its fix on the next line.
/// `builtOnMacOS` where the gate's systems hold macOS, whose SDK refuses what Linux's lets pass, and `builtOnLinux` where
/// they hold Linux.
func refuseWhatTheSwiftRulesFind(
  _ files: [String], repository: String, builtOnMacOS: Bool, builtOnLinux: Bool
) throws {
  // no rule in force hangs on a file's target, so SwiftPM is asked of nothing
  let (findings, notRead) = try whatTheSwiftRulesFind(
    SwiftRule.of(.refused), in: files, repository: repository, builtOnMacOS: builtOnMacOS,
    builtOnLinux: builtOnLinux, describedBy: PackagesDescribed())
  try refuseTogether([
    {
      if !notRead.isEmpty {
        throw Refused(
          "\(notRead.joined(separator: " ")) is no text in UTF-8: write it in UTF-8")
      }
    },
    {
      if !findings.isEmpty {
        throw Refused(
          "\(findings.joined(separator: "\n"))\nOneGate's rules on Swift's syntax report the above")
      }
    },
  ])
}

/// The rules that find another thing, or write another mend, in a file of a target that tests alone are built of.
private let rulesOfTestSupport: [SwiftRule] = [
  .noCrashInTestSupport, .programWrittenByAChild, .noAssert, .hostNameIsTheKernels,
]

/// The rules that find nothing where the gate does not build on Linux.
private let rulesOfLinux: [SwiftRule] = [.testCompiledOnLinux, .programWrittenByAChild]

/// What `rules` find in `files`, and which of them are no text in UTF-8. A package whose targets SwiftPM does not tell is a
/// finding of its own, and its files are read as a program's. `test-compiled-on-linux` finds only in a file of a test
/// target of a package, and it and `program-written-by-a-child` find nothing where the gate does not build on Linux.
func whatTheSwiftRulesFind(
  _ rules: [SwiftRule], in files: [String], repository: String, builtOnMacOS: Bool,
  builtOnLinux: Bool, describedBy packages: PackagesDescribed
) throws -> (findings: [String], notRead: [String]) {
  let rules = builtOnLinux ? rules : rules.filter { !rulesOfLinux.contains($0) }
  let ofTestSupport = rules.filter(rulesOfTestSupport.contains)
  // those that find another thing in a file that SwiftPM builds as a test's
  let ofTestTargets = rules.filter(rulesOfLinux.contains)
  let read = try fromEachText(files, in: repository) { file, text in
    // parsed once for both, as that is what takes the time
    let tree = Parser.parse(source: text)
    let found = swiftFindings(
      in: tree, of: file, builtOnMacOS: builtOnMacOS, by: rules, onlyTestsDependOn: nil)
    return (
      found: found,
      hangsOnItsTarget: namesWhatTestSupportIsAskedOf(text)
        && hangsOnItsTarget(tree, of: file, by: ofTestSupport),
      // what is found besides where the file is a test target's, as most files hold no #if and give no mode
      ofATestTarget: !ofTestTargets.isEmpty && namesWhatATestTargetIsAskedOf(text)
        ? swiftFindings(
          in: tree, of: file, builtOnMacOS: builtOnMacOS, by: ofTestTargets, onlyTestsDependOn: nil,
          isOfATestTarget: true
        ).filter { !found.contains($0) }
        : []
    )
  }
  let manifests = files.filter { ($0 as NSString).lastPathComponent == "Package.swift" }
  let (support, notTold) = try filesOfTargets(
    \.targetsOfTestsAlone, among: zip(files, read).filter { $1?.hangsOnItsTarget == true }.map(\.0),
    ofPackages: manifests, repository: repository, describedBy: packages)
  let (ofTests, testsNotTold) = try filesOfTargets(
    \.testTargets, among: zip(files, read).filter { $1?.ofATestTarget.isEmpty == false }.map(\.0),
    ofPackages: manifests, repository: repository, describedBy: packages)
  let supporting = support.keys.sorted()
  let foundInSupport = try fromEachText(supporting, in: repository) {
    swiftFindings(
      in: $1, of: $0, builtOnMacOS: builtOnMacOS, by: rules, onlyTestsDependOn: support[$0])
  }
  let found = zip(files, read).filter { support[$0.0] == nil }.compactMap { $1?.found }
  let foundInTests = zip(files, read).filter { ofTests[$0.0] != nil }.compactMap {
    $1?.ofATestTarget
  }
  return (
    (found + foundInSupport.compactMap(\.self) + foundInTests).flatMap(\.self)
      .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
      + notTold.map { manifest, error in
        "\(manifest): what tests alone depend on is not judged, as SwiftPM did not answer: \(error) "
          + "[\(ofTestSupport.map(\.rawValue).joined(separator: ", "))]\n  fix: mend the package until swift package "
          + "describe answers in its folder; until then its files are read as a program's, not as test support"
      }
      + testsNotTold.map { manifest, error in
        "\(manifest): which files are a test target's is not known, as SwiftPM did not answer: \(error) "
          + "[\(ofTestTargets.map(\.rawValue).joined(separator: ", "))]\n  fix: mend the package until swift package "
          + "describe answers in its folder"
      },
    zip(files, read).filter { $1 == nil }.map(\.0).sorted()
  )
}

/// Whether a stop, an assert, a host or a mode may be named there: most files name none, and are not walked for it.
private func namesWhatTestSupportIsAskedOf(_ text: String) -> Bool {
  ["fatalError", "precondition", "assert", "hostName", "Host", "posixPermissions", "chmod"]
    .contains { text.contains($0) }
}

private func namesWhatATestTargetIsAskedOf(_ text: String) -> Bool {
  ["#if", "posixPermissions", "chmod"].contains { text.contains($0) }
}

/// Whether `rules` say another thing of the file where tests alone are built of its target.
private func hangsOnItsTarget(
  _ tree: SourceFileSyntax, of file: String, by rules: [SwiftRule]
) -> Bool {
  func found(onlyTestsDependOn target: String?) -> [String] {
    swiftFindings(
      in: tree, of: file, builtOnMacOS: true, by: rules, onlyTestsDependOn: target)
  }
  return !rules.isEmpty && found(onlyTestsDependOn: nil) != found(onlyTestsDependOn: "its target")
}

/// A finding before its file and its rule are written beside it: its line, what is wrong there, and its mend.
typealias FoundInSwift = (line: Int, what: String, fix: String)

/// The findings of one file, those of the rules that walk the tree by themselves after the others'. All rules are asked
/// where none are named, those that are coming too. `target` is the file's, where only test targets depend on that, and
/// `isOfATestTarget` where SwiftPM builds it as a test's.
func swiftFindings(
  in text: String, of file: String, builtOnMacOS: Bool,
  by rules: [SwiftRule] = SwiftRule.allCases, onlyTestsDependOn target: String? = nil,
  isOfATestTarget: Bool = false
) -> [String] {
  swiftFindings(
    in: Parser.parse(source: text), of: file, builtOnMacOS: builtOnMacOS, by: rules,
    onlyTestsDependOn: target, isOfATestTarget: isOfATestTarget)
}

private func swiftFindings(
  in tree: SourceFileSyntax, of file: String, builtOnMacOS: Bool, by rules: [SwiftRule],
  onlyTestsDependOn target: String?, isOfATestTarget: Bool = false
) -> [String] {
  let reader = SwiftRules(
    file: file, tree: tree, builtOnMacOS: builtOnMacOS, rules: rules, onlyTestsDependOn: target,
    isOfATestTarget: isOfATestTarget)
  reader.walk(tree)
  reader.findWhatWalksByItself(in: tree)
  return reader.findings
}

/// OneGate's own rules on Swift's syntax, by the name a finding gives in its brackets, in the order the README lists
/// them.
enum SwiftRule: String, CaseIterable {
  case oneConditionPerExpect = "one-condition-per-expect"
  case testDecides = "test-decides"
  case noCrashInTests = "no-crash-in-tests"
  case noCrashInTestSupport = "no-crash-in-test-support"
  case errorIsNamed = "error-is-named"
  case skipSaysWhy = "skip-says-why"
  case testCompiledOnLinux = "test-compiled-on-linux"
  case programWrittenByAChild = "program-written-by-a-child"
  case stopSaysWhy = "stop-says-why"
  case noAssert = "no-assert"
  case entryCatches = "entry-catches"
  case environmentAtEntry = "environment-at-entry"
  case argumentsAtEntry = "arguments-at-entry"
  case sharingIsChecked = "sharing-is-checked"
  case oneOwner = "one-owner"
  case warningStaysAnError = "warning-stays-an-error"
  case escapeByScalars = "escape-by-scalars"
  case folderListIsSorted = "folder-list-is-sorted"
  case hostNameIsTheKernels = "host-name-is-the-kernels"
  case swiftTesting = "swift-testing"
  case noCVarargs = "no-c-varargs"
  case failureSaysWhy = "failure-says-why"

  /// A rule is refused but where it is said here to be coming.
  var stage: StageOfARule {
    switch self {
    case .noCrashInTestSupport, .errorIsNamed, .skipSaysWhy, .testCompiledOnLinux,
      .programWrittenByAChild, .noAssert, .entryCatches, .argumentsAtEntry, .oneOwner,
      .warningStaysAnError, .escapeByScalars,
      .folderListIsSorted, .hostNameIsTheKernels, .failureSaysWhy:
      .coming
    default: .refused
    }
  }

  static func of(_ stage: StageOfARule) -> [Self] { allCases.filter { $0.stage == stage } }
}

/// What stands in no other declaration, that of each clause of an `#if` too.
func itemsOfTheFile(_ statements: CodeBlockItemListSyntax) -> [CodeBlockItemSyntax.Item] {
  statements.flatMap { statement -> [CodeBlockItemSyntax.Item] in
    guard let condition = statement.item.as(IfConfigDeclSyntax.self) else {
      return [statement.item]
    }
    return condition.clauses.flatMap { clause -> [CodeBlockItemSyntax.Item] in
      guard case .statements(let inside)? = clause.elements else { return [] }
      return itemsOfTheFile(inside)
    }
  }
}

func named(_ name: String, in attributes: AttributeListSyntax) -> Bool {
  attributes.contains {
    $0.as(AttributeSyntax.self).map { chainOnOneLine($0.attributeName) }?
      .split(separator: ".").last == name[...]
  }
}

/// A name, a type or a chain of members and calls as it is written on one line, however many it stands on, by which a rule
/// knows it: `ProcessInfo.processInfo` for `ProcessInfo`, a line's end and `.processInfo`. What stands between two parts, a
/// comment too, is one space, and nothing beside a dot and within a bracket. `onOneLine` is for code that a mend repeats.
func chainOnOneLine(_ node: some SyntaxProtocol) -> String {
  let opens: [TokenKind] = [.period, .leftParen, .leftSquare, .leftAngle]
  let closes: [TokenKind] = [.period, .rightParen, .rightSquare, .rightAngle, .comma]
  var text = ""
  var last: TokenSyntax?
  for token in node.tokens(viewMode: .sourceAccurate) {
    if let last, !(last.trailingTrivia + token.leadingTrivia).isEmpty,
      !opens.contains(last.tokenKind), !closes.contains(token.tokenKind)
    {
      text += " "
    }
    text += token.text
    last = token
  }
  return text
}

private func modulesImported(_ tree: SourceFileSyntax) -> [String] {
  itemsOfTheFile(tree.statements).compactMap {
    $0.as(ImportDeclSyntax.self)?.path.first?.name.identifier?.name
  }
}

/// Whether the file is a test's, as swift-format tells one whose force unwraps it lets stand.
func importsATestFramework(_ tree: SourceFileSyntax) -> Bool {
  let imported = modulesImported(tree)
  return imported.contains("XCTest") || imported.contains("Testing")
}

/// The outermost function around the node, where neither it nor one within it is a `@Test`.
func helperOfTests(around node: some SyntaxProtocol) -> String? {
  var above = node.parent
  var helper: String?
  while let here = above {
    if let function = here.as(FunctionDeclSyntax.self) {
      if named("Test", in: function.attributes) { return nil }
      helper = function.name.text
    }
    above = here.parent
  }
  return helper
}

private final class SwiftRules: SyntaxVisitor {
  private(set) var findings: [String] = []
  private let file: String
  private let converter: SourceLocationConverter
  private let tests: Bool
  private let isInATestsFolder: Bool
  /// The file's target, where only test targets depend on that.
  private let targetOfTestsAlone: String?
  /// Whether the file's statements are the program: a main.swift, a script that a `#!` starts, or any other whose top level
  /// holds a statement or an expression, which the compiler takes of no other file.
  private let isMain: Bool
  private let xcTest: Bool
  private let readsTheEnvironment: Bool
  private let builtOnMacOS: Bool
  private let rules: [SwiftRule]
  private let isOfATestTarget: Bool
  /// The declarations that `test-compiled-on-linux` has told of, as a suite holds several tests.
  private var toldAsNotCompiled: Set<SyntaxIdentifier> = []

  init(
    file: String, tree: SourceFileSyntax, builtOnMacOS: Bool, rules: [SwiftRule],
    onlyTestsDependOn target: String?, isOfATestTarget: Bool
  ) {
    self.isOfATestTarget = isOfATestTarget
    self.file = file
    targetOfTestsAlone = target
    self.rules = rules
    self.builtOnMacOS = builtOnMacOS
    converter = SourceLocationConverter(fileName: file, tree: tree)
    let imported = modulesImported(tree)
    xcTest = imported.contains("XCTest")
    tests = importsATestFramework(tree)
    let folders = file.split(separator: "/").map(String.init)
    let name = folders.last ?? file
    isMain = name == "main.swift" || tree.shebang != nil || Self.holdsAStatement(tree)
    isInATestsFolder = folders.dropLast().contains { $0.hasSuffix("Tests") }
    readsTheEnvironment =
      tests || isInATestsFolder || isMain
      || ["Environment.swift", "Package.swift"].contains(name)
      || Self.holdsAnEntry(tree)
    super.init(viewMode: .sourceAccurate)
  }

  private static func holdsAStatement(_ tree: SourceFileSyntax) -> Bool {
    itemsOfTheFile(tree.statements).contains { item in
      switch item {
      case .decl: false
      case .stmt: true
      // #Preview { … } declares something, which the parser cannot tell
      case .expr(let expression): !expression.is(MacroExpansionExprSyntax.self)
      }
    }
  }

  private static func holdsAnEntry(_ tree: SourceFileSyntax) -> Bool {
    itemsOfTheFile(tree.statements).contains { item in
      guard let attributes = item.asProtocol((any WithAttributesSyntax).self)?.attributes
      else { return false }
      return named("main", in: attributes)
    }
  }

  private func refuse(_ node: some SyntaxProtocol, _ what: String, rule: SwiftRule, fix: String) {
    refuse(
      line: converter.location(for: node.positionAfterSkippingLeadingTrivia).line, what, rule: rule,
      fix: fix)
  }

  private func refuse(line: Int, _ what: String, rule: SwiftRule, fix: String) {
    guard rules.contains(rule) else { return }
    findings.append("\(file):\(line): \(what) [\(rule.rawValue)]\n  fix: \(fix)")
  }

  // MARK: The rules of a file of their own

  func findWhatWalksByItself(in tree: SourceFileSyntax) {
    let isATest = tests || isInATestsFolder
    find(.errorIsNamed) { expectationsOfAnyError(in: tree, converter: converter) }
    find(.skipSaysWhy) { tests ? testsLeftOutWithNoWords(in: tree, converter: converter) : [] }
    // a program that stands among tests is none, and what SwiftPM builds as a test's is one wherever it stands
    let isOfTests =
      tests || isInATestsFolder && !isMain && !Self.holdsAnEntry(tree)
      || targetOfTestsAlone != nil
    find(.programWrittenByAChild) {
      (isOfTests || isOfATestTarget)
        // the fault is Linux's, and the body of an exit test runs in a process of its own, in which no other test
        // starts a child
        && !Self.importsAModuleOfApplesAlone(tree)
        ? programsWrittenInTheProcess(
          in: tree, converter: converter,
          isInAnExitTest: { self.isInAnExitTest($0) },
          isLeftOutOnLinux: { Self.isLeftOut($0, on: "Linux") }) : []
    }
    find(.noAssert) {
      isATest
        ? []
        : assertsOfADebugBuild(
          in: tree, isTestSupport: targetOfTestsAlone != nil, converter: converter)
    }
    find(.entryCatches) {
      errorsThatLeaveTheEntry(in: tree, isMain: isMain, converter: converter)
    }
    find(.oneOwner) { locksWithNoOneOwner(in: tree, isATest: isATest, converter: converter) }
    find(.escapeByScalars) { quotesEscapedByCharacters(in: tree, converter: converter) }
    find(.folderListIsSorted) {
      foldersListedInTheSystemsOrder(in: tree, converter: converter)
    }
    find(.hostNameIsTheKernels) {
      // a program that stands among tests has no function that uses it, and may end itself
      hostNamesAskedOfFoundation(in: tree, isOfTests: isOfTests, converter: converter)
    }
    find(.failureSaysWhy) { failuresThatPrintAValueAlone(in: tree, converter: converter) }
  }

  private func find(_ rule: SwiftRule, _ found: () -> [FoundInSwift]) {
    guard rules.contains(rule) else { return }
    for (line, what, fix) in found() { refuse(line: line, what, rule: rule, fix: fix) }
  }

  // MARK: XCTest

  override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
    if node.path.first?.name.identifier?.name == "XCTest",
      !file.split(separator: "/").dropLast().contains(where: { $0.hasSuffix("UITests") })
    {
      refuse(
        node, "XCTest is imported outside a folder named …UITests", rule: .swiftTesting,
        fix:
          "write the tests with Swift Testing (import Testing, @Test, #expect); XCTest is for an app's UI tests, "
          + "which XCUIApplication needs, in a folder whose name ends in UITests")
    }
    let isPreconcurrency = node.attributes.contains {
      $0.as(AttributeSyntax.self).map(Self.name) == "preconcurrency"
    }
    if isPreconcurrency {
      refuse(
        node,
        "@preconcurrency import has the compiler only warn of what threads share of the module's",
        rule: .sharingIsChecked,
        fix:
          "delete the attribute, and use what the compiler then names on one actor alone, or \(fixOfSharedState)"
      )
    }
    return .visitChildren
  }

  // MARK: What the program was started with

  private func refuseEnvironment(_ node: some SyntaxProtocol, _ read: String) {
    guard !readsTheEnvironment else { return }
    refuse(
      node, "\(read) outside the program's entry", rule: .environmentAtEntry,
      fix:
        "read it in main.swift or the file of the @main type and pass the value down; a target that starts programs "
        + "and so needs the whole of it reads it in a file named Environment.swift")
  }

  private static let whereTheFolderChanges =
    ", and where the program changes its folder (changeCurrentDirectoryPath) before the call, the one it is in then"

  private func refuseArguments(
    _ node: some SyntaxProtocol, _ read: String, type: String, told: String = ""
  ) {
    guard !readsTheEnvironment else { return }
    refuse(
      node,
      "\(read) outside the program's entry, so no test can give this another, and it changes with who starts the program",
      rule: .argumentsAtEntry,
      fix:
        "take it as a parameter of type \(type), and read it in main.swift or the file of the @main type, "
        + "which passes it down\(told); a target that starts programs may read it in a file named Environment.swift"
    )
  }

  override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
    // the name first, as the text of what stands before it is built anew for each member access of a file
    let name = node.declName.baseName.text
    guard ["environment", "arguments", "currentDirectoryPath"].contains(name),
      let base = node.base.map(chainOnOneLine)
    else { return .visitChildren }
    if name == "environment",
      base.contains(/(?:^|\.)ProcessInfo(?:\.processInfo|\(\))$/)
    {
      refuseEnvironment(node, "\(base).environment is read")
    }
    if name == "arguments",
      base.contains(
        /^(?:Swift\.)?CommandLine$|^(?:Foundation\.)?ProcessInfo(?:\.processInfo|\(\))$/)
    {
      refuseArguments(node, "\(base).arguments is read", type: "[String]")
    }
    if name == "currentDirectoryPath",
      base.contains(/^(?:Foundation\.)?FileManager(?:\.default|\(\))$/)
    {
      refuseArguments(
        node, "\(base).currentDirectoryPath is read", type: "String",
        told: Self.whereTheFolderChanges
      )
    }
    return .visitChildren
  }

  // MARK: What turns the compiler's check of sharing off

  override func visit(_ node: AttributeSyntax) -> SyntaxVisitorContinueKind {
    if Self.name(of: node) == "unchecked" {
      refuse(
        node, "@unchecked Sendable has the compiler check none of what threads share",
        rule: .sharingIsChecked,
        fix:
          "delete it. A C pointer is held in a private nonisolated(unsafe) let db: OpaquePointer of a @safe final "
          + "class: Sendable; what one task uses is no Sendable, and is given over as a sending parameter; where the "
          + "system's class itself makes a subclass say it (JSONDecoder, Operation), write no subclass but a type that "
          + "holds the system's object. For any other state, \(fixOfSharedState)")
    }
    refuseWarningTakenBack(by: node)
    return .visitChildren
  }

  private static func name(of attribute: AttributeSyntax) -> String {
    String(chainOnOneLine(attribute.attributeName).unicodeScalars.filter { $0 != "`" })
  }

  /// Swift's `@diagnose(<group>, as: <behavior>, reason: "…")`: the compiler takes these arguments in this order alone, the
  /// group and the behavior each a bare word. One that keeps an error an error stands, and so does one whose reason says
  /// something, as whether what warns can be mended is not in the syntax.
  private func refuseWarningTakenBack(by node: AttributeSyntax) {
    guard Self.name(of: node) == "diagnose",
      case .argumentList(let given)? = node.arguments,
      let first = given.first, first.label == nil, let group = Self.bareWord(first.expression),
      let second = given.dropFirst().first, second.label?.text == "as",
      let behavior = Self.bareWord(second.expression), behavior != "error"
    else { return }
    let reason = given.dropFirst(2).first { $0.label?.text == "reason" }?
      .expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue
    if reason?.contains(where: \.isLetter) == true { return }
    let written = "@diagnose(\(group), as: \(behavior)"
    refuse(
      node,
      "\(written)) takes the warnings of \(group) back from being errors in what it stands before, and gives no reason",
      rule: .warningStaysAnError,
      fix:
        "delete it and mend what the compiler then reports: for DeprecatedDeclaration call what the message names in "
        + "place of the old, for StrictMemorySafety write unsafe before the expression. Only where no code does the job "
        + "without the warning, write \(written), reason: \"…\") with why that is so in place of …, before the smallest "
        + "declaration that holds the place")
  }

  private static func bareWord(_ expression: ExprSyntax) -> String? {
    expression.as(DeclReferenceExprSyntax.self)?.baseName.identifier?.name
  }

  override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
    let isUnsafe = node.modifiers.contains {
      $0.name.text == "nonisolated" && $0.detail?.detail.text == "unsafe"
    }
    let holdsPointersAlone =
      node.bindingSpecifier.text == "let"
      && node.bindings.allSatisfy { $0.typeAnnotation.map { Self.isPointer($0.type) } ?? false }
    if isUnsafe, !holdsPointersAlone {
      refuse(
        node, "nonisolated(unsafe) has the compiler check none of what threads share",
        rule: .sharingIsChecked,
        fix:
          "a C pointer alone stays, as a let with its type written: nonisolated(unsafe) let db: OpaquePointer, "
          + "or UnsafeMutablePointer<…>?, in a @safe final class where it is stored in one. For any other state, "
          + fixOfSharedState)
    }
    return .visitChildren
  }

  /// A pointer of the standard library's, optional or not, as the type is written. What it points to is C's to
  /// share: the compiler has no checked form of it.
  private static func isPointer(_ type: TypeSyntax) -> Bool {
    if let optional = type.as(OptionalTypeSyntax.self) { return isPointer(optional.wrappedType) }
    if let unwrapped = type.as(ImplicitlyUnwrappedOptionalTypeSyntax.self) {
      return isPointer(unwrapped.wrappedType)
    }
    if let tuple = type.as(TupleTypeSyntax.self), tuple.elements.count == 1,
      let only = tuple.elements.first
    {
      return isPointer(only.type)
    }
    if let member = type.as(MemberTypeSyntax.self) {
      return member.baseType.trimmedDescription == "Swift" && pointers.contains(member.name.text)
    }
    guard let named = type.as(IdentifierTypeSyntax.self) else { return false }
    if named.name.text == "Optional",
      let wrapped = named.genericArgumentClause?.arguments.first?.argument.as(TypeSyntax.self)
    {
      return isPointer(wrapped)
    }
    return pointers.contains(named.name.text)
  }

  private static let pointers: Set = [
    "OpaquePointer", "UnsafePointer", "UnsafeMutablePointer", "UnsafeRawPointer",
    "UnsafeMutableRawPointer", "UnsafeBufferPointer", "UnsafeMutableBufferPointer",
    "UnsafeRawBufferPointer", "UnsafeMutableRawBufferPointer",
  ]

  // MARK: Tests that Linux never compiles

  override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
    guard isOfATestTarget, rules.contains(.testCompiledOnLinux), named("Test", in: node.attributes)
    else { return .visitChildren }
    // the outermost clause that leaves the test out, and the outermost type around the test within it
    var holder: (any DeclGroupSyntax)?
    var left: (clause: IfConfigClauseSyntax, holder: (any DeclGroupSyntax)?)?
    var above = node.parent
    while let here = above {
      if let type = here.asProtocol((any DeclGroupSyntax).self) { holder = type }
      if let clause = here.as(IfConfigClauseSyntax.self), Self.leavesOut(clause, on: "Linux") {
        left = (clause, holder)
      }
      above = here.parent
    }
    guard let left else { return .visitChildren }
    let told = left.holder.map { Syntax($0) } ?? Syntax(node)
    guard toldAsNotCompiled.insert(told.id).inserted else { return .visitChildren }
    let what = left.holder.map { "the suite \(Self.name(of: $0))" } ?? "the test \(node.name.text)"
    refuse(
      told,
      "\(what) stands in \(Self.written(left.clause)), which Linux leaves out, so no gate on Linux compiles it, and a "
        + "name that goes stays in it until another system builds it", rule: .testCompiledOnLinux,
      fix:
        "take the #if away from around it and write .enabled(if: isMacOS, \"<why>\") in its @Test or @Suite, with a "
        + "constant of the test target's own that is true where the #if was; where its body calls what one system alone "
        + "has, its name, arguments and trait stay outside, and that call stands in an #if inside the body"
    )
    return .visitChildren
  }

  private static func name(of type: any DeclGroupSyntax) -> String {
    type.as(ExtensionDeclSyntax.self).map { chainOnOneLine($0.extendedType) }
      ?? type.asProtocol((any NamedDeclSyntax).self)?.name.text ?? ""
  }

  /// The clause as a finding names it: its own condition, or for an `#else` that of the `#if` it ends.
  private static func written(_ clause: IfConfigClauseSyntax) -> String {
    if let condition = clause.condition {
      return "\(clause.poundKeyword.text) \(chainOnOneLine(condition))"
    }
    let first = clause.parent?.as(IfConfigClauseListSyntax.self)?.first?.condition
    return "the #else of #if \(first.map(chainOnOneLine) ?? "…")"
  }

  // MARK: Calls

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    // one marked unsafe builds on macOS alone, as Linux refuses an unsafe that marks nothing unsafe: an app's localized
    // format, String(format: string(key), arguments: args)
    if builtOnMacOS, Self.isAStringOfCVarargs(node), !Self.isMarkedUnsafe(node),
      Self.mayBeBuiltByAnAppleSDK(node)
    {
      refuse(
        node,
        "String(format:…) takes C's varargs, which macOS's Foundation marks unsafe and Linux's does not, so under strict "
          + "memory safety it fails the build on the Mac alone", rule: .noCVarargs,
        fix:
          "build the text in Swift: for %016x, let hex = String(n, radix: 16), then String(repeating: \"0\", "
          + "count: max(0, 16 - hex.count)) + hex; for %.2f, x.formatted(.number.precision(.fractionLength(2))); "
          + "unsafe String(format:…) is the fix only where Linux does not build it, as Linux refuses an unsafe that "
          + "marks nothing unsafe: in an app's file, or in #if canImport(Darwin) with the bare call in its #else, as "
          + "the Mac builds iOS's #else of an #if os(macOS)"
      )
    }
    let called =
      node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
      ?? node.calledExpression.as(MemberAccessExprSyntax.self).flatMap {
        ["Darwin", "Glibc", "Foundation", "Swift"].contains($0.base?.trimmedDescription)
          ? $0.declName.baseName.text : nil
      }
    if let asked = node.calledExpression.as(MemberAccessExprSyntax.self),
      asked.declName.baseName.text == "currentDirectory",
      asked.base.map({ Self.namesAURL($0) }) ?? Self.isWrittenForAURL(node) == true
    {
      refuseArguments(
        node, "\(chainOnOneLine(asked))() is read", type: "URL",
        told: Self.whereTheFolderChanges)
    }
    guard let called else { return .visitChildren }
    if ["getenv", "setenv", "unsetenv", "putenv"].contains(called) {
      refuseEnvironment(node, "\(called)(…) is called")
    }
    if !tests, let stop = Stop(node) {
      refuseSilence(of: stop, node)
      if let target = targetOfTestsAlone, anErrorMayLeave(node) {
        refuse(stop, node, in: target)
      }
    }
    if tests, !isInAnExitTest(node), let stop = Stop(node) {
      refuse(
        node, "\(stop.function)(…) ends the test process, and with it every other test's result",
        rule: .noCrashInTests,
        fix: stop.function == "precondition"
          ? "\(required) the condition, or throw an error that says what was wanted"
          : "throw an error that says what was wanted, or Issue.record(\"…\") and return")
    }
    return .visitChildren
  }

  private static func namesAURL(_ type: some SyntaxProtocol) -> Bool {
    ["URL", "Foundation.URL"].contains(chainOnOneLine(type))
  }

  /// Whether what stands where the node does is a URL, as `.currentDirectory()` is another type's function elsewhere: an
  /// argument that a URL is made of, or the value of a variable or of a parameter with that type written. nil where no type
  /// is seen; `.init(…)` with none written for it is taken for a URL by its label `relativeTo`. The value of a call is that
  /// of what holds it as `wholeValue` has it.
  private static func isWrittenForAURL(_ node: FunctionCallExprSyntax) -> Bool? {
    let place = wholeValue(of: node).parent
    if let given = place?.as(LabeledExprSyntax.self),
      let call = given.parent?.parent?.as(FunctionCallExprSyntax.self)
    {
      let made = call.calledExpression.as(MemberAccessExprSyntax.self)
      let isOfAURL =
        made?.declName.baseName.text == "init"
        ? made?.base.map(namesAURL) ?? isWrittenForAURL(call)
          ?? (given.label?.text == "relativeTo")
        : namesAURL(call.calledExpression)
      // what another function or type takes there is not known
      return isOfAURL ? true : nil
    }
    guard let value = place?.as(InitializerClauseSyntax.self) else { return nil }
    let type =
      value.parent?.as(PatternBindingSyntax.self)?.typeAnnotation?.type
      ?? value.parent?.as(FunctionParameterSyntax.self)?.type
    return type.map { namesAURL($0.as(OptionalTypeSyntax.self)?.wrappedType ?? $0) }
  }

  /// What has the type of `call`, which is written with no type before its dot: the calls and properties after it
  /// (`.currentDirectory().appending(path: "a")`), as Swift takes what the last of them gives for the type of the first, and
  /// what gives one of several values of a type, by `??` or `? :`.
  private static func wholeValue(of call: FunctionCallExprSyntax) -> Syntax {
    var here = Syntax(call)
    while let above = here.parent {
      let isBefore =
        above.as(MemberAccessExprSyntax.self)?.base?.id == here.id
        || here.is(MemberAccessExprSyntax.self)
          && above.as(FunctionCallExprSyntax.self)?.calledExpression.id == here.id
      guard isBefore else { break }
      here = above
    }
    while let above = here.parent {
      if let given = above.as(LabeledExprSyntax.self) {
        guard let tuple = given.parent?.parent?.as(TupleExprSyntax.self), tuple.elements.count == 1
        else { break }
        here = Syntax(tuple)
        continue
      }
      let isAround =
        above.is(TryExprSyntax.self) || above.is(SequenceExprSyntax.self)
        || above.is(UnresolvedTernaryExprSyntax.self)
        || above.as(ExprListSyntax.self).map { isOneOfTheValues(here, of: $0) } == true
      guard isAround else { break }
      here = above
    }
    return here
  }

  /// Whether the row, an expression before its operators are weighed, gives what stands at `here` in it as its value, or
  /// another of the same type: `a ?? here`, `b ? a : here`, but not `here == a ? b : c` nor `a = here`.
  private static func isOneOfTheValues(_ here: Syntax, of row: ExprListSyntax) -> Bool {
    let row = Array(row)
    guard let at = row.firstIndex(where: { $0.id == here.id }),
      !row.contains(where: { $0.is(AssignmentExprSyntax.self) })
    else { return false }
    let isATernary = { (part: ExprSyntax) in part.is(UnresolvedTernaryExprSyntax.self) }
    if isATernary(row[at]) { return true }
    // before the ? of one stands its condition
    guard !row[at...].contains(where: isATernary) else { return false }
    let first = row[..<at].lastIndex(where: isATernary).map { $0 + 1 } ?? 0
    return row[first...].allSatisfy { part in
      part.as(BinaryOperatorExprSyntax.self).map { $0.operator.text == "??" } ?? true
    }
  }

  private func refuse(_ stop: Stop, _ node: FunctionCallExprSyntax, in target: String) {
    refuse(
      node,
      "\(stop.function)(…) ends the test process, and with it every other test's result, as tests alone depend on this "
        + "file's target, \(target)", rule: .noCrashInTestSupport,
      fix: mendByAnError(of: stop, at: node))
  }

  /// In a test `no-crash-in-tests` refuses each stop, so no place is refused by both. In test support the mend is another,
  /// which `no-crash-in-test-support` writes and this rule has one clause for, the same at every place: which targets those
  /// are is SwiftPM's to answer, and only the look at what is coming asks it. Once that rule refuses, the look by every
  /// rule makes the map of test support once a run, and both this rule and `one-gate format` (`withStopsThatSayWhy`) are
  /// given it and leave the places that the other names, so that each has one mend; the clause then goes.
  private func refuseSilence(of stop: Stop, _ node: FunctionCallExprSyntax) {
    if stop.function == "fatalError", stop.saysWhy { return }
    let written = stop.written(calling: "fatalError")
    let text =
      written.contains("\n")
      ? "\(stop.held == nil ? "fatalError(…)" : "guard … else { fatalError(…) }") of the same arguments"
      : written
    refuse(
      node,
      stop.function == "fatalError"
        ? "fatalError stops the program and does not say why"
        : "a release build stops at \(stop.function) and prints no message", rule: .stopSaysWhy,
      fix: "write \(text)"
        + (stop.held != nil && !stop.isAStatement ? ", a statement of its own" : "")
        + (stop.saysWhy
          ? "" : " with why the program stops there in place of …, which nothing here says")
        + stop.mendOfWhatFollows
        + (stop.isWrittenByTheFormat ? ", which one-gate format writes too" : "")
        + "; where only tests depend on this target, throw an error that says the same, past any catch around it"
    )
  }

  /// Whether an `unsafe` covers the call: one written before it or before an expression of its statement that holds it
  /// (`unsafe f(String(format:…))`), as `unsafe` covers all to its right; a closure's body is a statement of its own.
  private static func isMarkedUnsafe(_ node: some SyntaxProtocol) -> Bool {
    var above = node.parent
    while let here = above {
      if here.is(UnsafeExprSyntax.self) { return true }
      if here.is(CodeBlockItemSyntax.self) || here.is(MemberBlockItemSyntax.self)
        || here.is(ClosureExprSyntax.self) || here.is(DeclSyntax.self)
      {
        return false
      }
      above = here.parent
    }
    return false
  }

  /// `String(format:…)`, `String.init(format:…)`, `Foundation.String(format:…)`: each of Foundation's takes CVarArg.
  private static func isAStringOfCVarargs(_ node: FunctionCallExprSyntax) -> Bool {
    guard node.arguments.first?.label?.text == "format" else { return false }
    var called = chainOnOneLine(node.calledExpression)
    if called.hasSuffix(".init") { called.removeLast(".init".count) }
    return ["String", "Foundation.String", "Swift.String"].contains(called)
  }

  /// Whether an Apple SDK may build the node: the Mac builds each of `appleSystems`, and each marks String(format:)
  /// unsafe. False only where, on every one of them, an `#if` around it surely leaves it out by what `value(of:on:)`
  /// reads, or an earlier clause of its `#if` is surely taken.
  private static func mayBeBuiltByAnAppleSDK(_ node: some SyntaxProtocol) -> Bool {
    appleSystems.contains { !isLeftOut(node, on: $0) }
  }

  /// Whether an `#if` around the node surely leaves it out where `system` is the target.
  private static func isLeftOut(_ node: some SyntaxProtocol, on system: String) -> Bool {
    var above = node.parent
    while let here = above {
      if let clause = here.as(IfConfigClauseSyntax.self), leavesOut(clause, on: system) {
        return true
      }
      above = here.parent
    }
    return false
  }

  /// Whether the file imports, outside every `#if`, a module that Linux has none of, so that Linux compiles no such file.
  private static func importsAModuleOfApplesAlone(_ tree: SourceFileSyntax) -> Bool {
    tree.statements.contains {
      $0.item.as(ImportDeclSyntax.self)?.path.first?.name.identifier.map {
        modulesOfApplesAlone.contains($0.name)
      } == true
    }
  }

  /// Whether `system` surely does not build the clause: its condition is false there, or an earlier one of its `#if` is
  /// true.
  private static func leavesOut(_ clause: IfConfigClauseSyntax, on system: String) -> Bool {
    if let condition = clause.condition, value(of: condition, on: system) == false { return true }
    let earlier =
      clause.parent?.as(IfConfigClauseListSyntax.self)?.prefix { $0.id != clause.id } ?? []
    return earlier.contains { $0.condition.map { value(of: $0, on: system) } == true }
  }

  private static let appleSystems = ["macOS", "iOS", "tvOS", "watchOS", "visionOS"]

  /// Modules of Apple's SDKs that Swift's toolchain on Linux has none of, as `#if canImport(…)` there says of each. A
  /// module that is not here is one of which Linux is not said to know.
  private static let modulesOfApplesAlone: Set = [
    "AppKit", "ApplicationServices", "AuthenticationServices", "AVFoundation", "AVKit", "Cocoa",
    "Combine", "CoreData",
    "CoreGraphics", "CoreImage", "CoreLocation", "CoreML", "CoreServices", "CoreText", "CryptoKit",
    "Darwin", "IOKit",
    "LocalAuthentication", "MapKit", "Metal", "Network", "ObjectiveC", "os", "OSLog", "QuartzCore",
    "Security",
    "ServiceManagement", "StoreKit", "SwiftData", "SwiftUI", "SystemConfiguration", "UIKit",
    "UniformTypeIdentifiers",
    "UserNotifications", "WatchKit", "WebKit", "WidgetKit",
  ]

  /// An `#if` condition's value where `system` is the target, one of `appleSystems` or Linux, nil where it is not known.
  private static func value(of condition: ExprSyntax, on system: String) -> Bool? {
    if let call = condition.as(FunctionCallExprSyntax.self),
      let function = call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text,
      call.arguments.count == 1, let argument = call.arguments.first?.expression.trimmedDescription
    {
      switch (function, argument) {
      // OSX is macOS's older name, xrOS visionOS's
      case ("os", "OSX"): return system == "macOS"
      case ("os", "xrOS"): return system == "visionOS"
      case ("os", _): return argument == system
      case ("canImport", "Darwin"): return system != "Linux"
      case ("canImport", "Glibc"): return system == "Linux"
      case ("canImport", "FoundationNetworking"): return system == "Linux" ? true : nil
      case ("canImport", _):
        return system == "Linux" && modulesOfApplesAlone.contains(argument) ? false : nil
      default: return nil
      }
    }
    if let not = condition.as(PrefixOperatorExprSyntax.self), not.operator.text == "!" {
      return value(of: not.expression, on: system).map { !$0 }
    }
    if let tuple = condition.as(TupleExprSyntax.self), tuple.elements.count == 1,
      let only = tuple.elements.first, only.label == nil
    {
      return value(of: only.expression, on: system)
    }
    // the parser leaves `a && b || c` a sequence: one operator throughout is read, a mix is not
    guard let sequence = condition.as(SequenceExprSyntax.self) else { return nil }
    let operators = Set(
      sequence.elements.compactMap { $0.as(BinaryOperatorExprSyntax.self)?.operator.text })
    let values = sequence.elements.filter { !$0.is(BinaryOperatorExprSyntax.self) }.map {
      value(of: $0, on: system)
    }
    switch operators {
    case ["&&"]:
      return values.contains(false) ? false : values.allSatisfy { $0 == true } ? true : nil
    case ["||"]:
      return values.contains(true) ? true : values.allSatisfy { $0 == false } ? false : nil
    default: return nil
    }
  }

  // MARK: What ends the process

  private var required: String { xcTest ? "try XCTUnwrap" : "try #require" }

  private func refuseCrash(_ node: some SyntaxProtocol, _ written: String, fix: String) {
    guard tests, !isInAnExitTest(node) else { return }
    refuse(
      node, "\(written) ends the test process when it fails, and with it every other test's result",
      rule: .noCrashInTests, fix: fix)
  }

  override func visit(_ node: ForceUnwrapExprSyntax) -> SyntaxVisitorContinueKind {
    let value = shortened(node.expression.trimmedDescription)
    refuseCrash(node, "\(value)!", fix: "\(required)(\(value)), in a test that throws")
    return .visitChildren
  }

  override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
    if node.questionOrExclamationMark?.tokenKind == .exclamationMark {
      refuseCrash(node, "try!", fix: "try, in a test that throws")
    }
    return .visitChildren
  }

  override func visit(_ node: UnresolvedAsExprSyntax) -> SyntaxVisitorContinueKind {
    if node.questionOrExclamationMark?.tokenKind == .exclamationMark {
      refuseCrash(node, "as!", fix: "\(required)(value as? T), in a test that throws")
    }
    return .visitChildren
  }

  /// Within `#expect(processExitsWith:)` or `#require(processExitsWith:)`, whose body is to end its own process.
  private func isInAnExitTest(_ node: some SyntaxProtocol) -> Bool {
    var above = node.parent
    while let here = above {
      if let macro = here.as(MacroExpansionExprSyntax.self),
        macro.arguments.first?.label?.text == "processExitsWith"
      {
        return true
      }
      above = here.parent
    }
    return false
  }

  // MARK: Expectations

  override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
    let macro = node.macroName.text
    guard macro == "expect" || macro == "require" else { return .visitChildren }
    if macro == "expect" { refuseInAHelper(node) }
    if let condition = node.arguments.first, condition.label == nil,
      let joint = joint(in: condition.expression)
    {
      refuse(
        node, "#\(macro) of conditions joined by \(joint.text) fails without saying a value",
        rule: .oneConditionPerExpect,
        fix: mend(of: joint, in: macro))
    }
    return .visitChildren
  }

  /// Each means what the joined condition did, whatever the conditions are.
  private func mend(of joint: Joint, in macro: String) -> String {
    if let comparison = joint.comparedBy {
      return
        "(a \(joint.text) b) \(comparison) c prints neither a nor b: branch on c, if c { … } else { … }, and give "
        + "each condition in a branch a #\(macro) of its own"
    }
    return switch (joint.text, joint.isNegated) {
    case ("&&", false):
      "a line for each condition, in their order, one that guards the next (a count before an index) as try #require; "
        + "two ends of a range are #\(macro)((low...high).contains(got))"
    case ("&&", true): "!(a && b) is if a { #\(macro)(!b) }"
    case (_, false):
      "#\(macro)([a, b].contains(got)) where one value may be either; else a || b is if !a { #\(macro)(b) }"
    default: "!(a || b) is a line for each, #\(macro)(!a) and #\(macro)(!b)"
    }
  }

  /// `&&` or `||` and whether an odd count of `!` negates it; `comparedBy` is the `==` or `!=` of a comparison whose side
  /// holds the joined conditions, as Swift Testing prints the two sides of a comparison and nothing inside them.
  private struct Joint {
    let text: String
    let isNegated: Bool
    var comparedBy: String?
  }

  /// The operator that joins the whole condition, seen through parentheses and `!`, or one side of a top comparison.
  private func joint(in expression: ExprSyntax, isNegated: Bool = false) -> Joint? {
    if let tuple = expression.as(TupleExprSyntax.self), tuple.elements.count == 1,
      let only = tuple.elements.first
    {
      return joint(in: only.expression, isNegated: isNegated)
    }
    if let negated = expression.as(PrefixOperatorExprSyntax.self), negated.operator.text == "!" {
      return joint(in: negated.expression, isNegated: !isNegated)
    }
    guard let elements = expression.as(SequenceExprSyntax.self)?.elements else { return nil }
    let operators = elements.compactMap { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }
    // a ternary's condition is no condition of the expectation: the ternary's value is what it holds
    if elements.contains(where: { $0.is(UnresolvedTernaryExprSyntax.self) }) { return nil }
    // || binds less tightly, so it is what joins the whole
    if let text = ["||", "&&"].first(where: operators.contains) {
      return Joint(text: text, isNegated: isNegated)
    }
    guard operators.count == 1, let comparison = operators.first, ["==", "!="].contains(comparison)
    else { return nil }
    // a side is looked into only through parentheses and `!`: a call such as both(a && b) prints its own value
    for side in elements
    where side.is(TupleExprSyntax.self) || side.is(PrefixOperatorExprSyntax.self) {
      if var found = joint(in: side) {
        found.comparedBy = comparison
        return found
      }
    }
    return nil
  }

  /// A check in a function no `@Test` is: the failure names the helper's line and not the test's. `Issue.record` is let
  /// stand, as a stand-in whose protocol neither throws nor returns has no other way to say it was called wrongly.
  private func refuseInAHelper(_ node: some SyntaxProtocol) {
    guard let helper = helperOfTests(around: node) else { return }
    refuse(
      node, "#expect in \(helper), which is no @Test", rule: .testDecides,
      fix:
        "return the value from \(helper), or of many checks the list of what is wrong, and compare it in the test; what must hold for the test to go on is "
        + "try #require, or a thrown error")
  }

  private func shortened(_ text: String) -> String {
    text.count > 60 || text.contains("\n") ? "…" : text
  }
}
