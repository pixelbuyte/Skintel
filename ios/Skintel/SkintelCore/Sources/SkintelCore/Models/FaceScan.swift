import Foundation

// Wire contract for Face Scan Pro: docs/face-scan-skin-1.0/PRO-SPEC.md §3 (`/api/face-scan`).
//
// Decoding is deliberately tolerant. These shapes come from a vision LLM behind a server that
// validates them, but a stored scan outlives the server version that wrote it, so:
//   - unknown keys are ignored (Codable does that by default; nothing here opts out),
//   - unknown zones and unknown metric keys are dropped, never fatal,
//   - a malformed region is dropped, the rest of its zone is kept,
//   - every field except a zone's `zone` is optional or defaulted (ios/Skintel/CLAUDE.md rule 3),
//   - scores are rounded and clamped to 0...100 on the way in, whatever the server sent.
//
// Every public name carries the `Face` prefix on purpose: bare `Region`, `Report` or `Quality`
// would shadow framework types (ios/Skintel/CLAUDE.md rule 1).

// MARK: - Zones and metrics

/// The five zones the on-device slicer crops. Raw values are the wire keys.
public enum FaceZone: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case forehead
    case nose
    case leftCheek = "left_cheek"
    case rightCheek = "right_cheek"
    case chin

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .forehead: "Forehead"
        case .nose: "Nose & T-zone"
        case .leftCheek: "Left cheek"
        case .rightCheek: "Right cheek"
        case .chin: "Chin"
        }
    }
}

/// The six 0-100 readings every zone carries. Higher means more of the thing. Raw values are the
/// wire keys. Wording stays cosmetic (PRO-SPEC §6). `allCases` is the order a screen lists them in.
///
/// There is no shine (founder, Dec 2026): a photo's shine shows the room's light, not the skin. The
/// server no longer reads it, and a `shine` score in a stored or older answer is dropped on decode
/// like any unknown key, so it can never reach a screen.
public enum FaceMetric: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case raisedBlemishes = "raised_blemishes"
    case pores
    case flatMarks = "flat_marks"
    case redness
    case texture
    case dryness

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .raisedBlemishes: "Breakouts"
        case .pores: "Clogged pores"
        case .flatMarks: "Marks"
        case .redness: "Redness"
        case .texture: "Texture"
        case .dryness: "Dry patches"
        }
    }
}

/// What a read counts, one by one, in each zone (PRO-SPEC §5: "blemish count per zone"). Raw values
/// are the wire keys of a zone's `counts`, the same words as `FaceRegion.Kind`. Texture is a reading,
/// not something you can count, so it has no kind here.
public enum FaceSpotKind: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case raisedBlemish = "raised_blemish"
    case cloggedPore = "clogged_pore"
    case redMark = "red_mark"
    case brownMark = "brown_mark"

    public var id: String { rawValue }

    /// The most a read sends per kind per zone; the server clamps to the same.
    public static let maxCount = 30

    /// Breakouts and clogged pores: what the Day 3 breakout pattern is built from. Marks are what
    /// a breakout leaves behind, so they are counted but are not part of the pattern.
    public static let blemishes: Set<FaceSpotKind> = [.raisedBlemish, .cloggedPore]

    /// The plural title a screen shows: "Breakouts".
    public var label: String {
        switch self {
        case .raisedBlemish: "Breakouts"
        case .cloggedPore: "Clogged pores"
        case .redMark: "Red marks"
        case .brownMark: "Brown marks"
        }
    }

    /// "breakout" for one, "breakouts" for any other count.
    public func noun(_ count: Int) -> String {
        switch self {
        case .raisedBlemish: count == 1 ? "breakout" : "breakouts"
        case .cloggedPore: count == 1 ? "clogged pore" : "clogged pores"
        case .redMark: count == 1 ? "red mark" : "red marks"
        case .brownMark: count == 1 ? "brown mark" : "brown marks"
        }
    }

    /// "1 breakout", "3 breakouts", "0 red marks".
    public func phrase(_ count: Int) -> String { "\(count) \(noun(count))" }

    /// The reading the same thing shows up in.
    public var metric: FaceMetric {
        switch self {
        case .raisedBlemish: .raisedBlemishes
        case .cloggedPore: .pores
        case .redMark, .brownMark: .flatMarks
        }
    }
}

/// Which read a request asks for. Raw values are the wire values of the request's `stage`.
public enum FaceScanStage: String, Codable, Sendable, Hashable, CaseIterable {
    /// Day 1 sweep.
    case baseline
    /// Days 2-6 single front photo.
    case daily
    /// Day 7 sweep.
    case final
    /// Day 7 synthesis (adds `report` and `routine`).
    case report
}

// MARK: - Quality

/// Whether the photo could be read. `issues` holds wire codes such as `too_dark`, `face_turned`,
/// `filter`, `blurry`, `multiple_faces`; they stay strings so a new server-side code is not fatal.
public struct FaceQuality: Codable, Sendable, Hashable {
    public var ok: Bool
    public var issues: [String]

    public init(ok: Bool, issues: [String] = []) {
        self.ok = ok
        self.issues = issues
    }

    enum CodingKeys: String, CodingKey { case ok, issues }

    /// A missing `ok` decodes as `false`: a read nobody vouched for is never counted.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = c.lenient(Bool.self, forKey: .ok) ?? false
        issues = c.lossyArray(String.self, forKey: .issues)
    }
}

// MARK: - Regions

/// An approximate highlight inside a zone crop (baseline and final reads only). `box` is
/// normalised `[x, y, w, h]` in the crop, each value clamped to 0...1. A vision model's boxes are
/// approximate: draw soft highlights and counts, never precise outlines (PRO-SPEC §3).
public struct FaceRegion: Codable, Sendable, Hashable {
    /// What a highlight marks, in cosmetic words (PRO-SPEC §6). Anything the server adds later
    /// reads as `.unknown`; the original string stays in `FaceRegion.kind`.
    public enum Kind: String, Codable, Sendable, Hashable, CaseIterable {
        case raisedBlemish = "raised_blemish"
        case cloggedPore = "clogged_pore"
        case redMark = "red_mark"
        case brownMark = "brown_mark"
        case unevenTexture = "uneven_texture"
        case unknown

        public init(from decoder: Decoder) throws {
            let raw = try? decoder.singleValueContainer().decode(String.self)
            self = raw.flatMap { Self(rawValue: $0.lowercased()) } ?? .unknown
        }

        public var label: String {
            switch self {
            case .raisedBlemish: "Raised blemish"
            case .cloggedPore: "Clogged pore"
            case .redMark: "Red mark"
            case .brownMark: "Brown mark"
            case .unevenTexture: "Uneven texture"
            case .unknown: "Area"
            }
        }
    }

    /// Wire kind such as `raised_blemish`, kept as the string the server sent so a new kind
    /// survives storage. Read it as an enum with `kindValue`.
    public let kind: String
    /// Exactly four numbers, each within 0...1.
    public let box: [Double]

    /// Nil when `box` is not exactly four finite numbers. Out-of-range values are clamped, not rejected.
    public init?(kind: String, box: [Double]) {
        guard box.count == 4, box.allSatisfy(\.isFinite) else { return nil }
        self.kind = kind
        self.box = box.map { min(max($0, 0), 1) }
    }

    public init?(kind: Kind, box: [Double]) {
        self.init(kind: kind.rawValue, box: box)
    }

    /// `kind` as an enum; `.unknown` for a kind this build does not know.
    public var kindValue: Kind { Kind(rawValue: kind.lowercased()) ?? .unknown }

    public var x: Double { box[0] }
    public var y: Double { box[1] }
    public var width: Double { box[2] }
    public var height: Double { box[3] }

    enum CodingKeys: String, CodingKey { case kind, box }

    /// Throws when `box` is missing or malformed; `FaceZoneResult` drops such regions and keeps the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = c.lenient(String.self, forKey: .kind) ?? ""
        let box = try c.decode([Double].self, forKey: .box)
        guard let region = FaceRegion(kind: kind, box: box) else {
            throw DecodingError.dataCorruptedError(
                forKey: .box, in: c, debugDescription: "box must be exactly four finite numbers")
        }
        self = region
    }
}

// MARK: - Zone result

public struct FaceZoneResult: Codable, Sendable, Hashable, Identifiable {
    public let zone: FaceZone
    /// 0...100 per metric. A metric the server did not send is absent, never zero.
    public let scores: [FaceMetric: Int]
    public let regions: [FaceRegion]
    public let note: String?
    /// How many of each kind the read counted in this zone, 0...30. Empty for reads from before
    /// counts existed; a kind the server did not send is absent, never zero.
    public let counts: [FaceSpotKind: Int]

    public var id: FaceZone { zone }

    /// Scores are clamped here too, so no `FaceZoneResult` can hold a value outside 0...100 (counts
    /// outside 0...30), and a blank `note` (empty or only whitespace) becomes nil so a screen never
    /// shows an empty line.
    public init(zone: FaceZone, scores: [FaceMetric: Int] = [:], regions: [FaceRegion] = [], note: String? = nil,
                counts: [FaceSpotKind: Int] = [:]) {
        self.zone = zone
        self.scores = scores.mapValues { min(max($0, 0), 100) }
        self.regions = regions
        self.note = note.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
        self.counts = counts.mapValues { min(max($0, 0), FaceSpotKind.maxCount) }
    }

    /// Rounds to the nearest integer (halves away from zero) and clamps to 0...100.
    /// Clamps before converting, so a huge value cannot trap `Int(_:)`.
    public static func clampScore(_ raw: Double) -> Int {
        guard raw.isFinite else { return raw > 0 ? 100 : 0 }
        return Int(min(max(raw.rounded(), 0), 100))
    }

    enum CodingKeys: String, CodingKey { case zone, scores, regions, note, counts }

    /// Throws only when `zone` is missing or not one of the five known zones;
    /// `FaceScanResult` drops such zones and keeps the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let zone = try c.decode(FaceZone.self, forKey: .zone)
        var scores: [FaceMetric: Int] = [:]
        // `[FaceMetric: Int]` would not decode from a JSON object (Swift only does that for
        // String/Int keys), so read string keys and map them. Unknown keys (an older read's
        // `shine` among them) and non-numbers are dropped.
        let raw = (try? c.decode([String: Lossy<Double>].self, forKey: .scores)) ?? [:]
        for (key, box) in raw {
            guard let metric = FaceMetric(rawValue: key), let value = box.value, value.isFinite else { continue }
            scores[metric] = Self.clampScore(value)
        }
        var counts: [FaceSpotKind: Int] = [:]
        let rawCounts = (try? c.decode([String: Lossy<Double>].self, forKey: .counts)) ?? [:]
        for (key, box) in rawCounts {
            guard let kind = FaceSpotKind(rawValue: key), let value = box.value, value.isFinite else { continue }
            counts[kind] = Self.clampCount(value)
        }
        self.init(zone: zone, scores: scores,
                  regions: c.lossyArray(FaceRegion.self, forKey: .regions),
                  note: c.lenient(String.self, forKey: .note),
                  counts: counts)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(zone, forKey: .zone)
        var wire: [String: Int] = [:]
        for (metric, value) in scores { wire[metric.rawValue] = value }
        try c.encode(wire, forKey: .scores)
        try c.encode(regions, forKey: .regions)
        try c.encodeIfPresent(note, forKey: .note)
        if !counts.isEmpty {
            var wireCounts: [String: Int] = [:]
            for (kind, value) in counts { wireCounts[kind.rawValue] = value }
            try c.encode(wireCounts, forKey: .counts)
        }
    }

    /// Rounds to the nearest whole number and clamps to 0...30, like `clampScore`.
    public static func clampCount(_ raw: Double) -> Int {
        guard raw.isFinite else { return raw > 0 ? FaceSpotKind.maxCount : 0 }
        return Int(min(max(raw.rounded(), 0), Double(FaceSpotKind.maxCount)))
    }

    /// Ties go to the first metric here: what a person can act on first, dryness (which moves with
    /// the weather) last.
    public static let findingOrder: [FaceMetric] = [.raisedBlemishes, .pores, .flatMarks, .redness, .texture, .dryness]

    /// The zone's strongest metric and its score, ties broken by `findingOrder`; nil with no scores.
    public var topFinding: (metric: FaceMetric, score: Int)? {
        var best: (metric: FaceMetric, score: Int)?
        for metric in Self.findingOrder {
            guard let score = scores[metric] else { continue }
            if score > (best?.score ?? -1) { best = (metric, score) }
        }
        return best
    }

    /// True when every metric the server sent is below the "Some" band.
    public var isClear: Bool {
        !scores.isEmpty && scores.values.allSatisfy { $0 < FaceCalibration.someFrom }
    }

    /// One kind's count, or nil when the read did not count it.
    public func count(_ kind: FaceSpotKind) -> Int? { counts[kind] }

    /// Everything counted here (or only `kinds`), or nil when none of them was counted.
    public func spotCount(_ kinds: Set<FaceSpotKind> = Set(FaceSpotKind.allCases)) -> Int? {
        let values = kinds.compactMap { counts[$0] }
        return values.isEmpty ? nil : values.reduce(0, +)
    }
}

// MARK: - Day 7 report and routine

/// The Day 7 synthesis (`stage: "report"`). Every word field falls back to `.unknown`; a report
/// from a newer server never fails to decode.
public struct FaceReport: Codable, Sendable, Hashable {
    /// How oily the skin is through the day. The wire values are `dry | normal | combination | oily`;
    /// "balanced" also decodes, as `.normal`. Since Dec 2026 the report writes it from the person's
    /// answers (a photo's shine shows the light, not oil), so a screen says it came from them.
    public enum OilPattern: String, Codable, Sendable, Hashable, CaseIterable {
        case oily, dry, combination, normal, unknown

        public init(from decoder: Decoder) throws {
            let raw = (try? decoder.singleValueContainer().decode(String.self))?.lowercased()
            self = raw.map { $0 == "balanced" ? "normal" : $0 }.flatMap { Self(rawValue: $0) } ?? .unknown
        }

        public var label: String {
            switch self {
            case .oily: "Oily"
            case .dry: "Dry"
            case .combination: "Combination"
            case .normal: "Balanced"
            case .unknown: "Not clear"
            }
        }
    }

    public enum Redness: String, Codable, Sendable, Hashable, CaseIterable {
        case steady, variable, unknown

        public init(from decoder: Decoder) throws {
            let raw = try? decoder.singleValueContainer().decode(String.self)
            self = raw.flatMap { Self(rawValue: $0.lowercased()) } ?? .unknown
        }

        public var label: String {
            switch self {
            case .steady: "Steady"
            case .variable: "Variable"
            case .unknown: "Not clear"
            }
        }
    }

    public enum Barrier: String, Codable, Sendable, Hashable, CaseIterable {
        case steady
        case lessSteady = "less_steady"
        case unknown

        public init(from decoder: Decoder) throws {
            let raw = try? decoder.singleValueContainer().decode(String.self)
            self = raw.flatMap { Self(rawValue: $0.lowercased()) } ?? .unknown
        }

        public var label: String {
            switch self {
            case .steady: "Looks steady"
            case .lessSteady: "Less steady"
            case .unknown: "Not clear"
            }
        }
    }

    public enum Marks: String, Codable, Sendable, Hashable, CaseIterable {
        case fading, steady, more, unknown

        public init(from decoder: Decoder) throws {
            let raw = try? decoder.singleValueContainer().decode(String.self)
            self = raw.flatMap { Self(rawValue: $0.lowercased()) } ?? .unknown
        }

        public var label: String {
            switch self {
            case .fading: "Fading"
            case .steady: "Steady"
            case .more: "More"
            case .unknown: "Not clear"
            }
        }
    }

    /// One over-the-counter cosmetic active from the server's allow-list, never prescription-only.
    public struct SuggestedActive: Codable, Sendable, Hashable {
        public var name: String
        public var why: String
        /// 1...7 when present.
        public var nightsPerWeek: Int?

        public init(name: String, why: String = "", nightsPerWeek: Int? = nil) {
            self.name = name
            self.why = why
            self.nightsPerWeek = nightsPerWeek.map { min(max($0, 1), 7) }
        }

        enum CodingKeys: String, CodingKey {
            case name, why
            case nightsPerWeek = "nights_per_week"
        }

        /// Throws when `name` is missing; `FaceReport` then treats the suggestion as absent.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let name = try c.decode(String.self, forKey: .name)
            let nights = c.lenient(Double.self, forKey: .nightsPerWeek)
                .flatMap { $0.isFinite ? Int(min(max($0.rounded(), 1), 7)) : nil }
            self.init(name: name, why: c.lenient(String.self, forKey: .why) ?? "", nightsPerWeek: nights)
        }
    }

    public var oilPattern: OilPattern
    public var redness: Redness
    public var barrier: Barrier
    public var marks: Marks
    public var suggestedActive: SuggestedActive?

    public init(oilPattern: OilPattern = .unknown, redness: Redness = .unknown, barrier: Barrier = .unknown,
                marks: Marks = .unknown, suggestedActive: SuggestedActive? = nil) {
        self.oilPattern = oilPattern
        self.redness = redness
        self.barrier = barrier
        self.marks = marks
        self.suggestedActive = suggestedActive
    }

    enum CodingKeys: String, CodingKey {
        case redness, barrier, marks
        case oilPattern = "oil_pattern"
        case suggestedActive = "suggested_active"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(oilPattern: c.lenient(OilPattern.self, forKey: .oilPattern) ?? .unknown,
                  redness: c.lenient(Redness.self, forKey: .redness) ?? .unknown,
                  barrier: c.lenient(Barrier.self, forKey: .barrier) ?? .unknown,
                  marks: c.lenient(Marks.self, forKey: .marks) ?? .unknown,
                  suggestedActive: c.lenient(SuggestedActive.self, forKey: .suggestedActive))
    }
}

/// The conflict-checked routine that comes with the Day 7 report. `conflicts` lists pairs the
/// server removed or spaced out, as plain sentences.
public struct FaceRoutine: Codable, Sendable, Hashable {
    /// One routine step on the wire: `{ "step": "Cleanser", "product": "…", "note": "…" }`.
    /// A plain string ("Cleanser") decodes too, as a step with no product and no note.
    public struct Step: Codable, Sendable, Hashable {
        public var step: String
        /// A product from the person's shelf; nil when the step is generic. Never empty.
        public var product: String?
        public var note: String

        /// A blank `product` (empty or only whitespace) becomes nil.
        public init(step: String, product: String? = nil, note: String = "") {
            self.step = step
            self.product = product.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
            self.note = note
        }

        enum CodingKeys: String, CodingKey { case step, product, note }

        /// Throws when there is no usable step text (a missing, non-string or blank `step`);
        /// `FaceRoutine` drops such steps and keeps the rest.
        public init(from decoder: Decoder) throws {
            let text: String
            var product: String?
            var note = ""
            if let plain = try? decoder.singleValueContainer().decode(String.self) {
                text = plain
            } else {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                text = try c.decode(String.self, forKey: .step)
                product = c.lenient(String.self, forKey: .product)
                note = c.lenient(String.self, forKey: .note) ?? ""
            }
            guard !text.allSatisfy(\.isWhitespace) else {
                throw DecodingError.dataCorrupted(
                    DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "a routine step needs text"))
            }
            self.init(step: text, product: product, note: note)
        }
    }

    public var am: [Step]
    public var pm: [Step]
    public var conflicts: [String]

    public init(am: [Step] = [], pm: [Step] = [], conflicts: [String] = []) {
        self.am = am
        self.pm = pm
        self.conflicts = conflicts
    }

    enum CodingKeys: String, CodingKey { case am, pm, conflicts }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(am: c.lossyArray(Step.self, forKey: .am),
                  pm: c.lossyArray(Step.self, forKey: .pm),
                  conflicts: c.lossyArray(String.self, forKey: .conflicts))
    }
}

// MARK: - Scan result

/// One of up to three cosmetic suggestions the model gives with a sweep read ("Blot, don't scrub,
/// the T-zone"). `zone` and `metric` are optional links to what it is about.
public struct FaceTip: Codable, Sendable, Hashable {
    public var title: String
    public var why: String
    public var zone: FaceZone?
    public var metric: FaceMetric?

    public init(title: String, why: String = "", zone: FaceZone? = nil, metric: FaceMetric? = nil) {
        self.title = title
        self.why = why
        self.zone = zone
        self.metric = metric
    }

    enum CodingKeys: String, CodingKey { case title, why, zone, metric }

    /// Throws when `title` is missing or blank, so `FaceScanResult` drops the tip. An unknown
    /// zone or metric becomes nil rather than failing the tip.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let title = try c.decode(String.self, forKey: .title).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .title, in: c, debugDescription: "blank title")
        }
        self.init(title: title,
                  why: c.lenient(String.self, forKey: .why)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                  zone: c.lenient(String.self, forKey: .zone).flatMap(FaceZone.init(rawValue:)),
                  metric: c.lenient(String.self, forKey: .metric).flatMap(FaceMetric.init(rawValue:)))
    }
}

/// One decoded `/api/face-scan` response. Safe to persist: every field is defaulted, and what it
/// encodes decodes back to an equal value.
public struct FaceScanResult: Codable, Sendable, Hashable {
    /// Shown whenever the server sends none; a read is never presented without it.
    public static let defaultDisclaimer = "A cosmetic read of a photo, not a diagnosis."

    /// A read that never happened: not ok, no zones. What a damaged stored entry decodes to.
    public static let unreadable = FaceScanResult(quality: FaceQuality(ok: false))

    public var quality: FaceQuality
    public var zones: [FaceZoneResult]
    public var summary: String
    public var disclaimer: String
    public var report: FaceReport?
    public var routine: FaceRoutine?
    /// True for the one free scan a non-Pro account gets: a real Day 1 map (every zone with its
    /// scores and note, and the summary) with no regions, report or routine. The 7-day check is
    /// what Skintel+ pays for, so the app shows this map with the week locked.
    public var locked: Bool
    /// Up to three cosmetic suggestions from a sweep read (baseline or final). Empty from older
    /// servers and for daily photos.
    public var tips: [FaceTip]

    public init(quality: FaceQuality, zones: [FaceZoneResult] = [], summary: String = "",
                disclaimer: String = FaceScanResult.defaultDisclaimer,
                report: FaceReport? = nil, routine: FaceRoutine? = nil, locked: Bool = false,
                tips: [FaceTip] = []) {
        self.quality = quality
        self.zones = zones
        self.summary = summary
        self.disclaimer = disclaimer
        self.report = report
        self.routine = routine
        self.locked = locked
        self.tips = Array(tips.prefix(3))
    }

    enum CodingKeys: String, CodingKey { case quality, zones, summary, disclaimer, report, routine, locked, tips }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let disclaimer = c.lenient(String.self, forKey: .disclaimer)
        self.init(quality: c.lenient(FaceQuality.self, forKey: .quality) ?? FaceQuality(ok: false),
                  zones: c.lossyArray(FaceZoneResult.self, forKey: .zones),
                  summary: c.lenient(String.self, forKey: .summary) ?? "",
                  disclaimer: (disclaimer?.isEmpty == false ? disclaimer : nil) ?? Self.defaultDisclaimer,
                  report: c.lenient(FaceReport.self, forKey: .report),
                  routine: c.lenient(FaceRoutine.self, forKey: .routine),
                  locked: c.lenient(Bool.self, forKey: .locked) ?? false,
                  tips: c.lossyArray(FaceTip.self, forKey: .tips))
    }

    /// The first result for `zone`, or nil when the server did not send it.
    public func zone(_ zone: FaceZone) -> FaceZoneResult? {
        zones.first { $0.zone == zone }
    }

    /// One score, or nil when the zone or metric is absent.
    public func score(_ metric: FaceMetric, in zone: FaceZone) -> Int? {
        self.zone(zone)?.scores[metric]
    }

    /// Whether any zone carries counts (reads from before Dec 2026 carry none).
    public var hasCounts: Bool { zones.contains { !$0.counts.isEmpty } }

    /// The face's total for `kinds` (all four by default), or nil when no zone counted any of them.
    public func spotCount(_ kinds: Set<FaceSpotKind> = Set(FaceSpotKind.allCases)) -> Int? {
        let values = zones.compactMap { $0.spotCount(kinds) }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    /// What changed, zone by zone and kind by kind, since an earlier read: only counts both reads
    /// carry, only real changes. Biggest change first; ties keep zone order, then kind order.
    public func spotChanges(since earlier: FaceScanResult) -> [FaceSpotChange] {
        var out: [FaceSpotChange] = []
        for zone in FaceZone.allCases {
            guard let now = self.zone(zone), let then = earlier.zone(zone) else { continue }
            for kind in FaceSpotKind.allCases {
                guard let after = now.counts[kind], let before = then.counts[kind], after != before else { continue }
                out.append(FaceSpotChange(zone: zone, kind: kind, before: before, after: after))
            }
        }
        // `sorted` is not stable, so the tie-break is spelled out.
        let zoneRank = Dictionary(uniqueKeysWithValues: FaceZone.allCases.enumerated().map { ($1, $0) })
        let kindRank = Dictionary(uniqueKeysWithValues: FaceSpotKind.allCases.enumerated().map { ($1, $0) })
        return out.sorted { a, b in
            if abs(a.delta) != abs(b.delta) { return abs(a.delta) > abs(b.delta) }
            if a.zone != b.zone { return zoneRank[a.zone, default: 0] < zoneRank[b.zone, default: 0] }
            return kindRank[a.kind, default: 0] < kindRank[b.kind, default: 0]
        }
    }
}

/// One count that moved between two reads: "Chin · 2 more breakouts".
public struct FaceSpotChange: Sendable, Hashable {
    public let zone: FaceZone
    public let kind: FaceSpotKind
    public let before: Int
    public let after: Int

    public init(zone: FaceZone, kind: FaceSpotKind, before: Int, after: Int) {
        self.zone = zone
        self.kind = kind
        self.before = before
        self.after = after
    }

    /// Negative is fewer.
    public var delta: Int { after - before }

    /// "2 more breakouts", "1 fewer red mark".
    public var phrase: String {
        let n = abs(delta)
        return "\(n) \(delta < 0 ? "fewer" : "more") \(kind.noun(n))"
    }
}

// MARK: - Tolerant decoding helpers

/// Decodes `T` or quietly holds nil. Because its `init(from:)` never throws, the unkeyed or keyed
/// container moves past a bad element instead of failing the whole collection.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

private extension KeyedDecodingContainer {
    /// The array under `key` with undecodable elements dropped; `[]` when absent or not an array.
    func lossyArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T] {
        guard let boxes = try? decode([Lossy<T>].self, forKey: key) else { return [] }
        return boxes.compactMap(\.value)
    }

    /// The value under `key`, or nil when absent, null or of the wrong type.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        try? decodeIfPresent(type, forKey: key)
    }
}
