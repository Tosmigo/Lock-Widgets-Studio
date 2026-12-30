import AppKit
import Foundation
import LocalAuthentication
import OpenDirectory

/// Manages global Privacy Mode toggling and authenticates unlocking using macOS
/// Touch ID (fingerprint) or the computer's macOS user password (via LocalAuthentication
/// on Desktop and Touch ID + OpenDirectory fallback when interacting directly on the
/// SkyLight Level-400 Lock Screen).
@MainActor
public final class PrivacyModeManager: ObservableObject {
    @Published public var isAuthenticating: Bool = false
    @Published public var showLockScreenPasswordPrompt: Bool = false
    @Published public var authErrorMessage: String? = nil

    public var onPrivacyStateChanged: ((Bool) -> Void)?
    public var onLockScreenPromptStateChanged: ((Bool) -> Void)?

    public init() {}

    /// Human-readable label for the available macOS authentication method.
    public var biometryLabel: String {
        let ctx = LAContext()
        var err: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) {
            switch ctx.biometryType {
            case .touchID: return "Touch ID / Password"
            case .opticID: return "Optic ID / Password"
            default: return "Biometrics / Password"
            }
        }
        return "Mac Password"
    }

    public var hasBiometricsAvailable: Bool {
        let ctx = LAContext()
        var err: NSError?
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
    }

    /// Turning Privacy Mode ON is always instant (1-click quick-hide, no password needed).
    public func enablePrivacyMode() {
        authErrorMessage = nil
        setLockScreenPromptVisible(false)
        onPrivacyStateChanged?(true)
        NSLog("[PrivacyMode] Privacy Mode ENABLED")
    }

    /// Turning Privacy Mode OFF always requires Touch ID (fingerprint) or the macOS user password.
    public func requestDisablePrivacyMode(isActuallyLockedScreen: Bool) {
        guard !isAuthenticating else { return }
        authErrorMessage = nil

        if isActuallyLockedScreen {
            authenticateOnLockScreen()
        } else {
            authenticateOnDesktop()
        }
    }

    /// Opens the inline Lock Screen password entry directly (e.g. if user prefers typing password right away).
    public func openInlinePasswordPrompt() {
        authErrorMessage = nil
        setLockScreenPromptVisible(true)
    }

    public func cancelInlinePasswordPrompt() {
        authErrorMessage = nil
        setLockScreenPromptVisible(false)
    }

    /// Verifies the typed password against the current macOS user's real login password via OpenDirectory.
    public func submitInlinePassword(_ password: String) {
        guard !isAuthenticating else { return }
        guard !password.isEmpty else {
            authErrorMessage = "Enter your Mac password"
            return
        }

        isAuthenticating = true
        authErrorMessage = nil
        let username = NSUserName()

        Task.detached(priority: .userInitiated) {
            let valid = Self.verifyLocalMacUserPassword(username: username, password: password)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isAuthenticating = false
                if valid {
                    self.authErrorMessage = nil
                    self.setLockScreenPromptVisible(false)
                    self.onPrivacyStateChanged?(false)
                    NSLog("[PrivacyMode] Unlocked via macOS OpenDirectory user password")
                } else {
                    self.authErrorMessage = "Incorrect Mac password"
                }
            }
        }
    }

    // MARK: - Private Auth Flows

    private func authenticateOnDesktop() {
        isAuthenticating = true
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Keep Private"

        var canErr: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &canErr) else {
            isAuthenticating = false
            // Fallback to inline password verified via OpenDirectory if LAContext is unavailable
            setLockScreenPromptVisible(true)
            return
        }

        // Bring app forward briefly so macOS Touch ID / password sheet appears reliably over other windows
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        NSApp.activate(ignoringOtherApps: true)

        ctx.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "authenticate to turn off Privacy Mode and unblur protected widgets"
        ) { [weak self] success, error in
            Task { @MainActor in
                guard let self else { return }
                self.isAuthenticating = false
                if success {
                    self.authErrorMessage = nil
                    self.setLockScreenPromptVisible(false)
                    self.onPrivacyStateChanged?(false)
                    NSLog("[PrivacyMode] Unlocked via LocalAuthentication (Touch ID / Password)")
                } else if let laErr = error as? LAError {
                    switch laErr.code {
                    case .userCancel, .appCancel, .systemCancel:
                        self.authErrorMessage = nil
                    case .notInteractive:
                        self.setLockScreenPromptVisible(true)
                    default:
                        self.authErrorMessage = laErr.localizedDescription
                    }
                } else if let error {
                    self.authErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func authenticateOnLockScreen() {
        let ctx = LAContext()
        var bioErr: NSError?
        // On a locked Mac, macOS blocks CoreServicesUIAgent modal password sheets beneath loginwindow,
        // so try biometric Touch ID directly if available, and seamlessly fall back to our inline
        // SkyLight-400 password field backed by OpenDirectory `verifyPassword`!
        if ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &bioErr) {
            isAuthenticating = true
            ctx.localizedFallbackTitle = "Use Mac Password"
            ctx.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "use Touch ID to turn off Privacy Mode"
            ) { [weak self] success, error in
                Task { @MainActor in
                    guard let self else { return }
                    self.isAuthenticating = false
                    if success {
                        self.authErrorMessage = nil
                        self.setLockScreenPromptVisible(false)
                        self.onPrivacyStateChanged?(false)
                        NSLog("[PrivacyMode] Unlocked on Lock Screen via Touch ID")
                    } else if let laErr = error as? LAError, laErr.code == .userCancel {
                        self.authErrorMessage = nil
                    } else {
                        // Fall back cleanly to inline macOS user password verification on the Lock Screen
                        self.setLockScreenPromptVisible(true)
                    }
                }
            }
        } else {
            setLockScreenPromptVisible(true)
        }
    }

    private func setLockScreenPromptVisible(_ visible: Bool) {
        if showLockScreenPasswordPrompt != visible {
            showLockScreenPasswordPrompt = visible
            onLockScreenPromptStateChanged?(visible)
        }
    }

    /// Verifies `password` directly against the local macOS user account in OpenDirectory (`/Local/Default`).
    /// Never stores or caches any password.
    nonisolated public static func verifyLocalMacUserPassword(username: String, password: String) -> Bool {
        guard !username.isEmpty, !password.isEmpty else { return false }
        do {
            let node = try ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeLocalNodes))
            let record = try node.record(withRecordType: kODRecordTypeUsers, name: username, attributes: nil)
            try record.verifyPassword(password)
            return true
        } catch {
            return false
        }
    }
}
