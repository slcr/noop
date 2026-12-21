import Foundation

// The keyframes, one entry per library exercise (`ExerciseCatalog` in StrandAnalytics uses the same ids).

private typealias P = FigurePose

/// A straight body from the ankles at `angle` degrees above the floor, head to the right: planks, push-ups.
private func board(ankle: (Double, Double), _ angle: Double, hand: (Double, Double), hand2: (Double, Double)? = nil,
                   foot2: (Double, Double)? = nil, near: (Double, Double)? = nil) -> FigurePose {
    let a = angle * .pi / 180
    return P(ankle.0 + 0.85 * cos(a), ankle.1 + 0.85 * sin(a), lean: 90 - angle, hand: hand, foot: near ?? ankle,
             hand2: hand2, foot2: foot2, toe: near == nil ? -75 : nil, toe2: -75)
}

public extension ExerciseMotion {
    static let all: [String: ExerciseMotion] = {
        let stand = P(0, 0.90, hand: (0.03, 0.80), foot: (0, 0.05))
        var m: [String: ExerciseMotion] = [:]

        // Wall bars: hanging, back to the bars
        let bars: ExerciseMotion.Prop = .wallBars(-0.20)
        let hang = P(0, 1.20, hand: (-0.12, 2.18), foot: (0, 0.37), toe: -55)
        m["hang"] = .init([hang, P(0.02, 1.185, lean: 2, hand: (-0.12, 2.18), foot: (0.05, 0.36), toe: -55)], props: [bars], beat: 2.4)
        m["scapPull"] = .init([P(0, 1.18, hand: (-0.12, 2.18), foot: (0, 0.35), toe: -55),
                               P(0.02, 1.27, lean: -4, hand: (-0.12, 2.18), foot: (0.02, 0.44), toe: -55)], props: [bars])
        let pulled = P(0.10, 1.57, lean: -6, hand: (-0.12, 2.18), foot: (0.02, 0.78), toe: -60)
        m["pullUp"] = .init([hang, pulled], props: [bars], beat: 1.5)
        m["chinUp"] = .init([hang, P(0.12, 1.60, lean: -10, hand: (-0.12, 2.18), foot: (0.12, 0.80), toe: -60)], props: [bars], beat: 1.5)
        m["hangingKneeRaise"] = .init([hang, P(0.05, 1.21, lean: -8, hand: (-0.12, 2.18), foot: (0.40, 0.92), toe: -20)], props: [bars])
        m["hangingLegRaise"] = .init([hang, P(0.05, 1.21, lean: -8, hand: (-0.12, 2.18), foot: (0.89, 1.24), toe: 70)], props: [bars])

        // Wall bars: facing them
        m["barRow"] = .init([P(0.13, 0.86, lean: -20, hand: (0.52, 1.165), foot: (0.40, 0.05)),
                             P(0.35, 0.89, lean: -5, hand: (0.52, 1.165), foot: (0.40, 0.05))], props: [.wallBars(0.55)])
        m["assistedSquat"] = .init([P(0, 0.90, hand: (0.42, 1.02), foot: (0, 0.05)),
                                    P(-0.34, 0.44, lean: 26, hand: (0.42, 1.02), foot: (0, 0.05))], props: [.wallBars(0.45)])
        m["inclinePushUp"] = .init([board(ankle: (-0.62, 0.09), 52, hand: (0.68, 0.875)), board(ankle: (-0.62, 0.09), 41, hand: (0.68, 0.875))],
                                   props: [.wallBars(0.71)])
        m["declinePushUp"] = .init([board(ankle: (-0.92, 0.50), 3, hand: (0.37, 0.04)), board(ankle: (-0.92, 0.50), -12, hand: (0.37, 0.04))],
                                   props: [.wallBars(-0.98)])
        m["rungTriceps"] = .init([board(ankle: (-0.62, 0.09), 50, hand: (0.70, 1.02)), board(ankle: (-0.62, 0.09), 39, hand: (0.70, 1.02))],
                                 props: [.wallBars(0.73)])
        m["bulgarianSquat"] = .init([P(0, 0.88, lean: 3, hand: (0.04, 0.80), foot: (0.14, 0.05), foot2: (-0.66, 0.46), toe2: 200),
                                     P(-0.10, 0.48, lean: 12, hand: (0.02, 0.42), foot: (0.14, 0.05), foot2: (-0.66, 0.46), toe2: 200)],
                                    props: [.wallBars(-0.72)])
        m["rungBridge"] = .init([P(0.04, 0.12, lean: -90, hand: (0.20, 0.05), foot: (0.66, 0.44), toe: 30),
                                 P(0.0, 0.38, lean: -124, hand: (0.20, 0.05), foot: (0.66, 0.44), toe: 30)], props: [.wallBars(0.72)])
        m["rungHamstring"] = .init([P(0, 0.88, lean: 6, hand: (0.34, 0.98), foot: (0, 0.05), foot2: (0.80, 0.74), toe2: 95),
                                    P(-0.03, 0.88, lean: 42, hand: (0.62, 0.78), foot: (0, 0.05), foot2: (0.80, 0.74), toe2: 95)],
                                   props: [.wallBars(0.90)], beat: 2.2)
        m["rungShoulder"] = .init([P(-0.14, 0.89, lean: 42, hand: (0.70, 1.02), foot: (-0.20, 0.05)),
                                   P(-0.30, 0.87, lean: 84, hand: (0.70, 1.02), foot: (-0.20, 0.05))], props: [.wallBars(0.73)], beat: 2.2)

        // Dumbbells
        m["gobletSquat"] = .init([P(0, 0.90, hand: (0.20, 1.20), foot: (0, 0.05)),
                                  P(-0.30, 0.44, lean: 24, hand: (0.10, 0.76), foot: (0, 0.05))], props: [.kettlebell])
        m["oneArmRow"] = .init([P(-0.14, 0.86, lean: 78, hand: (0.31, 0.42), foot: (-0.24, 0.05), hand2: (0.42, 0.46), foot2: (-0.52, 0.50)),
                                P(-0.14, 0.86, lean: 78, hand: (0.10, 0.86), foot: (-0.24, 0.05), hand2: (0.42, 0.46), foot2: (-0.52, 0.50))],
                               props: [.bench(-0.55, 0.72, height: 0.42), .oneDumbbellAlong])
        m["bentRow"] = .init([P(-0.20, 0.82, lean: 62, hand: (0.22, 0.46), foot: (0, 0.05)),
                              P(-0.20, 0.82, lean: 62, hand: (0.03, 0.86), foot: (0, 0.05))], props: [.dumbbells])
        let floorLow = P(0.14, 0.11, lean: -90, hand: (-0.16, 0.40), foot: (0.62, 0.05), toe: 0)
        m["floorPress"] = .init([floorLow, P(0.14, 0.11, lean: -90, hand: (-0.30, 0.68), foot: (0.62, 0.05), toe: 0)], props: [.dumbbells])
        let bench: ExerciseMotion.Prop = .bench(-0.62, 0.22, height: 0.42)
        m["benchPress"] = .init([P(0.12, 0.54, lean: -90, hand: (-0.20, 0.78), foot: (0.46, 0.05), toe: 0),
                                 P(0.12, 0.54, lean: -90, hand: (-0.32, 1.10), foot: (0.46, 0.05), toe: 0)], props: [bench, .dumbbells])
        m["pullover"] = .init([P(0.12, 0.54, lean: -90, hand: (-0.32, 1.10), foot: (0.46, 0.05), toe: 0),
                               P(0.12, 0.54, lean: -90, hand: (-0.86, 0.70), foot: (0.46, 0.05), toe: 0)], props: [bench, .oneDumbbell])
        m["shoulderPress"] = .init([P(0, 0.90, hand: (0.16, 1.40), foot: (0, 0.05)), P(0, 0.90, hand: (0.04, 1.90), foot: (0, 0.05))],
                                   props: [.dumbbells])
        m["lateralRaise"] = .init([P(0, 0.90, hand: (0.25, 0.82), foot: (0.12, 0.05), hand2: (-0.25, 0.82), foot2: (-0.12, 0.05)),
                                   P(0, 0.90, hand: (0.70, 1.36), foot: (0.12, 0.05), hand2: (-0.70, 1.36), foot2: (-0.12, 0.05))],
                                  props: [.dumbbells], front: true)
        let curled = P(0, 0.90, hand: (0.22, 1.27), foot: (0, 0.05))
        m["curl"] = .init([stand, curled], props: [.dumbbells])
        m["hammerCurl"] = .init([stand, curled], props: [.dumbbellsAlong])
        m["overheadTriceps"] = .init([P(0, 0.90, hand: (0.04, 1.90), foot: (0, 0.05)), P(0, 0.90, hand: (-0.20, 1.50), foot: (0, 0.05))],
                                     props: [.oneDumbbell])
        m["kickback"] = .init([P(-0.20, 0.82, lean: 64, hand: (0.02, 0.62), foot: (0, 0.05)),
                               P(-0.20, 0.82, lean: 64, hand: (-0.34, 0.90), foot: (0, 0.05))], props: [.dumbbellsAlong])
        m["romanianDeadlift"] = .init([P(0, 0.90, hand: (0.12, 0.81), foot: (0, 0.05)),
                                       P(-0.28, 0.84, lean: 72, hand: (0.12, 0.42), foot: (0, 0.05))], props: [.dumbbells])
        m["singleLegDeadlift"] = .init([P(0, 0.90, hand: (0.08, 0.80), foot: (0, 0.05), foot2: (-0.10, 0.10)),
                                        P(-0.05, 0.89, lean: 80, hand: (0.38, 0.42), foot: (0, 0.05), foot2: (-0.88, 0.96))],
                                       props: [.dumbbells])
        let lunge = P(-0.18, 0.49, lean: 5, hand: (-0.12, 0.40), foot: (0.17, 0.05), foot2: (-0.64, 0.14), toe2: -60)
        let lungeStart = P(0.05, 0.90, hand: (0.08, 0.80), foot: (0.14, 0.05), foot2: (0.02, 0.05))
        m["dumbbellLunge"] = .init([lungeStart, lunge], props: [.dumbbells])
        m["reverseLunge"] = .init([P(0.05, 0.90, hand: (0.12, 0.97), foot: (0.14, 0.05), foot2: (0.02, 0.05)),
                                   P(-0.18, 0.49, lean: 5, hand: (-0.10, 0.57), foot: (0.17, 0.05), foot2: (-0.64, 0.14), toe2: -60)])
        m["stepUp"] = .init([P(0.02, 0.88, lean: 14, hand: (0.14, 0.76), foot: (0.36, 0.44), foot2: (-0.08, 0.05), toe: 0),
                             P(0.34, 1.28, lean: 2, hand: (0.38, 1.16), foot: (0.36, 0.44), foot2: (0.22, 0.52), toe: 0)],
                            props: [.bench(0.16, 0.86, height: 0.40), .dumbbells])
        let bridgeLow = P(0.12, 0.12, lean: -90, hand: (0.26, 0.05), foot: (0.52, 0.05), toe: 0)
        let bridgeHigh = P(0.07, 0.40, lean: -125, hand: (0.26, 0.05), foot: (0.52, 0.05), toe: 0)
        m["gluteBridge"] = .init([bridgeLow, bridgeHigh])
        m["dumbbellBridge"] = .init([P(0.12, 0.12, lean: -90, hand: (0.10, 0.30), foot: (0.52, 0.05), toe: 0),
                                     P(0.07, 0.40, lean: -125, hand: (0.13, 0.55), foot: (0.52, 0.05), toe: 0)], props: [.dumbbellOnHips])
        m["farmerWalk"] = .init([P(0, 0.88, hand: (0.03, 0.78), foot: (0.24, 0.05), foot2: (-0.26, 0.10)),
                                 P(0, 0.90, hand: (0.03, 0.80), foot: (-0.02, 0.05), foot2: (0.02, 0.16)),
                                 P(0, 0.88, hand: (0.03, 0.78), foot: (-0.26, 0.10), foot2: (0.24, 0.05))], props: [.dumbbellsAlong], beat: 0.6)
        m["swing"] = .init([P(-0.30, 0.74, lean: 62, hand: (-0.16, 0.54), foot: (0, 0.05)), P(0, 0.90, lean: -3, hand: (0.54, 1.26), foot: (0, 0.05))],
                           props: [.kettlebell], beat: 0.8)

        // Bodyweight
        let high = board(ankle: (-0.86, 0.10), 23, hand: (0.38, 0.04))
        m["pushUp"] = .init([high, board(ankle: (-0.86, 0.10), 6.5, hand: (0.38, 0.04))])
        m["kneePushUp"] = .init([P(-0.10, 0.32, lean: 56, hand: (0.30, 0.04), foot: (-0.80, 0.32), toe: 160),
                                 P(-0.04, 0.17, lean: 81, hand: (0.34, 0.04), foot: (-0.80, 0.32), toe: 160)])
        m["squat"] = .init([P(0, 0.90, hand: (0.16, 0.83), foot: (0, 0.05)), P(-0.32, 0.44, lean: 28, hand: (0.44, 0.92), foot: (0, 0.05))])
        m["plank"] = .init([board(ankle: (-0.86, 0.10), 8, hand: (0.62, 0.045)), board(ankle: (-0.86, 0.10), 9, hand: (0.62, 0.045))], beat: 2)
        m["sidePlank"] = .init([board(ankle: (-0.80, 0.07), 6, hand: (0.08, 0.30), hand2: (0.74, 0.045)),
                                board(ankle: (-0.80, 0.07), 14, hand: (0.10, 0.40), hand2: (0.74, 0.045))], beat: 1.8)
        let table = P(0.14, 0.12, lean: -90, hand: (-0.31, 0.68), foot: (0.54, 0.56), hand2: (-0.29, 0.68), foot2: (0.56, 0.57), toe: 60, toe2: 60)
        m["deadBug"] = .init([P(0.14, 0.12, lean: -90, hand: (-0.84, 0.22), foot: (0.54, 0.56), hand2: (-0.29, 0.68), foot2: (0.95, 0.22), toe: 60, toe2: 70),
                              table,
                              P(0.14, 0.12, lean: -90, hand: (-0.31, 0.68), foot: (0.95, 0.22), hand2: (-0.84, 0.22), foot2: (0.56, 0.57), toe: 70, toe2: 60)],
                             beat: 1.2)
        m["birdDog"] = .init([P(-0.20, 0.50, lean: 84, hand: (0.80, 0.58), foot: (-0.62, 0.06), hand2: (0.27, 0.04), foot2: (-1.03, 0.56), toe: 180, toe2: -100),
                              P(-0.20, 0.50, lean: 84, hand: (0.25, 0.04), foot: (-0.62, 0.06), hand2: (0.27, 0.04), foot2: (-0.60, 0.06), toe: 180, toe2: 180),
                              P(-0.20, 0.50, lean: 84, hand: (0.25, 0.04), foot: (-1.03, 0.56), hand2: (0.82, 0.58), foot2: (-0.60, 0.06), toe: -100, toe2: 180)],
                             beat: 1.2)
        m["mountainClimber"] = .init([board(ankle: (-0.86, 0.10), 21, hand: (0.38, 0.04), foot2: (-0.86, 0.10), near: (-0.02, 0.22)),
                                      board(ankle: (-0.86, 0.10), 21, hand: (0.38, 0.04), foot2: (-0.02, 0.22), near: (-0.86, 0.10))], beat: 0.55)
        m["superman"] = .init([P(0, 0.12, lean: 90, hand: (1.0, 0.08), foot: (-0.84, 0.08), toe: 180),
                               P(0, 0.12, lean: 78, hand: (0.98, 0.42), foot: (-0.80, 0.32), toe: 160)])
        m["hollowHold"] = .init([P(0.10, 0.11, lean: -90, hand: (-0.90, 0.12), foot: (0.94, 0.10), toe: 60),
                                 P(0.10, 0.11, lean: -72, hand: (-0.86, 0.50), foot: (0.91, 0.34), toe: 60)], beat: 2)
        m["wallSit"] = .init([P(0, 0.48, hand: (0.30, 0.56), foot: (0.42, 0.05)), P(0, 0.485, hand: (0.30, 0.565), foot: (0.42, 0.05))],
                             props: [.wall(-0.15)], beat: 2)
        m["crunch"] = .init([P(0.12, 0.11, lean: -88, hand: (-0.44, 0.24), foot: (0.56, 0.05), toe: 0),
                             P(0.12, 0.11, lean: -58, hand: (-0.36, 0.50), foot: (0.56, 0.05), toe: 0)])
        m["bicycleCrunch"] = .init([P(0.12, 0.12, lean: -62, hand: (-0.36, 0.48), foot: (0.36, 0.42), foot2: (0.94, 0.30), toe: 40, toe2: 60),
                                    P(0.12, 0.12, lean: -58, hand: (-0.34, 0.50), foot: (0.94, 0.30), foot2: (0.36, 0.42), toe: 60, toe2: 40)], beat: 0.9)
        m["calfRaise"] = .init([stand, P(0.03, 0.98, hand: (0.06, 0.88), foot: (0.02, 0.13), toe: -48)])
        m["cobra"] = .init([P(-0.05, 0.11, lean: 86, hand: (0.34, 0.04), foot: (-0.89, 0.07), toe: 180),
                            P(-0.05, 0.11, lean: 44, hand: (0.40, 0.04), foot: (-0.89, 0.07), toe: 180)], beat: 2.2)
        m["hipFlexorStretch"] = .init([P(-0.05, 0.50, hand: (0.10, 0.58), foot: (0.40, 0.05), foot2: (-0.48, 0.07), toe2: 180),
                                       P(0.12, 0.45, lean: -4, hand: (0.26, 0.53), foot: (0.40, 0.05), foot2: (-0.48, 0.07), toe2: 180)], beat: 2.2)
        m["jumpingJack"] = .init([P(0, 0.90, hand: (0.26, 0.84), foot: (0.10, 0.05), hand2: (-0.26, 0.84), foot2: (-0.10, 0.05)),
                                  P(0, 0.86, hand: (0.78, 1.40), foot: (0.24, 0.07), hand2: (-0.78, 1.40), foot2: (-0.24, 0.07)),
                                  P(0, 0.82, hand: (0.30, 1.80), foot: (0.40, 0.05), hand2: (-0.30, 1.80), foot2: (-0.40, 0.05))], beat: 0.4, front: true)
        m["burpee"] = .init([P(0, 0.90, hand: (0.06, 1.90), foot: (0, 0.05)),
                             P(-0.28, 0.40, lean: 62, hand: (0.34, 0.04), foot: (0, 0.05)),
                             high], beat: 0.9)

        // Band
        m["bandRow"] = .init([P(0, 0.90, hand: (0.56, 1.20), foot: (0, 0.05)), P(0, 0.90, lean: -3, hand: (0.10, 1.10), foot: (0, 0.05))],
                             props: [.band(1.0, 1.2)])
        m["bandPress"] = .init([P(0, 0.90, hand: (0.14, 1.22), foot: (0.06, 0.05), foot2: (-0.18, 0.05)), P(0, 0.90, lean: 3, hand: (0.58, 1.30), foot: (0.06, 0.05), foot2: (-0.18, 0.05))],
                               props: [.band(-0.8, 1.25)])
        m["bandPullApart"] = .init([P(0, 0.90, hand: (0.20, 1.22), foot: (0.12, 0.05), hand2: (-0.20, 1.22), foot2: (-0.12, 0.05)),
                                    P(0, 0.90, hand: (0.70, 1.34), foot: (0.12, 0.05), hand2: (-0.70, 1.34), foot2: (-0.12, 0.05))],
                                   props: [.bandBetweenHands], front: true)
        m["bandShoulderPress"] = .init([P(0, 0.90, hand: (0.16, 1.40), foot: (0, 0.05)), P(0, 0.90, hand: (0.04, 1.90), foot: (0, 0.05))],
                                       props: [.bandFromFloor])
        m["bandCurl"] = .init([stand, curled], props: [.bandFromFloor])
        m["bandPushdown"] = .init([P(-0.02, 0.89, lean: 8, hand: (0.27, 1.26), foot: (0, 0.05)), P(-0.02, 0.89, lean: 8, hand: (0.16, 0.80), foot: (0, 0.05))],
                                  props: [.band(0.62, 2.0)])
        m["bandDeadlift"] = .init([P(-0.28, 0.84, lean: 72, hand: (0.12, 0.42), foot: (0, 0.05)), P(0, 0.90, hand: (0.12, 0.81), foot: (0, 0.05))],
                                  props: [.bandFromFloor])
        m["bandSideWalk"] = .init([P(-0.06, 0.82, hand: (0.10, 1.12), foot: (0.06, 0.05), hand2: (-0.22, 1.12), foot2: (-0.20, 0.05)),
                                   P(0.04, 0.80, hand: (0.20, 1.10), foot: (0.40, 0.05), hand2: (-0.12, 1.10), foot2: (-0.20, 0.05))],
                                  props: [.bandAroundAnkles], beat: 0.8, front: true)

        // Rings
        m["ringRow"] = .init([P(0.054, 0.547, lean: -55, hand: (-0.22, 1.36), foot: (0.75, 0.06), toe: 70),
                              P(0.181, 0.692, lean: -42, hand: (-0.16, 1.34), foot: (0.75, 0.06), toe: 70)], props: [.rings(-0.18)])
        m["ringSquat"] = .init([P(0, 0.90, hand: (0.38, 1.05), foot: (0, 0.05)),
                                P(-0.34, 0.44, lean: 22, hand: (0.34, 1.02), foot: (0, 0.05))], props: [.rings(0.40)])
        m["ringPushUp"] = .init([board(ankle: (-0.86, 0.10), 28, hand: (0.31, 0.15)), board(ankle: (-0.86, 0.10), 6, hand: (0.34, 0.15))],
                                props: [.rings(0.32)])
        let support = P(0, 1.0, hand: (0.06, 0.89), foot: (-0.20, 0.20), toe: -90)
        m["ringSupport"] = .init([support, P(0.01, 1.01, lean: -1, hand: (0.06, 0.89), foot: (-0.19, 0.21), toe: -90)], props: [.rings(0.06)], beat: 2)
        m["ringDip"] = .init([support, P(-0.04, 0.72, lean: 16, hand: (0.06, 0.89), foot: (-0.46, 0.16), toe: -110)], props: [.rings(0.06)], beat: 1.5)
        m["ringFallout"] = .init([board(ankle: (-0.80, 0.10), 40, hand: (0.34, 0.39)), board(ankle: (-0.80, 0.10), 22, hand: (0.95, 0.52))],
                                 props: [.rings(0.60)], beat: 1.6)
        m["ringCurl"] = .init([P(0.149, 0.661, lean: -45, hand: (0.22, 1.37), foot: (0.75, 0.06), toe: 70),
                               P(0.325, 0.796, lean: -30, hand: (0.16, 1.40), foot: (0.75, 0.06), toe: 70)], props: [.rings(0.20)])
        m["ringTriceps"] = .init([board(ankle: (-0.75, 0.10), 50, hand: (0.52, 0.74)), board(ankle: (-0.75, 0.10), 36, hand: (0.54, 0.80))],
                                 props: [.rings(0.52)])

        // Ab wheel and push-up bars
        m["abWheelKnees"] = .init([P(-0.30, 0.50, lean: 70, hand: (0.22, 0.10), foot: (-0.72, 0.06), toe: 180),
                                   P(0.05, 0.31, lean: 98, hand: (1.04, 0.10), foot: (-0.72, 0.06), toe: 180)], props: [.abWheel], beat: 1.7)
        m["abWheelStanding"] = .init([P(-0.62, 0.90, lean: 135, hand: (-0.10, 0.10), foot: (-0.86, 0.10), toe: -30),
                                      board(ankle: (-0.86, 0.10), 5, hand: (0.99, 0.10))], props: [.abWheel], beat: 1.9)
        m["barPushUp"] = .init([board(ankle: (-0.86, 0.10), 28, hand: (0.32, 0.14)), board(ankle: (-0.86, 0.10), 4, hand: (0.34, 0.14))],
                               props: [.pushUpBars])
        m["barPikePushUp"] = .init([P(-0.20, 0.83, lean: 108, hand: (0.27, 0.14), foot: (-0.62, 0.10), toe: -50),
                                    P(-0.17, 0.82, lean: 138, hand: (0.27, 0.14), foot: (-0.62, 0.10), toe: -50)], props: [.pushUpBars])
        m["barLSit"] = .init([P(0, 0.255, hand: (0.06, 0.14), foot: (0.84, 0.30), toe: 60),
                              P(0, 0.260, lean: -2, hand: (0.06, 0.14), foot: (0.84, 0.33), toe: 60)], props: [.pushUpBars], beat: 1.8)

        // Yoga mat
        m["downwardDog"] = .init([P(-0.10, 0.74, lean: 132, hand: (0.58, 0.05), foot: (-0.50, 0.10), toe: -40),
                                  P(-0.12, 0.80, lean: 136, hand: (0.58, 0.05), foot: (-0.50, 0.06), toe: 0)], props: [.mat(-0.72, 0.78)], beat: 2.2)
        m["childsPose"] = .init([P(-0.42, 0.24, lean: 62, hand: (0.32, 0.05), foot: (-0.46, 0.06), toe: 180),
                                 P(-0.42, 0.24, lean: 100, hand: (0.58, 0.05), foot: (-0.46, 0.06), toe: 180)], props: [.mat(-0.72, 0.78)], beat: 2.2)
        m["forwardFold"] = .init([P(-0.35, 0.12, lean: 5, hand: (0.10, 0.22), foot: (0.49, 0.08), toe: 85),
                                  P(-0.35, 0.12, lean: 62, hand: (0.46, 0.20), foot: (0.49, 0.08), toe: 85)], props: [.mat(-0.62, 0.78)], beat: 2.2)
        m["warriorTwo"] = .init([P(-0.08, 0.68, hand: (0.48, 1.13), foot: (0.46, 0.05), hand2: (-0.64, 1.13), foot2: (-0.66, 0.05)),
                                 P(0, 0.58, hand: (0.56, 1.03), foot: (0.46, 0.05), hand2: (-0.56, 1.03), foot2: (-0.66, 0.05))],
                                props: [.mat(-0.80, 0.80)], beat: 2.2)
        m["boatPose"] = .init([P(0, 0.12, lean: -20, hand: (0.32, 0.38), foot: (0.52, 0.06), toe: 0),
                               P(0, 0.12, lean: -35, hand: (0.28, 0.52), foot: (0.62, 0.67), toe: 75)], props: [.mat(-0.62, 0.78)], beat: 2)

        // Gravel bike: eight positions around the crank, the far foot half a turn behind
        func ride(_ hx: Double, _ hy: Double, lean: Double) -> [FigurePose] {
            (0..<8).map { step in
                let a = -Double(step) / 8 * 2 * .pi
                func pedal(_ angle: Double) -> (Double, Double) {
                    (BikeShape.bottom.x + BikeShape.crank * cos(angle),
                     BikeShape.bottom.y + BikeShape.crank * sin(angle) + BikeShape.ankle)
                }
                return P(hx, hy, lean: lean, hand: (BikeShape.bar.x + 0.01, BikeShape.bar.y + 0.02), foot: pedal(a),
                         foot2: pedal(a + .pi), toe: -8, toe2: -8)
            }
        }
        m["easyRide"] = .init(ride(-0.25, 0.99, lean: 42), props: [.bike], beat: 0.11, cyclic: true)
        m["hillRepeats"] = .init(ride(-0.02, 1.05, lean: 30), props: [.bike], beat: 0.14, cyclic: true)
        m["bikeSprints"] = .init(ride(-0.22, 1.00, lean: 62), props: [.bike], beat: 0.07, cyclic: true)
        return m
    }()
}
