import Testing

@testable import OneGate
@testable import OneGateSteps

/// The words of git, ssh and curl as they stand in a fetch that failed, each with what they tell.
@Test(arguments: [
  (
    "fatal: unable to access 'https://h/x.git/': Could not resolve host: h",
    CauseOfAFailedFetch.theNetwork
  ),
  (
    "fatal: unable to access 'http://h/x.git/': Failed to connect to h port 1 after 0 ms: Could not connect to server",
    .theNetwork
  ),
  (
    "ssh: connect to host h port 22: Connection refused\nfatal: Could not read from remote repository.\n\n"
      + "Please make sure you have the correct access rights\nand the repository exists.",
    .theNetwork
  ),
  (
    "ssh: Could not resolve hostname h: Temporary failure in name resolution\nfatal: Could not read from remote repository.",
    .theNetwork
  ),
  ("fatal: unable to connect to h:\nh[0: 127.0.0.1]: errno=Connection refused", .theNetwork),
  (
    "git@h: Permission denied (publickey).\nfatal: Could not read from remote repository.",
    .noneThatAWaitMends
  ),
  (
    "Received disconnect from h port 22:2: Too many authentication failures\nConnection closed by h port 22",
    .noneThatAWaitMends
  ),
  (
    "remote: Invalid username or token.\nfatal: Authentication failed for 'https://h/x.git/'",
    .noneThatAWaitMends
  ),
  ("fatal: could not read Username for 'https://h': No such device", .noneThatAWaitMends),
  ("fatal: 'x.git' does not appear to be a git repository", .noneThatAWaitMends),
  // an origin on this machine whose .git file leads nowhere, in the words of git until 2.55 and since 2.56
  (
    "fatal: not a git repository: /nowhere/x\nfatal: Could not read from remote repository.",
    .noneThatAWaitMends
  ),
  (
    "fatal: gitfile does not point to a valid repository: /x/.git\nfatal: Could not read from remote repository.",
    .noneThatAWaitMends
  ),
  ("error: object file .git/objects/aa/bb is empty", .noneThatAWaitMends),
  ("fetch-pack: unexpected disconnect while reading sideband packet\nfatal: early EOF", .notKnown),
  ("fatal: unable to access 'https://h/x.git/': The requested URL returned error: 502", .notKnown),
  ("fatal: Could not read from remote repository.", .notKnown),
])
func theWordsOfAFailedFetchTellItsCause(words: String, cause: CauseOfAFailedFetch) {
  #expect(
    FetchOfOriginFailed(Refused("git fetch ended with exit status 128: \(words)")).cause == cause)
}

/// Those of no known cause are counted from the first of them, whatever the network does between.
@Test func theTimeOfFetchesOfNoKnownCauseIsCountedFromTheFirst() throws {
  var fetches = WaitThroughFetches(atMost: 60)
  let start = ContinuousClock.now
  let strange = FetchOfOriginFailed(Refused("strange"))
  try fetches.takes(strange, at: start)
  try fetches.takes(strange, at: start + .seconds(59))
  try fetches.takes(
    FetchOfOriginFailed(Refused("Network is unreachable")), at: start + .seconds(90))
  #expect(throws: Refused.self) { try fetches.takes(strange, at: start + .seconds(91)) }
  #expect(throws: FetchOfOriginFailed.self) {
    try fetches.takes(FetchOfOriginFailed(Refused("Permission denied")), at: start)
  }
}
