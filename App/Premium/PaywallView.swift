import SwiftUI
import StoreKit

struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID = AppConfig.yearlyProductID
    @State private var error: String?
    @State private var appeared = false
    /// Only show a free trial to people Apple says are eligible for it (Guideline 3.1.2).
    @State private var trialEligible = false

    private let features = [
        "Content Protection",
        "Multiple accountability partners",
        "Advanced schedules",
        "Strict Lockouts & Strict Protection",
        "Website blocking",
        "Detailed analytics",
        "Focus & Sleep Mode",
        "Custom challenges",
    ]

    var body: some View {
        ZStack {
            LockedBackground()
            ScrollView {
                VStack(spacing: 26) {
                    hero
                    featureList
                    plans
                    if let error { Text(error).font(LType.footnote).foregroundStyle(Theme.redline) }
                    cta
                    legal
                }
                .padding(.horizontal, 28)
                .padding(.top, 60)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)

            VStack {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(Theme.surface, in: Circle())
                    }
                    .accessibilityLabel("Close")
                }
                Spacer()
            }
            .padding(16)
        }
        .task { await model.store.loadProducts() }
        .task(id: "\(selectedID)-\(model.store.products.count)") {
            let product = model.store.products.first { $0.id == selectedID }
            trialEligible = await product?.subscription?.isEligibleForIntroOffer ?? false
        }
        .onAppear { withAnimation(Motion.reveal) { appeared = true } }
        .onChange(of: model.isPremium) { _, premium in if premium { dismiss() } }
    }

    private var hero: some View {
        VStack(spacing: 14) {
            Image(systemName: "crown")
                .font(.system(size: 40, weight: ThemeIdentity.isWomen ? .ultraLight : .regular))
                .foregroundStyle(Theme.accentIcon)
            Wordmark(size: 24)
            Text("Premium")
                .font(LType.title(24))
                .foregroundStyle(Theme.accentIcon)
                .padding(.top, -6)
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 10)
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(features.enumerated()), id: \.offset) { i, f in
                HStack(spacing: 14) {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.accentIcon)
                    Text(f).font(.system(size: 16)).foregroundStyle(Theme.textPrimary)
                }
                .opacity(appeared ? 1 : 0)
                .offset(x: appeared ? 0 : -10)
                .animation(Motion.smooth.delay(0.035 * Double(i)), value: appeared)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    private var plans: some View {
        HStack(spacing: 10) {
            if let monthly = model.store.monthly { planPill(monthly, title: "Monthly", badge: nil) }
            if let yearly = model.store.yearly {
                planPill(yearly, title: "Yearly", badge: model.store.yearlySavingsPercent.map { "Save \($0)%" })
            }
            if model.store.products.isEmpty { ProgressView().frame(height: 64) }
        }
    }

    private func planPill(_ product: Product, title: String, badge: String?) -> some View {
        let selected = selectedID == product.id
        return Button {
            withAnimation(Motion.snappy) { selectedID = product.id }
        } label: {
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    if let badge {
                        Text(badge).font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.accent, in: Capsule())
                    }
                }
                Text(product.displayPrice).font(.system(size: 18, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity).frame(height: 66)
            .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(selected ? Theme.accent : Theme.stroke, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var cta: some View {
        VStack(spacing: 14) {
            AsyncButton {
                guard let product = model.store.products.first(where: { $0.id == selectedID }) else { return }
                do {
                    let outcome = try await model.store.purchase(product, appAccountToken: model.profile?.appAccountToken)
                    switch outcome {
                    case .purchased: model.show("Welcome to LOCKED Premium.", .success)
                    case .pending: model.show("Purchase pending approval.", .info)
                    case .cancelled: break
                    }
                } catch {
                    self.error = error.localizedDescription
                }
            } label: {
                Text(trialCTA ?? "Upgrade to Premium")
            }
            .disabled(model.store.products.isEmpty)

            if let terms = billingTerms {
                Text(terms)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            if let m = model.store.monthly, let y = model.store.yearly {
                HStack(spacing: 10) {
                    Text("\(m.displayPrice) / month").fontWeight(.semibold)
                    Text("or").foregroundStyle(Theme.textSecondary)
                    Text("\(y.displayPrice) / year").fontWeight(.semibold)
                }
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
            }

            Button("Restore purchases") {
                Task {
                    do { try await model.restorePurchases() } catch { self.error = error.localizedDescription }
                }
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.textSecondary)
        }
    }

    private var legal: some View {
        VStack(spacing: 8) {
            Text("Subscriptions renew automatically at the price shown unless cancelled at least 24 hours before the end of the current period. Manage or cancel anytime in your App Store account settings.")
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Link("Terms of Use", destination: AppConfig.termsURL)
                Link("Privacy Policy", destination: AppConfig.privacyURL)
            }
            .foregroundStyle(Theme.textSecondary)
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.textTertiary)
    }

    private var selectedProduct: Product? { model.store.products.first { $0.id == selectedID } }

    private var freeTrial: Product.SubscriptionOffer? {
        guard trialEligible, let offer = selectedProduct?.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        return offer
    }

    private var trialCTA: String? {
        guard let offer = freeTrial else { return nil }
        return "Start \(offer.period.value)-\(unitName(offer.period.unit)) free trial"
    }

    /// Exactly what will be charged, shown right under the button.
    private var billingTerms: String? {
        guard let p = selectedProduct, let period = p.subscription?.subscriptionPeriod else { return nil }
        let per = period.value == 1 ? unitName(period.unit) : "\(period.value) \(unitName(period.unit))s"
        if let offer = freeTrial {
            let length = offer.period.value == 1 ? "1 \(unitName(offer.period.unit))" : "\(offer.period.value) \(unitName(offer.period.unit))s"
            return "Free for \(length), then \(p.displayPrice) per \(per). Auto-renews until cancelled. Cancel anytime in Settings."
        }
        return "\(p.displayPrice) per \(per). Auto-renews until cancelled. Cancel anytime in Settings."
    }

    private func unitName(_ unit: Product.SubscriptionPeriod.Unit) -> String {
        switch unit {
        case .day: return "day"
        case .week: return "week"
        case .month: return "month"
        case .year: return "year"
        @unknown default: return "day"
        }
    }
}
