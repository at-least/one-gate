import Foundation

/// What the system says of `code`, one of its errors ("Permission denied"). Several threads ask at once, and macOS's
/// `strerror` writes the words of each into one place that they all share, so there they are written into this call's own.
/// glibc gives each thread its own place since 2.32. A check of `one-gate.json` refuses `strerror` anywhere else.
package func systemsWords(of code: Int32) -> String {
  #if canImport(Darwin)
    // of as many bytes as macOS's own place has
    var words = [CChar](repeating: 0, count: 2048)
    // one it does not know is written as "Unknown error: <n>", and answered with EINVAL, which says no more
    _ = unsafe strerror_r(code, &words, words.count)
    return String(
      decoding: words.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
  #else
    return unsafe String(cString: strerror(code))
  #endif
}

/// Why a call to the system that has just been refused was, in the system's words.
package func systemsWords() -> String { systemsWords(of: errno) }

/// What the system says of an error of its own or of one Foundation gives for a file ("Permission denied"), or the error
/// as it stands where it holds none of the system's.
package func systemsWords(of error: any Error) -> String {
  systemsCode(of: error).map { systemsWords(of: $0.rawValue) } ?? "\(error)"
}

func systemsCode(of error: any Error) -> POSIXErrorCode? {
  if let notRead = error as? NotRead { return notRead.code }
  return (error as? POSIXError ?? (error as? CocoaError)?.underlying as? POSIXError)?.code
}
