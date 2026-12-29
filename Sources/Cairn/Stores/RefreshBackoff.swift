import Foundation

struct RefreshBackoff: Equatable {
    var failures: Int
    var retryAt: Date
    var providerAsked: Bool
    var message: String
    /// The last answer refused the account's sign-in or key.
    var refusedSignIn = false

    /// Nothing skips a wait the provider asked for. Any other forced refresh skips the client's own
    /// wait, except a manual one after a refused sign-in or key: asking again at once is what a
    /// provider most likely flags.
    func holds(at now: Date, forced: Bool, manual: Bool = false) -> Bool {
        guard now < retryAt else { return false }
        return providerAsked || !forced || (manual && refusedSignIn)
    }

    static func after(_ failure: RefreshFailure, previous: RefreshBackoff?, now: Date) -> RefreshBackoff {
        let failures = previous?.failures ?? 0
        switch failure.kind {
        case .unreachable:
            return RefreshBackoff(failures: failures, retryAt: now + RefreshSetting.failureBackoffBase, providerAsked: false, message: failure.message)
        case .refused:
            return RefreshBackoff(
                failures: failures + 1, retryAt: now + delay(failures: failures + 1), providerAsked: false, message: failure.message,
                refusedSignIn: failure.refusedSignIn
            )
        case .rateLimited(let retryAfter):
            let wait = retryAfter ?? delay(failures: failures + 1)
            return RefreshBackoff(failures: failures + 1, retryAt: now + wait, providerAsked: true, message: failure.message)
        }
    }

    static func delay(failures: Int) -> TimeInterval {
        let doublings = Double(min(max(failures - 1, 0), 16))
        return min(RefreshSetting.failureBackoffBase * pow(2, doublings), RefreshSetting.failureBackoffCap)
    }
}
