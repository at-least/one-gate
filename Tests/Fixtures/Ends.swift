package import OneGate

extension End {
  /// Of a program that ran past its bound and ended as it was asked, and of one that was killed then.
  package static func pastItsBound(of seconds: Int, isKilled: Bool = false) -> End {
    .stoppedByThisProcess(Stop(after: .seconds(seconds), isKilled: isKilled))
  }
}
