/// A token as GitHub writes one, that opens nothing, put together here as no file may hold one whole: for a test that a
/// text tells it by its kind, `<a GitHub token>`.
public let madeUpToken = "gh" + "p_" + String(repeating: "q7Zk", count: 9)

/// Keys of other kinds, made so too, for a test that tells by the kind which of several places it found.
public let madeUpNpmToken = "np" + "m_" + String(repeating: "q7Zk", count: 9)
public let madeUpHuggingFaceToken = "h" + "f_" + String(repeating: "q7Zk", count: 8) + "q7"
public let madeUpStripeKey = "sk_" + "live_" + String(repeating: "q7Zk", count: 6)

/// Whether a text shows any of `madeUpToken` past what every such token begins with.
public func showsAnyOfTheToken(_ text: String) -> Bool {
  ["p_q", "q7Z", "7Zk", "Zkq"].contains(where: text.contains)
}
