import Foundation
import CryptoKit

/// A model a provider said the saved key can use.
struct ListedModel: Codable, Hashable {
    var id: String
    /// Shown after the name in the menu, e.g. "deprecated, retires 2027-03-01".
    var note: String?
}

/// The last successful model check for one provider.
struct SavedModelList: Codable, Hashable {
    var models: [ListedModel]
    var checkedAt: Date
    /// SHA-256 of the key that was checked, to notice a changed key. Never the key.
    var keyFingerprint: String
}

enum ModelCatalogError: Error, Equatable {
    case badKey
    case notAllowed
    case rateLimited
    case providerDown(Int)
    case http(Int)
    case offline
    case badResponse

    func message(provider: String) -> String {
        switch self {
        case .badKey: return "\(provider) didn't accept this key."
        case .notAllowed: return "This key isn't allowed to list \(provider)'s models."
        case .rateLimited: return "\(provider) is rate limiting requests. Try again in a minute."
        case .providerDown(let status): return "\(provider) is having trouble (HTTP \(status)). Try again later."
        case .http(let status): return "\(provider) returned an error (HTTP \(status))."
        case .offline: return "Couldn't reach \(provider). Check your connection and try again."
        case .badResponse: return "\(provider) sent an unexpected response."
        }
    }

    static func from(status: Int, body: Data) -> ModelCatalogError {
        switch status {
        case 401: return .badKey
        case 403: return .notAllowed
        case 429: return .rateLimited
        case 500...: return .providerDown(status)
        case 400:
            // Gemini reports a wrong key as a 400.
            let text = String(data: body, encoding: .utf8) ?? ""
            return text.contains("API_KEY_INVALID") || text.contains("API key not valid") ? .badKey : .http(400)
        default: return .http(status)
        }
    }
}

/// Parsing, filtering and merging of model lists. Pure, so `ModelCatalogSelfChecks`
/// can exercise it without a network.
enum ModelCatalog {
    struct Page: Equatable {
        var models: [ListedModel]
        /// Cursor for the next page, nil on the last one.
        var next: String?
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ModelCatalogError.badResponse
        }
        return json
    }

    static func parseAnthropic(_ data: Data) throws -> Page {
        let json = try object(data)
        guard let entries = json["data"] as? [[String: Any]] else { throw ModelCatalogError.badResponse }
        let models = entries.compactMap { entry -> ListedModel? in
            guard let id = entry["id"] as? String, !id.isEmpty else { return nil }
            let lifecycle = entry["lifecycle"] as? String
            guard lifecycle != "retired" else { return nil }
            var note: String?
            if lifecycle == "deprecated" {
                note = "deprecated"
                if let retires = entry["retires_at"] as? String, retires.count >= 10 {
                    note = "deprecated, retires \(retires.prefix(10))"
                }
            }
            return ListedModel(id: id, note: note)
        }
        var next: String?
        if json["has_more"] as? Bool == true {
            guard let last = json["last_id"] as? String else { throw ModelCatalogError.badResponse }
            next = last
        }
        return Page(models: models, next: next)
    }

    static func parseDeepSeek(_ data: Data) throws -> Page {
        let json = try object(data)
        guard let entries = json["data"] as? [[String: Any]] else { throw ModelCatalogError.badResponse }
        let models = entries.compactMap { entry -> ListedModel? in
            guard let id = entry["id"] as? String, !id.isEmpty else { return nil }
            if let output = entry["output_modalities"] as? [String], !output.contains("text") { return nil }
            return ListedModel(id: id)
        }
        return Page(models: models, next: nil)
    }

    /// Gemini's list has no "writes text" field, so specialist models are left
    /// out by whole words in the name. Unfamiliar names stay in: a new model
    /// wrongly hidden would defeat the point of checking.
    private static let geminiSpecialistWords: Set<String> = [
        "image", "tts", "audio", "live", "transcribe", "embedding", "robotics",
        "omni", "decision", "nano", "banana", "computer", "research",
    ]

    static func isGeminiTextModel(_ id: String) -> Bool {
        id.hasPrefix("gemini-")
            && geminiSpecialistWords.isDisjoint(with: id.split(separator: "-").map(String.init))
    }

    static func parseGemini(_ data: Data) throws -> Page {
        let json = try object(data)
        guard let entries = json["models"] as? [[String: Any]] else { throw ModelCatalogError.badResponse }
        let models = entries.compactMap { entry -> ListedModel? in
            guard let name = entry["name"] as? String,
                  let methods = entry["supportedGenerationMethods"] as? [String],
                  methods.contains("generateContent") else { return nil }
            let id = name.hasPrefix("models/") ? String(name.dropFirst("models/".count)) : name
            return isGeminiTextModel(id) ? ListedModel(id: id) : nil
        }
        let token = json["nextPageToken"] as? String
        return Page(models: models, next: (token?.isEmpty ?? true) ? nil : token)
    }

    /// `claude-haiku-4-5-20251001` and `claude-haiku-4-5` are the same model.
    static func canonical(_ id: String) -> String {
        guard id.hasPrefix("claude-") else { return id }
        return id.replacingOccurrences(of: #"-\d{8}$"#, with: "", options: .regularExpression)
    }

    static func lists(_ models: [ListedModel], _ id: String) -> Bool {
        models.contains { $0.id == id || canonical($0.id) == id }
    }

    /// What the dropdown offers: the checked list (or the built-in one), always
    /// including the selected model so the picker can't go blank.
    static func menu(saved: [ListedModel]?, builtIn: [String], selected: String) -> [String] {
        var ids = saved?.map(\.id) ?? builtIn
        var seen = Set<String>()
        ids = ids.filter { seen.insert($0).inserted }
        guard !ids.contains(selected) else { return ids }
        if let index = ids.firstIndex(where: { canonical($0) == selected }) {
            ids[index] = selected
        } else {
            ids.append(selected)
        }
        return ids
    }

    /// A stored model name, with retired names moved to their successor unless
    /// the provider still lists them. Unknown names are kept as they are.
    static func resolve(
        _ name: String, remap: [String: String], saved: [ListedModel]?, fallback: String
    ) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        if let saved, lists(saved, trimmed) { return trimmed }
        return remap[trimmed] ?? trimmed
    }

    /// Models in `new` that `old` didn't have.
    static func added(old: [ListedModel], new: [ListedModel]) -> [String] {
        let known = Set(old.map { canonical($0.id) })
        return new.map(\.id).filter { !known.contains(canonical($0)) }
    }

    static func fingerprint(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Storage

    private static func storageKey(_ provider: String) -> String { "modelList.\(provider)" }

    static func savedList(for provider: String, defaults: UserDefaults = .standard) -> SavedModelList? {
        defaults.data(forKey: storageKey(provider))
            .flatMap { try? JSONDecoder().decode(SavedModelList.self, from: $0) }
    }

    static func save(_ list: SavedModelList, for provider: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: storageKey(provider))
        }
    }

    // MARK: - Network

    /// Every page of a provider's model list. Any failed page fails the whole
    /// check, so a half-read list is never saved. Keys go in headers, never URLs.
    static func fetch(provider: String, apiKey: String) async throws -> [ListedModel] {
        var models: [ListedModel] = []
        var cursor: String?
        for _ in 0..<20 {
            var components: URLComponents
            switch provider {
            case "Anthropic":
                components = URLComponents(string: "https://api.anthropic.com/v1/models")!
                components.queryItems = [URLQueryItem(name: "limit", value: "1000")]
                if let cursor { components.queryItems?.append(URLQueryItem(name: "after_id", value: cursor)) }
            case "DeepSeek":
                components = URLComponents(string: "https://api.deepseek.com/models")!
            default:
                components = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models")!
                components.queryItems = [URLQueryItem(name: "pageSize", value: "1000")]
                if let cursor { components.queryItems?.append(URLQueryItem(name: "pageToken", value: cursor)) }
            }
            var request = URLRequest(url: components.url!)
            request.timeoutInterval = 15
            switch provider {
            case "Anthropic":
                request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            case "DeepSeek":
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            default:
                request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            }

            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for: request)
            } catch let error as URLError where error.code != .cancelled {
                throw ModelCatalogError.offline
            }
            guard let http = response as? HTTPURLResponse else { throw ModelCatalogError.badResponse }
            guard (200..<300).contains(http.statusCode) else {
                throw ModelCatalogError.from(status: http.statusCode, body: data)
            }

            let page: Page
            switch provider {
            case "Anthropic": page = try parseAnthropic(data)
            case "DeepSeek": page = try parseDeepSeek(data)
            default: page = try parseGemini(data)
            }
            models += page.models
            guard let next = page.next else {
                guard !models.isEmpty else { throw ModelCatalogError.badResponse }
                return models
            }
            cursor = next
        }
        throw ModelCatalogError.badResponse
    }
}

/// Runs model checks and reports their progress. Shared rather than owned by the
/// Settings sheet, so a check finishes even if the sheet closes.
@MainActor
final class ModelCatalogManager: ObservableObject {
    static let shared = ModelCatalogManager()

    enum Status: Equatable {
        case idle
        case checking
        case done(String)
        case failed(String)
    }

    @Published private(set) var status: [String: Status] = [:]

    private var tasks: [String: Task<Void, Never>] = [:]
    /// Keys already tried this launch, so a failing one isn't retried every time
    /// its tab is opened.
    private var attempted: Set<String> = []

    /// A key was typed or pasted: check once it stops changing.
    func keyChanged(provider: String) {
        cancel(provider)
        status[provider] = .idle
        guard !AppSettings.storedAPIKey(for: provider).isEmpty else { return }
        start(provider, delay: 1_500_000_000)
    }

    /// The one automatic check for a key that has never been checked.
    func checkIfNeeded(provider: String) {
        let key = AppSettings.storedAPIKey(for: provider)
        guard !key.isEmpty, tasks[provider] == nil else { return }
        let fingerprint = ModelCatalog.fingerprint(key)
        guard ModelCatalog.savedList(for: provider)?.keyFingerprint != fingerprint,
              !attempted.contains(fingerprint) else { return }
        start(provider)
    }

    /// The Check for New Models button.
    func check(provider: String) {
        guard status[provider] != .checking else { return }
        cancel(provider)
        start(provider)
    }

    private func cancel(_ provider: String) {
        tasks[provider]?.cancel()
        tasks[provider] = nil
    }

    private func start(_ provider: String, delay: UInt64 = 0) {
        tasks[provider] = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            guard !Task.isCancelled else { return }
            await self?.run(provider)
        }
    }

    private func run(_ provider: String) async {
        let key = AppSettings.storedAPIKey(for: provider)
        guard !key.isEmpty else { return }
        let fingerprint = ModelCatalog.fingerprint(key)
        attempted.insert(fingerprint)
        status[provider] = .checking
        let result: Result<[ListedModel], Error>
        do {
            result = .success(try await ModelCatalog.fetch(provider: provider, apiKey: key))
        } catch {
            result = .failure(error)
        }
        // A check for a key that has since changed says nothing about this one.
        guard !Task.isCancelled, AppSettings.storedAPIKey(for: provider) == key else { return }
        tasks[provider] = nil
        switch result {
        case .success(let models):
            let previous = ModelCatalog.savedList(for: provider)
            ModelCatalog.save(
                SavedModelList(models: models, checkedAt: Date(), keyFingerprint: fingerprint),
                for: provider
            )
            status[provider] = .done(Self.summary(previous: previous, models: models))
        case .failure(let error):
            let known = error as? ModelCatalogError ?? .badResponse
            status[provider] = .failed(known.message(provider: provider))
        }
    }

    private static func summary(previous: SavedModelList?, models: [ListedModel]) -> String {
        let found = "Found \(models.count) model\(models.count == 1 ? "" : "s")"
        guard let previous else { return found }
        let added = ModelCatalog.added(old: previous.models, new: models)
        guard !added.isEmpty else { return "No new models" }
        let names = added.prefix(4).joined(separator: ", ") + (added.count > 4 ? ", …" : "")
        return "\(added.count) new model\(added.count == 1 ? "" : "s"): \(names)"
    }
}

/// In-process checks for `ModelCatalog`. Invoked by `DosaCalendarChecks` because
/// this repo has no XCTest.
public enum ModelCatalogSelfChecks {
    public static func run() -> Int {
        var failures = 0

        func expect<T: Equatable>(_ actual: T, _ expected: T, _ what: String, line: Int = #line) {
            guard actual != expected else { return }
            failures += 1
            fputs(
                "FAIL ModelCatalogSelfChecks:\(line): \(what) — expected \(String(describing: expected)), "
                    + "got \(String(describing: actual))\n",
                stderr
            )
        }
        func json(_ text: String) -> Data { Data(text.utf8) }
        func ids(_ page: ModelCatalog.Page?) -> [String] { page?.models.map(\.id) ?? [] }

        // Anthropic
        let claude = try? ModelCatalog.parseAnthropic(json("""
        {"data":[{"id":"claude-opus-5-6","lifecycle":"active"},
                 {"id":"claude-haiku-4-5-20251001"},
                 {"id":"claude-old","lifecycle":"deprecated","retires_at":"2027-03-01T00:00:00Z"},
                 {"id":"claude-gone","lifecycle":"retired"},
                 {"display_name":"no id"}],
         "has_more":true,"last_id":"claude-old"}
        """))
        expect(ids(claude), ["claude-opus-5-6", "claude-haiku-4-5-20251001", "claude-old"], "claude ids")
        expect(claude?.models.last?.note, "deprecated, retires 2027-03-01", "deprecation note")
        expect(claude?.next, "claude-old", "claude cursor")
        expect((try? ModelCatalog.parseAnthropic(json("{\"data\":[],\"has_more\":true}"))) == nil, true,
               "more pages without a cursor is malformed")
        expect((try? ModelCatalog.parseAnthropic(json("<html>"))) == nil, true, "not JSON")

        // DeepSeek
        let deepseek = try? ModelCatalog.parseDeepSeek(json("""
        {"object":"list","data":[{"id":"deepseek-flash","output_modalities":["text"]},
                                 {"id":"deepseek-v4-pro"},
                                 {"id":"deepseek-speech","output_modalities":["audio"]}]}
        """))
        expect(ids(deepseek), ["deepseek-flash", "deepseek-v4-pro"], "deepseek ids")

        // Gemini
        for id in ["gemini-3.8-flash", "gemini-4-carbon", "gemini-helium", "gemini-3.5-flash-lite",
                   "gemini-3.1-pro-preview", "gemini-flash-latest"] {
            expect(ModelCatalog.isGeminiTextModel(id), true, "keeps \(id)")
        }
        for id in ["gemini-2.5-flash-image", "gemini-3.8-flash-tts", "gemini-4-live",
                   "gemini-transcribe-1", "gemini-embedding-2", "gemini-robotics-er-2-preview",
                   "gemini-omni-1.2-flash", "gemini-decision-2", "gemini-nano-banana-3", "lyria-4"] {
            expect(ModelCatalog.isGeminiTextModel(id), false, "drops \(id)")
        }
        let gemini = try? ModelCatalog.parseGemini(json("""
        {"models":[{"name":"models/gemini-3.8-flash","supportedGenerationMethods":["generateContent"]},
                   {"name":"models/gemini-counter","supportedGenerationMethods":["countTokens"]}],
         "nextPageToken":"abc"}
        """))
        expect(ids(gemini), ["gemini-3.8-flash"], "gemini ids")
        expect(gemini?.next, "abc", "gemini cursor")

        // Errors
        expect(ModelCatalogError.from(status: 401, body: Data()), .badKey, "401")
        expect(ModelCatalogError.from(status: 400, body: json("API key not valid.")), .badKey, "gemini bad key")
        expect(ModelCatalogError.from(status: 400, body: json("other")), .http(400), "other 400")
        expect(ModelCatalogError.from(status: 403, body: Data()), .notAllowed, "403")
        expect(ModelCatalogError.from(status: 429, body: Data()), .rateLimited, "429")
        expect(ModelCatalogError.from(status: 503, body: Data()), .providerDown(503), "503")

        // Menu and stored names
        let listed = [ListedModel(id: "claude-haiku-4-5-20251001"), ListedModel(id: "claude-opus-5-6")]
        expect(ModelCatalog.menu(saved: listed, builtIn: [], selected: "claude-haiku-4-5"),
               ["claude-haiku-4-5", "claude-opus-5-6"], "alias shown once")
        expect(ModelCatalog.menu(saved: listed, builtIn: [], selected: "claude-mine"),
               ["claude-haiku-4-5-20251001", "claude-opus-5-6", "claude-mine"], "unlisted pick kept")
        expect(ModelCatalog.menu(saved: nil, builtIn: ["a", "b"], selected: "b"), ["a", "b"], "built-in list")
        let remap = ["old": "new"]
        expect(ModelCatalog.resolve("old", remap: remap, saved: nil, fallback: "d"), "new", "remapped")
        expect(ModelCatalog.resolve("old", remap: remap, saved: [ListedModel(id: "old")], fallback: "d"),
               "old", "listed name isn't remapped")
        expect(ModelCatalog.resolve("brand-new", remap: remap, saved: nil, fallback: "d"),
               "brand-new", "unknown name kept")
        expect(ModelCatalog.resolve("  ", remap: remap, saved: nil, fallback: "d"), "d", "empty")
        expect(ModelCatalog.added(old: [ListedModel(id: "claude-haiku-4-5")],
                                  new: listed), ["claude-opus-5-6"], "dated id isn't new")

        // Storage
        let suite = "dosa.selfcheck.models"
        if let defaults = UserDefaults(suiteName: suite) {
            let list = SavedModelList(models: listed, checkedAt: Date(timeIntervalSince1970: 0),
                                      keyFingerprint: ModelCatalog.fingerprint("k"))
            ModelCatalog.save(list, for: "Anthropic", defaults: defaults)
            expect(ModelCatalog.savedList(for: "Anthropic", defaults: defaults), list, "round trip")
            defaults.removePersistentDomain(forName: suite)
        }

        return failures
    }
}
