package import Foundation

/// The most hosts that a list of `"hosts-closed-to-reviews"` holds: each reviewer is told them in its prompt, one word of a
/// command, which Linux takes up to 128 KiB of, and so many names of the greatest length are a fifth of that.
package let hostsClosedToReviewsAtMost = 100

/// The most bytes of an entry that is looked at as a host's name: DNS takes 253, and an address that is written in its place has
/// room for its scheme, port and path, so that its host is told as the text to write. What is longer is
/// nobody's name, and to look at a text of many combining marks takes a time that grows with the square of its length.
private let bytesOfAHostAtMost = 2000

/// The hosts that no review of a repository may reach by their names, `"hosts-closed-to-reviews"` of its `one-gate.json`, read
/// from `text`, that file, alone: whatever else is wrong with it is the gate's to refuse, and holds no review back. Refused
/// where the text is no JSON or no object, or the list is written wrong, each mistake with its line. None where the file has
/// no such key.
package func hostsClosedToReviews(ofTheDescription text: Data) throws(Refused) -> [String] {
  let whole: JSONWithLines
  do { whole = try descriptionWithLines(text) } catch {
    throw Refused("\(descriptionFile):\(error.line): \(error.why)")
  }
  guard case .object(let members) = whole.value else {
    throw Refused(
      "\(descriptionFile):\(whole.line): \(whole.said) stands where the file's object has to")
  }
  let key = DescriptionKey.hostsClosedToReviews
  guard let list = members.first(where: { $0.key == key.rawValue }) else { return [] }
  var reader = DescriptionReader(files: [])
  let hosts = reader.hostsClosedToReviews(
    of: Fields(what: "the file", line: whole.line, members: [key: list.value]))
  guard reader.refusals.isEmpty else { throw reader.refused }
  return hosts
}

extension DescriptionReader {
  /// The entries of `"hosts-closed-to-reviews"`, each the name of one host as the file /etc/hosts of a sandbox takes it. Of a
  /// list that is too long that alone is told, as which of its entries stay is not known yet.
  mutating func hostsClosedToReviews(of file: Fields) -> [String] {
    let key = DescriptionKey.hostsClosedToReviews
    var hosts: [String] = []
    let values = list(key, of: file) ?? []
    if values.count > hostsClosedToReviewsAtMost {
      refuse(
        file.line(of: key),
        "\"\(key.rawValue)\" of \(file.what) names \(values.count) hosts, and takes \(hostsClosedToReviewsAtMost) at the most, as "
          + "a reviewer is told each in its prompt, one word of a command, whose length the system bounds: leave those that a "
          + "review must not reach")
      return []
    }
    for value in values {
      guard case .string(let host) = value.value, !host.isEmpty else {
        refuse(of: key, value, file, wanted: "a list of hosts' names, none empty", within: true)
        continue
      }
      if let wrong = whatIsWrong(ofTheHost: host, after: hosts, example: key.example) {
        refuse(value.line, "\"\(key.rawValue)\" of \(file.what) names \(wrong)")
      } else {
        hosts.append(host)
      }
    }
    return hosts
  }
}

/// What is wrong with `written` as the name of one host in a list that has those `before` it, beginning with that name and with
/// the text to write; nil where nothing is. One that is too long is told by its length and not by its text. `example` is the key of that list as it is written. So a list has a host by one
/// spelling alone, in small letters with no dot at its end, and two lists name the same host where the texts are the same.
package func whatIsWrong(ofTheHost written: String, after before: [String], example: String)
  -> String?
{
  let bytes = written.utf8.count
  guard bytes <= bytesOfAHostAtMost else {
    return
      "a host by a text of \(bytes) bytes, which is too long: write its name as DNS has it, which takes 253 at the most, as "
      + example
  }
  if let wrong = whatIsWrong(ofTheHost: written, example: example) {
    return "\"\(written)\", \(wrong)"
  }
  return before.contains(written) ? "\"\(written)\" twice: delete one" : nil
}

private func whatIsWrong(ofTheHost written: String, example: String) -> String? {
  if written.contains("*") {
    return
      "and the file by which a review's sandbox finds a host knows no *: write each host that it stands for by its whole name, "
      + "as \(example)"
  }
  let bare = hostAlone(in: written)
  if isAnAddress(bare) {
    return
      "which is an address, and a request to one asks for no name, so that nothing here would stop it: write the name of the "
      + "host, or delete the entry"
  }
  if bare == "localhost" {
    return
      "which is the sandbox itself, where a review's tests start servers of their own: delete the entry"
  }
  if isAHostsName(written) { return nil }
  let kind =
    "which is not the name of one host alone, in small letters, with no scheme, port or path"
  return isAHostsName(bare)
    ? "\(kind): write \"\(bare)\""
    : "\(kind): write its name as DNS has it, of a-z, 0-9, - and _ with a dot between its parts, as "
      + example
}

/// What of `written`, an address of the web or a host with more about it, is the host, in small letters.
private func hostAlone(in written: String) -> String {
  var host = written.lowercased()[...]
  if let scheme = host.firstRange(of: "://") { host = host[scheme.upperBound...] }
  host = host.prefix { !"/?#".contains($0) }
  if let user = host.lastIndex(of: "@") { host = host[host.index(after: user)...] }
  if host.hasPrefix("[") { return String(host.dropFirst().prefix { $0 != "]" }) }
  // of more than one colon it is an address of IPv6, which has no port outside its brackets
  if host.count(where: { $0 == ":" }) == 1 { host = host.prefix { $0 != ":" } }
  while host.hasSuffix(".") { host = host.dropLast() }
  return host.trimmingCharacters(in: .whitespaces)
}

/// Whether a resolver takes `host` for an address and asks for no name: one of IPv6, or one of IPv4 in any form that the
/// system takes, as 127.1 or 0x7f000001, whose last part is a number.
private func isAnAddress(_ host: String) -> Bool {
  if host.contains(":") { return true }
  return host.split(separator: ".").last?.wholeMatch(of: /[0-9]+|0x[0-9a-f]*/) != nil
}

/// Whether `host` is a name that DNS can hold, in small letters: parts of 63 letters at the most, 253 in all.
private func isAHostsName(_ host: String) -> Bool {
  host.utf8.count <= 253
    && host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
      $0.utf8.count <= 63 && $0.wholeMatch(of: /[a-z0-9_]([a-z0-9_-]*[a-z0-9_])?/) != nil
    }
}
