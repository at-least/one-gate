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

/// Two libraries of one name have a clone each, and no address leads out of the folder.
@Test(arguments: [
  ("git@example.com:owner/heron.git", "git@example.com/owner/heron.git"),
  ("https://example.com/other/heron.git", "https/example.com/other/heron.git"),
  ("/srv/../heron.git", "srv/heron.git"), ("..", ""),
])
func theCloneOfALibraryStandsByItsAddress(address: String, place: String) {
  #expect(placeOfALibrary(at: address) == place)
}
