package import Foundation

// The one way that OneGate opens a file: a check of one-gate.json refuses the system's calls, and Foundation's that read a
// file by its path, anywhere else. A signal that a handler without SA_RESTART takes, as that of ProcessRunner is, ends
// `open` and `openat` with EINTR, and Foundation gives that as its error, so a sound file would be told as one that cannot
// be read.

/// `open`, called again for as long as a signal interrupts it. As that, it answers the descriptor, or -1 with `errno`.
///
/// One that may wait for another program, as that of a pipe with a name does, is not called again once a signal asks this
/// run to end, and then answers EINTR: else no signal would end that wait. One of a file or a folder is, as the cleanup
/// after that signal reads what its programs printed and removes folders.
package func openUninterrupted(
  _ path: UnsafePointer<CChar>, _ flags: Int32, _ mode: mode_t = 0
) -> Int32 {
  while true {
    let descriptor = unsafe open(path, flags, mode)
    if descriptor >= 0 || errno != EINTR { return descriptor }
    if unsafe endsAtASignal(AT_FDCWD, path, flags) {
      errno = EINTR
      return descriptor
    }
  }
}

/// `openat`, as `openUninterrupted`: of `name` in the folder that `folder` is a descriptor of.
func openatUninterrupted(
  _ folder: Int32, _ name: UnsafePointer<CChar>, _ flags: Int32, _ mode: mode_t = 0
) -> Int32 {
  while true {
    let descriptor = unsafe openat(folder, name, flags, mode)
    if descriptor >= 0 || errno != EINTR { return descriptor }
    if unsafe endsAtASignal(folder, name, flags) {
      errno = EINTR
      return descriptor
    }
  }
}

/// Whether an opening that a signal interrupted is given up.
private func endsAtASignal(
  _ folder: Int32, _ name: UnsafePointer<CChar>, _ flags: Int32
) -> Bool {
  guard interruptingSignal != nil, flags & (O_DIRECTORY | O_NONBLOCK) == 0 else { return false }
  return unsafe mayWaitForAProgram(folder, name)
}

/// Whether what stands at the name is neither a file nor a folder, but a pipe or a device, at which another program may
/// keep whoever opens it waiting. Where nothing stands there a file is made, for which nobody waits.
func mayWaitForAProgram(_ folder: Int32, _ name: UnsafePointer<CChar>) -> Bool {
  var its = stat()
  return unsafe fstatat(folder, name, &its, 0) == 0 && mayWaitForAProgram(its)
}

/// The two kinds are compared one by one and stand in no array, which would be made on the heap: the handler of a signal
/// opens files too (`openUninterrupted`), and may have interrupted the very thread that holds the lock of an allocation. A
/// check of one-gate.json refuses an array in this file. It does not see what else is made on the heap, as a text, nor what
/// a function of another file makes that is called here.
private func mayWaitForAProgram(_ its: stat) -> Bool {
  let kind = its.st_mode & S_IFMT
  return kind != S_IFREG && kind != S_IFDIR
}

/// As `mayWaitForAProgram`, of what is open already, for a read that a signal interrupted.
func readMayWaitForAProgram(_ descriptor: Int32) -> Bool {
  var its = stat()
  return unsafe fstat(descriptor, &its) == 0 && mayWaitForAProgram(its)
}

/// `read` of a file, called again for as long as a signal interrupts it, which took nothing then. What may wait for its
/// bytes, as a pipe, is read where the wait is seen (`BytesRead`, `passingOn`).
func readUninterrupted(
  _ descriptor: Int32, _ bytes: UnsafeMutableRawPointer, _ count: Int
) -> Int {
  while true {
    let length = unsafe read(descriptor, bytes, count)
    if length >= 0 || errno != EINTR { return length }
  }
}

/// `write` to a file, called again for as long as a signal interrupts it, which wrote nothing then: so all of it is in one
/// write still, as what several programs add to one file has to be.
func writeUninterrupted(_ descriptor: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int {
  while true {
    let length = unsafe write(descriptor, bytes, count)
    if length >= 0 || errno != EINTR { return length }
  }
}

/// The file open to be read, by a handle that closes it as it is let go of.
package func fileHandle(toRead path: String) throws(NotRead) -> FileHandle {
  let descriptor = unsafe openUninterrupted(path, O_RDONLY | O_CLOEXEC)
  guard descriptor >= 0 else { throw NotRead(path: path, answering: errno) }
  return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
}
