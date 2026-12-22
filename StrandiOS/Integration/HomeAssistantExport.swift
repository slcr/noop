#if os(iOS)
import Foundation
import Security
import WhoopStore

/// User-owned, one-way publisher for the latest NOOP daily metrics, sleep stages, live HR, and strap
/// battery to Home Assistant. The long-lived Home Assistant token stays in iOS Keychain
/// (`AfterFirstUnlockThisDeviceOnly` so background syncs work while locked). Calls happen only after
/// an explicit manual export or while the user's default-off automatic-export switch is enabled.
enum HomeAssistantExport {
    static let enabledKey = "noop.homeAssistantExportEnabled"
    static let endpointKey = "noop.homeAssistantBaseURL"
    static let entityPrefixKey = "noop.homeAssistantEntityPrefix"
    static let lastExportTsKey = "noop.homeAssistantLastExportTs"
    static let lastExportStatusKey = "noop.homeAssistantLastExportStatus"
    private static let keychainService = "ca.zenastra.noop.home-assistant"
    private static let keychainAccount = "long-lived-access-token"

    /// Single-flight guard for automatic background/foreground exports so overlapping triggers
    /// (BLE offload + refreshSeq + BGAppRefresh) coalesce rather than stampeding Home Assistant.
    @MainActor private static var inFlight = false
    @MainActor private static var lastAttemptAt: Date?

    struct ResultSummary {
        let entitiesUpdated: Int
        let day: String?
    }

    enum ExportError: LocalizedError {
        case invalidURL
        case missingConfiguration
        case missingDailyData
        case response(Int)
        case invalidResponse
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidURL: return String(localized: "Enter a valid Home Assistant URL using http or https.")
            case .missingConfiguration: return String(localized: "Save the Home Assistant URL and access token first.")
            case .missingDailyData: return String(localized: "NOOP has no strap data to send yet. Sync your WHOOP strap first.")
            case .response(let code): return String(localized: "Home Assistant returned HTTP \(code). Check the URL and token.")
            case .invalidResponse: return String(localized: "Home Assistant returned an unexpected response.")
            case .keychain(let status): return String(localized: "iOS Keychain could not save the access token (\(status)).")
            }
        }
    }

    static var isAutoExportConfigured: Bool {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: enabledKey) else { return false }
        let endpoint = defaults.string(forKey: endpointKey) ?? ""
        return isValidBaseURL(endpoint) && hasToken()
    }

    static var configuredPrefix: String {
        HomeAssistantPayload.sanitizePrefix(UserDefaults.standard.string(forKey: entityPrefixKey) ?? "")
    }

    static var lastExportDate: Date? {
        let ts = UserDefaults.standard.double(forKey: lastExportTsKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    static var lastExportStatus: String? {
        UserDefaults.standard.string(forKey: lastExportStatusKey)
    }

    static func saveToken(_ token: String) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ExportError.missingConfiguration }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        let value: [String: Any] = [
            kSecValueData as String: Data(trimmed.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(base as CFDictionary, value as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var item = base
            value.forEach { item[$0.key] = $0.value }
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw ExportError.keychain(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw ExportError.keychain(updateStatus)
        }
    }

    static func hasToken() -> Bool { token() != nil }
    static func isValidBaseURL(_ baseURL: String) -> Bool { HomeAssistantAPIClient.isValidBaseURL(baseURL) }

    static func clearToken() {
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ] as CFDictionary)
    }

    static func testConnection(baseURL: String) async throws {
        guard let token = token() else { throw ExportError.missingConfiguration }
        let client = HomeAssistantAPIClient(baseURL: baseURL, token: token)
        do { try await client.testConnection() }
        catch HomeAssistantAPIClient.APIError.invalidURL { throw ExportError.invalidURL }
        catch { throw error }
    }

    /// Background-safe automatic export entry point. Safe to call from BLE offload completion,
    /// deferred re-score, 30-min cadence ticks, BGAppRefreshTask, and foreground refreshes.
    /// Returns true on success (or when auto-export is disabled/throttled as a no-op).
    @MainActor
    @discardableResult
    static func exportIfAutoEnabled(
        repository: Repository,
        strapModel: String? = nil,
        reason: String,
        force: Bool = false,
        minInterval: TimeInterval = 60,
        log: ((String) -> Void)? = nil
    ) async -> Bool {
        guard isAutoExportConfigured else { return true }
        guard !inFlight else { return true }
        let now = Date()
        if !force, let last = lastAttemptAt, now.timeIntervalSince(last) < minInterval {
            return true
        }
        let endpoint = UserDefaults.standard.string(forKey: endpointKey) ?? ""
        inFlight = true
        lastAttemptAt = now
        defer { inFlight = false }
        do {
            let result = try await exportLatest(repository: repository, baseURL: endpoint,
                                                entityPrefix: configuredPrefix, strapModel: strapModel)
            let stamp = Date()
            UserDefaults.standard.set(stamp.timeIntervalSince1970, forKey: lastExportTsKey)
            UserDefaults.standard.set(String(localized: "Updated \(result.entitiesUpdated) entities (\(reason))"),
                                      forKey: lastExportStatusKey)
            log?("Home Assistant: pushed \(result.entitiesUpdated) sensors (\(reason), day=\(result.day ?? "live"))")
            return true
        } catch ExportError.missingDailyData {
            return true
        } catch {
            UserDefaults.standard.set(String(localized: "Failed (\(reason)): \(error.localizedDescription)"),
                                      forKey: lastExportStatusKey)
            log?("Home Assistant: export failed (\(reason)) — \(error.localizedDescription)")
            return false
        }
    }

    @MainActor
    static func exportLatest(
        repository: Repository,
        baseURL: String,
        entityPrefix: String? = nil,
        strapModel: String? = nil
    ) async throws -> ResultSummary {
        guard let token = token() else { throw ExportError.missingConfiguration }
        guard HomeAssistantAPIClient.isValidBaseURL(baseURL) else { throw ExportError.invalidURL }

        // On a cold background wake (BGAppRefreshTask), Repository may not have loaded its in-memory
        // caches from SQLite yet. Refresh once so daily metrics and sleeps are populated before export.
        if repository.days.isEmpty {
            await repository.refresh()
        }
        let day = repository.days.last
        let sleepSessions = await mainNightSessions(for: day, in: repository)

        let battery = await repository.latestBattery()
        let now = Int(Date().timeIntervalSince1970)
        let recentHR = await repository.hrSamples(deviceIds: repository.importedReadIds,
                                                   from: now - 600, to: now, limit: 100).last
        guard day != nil || recentHR != nil || battery != nil else {
            throw ExportError.missingDailyData
        }

        let resolvedPrefix = HomeAssistantPayload.sanitizePrefix(entityPrefix ?? configuredPrefix)
        let entities = HomeAssistantPayload.states(
            day: day,
            latestSleepSessions: sleepSessions,
            recentHeartRate: recentHR?.bpm,
            batterySoc: battery?.soc,
            charging: battery?.charging,
            entityPrefix: resolvedPrefix,
            strapModel: strapModel
        )
        guard !entities.isEmpty else { throw ExportError.missingDailyData }

        let client = HomeAssistantAPIClient(baseURL: baseURL, token: token)
        for entity in entities {
            do { try await client.setState(entity) }
            catch HomeAssistantAPIClient.APIError.invalidURL { throw ExportError.invalidURL }
            catch { throw error }
        }
        let stamp = Date()
        UserDefaults.standard.set(stamp.timeIntervalSince1970, forKey: lastExportTsKey)
        return ResultSummary(entitiesUpdated: entities.count, day: day?.day)
    }

    /// Resolves the main-night sleep block(s) for `day` (bridged across short mid-night wake gaps,
    /// excluding daytime naps) using the same `SleepView.mainNightGroup` selector the Sleep and
    /// Today screens use. Falls back to the most recent day with stored sleep sessions if `day`
    /// has no sessions on its local calendar day yet.
    @MainActor
    private static func mainNightSessions(
        for day: DailyMetric?,
        in repository: Repository
    ) async -> [CachedSleepSession] {
        let validSleeps = repository.sleeps.filter { $0.endTs > $0.effectiveStartTs }
        guard !validSleeps.isEmpty else { return [] }

        let targetDayKey: String
        if let dayKey = day?.day,
           validSleeps.contains(where: { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.endTs))) == dayKey }) {
            targetDayKey = dayKey
        } else if let latest = validSleeps.max(by: { $0.endTs < $1.endTs }) {
            targetDayKey = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(latest.endTs)))
        } else {
            return []
        }

        let dayBlocks = validSleeps.filter {
            Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.endTs))) == targetDayKey
        }
        guard dayBlocks.count > 1 else { return dayBlocks }

        let habitualMidsleepSec = await repository.habitualMidsleepSec()
        let group = SleepView.mainNightGroup(dayBlocks, habitualMidsleepSec: habitualMidsleepSec)
        return group.isEmpty ? dayBlocks : group
    }

    private static func token() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
#endif
