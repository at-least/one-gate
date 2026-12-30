import Foundation
package import Testing

/// Whether the tests run on Linux, for the trait of a test that asks for what macOS does not take: such a test is compiled
/// on each system and says why it does not run.
#if os(Linux)
  package let isLinux = true
#else
  package let isLinux = false
#endif

/// What asks or sets the limit of open files of this process, which Linux's and macOS's headers name differently: for a test
/// that holds enough descriptors for the next one opened to be past what `select` looks at, 1024.
#if os(Linux)
  package let openFiles: Int32 = __rlimit_resource_t(RLIMIT_NOFILE.rawValue)
#else
  package let openFiles: Int32 = RLIMIT_NOFILE
#endif

extension Trait where Self == ConditionTrait {
  /// Of a test that makes files of proofs, by their whole paths, until their paths are past the bytes that are taken.
  package static var makesPathsOfProofsPastTheirBound: Self {
    .enabled(
      if: isLinux,
      "macOS takes no path of more than 1024 bytes in one call, so the files of proofs that are taken, made by their whole paths, cannot come to the bound of the bytes of all their paths; the gate on Linux runs it"
    )
  }
}
