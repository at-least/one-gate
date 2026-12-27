import Foundation

extension Line {
  /// The line as `say` writes it: a key in it, as in a line of a file or a commit's subject that a check refuses or in what
  /// a program it quotes printed, is told by its kind. What gives `say` a line masks a key itself only
  /// where it cuts a text or joins its lines before (`cutWithoutKeys`, `onOneLineWithoutKeys`).
  package var asPrinted: String {
    switch self {
    case .passed(let text), .failed(let text): withoutKeys(text)
    }
  }
}

/// A reader that is gone (`one-gate test | head`) ends the gate as a signal does, its cleanup done, so a line that finds
/// none is dropped. A line that is lost for any other cause, as where the disk is full that holds the output's file, ends
/// the run too (`endThisRun`), so that it records no pass which nobody could read what it stands on: why is told on the
/// other of the two streams, and with the line.
@Sendable package func say(_ line: Line) {
  let (descriptor, name) =
    switch line {
    case .passed: (STDOUT_FILENO, "output")
    case .failed: (STDERR_FILENO, "error")
    }
  guard let error = errorOfWriting(Array("\(line.asPrinted)\n".utf8), to: descriptor),
    error != EPIPE
  else { return }
  let why =
    "gate: a line could not be written to standard \(name): \(systemsWords(of: error)). The run ends "
    + "here, as whoever reads what it says would miss that line: mend what holds standard \(name) (df says whether its disk "
    + "is full) and run it again. The line: \(line.asPrinted)"
  switch line {
  case .passed: endThisRun(saying: .failed(why))
  case .failed: endThisRun(saying: .passed(why))
  }
}

/// Writes all of `bytes`, waiting for the room of a descriptor that does not block, or answers the error that kept the
/// rest from it.
func errorOfWriting(_ bytes: [UInt8], to descriptor: Int32) -> Int32? {
  var left = bytes[...]
  while !left.isEmpty {
    let count = left.withUnsafeBytes { unsafe write(descriptor, $0.baseAddress, $0.count) }
    if count >= 0 {
      left = left.dropFirst(count)
      continue
    }
    let error = errno
    if error == EAGAIN {
      // with no limit, as a reader may take its time; one that is gone ends the wait, and the next write tells it
      if case .refused(let error) = wait(for: .room, at: descriptor) { return error }
    } else if error != EINTR {
      return error
    }
  }
  return nil
}
