import Foundation
import SwiftParser
import SwiftSyntax

/// What begins or ends a quoted text, or escapes in it, for a shell, a database or another reader of bytes.
private let quotes = "'\"\\`".unicodeScalars

/// A `'` with a combining mark after it is one Character with the mark, and no `"'"`, so a quote that is looked for among
/// Characters is not found there, and stays as it was in a text that is to be quoted.
///
/// The mend splits the scalars and joins what stands between. With Swift 6.4.3 on Linux, built by `swiftc -O`, on 4 MB
/// with a `'` in each 20 bytes, it took 0.04 s, and String's `replacing` 0.05 s. The scalars' own `replacing`, which is
/// shorter, took 1.7 s on 0.64 MB and 8.4 s on 1.28 MB, as its time grows with the square of the count of quotes.
func quotesEscapedByCharacters(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = QuotesEscaped(converter: converter)
  reader.walk(tree)
  return reader.found
}

/// The calls that give a text whose `quote` is replaced by `replacement`, the expression of a String as it is written.
private func mend(of quote: Unicode.Scalar, by replacement: String) -> String {
  let written = quote == "\"" || quote == "\\" ? "\\\(quote)" : "\(quote)"
  return
    ".unicodeScalars.split(separator: \"\(written)\", omittingEmptySubsequences: false)"
    + ".map(String.init).joined(\(replacement == "\"\"" ? "" : "separator: \(replacement)"))"
}

private func whatIsMissed(_ found: [Unicode.Scalar]) -> String {
  var each: [String] = []
  for quote in found.map(String.init) where !each.contains(quote) { each.append(quote) }
  return
    "looks for \(each.joined(separator: " and ")) by Characters, and one with a combining mark after it (U+0301) is "
    + "another Character: it is passed over, and what reads the text by bytes, a shell or a database, takes it for a "
    + "quote or a backslash of its own"
}

/// The one scalar of a literal, however it is written, where that is a quote or a backslash.
private func quote(in expression: ExprSyntax?) -> Unicode.Scalar? {
  guard let text = expression?.as(StringLiteralExprSyntax.self)?.representedLiteralValue,
    text.unicodeScalars.count == 1, let only = text.unicodeScalars.first, quotes.contains(only)
  else { return nil }
  return only
}

/// The expression on one line, `…` where it has more, and whether it has.
func onOneLine(_ expression: some SyntaxProtocol) -> (text: String, isCut: Bool) {
  onOneLine(expression.trimmedDescription)
}

/// The code on one line as above, without the space around it.
func onOneLine(_ code: String) -> (text: String, isCut: Bool) {
  let text = code.trimmingCharacters(in: .whitespacesAndNewlines)
  return text.contains(where: \.isNewline) ? ("…", true) : (text, false)
}

/// What a mend of the place alone leaves as it was: a text that is given back bare, as a look for quotes by Characters
/// found none.
private func conditionBefore(on text: String) -> String {
  "; where a condition before the line to mend gives the text back bare because it finds no quote in it, as "
    + "contains(where: { $0 == \"'\" }), that one is asked of \(text)unicodeScalars too, where $0.isWhitespace is "
    + "$0.properties.isWhitespace and \"…\".contains($0) is \"…\".unicodeScalars.contains($0); one that looks for a "
    + "pattern, as contains(/['\"]/), stays on the text, and the pattern gets .matchingSemantics(.unicodeScalar); one "
    + "that gives it back because each Character is of a list of safe ASCII ones, as "
    + "allSatisfy({ $0.isASCII && $0.isLetter }) or wholeMatch(of: /[a-z]+/), is right as it is; isLetter alone or \\w "
    + "is no such list, as a Character of theirs may hold a quote (U+0D4E before it): write $0.isASCII && $0.isLetter, "
    + "or [A-Za-z0-9_] for \\w"
}

/// Whether what is called on the expression gives an Optional, as a `?` of its own chain stands before it.
private func isOptionalChain(_ expression: ExprSyntax) -> Bool {
  if expression.is(OptionalChainingExprSyntax.self) { return true }
  let before =
    expression.as(MemberAccessExprSyntax.self)?.base
    ?? expression.as(FunctionCallExprSyntax.self)?.calledExpression
    ?? expression.as(SubscriptCallExprSyntax.self)?.calledExpression
    ?? expression.as(ForceUnwrapExprSyntax.self)?.expression
  return before.map(isOptionalChain) ?? false
}

/// What makes a Substring of an Optional String in parentheses. Without them it would go over the String's Characters.
private let mapToASubstring = "and .map { Substring($0) } after the )"

/// Whether it makes an Array, which has no `unicodeScalars`: `Array(…)`, `ContiguousArray(…)`, with the type of an
/// element too, or `[Character](…)`.
private func isAnArray(_ expression: ExprSyntax?) -> Bool {
  guard let called = expression?.as(FunctionCallExprSyntax.self)?.calledExpression else {
    return false
  }
  let type = called.as(GenericSpecializationExprSyntax.self)?.expression ?? called
  return type.is(ArrayExprSyntax.self)
    || ["Array", "ContiguousArray"].contains(chainOnOneLine(type))
}

/// One call of a row of replacements.
private struct Replacement {
  /// What it is called on, nil where that is `self`, not written.
  let base: ExprSyntax?
  let name: TokenSyntax
  let written: String
  /// The quote it replaces by Characters, nil where it replaces something else, or is given more than the two texts.
  private(set) var quote: Unicode.Scalar?
  /// What stands in its place; `written` where `quote` is nil.
  private(set) var mended: String
  /// Whether it changes the text it is called on, and gives none.
  let isInPlace: Bool
  /// Whether `mended` has `…` for what stands on more than one line.
  private(set) var isCut: Bool
  /// What the mend takes for granted of the types, which the syntax does not tell.
  private(set) var takenForGranted: [String] = []

  init?(_ call: FunctionCallExprSyntax) {
    let member = call.calledExpression.as(MemberAccessExprSyntax.self)
    guard
      let name = member?.declName.baseName
        ?? call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName,
      ["replacing", "replace", "replacingOccurrences"].contains(name.text)
    else { return nil }
    self.name = name
    base = member?.base
    isInPlace = name.text == "replace"
    let arguments = call.arguments.map { (label: $0.label, given: onOneLine($0.expression)) }
    isCut = call.trailingClosure != nil || arguments.contains(where: \.given.isCut)
    let texts = arguments.map { ($0.label.map { "\($0.text): " } ?? "") + $0.given.text }
    let dot = base == nil ? "" : "."
    written =
      "\(dot)\(name.text)(\(texts.joined(separator: ", ")))"
      + (call.trailingClosure == nil ? "" : " {…}")
    mended = written
    // options: [] says nothing; .literal and .regularExpression find each quote, and a call with a bound or a range is
    // passed over
    let given = call.arguments.filter {
      $0.label?.text != "options" || chainOnOneLine($0.expression) != "[]"
    }
    guard call.trailingClosure == nil, let first = given.first, let last = given.last,
      given.map({ $0.label?.text }) == [name.text == "replacingOccurrences" ? "of" : nil, "with"],
      let quote = OneGate.quote(in: first.expression)
    else { return }
    self.quote = quote
    let replacement: String
    (replacement, isCut) = onOneLine(last.expression)
    mended = dot + mend(of: quote, by: replacement).dropFirst()
    if !last.expression.is(StringLiteralExprSyntax.self) {
      takenForGranted.append("String(\(replacement)) for \(replacement) where that is a Substring")
    }
  }
}

private final class QuotesEscaped: SyntaxVisitor {
  private(set) var found: [FoundInSwift] = []
  private let converter: SourceLocationConverter
  /// The calls told of with one that stands after them in their row.
  private var toldOf: Set<SyntaxIdentifier> = []

  init(converter: SourceLocationConverter) {
    self.converter = converter
    super.init(viewMode: .sourceAccurate)
  }

  private func line(of node: some SyntaxProtocol) -> Int {
    converter.location(for: node.positionAfterSkippingLeadingTrivia).line
  }

  // MARK: Calls

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    guard !toldOf.contains(node.id) else { return .visitChildren }
    var row: [Replacement] = []
    var next: FunctionCallExprSyntax? = node
    while let call = next, let replacement = Replacement(call) {
      toldOf.insert(call.id)
      row.insert(replacement, at: 0)
      next = replacement.base?.as(FunctionCallExprSyntax.self)
    }
    // the row from its first quote to its last: what stands between is written again, as the order matters
    if !isAnArray(row.first?.base), let start = row.firstIndex(where: { $0.quote != nil }),
      let end = row.lastIndex(where: { $0.quote != nil })
    {
      tell(row[start...end], from: row[start])
    }
    return .visitChildren
  }

  private func tell(_ row: ArraySlice<Replacement>, from first: Replacement) {
    var mended = row.map(\.mended).joined()
    var notes = row.flatMap(\.takenForGranted)
    let (text, isCut) = first.base.map(onOneLine) ?? ("self", false)
    var isTextToldOf = false
    if first.isInPlace {
      // m?.replace(…) is m = m?.…
      let beforeTheMark = first.base?.as(OptionalChainingExprSyntax.self)?.expression
      let changed = beforeTheMark.map { onOneLine($0).text } ?? text
      let given = "what is given to \(changed)"
      // a?.b, with a ? before the last name, is an Optional still on the right of a =, so it is unwrapped first
      if (beforeTheMark ?? first.base).map(isOptionalChain) == true {
        mended = "if let unwrapped = \(changed) { \(changed) = unwrapped\(mended) }"
        notes.append("Substring(…) around \(given) where that is a Substring")
      } else {
        let source = beforeTheMark == nil ? text : "\(changed)?"
        mended = "\(changed) = \(first.base == nil ? "" : source)\(mended)"
        notes.append(
          (beforeTheMark == nil
            ? "Substring(…) around \(given)" : "(…) around \(given) \(mapToASubstring)")
            + " where that is a Substring")
      }
      if isCut, beforeTheMark != nil {
        isTextToldOf = true
        notes.append("what stands there now before the ? of ?.replace for each … beside the =")
      }
    } else if row.last?.name.text == "replacing" {
      notes.append(
        (first.base.map(isOptionalChain) == true
          ? "( before the first name of the chain, ) after this, \(mapToASubstring)"
          : "Substring(…) around it") + " where a Substring is wanted")
    }
    if row.contains(where: \.isCut) || first.isInPlace && isCut && !isTextToldOf {
      notes.append("what stands there now for each \(isTextToldOf ? "other " : "")…")
    }
    let written = row.map(\.written).joined()
    found.append(
      (
        line(of: first.name), "\(written) \(whatIsMissed(row.compactMap(\.quote)))",
        "write \(mended) in its place"
          + (notes.isEmpty ? "" : ", with \(notes.joined(separator: ", and "))")
          + conditionBefore(on: first.base == nil ? "" : isCut ? "the text's " : "\(text).")
      ))
  }

  // MARK: Loops

  override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
    guard let element = node.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
      isAText(node.sequence)
    else { return .visitChildren }
    let escapes = EscapesWritten(of: element)
    escapes.walk(node.body)
    if escapes.found.isEmpty { return .visitChildren }
    let source = node.sequence.trimmedDescription
    found.append(
      (
        line(of: node), "the loop over \(source) \(whatIsMissed(escapes.found))",
        "go over \(source).unicodeScalars in place of \(source), and append \(element) to a String named out by "
          + "out.unicodeScalars.append(\(element)); String(\(element)) stays as it is, a property of a Character is "
          + "asked of Character(\(element)) or of \(element).properties, \"…\".contains(\(element)) is "
          + "\"…\".unicodeScalars.contains(\(element)), and what counts Characters is counted apart, over \(source); "
          + "\"\\r\\n\" is one Character and two scalars, so a branch for \"\\n\" now meets it too"
          + conditionBefore(on: "\(source).")
      ))
    return .visitChildren
  }

  /// Whether the syntax tells that it is a String or a Substring: `self` in an extension of one, or a name whose innermost
  /// declaration that stands where the loop does, in the functions and closures around it or in the file itself, has its type
  /// written or a literal given.
  private func isAText(_ expression: ExprSyntax) -> Bool {
    guard let name = expression.as(DeclReferenceExprSyntax.self)?.baseName.text else {
      return false
    }
    var inside = Syntax(expression)
    while let here = inside.parent {
      if name == "self" {
        if let extended = here.as(ExtensionDeclSyntax.self)?.extendedType {
          return textTypes.contains(chainOnOneLine(extended))
        }
        if here.asProtocol((any DeclGroupSyntax).self) != nil { return false }
      } else {
        if here.is(MemberBlockSyntax.self) { return false }
        let areTexts = Declarations(of: name).nearest(in: here, seenFrom: inside)
        if !areTexts.isEmpty { return areTexts.allSatisfy { $0 } }
      }
      inside = here
    }
    return false
  }
}

private let textTypes: Set = [
  "String", "Substring", "Swift.String", "Swift.Substring", "StringProtocol", "some StringProtocol",
]

/// The declarations of a name, each by whether it is seen to be of a text.
private struct Declarations {
  private let name: String

  init(of name: String) { self.name = name }

  /// The nearest that `here` itself gives to its child `inside`, none where only what is around `here` may give one: a
  /// variable stands behind its declaration, what a condition binds in the conditions after it and in the branch that they
  /// open, and a parameter in the body. They are several where `#if` tells one or another.
  func nearest(in here: Syntax, seenFrom inside: Syntax) -> [Bool] {
    func inBody(_ body: (some SyntaxProtocol)?, _ declared: @autoclosure () -> [Bool]) -> [Bool] {
      body.map { $0.id == inside.id } == true ? declared() : []
    }
    if let statements = here.as(CodeBlockItemListSyntax.self) {
      // one of the file itself is seen in all of it, and Swift takes the name of another for that of what is around it up to
      // there
      let isTheFiles = around(here).is(SourceFileSyntax.self)
      return last(of: isTheFiles ? statements[...] : statements.prefix { $0.id != inside.id }) {
        given(by: $0)
      }
    }
    if let conditions = here.as(ConditionElementListSyntax.self) {
      return last(of: conditions.prefix { $0.id != inside.id }) { bound(by: $0) }
    }
    if let bindings = here.as(PatternBindingListSyntax.self) {
      return last(of: bindings.prefix { $0.id != inside.id }) { declared(by: $0) }
    }
    if let one = here.as(IfExprSyntax.self) {
      return inBody(one.body, last(of: one.conditions) { bound(by: $0) })
    }
    if let one = here.as(WhileStmtSyntax.self) {
      return inBody(one.body, last(of: one.conditions) { bound(by: $0) })
    }
    if let one = here.as(ForStmtSyntax.self) {
      let element = named(in: one.pattern, one.typeAnnotation?.type)
      return inBody(one.body, element) + inBody(one.whereClause, element)
    }
    if let one = here.as(SwitchCaseSyntax.self) {
      guard case .case(let label) = one.label else { return [] }
      return inBody(one.statements, label.caseItems.flatMap { named(in: $0.pattern) })
    }
    if let one = here.as(SwitchCaseItemSyntax.self) {
      return inBody(one.whereClause, named(in: one.pattern))
    }
    if let one = here.as(CatchClauseSyntax.self) {
      return inBody(
        one.body, one.catchItems.flatMap { item in item.pattern.map { named(in: $0) } ?? [] })
    }
    if let one = here.as(CatchItemSyntax.self), let pattern = one.pattern {
      return inBody(one.whereClause, named(in: pattern))
    }
    if let one = here.as(FunctionDeclSyntax.self) {
      return inBody(one.body, parameters(one.signature.parameterClause))
    }
    if let one = here.as(InitializerDeclSyntax.self) {
      return inBody(one.body, parameters(one.signature.parameterClause))
    }
    if let one = here.as(AccessorDeclSyntax.self) {
      // its type is written elsewhere
      return inBody(one.body, one.parameters?.name.text == name ? [false] : [])
    }
    if let one = here.as(ClosureExprSyntax.self), let signature = one.signature {
      return inBody(one.statements, given(by: signature))
    }
    return []
  }

  /// What holds the statements, whatever `#if` they stand in.
  private func around(_ statements: Syntax) -> Syntax {
    guard let holding = statements.parent else { return statements }
    return holding.is(IfConfigClauseSyntax.self) || holding.is(IfConfigClauseListSyntax.self)
      || holding.is(IfConfigDeclSyntax.self) || holding.is(CodeBlockItemSyntax.self)
      || holding.is(CodeBlockItemListSyntax.self)
      ? around(holding) : holding
  }

  private func last<Items: BidirectionalCollection>(
    of items: Items, _ areTexts: (Items.Element) -> [Bool]
  ) -> [Bool] {
    for item in items.reversed() {
      let declared = areTexts(item)
      if !declared.isEmpty { return declared }
    }
    return []
  }

  /// Those of a statement that stand behind it.
  private func given(by statement: CodeBlockItemSyntax) -> [Bool] {
    if let variable = statement.item.as(VariableDeclSyntax.self) {
      return last(of: variable.bindings) { declared(by: $0) }
    }
    if let one = statement.item.as(GuardStmtSyntax.self) {
      return last(of: one.conditions) { bound(by: $0) }
    }
    if let either = statement.item.as(IfConfigDeclSyntax.self) {
      return either.clauses.flatMap { clause -> [Bool] in
        guard case .statements(let statements)? = clause.elements else { return [] }
        return last(of: statements) { given(by: $0) }
      }
    }
    return []
  }

  private func declared(by binding: PatternBindingSyntax) -> [Bool] {
    named(in: binding.pattern, binding.typeAnnotation?.type, binding.initializer?.value)
  }

  private func bound(by condition: ConditionElementSyntax) -> [Bool] {
    switch condition.condition {
    case .optionalBinding(let one): named(in: one.pattern, one.typeAnnotation?.type)
    case .matchingPattern(let one): named(in: one.pattern)
    default: []
    }
  }

  private func parameters(_ clause: FunctionParameterClauseSyntax) -> [Bool] {
    clause.parameters.filter { ($0.secondName ?? $0.firstName).text == name }.map {
      $0.ellipsis == nil && isAText($0.type)
    }
  }

  /// The parameters of a closure, or else what it captures by a value of its own.
  private func given(by signature: ClosureSignatureSyntax) -> [Bool] {
    let parameters: [Bool] =
      switch signature.parameterClause {
      case .simpleInput(let names)?: names.filter { $0.name.text == name }.map { _ in false }
      case .parameterClause(let clause)?:
        clause.parameters.filter { ($0.secondName ?? $0.firstName).text == name }.map {
          isAText($0.type)
        }
      case nil: []
      }
    if !parameters.isEmpty { return parameters }
    return (signature.capture?.items.map { $0 } ?? []).compactMap { item in
      guard item.name.text == name, let value = item.initializer?.value else { return nil }
      return value.is(StringLiteralExprSyntax.self)
    }
  }

  /// Whether `pattern` is the name, or holds it, as one that takes a value apart, which says nothing of its type.
  private func named(
    in pattern: PatternSyntax, _ type: TypeSyntax? = nil, _ value: ExprSyntax? = nil
  ) -> [Bool] {
    if let one = pattern.as(IdentifierPatternSyntax.self) {
      guard one.identifier.text == name else { return [] }
      return [type.map { isAText($0) } ?? (value?.is(StringLiteralExprSyntax.self) == true)]
    }
    return isBound(in: Syntax(pattern)) ? [false] : []
  }

  private func isBound(in node: Syntax) -> Bool {
    node.as(IdentifierPatternSyntax.self)?.identifier.text == name
      || node.children(viewMode: .sourceAccurate).contains { isBound(in: $0) }
  }

  private func isAText(_ type: TypeSyntax?) -> Bool {
    // inout, borrowing and their like stand before the type
    let bare = type?.as(AttributedTypeSyntax.self)?.baseType ?? type
    return bare.map { textTypes.contains(chainOnOneLine($0)) } ?? false
  }
}

/// The quotes that a loop's body escapes where its element is one: in the branch of an `if` or a `switch` that compares
/// the two, it writes a literal of quotes and backslashes alone.
private final class EscapesWritten: SyntaxVisitor {
  private var compared: [Unicode.Scalar] = []
  private var holdsAnEscape = false
  private let element: String

  init(of element: String) {
    self.element = element
    super.init(viewMode: .sourceAccurate)
  }

  var found: [Unicode.Scalar] { holdsAnEscape ? compared : [] }

  override func visit(_ node: IfExprSyntax) -> SyntaxVisitorContinueKind {
    let compared = node.conditions.flatMap { condition -> [Unicode.Scalar] in
      guard case .expression(let expression) = condition.condition else { return [] }
      let elements = expression.as(SequenceExprSyntax.self).map { Array($0.elements) }
      return quotesCompared(in: (elements ?? [expression])[...])
    }
    add(compared, writing: literals(writtenBy: node.body.statements))
    return .visitChildren
  }

  override func visit(_ node: SwitchExprSyntax) -> SyntaxVisitorContinueKind {
    guard node.subject.trimmedDescription == element else { return .visitChildren }
    for case .switchCase(let one) in node.cases {
      guard case .case(let label) = one.label else { continue }
      let compared = label.caseItems.compactMap {
        quote(in: $0.pattern.as(ExpressionPatternSyntax.self)?.expression)
      }
      add(compared, writing: literals(writtenBy: one.statements))
    }
    return .visitChildren
  }

  /// `c == "'"`, `"'" == c` and `"'\"".contains(c)`, one or more of them.
  private func quotesCompared(in elements: ArraySlice<ExprSyntax>) -> [Unicode.Scalar] {
    elements.indices.flatMap { at -> [Unicode.Scalar] in
      if elements[at].as(BinaryOperatorExprSyntax.self)?.operator.text == "==",
        at > elements.startIndex, at + 1 < elements.endIndex
      {
        let sides = [elements[at - 1], elements[at + 1]]
        guard sides.contains(where: { $0.trimmedDescription == element }) else { return [] }
        return sides.compactMap { quote(in: $0) }
      }
      guard let call = elements[at].as(FunctionCallExprSyntax.self),
        let member = call.calledExpression.as(MemberAccessExprSyntax.self),
        member.declName.baseName.text == "contains", call.arguments.count == 1,
        call.arguments.first?.expression.trimmedDescription == element
      else { return [] }
      let text = member.base?.as(StringLiteralExprSyntax.self)?.representedLiteralValue ?? ""
      return text.unicodeScalars.filter(quotes.contains)
    }
  }

  /// The literals that a branch writes: by `+=`, by `append`, or as its value. One that is compared, looked for or
  /// printed is none.
  private func literals(writtenBy statements: CodeBlockItemListSyntax) -> [StringLiteralExprSyntax]
  {
    statements.flatMap { statement -> [StringLiteralExprSyntax] in
      guard let expression = statement.item.as(ExprSyntax.self) else { return [] }
      if let sequence = expression.as(SequenceExprSyntax.self)?.elements,
        sequence.dropFirst().first?.as(BinaryOperatorExprSyntax.self)?.operator.text == "+="
      {
        return literals(inASum: sequence.dropFirst(2))
      }
      if let call = expression.as(FunctionCallExprSyntax.self),
        call.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text == "append"
      {
        return call.arguments.flatMap { literals(in: $0.expression) }
      }
      return statements.count == 1 ? literals(in: expression) : []
    }
  }

  private func literals(in value: ExprSyntax) -> [StringLiteralExprSyntax] {
    literals(inASum: value.as(SequenceExprSyntax.self).map { Array($0.elements) } ?? [value])
  }

  /// The literals that are added up, none where the elements hold any other operator.
  private func literals(inASum elements: some Collection<ExprSyntax>) -> [StringLiteralExprSyntax] {
    let operators = elements.enumerated().filter { !$0.offset.isMultiple(of: 2) }
    let isASum = operators.allSatisfy {
      $0.element.as(BinaryOperatorExprSyntax.self)?.operator.text == "+"
    }
    return isASum ? elements.compactMap { $0.as(StringLiteralExprSyntax.self) } : []
  }

  private func add(_ quotes: [Unicode.Scalar], writing literals: [StringLiteralExprSyntax]) {
    for quote in quotes {
      let written = literals.compactMap { text(of: $0, for: quote) }
      if written.isEmpty { continue }
      compared.append(quote)
      // a quote alone is the element as it is
      if written.contains(where: { $0 != String(quote) }) { holdsAnEscape = true }
    }
  }

  /// What the literal writes for `quote`, which the element stands for in it, where that is quotes and backslashes alone.
  private func text(of literal: StringLiteralExprSyntax, for quote: Unicode.Scalar) -> String? {
    var text = literal.representedLiteralValue ?? ""
    if literal.representedLiteralValue == nil {
      for segment in literal.segments {
        switch segment {
        case .stringSegment(let written):
          // each \ and quote of a segment stands behind a \ in a literal with no #
          guard literal.openingPounds == nil,
            let value = StringLiteralExprSyntax(
              openingQuote: .stringQuoteToken(), segments: [.stringSegment(written)],
              closingQuote: .stringQuoteToken()
            ).representedLiteralValue
          else { return nil }
          text += value
        case .expressionSegment(let interpolated):
          guard interpolated.expressions.trimmedDescription == element else { return nil }
          text.unicodeScalars.append(quote)
        }
      }
    }
    return !text.isEmpty && text.unicodeScalars.allSatisfy(quotes.contains) ? text : nil
  }
}
