import Foundation

/// A fetch of origin for the reviews that git ended as failed: nothing else that fails beside one is told by this, as a clone
/// that git cannot read.
struct FetchOfOriginFailed: Error, CustomStringConvertible {
  let refused: Refused

  init(_ refused: Refused) { self.refused = refused }

  var description: String { refused.description }

  var cause: CauseOfAFailedFetch { CauseOfAFailedFetch(of: description) }
}

/// Why a fetch failed, by the words of git, and of the ssh or curl that it goes by.
enum CauseOfAFailedFetch: Equatable {
  /// The way to origin was gone, or origin took no connection: a wait mends it.
  case theNetwork
  /// Origin refused, or something is wrong here: no wait mends it.
  case noneThatAWaitMends
  /// Nothing says which of the two, as of a connection that ended halfway, a fetch that came to its bound, or words in another
  /// language than English.
  case notKnown

  /// Of the two lists the first that has some of the `words` tells it, that of refusals first: ssh says beside its refusal that
  /// the connection was closed.
  init(of words: String) {
    let words = words.lowercased()
    if wordsOfARefusal.contains(where: words.contains) {
      self = .noneThatAWaitMends
    } else if wordsOfANetworkThatIsGone.contains(where: words.contains) {
      self = .theNetwork
    } else {
      self = .notKnown
    }
  }
}

/// In small letters, as they are looked for: a sign-in that origin or its host refuses, a repository that is not there, and a
/// clone or a disk that git cannot read or write.
private let wordsOfARefusal = [
  "permission denied", "access denied", "authentication failed", "authentication failures",
  "could not read username", "could not read password", "invalid username",
  "host key verification failed", "bad owner or permissions", "certificate",
  "returned error: 401", "returned error: 403", "returned error: 404", "repository not found",
  "does not appear to be a git repository", "not a git repository",
  "gitfile does not point to a valid repository", "no such remote",
  "no such file or directory", "no space left on device", "read-only file system", "bad object",
  "object file", "loose object", "corrupt", "bad config", "unable to write", "unable to create",
  "cannot lock ref",
]

/// In small letters too: a name that no server answers for, a way that is not there, and a host that takes no connection or drops
/// it before anything of git's was said, as sshd does where too many have not signed in yet.
private let wordsOfANetworkThatIsGone = [
  "could not resolve host", "could not resolve proxy", "unable to look up",
  "name resolution", "name or service not known", "network is unreachable", "network is down",
  "no route to host", "host is down", "connection refused", "connection timed out",
  "operation timed out", "connection reset", "connection was reset", "connection closed by",
  "kex_exchange_identification", "failed to connect to", "could not connect to server",
  "couldn't connect to server",
]

/// The fetches that failed one after another while a command waits for something else, which lasts for hours: one that the
/// network failed ends no such wait, one that no wait mends ends it at once, and those of no known cause end it once they
/// have failed for `most` seconds, with no fetch between them that origin answered.
struct WaitThroughFetches {
  let most: Int
  private var ofNoKnownCause: (first: ContinuousClock.Instant, count: Int)?

  init(atMost most: Int) { self.most = most }

  /// Takes one more that failed at `now`, and throws where it ends the wait.
  mutating func takes(_ failed: FetchOfOriginFailed, at now: ContinuousClock.Instant) throws {
    switch failed.cause {
    case .theNetwork: return
    case .noneThatAWaitMends: throw failed
    case .notKnown:
      let (first, count) = ofNoKnownCause.map { ($0.first, $0.count + 1) } ?? (now, 1)
      ofNoKnownCause = (first, count)
      let seconds = (now - first).components.seconds
      guard seconds >= most else { return }
      throw Refused(
        "\(failed)\nthis command waited and fetched origin \(count) times in \(seconds) seconds, and each time that failed "
          + "with no word that tells whether the network or something else is at fault, for which it is tried "
          + "\(most) seconds at the most: look at what git fetch origin says in this checkout, mend that, then run "
          + "the command again")
    }
  }
}
