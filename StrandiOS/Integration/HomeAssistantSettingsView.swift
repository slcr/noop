#if os(iOS)
import SwiftUI
import StrandDesign

struct HomeAssistantSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var repo: Repository
    @AppStorage(HomeAssistantExport.endpointKey) private var endpoint = ""
    @AppStorage(HomeAssistantExport.enabledKey) private var automaticExport = false
    @AppStorage(HomeAssistantExport.entityPrefixKey) private var entityPrefix = HomeAssistantPayload.defaultPrefix
    @AppStorage(HomeAssistantExport.lastExportTsKey) private var lastExportTs = 0.0
    @AppStorage(HomeAssistantExport.lastExportStatusKey) private var lastExportStatus = ""
    @State private var token = ""
    @State private var hasSavedToken = HomeAssistantExport.hasToken()
    @State private var isWorking = false
    @State private var status: String?
    @State private var statusIsError = false

    private var sanitizedPrefix: String {
        HomeAssistantPayload.sanitizePrefix(entityPrefix)
    }

    var body: some View {
        ScreenScaffold(title: "Home Assistant",
                       subtitle: "Send WHOOP data from NOOP to your own Home Assistant instance.",
                       topBackground: liquidScaffoldSky()) {
            VStack(spacing: NoopMetrics.gap) {
                connectionCard
                exportCard
            }
        }
    }

    private var connectionCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(icon: "house.fill")
                        .font(StrandFont.glyph(16, weight: .semibold))
                        .foregroundStyle(NoopVisualStyle.iconCyan)
                        .frame(width: 32, height: 32)
                        .background(NoopVisualStyle.iconCyan.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                    Text("Connection")
                        .font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                }
                TextField("https://homeassistant.example.com", text: $endpoint)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .textFieldStyle(.roundedBorder)
                SecureField(hasSavedToken ? "Access token saved in Keychain" : "Long-lived access token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Entity prefix (use different prefixes per person, e.g. noop_chris / noop_laura)")
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    TextField("noop", text: $entityPrefix)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                    Text("Preview: sensor.\(sanitizedPrefix)_recovery, sensor.\(sanitizedPrefix)_heart_rate")
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: NoopMetrics.rowSpacing) {
                        NoopButton("Save connection", kind: .primary, action: saveConnection)
                            .fixedSize(horizontal: true, vertical: false)
                        NoopButton("Test connection", kind: .secondary, action: testConnection)
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(isWorking || !hasSavedToken)
                    }
                    VStack(spacing: NoopMetrics.rowSpacing) {
                        NoopButton("Save connection", kind: .primary, fullWidth: true, action: saveConnection)
                        NoopButton("Test connection", kind: .secondary, fullWidth: true, action: testConnection)
                            .disabled(isWorking || !hasSavedToken)
                    }
                }
                if hasSavedToken {
                    Button("Remove saved token", role: .destructive) {
                        HomeAssistantExport.clearToken()
                        hasSavedToken = false
                        token = ""
                        status = String(localized: "Saved token removed from this iPhone.")
                        statusIsError = false
                    }
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.statusCritical)
                }
                Text("Create a Home Assistant long-lived access token in your HA profile. The token stays in iOS Keychain (accessible after first unlock for background sync). NOOP only writes sensor states; it never reads data or commands from Home Assistant.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if let status {
                    Text(status).font(StrandFont.caption)
                        .foregroundStyle(statusIsError ? StrandPalette.statusCritical : StrandPalette.statusPositive)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var exportCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(icon: "waveform.path.ecg")
                        .font(StrandFont.glyph(16, weight: .semibold))
                        .foregroundStyle(NoopVisualStyle.iconGreen)
                        .frame(width: 32, height: 32)
                        .background(NoopVisualStyle.iconGreen.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                    Text("NOOP sensors")
                        .font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                }
                Toggle(isOn: $automaticExport) {
                    Text("Automatically push in background & after sync")
                        .font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                }
                .toggleStyle(.switch).tint(StrandPalette.accent)
                .disabled(!hasSavedToken || endpoint.isEmpty)
                .onChangeCompat(of: automaticExport) { enabled in
                    if enabled && HomeAssistantExport.isAutoExportConfigured {
                        HealthWritebackBackgroundScheduler.schedule()
                    }
                }
                Text("Publishes live heart rate, recovery, strain, sleep duration & stages (deep/REM/light/start/end), HRV (with SDNN attribute), resting HR, steps, active calories, SpO₂, respiration, skin temperature, and strap battery. Pushes automatically in the background after strap offloads, periodic refreshes, and iOS background wakes.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if lastExportTs > 0 {
                    let date = Date(timeIntervalSince1970: lastExportTs)
                    Text("Last push: \(date.formatted(date: .abbreviated, time: .shortened))\(lastExportStatus.isEmpty ? "" : " — \(lastExportStatus)")")
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !lastExportStatus.isEmpty {
                    Text(lastExportStatus)
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(action: exportNow) {
                    HStack(spacing: NoopMetrics.space2) {
                        if isWorking { ProgressView().controlSize(.small).tint(StrandPalette.onAccent) }
                        Text("Send latest data now")
                    }
                }
                .buttonStyle(NoopButtonStyle(.primary, fullWidth: true))
                .disabled(isWorking || !hasSavedToken || endpoint.isEmpty)
                Text("Home Assistant's REST state API creates entities such as sensor.\(sanitizedPrefix)_recovery with device_class and state_class metadata — zero HA YAML required.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func saveConnection() {
        do {
            guard HomeAssistantExport.isValidBaseURL(endpoint) else {
                throw HomeAssistantExport.ExportError.invalidURL
            }
            entityPrefix = HomeAssistantPayload.sanitizePrefix(entityPrefix)
            if !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try HomeAssistantExport.saveToken(token)
                token = ""
            } else if !HomeAssistantExport.hasToken() {
                throw HomeAssistantExport.ExportError.missingConfiguration
            }
            hasSavedToken = HomeAssistantExport.hasToken()
            if HomeAssistantExport.isAutoExportConfigured {
                HealthWritebackBackgroundScheduler.schedule()
            }
            status = String(localized: "Connection settings saved.")
            statusIsError = false
        } catch { show(error) }
    }

    private func testConnection() {
        isWorking = true
        Task {
            do {
                try await HomeAssistantExport.testConnection(baseURL: endpoint)
                status = String(localized: "Connected to Home Assistant. No health data was sent.")
                statusIsError = false
            } catch { show(error) }
            isWorking = false
        }
    }

    private func exportNow() {
        isWorking = true
        Task {
            do {
                let result = try await HomeAssistantExport.exportLatest(
                    repository: repo,
                    baseURL: endpoint,
                    entityPrefix: sanitizedPrefix,
                    strapModel: model.deviceRegistry?.activeDevice?.model
                )
                status = String(localized: "Updated \(result.entitiesUpdated) sensor states for \(result.day ?? String(localized: "live state")).")
                statusIsError = false
            } catch { show(error) }
            isWorking = false
        }
    }

    private func show(_ error: Error) {
        status = error.localizedDescription
        statusIsError = true
    }
}
#endif
