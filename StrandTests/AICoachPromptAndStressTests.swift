import XCTest
import StrandDesign
@testable import Strand
import WhoopProtocol
import StrandAnalytics

/// Covers the two small AI-Coach additions:
///   1. The editable system prompt — persisted in UserDefaults under `AICoachEngine.systemPromptKey`,
///      read FRESH per request via `systemPrompt`, with a Reset-to-default that clears the override.
///   2. The derived Baevsky Stress Index context line — its pure formatter (`stressIndexSummary`) and
///      that the line uses the SAME `StressIndex.stressIndex(rr:)` computation StressView does.
///
/// Both paths are UserDefaults / pure — no network, no Keychain — so they run headlessly.
@MainActor
final class AICoachPromptAndStressTests: XCTestCase {

    /// A fresh engine plus a clean slate: clear the prompt key before and after so tests don't leak.
    private func makeEngine() -> AICoachEngine {
        UserDefaults.standard.removeObject(forKey: AICoachEngine.systemPromptKey)
        return AICoachEngine(repo: Repository(deviceId: "test-aicoach-prompt"))
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: AICoachEngine.systemPromptKey)
        super.tearDown()
    }

    // MARK: - Feature 1: editable system prompt

    /// The chosen personality only adds its tone: the user's own instructions still lead the prompt.
    func testPersonalityAddsItsToneToTheRequest() {
        let defaults = UserDefaults.standard
        let before = defaults.string(forKey: CoachPersonality.storageKey)
        defer { defaults.set(before, forKey: CoachPersonality.storageKey) }
        let engine = makeEngine()
        engine.customSystemPrompt = "Coach in two sentences."
        for personality in CoachPersonality.allCases {
            defaults.set(personality.rawValue, forKey: CoachPersonality.storageKey)
            XCTAssertTrue(engine.requestSystemPrompt.hasPrefix("Coach in two sentences.\n\n" + personality.tone))
        }
        defaults.set("unknown", forKey: CoachPersonality.storageKey)
        XCTAssertEqual(AICoachEngine.personality, .standard)
    }

    /// The name goes out with the user's data when one is set, on one line whatever was typed.
    func testTheNameIsPartOfTheContextOnlyWhenSet() async {
        let defaults = UserDefaults.standard
        let before = defaults.string(forKey: ProfileStore.nameKey)
        defer { defaults.set(before, forKey: ProfileStore.nameKey) }
        let engine = makeEngine(), profile = ProfileStore()
        profile.name = "  \n "
        XCTAssertNil(engine.nameLine)
        XCTAssertEqual(profile.greeting("Hello"), "Hello")
        profile.name = " Ana\n Maria "
        XCTAssertEqual(profile.greeting("Hello"), "Hello, Ana Maria")
        for context in [await engine.buildFullContext(), await engine.buildBriefContext()] {
            XCTAssertTrue(context.hasPrefix("THE USER'S NAME: Ana Maria\n"))
        }
        XCTAssertEqual(ProfileStore.calledName(String(repeating: "x", count: 90))?.count, 40)
    }

    func testDefaultsToBuiltInPromptWhenNothingStored() {
        let engine = makeEngine()
        XCTAssertEqual(engine.systemPrompt, AICoachEngine.defaultSystemPrompt)
        XCTAssertFalse(engine.hasCustomSystemPrompt)
    }

    func testEditPersistsAndIsReadFreshOnNextSend() {
        let engine = makeEngine()
        let custom = "You are a terse cycling coach. Answer in two sentences."
        engine.customSystemPrompt = custom

        // Persisted under the documented key, and surfaced by the fresh-read property.
        XCTAssertEqual(UserDefaults.standard.string(forKey: AICoachEngine.systemPromptKey), custom)
        XCTAssertEqual(engine.systemPrompt, custom)
        XCTAssertTrue(engine.hasCustomSystemPrompt)

        // "Read fresh per send" — a write straight to UserDefaults (as another session might) is
        // picked up by the next `systemPrompt` read without rebuilding the engine.
        let edited = custom + " Always cite a number."
        UserDefaults.standard.set(edited, forKey: AICoachEngine.systemPromptKey)
        XCTAssertEqual(engine.systemPrompt, edited)
    }

    func testResetRestoresDefaultAndClearsTheKey() {
        let engine = makeEngine()
        engine.customSystemPrompt = "Custom override."
        XCTAssertTrue(engine.hasCustomSystemPrompt)

        engine.resetSystemPrompt()
        XCTAssertNil(UserDefaults.standard.string(forKey: AICoachEngine.systemPromptKey))
        XCTAssertEqual(engine.systemPrompt, AICoachEngine.defaultSystemPrompt)
        XCTAssertFalse(engine.hasCustomSystemPrompt)
    }

    func testBlankOverrideNeverSendsAnEmptyPrompt() {
        let engine = makeEngine()
        engine.customSystemPrompt = "   \n  "   // whitespace only
        // A blank override clears the key, so the default is sent — never an empty system prompt.
        XCTAssertNil(UserDefaults.standard.string(forKey: AICoachEngine.systemPromptKey))
        XCTAssertEqual(engine.systemPrompt, AICoachEngine.defaultSystemPrompt)
        XCTAssertFalse(engine.hasCustomSystemPrompt)
    }

    func testReplyLanguageFollowsAppLanguageWhilePreservingEditedPrompt() {
        let engine = makeEngine()
        engine.customSystemPrompt = "Coach in two sentences."
        XCTAssertEqual(engine.systemPrompt, "Coach in two sentences.")
        XCTAssertEqual(engine.requestSystemPrompt, AICoachEngine.localizedSystemPrompt(
            engine.systemPrompt + "\n\n" + AICoachEngine.personality.tone, languageTag: Bundle.main.preferredLocalizations.first ?? "en"
        ))
        for tag in ["de", "en", "es", "fr", "it", "pt-PT", "pl", "zh", "de-DE"] {
            let prompt = AICoachEngine.localizedSystemPrompt(engine.systemPrompt, languageTag: tag)
            XCTAssertEqual(prompt, "Coach in two sentences.\n\nReply in the app's language (BCP-47: \(tag)). "
                + "Use this language even if the context or earlier messages are in another language, "
                + "unless the user explicitly requests a different language.")
        }
        XCTAssertEqual(
            AICoachEngine.localizedSystemPrompt("Coach", languageTag: " \n "),
            AICoachEngine.localizedSystemPrompt("Coach", languageTag: "en")
        )
    }

    // MARK: - Feature 2: derived stress line

    func testStressIndexSummaryFormatsOneRoundedNumber() {
        // The line carries exactly the rounded SI plus the labelled proxy note — a derived summary.
        let line = AICoachEngine.stressIndexSummary(si: 223.82920110192836)
        XCTAssertTrue(line.hasPrefix("Stress (SI): 224 "), "rounds and labels the SI: \(line)")
        XCTAssertTrue(line.contains("Baevsky Stress Index"))
        // No raw R-R reading leaks into the summary — it's a single derived number only.
        XCTAssertFalse(line.contains("700"))
        XCTAssertFalse(line.contains("ms"), "no raw R-R values in the summary line")
    }

    func testSummaryNumberMatchesStressViewComputation() {
        // The SAME 22-beat golden series StressIndexTests pins (SI ≈ 223.83 → rounds to 224). The coach
        // line must report the value `StressIndex.stressIndex(rr:)` produces — the exact StressView path.
        let raw: [Double] = [700, 720, 740, 760, 780, 800, 820, 840, 860, 800, 800,
                             800, 800, 820, 780, 800, 810, 790, 800, 800, 805, 795]
        let rr = raw.enumerated().map { RRInterval(ts: 1000 + $0.offset, rrMs: Int($0.element)) }
        let si = StressIndex.stressIndex(rr: rr)
        XCTAssertNotNil(si)
        let expected = "Stress (SI): \(Int(si!.rounded())) "
        XCTAssertTrue(AICoachEngine.stressIndexSummary(si: si!).hasPrefix(expected))
    }
}
