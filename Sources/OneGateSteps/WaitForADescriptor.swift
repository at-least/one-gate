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
/// both tell it of a pipe without a name, and `select` of either). `select` knows no descriptor of FD_SETSIZE (1024) or
/// more: macOS's refuses the call however large the set given to it is, so such a one is refused here by EINVAL, as the system
/// refuses it there, and none is written past the set. What is given is a descriptor under that, open to read or to write: a
/// standard stream of this process or of a program, or the pipe a program prints into (`waitForWhatIsPrinted`).
package func wait(
  for awaited: WaitedFor, at descriptor: Int32, upTo limit: Duration? = nil
) -> Readiness {
  guard descriptor >= 0 else { return .refused(EBADF) }
  guard descriptor < FD_SETSIZE else { return .refused(EINVAL) }
  // a bit for each descriptor, as fd_set has them: Swift has no FD_SET
  let bits = UInt64.bitWidth
  let place = Int(descriptor)
  var set = [UInt64](
    repeating: 0, count: MemoryLayout<fd_set>.size / MemoryLayout<UInt64>.size)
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

/// How long one who reads what a program prints waits for more of it at the most, where nothing stands in the pipe: then
/// the program's end, a signal to this process and the reader's bound are looked at again.
package let turnOfAWaitForWhatIsPrinted = Duration.milliseconds(100)

/// Waits, `turnOfAWaitForWhatIsPrinted` at the most, until a read of `descriptor`, which is open to read without a wait,
/// would not wait: bytes stand in it, or the last that could write to it is gone, which the next read tells by its end
/// (`.ready`); `.notYet` where the time is over or a signal came to this process. Refused in words where the system does not
/// wait for it. `name` is what is read there.
///
/// For what a program prints into a pipe with a name this waits by `select` on both systems, and not by `poll`: on macOS 27
/// `poll` on such a pipe, open to read without a wait, mostly sleeps its whole bound though bytes stand in it. Measured
/// there with 2 MB written by one process into a pipe and read by another in blocks, waiting 100 ms at each EAGAIN: by
/// `poll` 9.2 s, 91 of whose 214 waits slept the whole 100 ms; by `kqueue` 13.5 s; by `select` 0.01 s; by any of them on a
/// pipe without a name, and on Linux, no time. So a reader ahead of its program came at some 8 KB for each 100 ms, and
/// `theMemoryOfTheLookForNamesDoesNotFollowALine` took 222 s there for 25 MB. A pipe without a name would mend it too, and is
/// not taken: ProcessRunner opens a program's output by a path, which a pipe without a name has not.
///
/// A descriptor of FD_SETSIZE (1024) or more, which `select` knows not, is waited for by `poll`, which knows any: with
/// macOS's slow wakes, as nothing else is left. The one-gate program holds few files open and is given none such; a run of its
/// tests may be, as those beside hold more than 1024 for a moment (in two runs of the step "unit" on twenty-four cores the
/// next descriptor opened was 1161 and 2063), and a refusal there would fail a sound test.
func waitForWhatIsPrinted(at descriptor: Int32, named name: String) throws -> Readiness {
  let readiness =
    descriptor >= FD_SETSIZE
    ? pollForWhatIsPrinted(at: descriptor)
    : wait(for: .bytes, at: descriptor, upTo: turnOfAWaitForWhatIsPrinted)
  if case .refused(let error) = readiness {
    throw Refused("cannot wait for \(name): \(systemsWords(of: error))")
  }
  return readiness
}

/// `poll`'s wait, a turn long, for bytes at a descriptor `select` knows not. One that is none it refuses by EBADF, as
/// `select` refuses the call: `poll` tells of it by POLLNVAL in its own flags and counts it as one, which is not that bytes
/// stand there.
private func pollForWhatIsPrinted(at descriptor: Int32) -> Readiness {
  var ready = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
  let count = unsafe poll(&ready, 1, Int32(turnOfAWaitForWhatIsPrinted / .milliseconds(1)))
  if ready.revents & Int16(POLLNVAL) != 0 { return .refused(EBADF) }
  if count > 0 { return .ready }
  if count == 0 || errno == EINTR { return .notYet }
  return .refused(errno)
}
