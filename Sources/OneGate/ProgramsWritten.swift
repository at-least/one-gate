import SwiftSyntax

/// Each file that a function writes in its own process and, further down, gives a mode by which its owner may run it, at
/// the line of the writing. Linux starts no file that some process has open for writing ("Text file busy"), and a child
/// that another test starts holds a copy of each of this process's descriptors from its fork until its own program
/// begins, that of the file being written among them.
func programsWrittenInTheProcess(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = ProgramsWritten(converter: converter)
  reader.walk(tree)
  return reader.found.sorted { $0.line < $1.line }
}

/// What one function does to the files it names, in the order of the source.
private struct DoneToFiles {
  var writes: [(at: AbsolutePosition, line: Int, file: String)] = []
  /// `path` is as the call was given it, which is what `install` is given.
  var modes: [(at: AbsolutePosition, line: Int, file: String, path: String, mode: Int)] = []
}

private final class ProgramsWritten: SyntaxVisitor {
  private(set) var found: [FoundInSwift] = []
  /// One for each function the walk is in, the innermost last. A closure is no function of its own.
  private var functions: [DoneToFiles] = []
  private let converter: SourceLocationConverter

  init(converter: SourceLocationConverter) {
    self.converter = converter
    super.init(viewMode: .sourceAccurate)
  }

  private func enter() -> SyntaxVisitorContinueKind {
    functions.append(DoneToFiles())
    return .visitChildren
  }

  private func leave() {
    guard let done = functions.popLast() else { return }
    for write in done.writes {
      guard let given = done.modes.first(where: { $0.file == write.file && $0.at >= write.at })
      else { continue }
      let mode = String(given.mode, radix: 8)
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
            + "does this, call it instead"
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
    if !functions.isEmpty { read(node) }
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
      written(arguments[0].expression, by: call)
    case "createFile" where member != nil && labels.first == "atPath":
      written(arguments[0].expression, by: call)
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
    functions[functions.count - 1].writes.append(
      (call.position, line(of: call), chainOnOneLine(fileNamed(by: path))))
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
    guard let literal = mode.as(IntegerLiteralExprSyntax.self)?.literal.text,
      let value = valueOfInteger(literal), value & 0o100 != 0
    else { return }
    functions[functions.count - 1].modes.append(
      (
        call.position, line(of: call), chainOnOneLine(fileNamed(by: path)), chainOnOneLine(path),
        value
      ))
  }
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
