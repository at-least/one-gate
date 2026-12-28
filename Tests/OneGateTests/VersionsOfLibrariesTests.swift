import OneGateFixtures
import Testing

@testable import OneGate

/// By its numbers and not as text, and a tag of another form is none.
@Test(
  arguments: [
    (["0.100.0", "0.30.0", "0.31.0"], "0.30.0"), (["v2.0.0", "v10.0.0"], "v2.0.0"),
    (["1.0.0-beta", "release", "1.2"], nil), ([], nil),
  ] as [([String], String?)])
func theOldestVersionIsTheLowestByItsNumbers(tags: [String], oldest: String?) {
  #expect(oldestVersion(among: tags) == oldest)
}

/// Two addresses have a folder each, however alike their parts are, and neither folder lies in the other.
@Test(arguments: [
  ("host:8443/heron", "host/8443/heron"), ("a/../heron", "heron"),
  ("https://example.com/heron", "https://example.com/heron/nested/heron"),
])
func eachAddressOfALibraryHasAFolderOfItsOwn(one: String, other: String) throws {
  let places = try [one, other].map { try placeOfALibrary(at: $0) }
  #expect(places[0] != places[1])
  #expect(places.allSatisfy { $0.hasPrefix("heron-") && !$0.contains("/") }, "\(places)")
}

/// Whatever the scheme and however many `@` the address holds: ssh alone keeps a name, one that holds no password.
@Test(arguments: [
  ("https://user@corp.example:word@host/owner/heron.git", "https://host/owner/heron.git"),
  ("HTTPS://user:word@host/heron.git", "HTTPS://host/heron.git"),
  ("ssh://user:word@host/heron.git", "ssh://host/heron.git"),
  ("git+SSH://user@corp.example:word@host:22/heron.git", "git+SSH://host:22/heron.git"),
  ("ssh://git@host/heron.git", "ssh://git@host/heron.git"),
  ("git://word@host/heron.git", "git://host/heron.git"),
  ("kite::https://user:word@host/heron.git", "kite::https://host/heron.git"),
  ("git@host:owner/heron.git", "git@host:owner/heron.git"),
  ("https://host/a@b/heron.git", "https://host/a@b/heron.git"),
])
func anAddressIsSaidWithNoPassword(address: String, said: String) {
  #expect(withoutAPassword(address) == said)
}

/// The look for versions and a change of the findings tell in one way of an end that passed before a git began.
@Test func anEndThatPassedBeforeAGitBeganIsToldInTheSameWords() throws {
  let words = "the time for it was over before git was started"
  let answer = try #require(
    Finding(
      id: "kite/answer-heron-1",
      file: """
        ---
        state: open
        kind: answer
        library: heron
        library-origin: heron.git
        answers: heron/feedback-kite-1
        answered: mended \(String(repeating: "1", count: 40))
        workaround: nowhere
        ---
        # It hangs

        """))
  try inFolder { home in
    let origin = "\(home)/findings.git"
    let look = try AnswersWithTheirVersions(
      [answer], at: origin, home: home, within: .zero, say: { _ in })
    #expect(look.said.contains { $0.contains("heron.git: \(words) (1)") }, "\(look.said)")
    let refused = #expect(throws: Refused.self) {
      _ = try changeFindings(
        at: origin, home: home, nothing: "nothing closed", until: .now, say: { _ in }
      ) { _ in nil }
    }
    #expect(refused?.description == words)
  }
}
