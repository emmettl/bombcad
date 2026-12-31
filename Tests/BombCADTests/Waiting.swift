import Testing

/// How long a test that waits on the app may run before it is taken as hung.
///
/// The app's runs share the GPU and the cores with every other suite and every other process on
/// the machine, so how long one takes says nothing about whether it is right: a run that takes a
/// second alone has taken minutes at load averages of 50–140. So the tests wait for the state they
/// are about (a run finished, a consumer caught up, a preview current), however long that takes,
/// with no deadline of their own; a state never reached, a fault, is a hang, which this limit
/// reports as a failure. Ten minutes: the slowest of them took 79 s at a load average of 141, and
/// CI's test step stops at 45. The app's own deadlines (a connection's steps, a probe, the end of
/// a run waiting for its companions) take nil in the tests, so that this is the only bound; and
/// no test may be given a shorter one (Scripts/check-test-deadlines.py).
extension Trait where Self == TimeLimitTrait {
    static var hangLimit: Self { .timeLimit(.minutes(10)) }

    /// Thirty minutes, for the suites whose tests wait behind the others in a full `make check`.
    /// Their tests take seconds to a few minutes alone, but in the five full runs of 25 Dec 2026, at
    /// load averages of 25 to 130, each had a test taking 450 to 615 s, and those over ten minutes
    /// stopped `make release` for 0.10.0. They wait for the main actor: on 31 Dec 2026 it was held
    /// for up to 66 s at a time, about 900 s of a 1,850 s run, while the task pool answered within
    /// 10 ms. Samples taken in those waits found it mostly in `SimulationModel.rebuild`, which loads
    /// a scene into its solver on the main actor, the one-dimensional start of the blast included,
    /// in a debug build, for dozens of tests at once; these suites need many short turns on it.
    /// Keeping more solved starts cut that time by about a quarter, but tests still took up to
    /// 890 s, so a run must still take three times as long before it is called a hang.
    static var longHangLimit: Self { .timeLimit(.minutes(30)) }
}
