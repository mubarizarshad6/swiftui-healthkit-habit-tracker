import AppCore
import DesignSystem
import Domain
import Observation
import Purchases
import SwiftUI

@MainActor
@Observable
public final class PaywallModel {
    let app: AppModel
    let reason: PaywallReason
    public private(set) var products: [ProductInfo] = []
    public var selectedID: String?
    public private(set) var isWorking = false
    public private(set) var isLoading = true
    public var errorMessage: String?
    public private(set) var notice: String?

    public init(app: AppModel, reason: PaywallReason) {
        self.app = app
        self.reason = reason
    }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            products = try await app.environment.purchases.products()
            selectedID = selectedID ?? products.first?.id
        } catch {
            errorMessage = "Couldn't reach the App Store. Check your connection and try again."
        }
    }

    /// Returns true when the paywall can close.
    public func purchase() async -> Bool {
        guard let selectedID else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            switch try await app.environment.purchases.purchase(selectedID) {
            case .purchased:
                return true
            case .pending:
                notice = "Waiting for approval. Pro unlocks as soon as it's approved."
                return false
            case .cancelled:
                return false
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "The purchase didn't go through. You weren't charged."
            return false
        }
    }

    public func restore() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await app.environment.purchases.restore()
            notice = await app.environment.purchases.currentPlan() == .pro ? "Pro restored." : "No active subscription was found for this Apple ID."
        } catch {
            errorMessage = "Couldn't restore purchases. Try again later."
        }
    }
}

public struct PaywallView: View {
    @State private var model: PaywallModel
    @Environment(\.dismiss) private var dismiss

    public init(app: AppModel, reason: PaywallReason) {
        _model = State(initialValue: PaywallModel(app: app, reason: reason))
    }

    private let features: [(symbol: String, title: String, detail: String)] = [
        ("infinity", "Unlimited habits", "The free plan covers three."),
        ("chart.xyaxis.line", "A year of insights", "90-day and yearly trends, not just the last month."),
    ]

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tend Pro")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.ink)
                        Text(model.reason.message)
                            .font(Typography.body)
                            .foregroundStyle(Palette.secondaryInk)
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(features, id: \.title) { feature in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: feature.symbol)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(Palette.accent)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(feature.title).font(Typography.headline).foregroundStyle(Palette.ink)
                                    Text(feature.detail).font(Typography.caption).foregroundStyle(Palette.secondaryInk)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .card(padding: 18)

                    Text("Apple Health goals, reminders, sync and the widget stay free.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.secondaryInk)

                    if model.isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(model.products) { product in
                                ProductOption(product: product, isSelected: model.selectedID == product.id) {
                                    model.selectedID = product.id
                                }
                            }
                        }
                    }

                    if let notice = model.notice {
                        Text(notice).font(Typography.caption).foregroundStyle(Palette.secondaryInk)
                    }
                }
                .padding(20)
            }
            .background(Palette.background)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button {
                        Task { if await model.purchase() { dismiss() } }
                    } label: {
                        if model.isWorking {
                            ProgressView().tint(.white)
                        } else {
                            Text(callToAction)
                        }
                    }
                    .buttonStyle(.primary)
                    .disabled(model.selectedID == nil || model.isWorking)
                    .accessibilityIdentifier("purchase")

                    HStack(spacing: 18) {
                        Button("Restore purchases") { Task { await model.restore() } }
                        Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                        Link("Privacy", destination: URL(string: "https://github.com/mubarizarshad6/swiftui-healthkit-habit-tracker/blob/main/PRIVACY.md")!)
                    }
                    .font(Typography.caption)
                    .tint(Palette.secondaryInk)
                    Text("Renews automatically until cancelled in Settings. Cancel at least 24 hours before renewal.")
                        .font(.caption2)
                        .foregroundStyle(Palette.tertiaryInk)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
            }
            .task { await model.load() }
            .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
    }

    private var callToAction: String {
        let selected = model.products.first { $0.id == model.selectedID }
        if let intro = selected?.introOffer { return "Start \(intro)" }
        return "Continue"
    }
}

struct ProductOption: View {
    var product: ProductInfo
    var isSelected: Bool
    var select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Palette.accent : Palette.tertiaryInk)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(product.title).font(Typography.headline).foregroundStyle(Palette.ink)
                        if let intro = product.introOffer {
                            Text(intro)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .foregroundStyle(Palette.accent)
                                .background(Palette.accent.opacity(0.12), in: Capsule())
                        }
                    }
                    if let equivalent = product.monthlyEquivalent {
                        Text(equivalent).font(Typography.caption).foregroundStyle(Palette.secondaryInk)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(product.price).font(Typography.smallNumber).foregroundStyle(Palette.ink)
                    Text("per \(product.period)").font(.caption2).foregroundStyle(Palette.secondaryInk)
                }
            }
            .padding(16)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(isSelected ? Palette.accent : Palette.hairline, lineWidth: isSelected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
