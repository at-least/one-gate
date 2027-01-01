/// A key that gives access to a service, as its maker writes it: by a beginning of its own, with the body after it. A
/// beginning alone is no key: a rule against secrets, a document or a test names it.
package struct KindOfKey: Sendable {
  /// As a refusal names it, after the place.
  package let name: String
  fileprivate let forms: [FormOfAKey]
  /// How the keys end that the maker's own documents show, which open nothing.
  fileprivate var endOfItsMakersExamples: String?

  fileprivate init(_ name: String, _ forms: FormOfAKey..., examplesEndWith end: String? = nil) {
    (self.name, self.forms, self.endOfItsMakersExamples) = (name, forms, end)
  }
}

/// Every kind that is looked for. A form is the maker's own or, where the maker publishes none, as two public scanners
/// (gitleaks, trufflehog) have it; one whose length may grow, or is not published, is held to the least, and OpenAI's to
/// less than the scanners', which want a mark of its maker's inside the body that no document of OpenAI's names. No kind is here
/// whose form is letters and digits alone, as any long word would be one.
package let kindsOfKeys: [KindOfKey] = [
  KindOfKey(
    "an Anthropic key",
    .pieces(.text("sk-ant-"), .run(letters, 1...), .run(digits, 2), .text("-"), .run(word, 80...))
  ),
  KindOfKey(
    "an OpenAI key",
    .pieces(.text("sk-proj-"), .run(word, 40...)),
    .pieces(.text("sk-svcacct-"), .run(word, 40...)),
    .pieces(.text("sk-admin-"), .run(word, 40...)),
    .pieces(.text("sk-"), .run(lettersAndDigits, 48))),
  // GitHub asks for room for tokens of up to 255 characters, and `_` is one of a body's
  KindOfKey(
    "a GitHub token",
    .pieces(.text("ghp_"), .run(lettersDigitsAndLowLine, 36...)),
    .pieces(.text("gho_"), .run(lettersDigitsAndLowLine, 36...)),
    .pieces(.text("ghu_"), .run(lettersDigitsAndLowLine, 36...)),
    .pieces(.text("ghs_"), .run(lettersDigitsAndLowLine, 36...)),
    // an installation's since 2026, an app's number and a JSON Web Token
    .pieces(
      .text("ghs_"), .run(word, 16...), .text("."), .run(word, 16...), .text("."),
      .run(word, 16...)),
    .pieces(.text("ghr_"), .run(lettersDigitsAndLowLine, 36...)),
    .pieces(
      .text("github_pat_"), .run(lettersAndDigits, 22), .text("_"), .run(lettersAndDigits, 59))),
  KindOfKey(
    "a Google key",
    .pieces(.text("AIza"), .run(word, 35)),
    // what Google's AI Studio makes since 2026
    .pieces(.text("AQ.Ab"), .run(word, 40...)),
    .pieces(.text("GOCSPX-"), .run(word, 28))),
  KindOfKey(
    "an AWS key",
    .pieces(.text("AKIA"), .run(base32, 16)),
    .pieces(.text("ASIA"), .run(base32, 16)),
    examplesEndWith: "EXAMPLE"),
  KindOfKey(
    "a Slack token",
    .pieces(
      .text("xox"), .run(Characters("a"..."z"), 1), .text("-"), .run(digits, 1...), .text("-"),
      .run(word, 20...)),
    .pieces(
      .text("xapp-"), .run(digits, 1...), .text("-"), .run(lettersAndDigits, 1...), .text("-"),
      .run(digits, 1...), .text("-"), .run(lettersAndDigits, 20...))),
  KindOfKey(
    "a Stripe key",
    .pieces(.text("sk_live_"), .run(lettersAndDigits, 24...)),
    .pieces(.text("rk_live_"), .run(lettersAndDigits, 24...)),
    .pieces(.text("sk_org_live_"), .run(lettersAndDigits, 24...))),
  KindOfKey("an npm token", .pieces(.text("npm_"), .run(lettersAndDigits, 36))),
  KindOfKey("a Hugging Face token", .pieces(.text("hf_"), .run(lettersAndDigits, 34))),
  KindOfKey(
    "a Telegram bot's token",
    .pieces(.run(digits, 8...10), .text(":AA"), .run(word, 33)),
    // as the address of a call to Telegram holds it
    .pieces(.text("bot"), .run(digits, 8...10), .text(":AA"), .run(word, 33))),
  KindOfKey(
    "a Tailscale key",
    .pieces(
      .text("tskey-"), .run(letters, 1...), .text("-"), .run(lettersAndDigits, 1...), .text("-"),
      .run(lettersAndDigits, 20...))),
  KindOfKey(
    "a GitLab access token",
    .pieces(.text("glpat-"), .run(word, 20...)),
    // one that says where it is of, with its version and its length and sum after dots
    .pieces(.text("glpat-"), .run(word, 20...), .text("."), .run(lettersAndDigits, 9)),
    .pieces(
      .text("glpat-"), .run(word, 20...), .text("."), .run(lettersAndDigits, 2), .text("."),
      .run(lettersAndDigits, 9))),
  KindOfKey("a Groq key", .pieces(.text("gsk_"), .run(lettersAndDigits, 52))),
  KindOfKey("an xAI key", .pieces(.text("xai-"), .run(lettersDigitsAndLowLine, 80))),
  KindOfKey(
    "an age key",
    .pieces(.text("AGE-SECRET-KEY-1"), .run(bech32, 58)),
    .pieces(.text("AGE-SECRET-KEY-PQ-1"), .run(bech32, 58))),
  KindOfKey("a private key in PEM", .privateKeyInPEM),
]

/// How a place that holds none is told, with the number of the kinds, so that nobody takes it for a look at every secret there is.
package let saidThatNoKeyIsHeld =
  "holds none of the \(kindsOfKeys.count) kinds of key OneGate knows"

private enum FormOfAKey: Sendable {
  /// One after the other, and beside them no character of a longer word.
  case inARow([PieceOfAKey])
  /// A key in PEM's form or OpenPGP's, whose body stands on lines of its own (`endOfAPrivateKey`).
  case privateKeyInPEM

  static func pieces(_ pieces: PieceOfAKey...) -> Self { .inARow(pieces) }
}

private enum PieceOfAKey: Sendable {
  case written([UInt8])
  case repeated(Characters, ClosedRange<Int>)

  static func text(_ text: String) -> Self { .written(Array(text.utf8)) }
  static func run(_ characters: Characters, _ count: Int) -> Self {
    .repeated(characters, count...count)
  }
  static func run(_ characters: Characters, _ counts: ClosedRange<Int>) -> Self {
    .repeated(characters, counts)
  }
  static func run(_ characters: Characters, _ least: PartialRangeFrom<Int>) -> Self {
    .repeated(characters, least.lowerBound...Int.max)
  }
}

/// A set of ASCII's characters, asked of a byte.
private struct Characters: Sendable {
  private let holds: [Bool]

  init(_ ranges: ClosedRange<Unicode.Scalar>..., and others: String = "") {
    holds = (UInt8.min...UInt8.max).map { byte in
      byte < 128
        && (ranges.contains { $0.contains(Unicode.Scalar(byte)) } || others.utf8.contains(byte))
    }
  }

  func contains(_ byte: UInt8) -> Bool { holds[Int(byte)] }
}

private let digits = Characters("0"..."9")
private let smallLetters = Characters("a"..."z")
private let capitals = Characters("A"..."Z")
private let letters = Characters("A"..."Z", "a"..."z")
private let lettersAndDigits = Characters("0"..."9", "A"..."Z", "a"..."z")
private let lettersDigitsAndLowLine = Characters("0"..."9", "A"..."Z", "a"..."z", and: "_")
/// What a word is made of where a key begins and ends. A letter outside ASCII is of none, as no space need stand between
/// Chinese and a key.
private let word = Characters("0"..."9", "A"..."Z", "a"..."z", and: "_-")
/// What a key is written of, but one in PEM, whose first line has a space in it: a key has ended where another byte
/// stands.
private let mayBeInAKey = Characters("0"..."9", "A"..."Z", "a"..."z", and: "_-.:")
private let hexadecimals = Characters("0"..."9", "A"..."F", "a"..."f")
private let base32 = Characters("A"..."Z", "2"..."7")
private let bech32 = Characters(and: "QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L")
private let base64 = Characters("0"..."9", "A"..."Z", "a"..."z", and: "+/=")
private let labelInPEM = Characters("0"..."9", "A"..."Z", and: " ")

/// The kinds with a form that may begin with each byte, by that byte: most words of a text begin no form.
private let kindsByFirstByte: [[(kind: KindOfKey, form: FormOfAKey)]] = (UInt8.min...UInt8.max)
  .map { byte in
    kindsOfKeys.flatMap { kind in kind.forms.map { (kind, $0) } }.filter { _, form in
      switch form {
      case .privateKeyInPEM: byte == dash
      case .inARow(let pieces):
        switch pieces.first {
        case .written(let text)?: text.first == byte
        case .repeated(let characters, _)?: characters.contains(byte)
        case nil: false
        }
      }
    }
  }

/// Each key a text holds: its kind, by its name, and its bytes. No word of what it says is the key's own. A body that is
/// one character over and over, as a document writes one (`xxxx`), is no key's.
package func keysOfServices(in text: some Collection<UInt8>) -> [(kind: String, bytes: Range<Int>)]
{
  var found: [(kind: String, bytes: Range<Int>)] = []
  var look = LookForKeys()
  look.goOn(in: HeldOfAText(bytes: Array(text), rest: .none)) { found.append(($0, $1)) }
  return found
}

/// How many bytes of a text are held from where a key may begin, for the end of it to come: a key in PEM or OpenPGP's
/// armour is of some thousands, and any other of some hundreds. What may stand before a key in one word with it and be of
/// any length, a row of hyphens or a number of a terminal's colour, is not counted among them.
package let mostHeldOfAKey = 256 * 1024

/// The keys of a text that is given piece by piece and may be of any length, as `keysOfServices` finds those of one
/// that is held whole: each by its kind and the number of the line it begins on, which the caller gives. Held is what
/// may still be of a key, from its beginning on, `mostHeldOfAKey` and two pieces at the most: a row of hyphens
/// (`lastHyphens`) and a number of a colour (`lastDigit`) before it are passed over as they come. What may be a key and has
/// not come to its end by then is not let pass: a private key whose first line and body are there is told as one, its
/// last line not waited for, and what stands behind them is looked at as any text; any other is told as what begins as
/// its kind does (`LookForKeys.goOn`).
package struct KeysInAText {
  /// Those not taken yet.
  package private(set) var found: [(line: Int, kind: String)] = []
  private var look = LookForKeys()
  private(set) var held: [UInt8] = []
  /// How many bytes stand before those held.
  private var before = 0
  private var isLookedAt = 0
  private let bytesBetweenLooks: Int
  /// Where in the text each line begins of which a byte is held.
  private var lines: [(start: Int, number: Int)] = []

  /// It looks once so many bytes more are read, and not at each line, as what waits for the end of a key would be
  /// looked at again as often.
  package init(lookingEach bytes: Int = bytesReadAtOnce) { bytesBetweenLooks = bytes }

  /// What is read next stands on the line of that number. Where more lines were left out since the one before it than may
  /// stand between a private key's first line and its body (`mostLinesBeforeABodyInPEM`), as between two hunks of a patch,
  /// another text begins with it.
  package mutating func lineBegins(_ number: Int) {
    if let last = lines.last, number - last.number - 1 > mostLinesBeforeABodyInPEM {
      textEnds()
      let found = found
      self = KeysInAText(lookingEach: bytesBetweenLooks)
      self.found = found
    }
    lines.append((before + held.count, number))
  }

  package mutating func read(_ bytes: some Collection<UInt8>) {
    held += bytes
    if held.count - isLookedAt >= bytesBetweenLooks { goOn(rest: .toCome) }
  }

  /// Those found since they were last taken, for a caller that keeps no list of them, as nothing bounds how many there are.
  package mutating func takeFound() -> [(line: Int, kind: String)] {
    defer { found = [] }
    return found
  }

  /// Once all of the text is read.
  package mutating func textEnds() { goOn(rest: .none) }

  private mutating func goOn(rest: RestOfAText) {
    look.goOn(in: HeldOfAText(bytes: held, rest: rest)) { kind, key in
      let begins = lines.last { $0.start <= before + key.lowerBound }
      found.append((begins?.number ?? 1, kind))
    }
    let dropped = look.dropWhatIsLookedAt(of: &held)
    before += dropped
    isLookedAt = held.count
    if let first = lines.lastIndex(where: { $0.start <= before }) { lines.removeFirst(first) }
  }
}

/// What stands behind the bytes that are held of a text.
private enum RestOfAText {
  /// They are its last.
  case none
  /// More of it comes, and the look goes on with that.
  case toCome
  /// More of it stands there than is waited for.
  case leftOut
}

private struct HeldOfAText {
  let bytes: [UInt8]
  var rest: RestOfAText
}

/// Lines of a text that is given piece by piece and may be of any length, each as it may be printed, with the keys looked
/// for in the whole text: a key is told by its kind on the line it begins on, and what stands of it on the next ones is left
/// out. No more is held than `KeysInAText` holds, and one of the lines. A key that is found with the whole text held is
/// masked here too, whatever the length of the hyphens or of a colour's numbers before it: of what may be one and has not
/// come to its end after `mostHeldOfAKey` bytes nothing tells here where it ends, so nothing from its beginning to the
/// text's end is told, but that it begins as its kind does.
struct LinesWithoutKeys {
  /// Where each stands in the text, in their order, with no end of a line.
  private let places: [Range<Int>]
  /// What is kept of a line, as one may be long.
  private let kept: (String) -> String
  private var told: [String] = []
  /// Of the line after those told, as far as the look has come.
  private var line: [UInt8] = []
  private var look = LookForKeys(whatHasNotEnded: .leavesOutTheRest)
  private(set) var held: [UInt8] = []
  /// How many bytes stand before those held.
  private var before = 0
  /// How many bytes of the text are told or left out.
  private var through = 0

  init(_ places: [Range<Int>], kept: @escaping (String) -> String) {
    (self.places, self.kept) = (places, kept)
  }

  /// Whether more of the text is to be read.
  mutating func read(_ piece: ArraySlice<UInt8>) -> Bool {
    held += piece
    goOn(rest: .toCome)
    return told.count < places.count
  }

  /// Once all of the text is read, or as much as is asked for.
  mutating func textEnds() -> [String] {
    goOn(rest: .none)
    go(to: .max) { _ in [] }
    return told
  }

  private mutating func goOn(rest: RestOfAText) {
    var keys: [(kind: String, bytes: Range<Int>)] = []
    look.goOn(in: HeldOfAText(bytes: held, rest: rest)) { keys.append(($0, $1)) }
    let (held, before) = (held, before)
    for (kind, key) in keys {
      go(to: before + key.lowerBound) { held[($0.lowerBound - before)..<($0.upperBound - before)] }
      let start = before + key.lowerBound
      go(to: before + key.upperBound) { $0.lowerBound == start ? Array("<\(kind)>".utf8)[...] : [] }
    }
    go(to: before + look.at) { held[($0.lowerBound - before)..<($0.upperBound - before)] }
    if let kind = look.leftOut { go(to: .max) { _ in Array("<\(kind)>".utf8)[...] } }
    self.before += look.dropWhatIsLookedAt(of: &self.held)
  }

  /// Tells of each line, up to `end` of the text, what `words` gives for the bytes of it that stand there.
  private mutating func go(to end: Int, telling words: (Range<Int>) -> ArraySlice<UInt8>) {
    while told.count < places.count {
      let place = places[told.count]
      let part =
        max(place.lowerBound, through)..<max(place.lowerBound, through, min(place.upperBound, end))
      if !part.isEmpty { line += words(part) }
      if end < place.upperBound { break }
      told.append(kept(String(decoding: line, as: UTF8.self)))
      line = []
    }
    through = max(through, end)
  }
}

/// What stands there is told by bytes that are not held.
private struct GoesOnPastWhatIsHeld: Error {}

/// Where a look for keys has come to in the bytes held of a text.
private struct LookForKeys {
  /// What becomes of what may be a key and has not ended after `mostHeldOfAKey` bytes.
  enum WhatHasNotEnded {
    /// It is judged by what is held, and the look goes on behind that.
    case isJudged
    /// The look ends there, for a text to be told without its keys: a key that were judged by its first part would leave the
    /// rest of it to be told.
    case leavesOutTheRest
  }

  private(set) var at = 0
  /// What stands where the look has ended before the text did, nil while it goes on.
  private(set) var leftOut: String?
  private let whatHasNotEnded: WhatHasNotEnded
  private var isInAWord = false
  /// Whether what stands before `at` begins a terminal's colour that has not ended: an escape, `[`, numbers and `;`. It is
  /// carried on, as the numbers may be longer than what is held.
  private var isInAColour = false
  /// How far before `at` is looked: from the `[` of a colour, for the escape before it.
  private static let before = escapesOfAColour.map(\.count).max() ?? 0

  init(whatHasNotEnded: WhatHasNotEnded = .isJudged) { self.whatHasNotEnded = whatHasNotEnded }

  /// Gives `take` each key from where the look has come to. Where more of the text comes it stops at a word that may
  /// begin one whose end is not held, but no longer than for `mostHeldOfAKey` bytes: what may still be a key then is
  /// told as what begins as one, and the look goes on behind what is held, or ends there (`WhatHasNotEnded`). It does not
  /// stop at what may be of any length before a key: a row of hyphens and a colour's number.
  mutating func goOn(in text: HeldOfAText, _ take: (_ kind: String, _ bytes: Range<Int>) -> Void) {
    if leftOut != nil { return }
    let bytes = text.bytes
    var endOfTheRun = at
    while at < bytes.count {
      let isOfAWord = word.contains(bytes[at])
      guard isOfAWord, !isInAWord else {
        goOnByAByte(in: bytes)
        continue
      }
      if isInAColour, let last = lastDigit(ofTheNumberOfAColourAt: at, in: bytes) {
        at = last
        continue
      }
      let behindAnEscape = behindAnEscape(at: at, in: bytes, isInAColour: isInAColour)
      if let last = lastHyphens(ofTheRowAt: behindAnEscape ?? at, in: bytes) {
        goOn(at: last, isInAWord: false, in: bytes)
        continue
      }
      var held = text
      var mayWait = false
      if case .toCome = text.rest {
        mayWait = bytes.count - at < mostHeldOfAKey
        if !mayWait, whatHasNotEnded == .isJudged { held.rest = .leftOut }
        if endOfTheRun <= at {
          endOfTheRun = bytes[at...].firstIndex { !mayBeInAKey.contains($0) } ?? bytes.count
        }
        if mayWait, endOfTheRun == bytes.count { return }
      }
      do throws(GoesOnPastWhatIsHeld) {
        if let key = try keyOfAService(
          atTheWordAt: at, behindAnEscape: behindAnEscape, in: held)
        {
          take(key.kind, key.bytes)
          goOn(at: key.bytes.upperBound, isInAWord: false, in: bytes)
        } else {
          goOnByAByte(in: bytes)
        }
      } catch {
        if mayWait { return }
        let begun =
          "what begins as \(kindBegun(atTheWordAt: at, in: held)) does and has not ended \(mostHeldOfAKey) bytes on, "
          + "where the look for its end stops"
        if whatHasNotEnded == .leavesOutTheRest {
          leftOut = begun
          return
        }
        take(begun, at..<bytes.count)
        goOn(at: bytes.count, isInAWord: bytes.last.map(word.contains) == true, in: bytes)
      }
    }
  }

  private mutating func goOnByAByte(in bytes: [UInt8]) {
    let byte = bytes[at]
    isInAColour =
      byte == bracket
      ? isBehindAnEscapeOfAColour(at, in: bytes) : isInAColour && isOfAColoursNumbers(byte)
    isInAWord = word.contains(byte)
    at += 1
  }

  /// Past bytes that are not looked at one by one, in which a colour may have begun: a key's.
  private mutating func goOn(at next: Int, isInAWord: Bool, in bytes: [UInt8]) {
    let begun = bytes[..<next].lastIndex { !isOfAColoursNumbers($0) }
    isInAColour =
      begun.map { bytes[$0] == bracket && isBehindAnEscapeOfAColour($0, in: bytes) } == true
    (at, self.isInAWord) = (next, isInAWord)
  }

  /// Takes what no key that is still to be found stands in out of `bytes`, and answers how many that were.
  mutating func dropWhatIsLookedAt(of bytes: inout [UInt8]) -> Int {
    let dropped = max(0, at - Self.before)
    bytes.removeFirst(dropped)
    at -= dropped
    return dropped
  }
}

/// Where the last five stand of more hyphens in a row that begins at `start`, a word's beginning or behind an escape there,
/// nil where no more than five do. A key that stands behind them is found from there as from the word's beginning, as the
/// last five may be a private key's and no other's. So a row of any length is passed over once, and none of it is waited
/// with, or counted among the bytes that a key is waited for.
private func lastHyphens(ofTheRowAt start: Int, in bytes: [UInt8]) -> Int? {
  let row = bytes[start...].prefix { $0 == dash }
  return row.count > fiveDashes.count ? row.endIndex - fiveDashes.count : nil
}

/// The most digits that a key begins with, of the forms that begin with a run of them.
private let mostDigitsBeforeAKeysOwn =
  kindsOfKeys.flatMap(\.forms).compactMap { form in
    guard case .inARow(let pieces) = form,
      case .repeated(let characters, let counts)? = pieces.first,
      characters.contains(UInt8(ascii: "0"))
    else { return nil }
    return counts.upperBound
  }.max() ?? 0

/// Where the last digit held stands of a colour's number that is longer than what a key begins with, nil where the number at
/// `start` is not, or where that digit is at `start`. A key behind the colour is found from there as from the number's
/// beginning, and no key begins at that digit, as before it stands another. So a number of any length is passed over as it
/// comes, and none of it is waited with, or counted among the bytes that a key is waited for.
private func lastDigit(ofTheNumberOfAColourAt start: Int, in bytes: [UInt8]) -> Int? {
  let number = bytes[start...].prefix(while: digits.contains)
  // behind a digit the look stands only where more of them were passed over
  let isPassedOver = number.count > mostDigitsBeforeAKeysOwn || digits.contains(bytes[start - 1])
  return isPassedOver && number.count > 1 ? number.endIndex - 1 : nil
}

/// The kind that begins at a word whose end is not held.
private func kindBegun(atTheWordAt start: Int, in text: HeldOfAText) -> String {
  let bytes = text.bytes
  let run = bytes[start...].prefix(while: mayBeInAKey.contains)
  for at in run.indices {
    for (kind, form) in kindsByFirstByte[Int(bytes[at])] {
      do throws(GoesOnPastWhatIsHeld) {
        _ = try end(of: form, in: text, from: at)
      } catch {
        return kind.name
      }
    }
  }
  return "a key"
}

/// The key a word begins with: after the characters of an escape (the `n` of `\n`, the `20` of `%20`) or of a terminal's
/// colour, at its own beginning, or after the hyphens it begins with (a line a patch takes out), none of which is the key's; of
/// the hyphens before a private key in PEM the last five are, and the word begins with no more (`lastHyphens`).
private func keyOfAService(
  atTheWordAt start: Int, behindAnEscape: Int?, in text: HeldOfAText
) throws(GoesOnPastWhatIsHeld) -> (kind: String, bytes: Range<Int>)? {
  let bytes = text.bytes
  if let behindAnEscape, let key = try keyOfAService(from: behindAnEscape, in: text) { return key }
  if let key = try keyOfAService(from: start, in: text) { return key }
  let begun = behindAnEscape ?? start
  guard begun < bytes.count, bytes[begun] == dash else { return nil }
  guard let afterItsHyphens = bytes[begun...].firstIndex(where: { $0 != dash }) else { return nil }
  return try keyOfAService(from: afterItsHyphens, in: text)
}

/// Past the characters that a word begins with and that are an escape's or a terminal's colour's, nil where none are.
private func behindAnEscape(at start: Int, in bytes: [UInt8], isInAColour: Bool) -> Int? {
  if start == 0 { return nil }
  return isInAColour
    ? endOfAColour(at: start, in: bytes) : escape(at: start - 1, in: bytes[...])?.endIndex
}

/// The key that begins at `start`: of two forms that stand there the longer, as one with more after a dot begins as one
/// that ends at the dot.
private func keyOfAService(
  from start: Int, in text: HeldOfAText
) throws(GoesOnPastWhatIsHeld) -> (kind: String, bytes: Range<Int>)? {
  let bytes = text.bytes
  guard start < bytes.count else { return nil }
  var longest: (kind: String, bytes: Range<Int>)?
  for (kind, form) in kindsByFirstByte[Int(bytes[start])] {
    guard let end = try end(of: form, in: text, from: start), end > longest?.bytes.upperBound ?? 0
    else { continue }
    if let example = kind.endOfItsMakersExamples, bytes[start..<end].hasSuffix(example) { continue }
    longest = (kind.name, start..<end)
  }
  return longest
}

extension ArraySlice<UInt8> {
  fileprivate func hasSuffix(_ text: String) -> Bool {
    suffix(text.utf8.count).elementsEqual(text.utf8)
  }

  /// Whether it is one character over and over: what stands in a key's place in a document.
  fileprivate var isOneCharacterRepeated: Bool { allSatisfy { $0 == first } }
}

private func end(
  of form: FormOfAKey, in text: HeldOfAText, from start: Int
) throws(GoesOnPastWhatIsHeld) -> Int? {
  guard case .inARow(let pieces) = form else { return try endOfAPrivateKey(in: text, from: start) }
  let bytes = text.bytes
  var at = start
  // the longest run is the body: the others are a number, a version or a sum
  var body = bytes[start..<start]
  for piece in pieces {
    switch piece {
    case .written(let written):
      guard try text.holds(written, at: at) else { return nil }
      at += written.count
    case .repeated(let characters, let counts):
      let run = bytes[at...].prefix(counts.upperBound).prefix(while: characters.contains).count
      if run < counts.upperBound { try text.requireAByte(at: at + run) }
      guard run >= counts.lowerBound else { return nil }
      if run > body.count { body = bytes[at..<(at + run)] }
      at += run
    }
  }
  if body.isOneCharacterRepeated { return nil }
  // hyphens that lead to no more of a word are none of a longer one's, as those of `-->`
  let next = bytes[at...].firstIndex { $0 != dash } ?? bytes.count
  try text.requireAByte(at: next)
  return next < bytes.count && word.contains(bytes[next]) ? nil : at
}

extension HeldOfAText {
  /// Throws where the byte at `at` is one of the text's that is not held.
  fileprivate func requireAByte(at: Int) throws(GoesOnPastWhatIsHeld) {
    if case .none = rest { return }
    if at >= bytes.count { throw GoesOnPastWhatIsHeld() }
  }

  /// Whether `written` stands at `at`.
  fileprivate func holds(_ written: [UInt8], at: Int) throws(GoesOnPastWhatIsHeld) -> Bool {
    let there = bytes[at...].prefix(written.count)
    guard written.starts(with: there) else { return false }
    if there.count < written.count { try requireAByte(at: there.endIndex) }
    return there.count == written.count
  }
}

private let dash = UInt8(ascii: "-")
private let lineFeed = UInt8(ascii: "\n")
private let fiveDashes = Array("-----".utf8)
/// The least of base64 in a row that is a key's body: its lines are of 64 characters or more, but the last.
private let leastBodyInPEM = 40
/// What begins a line that may stand between a private key's first line and its body: of a key with a password, and
/// OpenPGP's.
private let headersInArmour = [
  "Proc-Type:", "DEK-Info:", "Version:", "Comment:", "MessageID:", "Hash:", "Charset:",
]
/// How many lines may stand between a private key's first line and its body: each header once, and the empty line.
package let mostLinesBeforeABodyInPEM = headersInArmour.count + 1

/// The escape that stands at `at`, as a string's source or an address writes a character: `\n`, `\r`, `\t`, `\x3d`,
/// `\u003d`, `%3D`. Nil where none does.
private func escape(at: Int, in text: ArraySlice<UInt8>) -> ArraySlice<UInt8>? {
  func hexadecimal(_ count: Int, after sign: Int) -> ArraySlice<UInt8>? {
    let number = text[at...].dropFirst(sign).prefix(count)
    return number.count == count && number.allSatisfy(hexadecimals.contains)
      ? text[at..<number.endIndex] : nil
  }
  if text[at] == UInt8(ascii: "%") { return hexadecimal(2, after: 1) }
  guard text[at] == UInt8(ascii: "\\") else { return nil }
  return switch text[at...].dropFirst().first {
  case UInt8(ascii: "n"), UInt8(ascii: "r"), UInt8(ascii: "t"): text[at...(at + 1)]
  case UInt8(ascii: "x"): hexadecimal(2, after: 2)
  case UInt8(ascii: "u"): hexadecimal(4, after: 2)
  default: nil
  }
}

/// How a terminal's escape is written before the `[` of a colour, as it is or as a source or JSON writes it, in small
/// letters.
private let escapesOfAColour = ["\u{1B}", #"\x1b"#, #"\u001b"#, #"\u{1b}"#, #"\033"#, #"\e"#]
  .map { Array($0.utf8) }
private let bracket = UInt8(ascii: "[")

/// Past the `32m` that begins at `start`, within what sets a terminal's colour (ESC `[1;32m`) or clears its line (ESC
/// `[K`), as a program's output may have it before a key; nil where that does not end there: another number follows, or
/// what is no colour's, or the number goes on to the end of what is held, which is waited for as any word is, and with no
/// more held than its last digit where it is long (`lastDigit`). Whether `start` stands within a colour the look carries
/// on (`LookForKeys.isInAColour`), so the text before it need not be held.
private func endOfAColour(at start: Int, in bytes: [UInt8]) -> Int? {
  let end = bytes[start...].drop(while: digits.contains)
  return end.first.map("mK".utf8.contains) == true ? end.startIndex + 1 : nil
}

/// Whether a byte is one of those between the `[` of a colour and its last letter.
private func isOfAColoursNumbers(_ byte: UInt8) -> Bool {
  digits.contains(byte) || byte == UInt8(ascii: ";")
}

/// Whether one of `escapesOfAColour` stands right before `at`: by its bytes, as a character that joins the next one to
/// itself would hide where the escape begins.
private func isBehindAnEscapeOfAColour(_ at: Int, in bytes: [UInt8]) -> Bool {
  escapesOfAColour.contains { escape in
    bytes[..<at].suffix(escape.count).elementsEqual(escape) {
      ((0x41...0x5A).contains($0) ? $0 | 0x20 : $0) == $1
    }
  }
}

/// Whether an escape is a line feed.
private func isALineFeed(_ escape: ArraySlice<UInt8>) -> Bool {
  [#"\n"#, "%0a", #"\x0a"#, #"\u000a"#].contains(
    String(decoding: escape, as: UTF8.self).lowercased())
}

/// The end of a private key in PEM that begins at `start`, or of one in OpenPGP's armour, which is written alike. After
/// its first line comes the body (`firstOfTheBody`); nil where none does, as in a rule against secrets. The key ends with
/// its last line, whatever stands between that and the body; where it has none, it ends with the body
/// (`endOfABodyWithNoLastLine`). So a body alone is no key, and a known limit is a commit that puts one under a first line
/// that origin holds already: the lines a commit adds are read, and the first line is none of them. Another is a first
/// line whose spaces are written `%20`, as in an address.
private func endOfAPrivateKey(
  in held: HeldOfAText, from start: Int
) throws(GoesOnPastWhatIsHeld) -> Int? {
  let bytes = held.bytes
  guard let begun = try endOfALine("BEGIN", in: held, from: start) else { return nil }
  // what stands behind the next line of PEM's own is of another key, or of none
  let hyphens =
    bytes.indices[begun...].first { bytes[$0...].starts(with: fiveDashes) } ?? bytes.count
  if hyphens == bytes.count, case .toCome = held.rest { throw GoesOnPastWhatIsHeld() }
  let text = bytes[begun..<hyphens]
  // OpenPGP has an empty line before its body
  let isOpenPGPs = bytes[start..<begun].hasSuffix("BLOCK-----")
  let looked = firstOfTheBody(in: text, linesBefore: isOpenPGPs ? 2 : 1)
  guard let body = looked.body else {
    if hyphens == bytes.count, mayABodyFollow(looked.last, in: text) {
      try held.requireAByte(at: hyphens)
    }
    return nil
  }
  // the last five of more hyphens, as a patch puts one before a line it takes out
  let more = bytes[hyphens...].prefix { $0 == dash }.count - fiveDashes.count
  if hyphens < bytes.count {
    try held.requireAByte(at: hyphens + fiveDashes.count + max(0, more))
    if let last = try endOfALine("END", in: held, from: hyphens + max(0, more)) { return last }
  }
  // in a string of JSON the closing quote bounds the last line too
  if let quote = closingQuote(in: text, ofTheBodyOn: body),
    let itsBody = firstOfTheBody(in: text[..<quote], linesBefore: isOpenPGPs ? 2 : 1).body
  {
    return endOfABodyWithNoLastLine(in: text[..<quote], from: itsBody)
  }
  return endOfABodyWithNoLastLine(in: text, from: body)
}

/// The quote that closes the string of JSON a private key stands in, by what follows it: a bracket, a comma with an object's
/// next name after it, or nothing. nil where the body does not stand in the string its first line does, or where no such
/// quote is, as another string may go on with the body then, in a list or in a source that adds one to the next.
private func closingQuote(in text: ArraySlice<UInt8>, ofTheBodyOn first: LineOfText) -> Int? {
  let quote = UInt8(ascii: "\"")
  guard text.first == UInt8(ascii: "\\"), let run = bodiesInPEM(in: text, first.text).first,
    !text[..<run.lowerBound].contains(quote)
  else { return nil }
  return text[run.upperBound...].indices.first { at in
    guard text[at] == quote else { return false }
    let after = afterSpace(text[(at + 1)...])
    guard after.first == UInt8(ascii: ",") else {
      return after.first.map("}]".utf8.contains) != false
    }
    let name = afterSpace(after.dropFirst())
    guard name.first == quote, let end = name.dropFirst().firstIndex(of: quote) else {
      return false
    }
    return afterSpace(name[(end + 1)...]).first == UInt8(ascii: ":")
  }
}

/// Past the space between two words of JSON, and past the backslash of a quote in JSON that a string holds.
private func afterSpace(_ text: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
  text.drop { " \t\r\n\\".utf8.contains($0) }
}

/// A line of a text, or of a string in a source, whose line ends with an escape: where it stands, with neither end, and
/// where the next begins, nil where none does.
private typealias LineOfText = (text: Range<Int>, next: Int?)

/// The line that begins at `start`. An escaped end and the text's own behind it, with no word between (`\n" +`), are one.
private func line(in text: ArraySlice<UInt8>, from start: Int) -> LineOfText {
  var at = start
  while at < text.endIndex {
    if text[at] == lineFeed { return (start..<at, at + 1) }
    guard let escape = escape(at: at, in: text) else {
      at += 1
      continue
    }
    if isALineFeed(escape) {
      var end = escape.endIndex
      while end < text.endIndex, text[end] != lineFeed, !lettersAndDigits.contains(text[end]),
        OneGateSteps.escape(at: end, in: text) == nil
      { end += 1 }
      let isOneEnd = end < text.endIndex && text[end] == lineFeed
      return (start..<at, isOneEnd ? end + 1 : escape.endIndex)
    }
    at = escape.endIndex
  }
  return (start..<at, nil)
}

/// The first line of a private key's body, told by a run of base64 on it that is a body's by `runsOfABody`, whatever stands
/// before the run: a quote, a margin, a number, a command. It is the line of `text`'s
/// beginning or one of the next, with at most `most` lines before it that hold no such run; a header (`headersInArmour`)
/// is not counted, and one line more may stand after the last. `last` is the last line looked at.
private func firstOfTheBody(
  in text: ArraySlice<UInt8>, linesBefore most: Int
) -> (body: LineOfText?, last: LineOfText) {
  var (at, left) = (text.startIndex, most)
  while true {
    let line = line(in: text, from: at)
    if !runsOfABody(on: line, in: text).isEmpty { return (line, line) }
    left = isAHeaderInArmour(line, in: text) ? 1 : left - 1
    guard left >= 0, let next = line.next else { return (nil, line) }
    at = next
  }
}

private func isAHeaderInArmour(_ line: LineOfText, in text: ArraySlice<UInt8>) -> Bool {
  headersInArmour.contains { text[line.text].firstRange(of: $0.utf8) != nil }
}

/// Whether the body may stand behind the end of `text`, the last line looked at for one being `last`. Where that has no
/// end: a header or an empty line, or one that ends in a run of base64 which may go on as a body's, as it is as long as one
/// or no word stands before it. Where it has one: a run as long as a body's stands on it, of which the next line that is
/// not empty tells more, and none such is there, or it has no end and is no longer yet than the line above. A line of
/// another text that goes on so far, as a program's that is written on one, is no private key's.
private func mayABodyFollow(_ last: LineOfText, in text: ArraySlice<UInt8>) -> Bool {
  guard var next = last.next else {
    if isAHeaderInArmour(last, in: text) || words(in: text, last.text).isEmpty { return true }
    let run = text[last.text].reversed().prefix(while: base64.contains).count
    let begins = last.text.upperBound - run
    return run >= leastBodyInPEM
      || run > 0 && words(in: text, last.text.lowerBound..<begins).isEmpty
  }
  if bodiesInPEM(in: text, last.text).isEmpty { return false }
  while true {
    let line = line(in: text, from: next)
    guard let after = line.next else {
      return words(in: text, line.text).isEmpty || line.text.count <= last.text.count
    }
    guard words(in: text, line.text).isEmpty else { return false }
    next = after
  }
}

/// The runs on a line that are a private key's body, of those as long as one's (`bodiesInPEM`): each holds a small letter, a
/// capital and a digit, by itself or with a run of its length on the next line that is not empty. A sum has no capital, or
/// no small letter, and a long name or a path seldom a digit; one line of a body may have none either, as the first of an
/// RSA key's, whose beginning is the same letters in each, has not in one of some thousands. Below the first line, whose
/// run is `wholeLine` long, a run of that length is the body's too.
private func runsOfABody(
  on itsLine: LineOfText, in text: ArraySlice<UInt8>, below wholeLine: Int? = nil
) -> [Range<Int>] {
  func kinds(_ run: Range<Int>) -> Set<Int> {
    Set(
      [smallLetters, capitals, digits].enumerated().filter {
        text[run].contains(where: $1.contains)
      }
      .map(\.offset))
  }
  let runs = bodiesInPEM(in: text, itsLine.text)
  if runs.allSatisfy({ kinds($0).count == 3 }) { return runs }
  var next = itsLine.next.map { line(in: text, from: $0) }
  while let empty = next, words(in: text, empty.text).isEmpty {
    next = empty.next.map { line(in: text, from: $0) }
  }
  var kindsBelow: [Int: Set<Int>] = [:]
  for run in next.map({ bodiesInPEM(in: text, $0.text) }) ?? [] {
    kindsBelow[lengthInPEM(run, in: text), default: []].formUnion(kinds(run))
  }
  return runs.filter { run in
    let length = lengthInPEM(run, in: text)
    return length == wholeLine || kinds(run).union(kindsBelow[length] ?? []).count == 3
  }
}

/// How long a run of base64 is, without the backslash of a slash written `\/`.
private func lengthInPEM(_ run: Range<Int>, in text: ArraySlice<UInt8>) -> Int {
  text[run].count { $0 != UInt8(ascii: "\\") }
}

/// Where the body that begins on the line `first` ends, as no line of PEM's own says: with the last line in a row that
/// holds a run as long as a body's, and the shorter piece after it, which is the body's last: the word after a space on
/// the same line, or the next line's. On each line after the first the body is the word that has as many before it as
/// the first line's has (the number `cat -n` gives, `echo`, a path that may be as long as a body), or the line's last
/// where it has fewer; empty lines may stand between two of them. What is left of a key is worse than a word too few. A
/// line with a long run that is no body's (`runsOfABody`), as a long name or a path, is no part of the key, nor is a word
/// before that run (`@Test`), but where it ends with the padding of base64 or stands behind the same character as the body
/// on the first line, as a body's last piece does. A known limit is a last line of 40 characters or more, and fewer than a
/// whole line's, with neither a digit nor padding: it is left.
private func endOfABodyWithNoLastLine(in text: ArraySlice<UInt8>, from first: LineOfText) -> Int {
  var (last, end) = (first, first.text.upperBound)
  var (wordsBefore, wholeLine, beforeTheBody) = (0, 0, UInt8?.none)
  func byte(before run: Range<Int>, on itsLine: LineOfText) -> UInt8? {
    run.lowerBound > itsLine.text.lowerBound ? text[run.lowerBound - 1] : nil
  }
  if let body = runsOfABody(on: first, in: text).last {
    (end, wholeLine) = (body.upperBound, lengthInPEM(body, in: text))
    wordsBefore = words(in: text, first.text.lowerBound..<body.lowerBound).count
    beforeTheBody = byte(before: body, on: first)
  }
  var piece: Range<Int>?
  while let start = last.next {
    var next = line(in: text, from: start)
    let isBehindAnEmptyLine = words(in: text, next.text).isEmpty
    while words(in: text, next.text).isEmpty, let after = next.next {
      next = line(in: text, from: after)
    }
    let itsWords = words(in: text, next.text)
    piece = itsWords.dropFirst(wordsBefore).first ?? itsWords.last
    guard let word = piece else { break }
    guard
      let body = runsOfABody(on: next, in: text, below: wholeLine)
        .last(where: { $0.upperBound > word.lowerBound })
    else {
      let itsPiece = base64(around: word.lowerBound, in: text, next.text)
      let isOfAKey =
        text[itsPiece].last == UInt8(ascii: "=")
        || (itsPiece.count < leastBodyInPEM && byte(before: itsPiece, on: next) == beforeTheBody)
      if isBehindAnEmptyLine || (!isOfAKey && !bodiesInPEM(in: text, next.text).isEmpty) {
        piece = nil
      }
      break
    }
    (last, end) = (next, body.upperBound)
  }
  let behind = text[end..<last.text.upperBound].drop { $0 == UInt8(ascii: " ") }
  if behind.startIndex > end, behind.first.map(lettersAndDigits.contains) == true {
    return endOfBase64(in: text, from: behind.startIndex)
  }
  return last.next == nil ? end : piece.map { endOfBase64(in: text, from: $0.lowerBound) } ?? end
}

/// The runs of base64 on a line that are as long as a private key's body.
private func bodiesInPEM(in text: ArraySlice<UInt8>, _ line: Range<Int>) -> [Range<Int>] {
  var (runs, at): ([Range<Int>], Int) = ([], line.lowerBound)
  while at < line.upperBound {
    let end = endOfBase64(in: text, from: at)
    if end - at >= leastBodyInPEM { runs.append(at..<end) }
    at = max(end, at + 1)
  }
  return runs
}

/// The runs of letters and digits on a line.
private func words(in text: ArraySlice<UInt8>, _ line: Range<Int>) -> [Range<Int>] {
  text[line].split { !lettersAndDigits.contains($0) }.map { $0.startIndex..<$0.endIndex }
}

/// The run of base64 on a line that `at` stands in.
private func base64(around at: Int, in text: ArraySlice<UInt8>, _ line: Range<Int>) -> Range<Int> {
  let before = text[line.lowerBound..<at].reversed().prefix(while: base64.contains).count
  return (at - before)..<endOfBase64(in: text, from: at)
}

/// Past the base64 that stands at `start`, a slash in it written `\/` too, as some write JSON.
private func endOfBase64(in text: ArraySlice<UInt8>, from start: Int) -> Int {
  var at = start
  while at < text.endIndex {
    if base64.contains(text[at]) {
      at += 1
    } else if text[at...].starts(with: #"\/"#.utf8) {
      at += 2
    } else {
      break
    }
  }
  return at
}

/// The end of a line of PEM's own that names a private key, `-----BEGIN RSA PRIVATE KEY-----`, or of OpenPGP's.
private func endOfALine(
  _ word: String, in text: HeldOfAText, from start: Int
) throws(GoesOnPastWhatIsHeld) -> Int? {
  let begins = fiveDashes + Array("\(word) ".utf8)
  guard try text.holds(begins, at: start) else { return nil }
  let label = text.bytes[(start + begins.count)...].prefix(while: labelInPEM.contains)
  try text.requireAByte(at: label.endIndex)
  guard label.hasSuffix("PRIVATE KEY") || label.elementsEqual("PGP PRIVATE KEY BLOCK".utf8),
    try text.holds(fiveDashes, at: label.endIndex)
  else { return nil }
  return label.endIndex + fiveDashes.count
}

/// `text` with each key written as `words` says of its kind and its bytes, and how many of each kind there were.
package func replacingKeys(
  in text: String, by words: (_ kind: String, _ key: ArraySlice<UInt8>) -> String
)
  -> (text: String, counts: [String: Int])
{
  let bytes = Array(text.utf8)
  let keys = keysOfServices(in: bytes)
  return (
    replacing(keys[...], in: bytes[...], by: words),
    keys.reduce(into: [:]) { $0[$1.kind, default: 0] += 1 }
  )
}

/// `bytes` as a text, with each of `keys`, all of which stand in it, written as `words` says.
private func replacing(
  _ keys: ArraySlice<(kind: String, bytes: Range<Int>)>, in bytes: ArraySlice<UInt8>,
  by words: (_ kind: String, _ key: ArraySlice<UInt8>) -> String
) -> String {
  var (written, end): ([UInt8], Int) = ([], bytes.startIndex)
  for key in keys {
    written += bytes[end..<key.bytes.lowerBound] + Array(words(key.kind, bytes[key.bytes]).utf8)
    end = key.bytes.upperBound
  }
  return String(decoding: written + bytes[end...], as: UTF8.self)
}

/// `text` as it may be printed: a key in it, as in a path or in what git answered, is told by its kind.
/// It is given a text whole: of a part of a key that was cut before, nothing tells what it is (`cutWithoutKeys`). Whatever
/// goes through `say` is masked there; what goes elsewhere (a message, a finding) where it goes.
package func withoutKeys(_ text: String) -> String {
  replacingKeys(in: text) { kind, _ in "<\(kind)>" }.text
}

/// No key of a service is longer, a private key of 16384 bits among them.
private let mostBytesOfAKey = 32 * 1024

/// `withoutKeys` of the end of a text, `bytes`, before which more of it stands: they may begin within a private key, whose
/// other lines nothing tells for a key's then. So what stands in the first `mostBytesOfAKey` of them is left out, up to the
/// end of a line where anything stands behind that, and a key that begins there whole. The keys are looked for first, as
/// one that begins there would else be cut, and the rest of it told.
package func withoutKeys(inTheEndOfAText bytes: [UInt8]) -> String {
  let keys = keysOfServices(in: bytes)
  /// `at`, or the end of the key that it falls in.
  func behindItsKey(_ at: Int) -> Int {
    keys.first { $0.bytes.lowerBound < at && at < $0.bytes.upperBound }?.bytes.upperBound ?? at
  }
  let least = behindItsKey(min(mostBytesOfAKey, bytes.count))
  var start = least
  // at the beginning of a line, and in no key
  while start > 0, start < bytes.count, bytes[start - 1] != lineFeed {
    start = behindItsKey(bytes[start...].firstIndex(of: lineFeed).map { $0 + 1 } ?? bytes.count)
  }
  let hasMore = bytes[start...].contains { !"\r\n".utf8.contains($0) }
  let from = hasMore ? start : least
  return replacing(
    keys.drop { $0.bytes.lowerBound < from }, in: bytes[from...]
  ) { kind, _ in "<\(kind)>" }
}

/// `withoutKeys`, then the lines joined into one, as an error or a script among a program's words has lines of its own: a
/// private key's last line, joined to the others, may be known for none.
package func onOneLineWithoutKeys(_ text: String) -> String {
  withoutKeys(text).split(whereSeparator: \.isNewline).joined(separator: " ")
}

/// Which part of a text too long to tell whole is told. A character is counted as UTF-16 counts it, and one of two units
/// that the cut falls in is left out at the end of a part and kept at its beginning; a line that is empty is not counted,
/// and not told.
package enum PartOfAText {
  case firstCharacters(Int)
  case lastCharacters(Int)
  case firstLines(Int)
  case lastLines(Int)
}

/// `withoutKeys`, then the cut, and whether that left anything out: how a text that is told is cut to its beginning or its
/// end, as a cut before the keys are masked may leave a part of one, which nothing knows for a key. The check
/// `a-text-told-is-cut-in-one-place` of one-gate.json refuses another such cut in the forms its `why` names. What leaves
/// lines out of a text's middle (`why`) gives the whole text to `withoutKeys` first, and what
/// takes single lines out of a file too long to be held (`firstLinesOfFailures`) gives it each of those whole.
package func cutWithoutKeys(_ text: String, to part: PartOfAText) -> (
  text: String, leavesOut: Bool
) {
  let whole = withoutKeys(text)
  let units = whole.utf16
  func lines(_ kept: ([Substring]) -> ArraySlice<Substring>) -> (String, Bool) {
    let all = whole.split(whereSeparator: \.isNewline)
    let told = kept(all)
    return (told.joined(separator: "\n"), told.count < all.count)
  }
  switch part {
  case .firstCharacters(let most):
    let end = units.index(units.startIndex, offsetBy: most, limitedBy: units.endIndex)
    let kept = whole[..<(end ?? units.endIndex)]
    return (String(kept), kept.utf16.count < units.count)
  case .lastCharacters(let most):
    let start = units.index(units.endIndex, offsetBy: -most, limitedBy: units.startIndex)
    let kept = whole[(start ?? units.startIndex)...]
    return (String(kept), kept.utf16.count < units.count)
  case .firstLines(let most): return lines { $0.prefix(most) }
  case .lastLines(let most): return lines { $0.suffix(most) }
  }
}

/// The kind of each key a text holds, with the number from 1 of the line it begins on, as an editor counts them,
/// of LF, CRLF and CR.
package func keysByLine(in text: String) -> [(line: Int, kind: String)] {
  let bytes = text.utf8
  var (line, counted) = (1, text.startIndex)
  return keysOfServices(in: bytes).map { kind, key in
    let start = bytes.index(bytes.startIndex, offsetBy: key.lowerBound)
    line += text[counted..<start].count(where: \.isNewline)
    counted = start
    return (line, kind)
  }
}
