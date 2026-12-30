import LocalAuthentication

/// Asks who is there.
@MainActor protocol Doorman: AnyObject {
    /// nil when it can't ask, for example because the Mac has no password.
    var method: String? { get }
    func ask(to reason: String) async -> Bool
    func giveUp()
}

/// Touch ID or a paired Apple Watch, with the Mac's password as a fallback.
@MainActor final class SystemDoorman: Doorman {
    private var context: LAContext?

    var method: String? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return nil }
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) && context.biometryType == .touchID
            ? "Touch ID" : "Mac Password"
    }

    func ask(to reason: String) async -> Bool {
        let context = LAContext()
        self.context = context
        defer { if self.context === context { self.context = nil } }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    func giveUp() {
        context?.invalidate()
        context = nil
    }
}
