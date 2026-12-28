import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

// No key stands whole in this file, a made-up one neither, as GitHub refuses a push of one: each is put together as the
// tests run, of what it begins with and a body.

/// So many of the characters, over and over: a body no maker gave.
private func body(_ count: Int, of characters: String = "q7Zk3Xw9Rb") -> String {
  String((0..<count).map { Array(characters)[$0 % characters.count] })
}

private struct MadeUpKey {
  let kind: String
  /// what it begins with, up to its last part
  let beginning: String
  let body: String
  /// whether a longer body is none of the maker's
  var isOfOneLength = false

  var whole: String { beginning + body }
  /// What holds the form's beginning, or the form in a longer word, and is no key.
  var passing: [String] {
    [beginning, beginning + body.dropLast(), "x\(whole)", "x_\(whole)"]
      + (isOfOneLength ? ["\(whole)q", "\(whole)-q"] : [])
  }
}

/// Of the characters that a key of AWS's and one of age's are both made of.
private let base32 = "Q7ZK3XW2RP"

/// One or more of each kind but the private key in PEM, which stands on more lines than one.
private let madeUpKeys = [
  MadeUpKey(kind: "an Anthropic key", beginning: "sk-ant-api03-", body: body(80)),
  MadeUpKey(kind: "an OpenAI key", beginning: "sk-proj-", body: body(40)),
  MadeUpKey(kind: "an OpenAI key", beginning: "sk-svcacct-", body: body(40)),
  MadeUpKey(kind: "an OpenAI key", beginning: "sk-admin-", body: body(40)),
  MadeUpKey(kind: "an OpenAI key", beginning: "sk-", body: body(48), isOfOneLength: true),
  MadeUpKey(kind: "a GitHub token", beginning: "ghp_", body: body(36)),
  MadeUpKey(kind: "a GitHub token", beginning: "gho_", body: body(36)),
  MadeUpKey(kind: "a GitHub token", beginning: "ghu_", body: body(36)),
  MadeUpKey(kind: "a GitHub token", beginning: "ghs_", body: body(36)),
  MadeUpKey(kind: "a GitHub token", beginning: "ghr_", body: body(36)),
  MadeUpKey(
    kind: "a GitHub token", beginning: "github_pat_\(body(22))_", body: body(59),
    isOfOneLength: true),
  MadeUpKey(kind: "a Google key", beginning: "AIza", body: body(35), isOfOneLength: true),
  MadeUpKey(kind: "a Google key", beginning: "AQ.Ab", body: body(40)),
  MadeUpKey(kind: "a Google key", beginning: "GOCSPX-", body: body(28), isOfOneLength: true),
  MadeUpKey(
    kind: "an AWS key", beginning: "AKIA", body: body(16, of: base32), isOfOneLength: true),
  MadeUpKey(
    kind: "an AWS key", beginning: "ASIA", body: body(16, of: base32), isOfOneLength: true),
  MadeUpKey(kind: "a Slack token", beginning: "xoxb-1234567890-", body: body(20)),
  MadeUpKey(kind: "a Slack token", beginning: "xoxp-1234567890-", body: body(20)),
  MadeUpKey(kind: "a Slack token", beginning: "xapp-1-A012345-1234567890-", body: body(20)),
  MadeUpKey(kind: "a Stripe key", beginning: "sk_live_", body: body(24)),
  MadeUpKey(kind: "a Stripe key", beginning: "rk_live_", body: body(24)),
  MadeUpKey(kind: "a Stripe key", beginning: "sk_org_live_", body: body(24)),
  MadeUpKey(kind: "an npm token", beginning: "npm_", body: body(36), isOfOneLength: true),
  MadeUpKey(kind: "a Hugging Face token", beginning: "hf_", body: body(34), isOfOneLength: true),
  MadeUpKey(
    kind: "a Telegram bot's token", beginning: "12345678:AA", body: body(33), isOfOneLength: true),
  MadeUpKey(kind: "a Tailscale key", beginning: "tskey-auth-kQ7CNTRL-", body: body(20)),
  MadeUpKey(kind: "a GitLab access token", beginning: "glpat-", body: body(20)),
  MadeUpKey(kind: "a Groq key", beginning: "gsk_", body: body(52), isOfOneLength: true),
  MadeUpKey(kind: "an xAI key", beginning: "xai-", body: body(80), isOfOneLength: true),
  MadeUpKey(
    kind: "an age key", beginning: "AGE-SECRET-KEY-1", body: body(58, of: base32),
    isOfOneLength: true),
  MadeUpKey(
    kind: "an age key", beginning: "AGE-SECRET-KEY-PQ-1", body: body(58, of: base32),
    isOfOneLength: true),
]
private let inPEM = "a private key in PEM"
private let anthropic = madeUpKeys[0]

/// PEM's own line that names a private key; the word before the name where it has one, as `RSA `.
private func line(_ end: String, _ of: String = "") -> String {
  "-----\(end) \(of)PRIVATE KEY-----"
}

/// Whether a text shows any of a key past what its kind begins with: a character right after that, or three in a row of
/// the body, which stand in no word of a refusal, nor in a commit's short id.
private func tells(_ said: String, of key: MadeUpKey) -> Bool {
  let body = Array(key.body)
  return said.contains(key.beginning + String(body[0]))
    || (0...(body.count - 3)).contains { said.contains(String(body[$0..<($0 + 3)])) }
}

/// Of a text held whole, and where one read byte by byte is told to hold other keys, or the same on other lines, that
/// too.
private func kinds(in text: String) -> [String] {
  let whole = keysByLine(in: text.replacing("\r\n", with: " \n").replacing("\r", with: " "))
  let read = keysRead(byteByByte: text.utf8)
  let isTheSame = whole.elementsEqual(read) { $0.line == $1.line && $0.kind == $1.kind }
  return keysOfServices(in: text.utf8).map(\.kind)
    + (isTheSame ? [] : ["read byte by byte: \(read), and whole: \(whole)"])
}

/// The keys of a text that is looked at anew with each byte, each with the number of its line, which ends at a line
/// feed.
private func keysRead(byteByByte text: some Sequence<UInt8>) -> [(line: Int, kind: String)] {
  var keys = KeysInAText(lookingEach: 1)
  var line = 1
  keys.lineBegins(line)
  for byte in text {
    keys.read([byte])
    if byte == UInt8(ascii: "\n") {
      line += 1
      keys.lineBegins(line)
    }
  }
  keys.textEnds()
  return keys.found
}

/// The keys of a text of any length, given as a patch's pieces are.
private func keysRead(ofLines lines: [String]) -> [String] {
  var keys = KeysInAText()
  for (at, line) in lines.enumerated() {
    keys.lineBegins(at + 1)
    var rest = Array(line.utf8)[...]
    while !rest.isEmpty {
      keys.read(rest.prefix(bytesReadAtOnce))
      rest = rest.dropFirst(bytesReadAtOnce)
    }
    keys.read([UInt8(ascii: "\n")])
  }
  keys.textEnds()
  return keys.found.map { "\($0.line): \($0.kind)" }
}

/// Wherever a piece ends, the keys are those of the whole text, on the same lines: each kind alone, beside what a key may
/// stand beside, and what only begins as one.
@Test func aKeyIsFoundWhereverAPieceOfItsTextEnds() {
  let key = anthropic.whole
  let pem = [line("BEGIN"), body(64), body(40), line("END")].joined(separator: "\n")
  let texts =
    madeUpKeys.map { "a \($0.whole) b" } + madeUpKeys.flatMap(\.passing) + [
      key, "\(key)\n\(key)", "--\(key)--", "%20\(key)", "\\u003d\(key)",
      "\u{1B}[1;32m\(key)\u{1B}[0m",
      "金鑰\(key)。", "x\(key)", "\(key)é", pem, "a\n--\(pem)--\n\(key)",
      "\(line("BEGIN"))\n\(body(40))",
      "\(line("BEGIN"))\nof none\n\(key)", pem.replacing("\n", with: "\\n"),
    ]
  var otherwise: [String] = []
  for text in texts {
    let whole = keysByLine(in: text).map { "\($0.line): \($0.kind)" }
    let bytes = Array(text.utf8)
    // each place that a first piece can end at, and then pieces of one size
    for (first, size) in bytes.indices.map({ ($0, bytes.count) }) + (1...9).map({ ($0, $0) }) {
      var keys = KeysInAText(lookingEach: 1)
      var (at, number, end) = (0, 1, first)
      keys.lineBegins(number)
      while at < bytes.count {
        // the caller begins a line where the last has ended, as a patch's pieces do
        let upTo = bytes[at..<min(end, bytes.count)].firstIndex(of: UInt8(ascii: "\n"))
        let next = upTo.map { $0 + 1 } ?? min(end, bytes.count)
        keys.read(bytes[at..<next])
        if upTo != nil {
          number += 1
          keys.lineBegins(number)
        }
        at = next
        if at >= end { end += size }
      }
      keys.textEnds()
      let read = keys.found.map { "\($0.line): \($0.kind)" }
      if read != whole { otherwise.append("by \(first), then \(size): \(read), not \(whole)") }
    }
  }
  #expect(otherwise.isEmpty, "\(otherwise.count) are read otherwise, as \(otherwise.prefix(10))")
}

/// What may be a key is waited for no longer than `mostHeldOfAKey`, and none is let pass for that: a private key whose
/// last line stands further is told as one, and what has not come to an end is told as what begins as a key.
@Test func aKeyLongerThanIsHeldIsTold() {
  let far = mostHeldOfAKey + 3 * bytesReadAtOnce
  let begun =
    "does and has not ended \(mostHeldOfAKey) bytes on, where the look for its end stops"
  let bodies = Array(repeating: body(64), count: far / 64)
  let comments = Array(repeating: "Comment: \(body(20))", count: far / 25)
  let key = anthropic.whole
  let after = [key, "", key]
  func told(_ lines: [String]) -> [String] { keysRead(ofLines: lines) }
  let afterBodies = [bodies.count + 2, bodies.count + 4].map { "\($0): \(anthropic.kind)" }
  #expect(told([line("BEGIN")] + bodies + after) == ["1: \(inPEM)"] + afterBodies)
  #expect(
    told([line("BEGIN")] + bodies + [line("END")] + after).first == "1: \(inPEM)")
  #expect(
    told([line("BEGIN")] + comments + bodies.prefix(3)) == ["1: what begins as \(inPEM) \(begun)"])
  #expect(
    told([line("BEGIN"), String(repeating: " ", count: far), body(64)])
      == ["1: what begins as \(inPEM) \(begun)"])
  #expect(
    told([key + body(far), key]) == [
      "1: what begins as an Anthropic key \(begun)", "2: an Anthropic key",
    ])
  #expect(
    told(["x", "glpat-" + body(far) + ".x"]) == ["2: what begins as a GitLab access token \(begun)"]
  )
}

/// A line of any length, as minified text is, is looked through to its end, and what only names a key there begins
/// none.
@Test func aKeyAtTheEndOfALineOfAnyLengthIsFound() {
  let far = mostHeldOfAKey + 3 * bytesReadAtOnce
  let code = String(repeating: "if(a.b!==c){d(\"e f\")};", count: far / 24)
  let key = anthropic.whole
  let named = "a.indexOf(\"\(line("BEGIN"))\");"
  for before in [
    code, body(far) + " ", String(repeating: "a.b:", count: far / 4) + " ", named + code,
  ] {
    #expect(
      keysRead(ofLines: ["", before + key, key]) == [
        "2: \(anthropic.kind)", "3: \(anthropic.kind)",
      ])
  }
  #expect(keysRead(ofLines: [named, "", code, code]) == [])
}

/// A key behind a row of hyphens of any length is that of the text held whole, wherever in the row, in the key or behind it
/// the look comes to the most that it waits for, and also where the row stands behind an escape; and a word there is none.
@Test func whatStandsBehindARowOfHyphensOfAnyLengthIsReadAsHeldWhole() {
  let pem = [line("BEGIN"), body(64), body(40), line("END")].joined(separator: "\n")
  let lengths =
    [0, 1, 3].flatMap { more in
      [-40, -5, -1, 0, 1, 7].map { mostHeldOfAKey + more * bytesReadAtOnce + $0 }
    }
  var otherwise: [String] = []
  for length in lengths {
    let row = String(repeating: "-", count: length)
    for (text, kinds) in [
      (row + anthropic.whole, [anthropic.kind]), ("%20" + row + anthropic.whole, [anthropic.kind]),
      (row + pem, [inPEM]), (row + "sketch of a day", []), (row, []),
    ] {
      let whole = keysOfServices(in: text.utf8).map(\.kind)
      let read = keysRead(ofLines: text.split(separator: "\n").map(String.init))
      if whole != kinds || read != kinds.map({ "1: \($0)" }) {
        otherwise.append(
          "\(length) before \(text.dropFirst(length).prefix(12)): \(read), and whole \(whole)")
      }
    }
  }
  #expect(otherwise.isEmpty, "\(otherwise.count) are read otherwise, as \(otherwise.prefix(6))")
}

/// What `one-gate private-names` ended with, and all it said, as it was printed.
private func ended(
  _ words: [String], in folder: String,
  listed: @escaping () throws -> [PrivateRepository] = { ["owner/kite"] },
  print: (String) throws -> Void = { _ in }
) -> (status: Int32, said: String) {
  var said: [String] = []
  let status = privateNamesMain(
    words, in: folder,
    say: { said.append($0.asPrinted) }, print: print, privateRepositories: listed)
  return (status, said.joined(separator: "\n"))
}

/// What `one-gate test`'s look refused, as it is printed, or nil, and all it said.
private func looked(
  in folder: String, listed: () throws -> [PrivateRepository] = { ["owner/kite"] }
) throws -> (refused: String?, said: [Line]) {
  var said: [Line] = []
  do {
    try refuseKeysAndPrivateNames(
      repository: folder, say: { said.append($0) }, privateRepositories: listed)
  } catch let refused as Refused {
    return (Line.failed(refused.description).asPrinted, said)
  }
  return (nil, said)
}

/// A clone whose origin, at `address`, holds its first commit, `files`.
private func inAClone(
  _ files: [String: String] = ["README.md": "a tool\n"],
  of address: String = "git@github.com:owner/tool.git", _ work: (String) throws -> Void
) throws {
  try inRepository(files) { folder in
    try setOriginOnGitHub(address, in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try work(folder)
  }
}

private func shortOfHead(in folder: String) throws -> String {
  try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
}

@Test func eachKindOfKeyIsRefusedInTheLinesACommitAdds() throws {
  #expect(Set(madeUpKeys.map(\.kind) + [inPEM]) == Set(kindsOfKeys.map(\.name)))
  try inAClone { folder in
    let pem = MadeUpKey(kind: inPEM, beginning: line("BEGIN"), body: "\n\(body(40))")
    let all = madeUpKeys + [pem]
    // so many to a commit as it is told by their places
    for start in stride(from: 0, to: all.count, by: mostPlacesKept) {
      let some = all[start..<min(start + mostPlacesKept, all.count)]
      let lines = some.map { "let key = \"\n\($0.whole)" }
      try write(["src/a\(start).swift": lines.joined(separator: "\n") + "\n"], in: folder)
      try commit("Of nothing", in: folder)
      let short = try shortOfHead(in: folder)
      let read = ended(["--commit", "HEAD"], in: folder)
      #expect(read.status == keyFound)
      let places = read.said.split(separator: "\n").prefix { $0.contains("commit \(short), ") }
      #expect(
        places.map { $0.replacing("one-gate private-names: ", with: "") }
          == some.enumerated().map {
            "commit \(short), src/a\(start).swift:\(2 * $0.offset + 2): \($0.element.kind)"
          })
      #expect(some.filter { tells(read.said, of: $0) }.map(\.beginning) == [])
    }
  }
}

@Test func whatOnlyBeginsAsAKeyOrStandsInALongerWordPasses() throws {
  let passing =
    madeUpKeys.flatMap(\.passing) + [
      // a rule against secrets, a test and AWS's own documents
      "refuse: ['\(line("BEGIN"))', '\(line("BEGIN", "RSA "))']",
      "let refused = \"sk-ant-\" + \"x\"; let made = \"sk-ant-notakeybutawordofatest\"",
      "AKIA" + "IOSFODNN7" + "EXAMPLE",
      line("BEGIN"), body(39), "x\(line("BEGIN"))", body(40),
      // a long name and a path beside a line that names a key
      "// a patch takes out \(line("BEGIN"))",
      "@Test func aPrivateKeyThatAPatchTakesOutIsFoundInItsPlace() {", "text",
      "\(line("BEGIN")) in projects/onegate/Sources/OneGateBackground/Background", "text",
      line("BEGIN"), "whose sum is \(String(repeating: "09af", count: 16))",
      "\(line("BEGIN")) of commit \(String(repeating: "7be1", count: 10))", "text",
      "[32m\(anthropic.whole)",
      line("BEGIN"), "", body(40), line("END"), body(40), line("BEGIN", "NO "), "text",
      "-----BEGIN PUBLIC KEY-----", body(64),
    ]
  let held = passing.flatMap { text in kinds(in: text).map { "\(text): \($0)" } }
  #expect(held == [])
  try inAClone { folder in
    try write(["rules.md": passing.joined(separator: "\n") + "\n"], in: folder)
    let look = try looked(in: folder)
    #expect(look.refused == nil)
    try commit("Tell of sk-ant- and ghp_", in: folder)
    let read = ended(["--commit", "HEAD"], in: folder)
    #expect(read.status == 0, "\(read)")
    #expect(
      read.said.hasPrefix(
        "one-gate private-names: commit \(try shortOfHead(in: folder)) holds none of the \(kindsOfKeys.count) kinds of "
          + "key OneGate knows and names none of the 1 private repositories GitHub gave ("),
      "\(read)")
  }
}

/// Where a key stands beside what a word is not made of, or behind what is no part of it.
@Test func aKeyIsFoundBesideWhateverIsNoPartOfIt() {
  let key = anthropic.whole
  for text in [
    key, "金鑰\(key)。", "\\n\(key)\\n", "-\(key)", "<!--\(key)-->", "https://x:\(key)@example.org",
    "KEY=\(key)",
    "x\u{0}\(key)\r\n",
    // behind an escape, as an address, JSON or a string's source writes a space, a quote, an equals sign
    "%20\(key)", "key%3D\(key)%26", "\\u003d\(key)", "\\u0022\(key)\\u0022", "\\x3d\(key)",
    "%0A%09\(key)", "%3d-\(key)",
    // behind a terminal's colour
    "\u{1B}[32m\(key)\u{1B}[0m", "\u{1B}[1;32m\(key)", "\u{1B}[m\(key)",
    "\\u001b[32m\(key)\\u001b[0m", "\\x1B[1;32m\(key)", "\\033[32m\(key)",
    "\\e[32m\(key)", "\\u{1B}[32m\(key)",
    // or behind what clears its line
    "\u{1B}[K\(key)", "\u{1B}[2K\(key)", "\\033[K\(key)",
  ] {
    #expect(kinds(in: text) == [anthropic.kind], "\(text.replacing(key, with: "<key>"))")
  }
  #expect(
    kinds(in: "https://api.telegram.org/bot12345678:AA\(body(33))/getMe")
      == ["a Telegram bot's token"])
}

/// The characters of an escape are none of the key's, and stay where it is replaced.
@Test func anEscapeBeforeAKeyIsNoPartOfIt() {
  for (kind, whole) in madeUpKeys.map({ ($0.kind, $0.whole) }) {
    for escape in ["%20", "\\u003d", "\\x3D", "\\n"] {
      #expect(
        withoutKeys("key\(escape)\(whole)") == "key\(escape)<\(kind)>",
        "\(escape) before \(kind)")
    }
  }
  for word in ["%2", "%zz", "\\u00", "\\xg1", "\\q", "u003d", "x3d"] {
    #expect(kinds(in: "\(word)\(anthropic.whole)") == [], "\(word) is no escape")
  }
}

/// What a document writes in a key's place is no key; a body that differs by one character is.
@Test func aBodyThatIsOneCharacterRepeatedIsNoKey() {
  for key in madeUpKeys {
    for character in ["x", "X", "0"] {
      let repeated = String(repeating: character, count: key.body.count)
      #expect(kinds(in: key.beginning + repeated) == [], "\(key.beginning) and \(character)")
    }
  }
  let repeated = String(repeating: "x", count: 63)
  #expect(kinds(in: "\(line("BEGIN"))\n\(repeated)x\n\(line("END"))") == [])
  // and a private key's body holds a small letter, a capital and a digit
  for (end, found) in [("y", []), ("Y", []), ("1", []), ("Y1", [inPEM])] {
    #expect(
      kinds(in: "\(line("BEGIN"))\n\(repeated)\(end)\n\(line("END"))") == found, "\(end)")
  }
  #expect(kinds(in: "gh" + "p_" + repeated.prefix(35) + "y") == ["a GitHub token"])
}

/// The first line of an RSA key's body begins with the same letters in each key of its size, and in one of some thousands no
/// digit follows them: with the line right below it, it is a body's all the same, and alone it is none.
@Test(arguments: ["MIIEpAIBAAKC" + "AQEA", "MIIJKAIBAAKC" + "AgEA"])
func aFirstLineWithNoDigitIsABodysWithTheLineBelowIt(beginning: String) {
  let first = beginning + body(48, of: "qZkXwRbTnM")
  let (begun, end) = (line("BEGIN", "RSA "), line("END", "RSA "))
  for between in ["\n", "\\n"] {
    let whole = [begun, first, body(64), body(20), end].joined(separator: between)
    #expect(kinds(in: whole) == [inPEM])
    #expect(withoutKeys("a \(whole)\nb") == "a <\(inPEM)>\nb")
    let cut = [begun, first, body(64), body(20)].joined(separator: between)
    #expect(withoutKeys("a \(cut)\n\nb") == "a <\(inPEM)>\n\nb")
  }
  // an empty line below it, as between two others of a body
  #expect(kinds(in: "\(begun)\n\(first)\n\n\(body(64))\n\(end)") == [inPEM])
  // a run of another length below it is of no body that it begins
  #expect(kinds(in: "\(begun)\n\(first)\n\(body(50))\n\(end)") == [])
  #expect(kinds(in: "\(begun)\n\(first)\n\(end)") == [])
  #expect(kinds(in: "\(begun)\n\(first)\n\(body(20))\n\(end)") == [])
}

/// Below a body with no END line, a line with a long name or a path is no part of the key, and stays whole; one of the body's
/// own that has no digit is as long as the others, and goes.
@Test func aLongNameBelowAPrivateKeyIsNoPartOfIt() {
  let key = "\(line("BEGIN"))\n\(body(64))\n\(body(64))"
  for below in [
    "@Test func aPrivateKeyThatAPatchTakesOutIsFoundInItsPlace() {",
    "projects/onegate/Sources/OneGateBackground/Background",
  ] {
    #expect(withoutKeys("\(key)\n\(below)\ntext") == "<\(inPEM)>\n\(below)\ntext")
  }
  let withNoDigit = body(64, of: "qZkXwRbTnM")
  // the last with a slash as some write it in JSON, a character more in the text and none in the line
  for own in [
    withNoDigit, "\(withNoDigit)\n\(body(12))", "\(body(43, of: "qZkXwRbTnM"))=",
    "\(withNoDigit.dropLast(9))\\/\(withNoDigit.prefix(8))\n\(body(12))",
  ] {
    #expect(withoutKeys("\(key)\n\(own)\n\nb") == "<\(inPEM)>\n\nb", "\(own)")
  }
  // the path behind a line of the key, and behind its last piece
  let path = "/srv/projects/service/configuration/keys/storage"
  for own in [
    "\(withNoDigit) \(path)\n\(body(12))", "\(body(12))+\(body(8))== \(path)",
    "\(body(12))\", \"\(path)", "Zkq\(withNoDigit.prefix(9)) \(path)",
  ] {
    let left = withoutKeys("\(key)\n\(own)\n\nb")
    #expect(!left.contains("q7Z"), "\(left)")
    #expect(!left.contains("Zk"), "\(left)")
  }
}

/// Hyphens after a key whose body takes none are of no longer word where they lead to nothing more.
@Test func aKeyWithHyphensAfterItIsFound() {
  let token = "ghp_\(body(36))"
  #expect(kinds(in: "<!--\(token)-->, \(token)--") == ["a GitHub token", "a GitHub token"])
  #expect(kinds(in: "\(token)--q") == [])
}

/// A token that has more after a dot is one key to its end, so that no part of it is left where it is replaced.
@Test(arguments: [
  "ghs_123456_\(body(30)).\(body(90)).\(body(60))", "ghs_\(body(40)).\(body(90)).\(body(60))",
  "glpat-\(body(30)).01.\(body(9))", "glpat-\(body(30)).\(body(9))",
])
func aTokenWithDotsIsOneKeyToItsEnd(token: String) {
  #expect(replacingKeys(in: "of \(token), as") { _, _ in "X" }.text == "of X, as")
}

/// The body of a private key stands behind its first line in each of the ways a file holds one, and goes with it where the
/// key is replaced.
@Test(arguments: [
  "\(line("BEGIN"))\n\(body(64))\n\(body(20))==\n\(line("END"))",
  "\(line("BEGIN", "OPENSSH "))\r\n\(body(70))\r\n\(body(70))\r\n\(line("END", "OPENSSH "))",
  "\(line("BEGIN"))\\n\(body(64))\\n\(body(20))\\n\(line("END"))",
  "\(line("BEGIN"))\\\\n\(body(64))\\\\n\(line("END"))",
  "\(line("BEGIN"))\n    \(body(64))\n    \(line("END"))",
  "\(line("BEGIN"))\\n\" +\n  \"\(body(64))\\n\" +\n  \"\(line("END"))",
  "\(line("BEGIN", "RSA "))\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,\(body(32))\n\n\(body(64))\n\(line("END", "RSA "))",
  "\(line("BEGIN"))\n\(body(64))\n\(body(64))\n\(body(12))",
  // an empty line between two of the body's
  "\(line("BEGIN"))\n\(body(64))\n\n\(body(64))\n\n\n\(body(64))\n\(body(12))",
  // each line's end a space, a space after the last, a tag, a slash as some write it in JSON
  "\(line("BEGIN")) \(body(64)) \(body(20))== \(line("END"))",
  "\(line("BEGIN"))\n\(body(64))\n\(body(20)) \n\(line("END"))",
  "\(line("BEGIN"))\\n\(body(30))\\/\(body(33))\\n\(body(9))\\/\(body(9))\\n\(line("END"))",
  // Python's bytes, and the lines a patch takes out, whose first hyphen is the patch's
  "\(line("BEGIN"))\\n\"\n  b\"\(body(64))\\n\"\n  b\"\(line("END"))",
  "\(line("BEGIN"))\n-\(body(64))\n-\(line("END"))",
])
func aPrivateKeyInPEMIsOneKeyToItsEnd(key: String) {
  #expect(kinds(in: key) == [inPEM])
  #expect(replacingKeys(in: "a \(key)\n\nb") { _, _ in "X" }.text == "a X\n\nb")
}

/// A private key as a listing shows it, with the number `cat -n` or `grep -n` gives each line or in a list of `echo`,
/// goes whole where the key is replaced, with its last line or with none.
@Test(arguments: [
  ["     1\t", "     2\t", "     3\t", "     4\t", "     5\t"],
  ["9:", "10:", "11:", "12:", "13:"],
  ["9:", "10-", "11-", "12-", "13-"],
  ["a/key.pem:1:", "a/key.pem:2:", "a/key.pem:3:", "a/key.pem:4:", "a/key.pem:5:"],
  ["echo \"", "echo \"", "echo \"", "echo \"", "echo \""],
])
func aPrivateKeyWithANumberOrAWordBeforeEachLineIsOneKeyToItsEnd(before: [String]) {
  let lines = [line("BEGIN"), body(64), body(64), "\(body(9))/\(body(9))==", line("END")]
  func listed(_ lines: [String]) -> String {
    zip(before, lines).map { $0 + $1 }.joined(separator: "\n")
  }
  for text in [listed(lines), listed(lines.dropLast())] {
    #expect(replacingKeys(in: "\(text)\n\nb") { _, _ in "X" }.text == "\(before[0])X\n\nb")
  }
}

/// A private key that stands whole in a string of JSON, and has no last line, ends with the string: what stands behind its
/// closing quote stays. The strings of a source or of a list, a line of the key in each, are the key's all the same.
@Test func aPrivateKeyInAStringOfJSONEndsAtItsClosingQuote() {
  for last in [body(64), "\(body(12))==", "\(body(12))\\n"] {
    let key = "\(line("BEGIN"))\\n\(body(64))\\n\(last)"
    for after in [", \"name\": \"kite\"}", ",\n  \"name\": \"kite\"\n}", "\n}\nand more", "]", ""] {
      let left = withoutKeys("{\"key\": \"\(key)\"\(after)")
      let end = last.hasSuffix("\\n") ? "\\n" : ""
      #expect(
        [end, ""].map { "{\"key\": \"<\(inPEM)>\($0)\"\(after)" }.contains(left),
        "\(left) of \(last) and \(after)")
    }
  }
  let lines = [line("BEGIN"), body(64), body(64), body(12)]
  for between in ["\\n\" +\n  \"", "\\n\",\n  \""] {
    let left = withoutKeys("[\"\(lines.joined(separator: between))\"]")
    #expect(left == "[\"<\(inPEM)>\"]")
  }
  // the first string holds a part of the body, and the next go on with it
  for between in ["\", \"", "\",\n  \""] {
    let strings = ["\(line("BEGIN"))\\n\(body(64))\\n", "\(body(64))\\n", "\(body(12))\\n"]
    let left = withoutKeys("[\"\(strings.joined(separator: between))\"]")
    #expect(left == "[\"<\(inPEM)>\\n\"]")
  }
  // in JSON that a string of JSON holds
  let held = #"{\"key\": \""# + "\(line("BEGIN"))\\\\n\(body(64))" + #"\", \"name\": \"kite\"}"#
  #expect(withoutKeys(held) == #"{\"key\": \"<"# + inPEM + #">\", \"name\": \"kite\"}"#)
}

/// The word before a line may be a path as long as a body: the body behind it goes all the same.
@Test func aPrivateKeyBehindALongPathGoesWhole() {
  let path = "/srv/\(String(repeating: "folder/", count: 6))key:"
  let text = [line("BEGIN"), body(64), body(64), body(20)].map { path + $0 }
    .joined(separator: "\n")
  let left = replacingKeys(in: text) { _, _ in "X" }.text
  #expect(left == "\(path)X")
}

/// OpenPGP's armour, with the empty line before its body and the headers that may stand before that.
@Test(arguments: [
  "", "Version: a program v2\nComment: https://example.org\n", "Hash: SHA256\n",
])
func aPrivateKeyInOpenPGPsArmourIsFound(headers: String) {
  func named(_ end: String) -> String { "-----\(end) PGP PRIVATE KEY" + " BLOCK-----" }
  let begun = "\(named("BEGIN"))\n\(headers)\n\(body(64))\n\(body(30))"
  #expect(kinds(in: begun) == [inPEM])
  let whole = "\(begun)\n=q7Zk\n\(named("END"))"
  #expect(replacingKeys(in: "a \(whole)\nb") { _, _ in "X" }.text == "a X\nb")
  #expect(kinds(in: "\(named("BEGIN"))\n\ntext, and no body\n\(named("END"))") == [])
  #expect(kinds(in: whole.replacing("PRIVATE", with: "PUBLIC")) == [])
}

@Test func aPrivateKeyThatAPatchTakesOutIsFound() {
  #expect(kinds(in: "-\(line("BEGIN"))\n-\(body(64))\n-\(line("END"))") == [inPEM])
}

/// The empty line after a key's headers may be one the file had already, so that the body is not the next line of the file
/// but the next that is added.
@Test func aPrivateKeyIsFoundThoughALineItTookOverStandsInIt() throws {
  try inAClone(["key.txt": "top\n\nend\n"]) { folder in
    try write(
      [
        "key.txt":
          "top\n\(line("BEGIN", "RSA "))\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,\(body(32))\n\n\(body(64))\nend\n"
      ], in: folder)
    let look = try looked(in: folder)
    #expect(look.refused?.hasPrefix("key.txt:2, not committed: \(inPEM)\n") == true, "\(look)")
  }
}

/// Two hunks of a file are one text where as many lines stand between them as may stand between a key's first line and its
/// body, and no more: what names a first line, and a long run of letters and digits far below, are no key together, as they
/// are none in the file read whole. A key that stands whole in the hunk below is found on its line.
@Test func whatTwoHunksFarFromEachOtherAddIsNoKeyTogether() throws {
  let most = mostLinesBeforeABodyInPEM
  for (between, isAKey) in [(1, true), (most, true), (most + 1, false), (200, false)] {
    let stood = (1...between).map { "line \($0)\n" }.joined()
    try inAClone(["a.md": stood]) { folder in
      try write(["a.md": "\(line("BEGIN"))\n\(stood)\(body(64))\n"], in: folder)
      let refused = try looked(in: folder).refused
      #expect(
        refused.map { $0.hasPrefix("a.md:1, not committed: \(inPEM)\n") } == (isAKey ? true : nil),
        "\(between): \(refused ?? "not refused")")
    }
  }
  let stood = (1...200).map { "line \($0)\n" }.joined()
  try inAClone(["a.md": stood]) { folder in
    let below = [line("BEGIN"), body(64), line("END"), anthropic.whole, ""].joined(separator: "\n")
    try write(["a.md": "\(anthropic.whole)\n\(line("BEGIN"))\n\(stood)\(below)"], in: folder)
    let refused = try #require(try looked(in: folder).refused)
    #expect(
      refused.split(separator: "\n").dropLast() == [
        "a.md:1, not committed: an Anthropic key", "a.md:203, not committed: \(inPEM)",
        "a.md:206, not committed: an Anthropic key",
      ])
  }
}

/// What a push publishes beside a commit's lines, by the look of `one-gate test`, whatever the repository: a private one,
/// one whose origin is not on GitHub, and one on a machine where gh is signed out.
@Test(
  arguments: [
    ("git@github.com:owner/tool.git", true), ("git@github.com:owner/kite.git", true),
    ("/srv/tool.git", true), ("git@github.com:owner/tool.git", false),
  ])
func aKeyIsRefusedWhereverAPushPublishesItInEveryRepository(origin: String, isSignedIn: Bool) throws
{
  let listed: () throws -> [PrivateRepository] = {
    if isSignedIn { return ["owner/kite"] }
    throw Refused("gh is not signed in here")
  }
  try inAClone(of: origin) { folder in
    let none = try looked(in: folder, listed: listed)
    #expect(none.refused == nil)
    #expect(
      "\(none.said)".contains(
        "gate: what a push would publish holds none of the \(kindsOfKeys.count) kinds of key OneGate knows"
      ),
      "\(none.said)")
    #expect(none.said.count == 1)

    try write(["docs/\(anthropic.whole).md": "a\n"], in: folder)
    try commit("Take the key\n\nIt is \(anthropic.whole)", in: folder)
    let short = try shortOfHead(in: folder)
    try write(
      ["README.md": "a tool\n\(anthropic.whole)\n", "new.md": "\(anthropic.whole)\n"], in: folder)
    try write(["docs/\(anthropic.whole).md": "a\n\(anthropic.whole)\n"], in: folder)
    let found = try looked(in: folder, listed: listed)
    let refused = try #require(found.refused)
    #expect(
      refused.split(separator: "\n").dropLast() == [
        "commit \(short)'s message:3: an Anthropic key",
        "commit \(short), docs/<an Anthropic key>.md, its path: an Anthropic key",
        "README.md:2, not committed: an Anthropic key",
        "docs/<an Anthropic key>.md:2, not committed: an Anthropic key",
        "new.md:1, not committed: an Anthropic key",
      ])
    #expect(!tells(refused, of: anthropic))
    #expect(found.said == [])

    let ofTheCommit = ended(["--commit", "HEAD"], in: folder, listed: listed)
    #expect(ofTheCommit.status == keyFound)
    #expect(!tells(ofTheCommit.said, of: anthropic))
    try write(["../text.md": "As\nof \(anthropic.whole)\n"], in: folder)
    let ofAText = ended(["--text", "../text.md"], in: folder, listed: listed)
    #expect(ofAText.status == keyFound)
    #expect(
      ofAText.said.hasPrefix(
        "one-gate private-names: ../text.md:2: an Anthropic key\neach place above holds a key that gives access to a "
          + "service"), "\(ofAText)")
    #expect(!tells(ofAText.said, of: anthropic))
  }
}

/// A mirror may keep what a program is about to push at a ref of its own: that commit is not published, and is amended.
@Test func aCommitAtAMirrorsOwnRefAloneIsNotTakenForPublished() throws {
  try inAClone { folder in
    let mirror = "\(folder)/../mirror.git"
    try git(["clone", "--quiet", "--mirror", folder, mirror], in: folder)
    try commitAKey(in: folder)
    try git(["push", "--quiet", mirror, "HEAD:refs/own/new"], in: folder)
    let read = ended(["--commit", "refs/own/new"], in: mirror)
    #expect(read.status == keyFound)
    #expect(read.said.contains("git commit --amend"), "\(read)")
    #expect(!read.said.contains("origin holds the commit already"))
    try git(["tag", "published", "refs/own/new"], in: mirror)
    let published = ended(["--commit", "refs/own/new"], in: mirror)
    #expect(published.said.contains("origin holds the commit already"), "\(published)")
  }
}

/// The refusal says each thing there is to do, as an agent that reads it may know none of them.
@Test func aRefusalOfAKeySaysHowItIsMended() throws {
  try inAClone { folder in
    try write(["a.md": "\(anthropic.whole)\n"], in: folder)
    #expect(
      try looked(in: folder).refused
        == "a.md:1, not committed: an Anthropic key\neach place above holds a key that gives access to a service, which "
        + "whoever may read the repository or the text, now or later, may use: take it out before it is published: a "
        + "file not yet committed is reworded before its commit, and a commit before the push, by git commit --amend for "
        + "HEAD and git rebase's edit or reword for an older one; a program is given its key by its environment, or from "
        + "a file that git ignores or encrypts; a test puts a made-up one together from two pieces as it runs, so that "
        + "no whole one stands in its file; a key that was pushed before, or shown anywhere else, is revoked with its "
        + "maker too, as taking it out of the history does not undo that it was read; private repositories' names are "
        + "looked for once no key is found")
  }
}

/// No rewording of a commit that origin holds takes back what was read there, so the refusal says what does help; whether
/// origin holds it is known by its branches here, or in a mirror by every ref.
@Test func aRefusalOfAKeyInACommitOriginHoldsSaysToRevokeIt() throws {
  try inAClone { folder in
    try commitAKey(in: folder)
    let short = try shortOfHead(in: folder)
    #expect(ended(["--commit", "HEAD"], in: folder).said.contains("git commit --amend"))
    try git(["update-ref", "refs/remotes/origin/work", "HEAD"], in: folder)
    let mirror = "\(folder)/../mirror.git"
    try git(["clone", "--quiet", "--mirror", folder, mirror], in: folder)
    for repository in [folder, mirror] {
      let read = ended(["--commit", "HEAD"], in: repository)
      #expect(read.status == keyFound)
      let said = read.said.replacing(#/ \([0-9.]+s\)$/#, with: "")
      #expect(
        said
          == "one-gate private-names: commit \(short), a.md:1: an Anthropic key\neach place above holds a key that "
          + "gives access to a service, which whoever may read the repository or the text, now or later, may use: origin "
          + "holds the commit already, so the key is revoked with its maker, as taking it out of the files or the "
          + "history does not undo that it was read; a program is given its key by its environment, or from a file that "
          + "git ignores or encrypts; a test puts a made-up one together from two pieces as it runs, so that no whole one "
          + "stands in its file; private repositories' names are looked for once no key is found")
    }
  }
}

/// What was asked for the names is told once no key is found: that a private repository's description is refused hides no
/// key.
@Test func aKeyIsRefusedBeforeWhatKeepsTheNamesFromBeingLookedFor() throws {
  try inAClone { folder in
    let listed: () throws -> [PrivateRepository] = {
      [
        PrivateRepository(
          "owner/kite", description: "(formerly in PHP) of birds", nameMayBeSaid: false)
      ]
    }
    let refused = try #require(try looked(in: folder, listed: listed).refused)
    #expect(refused.contains("(formerly"), "\(refused)")
    try write(["a.md": "\(anthropic.whole)\nof kite\n"], in: folder)
    let withAKey = try #require(try looked(in: folder, listed: listed).refused)
    #expect(withAKey.hasPrefix("a.md:1, not committed: an Anthropic key\n"))
    #expect(!withAKey.contains("kite"))
  }
}

/// The lines of a file that git takes for binary are not read, and what passes says of how many files, in each state: one
/// that several commits change is one, and one that is taken out publishes nothing.
@Test func whatPassesSaysHowManyFilesWereNotReadAsBinary() throws {
  try inAClone(["README.md": "a tool\n", "old.bin": "\u{0}"]) { folder in
    #expect("\(try looked(in: folder).said)".contains("a push would publish holds none"))
    try write(["a.bin": "\u{0}\(anthropic.whole)\n", "b.md": "b\n"], in: folder)
    try git(["rm", "--quiet", "old.bin"], in: folder)
    let one = " (but for the lines of 1 file, not read as git takes it for binary) holds none of"
    #expect("\(try looked(in: folder).said)".contains("a push would publish\(one)"))
    try commit("Written", in: folder)
    let first = ended(["--commit", "HEAD"], in: folder)
    #expect(first.status == 0)
    #expect(first.said.contains("commit \(try shortOfHead(in: folder))\(one)"), "\(first)")
    try write(["a.bin": "\u{0}2", "c.bin": "\u{0}"], in: folder)
    let two = " (but for the lines of 2 files, not read as git takes them for binary) holds none of"
    // one of them changed again, the other not yet added
    #expect("\(try looked(in: folder).said)".contains("a push would publish\(two)"))
    try commit("Again", in: folder)
    #expect(ended(["--commit", "HEAD"], in: folder).said.contains(two))
  }
}

/// In a sparse checkout what is on the disk outside its cone is read as what is inside: a file git tracks, one it does not
/// track, and one that a merge left in conflict. One that is not on the disk is as it was committed, and no deleted one.
@Test func whatIsOnTheDiskOutsideASparseCheckoutsConeIsRead() throws {
  let files = ["in/a.md": "a\n", "out/tracked.md": "a\n", "out/absent.md": "a\n"]
  try inAClone(files) { folder in
    try git(["checkout", "--quiet", "-b", "other"], in: folder)
    try write(["out/tracked.md": "theirs\n"], in: folder)
    try commit("Theirs", in: folder)
    try git(["update-ref", "refs/remotes/origin/other", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["out/tracked.md": "ours\n"], in: folder)
    try commit("Ours", in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["sparse-checkout", "set", "--cone", "in"], in: folder)
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/out/absent.md"))
    #expect(try looked(in: folder).refused == nil, "nothing changed")

    try write(["out/untracked.md": "a\n"], in: folder)
    #expect(try looked(in: folder).refused == nil, "an untracked file that holds no key")
    let key = "\(anthropic.whole)\n"
    try write(["out/untracked.md": key, "out/tracked.md": key], in: folder)
    let refused = try #require(try looked(in: folder).refused)
    #expect(refused.contains("out/tracked.md:1, not committed: an Anthropic key\n"), "\(refused)")
    #expect(refused.contains("out/untracked.md:1, not committed: an Anthropic key\n"), "\(refused)")
    #expect(!refused.contains("absent"), "\(refused)")

    try FileManager.default.removeItem(atPath: "\(folder)/out")
    try git(["checkout", "--quiet", "HEAD", "--", "."], in: folder)
    #expect(throws: (any Error).self, "it ends in a conflict") {
      try git(["merge", "--quiet", "--no-edit", "other"], in: folder)
    }
    #expect(try gitAnswer(["ls-files", "--unmerged"], in: folder).contains("out/tracked.md"))
    #expect(try looked(in: folder).refused == nil, "a conflict of lines that origin holds")
    try write(["out/tracked.md": key], in: folder)
    let inConflict = try #require(try looked(in: folder).refused)
    #expect(inConflict.contains("out/tracked.md:1, not committed: an Anthropic key\n"))
  }
}

/// The .gitattributes that a commit holds says which of that commit's files are binary, and no other commit's does: not one
/// before it, one behind it, or that of the files checked out. A commit's own goes on to decide, and how many files it
/// makes binary is told. A link is none: its words are the path it leads to, and no attributes.
@Test func eachCommitsOwnAttributesSayWhichOfItsFilesAreText() throws {
  try inAClone { folder in
    func id(_ files: [String: String], _ message: String) throws -> String {
      try write(files, in: folder)
      try commit(message, in: folder)
      return try gitAnswer(["rev-parse", "HEAD"], in: folder)
    }
    let key = "\(anthropic.whole)\n"
    let before = try id(["a.txt": key], "Before")
    let itsOwn = try id([".gitattributes": "*.txt -diff\n", "b.txt": key], "Its own")
    let after = try id([".gitattributes": "c -diff\n", "c.txt": key, "c": key], "After")
    try git(["rm", "--quiet", ".gitattributes"], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/.gitattributes", withDestinationPath: "* -diff")
    let ofALink = try id(["d.txt": key], "A link")
    try git(["rm", "--quiet", ".gitattributes"], in: folder)
    // by which each is binary, were it asked
    _ = try id([".gitattributes": "* -diff\n"], "The files checked out")
    var look = LookAtWhatIsPublished(repository: folder, names: [], tellsLinesOfAMessage: true)
    try look.read(commits: [before, itsOwn, after, ofALink])
    let short = { try gitAnswer(["rev-parse", "--short", $0], in: folder) }
    #expect(
      look.found.flatMap(\.keysTold) == [
        "commit \(try short(before)), a.txt:1: an Anthropic key",
        "commit \(try short(after)), c.txt:1: an Anthropic key",
        "commit \(try short(ofALink)), d.txt:1: an Anthropic key",
      ])
    #expect(saidOfBinary(in: look.found).contains("the lines of 2 files,"), "b.txt and c")
    #expect(ended(["--commit", itsOwn], in: folder).status == 0)
  }
}

/// git gives no line of a file that was binary before, or is with a parent of a merge, so one that is text now is read whole,
/// as nothing of it was read before; and one that is binary still is counted, with those that are new.
@Test func aFileThatWasBinaryAndIsTextNowIsReadWhole() throws {
  let key = "one\n\(anthropic.whole)\n"
  // each path as git writes it: bare, with a blank, and quoted
  let paths = ["a", "b/of it b/of it", "\"é\\\t.txt"]
  let binary = Dictionary(uniqueKeysWithValues: paths.map { ($0, "\u{0}one\n") })
  try inAClone(binary.merging(["still.bin": "\u{0}"]) { old, _ in old }) { folder in
    try write(Dictionary(uniqueKeysWithValues: paths.map { ($0, key) }), in: folder)
    try makeExecutable("\(folder)/a")
    try write(["still.bin": "\u{0}\(key)"], in: folder)
    let refused = try #require(try looked(in: folder).refused)
    for path in paths {
      #expect(refused.contains("\(path):2, not committed: an Anthropic key\n"), "\(refused)")
    }
    #expect(!refused.contains("still.bin"), "\(refused)")

    try commit("Text", in: folder)
    let ofText = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try write(["a": "\u{0}", "c": "\u{0}"], in: folder)
    try commit("Binary again", in: folder)
    let after = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    var look = LookAtWhatIsPublished(repository: folder, names: [], tellsLinesOfAMessage: true)
    try look.read(commits: [after, ofText])
    let short = try gitAnswer(["rev-parse", "--short", ofText], in: folder)
    #expect(
      look.found.flatMap(\.keysTold).sorted()
        == paths.map { "commit \(short), \($0):2: an Anthropic key" }.sorted())
    #expect(look.found.map(\.binary) == [["a", "c"], ["still.bin"], []])
  }
}

/// A merge whose own file is text is read whole where a parent has it binary, as git tells nothing of it then.
@Test func aMergesOwnTextIsReadThoughAParentHoldsABinaryFileThere() throws {
  try inAClone(["a": "one\n", "b": "one\n"]) { folder in
    try git(["checkout", "--quiet", "-b", "other"], in: folder)
    try write(["a": "\u{0}other\n", "b": "\u{0}other\n"], in: folder)
    try commit("Other", in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["a": "ours\n", "b": "ours\n"], in: folder)
    try commit("Ours", in: folder)
    let merged = try gitAttempt(["merge", "--quiet", "--no-commit", "other"], in: folder)
    try #require(merged.end == .exited(1), "the conflict's: \(merged.log)")
    try write(["a": "\(anthropic.whole)\n", "b": "\u{0}both\n"], in: folder)
    let refused = try #require(try looked(in: folder).refused)
    #expect(refused.contains("a:1, not committed: an Anthropic key\n"), "\(refused)")
    try commit("Merge", in: folder)
    try #require(try gitAnswer(["rev-parse", "HEAD^2"], in: folder).count == 40)
    let read = ended(["--commit", "HEAD"], in: folder)
    #expect(read.said.contains(", a:1: an Anthropic key"), "\(read)")
    #expect(!read.said.contains(", b:"), "\(read)")
  }
}

/// A file that git-crypt held encrypted, whose line a commit takes out of .gitattributes and which it puts in plaintext, is
/// given to git-crypt by no attribute of that commit's, and is read as any other.
@Test func aFileTakenFromGitCryptAndPutInPlaintextIsRead() throws {
  let attributes = [
    "secret.env": "\u{0}GITCRYPT\u{0}1234",
    ".gitattributes": "*.env filter=git-crypt diff=git-crypt\n",
  ]
  try inAClone(attributes) { folder in
    try write([".gitattributes": "", "secret.env": "\(anthropic.whole)\n"], in: folder)
    let refused = try #require(try looked(in: folder).refused)
    #expect(refused.contains("secret.env:1, not committed: an Anthropic key\n"), "\(refused)")
    try commit("In plaintext", in: folder)
    let read = ended(["--commit", "HEAD"], in: folder)
    #expect(read.said.contains(", secret.env:1: an Anthropic key"), "\(read)")
  }
}

/// How a clone holds its commits: with ids of SHA-256, from a folder whose objects it borrows, as a worktree of another, and
/// with none of the commits before the last or of the files that are not checked out, which it asks origin for.
enum KindOfAClone: String, CaseIterable {
  case sha256, borrowing, worktree, shallow, partial
}

@Test(arguments: KindOfAClone.allCases)
func aKeyIsFoundInACloneOfEachKind(_ kind: KindOfAClone) throws {
  let key = "\(anthropic.whole)\n"
  try inRepository(["README.md": "a\n"], ids: kind == .sha256 ? "sha256" : "sha1") { origin in
    try write(["old.txt": key], in: origin)
    try commit("A key", in: origin)
    let ofTheKey = try gitAnswer(["rev-parse", "HEAD"], in: origin)
    // of a shallow clone the one commit it holds, which adds all that stands in it
    if kind != .shallow {
      try write(["old.txt": "none\n"], in: origin)
      try commit("None", in: origin)
    }
    let clone = "\(origin)/../clone"
    let words: [String]? =
      switch kind {
      case .sha256: ["clone", "--quiet", origin, clone]
      case .borrowing: ["clone", "--quiet", "--shared", origin, clone]
      case .worktree: ["worktree", "add", "--quiet", "-b", "other", clone]
      case .shallow: ["clone", "--quiet", "--depth=1", "file://\(origin)", clone]
      case .partial: nil
      }
    if kind == .worktree {
      try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: origin)
    }
    if let words { try git(words, in: origin) } else { _ = try partialClone(of: origin) }
    let read = ended(["--commit", ofTheKey], in: clone)
    #expect(read.said.contains(", old.txt:1: an Anthropic key"), "\(read)")
    try write(["new.txt": key], in: clone)
    try commit("Another key", in: clone)
    try write(["README.md": key, "more.txt": key], in: clone)
    let refused = try #require(try looked(in: clone).refused)
    #expect(refused.contains(", new.txt:1: an Anthropic key\n"), "\(refused)")
    #expect(refused.contains("README.md:1, not committed: an Anthropic key\n"), "\(refused)")
    #expect(refused.contains("more.txt:1, not committed: an Anthropic key\n"), "\(refused)")
  }
}

/// A partial clone of `origin`, which holds of its files those alone that are checked out.
private func partialClone(of origin: String) throws -> String {
  try git(["config", "uploadpack.allowFilter", "true"], in: origin)
  try git(["config", "uploadpack.allowAnySHA1InWant", "true"], in: origin)
  let clone = "\(origin)/../clone"
  try git(["clone", "--quiet", "--filter=blob:none", "file://\(origin)", clone], in: origin)
  return clone
}

/// Which files that a partial clone lacks.
private func lacking(in clone: String) throws -> [String] {
  try gitAnswer(["rev-list", "--objects", "--all", "--missing=print"], in: clone)
    .split(separator: "\n").filter { $0.hasPrefix("?") }.map { String($0.dropFirst()) }
}

/// The .gitattributes of a commit that a partial clone lacks is asked for, also where the commit does not change it: git
/// takes one that is not there for none, and the file would be binary.
@Test func theAttributesThatAPartialCloneLacksAreAskedFor() throws {
  try inRepository([".gitattributes": "*.bin diff\n"]) { origin in
    let attributes = try gitAnswer(["rev-parse", "HEAD:.gitattributes"], in: origin)
    try write(["a.bin": "\u{0}\n\(anthropic.whole)\n"], in: origin)
    try commit("A key", in: origin)
    let ofTheKey = try gitAnswer(["rev-parse", "HEAD"], in: origin)
    try write([".gitattributes": "# none\n", "a.bin": "none\n"], in: origin)
    try commit("None", in: origin)
    let clone = try partialClone(of: origin)
    try #require(try lacking(in: clone).contains(attributes))
    let read = ended(["--commit", ofTheKey], in: clone)
    #expect(read.said.contains(", a.bin:2: an Anthropic key"), "\(read)")
  }
}

/// The .gitattributes of a commit, or of a folder that a sparse checkout leaves out, that a clone lacks and gets from nobody
/// is refused by its id, as the file that holds the key would be binary: of a partial clone whose origin git is told not to
/// ask, and of a whole one that lost it. git says that it is missing and ends with 0. What the refusal says to do is done
/// here, and the key is found then.
@Test(arguments: [KindOfAClone.partial, .borrowing])
func theAttributesThatACloneLacksAndDoesNotGetAreRefused(kind: KindOfAClone) throws {
  try inRepository(["sub/.gitattributes": "*.dat diff\n", "README.md": "a\n"]) { origin in
    let attributes = try gitAnswer(["rev-parse", "HEAD:sub/.gitattributes"], in: origin)
    let key = "\u{0}\n\(anthropic.whole)\n"
    try write(["sub/a.dat": key], in: origin)
    try commit("A key", in: origin)
    let clone = "\(origin)/../clone"
    if kind == .partial {
      try git(["config", "uploadpack.allowFilter", "true"], in: origin)
      try git(
        [
          "clone", "--quiet", "--filter=blob:none", "--no-checkout", "file://\(origin)", clone,
        ], in: origin)
      try git(["config", "remote.origin.promisor", "false"], in: clone)
      try git(["config", "--unset", "remote.origin.partialclonefilter"], in: clone)
    } else {
      try git(["clone", "--quiet", "--shared", "--no-checkout", origin, clone], in: origin)
      try FileManager.default.removeItem(
        atPath: "\(origin)/.git/objects/\(attributes.prefix(2))/\(attributes.dropFirst(2))")
    }
    try #require(try lacking(in: clone).contains(attributes))
    let ofTheKey = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    try git(["read-tree", "HEAD"], in: clone)
    try git(["update-index", "--skip-worktree", "sub/.gitattributes", "sub/a.dat"], in: clone)
    try write(["README.md": "a\n", "sub/b.dat": key], in: clone)
    func look(
      says words: String, _ read: (inout LookAtWhatIsPublished) throws -> Void
    ) throws {
      var look = LookAtWhatIsPublished(repository: clone, names: [], tellsLinesOfAMessage: true)
      let refused = #expect(throws: Refused.self) { try read(&look) }
      let said = "\(refused.map { "\($0)" } ?? "none, and found \(look.found)")"
      #expect(said.contains(words), "\(said)")
    }
    try look(says: "git cat-file answered \(attributes) missing\n\(mendOfWhatNoOriginPromised)") {
      try $0.read(commits: [ofTheKey])
    }
    // here by the git that writes the tree already
    try look(says: attributes) { try $0.readWhatIsNotCommitted(since: "HEAD") }

    let checked = try gitAttempt(["fsck"], in: clone).log
    #expect(checked.contains("missing blob \(attributes)"), "\(checked)")
    let mended: String
    if kind == .partial {
      mended = "\(origin)/../again"
      try git(["clone", "--quiet", "file://\(origin)", mended], in: origin)
    } else {
      mended = clone
      try write(["given": "*.dat diff\n"], in: origin)
      try git(["hash-object", "-w", "given"], in: origin)
    }
    let read = ended(["--commit", ofTheKey], in: mended)
    #expect(read.said.contains(", sub/a.dat:2: an Anthropic key"), "\(read)")
  }
}

/// Of several that are not read the refusal names the first by its id, the same in each run.
@Test func theAttributesThatARefusalNamesAreTheFirstByTheirIds() throws {
  let files = Dictionary(
    uniqueKeysWithValues: (0..<20).map { ("sub\($0)/.gitattributes", "*.\($0) diff\n") })
  try inRepository(files) { folder in
    let ids = try files.keys.map { try gitAnswer(["rev-parse", "HEAD:\($0)"], in: folder) }
    for id in ids { try loseTheObject(id, in: folder) }
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    var look = LookAtWhatIsPublished(repository: folder, names: [], tellsLinesOfAMessage: true)
    let refused = #expect(throws: Refused.self) { try look.read(commits: [tip]) }
    let first = try #require(ids.min())
    #expect(
      refused?.description.contains("git cat-file answered \(first) missing\n") == true,
      "\(String(describing: refused))")
  }
}

/// A sparse checkout's index holds the tree of a folder that it leaves out, by which git writes the tree of what is not
/// committed and looks at no file of that folder: one that the clone lost is refused before the patch is read.
@Test func theAttributesThatASparseCheckoutLostAreRefusedInWhatIsNotCommitted() throws {
  try inRepository(["sub/.gitattributes": "*.dat diff\n", "README.md": "a\n"]) { folder in
    let attributes = try gitAnswer(["rev-parse", "HEAD:sub/.gitattributes"], in: folder)
    try git(["sparse-checkout", "set", "--cone"], in: folder)
    try loseTheObject(attributes, in: folder)
    try write(["new.txt": "\(anthropic.whole)\n"], in: folder)
    var look = LookAtWhatIsPublished(repository: folder, names: [], tellsLinesOfAMessage: true)
    let refused = #expect(throws: Refused.self) { try look.readWhatIsNotCommitted(since: "HEAD") }
    #expect(
      refused?.description.contains(
        "git cat-file answered \(attributes) missing\n\(mendOfWhatNoOriginPromised)") == true,
      "\(String(describing: refused))")
  }
}

/// Where origin does not answer, git's words of what it could not fetch stand with the mend, whichever look asks first: for
/// keys, for a .gitattributes and for the file itself, and for files of git-crypt. Once origin answers, each reads on.
@Test(arguments: ["a .gitattributes", "a file", "git-crypt's"])
func whatAPartialCloneCannotFetchIsRefusedWithItsMend(lacked: String) throws {
  try inRepository([".gitattributes": "*.bin diff\n"]) { origin in
    try write(["a.bin": "\u{0}\n\(anthropic.whole)\n"], in: origin)
    try commit("A key", in: origin)
    let ofTheKey = try gitAnswer(["rev-parse", "HEAD"], in: origin)
    let attributes = try gitAnswer(["rev-parse", "HEAD:.gitattributes"], in: origin)
    let file = try gitAnswer(["rev-parse", "HEAD:a.bin"], in: origin)
    try write([".gitattributes": "# none\n", "a.bin": "none\n"], in: origin)
    try commit("None", in: origin)
    let clone = try partialClone(of: origin)
    if lacked == "a file" { try git(["cat-file", "-e", attributes], in: clone) }
    try #require(try lacking(in: clone).contains(file))
    func look() throws {
      if lacked == "git-crypt's" {
        _ = try filesOfGitCrypt(committedBy: [ofTheKey], repository: clone)
      } else {
        var look = LookAtWhatIsPublished(repository: clone, names: [], tellsLinesOfAMessage: true)
        try look.read(commits: [ofTheKey])
        #expect(look.found.flatMap(\.keysTold).count == 1)
      }
    }
    try git(["remote", "set-url", "origin", "file://\(origin)-away"], in: clone)
    let refused = #expect(throws: Refused.self) { try look() }
    try git(["remote", "set-url", "origin", "file://\(origin)"], in: clone)
    let said = refused?.description ?? ""
    #expect(said.contains(" is not known, as "), "\(said)")
    #expect(said.contains("could not fetch \(lacked == "a file" ? file : attributes)"), "\(said)")
    #expect(said.hasSuffix("\n\(try mendOfWhatIsLacking(in: clone))"), "\(said)")
    #expect(said.contains("\nthis is a partial clone, "), "\(said)")
    try look()
  }
}

/// A partial clone's own commit was never origin's: git asks origin for what is lost of it, says that it is missing and ends
/// with 0, and git fetch finds nothing wrong, so the mend is git fsck's.
@Test func whatAPartialCloneLostOfItsOwnCommitIsNotSaidToBeOrigins() throws {
  try inRepository(["README.md": "a\n"]) { origin in
    let clone = try partialClone(of: origin)
    try write([".gitattributes": "*.dat diff\n"], in: clone)
    try commit("Of its own", in: clone)
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: clone)
    let attributes = try gitAnswer(["rev-parse", "HEAD:.gitattributes"], in: clone)
    try loseTheObject(attributes, in: clone)
    let refused = #expect(throws: Refused.self) {
      var look = LookAtWhatIsPublished(repository: clone, names: [], tellsLinesOfAMessage: true)
      try look.read(commits: [tip])
    }
    #expect(
      refused?.description.hasSuffix("\(attributes) missing\n\(mendOfWhatNoOriginPromised)")
        == true,
      "\(String(describing: refused))")
    try git(["fetch", "--quiet", "origin"], in: clone)
    let checked = try gitAttempt(["fsck"], in: clone).log
    #expect(checked.contains("missing blob \(attributes)"), "\(checked)")
  }
}

/// What the parents of a merge hold is asked for too, though the clone's own attributes call it binary, by which its git
/// reads none of it for a merge's patch.
@Test func theFilesOfAMergesParentsThatAPartialCloneLacksAreAskedFor() throws {
  try inRepository(["a": "one\n"]) { origin in
    try git(["checkout", "--quiet", "-b", "other"], in: origin)
    try write(["a": "theirs\n"], in: origin)
    try commit("Theirs", in: origin)
    try git(["checkout", "--quiet", "main"], in: origin)
    try write(["a": "ours\n"], in: origin)
    try commit("Ours", in: origin)
    let merged = try gitAttempt(["merge", "--quiet", "--no-commit", "other"], in: origin)
    try #require(merged.end == .exited(1), "the conflict's: \(merged.log)")
    try write(["a": "both\n\(anthropic.whole)\n"], in: origin)
    try commit("Merge", in: origin)
    let clone = try partialClone(of: origin)
    let parents = try ["HEAD^1:a", "HEAD^2:a"].map { try gitAnswer(["rev-parse", $0], in: origin) }
    try #require(try Set(parents).isSubset(of: lacking(in: clone)))
    try write([".git/info/attributes": "* -diff\n"], in: clone)
    let read = ended(["--commit", "HEAD"], in: clone)
    #expect(read.said.contains(", a:2: an Anthropic key"), "\(read)")
  }
}

/// Past so many files as are kept, which nothing bounds, there are at least so many.
@Test func ofManyBinaryFilesItIsSaidThatThereAreAtLeastSoMany() throws {
  try inAClone { folder in
    let names = (0...mostBinaryFilesKept).map { "b/\($0).bin" }
    try write(Dictionary(uniqueKeysWithValues: names.map { ($0, "\u{0}") }), in: folder)
    let said =
      " (but for the lines of at least \(mostBinaryFilesKept) files, not read as git takes them for binary) holds none"
    #expect("\(try looked(in: folder).said)".contains(said))
    try commit("Written", in: folder)
    #expect(ended(["--commit", "HEAD"], in: folder).said.contains(said))
  }
}

/// A file that a filter of git's encrypts is read as git publishes it, not yet added, added and committed alike, though the
/// file on the disk holds the key and the file's own diff would show it.
@Test func aKeyInAFileThatGitEncryptsPasses() throws {
  try inAClone([".gitattributes": "*.env filter=hide diff=hide\n"]) { folder in
    let turned = "tr A-Za-z0-9 N-ZA-Mn-za-m5-90-4"
    try git(["config", "filter.hide.clean", turned], in: folder)
    try git(["config", "filter.hide.smudge", turned], in: folder)
    // git gives it the file as it stands on the disk
    try git(["config", "diff.hide.textconv", "cat"], in: folder)
    let file = "KEY=\(anthropic.whole)\n"
    try write(["a.env": file], in: folder)
    #expect(try looked(in: folder).refused == nil, "not yet added")
    try git(["add", "a.env"], in: folder)
    #expect(try looked(in: folder).refused == nil, "added")
    // git itself shows the key there by the file's own diff, which is what the look keeps off
    #expect(try gitAnswer(["diff", "--cached"], in: folder).contains(anthropic.whole))
    try commit("Written", in: folder)
    #expect(ended(["--commit", "HEAD"], in: folder).status == 0, "committed")
    try write(["a.env": "\(file)\(file)"], in: folder)
    #expect(try looked(in: folder).refused == nil, "changed")
    try write(["b.txt": file], in: folder)
    #expect(try looked(in: folder).refused?.hasPrefix("b.txt:1, not committed: ") == true)
  }
}

/// What origin holds already is read no more: a commit that takes a key out passes, and so does a merge that adds none of
/// its own.
@Test func aCommitThatTakesAKeyOutAndAMergeThatAddsNonePass() throws {
  let held = "one\n\(anthropic.whole)\n"
  try inAClone(["a.md": held, "b.md": "one\n"]) { folder in
    try git(["checkout", "--quiet", "-b", "other"], in: folder)
    try write(["b.md": "one\n\(anthropic.whole)\n"], in: folder)
    try commit("Other", in: folder)
    try git(["update-ref", "refs/remotes/origin/other", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["a.md": "one\n"], in: folder)
    try commit("Take the key out", in: folder)
    #expect(ended(["--commit", "HEAD"], in: folder).status == 0)
    try git(["merge", "--quiet", "--no-ff", "--no-edit", "other"], in: folder)
    #expect(ended(["--commit", "HEAD"], in: folder).status == 0)
    #expect(try looked(in: folder).refused == nil)
  }
}

/// A line that no parent of a merge has is the merge's own, and is read in it.
@Test func aMergeThatAddsAKeyOfItsOwnIsRefused() throws {
  try inAClone(["a.md": "one\n"]) { folder in
    try git(["checkout", "--quiet", "-b", "other"], in: folder)
    try write(["b.md": "b\n"], in: folder)
    try commit("Other", in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["c.md": "c\n"], in: folder)
    try commit("Ours", in: folder)
    try git(["merge", "--quiet", "--no-commit", "--no-ff", "other"], in: folder)
    try write(["b.md": "b\n\(anthropic.whole)\n"], in: folder)
    try commit("Merged", in: folder)
    let place = "commit \(try shortOfHead(in: folder)), b.md:2: an Anthropic key"
    let read = ended(["--commit", "HEAD"], in: folder)
    #expect(read.status == keyFound)
    #expect(read.said.hasPrefix("one-gate private-names: \(place)\n"), "\(read)")
    #expect(try looked(in: folder).refused?.split(separator: "\n").dropLast() == [place[...]])
  }
}

/// A file's last line is read though no line's end follows it, where git writes a line of its own behind it, and a line
/// that gets its end is one that is added.
@Test func aKeyOnALastLineWithNoEndIsFound() throws {
  try inAClone(["a.md": "one"]) { folder in
    let pem = "\(line("BEGIN"))\n\(body(64))"
    try write(["a.md": "one\n\(anthropic.whole)", "b.pem": pem], in: folder)
    let places = ["a.md:2, not committed: an Anthropic key", "b.pem:1, not committed: \(inPEM)"]
    #expect(
      try looked(in: folder).refused?.split(separator: "\n").dropLast()
        == places[...].map { $0[...] }[...])
    try commit("Written", in: folder)
    let read = ended(["--commit", "HEAD"], in: folder)
    #expect(read.status == keyFound)
    #expect(read.said.contains(", a.md:2: an Anthropic key\n"))
    #expect(read.said.contains(", b.pem:1: \(inPEM)\n"))
    try write(["../text.md": "of\n\(anthropic.whole)"], in: folder)
    #expect(
      ended(["--text", "../text.md"], in: folder).said.contains("text.md:2: an Anthropic key\n"))
  }
}

/// A commit is read for keys where what origin holds is not known, which only the names need: in a clone with no branch of
/// origin's fetched, and in a bare repository.
@Test func aCommitIsReadForKeysThoughOriginsBranchIsNotFetched() throws {
  try inAClone { folder in
    try git(["update-ref", "-d", "refs/remotes/origin/main"], in: folder)
    let none = ended(["--commit", "HEAD"], in: folder)
    #expect(none.status == 69)
    #expect(
      none.said.contains(
        " holds none of the \(kindsOfKeys.count) kinds of key OneGate knows; no private repository's name was looked "
          + "for in commit "), "\(none)")
    try commitAKey(in: folder)
    #expect(ended(["--commit", "HEAD"], in: folder).status == keyFound)
    let bare = "\(folder)/../bare.git"
    try git(["clone", "--quiet", "--bare", folder, bare], in: folder)
    #expect(ended(["--commit", "HEAD"], in: bare).status == keyFound)
    #expect(ended(["--commit", "HEAD~1"], in: bare).status == 1)
  }
}

private func commitAKey(in folder: String) throws {
  try write(["a.md": "\(anthropic.whole)\n"], in: folder)
  try commit("Written", in: folder)
}

/// The text is published as it is given back, by a program that reads the JSON line: the keys apart from the names, in a
/// private repository too, and none of a key left.
@Test func eachKeyOfATextIsWrittenAsTheWordsGiven() throws {
  let pem = "\(line("BEGIN"))\n\(body(64))\n\(body(20))\n\(line("END"))"
  let slack = "xoxb-1234567890-\(body(24))"
  let text = "of kite: \(anthropic.whole), \(anthropic.whole)\n\(pem)\nand \(slack)\n"
  for (origin, name) in [("tool", "X"), ("kite", "kite")] {
    try inAClone(of: "git@github.com:owner/\(origin).git") { folder in
      try write(["../text.md": text], in: folder)
      var printed: [String] = []
      let result = ended(
        ["--text", "../text.md", "--replaced-by", "X"], in: folder, print: { printed.append($0) })
      #expect(result.status == 0, "\(result)")
      #expect(printed == ["of \(name): X, X\nX\nand X\n"])
      let told = try JSONSerialization.jsonObject(with: Data(result.said.utf8)) as? [String: Any]
      #expect(
        told?["keys"] as? [String: Int] == [anthropic.kind: 2, inPEM: 1, "a Slack token": 1])
      #expect(told?["names"] as? [String: Int] == (origin == "tool" ? ["kite": 1] : [:]))
      #expect(told?["replaced"] as? Int == (origin == "tool" ? 1 : 0))
      #expect(
        (told?["said"] as? String)?.hasPrefix("\(kindsOfKeys.count) kinds of key ") == true,
        "\(result)")
    }
  }
}

/// The words may make a key with what stands beside a name they replace, and that text is not given back.
@Test func aTextIsRefusedWhereTheWordsGivenMakeANewKey() throws {
  try inAClone { folder in
    let made = MadeUpKey(kind: "a Google key", beginning: "AQ.Ab", body: body(40))
    try write(["../text.md": "of kite.Ab\(made.body)\n"], in: folder)
    var printed: [String] = []
    let refused = ended(
      ["--text", "../text.md", "--replaced-by", "AQ"], in: folder, print: { printed.append($0) })
    #expect(refused.status == 1)
    #expect(printed == [])
    #expect(!tells(refused.said, of: made))
    #expect(
      refused.said.hasPrefix(
        "one-gate private-names: once each key and name was replaced the text still holds a Google key, as the words "
          + "given to --replaced-by make one with what stands beside them: give words that no key begins with ("
      ),
      "\(refused)")
    #expect(
      ended(
        ["--text", "../text.md", "--replaced-by", "X"], in: folder, print: { printed.append($0) }
      ).status == 0)
    #expect(printed == ["of X.Ab\(made.body)\n"])
  }
}

/// What the command is given may be a key itself, as a text in place of its file: no line of it says one.
@Test func noWordTheCommandIsGivenIsToldWithItsKey() throws {
  try inAClone { folder in
    try write(["a.md": "a\n", "\(anthropic.whole).md": "a kite\n"], in: folder)
    let given = [
      ["--text", anthropic.whole], ["--commit", anthropic.whole], [anthropic.whole],
      ["--text", "a.md", "--replaced-by", "of \(anthropic.whole)"],
      ["--text", "\(anthropic.whole).md"],
      ["--text", "\(anthropic.whole).md", "--replaced-by", "X"],
    ].map { ended($0, in: folder) }
    #expect(given.map(\.status) == [1, 1, 1, 1, privateNameFound, 0])
    #expect(given.filter { tells($0.said, of: anthropic) }.map(\.said) == [])
    #expect(given.filter { !$0.said.contains("an Anthropic key") }.map(\.said) == [])
  }
}

/// A program tells by the status alone that a key was found, and takes no kind for a repository's name.
@Test func theStatusOfAKeyIsOfNothingElse() {
  let others =
    [
      1, privateNameFound, notJudged, doneWithNoNote, passedAtTheSecondRunAlone,
      notSurelyTheCommits,
      couldNotRun, notEachLookedAt,
    ] + EndOfOneReview.allCases.map(\.status)
  #expect(!others.contains(keyFound))
}

/// The lines that a `"refuse-lines"` of `pattern` prints of `text`, the whole of the file f, read in pieces of `most` bytes.
private func linesTold(
  of text: String, by pattern: String, ofAtMost most: Int = bytesReadAtOnce
) throws -> [String] {
  try inFolder { folder in
    try write(["f": text], in: folder)
    do {
      try DescribedLines(pattern: pattern, among: ["."]).refuse(
        in: ["f"], of: folder, fix: "f", ofAtMost: most)
      return []
    } catch let refused as Refused {
      return refused.description.split(separator: "\n").dropLast().map(String.init)
    }
  }
}

/// A line of a private key's body does not say by itself whose it is: no form of a key takes it alone.
@Test func aRefusedLineInTheMiddleOfAPrivateKeyIsToldWithoutTheKey() throws {
  let short = "q7Zk3"
  let pem = "\(line("BEGIN"))\n\(body(64))\n\(short)\n\(body(64))\n\(line("END"))"
  #expect(try linesTold(of: short, by: "q7Zk3$") == ["f:1: \(short)"], "it is told alone")
  #expect(try linesTold(of: "a\n\(pem)\n\(short)\n", by: "^q7Zk3$") == ["f:4: ", "f:7: \(short)"])
  let whole = try linesTold(of: "a \(pem) b\n", by: ".")
  #expect(whole == ["f:1: a <\(inPEM)>", "f:2: ", "f:3: ", "f:4: ", "f:5: b"])
}

/// Each line as the whole text's own is, each of its keys told by its kind on the line it begins on: with the keys of each
/// kind, those behind what a program prints before one, and what only begins as one.
@Test func aKeyIsMaskedInALineWhereverAPieceOfItsFileEnds() {
  let key = anthropic.whole
  let pem = [line("BEGIN"), body(64), body(12), body(40), line("END")].joined(separator: "\n")
  let numbers = String(repeating: "1;", count: 200)
  let texts =
    madeUpKeys.map { "a\n\($0.whole) b\nc" } + madeUpKeys.flatMap(\.passing) + [
      "\u{1B}[1;32m\(key)\u{1B}[0m\nc", "a\n\u{1B}[\(numbers)32m\(key)\nc", "%20\(key)",
      "金鑰\(key)。",
      "a\n--\(pem)-- b\n\(key)", "\(line("BEGIN"))\nof none\n\(key)",
      pem.replacing("\n", with: "\\n"),
      "-----\(pem)\n\n",
    ]
  let newline = UInt8(ascii: "\n")
  var otherwise: [String] = []
  for text in texts {
    let expected = replacingKeys(in: text) { kind, key in
      "<\(kind)>" + String(repeating: "\n", count: key.count { $0 == newline })
    }.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let bytes = Array(text.utf8)
    let ends = bytes.indices.filter { bytes[$0] == newline }
    let places = zip([0] + ends.map { $0 + 1 }, ends + [bytes.count]).map { $0..<$1 }
    // each place that a first piece can end at, and then pieces of one size
    for (first, size) in bytes.indices.map({ ($0, bytes.count) }) + (1...9).map({ ($0, $0) }) {
      var lines = LinesWithoutKeys(places) { $0 }
      var (rest, next) = (bytes[...], first)
      while !rest.isEmpty, lines.read(rest.prefix(next)) {
        (rest, next) = (rest.dropFirst(next), size)
      }
      let told = lines.textEnds()
      if told != expected {
        otherwise.append("\(told) with the first piece of \(first), for \(expected)")
      }
    }
  }
  #expect(otherwise == [])
}

/// The numbers of a colour may be longer than what is held before the place looked at (`LookForKeys.before`), so that the
/// escape before the `[` is held no longer: the key behind is found and masked as in the text held whole, however the escape
/// is written, and wherever a piece ends in it, behind it or among the numbers.
@Test(arguments: ["\u{1B}", #"\x1b"#, #"\u001b"#, #"\u{1b}"#, #"\033"#, #"\e"#])
func aKeyBehindALongColourIsFoundWhereverAPieceOfItsTextEnds(escape: String) {
  let key = madeUpToken
  let numbers = String(repeating: "1;", count: 130)
  var otherwise: [String] = []
  for length in 245...260 {
    let text = "a\n\(escape)[\(numbers.suffix(length))32m\(key)\nc"
    let expected = withoutKeys(text).split(separator: "\n").map(String.init)
    if !expected[1].hasSuffix("32m<a GitHub token>") { otherwise.append("whole: \(expected)") }
    let bytes = Array(text.utf8)
    let ends = bytes.indices.filter { bytes[$0] == UInt8(ascii: "\n") }
    let places = [0..<ends[0], (ends[0] + 1)..<ends[1], (ends[1] + 1)..<bytes.count]
    for first in bytes.indices {
      var lines = LinesWithoutKeys(places) { $0 }
      _ = lines.read(bytes[..<first])
      _ = lines.read(bytes[first...])
      let told = lines.textEnds()
      if told != expected {
        otherwise.append("\(length) numbers, cut at \(first): \(told[1].suffix(60))")
      }
      var keys = KeysInAText(lookingEach: 1)
      keys.read(bytes[..<first])
      keys.read(bytes[first...])
      keys.textEnds()
      let found = keys.found.map(\.kind)
      if found != ["a GitHub token"] {
        otherwise.append("\(length) numbers, cut at \(first): found \(found)")
      }
    }
  }
  #expect(otherwise.isEmpty, "\(otherwise.count) are read otherwise, as \(otherwise.prefix(5))")
}

/// A character that joins the next one to itself, as U+0600 does, stands before the escape: it is told by its bytes.
@Test(arguments: ["\u{1B}", #"\x1b"#, #"\u001B"#, #"\u{1b}"#, #"\033"#, #"\e"#])
func aKeyBehindAColourWhoseEscapeIsJoinedToACharacterIsFound(escape: String) {
  #expect(kinds(in: "\u{600}\(escape)[1;32m\(anthropic.whole)") == [anthropic.kind])
}

/// The first piece of the file ends in the last number of the colour, so that its escape is no longer held as the key is
/// looked at.
@Test(arguments: ["\u{1B}", #"\e"#])
func aRefusedLineOfAPrivateKeyBehindALongColourIsToldWithoutTheKey(escape: String) throws {
  let short = "q7Zk3"
  let pem = "\(line("BEGIN"))\n\(body(64))\n\(short)\n\(body(64))\n\(line("END"))"
  let colour = "\(escape)[\(String(repeating: "1;", count: 128).suffix(255))"
  let before = String(repeating: "a", count: bytesReadAtOnce - colour.utf8.count - 2) + "\n"
  let text = "\(before)\(colour)32m\(pem)\n"
  try #require(text.utf8.count > bytesReadAtOnce)
  #expect(try linesTold(of: text, by: "^q7Zk3") == ["f:3: ", "f:4: ", "f:5: "])
}

/// One number of a colour may be longer than all that is held of a key: it is waited with no more than a row of hyphens is,
/// and the key behind the colour is found and masked as in the text held whole, wherever among the numbers it stands. So
/// much stands behind the key that the end of the text ends no wait.
@Test func aKeyBehindAColourWithANumberOfAnyLengthIsReadAsHeldWhole() throws {
  let pem = [line("BEGIN"), body(64), "q7Zk3", body(64), line("END")].joined(separator: "\n")
  let escapes = ["\u{1B}", #"\x1b"#, #"\u001b"#, #"\u{1b}"#, #"\033"#, #"\e"#]
  let after = String(repeating: "of no key\n", count: 3 * bytesReadAtOnce / 10)
  let lengths = [mostHeldOfAKey - 1] + [0, 1, 2, 5].map { mostHeldOfAKey + $0 * bytesReadAtOnce }
  var otherwise: [String] = []
  for (at, length) in lengths.enumerated() {
    let number = String(repeating: "1", count: length)
    for (place, numbers) in [
      ("alone", number), ("first", "\(number);32"), ("last", "1;\(number)"),
      ("between", "1;\(number);32"),
    ] {
      let colour = "\(escapes[(at + place.utf8.count) % escapes.count])[\(numbers)m"
      let text = "a\n\(colour)\(pem)\n\(after)"
      let found = keysRead(ofLines: text.split(separator: "\n").map(String.init))
      if found != ["2: \(inPEM)"] { otherwise.append("\(length) digits, \(place): found \(found)") }
      let told = try linesTold(of: text, by: "^q7Zk3|BEGIN|32m<|1m<|^a$")
      if told.first != "f:1: a" || told.dropFirst().contains(where: { $0.contains("q7Z") })
        || told.count != 5
      {
        otherwise.append("\(length) digits, \(place): told \(told.map { $0.suffix(40) })")
      }
    }
  }
  #expect(otherwise.isEmpty, "\(otherwise.count) are read otherwise: \(otherwise)")
}

/// A colour's number longer than all that is held is dropped as it is passed over, and what stands behind it is held as
/// behind no colour: no more than `mostHeldOfAKey` and two pieces.
@Test func noMoreIsHeldForANumberOfAnyLength() {
  let number = Array(repeating: UInt8(ascii: "1"), count: 4 * mostHeldOfAKey)
  let behind =
    "m\(line("BEGIN"))\n" + String(repeating: body(64) + "\n", count: 2 * mostHeldOfAKey / 65)
  let text = Array("\u{1B}[".utf8) + number + Array(behind.utf8)
  var keys = KeysInAText()
  var lines = LinesWithoutKeys([0..<text.count]) { _ in "" }
  var (most, mostInTheNumber, isAskedForMore) = (0, 0, true)
  for start in stride(from: 0, to: text.count, by: bytesReadAtOnce) {
    let piece = text[start..<min(start + bytesReadAtOnce, text.count)]
    keys.read(piece)
    if isAskedForMore { isAskedForMore = lines.read(piece) }
    most = max(most, keys.held.count, lines.held.count)
    if piece.endIndex <= number.count { mostInTheNumber = most }
  }
  keys.textEnds()
  #expect(keys.found.map(\.kind) == [inPEM])
  #expect(mostInTheNumber < bytesReadAtOnce)
  #expect(most <= mostHeldOfAKey + 2 * bytesReadAtOnce)
}

/// What stands in a colour's numbers and what only looks like one is read as in the text held whole, wherever a piece ends:
/// a Telegram bot's token begins with digits, and more of them begin none.
@Test func aNumberThatIsNoColoursIsReadAsHeldWhole() {
  let token = ":AA" + body(33)
  let telegram = "a Telegram bot's token"
  for escape in ["\u{1B}[", "\u{1B}[1;", "[", "a;"] {
    for count in 7...19 {
      let number = String("1234567890123456789".prefix(count))
      let isAToken = (8...10).contains(count)
      #expect(
        kinds(in: escape + number + token) == (isAToken ? [telegram] : []), "\(escape)\(count)")
      let isAColour = escape.hasPrefix("\u{1B}")
      for letter in ["m", "K"] {
        #expect(
          kinds(in: escape + number + letter + anthropic.whole)
            == (isAColour ? [anthropic.kind] : []),
          "\(escape)\(count)\(letter)")
      }
      #expect(kinds(in: "\(escape)\(number)x\(anthropic.whole)") == [], "\(escape)\(count)x")
    }
  }
  let far = String(repeating: "1", count: mostHeldOfAKey + 2 * bytesReadAtOnce)
  let after = String(repeating: "of no key ", count: 3 * bytesReadAtOnce / 10)
  for before in ["", "[", "\u{1B}", "\u{1B}[1:", "a;"] {
    #expect(keysRead(ofLines: ["\(before)\(far)m\(anthropic.whole) \(after)"]) == [], "\(before)")
  }
}

/// A private key with no last line ends with the word below its body, here a colour's first number, and the look goes on
/// within that colour: the key behind it is found.
@Test func aKeyBehindAColourThatBeginsInAnotherKeyIsFound() {
  let first = [line("BEGIN"), body(64), "\u{1B}[1;32m"].joined(separator: "\n")
  #expect(kinds(in: first + madeUpToken) == [inPEM, "a GitHub token"])
}

/// The body of a private key that begins at the end of what is held, behind space or in one run of base64 with what stands
/// before it, or whose first line has no digit and the next one is not held whole: the key is told, or what begins as one.
@Test func aPrivateKeyWhoseBodyOnlyBeginsInWhatIsHeldIsTold() {
  let after = Array(repeating: body(64), count: 3 * bytesReadAtOnce / 64)
  let wordless = body(64, of: "qZkXwRbM")
  for part in [1, 39, 40] {
    let held = mostHeldOfAKey - line("BEGIN").utf8.count - 1 - part
    for (name, lines) in [
      ("space", [String(repeating: " ", count: held) + body(64)]),
      ("digits", ["\u{1B}[" + String(repeating: "1", count: held - 2) + "m" + body(64)]),
      ("empty lines", [wordless + String(repeating: "\n", count: held - 64) + body(64)]),
    ] {
      let text = [line("BEGIN")] + lines + after
      #expect(!keysOfServices(in: text.joined(separator: "\n").utf8).isEmpty, "\(name), \(part)")
      var keys = KeysInAText()
      keys.lineBegins(1)
      // so that the look stands at the key's beginning with just so many bytes of it held
      let bytes = Array(text.joined(separator: "\n").utf8)
      keys.read(bytes[..<mostHeldOfAKey])
      var rest = bytes[mostHeldOfAKey...]
      while !rest.isEmpty {
        keys.read(rest.prefix(bytesReadAtOnce))
        rest = rest.dropFirst(bytesReadAtOnce)
      }
      keys.textEnds()
      #expect(
        keys.found.first?.kind.contains(inPEM) == true,
        "\(name), \(part): \(keys.found.prefix(2))")
    }
  }
}

/// Nothing tells where it ends, so all that stands behind its beginning may be its body.
@Test func aPrivateKeyWhoseEndIsNotHeldLeavesOutTheRestOfItsFile() throws {
  let lines = Array(repeating: body(64), count: 3 * mostHeldOfAKey / 65)
  let text = (["q7Z before", "a \(line("BEGIN"))"] + lines + ["q7Z after"]).joined(separator: "\n")
  let told = try linesTold(of: text, by: "q7Z")
  let begun = "<what begins as \(inPEM) does and has not ended \(mostHeldOfAKey) bytes on"
  #expect(told.count == 61, "with how many lines more")
  #expect(told.first == "f:1: q7Z before")
  #expect(told[1...].prefix(59).allSatisfy { !$0.contains("q7Z") }, "\(told.prefix(5))")
  let last = try linesTold(of: text, by: "after|BEGIN")
  #expect(last.count == 2)
  #expect(last.first?.hasPrefix("f:2: a \(begun)") == true, "\(last)")
  #expect(last.last?.contains("after") == false, "\(last)")
}

/// Each other text that tells a line, a subject or what a program printed, beside the refusals of keys: a key in it is told
/// by its kind, and read before the text is cut, as no part of one is known for a key.
@Test func aKeyInALineOrASubjectThatIsToldIsToldByItsKind() throws {
  let kept = "<a GitHub token>"
  let long = String(repeating: "x", count: 230)
  let pem = "\(line("BEGIN"))\n\(body(64))\n\(body(64))\n\(line("END"))"
  let lines = try linesTold(
    of: "\(long)=\(madeUpToken)\n\(pem)\nlast \(madeUpToken)\n", by: "q7Z|last")
  #expect(
    lines == ["f:1: \(long)=<a GitHub", "f:3: ", "f:4: ", "f:6: last \(kept)"], "\(lines)")

  let printed = [line("BEGIN")] + Array(repeating: body(64), count: 40) + ["the end"]
  #expect(why(printed.joined(separator: "\n")) == "<\(inPEM)> end")
  let cut = #expect(throws: JSONRefused.self) {
    try jsonWithLines(Data("{\"a\": \(anthropic.whole)}".utf8))
  }
  #expect("\(try #require(cut))".contains("<\(anthropic.kind)>"), "\(String(describing: cut))")

  let report = "<failure message=\"\(long)\(madeUpToken)\">"
  #expect(
    !showsAnyOfTheToken(
      kotlinWhy(reports: [
        "<failure message=\"\(long.dropLast(5)) \(madeUpToken)\">",
        report.replacing(long, with: "of "),
      ])))

  let filled = String(repeating: "y", count: charactersOfOutputTold - 20)
  #expect(
    !showsAnyOfTheToken(try inALog("a\n\(madeUpToken) \(filled)\n", endOfOutput)))

  let last = pem.split(separator: "\n").dropLast().joined(separator: "\n")
  #expect(
    try inALog("a\n\(last)\n") { failureKey(of: nil, inEndOf: $0) }
      == "no step it names, its last line: <\(inPEM)>")
}

/// Joined first, the last line of the body, which is short, stands behind the word before it and is known for no key's.
@Test func linesAreJoinedOnceTheirKeysAreMasked() {
  let key = [line("BEGIN"), body(64), body(64), body(12)].map { "server | \($0)" }
  #expect(
    onOneLineWithoutKeys("it printed:\n\(key.joined(separator: "\n"))\n")
      == "it printed: server | <\(inPEM)>")
}

/// A reason is told on one line too, without the margin of each of its own.
@Test func theReasonOfASkipHasItsKeyMaskedBeforeItsLinesAreJoined() {
  let key = [line("BEGIN"), body(64), body(64), body(12)].map { "server | \($0)" }
  #expect(
    SkippedTest(name: "a()", reason: "it answered:\n  \(key.joined(separator: "\n  "))\n").reason
      == "it answered: server | <\(inPEM)>")
}

/// The last line alone is known for no key's.
@Test func theLastLineOfANoteFromGitHubHasItsKeyMasked() {
  #expect(
    whatFailedOnCI("printed\n\(line("BEGIN"))\n\(body(64))\n\(body(12))\n")
      == "no step it names, its last line: <\(inPEM)>")
  #expect(whatFailedOnCI("") == "no step it names, its last line: none")
}

/// Every cut of a text that is told is this one: the keys are masked before it, so none is left in part, whichever end is
/// told and wherever the cut falls.
@Test func aTextIsCutOnceItsKeysAreMasked() {
  func cut(_ text: String, _ part: PartOfAText) -> [String] {
    let (kept, leavesOut) = cutWithoutKeys(text, to: part)
    return [kept, leavesOut ? "cut" : "whole"]
  }
  #expect(cut("abcde", .firstCharacters(3)) == ["abc", "cut"])
  #expect(cut("abcde", .lastCharacters(3)) == ["cde", "cut"])
  #expect(cut("abc", .firstCharacters(3)) == ["abc", "whole"])
  #expect(cut("abc", .lastCharacters(3)) == ["abc", "whole"])
  #expect(cut("", .lastCharacters(3)) == ["", "whole"])
  // of two units each
  #expect(cut("🪁🪁", .firstCharacters(3)) == ["🪁", "cut"])
  #expect(cut("🪁🪁", .lastCharacters(3)) == ["🪁🪁", "whole"])
  #expect(cut("a\n\nb\nc\n", .firstLines(2)) == ["a\nb", "cut"])
  #expect(cut("a\n\nb\nc\n", .lastLines(2)) == ["b\nc", "cut"])
  #expect(cut("a\nb\n", .lastLines(2)) == ["a\nb", "whole"])

  let pem = "\(line("BEGIN"))\n\(body(64))\n\(body(64))\n\(line("END"))"
  let text = "of \(madeUpToken)\n\(pem)\nand \(anthropic.whole)"
  let whole = "of <a GitHub token>\n<\(inPEM)>\nand <\(anthropic.kind)>"
  for count in 1...text.count {
    #expect(whole.hasPrefix(cut(text, .firstCharacters(count))[0]), "the first \(count)")
    #expect(whole.hasSuffix(cut(text, .lastCharacters(count))[0]), "the last \(count)")
  }
  for count in 1...6 {
    #expect(whole.hasPrefix(cut(text, .firstLines(count))[0]), "the first \(count) lines")
    #expect(whole.hasSuffix(cut(text, .lastLines(count))[0]), "the last \(count) lines")
  }
}
