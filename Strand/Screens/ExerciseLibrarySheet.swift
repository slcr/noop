import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// The built-in library as a list to look through or pick from. Shown filtered to the equipment set up for
// the workout plan, because an exercise that needs a tool nobody has is noise.

/// The equipment at home, remembered for the plan and the library.
enum WorkoutEquipmentPrefs {
    static let key = "workoutPlan.equipment"
    static let defaultValue = "bodyweight,wallBars,dumbbells,band,rings,abWheel,pushUpBars,yogaMat,gravelBike"

    /// What is set up right now, for code outside a view.
    static var current: Set<ExerciseEquipment> { decode(UserDefaults.standard.string(forKey: key) ?? defaultValue) }

    static func decode(_ raw: String) -> Set<ExerciseEquipment> {
        Set(raw.split(separator: ",").compactMap { ExerciseEquipment(rawValue: String($0)) }).union([.bodyweight])
    }

    static func encode(_ set: Set<ExerciseEquipment>) -> String {
        ExerciseEquipment.allCases.filter { set.contains($0) }.map(\.rawValue).joined(separator: ",")
    }
}

/// Tappable chips, one per tool. Body weight is always there, so it is not offered as a choice.
struct EquipmentPicker: View {
    @AppStorage(WorkoutEquipmentPrefs.key) private var raw = WorkoutEquipmentPrefs.defaultValue

    var body: some View {
        let owned = WorkoutEquipmentPrefs.decode(raw)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(ExerciseEquipment.allCases.filter { $0 != .bodyweight }, id: \.self) { tool in
                let on = owned.contains(tool)
                Button {
                    raw = WorkoutEquipmentPrefs.encode(on ? owned.subtracting([tool]) : owned.union([tool]))
                } label: {
                    Label(tool.displayName, systemImage: on ? "checkmark" : tool.symbol)
                        .font(StrandFont.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(on ? StrandPalette.accent : StrandPalette.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(on ? StrandPalette.accent.opacity(0.12) : NoopVisualStyle.inset))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
    }
}

struct ExerciseLibrarySheet: View {
    /// Handed the picked exercise. Nil when the library is only being looked through.
    var onPick: ((CatalogExercise) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @AppStorage(WorkoutEquipmentPrefs.key) private var equipmentRaw = WorkoutEquipmentPrefs.defaultValue
    @State private var query = ""
    @State private var onlyMine = true
    @State private var choosingEquipment = false
    @State private var explaining: ExerciseDetailTarget?

    private var matches: [CatalogExercise] {
        let owned = WorkoutEquipmentPrefs.decode(equipmentRaw)
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return ExerciseCatalog.all.filter { exercise in
            (!onlyMine || exercise.isAvailable(with: owned))
                && (text.isEmpty || exercise.displayName.localizedStandardContains(text)
                    || exercise.primary.displayName.localizedStandardContains(text))
        }
    }

    var body: some View {
        ScreenScaffold(title: "Exercises",
                       subtitle: onPick == nil ? "Tap one to see how it is done." : "Pick one, or tap the info button to see how it is done.",
                       lazy: true, isSheet: true, onClose: { dismiss() }) {
            TextField("Search by name or muscle", text: $query)
                .textFieldStyle(.plain)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().fill(NoopVisualStyle.inset))
            Toggle("Only what my equipment allows", isOn: $onlyMine)
                .toggleStyle(.switch)
                .tint(StrandPalette.accent)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
            if onlyMine { equipmentCard }
            ForEach(ExercisePattern.allCases, id: \.self) { pattern in
                let group = matches.filter { $0.pattern == pattern }
                if !group.isEmpty {
                    Text(pattern.displayName).strandOverline().padding(.top, 8)
                    NoopCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(group) { exercise in
                                row(exercise)
                                if exercise.id != group.last?.id {
                                    Divider().overlay(StrandPalette.hairline).padding(.leading, 84)
                                }
                            }
                        }
                    }
                }
            }
            if matches.isEmpty {
                Text("Nothing matches. You can always type your own exercise.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 520, height: 720)
        #endif
        .background(StrandPalette.surfaceBase)
        .sheet(item: $explaining) { ExerciseDetailSheet(name: $0.name) }
    }

    /// What "my equipment" means, right where the filter is, and the place to change it.
    private var equipmentCard: some View {
        let owned = WorkoutEquipmentPrefs.decode(equipmentRaw).subtracting([.bodyweight])
        return NoopCard {
            VStack(alignment: .leading, spacing: 14) {
                Button { withAnimation(StrandMotion.interactive) { choosingEquipment.toggle() } } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Your equipment").font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                            Text(verbatim: owned.isEmpty ? ExerciseEquipment.bodyweight.displayName
                                : ExerciseEquipment.allCases.filter { owned.contains($0) }.map(\.displayName).joined(separator: ", "))
                                .font(StrandFont.caption)
                                .foregroundStyle(StrandPalette.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(StrandFont.glyph(12, weight: .semibold))
                            .foregroundStyle(StrandPalette.textTertiary)
                            .rotationEffect(.degrees(choosingEquipment ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if choosingEquipment { EquipmentPicker() }
            }
        }
    }

    private func row(_ exercise: CatalogExercise) -> some View {
        HStack(spacing: 12) {
            Button {
                if let onPick {
                    onPick(exercise)
                    dismiss()
                } else {
                    explaining = ExerciseDetailTarget(name: exercise.displayName)
                }
            } label: {
                HStack(spacing: 12) {
                    ExerciseThumbnail(name: exercise.displayName)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exercise.displayName)
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .multilineTextAlignment(.leading)
                        Text(exercise.primary.displayName)
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if onPick != nil {
                Button { explaining = ExerciseDetailTarget(name: exercise.displayName) } label: {
                    Image(systemName: "info.circle")
                        .font(StrandFont.glyph(17, weight: .regular))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("How it is done")
            }
        }
        .padding(.horizontal, NoopMetrics.cardPadding)
        .padding(.vertical, 8)
    }
}

extension ExercisePattern {
    var displayName: String {
        switch self {
        case .squat: return String(localized: "Knee bends")
        case .hinge: return String(localized: "Hips and hamstrings")
        case .push: return String(localized: "Push muscles")
        case .pull: return String(localized: "Pull muscles")
        case .core: return String(localized: "Trunk muscles")
        case .arms: return String(localized: "Arm muscles")
        case .shoulders: return String(localized: "Shoulder muscles")
        case .calves: return String(localized: "Calves")
        case .cardio: return String(localized: "Get the heart going")
        case .mobility: return String(localized: "Mobility")
        case .ride: return String(localized: "On the bike")
        }
    }
}
