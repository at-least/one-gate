@_spi(Compiler) import SwiftParser
@_spi(Compiler) import SwiftSyntax

/// What `failure-says-why` finds in a Swift file, a test's or a program's, as the call itself names the framework:
/// `Issue.record("…")` and `XCTFail("…")`, `Testing.` or `XCTest.` before them or not, whose message is a string literal
/// whose own words are whitespace alone (`Issue.record("\(value)")`, `XCTFail("\(a)\n\t\(b)")`, a multiline or a raw
/// literal too). What is printed says neither what was called nor what was wanted: whoever reads the run has to find the
/// line to know either. The words are read as Swift reads them, an escape and the indentation of a multiline literal
/// included, by the parser's own `appendUnescapedLiteralValue`, which SwiftParser gives under its `Compiler` SPI alone,
/// imported here for it. A literal of whitespace alone with no interpolation is refused too, as it says as little. Not
/// read: a message that is no literal or is joined to another, as its words are not known here, and what stands inside an
/// interpolation.
func failuresThatPrintAValueAlone(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = FailuresThatPrintAValueAlone(viewMode: .sourceAccurate)
  reader.walk(tree)
  return reader.found.map { call, prints in
    let callee = chainOnOneLine(call.calledExpression)
    let written = call.trimmedDescription
    return (
      converter.location(for: call.positionAfterSkippingLeadingTrivia).line,
      "\(written.contains("\n") ? "\(callee)(…)" : written) \(prints), so it says neither what was called nor what was "
        + "wanted",
      "write what was called, what it gave and what was wanted: \(callee)(\"<call> gave \\(value), wanted <result>\")"
    )
  }
}

private final class FailuresThatPrintAValueAlone: SyntaxVisitor {
  private(set) var found: [(call: FunctionCallExprSyntax, prints: String)] = []

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    let called = node.calledExpression
    let member = called.as(MemberAccessExprSyntax.self)
    let name = member?.declName.baseName.text ?? called.trimmedDescription
    let type = member?.base.map(chainOnOneLine)
    switch (type, name) {
    case ("Issue", "record"), ("Testing.Issue", "record"), (nil, "XCTFail"), ("XCTest", "XCTFail"):
      // both take the message as the first argument, with no label; a literal the parser could not read whole is let be
      guard let message = node.arguments.first, message.label == nil,
        let literal = message.expression.as(StringLiteralExprSyntax.self), !literal.hasError,
        let kind = literal.stringLiteralKind
      else { break }
      var words = ""
      for segment in literal.segments {
        segment.as(StringSegmentSyntax.self)?.appendUnescapedLiteralValue(
          stringLiteralKind: kind, delimiterLength: literal.delimiterLength, to: &words)
      }
      if words.allSatisfy(\.isWhitespace) {
        found.append(
          (
            node,
            literal.segments.contains { $0.is(ExpressionSegmentSyntax.self) }
              ? "prints a value alone" : "prints nothing"
          ))
      }
    default: break
    }
    return .visitChildren
  }
}
