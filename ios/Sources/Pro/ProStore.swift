import Foundation
import Observation
import StoreKit

/// Whether this person has Pro. Apple keeps that with their Apple account, so the app needs no accounts of its own.
@MainActor @Observable
final class ProStore {
    /// Sunpier Lite comes without what is part of Pro and never mentions it: the install file on GitHub, which can't sell anything, and the App Store until Pro goes on sale.
    #if LITE
    static let isIncluded = false
    #elseif DEBUG
    static let isIncluded = ProcessInfo.processInfo.environment["LITE"] == nil
    #else
    static let isIncluded = true
    #endif
    /// Apple never lets these change once they were used.
    private static let foreverID = "sunpier.pro.forever"
    private static let yearlyID = "sunpier.pro.yearly"
    private static let ownedKey = "ownsPro"
    private static let lockKey = "testsPro"

    /// The launch offer, paid once. The yearly one takes over after its last day.
    private(set) var forever: Product?
    private(set) var yearly: Product?
    /// From last time until Apple answers, so that nothing looks locked for a moment.
    private(set) var isOwned = UserDefaults.standard.bool(forKey: ProStore.ownedKey)
    /// How they have it, once Apple answers.
    enum Plan: Equatable { case forever, yearly(until: Date, renews: Bool) }
    private(set) var plan: Plan?
    /// What was bought last, to refund it in a test.
    private(set) var purchase: Transaction.ID?
    /// TestFlight and simulators, where nobody pays and Apple grants every refund. Never in the App Store.
    private(set) var isTest = false
    /// Only versions from the App Store or TestFlight can sell Pro, so the others lock nothing. Tryout versions, which are never released, can turn it on in Settings.
    var isLocking: Bool {
        didSet { UserDefaults.standard.set(isLocking, forKey: Self.lockKey) }
    }
    /// The day it comes out in the App Store, set right before that version goes to Apple.
    private static let launch: DateComponents? = nil
    /// The launch offer lasts a month from that day.
    let offerEnds: Date? = {
        let calendar = Calendar(identifier: .gregorian)
        return ProStore.launch.flatMap { calendar.date(from: $0) }.flatMap { calendar.date(byAdding: .month, value: 1, to: $0) }
    }()

    /// Once the offer is over it isn't shown anymore, even if Apple still sells it for a while.
    var offered: Product? { offerEnds.map { Date.now < $0 } ?? true ? forever ?? yearly : yearly ?? forever }
    var isLocked: Bool { isLocking && !isOwned }

    /// Which Sunpier this is, for Settings and emails to support.
    var edition: String { !Self.isIncluded ? "\(appName) Lite" : isOwned ? "\(appName) Pro" : appName }

    /// What the sheet says about money. Nil until the App Store answers.
    struct Price: Equatable {
        let text: String
        let isOnce: Bool
        /// What it costs after the launch offer.
        var later: String?
    }

    var price: Price? {
        if let offered { return Price(text: offered.displayPrice, isOnce: offered.subscription == nil, later: yearly?.displayPrice) }
        #if DEBUG || TRYOUT
        // These versions can't always ask the App Store, and the sheet has to be judged with a price on it.
        return Price(text: "$1.99", isOnce: true, later: "$4.99")
        #else
        return nil
        #endif
    }

    init() {
        var locks = false
        #if DEBUG
        locks = ProcessInfo.processInfo.environment["PRO"] != nil
        #elseif STORE
        locks = true
        #elseif TRYOUT
        locks = UserDefaults.standard.bool(forKey: Self.lockKey)
        #endif
        isLocking = locks && Self.isIncluded
        // Also what was bought on another device, approved by a parent, or refunded.
        Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
        Task { if case .verified(let app)? = try? await AppTransaction.shared { isTest = app.environment != .production } }
    }

    func locks(_ look: Look) -> Bool { look.group == .film && isLocked }

    func load() async {
        let products = (try? await Product.products(for: [Self.foreverID, Self.yearlyID])) ?? []
        forever = products.first { $0.id == Self.foreverID }
        yearly = products.first { $0.id == Self.yearlyID }
    }

    /// Throws when Apple's signature on the purchase isn't right.
    func finish(_ purchase: VerificationResult<Transaction>) async throws {
        try await purchase.payloadValue.finish()
        await refresh()
    }

    func restore() async throws {
        try await AppStore.sync()
        await refresh()
    }

    private func refresh() async {
        var owns = false
        var plan: Plan?
        var purchase: Transaction.ID?
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement, [Self.foreverID, Self.yearlyID].contains(transaction.productID) else { continue }
            owns = true
            purchase = transaction.id
            if transaction.productID == Self.foreverID {
                plan = .forever
            } else if plan == nil, let until = transaction.expirationDate {
                var renews = true
                if case .verified(let renewal)? = await transaction.subscriptionStatus?.renewalInfo { renews = renewal.willAutoRenew }
                plan = .yearly(until: until, renews: renews)
            }
        }
        isOwned = owns
        self.plan = plan
        self.purchase = purchase
        UserDefaults.standard.set(owns, forKey: Self.ownedKey)
    }
}
