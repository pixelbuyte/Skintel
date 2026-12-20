import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The Vercel `/api/*` routes. Every call carries the Supabase bearer token; the server
/// validates it and applies the Pro gate (402 → `APIError.proRequired`).
public struct SkintelAPI: Sendable {
    public let config: APIConfig
    public let http: HTTPClient
    public let tokens: any TokenProvider

    public init(config: APIConfig, http: HTTPClient = HTTPClient(timeout: 45), tokens: any TokenProvider) {
        self.config = config
        self.http = http
        self.tokens = tokens
    }

    // MARK: Lookup

    public func lookupBarcode(_ upc: String) async throws -> BarcodeLookup {
        try await get(BarcodeLookup.self, "lookup", ["mode": "barcode", "upc": upc])
    }

    public func searchProducts(_ q: String) async throws -> [ProductSearchResult] {
        try await get(ProductSearchResponse.self, "lookup", ["mode": "search", "q": q]).results
    }

    public func importURL(_ url: String) async throws -> URLImport {
        struct Body: Encodable { let url: String }
        return try await post(URLImport.self, "lookup", ["mode": "url"], body: Body(url: url))
    }

    public func compare(_ request: CompareRequest) async throws -> CompareResult {
        try await post(CompareResult.self, "lookup", ["mode": "compare"], body: request)
    }

    // MARK: Scan

    public func scan(_ request: ScanAIRequest) async throws -> ScanResult {
        try await post(ScanAIResponse.self, "scan-ai", body: request).result
    }

    public func scanPhoto(imageBase64: String, mimeType: String) async throws -> PhotoScanResult {
        struct Body: Encodable { let imageBase64: String; let mimeType: String }
        return try await post(PhotoScanResponse.self, "scan-photo", body: Body(imageBase64: imageBase64, mimeType: mimeType)).result
    }

    // MARK: Journal

    public func journalEntries() async throws -> [JournalEntry] {
        try await get(JournalEntriesResponse.self, "journal").entries
    }

    public func saveJournalEntry(entryDate: String, condition: JournalCondition, notes: String?, photoURL: String?) async throws -> JournalEntry {
        struct Body: Encodable { let entryDate: String; let condition: String; let notes: String?; let photoUrl: String? }
        return try await post(JournalEntryResponse.self, "journal",
                              body: Body(entryDate: entryDate, condition: condition.rawValue, notes: notes, photoUrl: photoURL)).entry
    }

    public func deleteJournalEntry(id: String) async throws {
        try await send("DELETE", "journal", ["id": id], body: Optional<String>.none)
    }

    public func analyzeJournal() async throws -> JournalAnalysis {
        try await post(JournalAnalysisResponse.self, "journal", ["action": "analyze"], body: [String: String]()).result
    }

    // MARK: Routine / Recommend

    public func analyzeRoutine(amProductIDs: [String], pmProductIDs: [String]) async throws -> RoutineAnalysis {
        struct Body: Encodable { let amProductIds: [String]; let pmProductIds: [String] }
        return try await post(RoutineAnalysisResponse.self, "analyze-routine",
                              body: Body(amProductIds: amProductIDs, pmProductIds: pmProductIDs)).result
    }

    public func recommend(_ request: RecommendRequest) async throws -> RecommendResult {
        try await post(RecommendResponse.self, "recommend", body: request).result
    }

    // MARK: Assistant

    /// One turn of an Ask Skintel conversation, as the server expects it.
    public struct AssistantTurn: Encodable, Sendable, Equatable {
        public let role: String      // "user" or "assistant"
        public let content: String
        public init(role: String, content: String) { self.role = role; self.content = content }
    }

    /// `POST /api/assistant`. The server adds the user's shelf and skin profile; the routine
    /// is sent because it only lives on the device. `model` is a Skintel model name
    /// ("luna" or "sol"); the server maps it to a provider model and treats anything else as
    /// Luna. `face` means the person tagged their face scan: the server reads their newest stored
    /// face-scan results (text only, never photos). `goals` are their face-scan goals ("Fewer
    /// breakouts"). Both are left out of the body when unused. Throws `.proRequired` for free accounts
    /// and `.server(503, …)` while the model isn't configured.
    public func askAssistant(messages: [AssistantTurn], amRoutine: [String], pmRoutine: [String],
                             model: String = "luna", tagged: [String] = [],
                             face: Bool = false, goals: [String] = []) async throws -> AssistantReply {
        let body = AssistantBody(messages: messages, routine: AssistantBody.Routine(am: amRoutine, pm: pmRoutine),
                                 model: model, tagged: tagged, face: face ? true : nil, goals: goals.isEmpty ? nil : goals)
        return try await post(AssistantReply.self, "assistant", body: body)
    }

    /// The `/api/assistant` request body. Optionals are omitted when nil.
    struct AssistantBody: Encodable {
        struct Routine: Encodable { let am: [String]; let pm: [String] }
        let messages: [AssistantTurn]
        let routine: Routine
        let model: String
        let tagged: [String]
        let face: Bool?
        let goals: [String]?
    }

    // MARK: Face scan

    /// How long a face read may take before the request gives up. The model reads up to thirteen
    /// photos with reasoning on; the shared client's 45 s is too tight for the final read.
    public static let faceScanTimeout: TimeInterval = 60

    /// `POST /api/face-scan` (PRO-SPEC §3). The request is checked on the device first
    /// (`FaceScanRequest.validate()`, thrown as `.badRequest`), so an oversized upload never
    /// leaves the phone. The HTTP status is checked before the body is decoded: 402 throws
    /// `.proRequired`, 429 `.rateLimited`, 413 `.payloadTooLarge`. The reply is the bare
    /// `FaceScanResult`, not wrapped in `result`. A POST, so it is never retried: each call
    /// costs a model read.
    public func faceScan(_ request: FaceScanRequest) async throws -> FaceScanResult {
        if let reason = request.validate() { throw APIError.badRequest(reason) }
        let r = try await raw("POST", "face-scan", [:], body: request, timeout: Self.faceScanTimeout)
        return try JSONCoding.decode(FaceScanResult.self, from: r.data)
    }

    /// What `GET /api/face-scan` answers: the newest stored read for the cycle, or `scan: null`.
    struct FaceScanLatest: Decodable, Sendable {
        struct Scan: Decodable, Sendable {
            let result: FaceScanResult
        }
        let scan: Scan?
    }

    /// The read the server kept for this cycle, stage and day, if it finished. Used when the
    /// `faceScan` POST was cut off (timeout, dropped connection) so the paid read isn't lost.
    /// A GET: it costs no model read and is safe to repeat.
    public func latestFaceScan(cycleId: String, stage: FaceScanStage, day: Int) async throws -> FaceScanResult? {
        let query = ["cycleId": cycleId, "stage": stage.rawValue, "day": String(day)]
        return try await get(FaceScanLatest.self, "face-scan", query).scan?.result
    }

    // MARK: Account

    public func exportData() async throws -> Data {
        let r = try await raw("GET", "export-data", [:], body: Optional<String>.none)
        return r.data
    }

    public struct AccountDeletionRequirements: Decodable, Sendable {
        public let appleUserID: String?
    }

    public func accountDeletionRequirements() async throws -> AccountDeletionRequirements {
        try await get(AccountDeletionRequirements.self, "account", ["action": "deletion-requirements"])
    }

    public func deleteAccount(appleAuthorizationCode: String? = nil, appleNonce: String? = nil) async throws {
        struct Body: Encodable { let appleAuthorizationCode: String?; let appleNonce: String? }
        try await send("POST", "delete-account", [:], body: Body(appleAuthorizationCode: appleAuthorizationCode, appleNonce: appleNonce))
    }

    // MARK: Apple IAP

    public func verifyAppleTransaction(signedTransaction: String) async throws -> Subscription {
        try await post(AppleVerifyResponse.self, "apple-verify",
                       body: AppleVerifyRequest(signedTransaction: signedTransaction)).subscription
    }

    // MARK: Internals

    private func headers() async throws -> [String: String] {
        ["Authorization": "Bearer \(try await tokens.validAccessToken())"]
    }

    /// `timeout` overrides the client's for this call only. It goes through the client rather than
    /// the request because `HTTPClient.send` replaces a request timeout of exactly 60 with its own.
    private func raw(_ method: String, _ path: String, _ query: [String: String], body: (some Encodable)?,
                     timeout: TimeInterval? = nil) async throws -> HTTPClient.Response {
        let url = RequestBuilder.url(config.baseURL, path: path, query: query)
        let req = try RequestBuilder.json(url, method: method, body: body, headers: try await headers())
        var client = http
        if let timeout { client.timeout = timeout }
        let r = try await client.send(req)
        guard (200..<300).contains(r.status) else { throw mapError(status: r.status, data: r.data) }
        return r
    }

    private func get<T: Decodable>(_ type: T.Type, _ path: String, _ query: [String: String] = [:]) async throws -> T {
        try JSONCoding.decode(T.self, from: try await raw("GET", path, query, body: Optional<String>.none).data)
    }

    private func post<T: Decodable>(_ type: T.Type, _ path: String, _ query: [String: String] = [:], body: some Encodable) async throws -> T {
        try JSONCoding.decode(T.self, from: try await raw("POST", path, query, body: body).data)
    }

    private func send(_ method: String, _ path: String, _ query: [String: String], body: (some Encodable)?) async throws {
        _ = try await raw(method, path, query, body: body)
    }
}

/// What `/api/assistant` answers: the reply, plus named products the person said they use
/// that aren't on their shelf yet.
public struct AssistantReply: Decodable, Sendable, Equatable {
    public let reply: String
    public let products: [SuggestedProduct]

    enum CodingKeys: String, CodingKey { case reply, products }

    public init(reply: String, products: [SuggestedProduct] = []) {
        self.reply = reply
        self.products = products
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reply = try c.decode(String.self, forKey: .reply)
        products = (try? c.decodeIfPresent([SuggestedProduct].self, forKey: .products)) ?? []
    }
}

/// A product Ask Skintel heard the person mention, offered for the shelf.
public struct SuggestedProduct: Codable, Sendable, Hashable, Identifiable {
    public var brand: String?
    public var productName: String
    public var category: String?

    public var id: String { "\(brand ?? "")|\(productName)" }

    public init(brand: String?, productName: String, category: String?) {
        self.brand = brand; self.productName = productName; self.category = category
    }
}
