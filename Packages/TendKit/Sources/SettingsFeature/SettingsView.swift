import AppCore
import AuthenticationServices
import CryptoKit
import DesignSystem
import Domain
import Sync
import SwiftUI
import UIKit

public struct SettingsView: View {
    let app: AppModel
    @State private var nonce: String?
    @State private var confirmingSignOut = false
    @State private var confirmingDelete = false
    @State private var errorMessage: String?
    @State private var working = false
    @Environment(\.openURL) private var openURL

    public init(app: AppModel) { self.app = app }

    public var body: some View {
        NavigationStack {
            Form {
                planSection
                healthSection
                accountSection
                Section("Reminders") {
                    Button("Notification settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
                if app.environment.isDemo { demoSection }
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle("Settings")
            .alert("Something went wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var planSection: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: app.plan == .pro ? "star.circle.fill" : "star.circle")
                    .font(.system(size: 30))
                    .foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.plan == .pro ? "Tend Pro" : "Free plan").font(Typography.headline)
                    Text(app.plan == .pro ? "Unlimited habits and a year of insights." : "\(app.habits.count) of \(Plan.freeHabitLimit) habits used.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.secondaryInk)
                }
                Spacer()
                if app.plan == .free {
                    Button("Upgrade") { app.paywall = .settings }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.accent)
                        .accessibilityIdentifier("upgrade")
                }
            }
            .padding(.vertical, 4)
            if app.plan == .pro, !app.environment.isDemo {
                Button("Manage subscription") {
                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
                }
            }
        }
    }

    private var healthSection: some View {
        Section {
            HStack {
                Label("Apple Health", systemImage: "heart.fill")
                    .foregroundStyle(Palette.ink)
                Spacer()
                if app.healthConnected {
                    Text(app.environment.isDemo ? "Sample data" : "Connected")
                        .foregroundStyle(Palette.secondaryInk)
                } else {
                    Button("Connect") { Task { await app.connectHealth() } }
                }
            }
        } header: {
            Text("Health")
        } footer: {
            Text("Tend only reads daily totals for the goals you set, and the data stays on this iPhone. To change access, open the Health app, then Sharing, then Apps.")
        }
    }

    @ViewBuilder
    private var accountSection: some View {
        Section {
            if !app.canSync {
                Text("Sync isn't configured in this build. Everything is saved on this iPhone.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.secondaryInk)
            } else if let session = app.session {
                LabeledContent("Signed in", value: session.email ?? "Apple ID")
                LabeledContent("Sync", value: app.syncStatus.label)
                Button("Sync now") { Task { await app.syncNow() } }
                    .disabled(app.syncStatus == .syncing)
                Button("Sign out") { confirmingSignOut = true }
                Button("Delete account", role: .destructive) { confirmingDelete = true }
            } else {
                SignInWithAppleButton(.signIn, onRequest: { prepare($0) }, onCompletion: { complete($0) })
                    .signInWithAppleButtonStyle(.black)
                    .frame(height: 48)
                    .listRowInsets(EdgeInsets())
                    .disabled(working)
            }
        } header: {
            Text("Account")
        } footer: {
            if app.canSync && app.session == nil {
                Text("Optional. Sign in to back up your habits and sync them across your devices.")
            }
        }
        .confirmationDialog("Sign out?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out") { Task { await app.signOut() } }
        } message: {
            Text("Your habits stay on this iPhone. They sync again when you sign back in.")
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                Task {
                    do { try await app.deleteAccount() } catch { errorMessage = "Couldn't delete the account. Try again." }
                }
            }
        } message: {
            Text("This removes your account and every habit stored on the server. Habits on this iPhone stay until you delete them.")
        }
    }

    private var demoSection: some View {
        Section {
            Toggle("Simulate Tend Pro", isOn: Binding(get: { app.plan == .pro }, set: { app.setDemoPlan($0 ? .pro : .free) }))
                .accessibilityIdentifier("simulate-pro")
            Button("Reset sample data", role: .destructive) { Task { await app.resetDemoData() } }
        } header: {
            Text("Demo mode")
        } footer: {
            Text("Sample habits, sample Apple Health data and a simulated App Store. Nothing is charged.")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
            Link("Privacy", destination: URL(string: "https://github.com/mubarizarshad6/swiftui-healthkit-habit-tracker/blob/main/PRIVACY.md")!)
            Link("Source code", destination: URL(string: "https://github.com/mubarizarshad6/swiftui-healthkit-habit-tracker")!)
        }
    }

    // MARK: Sign in with Apple

    private func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let raw = Nonce.make()
        nonce = raw
        request.requestedScopes = [.email]
        request.nonce = Nonce.sha256(raw)
    }

    private func complete(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = "Sign in with Apple didn't finish. Try again."
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8),
                  let nonce
            else {
                errorMessage = "Apple didn't return a sign-in token. Try again."
                return
            }
            working = true
            Task {
                defer { working = false }
                do {
                    try await app.signInWithApple(idToken: token, nonce: nonce)
                } catch {
                    errorMessage = "Couldn't sign in. Check your connection and try again."
                }
            }
        }
    }
}

/// A random nonce for Sign in with Apple. Apple gets its SHA-256; the server gets the raw value and
/// checks they match, so an intercepted identity token cannot be replayed.
enum Nonce {
    static func make(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        precondition(status == errSecSuccess, "Unable to generate a secure nonce")
        return String(bytes.map { charset[Int($0) % charset.count] })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
