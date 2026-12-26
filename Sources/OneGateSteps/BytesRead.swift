import Foundation

/// How much of what a program printed is held at once, beside the part that is asked for.
package let bytesReadAtOnce = 64 * 1024

/// What a program printed, or prints, read from its beginning to its end, `bytesReadAtOnce` in memory at once: past them the
/// next are read over them.
package struct BytesRead: ~Copyable {
  private let descriptor: Int32
  /// What is read, for a refusal.
  private let name: String
  private var block = [UInt8](repeating: 0, count: bytesReadAtOnce)
  private var rest = 0..<0
  /// Of a pipe, whose program may say nothing for as long as it runs: when a read waits no longer for it. A pipe is open
  /// with O_NONBLOCK, so that no read waits by itself. nil for a file, whose bytes are all there.
  private let limit: ContinuousClock.Instant?
  /// What `limit` goes by.
  private let clock: ClockOfBounds

  /// Takes the descriptor, which it closes once it is let go of.
  init(
    from descriptor: Int32, named name: String, until limit: ContinuousClock.Instant? = nil,
    clock: @escaping ClockOfBounds = { .now }
  ) {
    (self.descriptor, self.name, self.limit, self.clock) = (descriptor, name, limit, clock)
  }

  package init(file path: String, printedBy words: [String]) throws {
    let descriptor = unsafe openUninterrupted(path, O_RDONLY | O_CLOEXEC)
    guard descriptor >= 0 else {
      throw Refused(
        "cannot open what \(named(words)) printed, \(path): \(systemsWords())"
      )
    }
    self.init(from: descriptor, named: "what \(named(words)) printed, \(path)")
  }

  deinit { close(descriptor) }

  /// Whether there is a byte to take.
  private mutating func hasMore() throws -> Bool {
    if !rest.isEmpty { return true }
    // by the system's own call, as a FileHandle on macOS may keep each block until the caller's work is over
    while true {
      if let limit, interruptingSignal != nil || clock() > limit {
        throw Refused("\(name) had not ended as its reader waited no longer for it")
      }
      let count = unsafe read(descriptor, &block, block.count)
      if count >= 0 {
        rest = 0..<count
        return count > 0
      }
      switch errno {
      case EINTR: continue
      case EAGAIN:
        // for a turn at the most, as a signal to this process may be given to another thread, which ends no wait of this
        var ready = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        _ = unsafe poll(&ready, 1, 100)
      default: throw Refused("cannot read \(name): \(systemsWords())")
      }
    }
  }

  /// The bytes up to the next `end`, without it, or those that are left where none comes; nil once all are taken. A part of
  /// more than `most` bytes is refused; with none given its program bounds its parts.
  package mutating func part(endedBy end: UInt8, atMost most: Int = .max) throws -> [UInt8]? {
    let name = name
    return try part(endedBy: end, atMost: most) { _ in
      Refused("\(name) holds a line of more than \(most) bytes, and no more of one is read")
    }
  }

  /// The bytes up to the next `end`, without it, of which the first `most` are held and answered, however many there are;
  /// nil once all are taken.
  package mutating func part(endedBy end: UInt8, keepingTheFirst most: Int) throws -> [UInt8]? {
    guard try hasMore() else { return nil }
    var bytes: [UInt8] = []
    while try hasMore() {
      let at = placeInTheRest(of: end)
      let part = rest.lowerBound..<(at ?? rest.upperBound)
      bytes += block[part.lowerBound..<min(part.upperBound, part.lowerBound + most - bytes.count)]
      rest = (at.map { $0 + 1 } ?? rest.upperBound)..<rest.upperBound
      if at != nil { break }
    }
    return bytes
  }

  /// The next bytes up to the next `end`, without it, `most` at the most, and whether what `end` closes is taken with
  /// them: where it is not, the next piece goes on with it. nil once all are taken.
  package mutating func piece(
    endedBy end: UInt8, ofAtMost most: Int = bytesReadAtOnce
  ) throws -> (bytes: [UInt8], isTheLast: Bool)? {
    guard try hasMore() else { return nil }
    var bytes: [UInt8] = []
    while try hasMore() {
      if let at = placeInTheRest(of: end), at - rest.lowerBound <= most - bytes.count {
        bytes += block[rest.lowerBound..<at]
        rest = (at + 1)..<rest.upperBound
        return (bytes, true)
      }
      if bytes.count == most { return (bytes, false) }
      let end = min(rest.upperBound, rest.lowerBound + most - bytes.count)
      bytes += block[rest.lowerBound..<end]
      rest = end..<rest.upperBound
    }
    return (bytes, true)
  }

  /// The last `most` bytes of a file of which none is taken yet, all of a shorter one's, and whether any stand before them.
  package mutating func last(_ most: Int) throws -> (bytes: [UInt8], areAll: Bool) {
    let length = lseek(descriptor, 0, SEEK_END)
    let start = max(0, length - off_t(most))
    guard length >= 0, lseek(descriptor, start, SEEK_SET) == start else {
      throw Refused("cannot read \(name) from its end: \(systemsWords())")
    }
    let count = Int(length - start)
    return (try take(count, keeping: count), start == 0)
  }

  /// `part(endedBy:atMost:)`, of which no more than `most` bytes and a block are held: of a longer one `refusal` makes the
  /// error that is thrown, of the bytes it begins with.
  package mutating func part(
    endedBy end: UInt8, atMost most: Int, orElse refusal: (ArraySlice<UInt8>) -> any Error
  ) throws -> [UInt8]? {
    guard try hasMore() else { return nil }
    var bytes: [UInt8] = []
    while try hasMore() {
      let at = placeInTheRest(of: end)
      bytes += block[rest.lowerBound..<(at ?? rest.upperBound)]
      rest = (at.map { $0 + 1 } ?? rest.upperBound)..<rest.upperBound
      if bytes.count > most { throw refusal(bytes.prefix(bytesReadAtOnce)) }
      if at != nil { break }
    }
    return bytes
  }

  /// By the system's own search, as a log has thousands of millions of bytes.
  private func placeInTheRest(of byte: UInt8) -> Int? {
    let rest = rest
    return block.withUnsafeBytes { held in
      let left = unsafe UnsafeRawBufferPointer(rebasing: held[rest])
      guard let start = left.baseAddress,
        let found = unsafe memchr(start, Int32(byte), left.count)
      else { return nil }
      return unsafe rest.lowerBound + (UnsafeRawPointer(found) - start)
    }
  }

  /// Takes `count` bytes, and answers the first of them, `most` at the most.
  package mutating func take(_ count: Int, keeping most: Int) throws -> [UInt8] {
    var kept: [UInt8] = []
    var left = count
    while left > 0 {
      guard try hasMore() else {
        throw Refused("\(name) ended \(left) bytes before its end")
      }
      let start = rest.lowerBound
      let end = min(start + left, rest.upperBound)
      kept += block[start..<min(start + most - kept.count, end)]
      left -= end - start
      rest = end..<rest.upperBound
    }
    return kept
  }

  /// Takes all that is left, and keeps none of it.
  mutating func takeTheRest() throws {
    while try hasMore() { rest = rest.upperBound..<rest.upperBound }
  }
}

/// A pipe with a name in the folder `scratch`, for the output of the program `words`, open for reading before the program opens
/// it, as each waits for the other else, and so without a wait itself: no read of it waits. The caller closes it.
func pipeToRead(in scratch: String, whatIsPrintedBy words: [String]) throws -> (
  path: String, descriptor: Int32
) {
  let pipe = "\(scratch)/pipe"
  guard unsafe mkfifo(pipe, 0o600) == 0,
    case let descriptor = unsafe openUninterrupted(pipe, O_RDONLY | O_NONBLOCK | O_CLOEXEC),
    descriptor >= 0
  else {
    throw Refused(
      "cannot make the pipe \(pipe) for what \(named(words)) prints: \(systemsWords())"
    )
  }
  return (pipe, descriptor)
}

/// Gives `read` what the program `words` prints as it prints it, so that its length is held neither in memory nor on the
/// disk, and answers what `read` made of it once the program ended with 0. It comes by a pipe that has a name, as a program
/// is given its output by a path. What `read` leaves of it is read past, so that the program
/// ends as it would have, and an error of `read` is thrown where that is with 0 alone: at any other end the program's refusal is, as
/// what `read` could not read may be what that end left of a line. The program has `bound` in all, its output read by then
/// too: past them it is ended and refused as any other. Once a signal asks this process to end it is asked too, and is killed
/// once `grace` is over. `clock` is what `bound` goes by.
package func reading<Made>(
  whatIsPrintedBy words: [String], in folder: String,
  environment: ProgramEnvironment = .ofThisProcess(), reading input: String = "/dev/null",
  stoppingAfter bound: Duration = programTimeBound,
  endingWithin grace: Duration = Running.timeToEnd,
  clock: @escaping ClockOfBounds = { .now },
  _ read: (inout BytesRead) throws -> Made
) throws -> Made {
  try inFolder { scratch in
    let errors = "\(scratch)/errors"
    let (pipe, descriptor) = try pipeToRead(in: scratch, whatIsPrintedBy: words)
    let limit = clock() + bound
    let program: Running
    do {
      program = try Running(
        words, in: folder, environment: environment, input: input, output: .file(pipe),
        errors: .file(errors), endingWithin: grace)
    } catch {
      close(descriptor)
      throw error
    }
    // the program has opened the pipe by now, so none of its bytes yet is not taken for their end
    var bytes = BytesRead(
      from: descriptor, named: "what \(named(words)) prints", until: limit, clock: clock)
    // open until the program has ended: closed before, it would be ended by its next write, and that told in place of its
    // bound
    defer { withExtendedLifetime(bytes) {} }
    let result: Result<Made, any Error>
    do { result = .success(try read(&bytes)) } catch { result = .failure(error) }
    // where the rest cannot be read either, the program's end below or this error says enough
    try? bytes.takeTheRest()
    let left = clock().duration(to: limit)
    let end: End
    // by the whole of its time, and not by what its reader left of that
    switch try program.wait(upTo: max(left, .zero)) {
    case .ended(let its): end = its
    case .running(let still): end = try still.stop().past(bound)
    }
    guard end == .exited(0) else {
      throw refusal(
        of: words, end, saying: try printed(by: words, to: errors, whichEndedWith: end), "")
    }
    return try result.get()
  }
}
