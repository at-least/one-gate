import Foundation
import Testing

@testable import OneGate

private let tree = FilesOfATree(["kite.txt", "port/a.txt", "port/deep/b c.txt", "app/c.txt"])

/// A point of `kite` whose text is `says`, as the findings' repository holds it, whatever machine reads it.
private func named(by says: String) throws -> FilesOfATree.Named {
  tree.named(
    by: try findingWritten(
      "kite/range-1-fake-1",
      "---\nstate: open\nkind: range\n---\n# A title\n\n## The point\n\n\(says)\n"))
}

private let run = "/Users/kite/\(reviewsFolderInHome)/\(runningReviews)/12-34"
private let runOfALink = "/var/folders/aa/T/home/\(reviewsFolderInHome)/\(runningReviews)/12-34"

/// A reviewer names a file by its path in the copy it had: where Linux mounts that, or in the review's folder on macOS, with a
/// link in the path or without.
@Test(arguments: ["/review", run, runOfALink, "/private\(runOfALink)"])
func aFileNamedByItsPathInAReviewersCopyIsTheRepositorys(review: String) throws {
  let copy = "\(review)/repository/kite"
  for says in [
    "Where: \(copy)/port/a.txt.", "Where: `\(copy)/port/a.txt`", "Where: \(copy)/port/a.txt:12",
    "Where: `\(copy)/port/a.txt:12`, which is wrong.",
  ] {
    #expect(try named(by: says) == FilesOfATree.Named(files: ["port/a.txt"]), "\(says)")
  }
  #expect(
    try named(by: "All of \(copy)/port/ and \(copy)/port/gone.txt")
      == FilesOfATree.Named(others: ["port/", "port/gone.txt"]))
}

/// A proof, another repository's copy and a path of the machine name no file of the repository, though their ends are as one's.
@Test(arguments: [
  "\(run)/found/1/kite.txt", "\(run)/found/repository/kite/kite.txt",
  "\(run)/repository/other/kite.txt", "\(run)/repository/kite.txt", "/tmp/repository/kite/kite.txt",
  "/Users/other/repository/kite/kite.txt", "/\(reviewsFolderInHome)/12/repository/kite/kite.txt",
])
func aPathOutsideAReviewersCopyNamesNoFile(path: String) throws {
  for says in ["Proof: \(path)", "Proof: `\(path)`"] {
    #expect(try named(by: says) == FilesOfATree.Named(), "\(says)")
  }
}
