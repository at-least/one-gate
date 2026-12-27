import SwiftSyntax

/// Each list of a folder that is used in the order the system gives it, with no `sorted` between: Linux and macOS give the
/// same files in another order, and one machine may do so from one run to the next. Named is a use whose result hangs on
/// the order, as far as the syntax follows the list: along a row of calls, and by the name a `let` gives it in its block.
func foldersListedInTheSystemsOrder(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = FolderLists(viewMode: .sourceAccurate)
  reader.walk(tree)
  func line(of node: some SyntaxProtocol) -> Int {
    converter.location(for: node.positionAfterSkippingLeadingTrivia).line
  }
  return reader.found.map { list in
    let (at, usedAt) = (line(of: list.call.calledExpressionsName), line(of: list.use.place))
    return (
      at,
      "\(list.call.calledExpressionsName.text) lists a folder in the system's order, which differs between machines and "
        + "runs, and \(list.use.what)\(usedAt == at ? "" : " in line \(usedAt)")",
      list.use.fix ?? list.call.mend
    )
  }
}

/// What is done with a list that hangs on its order.
private struct Use {
  let what: String
  let place: Syntax
  /// Nil where the call that lists is given `.sorted()`.
  var fix: String?
}

private final class FolderLists: SyntaxVisitor {
  private(set) var found: [(call: FunctionCallExprSyntax, use: Use)] = []

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    if node.listsAFolder, let use = use(of: Syntax(node), wasCast: !node.isAnEnumerator) {
      found.append((node, use))
    }
    return .visitChildren
  }
}

extension FunctionCallExprSyntax {
  fileprivate var member: MemberAccessExprSyntax? {
    calledExpression.as(MemberAccessExprSyntax.self)
  }

  /// The name of the function it calls, or its first token.
  fileprivate var calledExpressionsName: TokenSyntax {
    member?.declName.baseName ?? calledExpression.as(DeclReferenceExprSyntax.self)?.baseName
      ?? calledExpression.firstToken(viewMode: .sourceAccurate) ?? .identifier("")
  }

  /// FileManager's, told by the names of its functions and their first label, as no other type of the system's has them.
  fileprivate var listsAFolder: Bool {
    guard member != nil, let label = arguments.first?.label?.text else { return false }
    return ["contentsOfDirectory", "enumerator"].contains(calledExpressionsName.text)
      && ["atPath", "at"].contains(label)
      || ["subpathsOfDirectory", "subpaths"].contains(calledExpressionsName.text)
        && label == "atPath"
  }

  fileprivate var isAnEnumerator: Bool { calledExpressionsName.text == "enumerator" }

  /// The list with its sorting, where the call gives an array: of names, or of URLs, which have no order of their own.
  fileprivate var mend: String {
    let sorting = sorting(of: arguments.first?.label?.text == "at" ? "URL" : "String")
    // subpaths gives an Optional: what stands after its ? or ! stays there
    let marked =
      parent?.is(OptionalChainingExprSyntax.self) == true
      || parent?.is(ForceUnwrapExprSyntax.self) == true
    let list = marked ? onOneLine(parent ?? Syntax(self)) : onOneLine(self)
    let mark = calledExpressionsName.text == "subpaths" && !marked ? "?" : ""
    return "write \(list.text)\(mark)\(sorting) in place of \(list.text)"
      + (list.isCut ? ", … being the call as it stands now" : "")
  }
}

private func sorting(of type: String) -> String {
  type == "URL" ? ".sorted(by: { $0.path < $1.path })" : ".sorted()"
}

private let keepsTheOrder: Set = ["map", "compactMap", "flatMap", "filter", "lazy", "reversed"]
private let takesAPart: Set = ["prefix", "suffix", "dropFirst", "dropLast"]

/// The first use of `node`, a list of a folder, that hangs on its order, nil where the syntax tells
/// of none.
///
/// `wasCast` is false of an enumerator, which gives an Any at a time: only what it is cast to can be sorted.
private func use(of node: Syntax, wasCast: Bool) -> Use? {
  var isCast = wasCast
  var fixOfACast: String?
  var here = node
  while let above = here.parent {
    func told(_ what: String) -> Use? {
      isCast ? Use(what: what, place: here, fix: fixOfACast) : nil
    }
    if above.is(TryExprSyntax.self) || above.is(UnsafeExprSyntax.self)
      || above.is(OptionalChainingExprSyntax.self) || above.is(ForceUnwrapExprSyntax.self)
    {
      here = above
    } else if let member = above.as(MemberAccessExprSyntax.self) {
      let name = member.declName.baseName.text
      if ["first", "last"].contains(name), isComparedWithNil(Syntax(member)) { return nil }
      let called = member.parent?.as(FunctionCallExprSyntax.self).flatMap {
        $0.calledExpression.id == member.id ? $0 : nil
      }
      switch name {
      case "first" where called == nil: return told("the first of the list is taken")
      case "last" where called == nil: return told("the last of the list is taken")
      case "description": return told("the list is printed")
      case "joined":
        return called.map { isOnlySearched(Syntax($0)) } == true
          ? nil : told("its names are joined to one text")
      case "elementsEqual": return told("the list is compared name by name")
      case _ where takesAPart.contains(name) && called != nil:
        // how many there are has no order
        let next = called?.parent?.as(MemberAccessExprSyntax.self)?.declName.baseName.text
        if ["isEmpty", "count"].contains(next) { return nil }
        return told("a part of the list is taken by its place")
      case _ where keepsTheOrder.contains(name):
        // a filter that asks for one name leaves one
        if name == "filter", called.map(asksForOneName) != false { return nil }
        if !isCast {
          guard name == "compactMap", let called, let type = typeCastTo(by: called) else {
            return nil
          }
          isCast = true
          let cast = onOneLine(called)
          fixOfACast =
            "write \(sorting(of: type)) after \(cast.isCut ? "the compactMap" : cast.text)"
        }
        here = called.map(Syntax.init) ?? above
      default: return nil
      }
    } else if let taken = above.as(SubscriptCallExprSyntax.self) {
      guard taken.calledExpression.id == here.id, taken.arguments.count == 1,
        taken.arguments.first?.expression.is(IntegerLiteralExprSyntax.self) == true
      else { return nil }
      return told("one of the list is taken by its number")
    } else if let row = above.as(ExprListSyntax.self) {
      guard row.count == 3, let mark = row.dropFirst().first?.as(BinaryOperatorExprSyntax.self),
        let first = row.first, let last = row.last, let whole = row.parent
      else { return nil }
      switch mark.operator.text {
      case "??":
        guard last.as(ArrayExprSyntax.self)?.elements.isEmpty == true else { return nil }
        here = whole
      case "==", "!=":
        let other = first.id == here.id ? last : first
        return hangsOnAnOrder(other) ? told("the list is compared name by name") : nil
      default: return nil
      }
    } else if above.is(LabeledExprSyntax.self), let holder = above.parent?.parent {
      if let tuple = holder.as(TupleExprSyntax.self), tuple.elements.count == 1 {
        here = holder
      } else if let macro = holder.as(MacroExpansionExprSyntax.self),
        macro.macroName.text == "require", macro.arguments.first?.id == above.id
      {
        // it gives the list back
        here = holder
      } else if holder.is(ExpressionSegmentSyntax.self) {
        // what a failed expectation says is read by whoever mends it, and held to nothing
        return isInAnExpectation(holder) ? nil : told("the list is written into a text")
      } else if let given = holder.as(FunctionCallExprSyntax.self) {
        let name = given.calledExpressionsName.text
        switch name {
        case "print", "debugPrint", "dump": return told("the list is printed")
        case "encode": return told("the list is written")
        case "Array" where given.arguments.count == 1 && given.member == nil: here = holder
        default: return nil
        }
      } else {
        return nil
      }
    } else if let loop = above.as(ForStmtSyntax.self) {
      return use(by: loop, of: here, isCast: isCast, fix: fixOfACast)
    } else if above.is(InitializerClauseSyntax.self) {
      return use(byTheNameGivenTo: above, isCast: isCast).map {
        Use(what: $0.what, place: $0.place, fix: $0.fix ?? fixOfACast)
      }
    } else {
      return nil
    }
  }
  return nil
}

/// Whether all that is asked of a text joined of the names is what it holds, or how much, there or by the name that a `let`
/// gives it: in what order they stand then changes nothing. What a failed expectation prints of it is no other use.
private func isOnlySearched(_ joined: Syntax) -> Bool {
  var here = joined
  while let above = here.parent {
    if let member = above.as(MemberAccessExprSyntax.self) {
      let name = member.declName.baseName.text
      // where a part is found first hangs on the order, and whether there is one does not
      return ["contains", "count", "isEmpty"].contains(name)
        || ["range", "firstRange", "firstMatch", "firstIndex"].contains(name)
          && member.parent.map { $0.is(FunctionCallExprSyntax.self) && isComparedWithNil($0) }
            == true
    }
    if above.is(InitializerClauseSyntax.self) {
      return nameGiven(to: above).map(isOnlySearched(byTheName:in:)) == true
    }
    if above.is(ExpressionSegmentSyntax.self) { return isInAnExpectation(above) }
    let isAround =
      above.is(TryExprSyntax.self) || above.is(OptionalChainingExprSyntax.self)
      || above.is(ForceUnwrapExprSyntax.self) || above.is(LabeledExprSyntax.self)
      || above.is(LabeledExprListSyntax.self) || above.is(TupleExprSyntax.self)
    let isBeforeADefault =
      above.is(SequenceExprSyntax.self)
      || above.as(ExprListSyntax.self).map { row in
        row.count == 3 && row.first?.id == here.id
          && row.dropFirst().first?.as(BinaryOperatorExprSyntax.self)?.operator.text == "??"
      } == true
    guard isAround || isBeforeADefault else { return false }
    here = above
  }
  return false
}

private func isOnlySearched(byTheName name: String, in scope: [Syntax]) -> Bool {
  let reader = NamesRead(of: name)
  for each in scope { reader.walk(each) }
  let read = reader.found.filter { !isAddedTo($0) }
  return !reader.isDeclaredAgain && !read.isEmpty && read.allSatisfy(isOnlySearched)
}

/// Whether the name is the one before a `+=`, which gives nobody what the text holds.
private func isAddedTo(_ name: Syntax) -> Bool {
  let row = name.parent?.as(ExprListSyntax.self)
  return row?.first?.id == name.id
    && row?.dropFirst().first?.as(BinaryOperatorExprSyntax.self)?.operator.text == "+="
}

/// Whether all that is asked of the text that `row` adds to by `+=` is what it holds. Its `var` stands before, in a block
/// around the row: a text of any other kind may be read where the syntax does not see it. How much it holds hangs on the
/// order while the loop still adds to it, as `if all.count > 1000 { break }` there leaves out other names each time.
private func isAddedToATextOnlySearched(_ row: ExprListSyntax) -> Bool {
  guard let text = row.first?.as(DeclReferenceExprSyntax.self)?.baseName.text else { return false }
  var above = row.parent
  while let here = above {
    above = here.parent
    guard let list = here.parent?.as(CodeBlockItemListSyntax.self) else { continue }
    for item in list.prefix(while: { $0.id != here.id }).reversed() {
      guard let declaration = item.item.as(VariableDeclSyntax.self),
        declaration.bindings.contains(where: {
          $0.pattern.as(IdentifierPatternSyntax.self)?.identifier.text == text
        })
      else { continue }
      return !isCounted(text, inALoopAround: row, within: here) && !isTheFirstAlone(row, in: text)
        && isOnlySearched(byTheName: text, in: statements(after: Syntax(declaration)))
    }
  }
  return false
}

/// Whether the text keeps what the first turn of the loop adds and no other's: the row stands under `if text.isEmpty`, and
/// nothing outside that `if`, in its `else` neither, adds to the text in the loop. Beside such an adding every name is kept.
private func isTheFirstAlone(_ row: ExprListSyntax, in text: String) -> Bool {
  var asking: IfExprSyntax?
  var above = row.parent
  while let here = above, !here.is(DeclSyntax.self), !here.is(ClosureExprSyntax.self) {
    if let loop = here.as(ForStmtSyntax.self) {
      guard let asking else { return false }
      let reader = NamesRead(of: text)
      reader.walk(loop.body)
      let kept = asking.body.position..<asking.body.endPosition
      return reader.found.filter(isAddedTo).allSatisfy { kept.contains($0.position) }
    }
    if let choice = here.as(IfExprSyntax.self), row.position < choice.body.endPosition,
      choice.conditions.contains(where: {
        let asked = $0.condition.as(ExprSyntax.self)?.as(MemberAccessExprSyntax.self)
        return asked?.declName.baseName.text == "isEmpty"
          && asked?.base?.as(DeclReferenceExprSyntax.self)?.baseName.text == text
      })
    {
      asking = choice
    }
    above = here.parent
  }
  return false
}

/// `statement` stands in the block of the text's `var`: a loop around that begins with another text each time.
private func isCounted(
  _ text: String, inALoopAround row: ExprListSyntax, within statement: Syntax
) -> Bool {
  var above = row.parent
  while let here = above, here.id != statement.id, !here.is(DeclSyntax.self),
    !here.is(ClosureExprSyntax.self)
  {
    above = here.parent
    guard here.is(ForStmtSyntax.self) else { continue }
    let reader = NamesRead(of: text)
    reader.walk(here)
    let isCounted = reader.found.contains { name in
      let member = name.parent?.as(MemberAccessExprSyntax.self)
      return member?.declName.baseName.text == "count" && !isInAnExpectation(name)
    }
    if isCounted { return true }
  }
  return false
}

/// `== nil` and `!= nil`, which ask whether there is one, whichever it is.
private func isComparedWithNil(_ node: Syntax) -> Bool {
  var here = node
  while let above = here.parent {
    if let row = above.as(ExprListSyntax.self) {
      let row = Array(row)
      guard let at = row.firstIndex(where: { $0.id == here.id }) else { return false }
      return [-1, 1].contains { step in
        row.indices.contains(at + 2 * step)
          && ["==", "!="].contains(
            row[at + step].as(BinaryOperatorExprSyntax.self)?.operator.text)
          && row[at + 2 * step].is(NilLiteralExprSyntax.self)
      }
    }
    guard above.is(TryExprSyntax.self) || above.is(OptionalChainingExprSyntax.self) else {
      return false
    }
    here = above
  }
  return false
}

/// Whether the closure of a `filter` compares what it is given with `==`, by which one name is looked for. A call with no
/// closure seen is taken for one.
private func asksForOneName(_ call: FunctionCallExprSyntax) -> Bool {
  guard
    let closure = call.trailingClosure
      ?? call.arguments.first?.expression.as(ClosureExprSyntax.self)
  else { return true }
  let parameters = closure.signature?.parameterClause
  let given =
    parameters?.as(ClosureShorthandParameterListSyntax.self)?.first?.name
    ?? parameters?.as(ClosureParameterClauseSyntax.self)?.parameters.first.map {
      $0.secondName ?? $0.firstName
    }
  return comparesOneName(closure.statements, by: "==", among: [given?.text ?? "$0"])
}

/// Whether one side of a comparison by `mark` is the whole name of a file: one of `names`, or its `lastPathComponent` or its
/// `path`, or the same place spelt as every URL of it is, by `standardizedFileURL` or `resolvingSymlinksInPath()`. By a part of it, as its `pathExtension`, several files are meant.
private func comparesOneName(
  _ node: some SyntaxProtocol, by mark: String, among names: Set<String>
) -> Bool {
  let reader = Comparisons(by: mark)
  reader.walk(node)
  return reader.sides.contains { isTheName($0, among: names) }
}

private func isTheName(_ expression: ExprSyntax, among names: Set<String>) -> Bool {
  if let name = expression.as(DeclReferenceExprSyntax.self) {
    return names.contains(name.baseName.text)
  }
  let read = expression.as(FunctionCallExprSyntax.self)?.calledExpression ?? expression
  guard let member = read.as(MemberAccessExprSyntax.self), let base = member.base else {
    return false
  }
  let whole = [
    "lastPathComponent", "path", "standardizedFileURL", "resolvingSymlinksInPath",
  ]
  return whole.contains(member.declName.baseName.text) && isTheName(base, among: names)
}

/// The two sides of each comparison by one operator, none within a closure, as what that is given is another thing.
private final class Comparisons: SyntaxVisitor {
  private(set) var sides: [ExprSyntax] = []
  private let mark: String

  init(by mark: String) {
    self.mark = mark
    super.init(viewMode: .sourceAccurate)
  }

  override func visit(_ node: ExprListSyntax) -> SyntaxVisitorContinueKind {
    let row = Array(node)
    for (at, each) in row.enumerated()
    where each.as(BinaryOperatorExprSyntax.self)?.operator.text == mark {
      sides += row[max(0, at - 1)..<min(row.count, at + 2)]
    }
    return .visitChildren
  }
  override func visit(_: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}

/// `String` or `URL` of `compactMap { $0 as? String }`.
private func typeCastTo(by call: FunctionCallExprSyntax) -> String? {
  let closure =
    call.trailingClosure ?? call.arguments.first?.expression.as(ClosureExprSyntax.self)
  return
    (closure.map { chainOnOneLine($0.statements) }?.wholeMatch(of: /\$0 as\? (String|URL)/)?
    .output.1).map(String.init)
}

/// Whether what a list is compared with has an order that the system's is held to: two names or more as they are written,
/// what was sorted, or another list of a folder. One name, and none, have no order.
private func hangsOnAnOrder(_ other: ExprSyntax) -> Bool {
  if let list = other.as(ArrayExprSyntax.self) { return list.elements.count > 1 }
  if let tried = other.as(TryExprSyntax.self) { return hangsOnAnOrder(tried.expression) }
  guard let call = other.as(FunctionCallExprSyntax.self) else { return false }
  return call.listsAFolder && !call.isAnEnumerator
    || call.member?.declName.baseName.text == "sorted"
}

private func isInAnExpectation(_ node: Syntax) -> Bool {
  var above = node.parent
  while let here = above, !here.is(CodeBlockItemSyntax.self) {
    if here.is(MacroExpansionExprSyntax.self) { return true }
    let called = here.as(FunctionCallExprSyntax.self)?.calledExpression
    if called.map(chainOnOneLine) == "Issue.record" {
      return true
    }
    above = here.parent
  }
  return false
}

/// A loop that prints, writes or hashes what it goes over, one after another.
private func use(by loop: ForStmtSyntax, of list: Syntax, isCast: Bool, fix: String?) -> Use? {
  guard loop.sequence.id == list.id else { return nil }
  let body = WhatALoopDoes(goingOver: loop.pattern)
  if let asked = loop.whereClause, body.asksForOneName(asked) { return nil }
  body.walk(loop.body)
  guard let (what, place) = body.found.first else { return nil }
  if isCast { return Use(what: what, place: place, fix: fix) }
  // for case let name as String in walk
  guard let pattern = loop.pattern.trimmedDescription.wholeMatch(of: /let (\w+) as (String|URL)/),
    loop.caseKeyword != nil
  else { return nil }
  let walk = onOneLine(list)
  return Use(
    what: what, place: place,
    fix:
      "write for \(pattern.1) in \(walk.text).compactMap({ $0 as? \(pattern.2) })\(sorting(of: String(pattern.2))) in place "
      + "of for case \(loop.pattern.trimmedDescription) in \(walk.text)"
      + (walk.isCut ? ", … being what the loop goes over now" : ""))
}

private final class WhatALoopDoes: SyntaxVisitor {
  private(set) var found: [(what: String, place: Syntax)] = []
  /// What the body gives a name, whatever it is made of.
  private var made: Set<String> = []
  /// Whether the statements from here on, to the end of their block, are reached by one name alone.
  private var isOfOneName = false
  /// What `isOfOneName` was before each block around here.
  private var beforeTheBlocks: [Bool] = []
  /// What the loop goes over, and what it makes of that.
  private var names: Set<String>
  /// Those of `names` that stand for the whole name of a file.
  private var themselves: Set<String>
  /// What `names` and `themselves` were before each case around here, past which a name that one gave is another's.
  private var beforeTheCases: [(names: Set<String>, themselves: Set<String>)] = []

  init(goingOver pattern: PatternSyntax) {
    names = Set(
      pattern.tokens(viewMode: .sourceAccurate).compactMap {
        $0.parent?.is(IdentifierPatternSyntax.self) == true ? $0.text : nil
      })
    themselves = names
    super.init(viewMode: .sourceAccurate)
  }

  /// Whether the condition compares the name that the loop is at by `==`.
  func asksForOneName(_ condition: some SyntaxProtocol) -> Bool {
    comparesOneName(condition, by: "==", among: themselves)
  }

  /// Whether what is printed, hashed or written goes to something of this turn of the loop alone: made in its body, or told
  /// by what the loop goes over.
  private func isOfOneTurn(_ sink: some SyntaxProtocol) -> Bool {
    sink.tokens(viewMode: .sourceAccurate).contains {
      (names.contains($0.text) || made.contains($0.text))
        && $0.parent?.is(DeclReferenceExprSyntax.self) == true
    }
  }

  /// Whether nothing but `name != "a"` is asked, so that where it does not hold one name is meant.
  private func lacksOneNameAlone(_ conditions: ConditionElementListSyntax) -> Bool {
    let row = conditions.first?.condition.as(ExprSyntax.self)?.as(SequenceExprSyntax.self)?.elements
    return conditions.count == 1 && row?.count == 3
      && comparesOneName(conditions, by: "!=", among: themselves)
  }

  // where one of the names is meant, what is done with it is done once; what stands beside that is of every other
  override func visit(_ node: IfExprSyntax) -> SyntaxVisitorContinueKind {
    if asksForOneName(node.conditions) {
      if let other = node.elseBody { walk(other) }
      return .skipChildren
    }
    // an else if is not reached by what the if before it took, which goes on behind both
    if comparesOneName(node.conditions, by: "!=", among: themselves),
      node.body.statements.count == 1,
      node.body.statements.first?.item.is(ContinueStmtSyntax.self) == true,
      node.parent?.is(IfExprSyntax.self) != true
    {
      isOfOneName = true
    }
    guard lacksOneNameAlone(node.conditions) else { return .visitChildren }
    walk(node.conditions)
    walk(node.body)
    return .skipChildren
  }
  override func visit(_ node: GuardStmtSyntax) -> SyntaxVisitorContinueKind {
    guard lacksOneNameAlone(node.conditions) else { return .visitChildren }
    walk(node.conditions)
    return .skipChildren
  }
  /// Its `else` is of every other name.
  override func visitPost(_ node: GuardStmtSyntax) {
    if asksForOneName(node.conditions) { isOfOneName = true }
  }

  override func visit(_ node: SwitchCaseSyntax) -> SyntaxVisitorContinueKind {
    beforeTheCases.append((names, themselves))
    var above = node.parent
    while let here = above, !here.is(SwitchExprSyntax.self) { above = here.parent }
    guard let subject = above?.as(SwitchExprSyntax.self)?.subject,
      isTheName(subject, among: themselves), case .case(let label) = node.label
    else { return .visitChildren }
    for item in label.caseItems {
      // case let other: the name by another
      if let bound = item.pattern.as(ValueBindingPatternSyntax.self)?.pattern
        .as(IdentifierPatternSyntax.self)?.identifier.text
      {
        names.insert(bound)
        themselves.insert(bound)
      }
    }
    return label.caseItems.allSatisfy(isOfOneName) ? .skipChildren : .visitChildren
  }

  /// Called also for a case whose children were skipped.
  override func visitPost(_: SwitchCaseSyntax) {
    (names, themselves) = beforeTheCases.removeLast()
  }

  /// `case "a":` and `case let other where other == "a":`, and not `case _:` or `case let other:`. An expression is taken for
  /// one name, whatever it matches.
  private func isOfOneName(_ item: SwitchCaseItemSyntax) -> Bool {
    if let asked = item.whereClause, asksForOneName(asked) { return true }
    return item.pattern.as(ExpressionPatternSyntax.self).map {
      !$0.expression.is(DiscardAssignmentExprSyntax.self)
    } == true
  }

  override func visit(_: CodeBlockItemListSyntax) -> SyntaxVisitorContinueKind {
    beforeTheBlocks.append(isOfOneName)
    return .visitChildren
  }
  /// What a nested block goes on with alone is not what goes on behind it, as other names go past the block. None goes past
  /// a `do`, but by its `catch` or by a `break` with its label.
  override func visitPost(_ node: CodeBlockItemListSyntax) {
    let before = beforeTheBlocks.removeLast()
    let holder = node.parent?.parent?.as(DoStmtSyntax.self)
    let isPassedByNone =
      holder?.catchClauses.isEmpty == true && holder?.parent?.is(LabeledStmtSyntax.self) == false
    if !isPassedByNone { isOfOneName = before }
  }

  private func isOfTheList(_ node: some SyntaxProtocol) -> Bool {
    node.tokens(viewMode: .sourceAccurate).contains {
      names.contains($0.text) && $0.parent?.is(DeclReferenceExprSyntax.self) == true
    }
  }

  override func visit(_: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }

  override func visit(_ node: PatternBindingSyntax) -> SyntaxVisitorContinueKind {
    if let name = node.pattern.as(IdentifierPatternSyntax.self)?.identifier.text {
      made.insert(name)
      if let value = node.initializer?.value {
        if isOfTheList(value) { names.insert(name) }
        if isTheName(value, among: themselves) { themselves.insert(name) }
      }
    }
    return .visitChildren
  }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    guard !isOfOneName, isOfTheList(node.arguments),
      node.member?.base.map(isOfOneTurn) != true
    else { return .visitChildren }
    let label = node.arguments.first?.label?.text
    switch (node.calledExpressionsName.text, node.calledExpression.is(DeclReferenceExprSyntax.self))
    {
    case ("print", true): found.append(("a loop prints its names", Syntax(node)))
    case ("update", false) where ["data", "bufferPointer"].contains(label):
      found.append(("a loop hashes them one after another", Syntax(node)))
    case ("write", false) where [nil, "contentsOf"].contains(label):
      found.append(("a loop writes them one after another", Syntax(node)))
    default: break
    }
    return .visitChildren
  }

  /// `text += "\(name)\n"` and `text += name + "\n"`: of a sum of numbers or of a list no part is a literal of a text.
  override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
    let row = node.elements
    if row.dropFirst().first?.as(BinaryOperatorExprSyntax.self)?.operator.text == "+=",
      isAText(row.dropFirst(2)), isOfTheList(row),
      !isOfOneName, row.first.map(isOfOneTurn) != true, !isAddedToATextOnlySearched(row)
    {
      found.append(("a loop writes its names into a text", Syntax(node)))
    }
    return .visitChildren
  }
}

/// Whether a literal says that the value of the row is a text: one of the parts that `+` joins, one after `??`, or one that
/// a `? :` gives. A literal that something is compared with or that a call is given says nothing of it.
private func isAText(_ row: some Collection<ExprSyntax>) -> Bool {
  func isAText(_ part: ExprSyntax) -> Bool {
    if part.is(StringLiteralExprSyntax.self) { return true }
    if let tuple = part.as(TupleExprSyntax.self), tuple.elements.count == 1,
      let only = tuple.elements.first?.expression
    {
      return OneGate.isAText(only.as(SequenceExprSyntax.self).map { Array($0.elements) } ?? [only])
    }
    return false
  }
  if let at = row.firstIndex(where: { $0.is(UnresolvedTernaryExprSyntax.self) }) {
    return row[at].as(UnresolvedTernaryExprSyntax.self).map { isAText($0.thenExpression) } == true
      || OneGate.isAText(row[at...].dropFirst())
  }
  let marks = row.compactMap { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }
  return marks.allSatisfy { ["+", "??"].contains($0) } && row.contains(where: isAText)
}

/// The first use of the list by the name that a `let` gives it, in the statements after it, or in the body of the `if` that
/// binds it. None is told where that name is given to something else there too, as the syntax would have to tell which is
/// meant, nor where the count of the list is looked at, as one that holds one name has no order.
private func use(byTheNameGivenTo value: Syntax, isCast: Bool) -> Use? {
  guard let (name, scope) = nameGiven(to: value) else { return nil }
  let reader = NamesRead(of: name)
  for each in scope { reader.walk(each) }
  // what else is asked of an enumerator (skipDescendants) an array does not answer
  guard !reader.isDeclaredAgain, isCast || reader.found.count == 1 else { return nil }
  let isCounted = reader.found.contains {
    let member = $0.parent?.as(MemberAccessExprSyntax.self)
    return member?.base?.id == $0.id
      && (member?.declName.baseName.text == "count"
        || (member?.parent?.parent).map(chainOnOneLine)?.hasSuffix(".dropFirst().isEmpty") == true)
  }
  if isCounted { return nil }
  return reader.found.lazy.compactMap { use(of: $0, wasCast: isCast) }.first
}

/// The name that a `let` gives the value, and where it is meant: the statements after it, or the body of the `if` that
/// binds it.
private func nameGiven(to value: Syntax) -> (name: String, scope: [Syntax])? {
  let name: String?
  let scope: [Syntax]
  if let binding = value.parent?.as(PatternBindingSyntax.self),
    let declaration = binding.parent?.parent?.as(VariableDeclSyntax.self),
    declaration.bindingSpecifier.text == "let"
  {
    name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text
    scope = statements(after: Syntax(declaration))
  } else if let binding = value.parent?.as(OptionalBindingConditionSyntax.self),
    binding.bindingSpecifier.text == "let",
    let holder = binding.parent?.parent?.parent
  {
    name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text
    scope =
      holder.as(IfExprSyntax.self).map { [Syntax($0.body)] }
      ?? (holder.is(GuardStmtSyntax.self) ? statements(after: holder) : [])
  } else {
    return nil
  }
  return name.map { ($0, scope) }
}

/// The statements after the one that `declaration` is, in its block. A type's own has none, as another file may read it.
private func statements(after declaration: Syntax) -> [Syntax] {
  guard let item = declaration.parent?.as(CodeBlockItemSyntax.self),
    let block = item.parent?.as(CodeBlockItemListSyntax.self)
  else { return [] }
  return block.drop { $0.id != item.id }.dropFirst().map(Syntax.init)
}

private final class NamesRead: SyntaxVisitor {
  private(set) var found: [Syntax] = []
  private(set) var isDeclaredAgain = false
  private let name: String

  init(of name: String) {
    self.name = name
    super.init(viewMode: .sourceAccurate)
  }

  override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
    let isAMembersName = node.parent?.as(MemberAccessExprSyntax.self)?.declName.id == node.id
    if node.baseName.text == name, !isAMembersName { found.append(Syntax(node)) }
    return .visitChildren
  }

  private func add(_ declared: TokenSyntax) -> SyntaxVisitorContinueKind {
    if declared.text == name { isDeclaredAgain = true }
    return .visitChildren
  }

  override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
    add(node.identifier)
  }
  override func visit(_ node: FunctionParameterSyntax) -> SyntaxVisitorContinueKind {
    add(node.secondName ?? node.firstName)
  }
  override func visit(_ node: ClosureParameterSyntax) -> SyntaxVisitorContinueKind {
    add(node.secondName ?? node.firstName)
  }
  override func visit(_ node: ClosureShorthandParameterSyntax) -> SyntaxVisitorContinueKind {
    add(node.name)
  }
}
