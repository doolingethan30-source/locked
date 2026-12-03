import Foundation
import StoreKit
import Observation

/// StoreKit 2 subscriptions: LOCKED Premium monthly / yearly.
@Observable
@MainActor
final class StoreManager {
    private(set) var products: [Product] = []
    private(set) var hasEntitlement = false
    private(set) var activeProductID: String?
    private(set) var latestSignedTransaction: String?
    var isPurchasing = false

    /// Called after any entitlement change with the latest signed transaction (for server sync).
    var onEntitlementChange: ((Bool, String?) -> Void)?

    private var updates: Task<Void, Never>?
    private let productIDs = [AppConfig.monthlyProductID, AppConfig.yearlyProductID]

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case let .verified(tx) = result { await tx.finish() }
                await self?.refreshEntitlements()
            }
        }
    }

    var monthly: Product? { products.first { $0.id == AppConfig.monthlyProductID } }
    var yearly: Product? { products.first { $0.id == AppConfig.yearlyProductID } }

    /// Yearly saving vs 12 × monthly, e.g. 28.
    var yearlySavingsPercent: Int? {
        guard let m = monthly, let y = yearly else { return nil }
        let annualised = m.price * 12
        guard annualised > 0 else { return nil }
        let saving = (annualised - y.price) / annualised * 100
        return Int(NSDecimalNumber(decimal: saving).doubleValue.rounded(.down))
    }

    func loadProducts() async {
        guard products.isEmpty else { return }
        do {
            products = try await Product.products(for: productIDs).sorted { $0.price < $1.price }
        } catch {
            print("LOCKED: product load failed \(error)")
        }
    }

    func refreshEntitlements() async {
        var active = false
        var productID: String?
        var jws: String?
        for await result in Transaction.currentEntitlements {
            guard case let .verified(tx) = result,
                  productIDs.contains(tx.productID),
                  tx.revocationDate == nil else { continue }
            if let exp = tx.expirationDate, exp < .now { continue }
            active = true
            productID = tx.productID
            jws = result.jwsRepresentation
        }
        let changed = active != hasEntitlement || jws != latestSignedTransaction
        hasEntitlement = active
        activeProductID = productID
        latestSignedTransaction = jws
        if changed { onEntitlementChange?(active, jws) }
    }

    enum PurchaseOutcome { case purchased, pending, cancelled }

    func purchase(_ product: Product, appAccountToken: UUID?) async throws -> PurchaseOutcome {
        isPurchasing = true
        defer { isPurchasing = false }
        var options: Set<Product.PurchaseOption> = []
        if let appAccountToken { options.insert(.appAccountToken(appAccountToken)) }

        let result = try await product.purchase(options: options)
        switch result {
        case let .success(verification):
            guard case let .verified(tx) = verification else { throw StoreError.unverified }
            await tx.finish()
            await refreshEntitlements()
            return .purchased
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    /// Re-reads entitlements even if Apple's sync sheet fails or is cancelled, so an
    /// existing subscription is still sent to the server. Only throws when nothing was found.
    func restore() async throws {
        var syncError: Error?
        do { try await AppStore.sync() } catch { syncError = error }
        await refreshEntitlements()
        if let syncError, latestSignedTransaction == nil { throw syncError }
    }

    enum StoreError: LocalizedError {
        case unverified
        var errorDescription: String? { "This purchase couldn't be verified." }
    }
}
