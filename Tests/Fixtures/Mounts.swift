#if os(Linux)
  import OneGate
  public import Testing

  extension Trait where Self == ConditionTrait {
    /// Given to each test that makes a mount, in a namespace of its own: it is skipped where the system lets this user
    /// make none.
    public static var makesAMount: Self {
      .enabled(
        "the system lets this user make no mount of its own, as Docker's containers and Ubuntu do, and the test needs one: no whole gate on Linux runs it, as that is in a container, and one-gate test does on a Debian machine itself, by the step the test is of"
      ) {
        try attemptInOneLog(["unshare", "--user", "--map-root-user", "--mount", "true"]).end
          == .exited(0)
      }
    }
  }
#endif
