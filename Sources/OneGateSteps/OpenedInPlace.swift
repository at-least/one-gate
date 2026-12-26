package import Foundation

/// A folder that another program may have written, or writes, opened with no link followed: what it holds is looked at and read by
/// descriptors alone, each opened in the one of the folder around it, so that no link that is put in a file's or a folder's
/// place between a look and an opening brings a file of the machine in. The folders above it are followed as its path names
/// them, so that path is to be one that the other program cannot change.
package struct OpenedFolder: ~Copyable {
  private let descriptor: Int32
  private let path: String

  package init(at path: String) throws(NotRead) {
    let descriptor = unsafe openUninterrupted(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard descriptor >= 0 else { throw NotRead(path: path, answering: errno) }
    self.init(descriptor, at: path)
  }

  private init(_ descriptor: Int32, at path: String) {
    (self.descriptor, self.path) = (descriptor, path)
  }

  deinit { close(descriptor) }

  /// A name in it as the system has it.
  package struct Name {
    fileprivate let bytes: [CChar]
    package let text: String
    /// Whether `text` is the name: one that is no UTF-8 is no text's.
    package let isItsText: Bool

    fileprivate init(_ bytes: [CChar]) {
      self.bytes = bytes
      text = OneGateSteps.text(ofName: bytes)
      isItsText = bytes.dropLast().elementsEqual(text.utf8.map(CChar.init(bitPattern:)))
    }
  }

  package enum Kind: Sendable {
    case file, folder
    /// A link, a pipe, a socket or a device.
    case another
  }

  /// Gives `look` each name in it, in the system's order, until it says to stop: none is held here, as nothing bounds how many
  /// the other program makes.
  package func eachName(until look: (Name) -> Bool) throws(NotRead) {
    do { try OneGateSteps.eachName(inFolderOf: descriptor) { look(Name($0)) } } catch {
      throw NotRead(path: path, why: "\(error)", isGone: false)
    }
  }

  /// The names in it, in the order of their texts, nil where it holds more than `most`: no more than those are held.
  package func names(atMost most: Int) throws(NotRead) -> [Name]? {
    var names: [Name] = []
    var areMore = false
    try eachName { name in
      areMore = names.count >= most
      if !areMore { names.append(name) }
      return !areMore
    }
    return areMore ? nil : names.sorted { $0.text < $1.text }
  }

  /// What stands there now by the name. Of what is read, `file` and `folder` look at what they opened.
  package func kind(of name: Name) throws(NotRead) -> Kind {
    var its = stat()
    guard unsafe fstatat(descriptor, name.bytes, &its, AT_SYMLINK_NOFOLLOW) == 0 else {
      throw NotRead(path: "\(path)/\(name.text)", answering: errno)
    }
    return Kind(its)
  }

  /// The regular file of the name, nil where anything else stands there.
  package func file(_ name: Name) throws(NotRead) -> OpenedFile? {
    // a pipe with no writer would hold the opening back else
    guard let file = try opened(name, O_NONBLOCK, as: .file) else { return nil }
    var its = stat()
    guard unsafe fstat(file, &its) == 0 else {
      let error = errno
      close(file)
      throw NotRead(path: "\(path)/\(name.text)", answering: error)
    }
    guard Kind(its) == .file else {
      close(file)
      return nil
    }
    return OpenedFile(file, at: "\(path)/\(name.text)", its)
  }

  /// The folder of the name, nil where anything else stands there.
  package func folder(_ name: Name) throws(NotRead) -> OpenedFolder? {
    guard let folder = try opened(name, O_DIRECTORY, as: .folder) else { return nil }
    return OpenedFolder(folder, at: "\(path)/\(name.text)")
  }

  /// A descriptor of what stands there, nil where that did not open as it is not of the `kind`.
  private func opened(_ name: Name, _ flags: Int32, as kind: Kind) throws(NotRead) -> Int32? {
    let opened = unsafe openatUninterrupted(
      descriptor, name.bytes, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | flags)
    if opened >= 0 { return opened }
    let error = errno
    guard try self.kind(of: name) == kind else { return nil }
    throw NotRead(path: "\(path)/\(name.text)", answering: error)
  }
}

extension OpenedFolder.Kind {
  fileprivate init(_ its: stat) {
    switch its.st_mode & S_IFMT {
    case S_IFREG: self = .file
    case S_IFDIR: self = .folder
    default: self = .another
    }
  }
}

/// A regular file, which `OpenedFolder` opened and looked at by one descriptor, by which it is read too.
package struct OpenedFile: ~Copyable {
  private let descriptor: Int32
  private let path: String
  /// Its bytes as it was opened: one that is still written may give more.
  package let size: Int
  /// Whether its owner may run it.
  package let isAProgram: Bool

  fileprivate init(_ descriptor: Int32, at path: String, _ its: stat) {
    (self.descriptor, self.path) = (descriptor, path)
    size = Int(its.st_size)
    isAProgram = its.st_mode & S_IXUSR != 0
  }

  deinit { close(descriptor) }

  /// As the `eachPiece` of a path.
  package func eachPiece(until look: (_ piece: ArraySlice<UInt8>) -> Bool) throws(NotRead) {
    try eachPieceOfAFile(descriptor, at: path, until: look)
  }

  /// Its bytes up to `most`, nil where it gives more.
  package func bytes(atMost most: Int) throws(NotRead) -> Data? {
    var bytes = Data()
    try eachPiece { piece in
      bytes += piece
      return bytes.count <= most
    }
    return bytes.count <= most ? bytes : nil
  }
}
