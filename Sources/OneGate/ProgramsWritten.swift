import SwiftSyntax

/// Each file that a function writes in its own process and then gives a mode by which its owner may run it, at the line
/// of the writing. Linux starts no file that some process has open for writing ("Text file busy"), and a child
/// that another test starts holds a copy of each of this process's descriptors from its fork until its own program
/// begins, that of the file being written among them. What Linux does not compile, a writing or a mode, is passed over. So
/// is a writing in an exit test, whose process no other test starts a child in; a mode there counts, as the file may have
/// been written outside of it.
func programsWrittenInTheProcess(
  in tree: SourceFileSyntax, converter: SourceLocationConverter,
  isInAnExitTest: @escaping (FunctionCallExprSyntax) -> Bool,
  isLeftOutOnLinux: @escaping (FunctionCallExprSyntax) -> Bool
) -> [FoundInSwift] {
  let reader = ProgramsWritten(
    converter: converter, isInAnExitTest: isInAnExitTest, isLeftOutOnLinux: isLeftOutOnLinux)
  reader.walk(tree)
  return reader.found.sorted { $0.line < $1.line }
}

/// For each `switch`, `if` and `#if` around a call, the one of its branches that the call stands in: one of them alone
/// runs, or is compiled.
private typealias Branches = [SyntaxIdentifier: SyntaxIdentifier]

private func oneAloneRuns(_ a: Branches, _ b: Branches) -> Bool {
  a.contains { choice, branch in b[choice].map { $0 != branch } ?? false }
}

private struct Written {
  var at: AbsolutePosition
  var line: Int
  var file: String
  var branches: Branches
}

private struct ModeGiven {
  /// Where the source has it run: a deferred one at the end of the block that holds its `defer`.
  var at: AbsolutePosition
  var line: Int
  var file: String
  /// As the call was given it, which is what `install` is given.
  var path: String
  /// nil where it is no literal.
  var mode: Int?
  var branches: Branches
}

/// What one function does to the files it names.
private struct DoneToFiles {
  var writes: [Written] = []
  var modes: [ModeGiven] = []
}

private final class ProgramsWritten: SyntaxVisitor {
  private(set) var found: [FoundInSwift] = []
  /// One for each function the walk is in, the innermost last. A closure is no function of its own.
  private var functions: [DoneToFiles] = []
  private let converter: SourceLocationConverter
  private let isInAnExitTest: (FunctionCallExprSyntax) -> Bool
  private let isLeftOutOnLinux: (FunctionCallExprSyntax) -> Bool

  init(
    converter: SourceLocationConverter,
    isInAnExitTest: @escaping (FunctionCallExprSyntax) -> Bool,
    isLeftOutOnLinux: @escaping (FunctionCallExprSyntax) -> Bool
  ) {
    self.converter = converter
    self.isInAnExitTest = isInAnExitTest
    self.isLeftOutOnLinux = isLeftOutOnLinux
    super.init(viewMode: .sourceAccurate)
  }

  private func enter() -> SyntaxVisitorContinueKind {
    functions.append(DoneToFiles())
    return .visitChildren
  }

  private func leave() {
    guard let done = functions.popLast() else { return }
    let modes = done.modes.sorted { $0.at < $1.at }
    for write in done.writes {
      let later = modes.filter {
        $0.file == write.file && $0.at >= write.at && !oneAloneRuns(write.branches, $0.branches)
      }
      // the mode that counts is the next one given: one that another stands before, on its way from the writing, is of a
      // file that was closed and is opened again, as to be deleted
      let next = later.enumerated().first { index, given in
        later[..<index].allSatisfy { oneAloneRuns($0.branches, given.branches) }
          && given.mode.map { $0 & 0o100 != 0 } == true
      }?.element
      guard let given = next, let value = given.mode else { continue }
      let mode = String(value, radix: 8)
      let beside = "\(given.path) + \".text\""
      found.append(
        (
          write.line,
          "this process writes \(write.file), and line \(given.line) gives it the mode 0o\(mode), by which it is run: a "
            + "child that another test starts meanwhile may have the file open for writing still, and Linux starts no "
            + "such file (\"Text file busy\")",
          "have another process write the program: write the text to \(beside) with no mode, then run "
            + "[\"install\", \"-m\", \"\(mode)\", \(beside), \(given.path)] by what this file runs a program with, and "
            + "go on once it has ended, with no change of the mode after it; where the repository has a helper that "
            + "does this, call it instead; the text stays beside the program, so where the test lists or compares that "
            + "folder it is written to another one; a file that nothing starts is written with no text, which is not found"
        ))
    }
  }

  override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { enter() }
  override func visitPost(_ node: FunctionDeclSyntax) { leave() }
  override func visit(_ node: InitializerDeclSyntax) -> SyntaxVisitorContinueKind { enter() }
  override func visitPost(_ node: InitializerDeclSyntax) { leave() }
  override func visit(_ node: DeinitializerDeclSyntax) -> SyntaxVisitorContinueKind { enter() }
  override func visitPost(_ node: DeinitializerDeclSyntax) { leave() }
  override func visit(_ node: AccessorDeclSyntax) -> SyntaxVisitorContinueKind { enter() }
  override func visitPost(_ node: AccessorDeclSyntax) { leave() }
  // a getter written with no get is no accessor's declaration
  override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind { enter() }
  override func visitPost(_ node: AccessorBlockSyntax) { leave() }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    if !functions.isEmpty, !isLeftOutOnLinux(node) { read(node) }
    return .visitChildren
  }

  private func read(_ call: FunctionCallExprSyntax) {
    let member = call.calledExpression.as(MemberAccessExprSyntax.self)
    let name =
      member?.declName.baseName.text
      ?? call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
    let arguments = Array(call.arguments)
    let labels = arguments.map { $0.label?.text }
    func given(_ label: String) -> ExprSyntax? {
      arguments.first { $0.label?.text == label }?.expression
    }
    switch name {
    case "write"
    where member?.base != nil && ["to", "toFile"].contains(labels.first ?? nil)
      && labels.dropFirst().allSatisfy { ["options", "atomically", "encoding"].contains($0) }:
      if let text = member?.base, !isWrittenEmpty(text) {
        written(arguments[0].expression, by: call)
      }
    case "createFile" where member != nil && labels.first == "atPath":
      if !(given("contents").map(isWrittenEmpty) ?? false) {
        written(arguments[0].expression, by: call)
      }
      made(arguments[0].expression, runBy: given("attributes"), at: call)
    case "setAttributes" where member != nil:
      if let path = given("ofItemAtPath") {
        made(path, runBy: arguments.first?.expression, at: call)
      }
    case "chmod"
    where labels == [nil, nil]
      && (member == nil
        || ["Foundation", "Glibc", "Darwin"].contains(member?.base?.trimmedDescription)):
      made(arguments[0].expression, mode: arguments[1].expression, at: call)
    default: break
    }
  }

  private func line(of node: some SyntaxProtocol) -> Int {
    converter.location(for: node.positionAfterSkippingLeadingTrivia).line
  }

  private func written(_ path: ExprSyntax, by call: FunctionCallExprSyntax) {
    if isInAnExitTest(call) { return }
    functions[functions.count - 1].writes.append(
      Written(
        at: call.position, line: line(of: call), file: chainOnOneLine(fileNamed(by: path)),
        branches: branches(around: call)))
  }

  private func branches(around call: FunctionCallExprSyntax) -> Branches {
    var branches = Branches()
    var node = Syntax(call)
    while let parent = node.parent {
      if node.is(SwitchCaseSyntax.self) {
        // the list of the cases, or an `#if` of some, stands between a case and its `switch`
        var choice = parent
        while !choice.is(SwitchExprSyntax.self), let outer = choice.parent { choice = outer }
        branches[choice.id] = node.id
      } else if node.is(IfConfigClauseSyntax.self), let choice = parent.parent {
        branches[choice.id] = node.id
      } else if let choice = parent.as(IfExprSyntax.self),
        node.id == choice.body.id || node.id == choice.elseBody?.id
      {
        branches[parent.id] = node.id
      }
      node = parent
    }
    return branches
  }

  private func runs(_ call: FunctionCallExprSyntax) -> AbsolutePosition {
    var node = Syntax(call)
    while let parent = node.parent {
      if node.is(DeferStmtSyntax.self) {
        var list = parent
        while !list.is(CodeBlockItemListSyntax.self), let outer = list.parent { list = outer }
        return list.endPosition
      }
      node = parent
    }
    return call.position
  }

  /// `attributes` is a dictionary written where it is given, as one held by a name says nothing here.
  private func made(
    _ path: ExprSyntax, runBy attributes: ExprSyntax?, at call: FunctionCallExprSyntax
  ) {
    guard case .elements(let pairs)? = attributes?.as(DictionaryExprSyntax.self)?.content
    else { return }
    for pair in pairs
    where pair.key.as(MemberAccessExprSyntax.self)?.declName.baseName.text == "posixPermissions" {
      made(path, mode: pair.value, at: call)
    }
  }

  private func made(_ path: ExprSyntax, mode: ExprSyntax, at call: FunctionCallExprSyntax) {
    functions[functions.count - 1].modes.append(
      ModeGiven(
        at: runs(call), line: line(of: call), file: chainOnOneLine(fileNamed(by: path)),
        path: chainOnOneLine(path),
        mode: mode.as(IntegerLiteralExprSyntax.self).flatMap { valueOfInteger($0.literal.text) },
        branches: branches(around: call)))
  }
}

/// Whether what is written is empty by what stands at the call: `nil`, `Data()` or `""`. A file of it is there for code
/// that asks whether a program stands at a path, and holds none to start. What a name or another call gives is not known.
private func isWrittenEmpty(_ contents: ExprSyntax) -> Bool {
  if contents.is(NilLiteralExprSyntax.self) { return true }
  if let text = contents.as(StringLiteralExprSyntax.self) {
    return text.segments.allSatisfy { $0.as(StringSegmentSyntax.self)?.content.text == "" }
  }
  guard let call = contents.as(FunctionCallExprSyntax.self) else { return false }
  return call.arguments.isEmpty && call.trailingClosure == nil
    && ["Data", "Foundation.Data"].contains(chainOnOneLine(call.calledExpression))
}

private func valueOfInteger(_ literal: String) -> Int? {
  let digits = literal.filter { $0 != "_" }
  let radix = ["0o": 8, "0x": 16, "0b": 2][String(digits.prefix(2))]
  return radix.map { Int(digits.dropFirst(2), radix: $0) } ?? Int(digits)
}

/// The expression that names the file, without what only turns a URL into its path or a path into a URL.
private func fileNamed(by expression: ExprSyntax) -> ExprSyntax {
  func base(ofPath expression: ExprSyntax) -> ExprSyntax? {
    guard let member = expression.as(MemberAccessExprSyntax.self),
      member.declName.baseName.text == "path"
    else { return nil }
    return member.base
  }
  if let url = base(ofPath: expression) { return fileNamed(by: url) }
  guard let call = expression.as(FunctionCallExprSyntax.self) else { return expression }
  if let url = base(ofPath: call.calledExpression),
    call.arguments.allSatisfy({ $0.label?.text == "percentEncoded" })
  {
    return fileNamed(by: url)
  }
  // one relative to another folder is another file
  if ["URL", "Foundation.URL"].contains(chainOnOneLine(call.calledExpression)),
    let first = call.arguments.first,
    ["fileURLWithPath", "filePath"].contains(first.label?.text),
    call.arguments.dropFirst().allSatisfy({
      ["isDirectory", "directoryHint"].contains($0.label?.text)
    })
  {
    return fileNamed(by: first.expression)
  }
  return expression
}
