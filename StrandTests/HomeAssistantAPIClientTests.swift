import Foundation
import XCTest
import WhoopStore
@testable import Strand

private enum HomeAssistantFakeTransport {
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func reset() { requests = [] }

    static func sender(status: Int) -> (URLRequest) async throws -> (Data, URLResponse) {
        { request in
            requests.append(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                           httpVersion: nil, headerFields: nil)!
            return (Data(), response)
        }
    }
}

final class HomeAssistantAPIClientTests: XCTestCase {
    override func setUp() {
        super.setUp()
        HomeAssistantFakeTransport.reset()
    }

    func testConnectionUsesAPIEndpointAndBearerTokenWithoutSendingHealthData() async throws {
        let client = HomeAssistantAPIClient(baseURL: "http://homeassistant.local:8123/ha/",
                                            token: "test-token",
                                            send: HomeAssistantFakeTransport.sender(status: 200))

        try await client.testConnection()

        let request = try XCTUnwrap(HomeAssistantFakeTransport.requests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.absoluteString, "http://homeassistant.local:8123/ha/api/")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        XCTAssertNil(request.httpBody)
    }

    func testSetStatePostsHomeAssistantPayloadAndAcceptsCreatedEntity() async throws {
        let client = HomeAssistantAPIClient(baseURL: "https://ha.example.test",
                                            token: "test-token",
                                            send: HomeAssistantFakeTransport.sender(status: 201))

        try await client.setState(.init(entityID: "sensor.noop_recovery", state: "82",
                                        attributes: ["friendly_name": "NOOP Recovery",
                                                     "unit_of_measurement": "%",
                                                     "noop_day": "2026-10-11"]))

        let request = try XCTUnwrap(HomeAssistantFakeTransport.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://ha.example.test/api/states/sensor.noop_recovery")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try XCTUnwrap(request.httpBody)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(payload["state"] as? String, "82")
        let attributes = try XCTUnwrap(payload["attributes"] as? [String: String])
        XCTAssertEqual(attributes["friendly_name"], "NOOP Recovery")
        XCTAssertEqual(attributes["unit_of_measurement"], "%")
        XCTAssertEqual(attributes["noop_day"], "2026-10-11")
    }

    func testUnauthorizedResponseSurfacesHomeAssistantStatus() async {
        let client = HomeAssistantAPIClient(baseURL: "https://ha.example.test", token: "bad-token",
                                            send: HomeAssistantFakeTransport.sender(status: 401))

        do {
            try await client.testConnection()
            XCTFail("expected unauthorized response")
        } catch let error as HomeAssistantAPIClient.APIError {
            XCTAssertEqual(error, .response(401))
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testRejectsUnsafeOrMalformedConfiguration() async {
        XCTAssertTrue(HomeAssistantAPIClient.isValidBaseURL("http://192.168.1.20:8123"))
        XCTAssertTrue(HomeAssistantAPIClient.isValidBaseURL("https://ha.example.test/ha"))
        XCTAssertFalse(HomeAssistantAPIClient.isValidBaseURL("ftp://ha.example.test"))
        XCTAssertFalse(HomeAssistantAPIClient.isValidBaseURL("https://user:pass@ha.example.test"))
        XCTAssertFalse(HomeAssistantAPIClient.isValidBaseURL("https://ha.example.test?token=secret"))

        let client = HomeAssistantAPIClient(baseURL: "https://ha.example.test", token: "token",
                                            send: HomeAssistantFakeTransport.sender(status: 200))
        do {
            try await client.setState(.init(entityID: "sensor.noop_recovery/../../other", state: "82", attributes: [:]))
            XCTFail("expected invalid entity ID")
        } catch let error as HomeAssistantAPIClient.APIError {
            XCTAssertEqual(error, .invalidEntityID)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertTrue(HomeAssistantFakeTransport.requests.isEmpty)
    }

    func testPayloadMapsNOOPMetricsToNamedHomeAssistantSensors() {
        let day = DailyMetric(day: "2026-10-11", totalSleepMin: 412.6, efficiency: 0.91,
                              deepMin: 96, remMin: 108, lightMin: 208.6, disturbances: 4,
                              restingHr: 52, avgHrv: 67.5, recovery: 84, strain: 12.3,
                              exerciseCount: 1, spo2Pct: 97.4, skinTempDevC: 0.14, respRateBpm: 15.8,
                              steps: 8_765, activeKcalEst: 642.4, avgSdnn: 59.3, skinTempC: 33.24)
        let sleep = CachedSleepSession(startTs: 1_760_133_600, endTs: 1_760_160_000,
                                       efficiency: 0.91, restingHr: 52, avgHrv: 67.5, stagesJSON: nil)

        let updates = HomeAssistantPayload.states(day: day, latestSleep: sleep, recentHeartRate: 68,
                                                  batterySoc: 78.26, charging: false,
                                                  strapModel: "WHOOP 5.0")
        let byID = Dictionary(uniqueKeysWithValues: updates.map { ($0.entityID, $0) })

        XCTAssertEqual(updates.count, 23)
        XCTAssertEqual(byID["sensor.noop_status"]?.state, "ok")
        XCTAssertEqual(byID["sensor.noop_status"]?.attributes["heart_rate_bpm"] as? Int, 68)
        XCTAssertEqual(byID["sensor.noop_status"]?.attributes["strap_model"] as? String, "WHOOP 5.0")
        XCTAssertEqual(byID["sensor.noop_heart_rate"]?.state, "68")
        XCTAssertEqual(byID["sensor.noop_heart_rate"]?.attributes["unit_of_measurement"] as? String, "bpm")
        XCTAssertEqual(byID["sensor.noop_recovery"]?.state, "84.0")
        XCTAssertEqual(byID["sensor.noop_sleep_hours"]?.state, "6.88")
        XCTAssertEqual(byID["sensor.noop_sleep_hours"]?.attributes["device_class"] as? String, "duration")
        XCTAssertEqual(byID["sensor.noop_sleep_deep_hours"]?.state, "1.6")
        XCTAssertEqual(byID["sensor.noop_sleep_rem_hours"]?.state, "1.8")
        XCTAssertEqual(byID["sensor.noop_sleep_light_hours"]?.state, "3.48")
        XCTAssertEqual(byID["sensor.noop_sleep_disturbances"]?.state, "4")
        XCTAssertEqual(byID["sensor.noop_sleep_efficiency"]?.state, "91.0")
        XCTAssertEqual(byID["sensor.noop_hrv"]?.attributes["sdnn_ms"] as? Double, 59.3)
        XCTAssertEqual(byID["sensor.noop_skin_temp"]?.state, "33.24")
        XCTAssertEqual(byID["sensor.noop_skin_temp"]?.attributes["device_class"] as? String, "temperature")
        XCTAssertEqual(byID["sensor.noop_skin_temp_deviation"]?.state, "0.14")
        XCTAssertEqual(byID["sensor.noop_active_calories"]?.state, "642.0")
        XCTAssertEqual(byID["sensor.noop_strap_battery"]?.state, "78.3")
        XCTAssertEqual(byID["sensor.noop_strap_battery"]?.attributes["device_class"] as? String, "battery")
        XCTAssertEqual(byID["sensor.noop_spo2"]?.attributes["unit_of_measurement"] as? String, "%")
        XCTAssertEqual(byID["binary_sensor.noop_strap_charging"]?.state, "off")
        XCTAssertEqual(byID["sensor.noop_recovery"]?.attributes["noop_day"] as? String, "2026-10-11")
        XCTAssertEqual(byID["sensor.noop_sleep_start"]?.attributes["device_class"] as? String, "timestamp")
        XCTAssertEqual(byID["sensor.noop_sleep_end"]?.attributes["device_class"] as? String, "timestamp")
    }

    func testPayloadSupportsCustomEntityPrefixForMultiPersonHouseholds() {
        XCTAssertEqual(HomeAssistantPayload.sanitizePrefix("  NOOP-Chris! "), "noop_chris")
        XCTAssertEqual(HomeAssistantPayload.sanitizePrefix("   "), "noop")
        XCTAssertEqual(HomeAssistantPayload.friendlyPrefix(for: "noop_chris"), "NOOP Chris")

        let updates = HomeAssistantPayload.states(day: nil, recentHeartRate: 71,
                                                  batterySoc: 64.0, charging: true,
                                                  entityPrefix: "NOOP Chris")
        let byID = Dictionary(uniqueKeysWithValues: updates.map { ($0.entityID, $0) })

        XCTAssertEqual(byID["sensor.noop_chris_heart_rate"]?.state, "71")
        XCTAssertEqual(byID["sensor.noop_chris_heart_rate"]?.attributes["friendly_name"] as? String, "NOOP Chris Heart Rate")
        XCTAssertEqual(byID["sensor.noop_chris_strap_battery"]?.state, "64.0")
        XCTAssertEqual(byID["binary_sensor.noop_chris_strap_charging"]?.state, "on")
        XCTAssertNotNil(byID["sensor.noop_chris_last_sync"])
        XCTAssertNotNil(byID["sensor.noop_chris_status"])
    }

    func testPayloadOmitsUnavailableOrNonFiniteMeasurements() {
        let day = DailyMetric(day: "2026-10-11", totalSleepMin: .infinity, efficiency: .nan,
                              deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil,
                              restingHr: nil, avgHrv: .nan, recovery: nil, strain: nil,
                              exerciseCount: nil, spo2Pct: nil, respRateBpm: nil,
                              steps: nil, skinTempC: nil)

        let updates = HomeAssistantPayload.states(day: day, recentHeartRate: nil,
                                                  batterySoc: .infinity, charging: nil)

        let ids = Set(updates.map(\.entityID))
        XCTAssertEqual(ids, ["sensor.noop_last_sync", "sensor.noop_status"])
    }

    func testSleepHoursAttachesNormalizedSortedStageTimelineMatchingSleepBounds() async throws {
        // 2026-12-18T23:41:00Z .. 2026-12-19T01:09:00Z
        let t0 = 1_797_637_260 // 2026-12-18T23:41:00Z
        let t1 = t0 + 24 * 60  // 2026-12-19T00:05:00Z
        let t2 = t1 + 37 * 60  // 2026-12-19T00:42:00Z
        let t3 = t2 + 22 * 60  // 2026-12-19T01:04:00Z
        let t4 = t3 + 5 * 60   // 2026-12-19T01:09:00Z

        // Unsorted input with mixed stage aliases ("core", "wake") and an overhang before effectiveStartTs
        // to verify chronological sorting, normalization, and clamping to [effectiveStartTs, endTs].
        let stagesJSON = """
        [
          {"start":\(t2),"end":\(t3),"stage":"rem"},
          {"start":\(t0 - 300),"end":\(t0 + 600),"stage":"light"},
          {"start":\(t0 + 600),"end":\(t1),"stage":"core"},
          {"start":\(t3),"end":\(t4 + 120),"stage":"wake"},
          {"start":\(t1),"end":\(t2),"stage":"deep"}
        ]
        """
        let day = DailyMetric(day: "2026-12-19", totalSleepMin: 83, efficiency: 0.94,
                              deepMin: 37, remMin: 22, lightMin: 24, disturbances: 1,
                              restingHr: 50, avgHrv: 70, recovery: 85, strain: 6.2,
                              exerciseCount: 0, spo2Pct: nil, respRateBpm: nil,
                              steps: nil, skinTempC: nil)
        let sleep = CachedSleepSession(startTs: t0 - 300, endTs: t4, efficiency: 0.94,
                                       restingHr: 50, avgHrv: 70, stagesJSON: stagesJSON,
                                       userEdited: true, startTsAdjusted: t0)

        let updates = HomeAssistantPayload.states(day: day, latestSleep: sleep, recentHeartRate: nil,
                                                  batterySoc: nil, charging: nil,
                                                  entityPrefix: "noop_chris")
        let byID = Dictionary(uniqueKeysWithValues: updates.map { ($0.entityID, $0) })

        let sleepHours = try XCTUnwrap(byID["sensor.noop_chris_sleep_hours"])
        let sleepStart = try XCTUnwrap(byID["sensor.noop_chris_sleep_start"])
        let sleepEnd = try XCTUnwrap(byID["sensor.noop_chris_sleep_end"])
        XCTAssertEqual(sleepStart.state, "2026-12-18T23:41:00Z")
        XCTAssertEqual(sleepEnd.state, "2026-12-19T01:09:00Z")

        let expectedStages: [[String]] = [
            ["2026-12-18T23:41:00Z", "2026-12-19T00:05:00Z", "Light"],
            ["2026-12-19T00:05:00Z", "2026-12-19T00:42:00Z", "Deep"],
            ["2026-12-19T00:42:00Z", "2026-12-19T01:04:00Z", "REM"],
            ["2026-12-19T01:04:00Z", "2026-12-19T01:09:00Z", "Awake"]
        ]
        XCTAssertEqual(sleepHours.attributes["stages"] as? [[String]], expectedStages)

        // Verify the HTTP JSON body sent to Home Assistant serializes `stages` as an array of tuples.
        let client = HomeAssistantAPIClient(baseURL: "https://ha.example.test",
                                            token: "test-token",
                                            send: HomeAssistantFakeTransport.sender(status: 200))
        try await client.setState(sleepHours)
        let body = try XCTUnwrap(HomeAssistantFakeTransport.requests.first?.httpBody)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let attrs = try XCTUnwrap(payload["attributes"] as? [String: Any])
        XCTAssertEqual(attrs["stages"] as? [[String]], expectedStages)
    }

    func testStageTimelineMergesAdjacentMinuteSamplesAndStaysCompactUnderRecorderLimit() throws {
        // Simulate a realistic 8-hour night stored as 480 minute-by-minute samples across 24 transitions.
        let nightStart = 1_797_634_800 // 2026-12-18T23:00:00Z
        let blocks: [(minutes: Int, stage: String)] = [
            (18, "light"), (32, "deep"), (20, "light"), (15, "rem"), (3, "wake"),
            (22, "light"), (30, "deep"), (25, "light"), (22, "rem"), (4, "awake"),
            (28, "light"), (24, "deep"), (20, "light"), (26, "rem"), (3, "wake"),
            (30, "light"), (18, "deep"), (22, "light"), (28, "rem"), (4, "awake"),
            (25, "light"), (10, "deep"), (26, "light"), (25, "rem")
        ]
        XCTAssertEqual(blocks.reduce(0) { $0 + $1.minutes }, 480)

        var rawSegments: [[String: Any]] = []
        var cursor = nightStart
        for block in blocks {
            for _ in 0..<block.minutes {
                rawSegments.append(["start": cursor, "end": cursor + 60, "stage": block.stage])
                cursor += 60
            }
        }
        let jsonData = try JSONSerialization.data(withJSONObject: rawSegments)
        let stagesJSON = try XCTUnwrap(String(data: jsonData, encoding: .utf8))

        let day = DailyMetric(day: "2026-12-19", totalSleepMin: 466, efficiency: 0.97,
                              deepMin: 114, remMin: 116, lightMin: 236, disturbances: 4,
                              restingHr: 51, avgHrv: 68, recovery: 88, strain: 10.1,
                              exerciseCount: 0, spo2Pct: nil, respRateBpm: nil,
                              steps: nil, skinTempC: nil)
        let sleep = CachedSleepSession(startTs: nightStart, endTs: cursor, efficiency: 0.97,
                                       restingHr: 51, avgHrv: 68, stagesJSON: stagesJSON)

        let updates = HomeAssistantPayload.states(day: day, latestSleep: sleep, recentHeartRate: nil,
                                                  batterySoc: nil, charging: nil)
        let byID = Dictionary(uniqueKeysWithValues: updates.map { ($0.entityID, $0) })
        let sleepHours = try XCTUnwrap(byID["sensor.noop_sleep_hours"])
        let stages = try XCTUnwrap(sleepHours.attributes["stages"] as? [[String]])

        // 480 minute-by-minute samples must collapse to the 24 actual stage spans.
        XCTAssertEqual(stages.count, blocks.count)
        XCTAssertEqual(stages.first?[0], byID["sensor.noop_sleep_start"]?.state)
        XCTAssertEqual(stages.last?[1], byID["sensor.noop_sleep_end"]?.state)

        // Serialized attributes must stay comfortably under Home Assistant recorder's 16 KB cap.
        let attrsData = try JSONSerialization.data(withJSONObject: sleepHours.attributes)
        XCTAssertLessThan(attrsData.count, 4_096)
    }

    func testStageTimelinePreservesRealGapsAndBridgesMultiFragmentNights() throws {
        // Fragment 1: 23:00 .. 02:00 (with an internal unobserved gap between two light spans,
        // and ending with 5 min of wake). Fragment 2: 02:15 .. 03:15 (starting with 5 min of awake).
        let f1Start = 1_797_634_800 // 2026-12-18T23:00:00Z
        let f1End = f1Start + 3 * 3600
        let f2Start = f1End + 15 * 60
        let f2End = f2Start + 3600

        let f1JSON = """
        [
          {"start":\(f1Start),"end":\(f1Start + 1800),"stage":"light"},
          {"start":\(f1Start + 2400),"end":\(f1End - 300),"stage":"light"},
          {"start":\(f1End - 300),"end":\(f1End),"stage":"wake"}
        ]
        """
        let f2JSON = """
        [
          {"start":\(f2Start),"end":\(f2Start + 300),"stage":"awake"},
          {"start":\(f2Start + 300),"end":\(f2End),"stage":"rem"}
        ]
        """
        let frag1 = CachedSleepSession(startTs: f1Start, endTs: f1End, efficiency: 0.9,
                                       restingHr: 52, avgHrv: 65, stagesJSON: f1JSON)
        let frag2 = CachedSleepSession(startTs: f2Start, endTs: f2End, efficiency: 0.92,
                                       restingHr: 52, avgHrv: 65, stagesJSON: f2JSON)
        let day = DailyMetric(day: "2026-12-19", totalSleepMin: 220, efficiency: 0.91,
                              deepMin: 0, remMin: 55, lightMin: 165, disturbances: 1,
                              restingHr: 52, avgHrv: 65, recovery: 80, strain: 8,
                              exerciseCount: 0, spo2Pct: nil, respRateBpm: nil,
                              steps: nil, skinTempC: nil)

        let updates = HomeAssistantPayload.states(day: day, latestSleepSessions: [frag2, frag1],
                                                  recentHeartRate: nil, batterySoc: nil, charging: nil)
        let byID = Dictionary(uniqueKeysWithValues: updates.map { ($0.entityID, $0) })
        let sleepHours = try XCTUnwrap(byID["sensor.noop_sleep_hours"])
        let stages = try XCTUnwrap(sleepHours.attributes["stages"] as? [[String]])

        // Internal 10-min gap between the two Light spans is preserved (not merged across a hole),
        // while frag1's trailing wake + 15-min inter-fragment seam + frag2's leading awake merge into one Awake span.
        XCTAssertEqual(stages, [
            ["2026-12-18T23:00:00Z", "2026-12-18T23:30:00Z", "Light"],
            ["2026-12-18T23:40:00Z", "2026-12-19T01:55:00Z", "Light"],
            ["2026-12-19T01:55:00Z", "2026-12-19T02:20:00Z", "Awake"],
            ["2026-12-19T02:20:00Z", "2026-12-19T03:15:00Z", "REM"]
        ])
        XCTAssertEqual(byID["sensor.noop_sleep_start"]?.state, "2026-12-18T23:00:00Z")
        XCTAssertEqual(byID["sensor.noop_sleep_end"]?.state, "2026-12-19T03:15:00Z")
    }

    func testSleepHoursOmitsStagesWhenTimelineUnavailableOrAggregateOnly() throws {
        let day = DailyMetric(day: "2026-12-19", totalSleepMin: 400, efficiency: 0.9,
                              deepMin: 90, remMin: 100, lightMin: 210, disturbances: 2,
                              restingHr: 52, avgHrv: 64, recovery: 81, strain: 9,
                              exerciseCount: 0, spo2Pct: nil, respRateBpm: nil,
                              steps: nil, skinTempC: nil)
        let start = 1_797_634_800
        let end = start + 7 * 3600

        let nonTimelinePayloads: [String?] = [
            nil,
            "",
            "[]",
            "not valid json",
            #"{"light":210,"deep":90,"rem":100,"awake":20}"#,
            #"[{"stage":"light","min":210},{"stage":"deep","min":90}]"#,
            #"[{"start":true,"end":\#(end),"stage":"light"}]"#
        ]

        for payload in nonTimelinePayloads {
            let sleep = CachedSleepSession(startTs: start, endTs: end, efficiency: 0.9,
                                           restingHr: 52, avgHrv: 64, stagesJSON: payload)
            let updates = HomeAssistantPayload.states(day: day, latestSleep: sleep,
                                                      recentHeartRate: nil, batterySoc: nil, charging: nil)
            let byID = Dictionary(uniqueKeysWithValues: updates.map { ($0.entityID, $0) })
            let sleepHours = try XCTUnwrap(byID["sensor.noop_sleep_hours"])
            XCTAssertNil(sleepHours.attributes["stages"],
                         "Expected stages attribute to be omitted for payload: \(String(describing: payload))")
        }
    }
}
