import Foundation

/// What a wait for a descriptor came to.
package enum Readiness: Equatable, Sendable {
  /// The next read or write waits for nothing: there are bytes or room, or the other end is gone, which that call tells.
  case ready
  /// The time is over, or a signal came.
  case notYet
  /// The system does not wait for it, by this error of its own.
  case refused(Int32)
}

package enum WaitedFor: Sendable { case bytes, room }

/// Waits until a read of `descriptor`, or a write there, would not wait, and no longer than `limit` where it is given.
///
/// By `select` on each system, and not by `poll`: on macOS neither `poll` nor `kevent` tells of a pipe with a name that its
/// other end is closed, before the wait or during it, so that one with no limit never ended (seen on macOS 27.3.1, where
/// both tell it of a pipe without a name, and `select` of either).
package func wait(
  for awaited: WaitedFor, at descriptor: Int32, upTo limit: Duration? = nil
) -> Readiness {
  guard descriptor >= 0 else { return .refused(EBADF) }
  // a bit for each descriptor, as fd_set has them, and as many as this one needs where that is more: Swift has no FD_SET.
  // macOS's select may refuse one of FD_SETSIZE (1024) or more however large the set is, and none is waited for here: what
  // is given is a standard stream, 0, 1 or 2
  let bits = UInt64.bitWidth
  let place = Int(descriptor)
  var set = [UInt64](
    repeating: 0, count: max(MemoryLayout<fd_set>.size * 8, place + 1) / bits + 1)
  set[place / bits] = 1 << UInt64(place % bits)
  let count = set.withUnsafeMutableBytes { bytes in
    let these = unsafe bytes.baseAddress?.assumingMemoryBound(to: fd_set.self)
    let (read, write) = unsafe awaited == .bytes ? (these, nil) : (nil, these)
    guard let limit else { return unsafe select(descriptor + 1, read, write, nil, nil) }
    // a time below none is over
    let (seconds, rest) = max(limit, .zero).components
    var time = timeval()
    time.tv_sec = .init(seconds)
    time.tv_usec = .init(rest / 1_000_000_000_000)
    return unsafe select(descriptor + 1, read, write, nil, &time)
  }
  if count > 0 { return .ready }
  if count == 0 || errno == EINTR { return .notYet }
  return .refused(errno)
}
