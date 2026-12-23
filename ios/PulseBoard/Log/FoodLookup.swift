import Foundation
import PulseCore
import PulseKit

enum FoodLookupError: LocalizedError {
    case offline, busy, unavailable

    var errorDescription: String? {
        switch self {
        case .offline: return "You're offline. Connect to look up food, or type it in yourself."
        case .busy: return "The food database is limiting lookups right now. Try again later, or type it in yourself."
        case .unavailable: return "The food database didn't answer. Try again, or type it in yourself."
        }
    }
}

/// Looks up nutrition in USDA FoodData Central and Open Food Facts. Only the
/// food's name or barcode is sent, and only when the user asks for it.
struct FoodLookup: Sendable {
    static let shared = FoodLookup()

    /// No cookies, cache or identifiers kept between lookups.
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.httpCookieStorage = nil
        // Open Food Facts asks apps to say who they are.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        c.httpAdditionalHeaders = ["User-Agent": "\(PulseKitConfig.appName)/\(version)"]
        return URLSession(configuration: c)
    }()

    private var usdaKey: String {
        let k = Bundle.main.object(forInfoDictionaryKey: "PBFoodDataKey") as? String ?? ""
        return k.isEmpty ? "DEMO_KEY" : k
    }

    struct Results: Sendable {
        var matches: [FoodMatch] = []
        /// Set when only one database answered, so nothing could be confirmed.
        var note: String?
    }

    /// Asks both databases at once and compares their answers.
    func search(_ text: String) async throws -> Results {
        let q = FoodQuery(text)
        guard !q.terms.isEmpty else { return Results() }
        async let us = usda(q.terms)
        async let world = worldwide(q.terms)
        let (a, b) = await (us, world)
        if let e = a.error, b.error != nil { throw e }
        var out = Results(matches: q.combine(usda: a.foods, openFoodFacts: b.foods))
        if a.error != nil { out.note = "USDA didn't answer, so these are from Open Food Facts only." }
        if b.error != nil { out.note = "Open Food Facts didn't answer, so these are from USDA only." }
        return out
    }

    /// Answers kept while the app is open, so changing only the amount doesn't
    /// use up another lookup.
    private actor Cache {
        private var kept: [String: [FoodItem]] = [:]
        func get(_ k: String) -> [FoodItem]? { kept[k] }
        func set(_ k: String, _ v: [FoodItem]) {
            if kept.count >= 60 { kept.removeAll() }
            kept[k] = v
        }
    }
    private static let cache = Cache()

    /// Whole and packaged foods. `error` is set only when both lookups failed.
    private func usda(_ terms: String) async -> (foods: [FoodItem], error: Error?) {
        if let hit = await Self.cache.get("usda " + terms) { return (hit, nil) }
        async let whole = result { try USDAFoods.decode(try await load(USDAFoods.searchURL(terms, branded: false, key: usdaKey, limit: 20))) }
        async let packaged = result { try USDAFoods.decode(try await load(USDAFoods.searchURL(terms, branded: true, key: usdaKey))) }
        let answers = await [whole, packaged]
        let foods = answers.flatMap { (try? $0.get()) ?? [] }
        let errors = answers.compactMap { a -> Error? in if case .failure(let e) = a { return e } else { return nil } }
        if errors.isEmpty { await Self.cache.set("usda " + terms, foods) }
        return (foods, errors.count == answers.count ? errors.first : nil)
    }

    private func worldwide(_ terms: String) async -> (foods: [FoodItem], error: Error?) {
        if let hit = await Self.cache.get("off " + terms) { return (hit, nil) }
        switch await result({ try OpenFoodFacts.decodeSearch(try await load(OpenFoodFacts.searchURL(terms))) }) {
        case .success(let foods):
            await Self.cache.set("off " + terms, foods)
            return (foods, nil)
        case .failure(let e): return ([], e)
        }
    }

    /// Nil when neither database has the product.
    func product(barcode: String) async throws -> FoodItem? {
        var problem: Error?
        do {
            if let f = try OpenFoodFacts.decodeProduct(try await load(OpenFoodFacts.productURL(barcode), notFoundIsEmpty: true)), f.isPlausible { return f }
        } catch { problem = error }
        do {
            // US labels are listed under their 12-digit number.
            let code = barcode.count == 13 && barcode.hasPrefix("0") ? String(barcode.dropFirst()) : barcode
            let foods = try USDAFoods.decode(try await load(USDAFoods.searchURL(code, branded: true, key: usdaKey, limit: 10)))
            if let f = foods.first(where: { Barcode.same($0.barcode ?? "", barcode) && $0.isPlausible }) { return f }
        } catch { problem = problem ?? error }
        if let problem { throw problem }
        return nil
    }

    private func result(_ work: () async throws -> [FoodItem]) async -> Result<[FoodItem], Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private func load(_ url: URL?, notFoundIsEmpty: Bool = false) async throws -> Data {
        guard let url else { throw FoodLookupError.unavailable }
        do {
            let (data, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404, notFoundIsEmpty { return Data("{}".utf8) }
            if status == 429 { throw FoodLookupError.busy }
            guard (200..<300).contains(status) else { throw FoodLookupError.unavailable }
            return data
        } catch let e as URLError {
            throw [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(e.code) ? FoodLookupError.offline : FoodLookupError.unavailable
        }
    }
}
