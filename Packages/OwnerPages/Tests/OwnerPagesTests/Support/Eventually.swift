/// Waits until `condition` holds, polling, and says whether it did before `timeout`.
///
/// The limit counts only the time the wait had its turns on the main actor, so a test that holds the main actor up
/// does not end the wait with the work it waits for a few turns from done.
@MainActor
func eventually(timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool) async -> Bool {
    let poll = Duration.milliseconds(10)
    var left = timeout
    while left > .zero {
        if condition() { return true }
        let asleep = ContinuousClock.now
        try? await Task.sleep(for: poll)
        left -= min(ContinuousClock.now - asleep, poll * 5)
    }
    return condition()
}
