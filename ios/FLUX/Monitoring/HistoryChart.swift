import Charts
import SwiftUI

struct HistoryLine: Identifiable {
    struct Sample: Identifiable {
        let id: Int64
        let date: Date
        let value: Double
    }

    let label: String
    let samples: [Sample]
    var id: String { label }
}

struct HistoryChart: View {
    @Environment(\.native) private var palette

    let lines: [HistoryLine]
    let format: (Double) -> String

    @State private var selectedDate: Date?

    private func color(_ index: Int) -> Color {
        [palette.tint, NativeDesign.info, NativeDesign.violet][index % 3]
    }

    var body: some View {
        let available = lines.filter { !$0.samples.isEmpty }
        if available.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "chart.line.flattrend.xyaxis")
                    .font(.title2)
                    .foregroundStyle(palette.tertiary)
                    .accessibilityHidden(true)
                Text("此时间范围内暂无记录。")
                    .font(.subheadline).foregroundStyle(palette.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                plot(available)
                if let selected = selectedDate {
                    Label(selected.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.tint)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(palette.tint.opacity(0.12), in: Capsule())
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
                VStack(spacing: 8) {
                    ForEach(Array(available.enumerated()), id: \.element.id) { index, line in
                        if let sample = sample(in: line) {
                            LabeledContent {
                                Text(format(sample.value))
                                    .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                                    .foregroundStyle(palette.ink)
                                    .contentTransition(.numericText())
                            } label: {
                                HStack(spacing: 8) {
                                    Capsule().fill(color(index).gradient).frame(width: 12, height: 4)
                                        .accessibilityHidden(true)
                                    Text(line.label).foregroundStyle(palette.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("monitor.history.value.\(line.id)")
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(palette.well.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .font(.subheadline)
            .animation(.snappy(duration: 0.2), value: selectedDate == nil)
        }
    }

    private func plot(_ available: [HistoryLine]) -> some View {
        Chart {
            ForEach(Array(available.enumerated()), id: \.element.id) { index, line in
                series(line, index: index)
            }
            if let selectedDate {
                RuleMark(x: .value("选中时间", selectedDate))
                    .foregroundStyle(palette.tint.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            } else if let now = available.first?.samples.last {
                PointMark(x: .value("时间", now.date), y: .value("指标", now.value))
                    .symbol {
                        Circle()
                            .fill(palette.tint)
                            .overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }
                            .frame(width: 13, height: 13)
                            .shadow(color: palette.ember.opacity(0.8), radius: 6)
                    }
            }
        }
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisValueLabel(format: .dateTime.hour().minute())
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(palette.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { axis in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(palette.hairline)
                AxisValueLabel {
                    if let value = axis.as(Double.self) {
                        Text(format(value))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.secondary)
                    }
                }
            }
        }
        .chartXSelection(value: $selectedDate)
        .frame(height: 205)
        .padding(.trailing, 8)
    }

    @ChartContentBuilder
    private func series(_ line: HistoryLine, index: Int) -> some ChartContent {
        let tint = color(index)
        let stroke: AnyShapeStyle = index == 0
            ? AnyShapeStyle(LinearGradient(colors: [palette.glow, palette.ember, palette.tint], startPoint: .leading, endPoint: .trailing))
            : AnyShapeStyle(tint)
        ForEach(line.samples) { point in
            if line.samples.count == 1 {
                PointMark(x: .value("时间", point.date), y: .value("指标", point.value))
                    .foregroundStyle(tint)
            } else {
                if index == 0 {
                    AreaMark(
                        x: .value("时间", point.date), y: .value("指标", point.value),
                        series: .value("系列", line.label), stacking: .unstacked
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(
                        colors: [palette.glow.opacity(0.45), palette.glow.opacity(0)],
                        startPoint: .top, endPoint: .bottom
                    ))
                }
                LineMark(
                    x: .value("时间", point.date), y: .value("指标", point.value),
                    series: .value("系列", line.label)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(stroke)
                .lineStyle(StrokeStyle(lineWidth: index == 0 ? 2.75 : 2, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func sample(in line: HistoryLine) -> HistoryLine.Sample? {
        guard let selectedDate else { return line.samples.last }
        return line.samples.min { first, second in
            abs(first.date.timeIntervalSince(selectedDate)) < abs(second.date.timeIntervalSince(selectedDate))
        }
    }
}

struct MonitorRangePicker: View {
    @Binding var selection: MonitorHistoryRange
    var includesFifteenMinutes = true

    var body: some View {
        Picker("时间范围", selection: $selection) {
            ForEach(MonitorHistoryRange.allCases.filter { includesFifteenMinutes || $0 != .fifteenMinutes }) { range in
                Text(range.title).tag(range)
            }
        }
        .monitorMenuPicker()
        .accessibilityIdentifier("monitor.history.range")
    }
}

extension View {
    /// Compact capsule styling for menu pickers inside monitor card headers.
    func monitorMenuPicker() -> some View {
        modifier(MonitorMenuPickerStyle())
    }
}

private struct MonitorMenuPickerStyle: ViewModifier {
    @Environment(\.native) private var palette

    func body(content: Content) -> some View {
        content
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(palette.tint)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 2)
            .background(palette.well.opacity(0.7), in: Capsule())
            .overlay { Capsule().strokeBorder(palette.hairline, lineWidth: 0.5).allowsHitTesting(false) }
    }
}
