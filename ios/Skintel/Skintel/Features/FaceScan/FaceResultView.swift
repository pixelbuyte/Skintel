import SkintelCore
import SwiftUI

/// The face map with the 7-day check (canvas screen 5), in the light chemist look: a porcelain
/// hero with one map, the person's own Day 1 photo with the canonical mesh fitted over it, the
/// zone glow and the AI's marked spots, or the turnable 3D model ("Photo · 3D"), both mirrored
/// like a selfie; day buttons; what the scan counted (breakouts, clogged pores, red and brown
/// marks) against Day 1 with a bar per day; what changed since the scan before; rings; the
/// insight; zones that open to their six readings; what Skinstel suggests; the person's goals
/// with Ask; tonight's routine; the report; the history. Readings are words and glyphs, never
/// raw scores or percentages (PRO-SPEC §6); counts are counts. No shine anywhere (founder,
/// Dec 2026: a photo's shine shows the room's light, not the skin).
///
/// With `onUnlock` (no Skintel+, e.g. the free scan's real Day 1 map), the week is locked: the
/// rings card becomes the locked 7-day check, and the routine, the scan actions and Ask stay
/// hidden. Without it, the same cycle shows unlocked.
struct FaceResultView: View {
    let calibration: FaceCalibration
    let routine: FaceRoutine?
    /// The scan action to offer today ("Take today's photo", "Final sweep"), or nil.
    let nextAction: String?
    let onNext: () -> Void
    /// Opens Ask with this question in the composer: a goal's question, or the general one.
    let onAsk: ((String) -> Void)?
    let onClose: () -> Void
    /// Not Skintel+ only: opens the Skintel+ wall from the locked 7-day check.
    var onUnlock: (() -> Void)? = nil
    /// The Day 1 front photo (JPEG, on this phone only). With it the hero opens on the photo. It
    /// is deleted with the Day 1 crops when the report is written, so the report map opens on 3D.
    var photo: Data? = nil
    /// The questionnaire's answers: the goals and "Anything you want to know?" picks.
    var answers: FaceAnswers? = nil
    /// Back to the questions with the saved answers, from "For your goals · Edit"; nil hides Edit.
    var onEditGoals: (() -> Void)? = nil

    @State private var selected: Int?
    /// The hero toggle; nil until the person picks, so it follows whether a photo exists.
    @State private var show3D: Bool?
    /// Zone rows opened to their five readings.
    @State private var openZones: Set<FaceZone> = []

    private var showsPhoto: Bool { photo != nil && !(show3D ?? false) }

    private var isFree: Bool { onUnlock != nil }

    /// Ask is offered where it was before: not on the free (locked) map, and only with a handler.
    private var askable: Bool { !isFree && onAsk != nil }

    private var scans: [FaceScanEntry] { calibration.scans }
    private var index: Int {
        guard !scans.isEmpty else { return 0 }
        return min(selected ?? scans.count - 1, scans.count - 1)
    }
    private var entry: FaceScanEntry? { scans.isEmpty ? nil : scans[index] }

    private var goals: [FaceGoal] { FaceGoal.goals(in: answers) }
    private var knows: [FaceKnow] { FaceQuestions.know(in: answers) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                VStack(spacing: 14) {
                    if let totals = spotTotals { spotsCard(totals) }
                    if let since = changesSinceLast { changesCard(since.day, since.changes) }
                    if let onUnlock { lockedWeekCard(unlock: onUnlock) } else { ringsCard }
                    insightCard
                    zonesCard
                    if let tips = suggestions { tipsCard(tips) }
                    if showsGoalsCard { goalsCard }
                    if let report = calibration.latestReport?.report { reportCard(report) }
                    if !isFree, let routine, !(routine.pm.isEmpty && routine.am.isEmpty) { routineCard(routine) }
                    if !isFree, let nextAction { SKButton(title: nextAction, systemImage: "faceid") { onNext() } }
                    if !isFree, let onAsk {
                        SKButton(title: "Ask Skinstel about this scan", kind: nextAction == nil ? .primary : .secondary) {
                            onAsk(FaceGoal.askPrompt(for: goals))
                        }
                    }
                    historyCard
                    Text("\(FaceScanResult.defaultDisclaimer) Photos are read, then deleted.")
                        .font(SKFont.caption).foregroundStyle(SKColor.muted).multilineTextAlignment(.center)
                }
                .skPagePadding()
                .padding(.top, SKSpace.lg)
                .padding(.bottom, 30)
            }
        }
        .skPageBackground()
        .ignoresSafeArea(edges: .top)
    }

    // MARK: Hero

    private var levels: FaceZoneLevels { FaceZoneLevels(result: entry?.result) }

    /// The selected scan's marked spots, per zone (baseline and final reads carry them).
    private var regions: [FaceZone: [FaceRegion]] {
        var out: [FaceZone: [FaceRegion]] = [:]
        for zone in entry?.result.zones ?? [] where !zone.regions.isEmpty {
            out[zone.zone, default: []] += zone.regions
        }
        return out
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: onClose) {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Back")
                Spacer()
                Text("FACE SCAN").font(SKFont.mono(12)).tracking(1.5).foregroundStyle(SKColor.clayTileFg)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, SKSpace.sm)
            VStack(alignment: .leading, spacing: SKSpace.xs) {
                Text("YOUR SKIN MAP · DAY \(index + 1) OF 7").font(SKFont.label).tracking(1.5).foregroundStyle(SKColor.primary)
                Text(insight.title).font(SKFont.pageTitle).foregroundStyle(SKColor.ink).accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, SKSpace.xl)
            .padding(.top, 14)

            if photo != nil {
                heroToggle
                    .padding(.horizontal, SKSpace.xl)
                    .padding(.top, SKSpace.md)
            }

            Group {
                if showsPhoto, let photo {
                    FacePhotoMap(photo: photo, levels: levels, labels: labels,
                                 regions: entry?.stage == .baseline ? regions : [:])
                        .clipShape(RoundedRectangle(cornerRadius: SKRadius.card, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: SKRadius.card, style: .continuous).stroke(SKColor.line, lineWidth: 1))
                        .padding(.horizontal, SKSpace.md)
                        .padding(.vertical, SKSpace.sm)
                } else {
                    FaceMeshView(mode: .result, levels: levels, labels: labels, zoom: 0.31)
                }
            }
            .frame(height: 330)
            .frame(maxWidth: SKLayout.readableWidth)
            .frame(maxWidth: .infinity)

            Text("Mirrored, like a selfie")
                .font(SKFont.caption).foregroundStyle(SKColor.muted)
                .frame(maxWidth: .infinity)
                .padding(.bottom, SKSpace.md)

            VStack(spacing: 10) {
                ZStack {
                    Rectangle().fill(SKColor.ink.opacity(0.12)).frame(height: 2).padding(.horizontal, 18)
                    HStack {
                        ForEach(1...7, id: \.self) { n in
                            dayButton(n)
                            if n < 7 { Spacer(minLength: 0) }
                        }
                    }
                }
                HStack {
                    Text(showsPhoto ? "Tap a day" : "Tap a day · drag the face to turn it")
                    Spacer()
                    Text("◆ = unlock day").font(SKFont.label).foregroundStyle(SKColor.clayTileFg)
                }
                .font(SKFont.caption).foregroundStyle(SKColor.muted)
            }
            .padding(.horizontal, 18)
        }
        .padding(.top, 54)
        .padding(.bottom, 22)
        .foregroundStyle(SKColor.ink)
        .background { heroBackground }
    }

    /// Porcelain with a soft clay wash, a rose blush at the foot and a hairline edge.
    private var heroBackground: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: SKRadius.sheet, bottomTrailingRadius: SKRadius.sheet)
        return ZStack {
            shape.fill(SKColor.cream)
            shape.fill(LinearGradient(colors: [SKColor.blush, .clear, SKColor.rose.opacity(0.35)],
                                      startPoint: .top, endPoint: .bottom))
            shape.stroke(SKColor.line, lineWidth: 1)
        }
    }

    /// "Photo · 3D": their own Day 1 photo with the mesh and glow, or the turnable 3D model.
    private var heroToggle: some View {
        HStack(spacing: 0) {
            toggleButton("Photo", on: showsPhoto) { show3D = false }
            toggleButton("3D", on: !showsPhoto) { show3D = true }
        }
        .padding(3)
        .background(SKColor.neutralChip, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map view")
    }

    private func toggleButton(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(SKAnimation.ios(0.3)) { action() }
            Haptics.selection()
        } label: {
            Text(title)
                .font(SKFont.sans(13, weight: .semibold, relativeTo: .footnote))
                .foregroundStyle(on ? SKColor.ink : SKColor.muted)
                .frame(minWidth: 64, minHeight: 32)
                .background(on ? SKColor.cream : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }

    private func dayButton(_ n: Int) -> some View {
        let unlock = [1, 3, 5, 7].contains(n)
        let has = n <= scans.count
        let on = has && n - 1 == index
        let past = has && !on
        return Button {
            withAnimation(SKAnimation.ios(0.3)) { selected = n - 1 }
            Haptics.selection()
        } label: {
            Text(unlock ? "\(n)◆" : "\(n)")
                .font(SKFont.mono(13))
                .foregroundStyle(on || past ? SKColor.cream : SKColor.muted)
                .frame(width: 44, height: 44)
                .background(on ? SKColor.ink : past ? SKColor.primary : SKColor.cream, in: Circle())
                .overlay(Circle().stroke(on ? SKColor.ink : unlock ? SKColor.primary : SKColor.line,
                                         lineWidth: on ? 2 : unlock ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .disabled(!has)
        .accessibilityLabel("Day \(n)")
        .accessibilityValue(has ? (on ? "Showing" : "Scanned") : "Not scanned yet")
    }

    // MARK: Zones

    /// Display order and label sides, mirrored like a selfie: the person's left cheek is on the
    /// screen's left, their right cheek on the screen's right.
    private static let zoneOrder: [(zone: FaceZone, side: FaceMeshLabel.Side, y: CGFloat)] = [
        (.forehead, .leading, 0.17), (.nose, .trailing, 0.36), (.leftCheek, .leading, 0.56),
        (.rightCheek, .trailing, 0.66), (.chin, .leading, 0.86),
    ]

    /// Each zone's label on the map: what was counted there first ("3 BREAKOUTS"), then "CLEAR",
    /// then its strongest reading ("CLOGGED PORES · SOME"). A zone that was not read has none.
    private var labels: [FaceMeshLabel] {
        Self.zoneOrder.compactMap { item -> FaceMeshLabel? in
            guard let z = entry?.result.zone(item.zone) else { return nil }
            let band = z.topFinding.map { FaceCalibration.band($0.score) }
            let value: String
            let hot: Bool
            if let top = FaceZoneWords.counted(z, limit: 1).first {
                value = top.kind.phrase(top.count).uppercased()
                hot = top.count >= 3 || band == .noticeable
            } else if z.isClear {
                value = "CLEAR"
                hot = false
            } else if let top = z.topFinding, let band {
                value = "\(top.metric.label) · \(band.label)".uppercased()
                hot = band == .noticeable
            } else {
                return nil
            }
            return FaceMeshLabel(zone: item.zone, title: item.zone.label.uppercased(), value: value,
                                 side: item.side, y: item.y, hot: hot)
        }
    }

    private var zonesCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.zoneOrder.enumerated()), id: \.offset) { i, item in
                zoneRow(item.zone)
                if i < Self.zoneOrder.count - 1 { Divider().overlay(SKColor.line) }
            }
        }
        .padding(.horizontal, SKSpace.lg).padding(.vertical, SKSpace.xs)
        .background(SKColor.cream, in: RoundedRectangle(cornerRadius: SKRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SKRadius.card, style: .continuous).stroke(SKColor.line, lineWidth: 1))
        .skCardShadow()
    }

    /// The zone, what was counted there or its finding (glyph + words), and the AI's note for it
    /// (or the change since Day 1 when there is no note). A tap opens the six readings.
    private func zoneRow(_ zone: FaceZone) -> some View {
        let result = entry?.result
        let zoneResult = result?.zone(zone)
        let trend = zoneTrend(zone, metric: zoneResult?.topFinding?.metric)
        let note = zoneResult?.note
        let open = openZones.contains(zone)
        let tag = zoneTag(zoneResult)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(SKAnimation.ios(0.3)) {
                    if open { openZones.remove(zone) } else { openZones.insert(zone) }
                }
                Haptics.selection()
            } label: {
                VStack(alignment: .leading, spacing: SKSpace.xs) {
                    HStack {
                        Text(zone.label).font(SKFont.sans(15, weight: .semibold, relativeTo: .body)).foregroundStyle(SKColor.ink)
                        Spacer()
                        if zoneResult != nil {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(SKColor.muted)
                                .rotationEffect(.degrees(open ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                    }
                    HStack(spacing: 6) {
                        Image(systemName: tag.glyph).font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                        Text(tag.text).font(SKFont.sans(13, weight: .medium, relativeTo: .footnote))
                    }
                    .foregroundStyle(tag.color)
                    Text(note ?? trend.text)
                        .font(SKFont.sans(13, relativeTo: .footnote))
                        .foregroundStyle(note == nil && trend.calmer ? SKColor.goodFg : SKColor.muted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, SKSpace.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(zoneResult == nil)
            .accessibilityElement(children: .combine)
            .accessibilityValue(zoneResult == nil ? "" : open ? "Open" : "Closed")
            .accessibilityHint(zoneResult == nil ? "" : "Shows what was counted and each reading for this zone")

            if open, let zoneResult {
                readings(zoneResult, trend: note == nil ? nil : trend.text)
                    .transition(.opacity)
            }
        }
    }

    /// What was counted in the zone, then six small bars, one per reading, each with a glyph and
    /// a word. Never a score.
    private func readings(_ zone: FaceZoneResult, trend: String?) -> some View {
        VStack(alignment: .leading, spacing: SKSpace.sm) {
            if !zone.counts.isEmpty {
                let counted = FaceZoneWords.counted(zone, limit: FaceSpotKind.allCases.count)
                Text(counted.isEmpty ? "Counted here: none"
                                     : "Counted here: " + counted.map { $0.kind.phrase($0.count) }.joined(separator: ", "))
                    .font(SKFont.sans(13, weight: .medium, relativeTo: .footnote))
                    .foregroundStyle(counted.isEmpty ? SKColor.goodFg : SKColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(FaceMetric.allCases) { metric in
                let band = zone.scores[metric].map { FaceCalibration.band($0) }
                let word = bandWord(band)
                HStack(spacing: SKSpace.md) {
                    Text(metric.label).font(SKFont.sans(14, relativeTo: .subheadline)).foregroundStyle(SKColor.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    levelBar(band)
                    HStack(spacing: 5) {
                        Image(systemName: word.glyph).font(.system(size: 11, weight: .semibold))
                        Text(word.text).font(SKFont.sans(13, weight: .medium, relativeTo: .footnote))
                    }
                    .foregroundStyle(word.color)
                    .frame(minWidth: 104, alignment: .leading)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(metric.label)
                .accessibilityValue(word.text)
            }
            if let trend {
                Text(trend).font(SKFont.caption).foregroundStyle(SKColor.muted)
            }
        }
        .padding(.bottom, SKSpace.md)
    }

    /// Two segments: none lit for None, one for Some, both for Noticeable.
    private func levelBar(_ band: FaceCalibration.Band?) -> some View {
        let level = band.map { FaceZoneLevels.level(for: $0) } ?? 0
        return HStack(spacing: 3) {
            Capsule().fill(level >= 1 ? SKColor.primary : SKColor.line).frame(width: 16, height: 6)
            Capsule().fill(level >= 2 ? SKColor.primary : SKColor.line).frame(width: 16, height: 6)
        }
        .accessibilityHidden(true)
    }

    private struct Word {
        let glyph: String
        let text: String
        let color: Color
    }

    /// None / Some / Noticeable as colour, glyph and word.
    private func bandWord(_ band: FaceCalibration.Band?) -> Word {
        switch band {
        case .clear?: Word(glyph: "circle", text: "None", color: SKColor.goodFg)
        case .mild?: Word(glyph: "circle.lefthalf.filled", text: "Some", color: SKColor.primary)
        case .noticeable?: Word(glyph: "circle.fill", text: "Noticeable", color: SKColor.cautionFg)
        case nil: Word(glyph: "minus", text: "Not read", color: SKColor.muted)
        }
    }

    /// The zone's headline: what was counted ("3 breakouts · 1 red mark"), else "Clear", else its
    /// strongest reading ("Clogged pores · Some"). A counted spot is never coloured as clear.
    private func zoneTag(_ zone: FaceZoneResult?) -> Word {
        guard let zone else { return Word(glyph: "minus", text: "Not read", color: SKColor.muted) }
        let counted = FaceZoneWords.counted(zone, limit: 2)
        let band = zone.topFinding.map { FaceCalibration.band($0.score) } ?? .clear
        if !counted.isEmpty {
            let word = bandWord(band == .clear ? .mild : band)
            return Word(glyph: word.glyph, text: counted.map { $0.kind.phrase($0.count) }.joined(separator: " · "),
                        color: word.color)
        }
        if zone.isClear { return Word(glyph: "checkmark.circle", text: "Clear", color: SKColor.goodFg) }
        guard let top = zone.topFinding else { return Word(glyph: "minus", text: "Not read", color: SKColor.muted) }
        let word = bandWord(FaceCalibration.band(top.score))
        return Word(glyph: word.glyph, text: "\(top.metric.label) · \(word.text)", color: word.color)
    }

    /// The zone against Day 1: by count when both reads counted it ("2 fewer spots than Day 1"),
    /// else by band.
    private func zoneTrend(_ zone: FaceZone, metric: FaceMetric?) -> (text: String, calmer: Bool) {
        if index > 0, let then = scans.first?.result.zone(zone)?.spotCount(),
           let now = entry?.result.zone(zone)?.spotCount() {
            let delta = now - then
            if delta < 0 { return ("\(-delta) fewer \(delta == -1 ? "spot" : "spots") than Day 1", true) }
            if delta > 0 { return ("\(delta) more \(delta == 1 ? "spot" : "spots") than Day 1", false) }
            return ("Same count as Day 1", false)
        }
        return trendText(zone, metric: metric)
    }

    /// The selected scan against Day 1, by band so it never implies more precision than it has.
    private func trendText(_ zone: FaceZone, metric: FaceMetric?) -> (text: String, calmer: Bool) {
        guard index > 0, let metric, let first = scans.first?.result.score(metric, in: zone),
              let now = entry?.result.score(metric, in: zone) else { return ("Day 1 baseline", false) }
        let a = FaceZoneLevels.level(for: FaceCalibration.band(first))
        let b = FaceZoneLevels.level(for: FaceCalibration.band(now))
        if b < a { return ("Calmer than Day 1", true) }
        if b > a { return ("More than Day 1", false) }
        return ("Same as Day 1", false)
    }

    // MARK: Suggestions

    /// The tips of the newest scan that has any; nil (no card) when none does.
    /// The newest tips, held to the Q5 locks: the photo reads that write tips never see the answers.
    /// Skin medicine means a gentle routine only, so no tips; otherwise (or with no answers yet) any
    /// tip naming a retinoid or salicylic acid is dropped.
    private var suggestions: [FaceTip]? {
        guard let tips = scans.last(where: { !$0.result.tips.isEmpty })?.result.tips, !tips.isEmpty else { return nil }
        if answers?.locks.contains(.skinMedicine) == true { return nil }
        let kept = tips.filter { tip in
            let text = "\(tip.title) \(tip.why)".lowercased()
            return !Self.lockedActiveWords.contains { text.contains($0) }
        }
        return kept.isEmpty ? nil : kept
    }

    private static let lockedActiveWords = ["retin", "adapalene", "tretinoin", "salicylic", "bha"]

    private func tipsCard(_ tips: [FaceTip]) -> some View {
        SKCard {
            VStack(alignment: .leading, spacing: SKSpace.md) {
                Text("WHAT SKINSTEL SUGGESTS").font(SKFont.label).tracking(1).foregroundStyle(SKColor.primary)
                ForEach(Array(tips.enumerated()), id: \.offset) { i, tip in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(i + 1)").font(SKFont.sans(12, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(SKColor.clayTileFg)
                            .frame(width: 24, height: 24)
                            .background(SKColor.clayTileBg, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tip.title).font(SKFont.sans(15, weight: .semibold, relativeTo: .body)).foregroundStyle(SKColor.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if !tip.why.isEmpty {
                                Text(tip.why).font(SKFont.secondary).foregroundStyle(SKColor.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let about = Self.tipSubject(tip) {
                                Text(about.uppercased()).font(SKFont.label).tracking(1).foregroundStyle(SKColor.clayTileFg)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// "Chin · Breakouts", from what the tip links to.
    private static func tipSubject(_ tip: FaceTip) -> String? {
        let parts = [tip.zone?.label, tip.metric?.label].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Goals

    private var showsGoalsCard: Bool { !goals.isEmpty || (askable && !knows.isEmpty) }

    private var goalsCard: some View {
        SKCard {
            VStack(alignment: .leading, spacing: SKSpace.md) {
                HStack {
                    Text(goals.isEmpty ? "YOUR QUESTIONS" : "FOR YOUR GOALS").font(SKFont.label).tracking(1)
                        .foregroundStyle(SKColor.primary)
                    Spacer(minLength: SKSpace.sm)
                    if let onEditGoals {
                        Button("Edit", action: onEditGoals)
                            .font(SKFont.sans(14, weight: .semibold, relativeTo: .subheadline))
                            .foregroundStyle(SKColor.primary)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Edit your answers")
                    }
                }
                ForEach(goals) { goal in
                    HStack(alignment: .center, spacing: SKSpace.md) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(goal.label).font(SKFont.sans(15, weight: .semibold, relativeTo: .body)).foregroundStyle(SKColor.ink)
                            if let line = mapLine(for: goal) {
                                Text(line).font(SKFont.secondary).foregroundStyle(SKColor.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        if askable {
                            askChip("Ask Skinstel", label: "Ask Skinstel about \(goal.label.lowercased())") {
                                onAsk?(goal.askPrompt)
                            }
                        }
                    }
                }
                if askable && !knows.isEmpty {
                    if !goals.isEmpty { Divider().overlay(SKColor.line) }
                    ChipFlow(spacing: SKSpace.sm) {
                        ForEach(knows, id: \.label) { item in
                            askChip(item.label, label: "Ask Skinstel: \(item.label)") { onAsk?(item.prompt) }
                        }
                    }
                }
            }
        }
    }

    private func askChip(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "bubble.left").font(.system(size: 11, weight: .semibold))
                Text(title).font(SKFont.sans(13, weight: .semibold, relativeTo: .footnote))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(SKColor.primary)
            .padding(.horizontal, SKSpace.md)
            .padding(.vertical, 7)
            .background(SKColor.blush, in: Capsule())
            .overlay(Capsule().stroke(SKColor.primary.opacity(0.3), lineWidth: 1))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(SKPressStyle())
        .accessibilityLabel(label)
    }

    /// What the map shows for a goal, in words: by count when the scan counted it ("Breakouts: 3,
    /// most on your chin"), else by reading ("Redness: Some on your nose"). Nil when the goal is
    /// not about one reading, or the selected scan did not read it.
    private func mapLine(for goal: FaceGoal) -> String? {
        guard let metric = goal.metric, let result = entry?.result else { return nil }
        let kinds = Set(FaceSpotKind.allCases.filter { $0.metric == metric })
        if !kinds.isEmpty, let total = result.spotCount(kinds) {
            guard total > 0 else { return "\(metric.label): none counted on your map" }
            let pattern = FaceCalibration.classifyBreakouts(perZone: FaceZoneWords.perZone(result, kinds), scans: 1)
            guard let top = pattern.zones.first else { return "\(metric.label): \(total)" }
            return pattern.zones.count == 1 ? "\(metric.label): \(total), all on \(Self.place(top))"
                                            : "\(metric.label): \(total), most on \(Self.place(top))"
        }
        var read = false
        var showing: [(zone: FaceZone, score: Int)] = []
        for item in Self.zoneOrder {
            guard let score = result.score(metric, in: item.zone) else { continue }
            read = true
            if score >= FaceCalibration.someFrom { showing.append((item.zone, score)) }
        }
        guard read else { return nil }
        guard let top = showing.max(by: { $0.score < $1.score }) else { return "\(metric.label): none showing on your map" }
        let band = FaceCalibration.band(top.score)
        let places = showing
            .filter { FaceCalibration.band($0.score) == band }
            .sorted { $0.score > $1.score }
            .prefix(2)
            .map { Self.place($0.zone) }
        return "\(metric.label): \(band.label) on \(places.joined(separator: " and "))"
    }

    private static func place(_ zone: FaceZone) -> String {
        switch zone {
        case .forehead: "your forehead"
        case .nose: "your nose"
        case .leftCheek: "your left cheek"
        case .rightCheek: "your right cheek"
        case .chin: "your chin"
        }
    }

    // MARK: Rings

    private struct Ring { let milestone: FaceCalibration.Milestone; let color: Color; let radius: CGFloat }

    private var rings: [Ring] {
        [Ring(milestone: .faceMap, color: SKColor.ink, radius: 58),
         Ring(milestone: .breakoutPattern, color: SKColor.primary, radius: 46),
         Ring(milestone: .rednessBaseline, color: FaceScanColor.ringThree, radius: 34),
         Ring(milestone: .fullReport, color: SKColor.goodFg, radius: 22)]
    }

    private func ringStatus(_ m: FaceCalibration.Milestone) -> String {
        if calibration.isUnlocked(m) { return "READY ✓" }
        let left = calibration.scansToGo(for: m)
        if left == 0 { return m.requiresFinalScan ? "FINAL SWEEP" : "FIRST SWEEP" }
        return left == 1 ? "1 SCAN" : "\(left) SCANS"
    }

    private var ringsCard: some View {
        HStack(spacing: SKSpace.lg) {
            ZStack {
                ForEach(rings, id: \.radius) { ring in
                    Circle().stroke(SKColor.ink.opacity(0.07), lineWidth: 10)
                        .frame(width: ring.radius * 2, height: ring.radius * 2)
                    Circle().trim(from: 0, to: CGFloat(calibration.isUnlocked(ring.milestone) ? 1 : min(calibration.progress(for: ring.milestone), 0.999)))
                        .stroke(ring.color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: ring.radius * 2, height: ring.radius * 2)
                }
            }
            .frame(width: 132, height: 132)
            .accessibilityElement()
            .accessibilityLabel(rings.map { "\($0.milestone.label) \(ringStatus($0.milestone).lowercased())" }.joined(separator: ", "))
            VStack(alignment: .leading, spacing: 9) {
                ForEach(rings, id: \.radius) { ring in
                    HStack(spacing: SKSpace.sm) {
                        RoundedRectangle(cornerRadius: 3).fill(ring.color).frame(width: 10, height: 10)
                        Text(ring.milestone.label).font(SKFont.sans(14, weight: .semibold, relativeTo: .subheadline)).foregroundStyle(SKColor.ink)
                        Spacer(minLength: 0)
                        Text(ringStatus(ring.milestone)).font(SKFont.label)
                            .foregroundStyle(calibration.isUnlocked(ring.milestone) ? SKColor.goodFg : SKColor.muted)
                    }
                }
            }
            .accessibilityHidden(true)
        }
        .padding(SKSpace.lg)
        .background(SKColor.cream, in: RoundedRectangle(cornerRadius: SKRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SKRadius.card, style: .continuous).stroke(SKColor.line, lineWidth: 1))
        .skCardShadow()
    }

    // MARK: Locked week (free scan)

    /// The free scan's stand-in for the rings: the four rings drawn empty around a lock, the
    /// question the week answers, and the way into Skintel+.
    private func lockedWeekCard(unlock: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: SKSpace.lg) {
            HStack(spacing: SKSpace.lg) {
                ZStack {
                    ForEach(rings, id: \.radius) { ring in
                        Circle().stroke(SKColor.ink.opacity(0.07), lineWidth: 10)
                            .frame(width: ring.radius * 2, height: ring.radius * 2)
                    }
                    Image(systemName: "lock.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(SKColor.primary)
                }
                .frame(width: 132, height: 132)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("7-DAY CHECK").font(SKFont.label).tracking(1).foregroundStyle(SKColor.primary)
                    Text("Is your skin getting calmer?")
                        .font(SKFont.sans(17, weight: .semibold, relativeTo: .headline)).foregroundStyle(SKColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Follow it for 7 days with Skintel+")
                        .font(SKFont.secondary).foregroundStyle(SKColor.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            SKButton(title: "Get Skintel+", action: unlock)
        }
        .padding(SKSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SKColor.cream, in: RoundedRectangle(cornerRadius: SKRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SKRadius.card, style: .continuous).stroke(SKColor.line, lineWidth: 1))
        .skCardShadow()
    }

    // MARK: Insight

    private var insight: (kicker: String, title: String, body: String) {
        let count = index + 1
        let summary = entry?.result.summary ?? ""
        if count >= 7, calibration.isUnlocked(.fullReport), let report = calibration.latestReport {
            return ("DAY 7 · FULL REPORT", "Your week, zone by zone.", report.summary.isEmpty ? summary : report.summary)
        }
        if count >= 5, calibration.isUnlocked(.rednessBaseline), let redness = calibration.rednessBaseline {
            var body = "Across five scans your redness was \(redness.label.lowercased())."
            if let steady = calibration.barrierSteady {
                body += steady ? " Your cheeks barely changed, so your barrier looks steady." : " Your cheeks changed from day to day, so your barrier looks less steady."
            }
            return ("DAY 5 · REDNESS BASELINE", redness == .steady ? "Your redness stays steady." : "Your redness comes and goes.", body)
        }
        if count >= 3, calibration.isUnlocked(.breakoutPattern), let pattern = calibration.breakoutPattern {
            return ("DAY 3 · BREAKOUT PATTERN", Self.patternTitle(pattern),
                    [patternBody(pattern), summary].filter { !$0.isEmpty }.joined(separator: " "))
        }
        if count == 1 { return ("DAY 1 · FACE MAP", spotsHeadline ?? "Your first map is ready.", summary) }
        return ("DAY \(count) · DAILY READ", sinceDay1Headline ?? "Day \(count) of your week.", summary)
    }

    /// Day 1's title from what was counted: "3 breakouts, most on your chin."
    private var spotsHeadline: String? {
        guard let result = entry?.result, result.hasCounts else { return nil }
        let raised = result.spotCount([.raisedBlemish]) ?? 0
        let clogged = result.spotCount([.cloggedPore]) ?? 0
        guard raised + clogged > 0 else { return "No breakouts showing." }
        let kind: FaceSpotKind = raised > 0 ? .raisedBlemish : .cloggedPore
        let zones = FaceCalibration.classifyBreakouts(perZone: FaceZoneWords.perZone(result, [kind]), scans: 1).zones
        let lead = kind.phrase(kind == .raisedBlemish ? raised : clogged)
        guard let top = zones.first else { return "\(lead)." }
        return zones.count == 1 ? "\(lead), all on \(Self.place(top))." : "\(lead), most on \(Self.place(top))."
    }

    /// A daily read's title against Day 1, from breakouts and clogged pores together.
    private var sinceDay1Headline: String? {
        guard index > 0, let first = scans.first?.result.spotCount(FaceSpotKind.blemishes),
              let now = entry?.result.spotCount(FaceSpotKind.blemishes) else { return nil }
        switch FaceCalibration.classifySpots(first: first, latest: now) {
        case .fewer: return "Fewer breakouts than Day 1."
        case .same: return "About the same as Day 1."
        case .more: return "More breakouts than Day 1."
        }
    }

    private static func patternTitle(_ pattern: FaceCalibration.BreakoutPattern) -> String {
        switch pattern.area {
        case .few: "Few breakouts so far."
        case .chin: "Breakouts sit on your chin."
        case .cheeks: "Breakouts sit on your cheeks."
        case .tZone: "Breakouts sit on your T-zone."
        case .spread: "Breakouts are spread out."
        }
    }

    /// "Across three scans, most of your breakouts and clogged pores were on your chin and jaw."
    private func patternBody(_ pattern: FaceCalibration.BreakoutPattern) -> String {
        let counted = calibration.spotSeries().count
        let across = "Across \(counted) scans"
        switch pattern.area {
        case .few:
            return "\(across) you had under two breakouts or clogged pores a day."
        case .chin, .cheeks, .tZone:
            let place: String = switch pattern.area {
            case .chin: "your chin and jaw"
            case .cheeks: "your cheeks"
            default: "your forehead and nose"
            }
            return "\(across), most of your breakouts and clogged pores were on \(place)."
        case .spread:
            guard let top = pattern.zones.first else { return "\(across), they were spread across your face." }
            return "\(across), they were spread across your face, with the most on \(Self.place(top))."
        }
    }

    private var insightCard: some View {
        SKCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(insight.kicker).font(SKFont.label).tracking(1).foregroundStyle(SKColor.primary)
                Text(insight.body.isEmpty ? "No read for this day." : insight.body)
                    .font(SKFont.sans(15, relativeTo: .body)).foregroundStyle(SKColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                // Where breakouts sit is the question Skinstel is built for: what they share.
                if askable, index >= 2, let pattern = calibration.breakoutPattern, pattern.area != .few {
                    askChip("Ask what links these", label: "Ask Skinstel what links breakouts in this area") {
                        onAsk?(Self.patternQuestion(pattern))
                    }
                    .padding(.top, SKSpace.xs)
                }
            }
        }
    }

    /// The question Ask opens with from the breakout pattern.
    private static func patternQuestion(_ pattern: FaceCalibration.BreakoutPattern) -> String {
        let place: String = switch pattern.area {
        case .chin: "on my chin and jaw"
        case .cheeks: "on my cheeks"
        case .tZone: "on my forehead and nose"
        case .spread, .few: "across my face"
        }
        return "Most of my breakouts sit \(place). What in my products or habits could they share, going by my face scan?"
    }

    // MARK: Spots

    /// The selected scan's total per kind (nil for a kind it did not count), or nil when it carries
    /// no counts at all (reads from before Dec 2026).
    private var spotTotals: [FaceSpotKind: Int?]? {
        guard let result = entry?.result, result.hasCounts else { return nil }
        var out: [FaceSpotKind: Int?] = [:]
        for kind in FaceSpotKind.allCases { out[kind] = result.spotCount([kind]) }
        return out
    }

    /// The change in one kind since Day 1, when the selected scan is a later one and both counted it.
    private func sinceDay1(_ kind: FaceSpotKind) -> Int? {
        guard index > 0, let then = scans.first?.result.spotCount([kind]),
              let now = entry?.result.spotCount([kind]) else { return nil }
        return now - then
    }

    /// Where the selected scan's breakouts and clogged pores sit, saying what it counts so it never
    /// reads against a title about breakouts alone: "Breakouts and clogged pores: most on your
    /// nose, then your chin."
    private var spotsWhere: String? {
        guard let result = entry?.result, result.hasCounts else { return nil }
        let zones = FaceCalibration.classifyBreakouts(perZone: FaceZoneWords.perZone(result, FaceSpotKind.blemishes), scans: 1).zones
        guard let first = zones.first else { return "No breakouts or clogged pores counted." }
        guard zones.count > 1 else { return "Breakouts and clogged pores: all on \(Self.place(first))." }
        return "Breakouts and clogged pores: most on \(Self.place(first)), then \(Self.place(zones[1]))."
    }

    /// What the scan counted: four tiles with their change since Day 1 (arrow, word and colour),
    /// where breakouts sit, and the week's breakouts and clogged pores, a bar per scan.
    private func spotsCard(_ totals: [FaceSpotKind: Int?]) -> some View {
        SKCard {
            VStack(alignment: .leading, spacing: SKSpace.md) {
                HStack(alignment: .firstTextBaseline) {
                    Text("COUNTED ON DAY \(index + 1)").font(SKFont.label).tracking(1).foregroundStyle(SKColor.primary)
                    Spacer(minLength: SKSpace.sm)
                    if index > 0 { Text("vs Day 1").font(SKFont.caption).foregroundStyle(SKColor.muted) }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: SKSpace.sm), GridItem(.flexible(), spacing: SKSpace.sm)],
                          spacing: SKSpace.sm) {
                    ForEach(FaceSpotKind.allCases) { kind in
                        spotTile(kind, count: totals[kind] ?? nil)
                    }
                }
                if let line = spotsWhere {
                    Text(line).font(SKFont.secondary).foregroundStyle(SKColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let series = calibration.spotSeries(FaceSpotKind.blemishes)
                if series.count >= 2 { weekBars(series) }
            }
        }
    }

    private func spotTile(_ kind: FaceSpotKind, count: Int?) -> some View {
        let delta = sinceDay1(kind)
        return VStack(alignment: .leading, spacing: 3) {
            Text(count.map { "\($0)" } ?? "–")
                .font(SKFont.stat).foregroundStyle(SKColor.ink)
                .contentTransition(.numericText())
            Text(kind.label).font(SKFont.sans(13, weight: .medium, relativeTo: .footnote)).foregroundStyle(SKColor.muted)
            if let delta {
                HStack(spacing: 4) {
                    Image(systemName: delta < 0 ? "arrow.down" : delta > 0 ? "arrow.up" : "equal")
                        .font(.system(size: 10, weight: .bold))
                    Text(delta < 0 ? "\(-delta) fewer" : delta > 0 ? "\(delta) more" : "Same")
                        .font(SKFont.sans(12, weight: .semibold, relativeTo: .caption))
                }
                .foregroundStyle(delta < 0 ? SKColor.goodFg : delta > 0 ? SKColor.cautionFg : SKColor.muted)
            }
        }
        .padding(SKSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SKColor.bg, in: RoundedRectangle(cornerRadius: SKRadius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SKRadius.tile, style: .continuous).stroke(SKColor.line, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.label)
        .accessibilityValue(Self.spoken(count: count, delta: delta))
    }

    /// "3, 2 fewer than Day 1", "not counted".
    private static func spoken(count: Int?, delta: Int?) -> String {
        var parts: [String] = [count.map { "\($0)" } ?? "not counted"]
        if let delta {
            parts.append(delta < 0 ? "\(-delta) fewer than Day 1" : delta > 0 ? "\(delta) more than Day 1" : "same as Day 1")
        }
        return parts.joined(separator: ", ")
    }

    /// Breakouts and clogged pores per counted scan, the selected day in ink. Days the scan did not
    /// count are left out, never drawn as zero.
    private func weekBars(_ series: [FaceCalibration.SpotPoint]) -> some View {
        let top = max(series.map(\.count).max() ?? 0, 1)
        let selectedDay = entry?.day
        return VStack(alignment: .leading, spacing: SKSpace.xs) {
            Text("BREAKOUTS + CLOGGED PORES, BY SCAN").font(SKFont.label).tracking(1).foregroundStyle(SKColor.muted)
            HStack(alignment: .bottom, spacing: SKSpace.sm) {
                ForEach(Array(series.enumerated()), id: \.offset) { _, point in
                    let on = point.day == selectedDay
                    VStack(spacing: 3) {
                        Text("\(point.count)").font(SKFont.dataSmall).foregroundStyle(on ? SKColor.ink : SKColor.muted)
                        // Bars start at zero; a count of 0 is a hairline on the baseline, not a short bar.
                        RoundedRectangle(cornerRadius: point.count == 0 ? 1 : 3, style: .continuous)
                            .fill(point.count == 0 ? SKColor.muted : on ? SKColor.ink : SKColor.primary)
                            .frame(height: point.count == 0 ? 2 : max(3, 52 * CGFloat(point.count) / CGFloat(top)))
                        Text("D\(dayNumber(of: point.day))").font(SKFont.label).fontWeight(on ? .bold : .regular)
                            .foregroundStyle(on ? SKColor.ink : SKColor.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 92, alignment: .bottom)
            .animation(SKAnimation.ios(0.4), value: selectedDay)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Breakouts and clogged pores by scan")
        .accessibilityValue(series.map { "Day \(dayNumber(of: $0.day)): \($0.count)" }.joined(separator: ", "))
    }

    /// The week's day number (1...7) of a counted scan's day key.
    private func dayNumber(of day: String) -> Int {
        (scans.firstIndex { $0.day == day } ?? 0) + 1
    }

    // MARK: Since the scan before

    /// The selected scan's counts against the scan before it; nil on Day 1, or when either has none.
    private var changesSinceLast: (day: Int, changes: [FaceSpotChange])? {
        guard index > 0, let now = entry?.result, now.hasCounts else { return nil }
        let before = scans[index - 1].result
        guard before.hasCounts else { return nil }
        return (index, now.spotChanges(since: before))
    }

    private func changesCard(_ day: Int, _ changes: [FaceSpotChange]) -> some View {
        SKCard {
            VStack(alignment: .leading, spacing: SKSpace.md) {
                Text("SINCE DAY \(day)").font(SKFont.label).tracking(1).foregroundStyle(SKColor.primary)
                if changes.isEmpty {
                    HStack(spacing: SKSpace.sm) {
                        Image(systemName: "equal.circle").font(.system(size: 15, weight: .semibold)).accessibilityHidden(true)
                        Text("No change in what was counted since Day \(day).")
                            .font(SKFont.sans(15, relativeTo: .body))
                    }
                    .foregroundStyle(SKColor.ink)
                }
                ForEach(Array(changes.prefix(4).enumerated()), id: \.offset) { _, change in
                    let fewer = change.delta < 0
                    HStack(spacing: SKSpace.md) {
                        Image(systemName: fewer ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(fewer ? SKColor.goodFg : SKColor.cautionFg)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(change.phrase).font(SKFont.sans(15, weight: .semibold, relativeTo: .body)).foregroundStyle(SKColor.ink)
                            Text("\(change.zone.label) · \(change.before) → \(change.after)")
                                .font(SKFont.caption).foregroundStyle(SKColor.muted)
                        }
                        Spacer(minLength: SKSpace.sm)
                        Text(fewer ? "Fewer" : "More")
                            .font(SKFont.sans(13, weight: .semibold, relativeTo: .footnote))
                            .foregroundStyle(fewer ? SKColor.goodFg : SKColor.cautionFg)
                    }
                    .accessibilityElement(children: .combine)
                }
                if changes.count > 4 {
                    Text("And \(changes.count - 4) smaller \(changes.count - 4 == 1 ? "change" : "changes").")
                        .font(SKFont.caption).foregroundStyle(SKColor.muted)
                }
            }
        }
    }

    // MARK: Report

    private func reportCard(_ report: FaceReport) -> some View {
        SKCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("YOUR SKIN REPORT").font(SKFont.label).foregroundStyle(SKColor.muted)
                if let trend = calibration.spotTrend() { reportRow("Breakouts", trend.label) }
                if let pattern = calibration.breakoutPattern { reportRow("Where they sit", pattern.area.label) }
                if let pores = calibration.spotTrend([.cloggedPore]) { reportRow("Clogged pores", pores.label) }
                reportRow("Marks", report.marks.label)
                reportRow("Redness", report.redness.label)
                reportRow("Barrier", report.barrier.label)
                if report.oilPattern != .unknown {
                    reportRow("Skin type", report.oilPattern.label)
                    Text("Skin type comes from your answers, not the photos.")
                        .font(SKFont.caption).foregroundStyle(SKColor.muted)
                }
                if let active = report.suggestedActive {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Suggested active: \(active.name)").font(SKFont.sans(15, weight: .semibold, relativeTo: .body))
                        if let nights = active.nightsPerWeek { Text("\(nights) nights a week").font(SKFont.secondary).foregroundStyle(SKColor.muted) }
                        if !active.why.isEmpty { Text(active.why).font(SKFont.secondary).foregroundStyle(SKColor.muted) }
                    }
                    .foregroundStyle(SKColor.ink)
                }
            }
        }
    }

    private func reportRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(SKFont.sans(15, relativeTo: .body)).foregroundStyle(SKColor.ink)
            Spacer()
            Text(value).font(SKFont.sans(15, weight: .medium, relativeTo: .body)).foregroundStyle(SKColor.ink)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Routine

    private func routineCard(_ routine: FaceRoutine) -> some View {
        let steps = routine.pm.isEmpty ? routine.am : routine.pm
        return SKCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(routine.pm.isEmpty ? "THIS MORNING, FROM YOUR SHELF" : "TONIGHT, FROM YOUR SHELF").font(SKFont.label).foregroundStyle(SKColor.muted)
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(i + 1)").font(SKFont.sans(12, weight: .semibold, relativeTo: .caption))
                            .foregroundStyle(SKColor.clayTileFg)
                            .frame(width: 24, height: 24)
                            .background(SKColor.clayTileBg, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.product.map { "\(step.step): \($0)" } ?? step.step)
                                .font(SKFont.sans(14, relativeTo: .subheadline)).foregroundStyle(SKColor.ink)
                            if !step.note.isEmpty { Text(step.note).font(SKFont.caption).foregroundStyle(SKColor.muted) }
                        }
                    }
                }
                // A clash between two steps: glyph, word and colour, never colour alone.
                ForEach(routine.conflicts, id: \.self) { conflict in
                    HStack(alignment: .top, spacing: SKSpace.sm) {
                        Image(systemName: "exclamationmark.triangle").font(.system(size: 13, weight: .semibold))
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        (Text("Clash: ").fontWeight(.semibold) + Text(conflict))
                            .font(SKFont.sans(13, relativeTo: .footnote))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(SKColor.cautionFg)
                    .padding(.horizontal, SKSpace.md).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SKColor.cautionBg, in: RoundedRectangle(cornerRadius: SKRadius.tile, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: History

    private var historyCard: some View {
        SKCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("THIS WEEK'S SCANS").font(SKFont.label).foregroundStyle(SKColor.muted)
                if scans.isEmpty {
                    Text("No scans yet.").font(SKFont.secondary).foregroundStyle(SKColor.muted)
                }
                ForEach(Array(scans.enumerated()), id: \.offset) { i, scan in
                    Button { selected = i } label: {
                        HStack {
                            Text("Day \(i + 1)").font(SKFont.sans(15, weight: .semibold, relativeTo: .body))
                            Text(Self.stageLabel(scan.stage)).font(SKFont.secondary).foregroundStyle(SKColor.muted)
                            Spacer()
                            Text(scan.day).font(SKFont.dataSmall).foregroundStyle(SKColor.muted)
                        }
                        .foregroundStyle(SKColor.ink)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(i == index ? .isSelected : [])
                }
            }
        }
    }

    static func stageLabel(_ stage: FaceScanStage) -> String {
        switch stage {
        case .baseline: "First sweep"
        case .daily: "Daily photo"
        case .final: "Final sweep"
        case .report: "Report"
        }
    }
}
