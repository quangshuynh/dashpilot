import Charts
import SwiftUI

/// The selected period's completed shifts grouped by the weekday and the part
/// of the day they started in, and how long its delivered deliveries took.
///
/// Every figure comes from ``WorkingPatterns``, which groups exactly the records
/// Money's figures came from, so a group's rate means what the period's rate
/// means. The one comparison the screen makes, the highest recorded rate, is
/// worded as what the records show and is withheld where too few shifts stand
/// behind it. Nothing here forecasts or recommends.
///
/// The rows are the charts' complete text alternative and the only form at
/// accessibility text sizes.
struct WorkingPatternsView: View {
    let period: ReportingPeriod
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date.now
    @State private var loader = PeriodLoadStore()
    @State private var retryRevision = 0
    @State private var metric: WorkingPatternMetric = .grossPerWorkingHour

    private var patterns: WorkingPatterns? {
        guard case .loaded(let snapshot) = loader.state, let patterns = snapshot.patterns,
              patterns.period == period else { return nil }
        return patterns
    }

    var body: some View {
        List {
            Section { heading }
            if let patterns {
                if patterns.hasShifts {
                    Section {
                        Picker("Compare", selection: $metric) {
                            ForEach(WorkingPatternMetric.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("patternsMetricPicker")
                    }
                    WorkingPatternGroupSection(patterns: patterns, dimension: .weekday, metric: metric)
                    WorkingPatternGroupSection(patterns: patterns, dimension: .startTime, metric: metric)
                    DeliveryDurationSection(distribution: patterns.deliveryDurations)
                    Section {
                        ForEach(WorkingPatterns.methodNotes, id: \.self) { note in
                            Text(note).dashFont(.body).fixedSize(horizontal: false, vertical: true)
                        }
                    } header: { Text("About these figures") }
                } else {
                    Section {
                        DashNotice(title: "No completed shifts in this \(period.unit.stepNoun)",
                                   message: "Work patterns group completed shifts by the day and time they started. Choose a longer period in Money to include more shifts.",
                                   symbol: "calendar.day.timeline.left")
                            .accessibilityIdentifier("patternsEmpty")
                    }
                }
            } else if loader.state == .failed {
                PeriodLoadFailure(retry: { retryRevision += 1 })
            } else {
                Section { ProgressView("Grouping completed shifts…").accessibilityIdentifier("patternsLoading") }
            }
        }
        .dashCanvas()
        .navigationTitle("Work Patterns")
        .onAppear { now = .now }
        .onChange(of: scenePhase) { _, phase in if phase == .active { now = .now } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in now = .now }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in now = .now }
        .modifier(PeriodLoading(request: PeriodLoadRequest(period: period, includesRouteDetails: true,
                                                           patternsCalendar: calendar),
                                store: loader, retryRevision: retryRevision))
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: DashSpacing.xs) {
            Text(period.title(asOf: now, calendar: calendar, locale: locale))
                .dashFont(.title)
                .fixedSize(horizontal: false, vertical: true)
            Text(period.rangeStatement(calendar: calendar, locale: locale))
                .dashFont(.body).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let patterns, patterns.hasShifts {
                Text(patterns.basisStatement)
                    .dashFont(.supporting).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if period.contains(now) {
                Text("\(period.unit == .custom ? "Range" : period.unit.stepNoun.capitalized) in progress. Only completed shifts contribute so far.")
                    .dashFont(.supporting).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("patternsPeriod")
    }
}

/// One way of grouping the period's shifts: a chart of the chosen figure, a
/// row per group that holds a shift, one line naming the groups that hold
/// none, and the highest recorded rate where the evidence allows one.
struct WorkingPatternGroupSection: View {
    let patterns: WorkingPatterns
    let dimension: WorkingPatternDimension
    let metric: WorkingPatternMetric
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var groups: [WorkingPatternGroup] { patterns.groups(dimension) }

    var body: some View {
        let highlight = patterns.highlight(dimension)
        Section {
            if let highlight {
                Text(highlight.statement(calendar: calendar, locale: locale))
                    .dashFont(.emphasis)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("patternsHighlight-\(dimension.rawValue)")
            }
            if !dynamicTypeSize.isAccessibilitySize, groups.contains(where: { metric.chartValue($0.metrics) != nil }) {
                VStack(alignment: .leading, spacing: DashSpacing.sm) {
                    chart
                    Text(chartCaption)
                        .dashFont(.supporting).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                }
            }
            ForEach(groups.filter(\.hasShifts)) { group in
                row(group)
            }
            let empty = groups.filter { !$0.hasShifts }
            if !empty.isEmpty {
                let names = empty.map { $0.key.title(calendar: calendar, locale: locale) }
                Text("No completed shifts started \(dimension == .weekday ? "on" : "in") \(ListFormatter.localizedString(byJoining: names)).")
                    .dashFont(.supporting).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("patternsEmptyGroups-\(dimension.rawValue)")
            }
        } header: {
            Text(dimension.title)
        } footer: {
            Text(highlight == nil ? WorkingPatternHighlight.unavailableExplanation(dimension) : WorkingPatternHighlight.caution)
        }
    }

    private func row(_ group: WorkingPatternGroup) -> some View {
        let title = group.key.title(calendar: calendar, locale: locale)
        let value = metric.value(group.metrics, locale: locale)
        let membership = startedStatement(group.key)
        let detail = [membership, metric.basis(group.metrics)].compactMap { $0 }.joined(separator: " · ")
        return DashValueRow(title: title, value: value.text, detail: detail.isEmpty ? nil : detail,
                            isFigure: value.isFigure, keepsFigureTogether: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([metric.spokenStatement(group: title, metrics: group.metrics, locale: locale),
                                 membership.map { "\($0)." }].compactMap { $0 }.joined(separator: " "))
            .accessibilityIdentifier("workPatternRow-\(dimension.rawValue)")
    }

    /// Under the chart: its unit, and what a gap and a triangle mean.
    private var chartCaption: String {
        let unit = switch metric {
        case .grossPerWorkingHour, .recordedGross: "USD"
        case .workingTime: "Hours"
        case .completedShifts: "Shifts"
        }
        return "\(unit) · no bar where nothing was recorded · a triangle marks a figure from only some of the shifts"
    }

    /// `"Started 5:00 PM to 8:59 PM"` for a part of the day; a weekday's row
    /// is already named by its day.
    private func startedStatement(_ key: WorkingPatternKey) -> String? {
        guard case let .startTime(part) = key else { return nil }
        return "Started \(part.hoursStatement(calendar: calendar, locale: locale))"
    }

    private var chart: some View {
        let names = groups.map { $0.key.shortTitle(calendar: calendar, locale: locale) }
        return Chart {
            ForEach(groups) { group in
                let name = group.key.shortTitle(calendar: calendar, locale: locale)
                if let value = metric.chartValue(group.metrics) {
                    BarMark(x: .value("Group", name), y: .value(metric.title, value))
                        .foregroundStyle(ShiftActivityPalette.accent)
                        .accessibilityLabel(group.key.title(calendar: calendar, locale: locale))
                        .accessibilityValue(metric.value(group.metrics, locale: locale).text)
                    if metric.isPartial(group.metrics) {
                        PointMark(x: .value("Group", name), y: .value(metric.title, value))
                            .symbol(BasicChartSymbolShape.triangle)
                            .foregroundStyle(ShiftActivityPalette.accent)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .chartXScale(domain: names)
        .chartYScale(domain: .automatic(includesZero: true))
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(axisText(number)).foregroundStyle(.primary) }
                }
            }
        }
        .chartXAxis {
            AxisMarks { _ in AxisValueLabel(collisionResolution: .greedy).foregroundStyle(.primary) }
        }
        .frame(height: 180)
        .padding(.vertical, DashSpacing.md)
        .accessibilityLabel("\(metric.title), \(dimension.title.lowercased()). The list below states every figure.")
        .accessibilityIdentifier("patternsChart-\(dimension.rawValue)")
    }

    private func axisText(_ number: Double) -> String {
        switch metric {
        case .grossPerWorkingHour, .recordedGross:
            number.formatted(.currency(code: Money.displayCurrencyCode).notation(.compactName).precision(.fractionLength(0...1)))
        case .workingTime:
            "\(number.formatted(.number.precision(.fractionLength(0...1)))) hr"
        case .completedShifts:
            number.formatted(.number.precision(.fractionLength(0)))
        }
    }
}

/// How long the period's delivered deliveries took, accepted to delivered.
struct DeliveryDurationSection: View {
    let distribution: DeliveryDurationDistribution
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Section {
            if distribution.deliveredCount == 0 {
                DashNotice(title: "No delivered deliveries",
                           message: "Durations appear for deliveries you record as delivered during a shift.",
                           symbol: "shippingbox")
                    .accessibilityIdentifier("deliveryDurationsEmpty")
            } else if let median = distribution.median {
                DashValueRow(title: "Median delivery", value: DurationText.short(median),
                             detail: [distribution.coverageStatement, distribution.rangeStatement]
                                .compactMap { $0 }.joined(separator: " · "))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(distribution.spokenStatement)
                    .accessibilityIdentifier("deliveryDurationMedian")
                if !dynamicTypeSize.isAccessibilitySize { chart }
                ForEach(distribution.bins) { bin in
                    DashValueRow(title: bin.title, value: bin.count == 1 ? "1 delivery" : "\(bin.count) deliveries")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(bin.spokenTitle), \(bin.count == 1 ? "1 delivery" : "\(bin.count) deliveries")")
                        .accessibilityIdentifier("deliveryDurationBin")
                }
            } else {
                DashNotice(title: "No usable durations", message: distribution.spokenStatement, symbol: "shippingbox")
            }
        } header: { Text("Delivery durations") } footer: {
            Text(WorkingPatterns.durationNote)
        }
    }

    private var chart: some View {
        Chart(distribution.bins) { bin in
            BarMark(x: .value("Duration", bin.title), y: .value("Deliveries", bin.count))
                .foregroundStyle(ShiftActivityPalette.accent)
                .accessibilityLabel(bin.spokenTitle)
                .accessibilityValue(bin.count == 1 ? "1 delivery" : "\(bin.count) deliveries")
        }
        .chartXScale(domain: distribution.bins.map(\.title))
        .chartXAxis {
            AxisMarks { _ in AxisValueLabel(collisionResolution: .greedy, orientation: .automatic).foregroundStyle(.primary) }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let count = value.as(Int.self) { Text("\(count)").foregroundStyle(.primary) }
                }
            }
        }
        .frame(height: 160)
        .padding(.vertical, DashSpacing.md)
        .accessibilityLabel("Delivered deliveries by duration. The list below states every count.")
        .accessibilityIdentifier("deliveryDurationChart")
    }
}
