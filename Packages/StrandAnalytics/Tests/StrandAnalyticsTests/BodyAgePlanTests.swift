import XCTest
@testable import StrandAnalytics

final class BodyAgePlanTests: XCTestCase {
    private func ln(_ make: (inout VitalityEngine.Inputs) -> Void) -> Double {
        var i = VitalityEngine.Inputs(chronoAge: 40); make(&i)
        return VitalityEngine.contributions(i).reduce(0) { $0 + $1.lnHazard }
    }

    // MARK: Answered factors

    func testStrengthEarnsUpToFortyMinutesAndNoMore() {
        let values = [0.0, 10, 20, 40, 90, 300].map { m in ln { $0.strengthMinutes = m } }
        XCTAssertEqual(values[0], 0)
        XCTAssertGreaterThan(values[0], values[1]); XCTAssertGreaterThan(values[1], values[2])
        XCTAssertGreaterThan(values[2], values[3])
        XCTAssertEqual(exp(values[3]), 0.85, accuracy: 1e-9)
        XCTAssertEqual(values[4], values[3]); XCTAssertEqual(values[5], values[3])
    }

    func testAlcoholIsNeutralWhenLowAndFollowsThePublishedBands() {
        func risk(_ grams: Double) -> Double { exp(ln { $0.drinksPerWeek = grams * 7 / VitalityEngine.gramsPerDrink }) }
        for g in [0.0, 5, 15, 25] { XCTAssertEqual(risk(g), 1, accuracy: 1e-9) }
        XCTAssertEqual(risk(35), 1.05, accuracy: 1e-9)
        XCTAssertEqual(risk(55), 1.19, accuracy: 1e-9)
        XCTAssertEqual(risk(75), 1.35, accuracy: 1e-9)
        XCTAssertEqual(risk(200), 1.35, accuracy: 1e-9)
        var last = 0.0
        for g in stride(from: 0.0, through: 90, by: 3) { XCTAssertGreaterThanOrEqual(risk(g), last); last = risk(g) }
    }

    func testSmokingOrder() {
        let years = VitalityEngine.Smoking.allCases.map { s in ln { $0.smoking = s } }
        XCTAssertEqual(years[0], 0); XCTAssertEqual(years[1], 0)
        XCTAssertGreaterThan(years[2], 0); XCTAssertGreaterThan(years[3], years[2]); XCTAssertGreaterThan(years[4], years[3])
    }

    /// Answers alone never make a Body Age, and an answered week's shares still add up to its headline.
    func testAnswersNeedMeasurementsAndAddUp() {
        var i = VitalityEngine.Inputs(chronoAge: 40, restingHR: 60, strengthMinutes: 60, drinksPerWeek: 3, smoking: .never)
        XCTAssertNil(VitalityEngine.compute(i))
        for (strength, drinks, smoking) in [(0.0, 0.0, VitalityEngine.Smoking.never), (30, 20, .quit), (90, 40, .heavy)] {
            i = .init(chronoAge: 40, restingHR: 60, sleepHours: 6.5, sleepConsistency: 0.8, steps: 6000,
                      strengthMinutes: strength, drinksPerWeek: drinks, smoking: smoking)
            let r = VitalityEngine.compute(i)!
            XCTAssertEqual(r.contributions.count, 7)
            XCTAssertEqual(r.contributions.reduce(0) { $0 + $1.years }, r.bodyAge - 40, accuracy: 1e-9)
        }
    }

    /// Resting heart rate is its own factor, so it must cancel out of the fitness comparison.
    func testExpectedFitnessLeavesRestingHeartRateOut() {
        for sex in ["male", "female"] {
            let gaps = [48.0, 60, 80].map { rhr in
                FitnessAgeEngine.estimateVO2max(age: 40, sex: sex, waistCm: 85, restingHR: rhr, paIndex: 8)
                    - FitnessAgeEngine.expectedVO2max(age: 40, sex: sex, restingHR: rhr)
            }
            XCTAssertEqual(gaps[0], gaps[1], accuracy: 1e-9); XCTAssertEqual(gaps[1], gaps[2], accuracy: 1e-9)
        }
    }

    // MARK: Plan

    private let busy = ["steps": 5000.0, "sleep": 6.2, "consistency": 0.78, "strength": 0, "alcohol": 20, "rhr": 70]

    private func price(_ plan: BodyAgePlan.Plan, _ from: [String: Double]) -> Double {
        func offset(_ v: [String: Double]) -> Double {
            VitalityEngine.offsetYears(.init(chronoAge: 40, sleepHours: v["sleep"], sleepConsistency: v["consistency"],
                                             steps: v["steps"], strengthMinutes: v["strength"], drinksPerWeek: v["alcohol"]))
        }
        var to = from
        for s in plan.steps { to[s.key] = s.to }
        return offset(from) - offset(to)
    }

    /// Whatever the target, the steps are worth exactly that by the engine that scores the week.
    func testPlanIsWorthItsTarget() {
        for years in [0.5, 1, 2, 3.5] {
            let plan = BodyAgePlan.make(busy, age: 40, years: years)!
            XCTAssertEqual(plan.years, years)
            XCTAssertEqual(price(plan, busy), years, accuracy: 1e-6, "\(years)")
        }
    }

    func testABiggerTargetTakesLongerAndNoWeekAsksTooMuch() {
        let small = BodyAgePlan.make(busy, age: 40, years: 1)!, big = BodyAgePlan.make(busy, age: 40, years: 3)!
        XCTAssertGreaterThan(big.weeks, small.weeks)
        for plan in [small, big] {
            for s in plan.steps {
                XCTAssertLessThanOrEqual(abs(s.to - s.from) / Double(plan.weeks), BodyAgePlan.weeklyStep(s.key) + 1e-9, s.key)
                XCTAssertEqual(s.goal(week: plan.weeks, of: plan.weeks), s.to, accuracy: 1e-9)
                XCTAssertEqual(s.goal(week: plan.weeks + 3, of: plan.weeks), s.to, accuracy: 1e-9)
            }
        }
    }

    func testOnlyHabitsWithRoomAreMoved() {
        let plan = BodyAgePlan.make(["steps": 12_000, "sleep": 7.4, "consistency": 0.8, "alcohol": 4, "rhr": 80],
                                    age: 40, years: 0.3)!
        XCTAssertEqual(plan.steps.map(\.key), ["consistency"])
        XCTAssertNil(BodyAgePlan.make(["steps": 12_000, "sleep": 7.4, "consistency": 0.95], age: 40, years: 1))
    }

    func testATargetOutOfReachStopsAtTheReach() {
        let reach = BodyAgePlan.reach(busy, age: 40)
        XCTAssertEqual(BodyAgePlan.make(busy, age: 40, years: 30)!.years, reach, accuracy: 1e-9)
    }

    func testProgressCountsDownForAlcohol() {
        let drinks = BodyAgePlan.Step(key: "alcohol", from: 20, to: 14)
        XCTAssertEqual(drinks.progress(12, goal: 16), 1)
        XCTAssertEqual(drinks.progress(20, goal: 16), 0.8, accuracy: 1e-9)
        let steps = BodyAgePlan.Step(key: "steps", from: 5000, to: 8000)
        XCTAssertEqual(steps.progress(3000, goal: 6000), 0.5, accuracy: 1e-9)
    }
}
