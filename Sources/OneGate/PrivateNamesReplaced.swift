import Foundation

/// What `one-gate private-names --text <file> --replaced-by <words>` says of itself, on standard error, as one line of
/// JSON for the program that ran it.
struct NamesReplaced: Encodable {
  /// 0, as no private repository's name is looked for: callers decode it, and `names`, from when one was
  let replaced = 0
  /// none, as `replaced` says
  let names: [String: Int] = [:]
  /// each kind of key replaced, with how many of it there were
  let keys: [String: Int]
  /// what was looked for and what was not
  let said: String
  /// the file, as it was given, and how much was read of it
  let file: String
  let bytes: Int
  var seconds: Int64 = 0

  func asJSON(took seconds: Int64) throws -> String {
    var line = self
    line.seconds = seconds
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(line), as: UTF8.self)
  }
}

/// The text of a file with each key that `--text` would refuse written as `words`, and what was replaced: every other byte is
/// the file's own, and the text holds no key when read again. A file that is no UTF-8 is refused, as its bytes could not be
/// given back.
func textWithKeysReplaced(of file: String, by words: String, in folder: String) throws -> (
  text: String, said: NamesReplaced
) {
  if words.isEmpty {
    throw Refused("--replaced-by was given no words: give those a key is to be written as")
  }
  if let key = keysOfServices(in: words.utf8).first {
    throw Refused("the words given to --replaced-by hold \(key.kind): give others")
  }
  let (text, bytes) = try textToRead(of: file, in: folder)
  if let before = bytesBeforeTheFirstOfNoUTF8(in: bytes, readAs: text) {
    throw Refused(
      "\(file) holds bytes that are no UTF-8, the first after \(before) bytes, which could not be given back: write it in "
        + "UTF-8")
  }
  let (written, keys) = replacingKeys(in: text) { _, _ in words }
  if let key = keysOfServices(in: written.utf8).first {
    throw Refused(
      "once each key was replaced the text still holds \(key.kind), as the words given to --replaced-by make one with what "
        + "stands beside them: give words that no key begins with")
  }
  let said = "\(kindsOfKeys.count) kinds of key were looked for; \(saidOfPrivateNames)"
  return (written, NamesReplaced(keys: keys, said: said, file: file, bytes: bytes.count))
}

/// How many of `bytes`, which were read as `text`, stand before the first that is no UTF-8, nil where all are: it was read
/// as U+FFFD, whose own bytes may begin as what stands there does, so the two are held against each other by the character.
func bytesBeforeTheFirstOfNoUTF8(in bytes: Data, readAs text: String) -> Int? {
  if text.utf8.elementsEqual(bytes) { return nil }
  var at = bytes.startIndex
  for scalar in text.unicodeScalars {
    let its = String(scalar).utf8
    guard bytes[at...].starts(with: its) else { break }
    at += its.count
  }
  return at - bytes.startIndex
}
