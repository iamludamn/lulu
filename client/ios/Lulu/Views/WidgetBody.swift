import Charts
import LuluKit
import SwiftUI

struct WidgetBody: View {
    let widget: PanelWidget
    let botId: String
    let api: Api
    let interactive: Bool
    let onPrompt: (String) -> Void
    let onCheck: (Int, Bool) -> Void
    @State private var completion: Completion?
    @State private var showsCompleted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.padLayout) private var pad

    private struct Completion: Equatable {
        let id = UUID()
        let index: Int
        let item: PanelWidget.Item
    }

    private var compact: Bool { widget.size == .s }
    private var rowLimit: Int { widget.size == .l ? 8 : compact ? 2 : 3 }

    var body: some View {
        switch widget.body {
        case .stat(let value, let unit, let at, let delta, let spark):
            stat(value, unit: unit, at: at, delta: delta, spark: spark)
        case .gauge(let meters):
            gauge(meters)
        case .chart(let bars, let x, let series):
            chart(bars: bars, x: x, series: series)
        case .list(let items):
            if interactive && widget.pendingChecklistCount != nil {
                checklist(items)
            } else {
                list(items)
            }
        case .timeline(let events):
            timeline(events)
        case .note(let markdown):
            let note = MarkdownText(text: markdown)
                .font(compact ? .footnote : .callout)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            if pad != nil {
                note
            } else {
                note.mask(LinearGradient(stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            }
        case .media(let src, let caption):
            media(src, caption: caption)
        case .space(let src, _, _, let preview):
            SpacePreview(src: src, preview: preview, id: widget.id, botId: botId, api: api)
        case .weather(let city):
            WeatherBody(city: city, size: widget.size)
        case .actions(let buttons):
            actions(buttons)
        case .schedules(_, let rows):
            ScheduleSummary(rows: rows, expandsInline: interactive)
        case .unknown:
            Text("客户端暂不支持这种组件").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func stat(_ value: PanelWidget.Value, unit: String?, at: Double?, delta: PanelWidget.Delta?, spark: [Double]) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: 0)
                Group {
                    if let at {
                        let date = Date(timeIntervalSince1970: at / 1000)
                        Text(date, style: date > .now ? .relative : .date)
                            .font(.system(size: compact ? 24 : 30, weight: .bold, design: .rounded))
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(display(value)).font(.system(size: compact ? 34 : 40, weight: .bold, design: .rounded))
                            if let unit { Text(unit).font(.headline).foregroundStyle(.secondary) }
                        }
                    }
                }
                .foregroundStyle(widget.tone.map { $0 == .neutral ? Color.primary : $0.color } ?? .primary)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText())
                if let delta {
                    Text(delta.text).font(.footnote.weight(.semibold)).foregroundStyle(delta.tone.color).lineLimit(1)
                }
            }
            if !compact && spark.count > 1 {
                Chart(Array(spark.enumerated()), id: \.offset) { index, point in
                    AreaMark(x: .value("i", index), y: .value("v", point))
                        .foregroundStyle(.linearGradient(colors: [tint.opacity(0.3), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("i", index), y: .value("v", point))
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(maxWidth: .infinity, maxHeight: 70)
            }
        }
    }

    private var tint: Color { widget.tone?.color ?? .accentColor }

    private func display(_ value: PanelWidget.Value) -> String {
        switch value {
        case .number(let number): number.formatted(.number.precision(.fractionLength(0...2)))
        case .text(let text): text
        }
    }

    @ViewBuilder
    private func gauge(_ meters: [PanelWidget.Meter]) -> some View {
        if compact {
            HStack {
                Spacer()
                ZStack {
                    ForEach(Array(meters.prefix(3).enumerated()), id: \.offset) { index, meter in
                        let inset = CGFloat(index) * 15
                        Circle().stroke(Color.primary.opacity(0.1), lineWidth: 11).padding(inset)
                        Circle()
                            .trim(from: 0, to: fraction(meter))
                            .stroke((meter.tone ?? .accent).color, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(inset)
                    }
                    if meters.count == 1 {
                        Text(fraction(meters[0]), format: .percent.precision(.fractionLength(0)))
                            .font(.system(.callout, design: .rounded).weight(.bold))
                    }
                }
                .frame(width: 92, height: 92)
                Spacer()
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(meters.enumerated()), id: \.offset) { _, meter in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(meter.label).font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(display(.number(meter.value))) / \(display(.number(meter.max)))")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: fraction(meter)).tint((meter.tone ?? .accent).color)
                    }
                }
            }
        }
    }

    private func fraction(_ meter: PanelWidget.Meter) -> Double {
        meter.max > 0 ? min(max(meter.value / meter.max, 0), 1) : 0
    }

    private func chart(bars: Bool, x: [String], series: [PanelWidget.Series]) -> some View {
        let points = series.flatMap { line in
            line.values.prefix(x.count).enumerated().map { index, value in (line: line.name, tone: line.tone, x: x[index], y: value) }
        }
        return Chart(Array(points.enumerated()), id: \.offset) { _, point in
            if bars {
                BarMark(x: .value("x", point.x), y: .value("y", point.y))
                    .foregroundStyle(by: .value("series", point.line))
                    .cornerRadius(4)
            } else {
                LineMark(x: .value("x", point.x), y: .value("y", point.y))
                    .foregroundStyle(by: .value("series", point.line))
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.catmullRom)
            }
        }
        .chartForegroundStyleScale(domain: series.map(\.name), range: series.enumerated().map { index, line in line.tone?.color ?? defaultSeries[index % defaultSeries.count] })
        .chartLegend(series.count > 1 ? .visible : .hidden)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.caption2) }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel().font(.caption2)
            }
        }
        .frame(minHeight: 80)
    }

    private var defaultSeries: [Color] { [.accentColor, .orange, .green] }

    private func checklist(_ items: [PanelWidget.Item]) -> some View {
        let pending = items.indices.filter { items[$0].done == false }
        let completed = items.indices.filter { items[$0].done == true }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(pending, id: \.self) { index in
                if index != pending.first { checklistDivider }
                Button {
                    var item = items[index]
                    item.done = true
                    completion = Completion(index: index, item: item)
                    onCheck(index, true)
                } label: {
                    listRow(items[index]).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("标记为完成")
            }
            if !completed.isEmpty {
                DisclosureGroup(isExpanded: $showsCompleted) {
                    ForEach(completed, id: \.self) { index in
                        Button {
                            restore(index)
                        } label: {
                            listRow(items[index]).frame(minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("恢复为待办")
                    }
                } label: {
                    Text(showsCompleted ? "收起已完成" : "查看已完成（\(completed.count)）")
                        .font(.caption.weight(.medium))
                        .frame(minHeight: 44)
                }
                .tint(.primary)
            }
            if let completion, items.indices.contains(completion.index), items[completion.index] == completion.item {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text("已完成「\(completion.item.title)」")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button {
                        restore(completion.index)
                    } label: {
                        Text("撤销")
                            .fontWeight(.semibold)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                .font(.caption)
                .padding(.leading, 10)
                .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 12))
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: completion)
        .task(id: completion?.id) {
            guard let id = completion?.id else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            if completion?.id == id { completion = nil }
        }
        .sensoryFeedback(.selection, trigger: items.compactMap(\.done))
    }

    private func restore(_ index: Int) {
        if completion?.index == index { completion = nil }
        onCheck(index, false)
    }

    private var checklistDivider: some View {
        Divider()
            .opacity(0.3)
            .padding(.leading, 28)
            .padding(.trailing, 12)
    }

    private func list(_ items: [PanelWidget.Item]) -> some View {
        ViewThatFits(in: .vertical) {
            ForEach(Array(stride(from: min(items.count, rowLimit), through: 1, by: -1)), id: \.self) { rows in
                listRows(items, rows: rows)
            }
        }
    }

    private func listRows(_ items: [PanelWidget.Item], rows: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.prefix(rows).enumerated()), id: \.offset) { index, item in
                if index > 0 { Divider().opacity(0.6) }
                if let done = item.done, interactive {
                    Button { onCheck(index, !done) } label: { listRow(item) }
                        .buttonStyle(.plain)
                } else {
                    listRow(item)
                }
            }
            if items.count > rows {
                Text("还有 \(items.count - rows) 项").font(.caption).foregroundStyle(.secondary).padding(.top, widget.size == .l ? 4 : 2)
            }
        }
        .sensoryFeedback(.selection, trigger: items.compactMap(\.done))
    }

    private func listRow(_ item: PanelWidget.Item) -> some View {
        HStack(spacing: 10) {
            if let done = item.done {
                if interactive {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(done ? Color.accentColor : .secondary)
                } else {
                    Image(systemName: done ? "checkmark" : "minus")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                        .accessibilityLabel(done ? "已完成" : "未完成")
                }
            } else if let tone = item.tone {
                Circle().fill(tone.color).frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .strikethrough(item.done == true)
                    .foregroundStyle(item.done == true ? .secondary : .primary)
                    .lineLimit(pad == nil ? 1 : nil)
                if let subtitle = item.subtitle, !compact {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(pad == nil ? 1 : nil)
                }
            }
            Spacer(minLength: 6)
            if let value = item.value {
                Text(value)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(item.tone == .bad || item.tone == .warn ? item.tone!.color : .secondary)
                    .lineLimit(pad == nil ? 1 : nil)
            }
        }
        .padding(.vertical, widget.size == .l ? 6 : 4)
        .contentShape(.rect)
    }

    private func timeline(_ events: [PanelWidget.Event]) -> some View {
        let sorted = events.sorted { $0.at < $1.at }
        let now = Date.now.timeIntervalSince1970 * 1000
        let upcoming = sorted.firstIndex { ($0.end ?? $0.at) >= now } ?? sorted.count
        let shown = widget.size == .l ? Array(sorted) : Array(sorted[upcoming...].prefix(compact ? 1 : 2))
        return VStack(alignment: .leading, spacing: 8) {
            if shown.isEmpty {
                Text("今天没有更多安排").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { index, event in
                if widget.size == .l && index == upcoming - (sorted.count - shown.count) && index > 0 {
                    HStack(spacing: 6) {
                        Text("现在").font(.caption2.weight(.bold)).foregroundStyle(.red)
                        Rectangle().fill(.red).frame(height: 1)
                    }
                }
                let date = Date(timeIntervalSince1970: event.at / 1000)
                HStack(alignment: .top, spacing: 10) {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: pad == nil ? 42 : nil, alignment: .leading)
                        .padding(.top, 1)
                    RoundedRectangle(cornerRadius: 2).fill((event.tone ?? .accent).color).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.title).font(.subheadline.weight(.semibold)).lineLimit(pad == nil ? 1 : nil)
                        Text(event.detail ?? date.formatted(.relative(presentation: .named)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(pad == nil ? 1 : nil)
                    }
                }
                .opacity((event.end ?? event.at) < now ? 0.55 : 1)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func media(_ src: String, caption: String?) -> some View {
        Color.clear
            .overlay {
                AsyncImage(url: resolve(src)) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    case .failure: Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                    default: ProgressView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(height: widget.size == .l ? 240 : nil)
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                if let caption {
                    Text(caption)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .glassEffect(.regular, in: .capsule)
                        .padding(8)
                }
            }
    }

    private func resolve(_ src: String) -> URL? {
        ArtifactAddress(src).map { api.artifactURL(botId, $0) } ?? URL(string: src)
    }

    private func actions(_ buttons: [PanelWidget.Button]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: compact ? 1 : 2), spacing: 8) {
            ForEach(Array(buttons.prefix(compact ? 1 : 4).enumerated()), id: \.offset) { _, button in
                Button { onPrompt(button.prompt) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: button.icon ?? "sparkles").font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
                        Text(button.label).font(.subheadline.weight(.semibold))
                            .lineLimit(pad == nil ? 2 : nil)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.paper.opacity(0.7), in: .rect(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!interactive)
            }
        }
    }
}
