import LuluKit
import SwiftUI

struct InspectorView: View {
    let store: BotStore
    let botId: String
    let api: Api
    @Environment(\.dismiss) private var dismiss
    @Environment(\.padLayout) private var pad
    @State private var skyWeather: SkyWeather?
    @State private var skyLoading = false
    @AppStorage("lulu.sky.city") private var skyCity = ""
    @AppStorage(AppPreferences.wallpaper) private var wallpaper = WallpaperTheme.sky

    private var snapshot: BotStore.Snapshot { store.snapshot }

    var body: some View {
        let tasks = subtasks(of: snapshot.progress).sorted { $0.running && !$1.running }
        NavigationStack {
            List {
                Section {
                    NavigationLink { MemoryView(botId: botId, api: api) } label: { Label("记忆", systemImage: "brain") }
                    NavigationLink { ScheduleView(botId: botId, api: api) } label: { Label("定时任务", systemImage: "clock") }
                }
                Section { model }
                Section("子任务") {
                    if tasks.isEmpty { Text("暂无子任务").foregroundStyle(.secondary) }
                    ForEach(tasks) { task in
                        HStack(spacing: 10) {
                            if task.running { ProgressView().controlSize(.small) } else { Image(systemName: "checkmark.circle").foregroundStyle(.secondary) }
                            Text(task.description)
                        }
                    }
                }
                Section("MCP") {
                    if snapshot.mcp.isEmpty { Text("未配置 MCP 服务器").foregroundStyle(.secondary) }
                    ForEach(snapshot.mcp) { server in mcpRow(server) }
                    Link(destination: api.base.appending(path: "mcp")) { Label("在网页中配置", systemImage: "safari") }
                }
                Section("背景") {
                    wallpaperPicker
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    TextField("天气城市（如 Hangzhou）", text: $skyCity)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                    Text(skyCity.isEmpty ? "未设置城市：天空仅随设备时间变化，无天气数据。" : "天空使用所填城市的天气与日出日落。城市名将发送至 Open-Meteo；同名城市取首个结果，请使用明确的城市名。离线最多沿用 3 小时，之后仅按设备时间显示。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !skyCity.isEmpty {
                        Text(skyLoading ? "正在查询城市…" : skyWeather.map { "\($0.city) · \($0.timezone) · 更新于 \($0.fetchedAt.formatted(date: .omitted, time: .shortened))" } ?? "天气不可用：仅随设备时间变化")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Link("天气数据：Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                } header: { Text("天空天气 · 仅晴空背景") }
                Section {
                    NavigationLink { SettingsView() } label: { Label("服务器", systemImage: "server.rack") }
                }
            }
            .padFormColumn()
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .padSheet(.form, phoneDetents: [.medium, .large])
        .task(id: skyCity) {
            skyWeather = nil
            skyLoading = !skyCity.isEmpty
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            let next = await SkyWeather.load(city: skyCity)
            guard !Task.isCancelled else { return }
            skyWeather = next
            skyLoading = false
        }
    }

    private var wallpaperPicker: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 12)], spacing: 12) {
            ForEach(WallpaperTheme.allCases) { theme in
                let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                let selected = wallpaper == theme
                Button { wallpaper = theme } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        WallpaperMesh(theme: theme)
                            .frame(height: 54)
                            .clipShape(shape)
                            .overlay { shape.strokeBorder(.primary.opacity(0.12)) }
                            .overlay(alignment: .bottomTrailing) {
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black)
                                        .padding(6)
                                }
                            }
                        Text(theme.title)
                            .font(.caption.weight(selected ? .bold : .regular))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .sensoryFeedback(.selection, trigger: wallpaper)
    }

    @ViewBuilder
    private var model: some View {
        if let config = snapshot.models {
            let value = config.model.map { "\($0.provider)/\($0.id)" } ?? "选择模型"
            NavigationLink {
                ModelSelectionView(store: store)
            } label: {
                if pad != nil {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("模型")
                        Text(value)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    LabeledContent("模型", value: value)
                }
            }
            .disabled(config.overridden || config.models.isEmpty)
            if config.overridden {
                Text("模型已由服务端环境变量固定，无法在这里切换").font(.footnote).foregroundStyle(.secondary)
            } else if config.models.isEmpty {
                Text("没有可用模型，请检查服务端的 API key 配置").font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            ProgressView()
        }
    }

    private func mcpRow(_ server: McpStatus) -> some View {
        let label: String
        switch server.state {
        case .idle: label = "准备连接"
        case .connected: label = "已连接"
        case .failed: label = "连接失败"
        case .needsAuth: label = "需要授权"
        }
        return HStack(alignment: pad != nil ? .firstTextBaseline : .center, spacing: 10) {
            Circle().fill(server.state == .connected ? Color.green : Color.orange).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                mcpHeading(server)
                Text("\(label) · \(server.tools) 个工具 · 检查于 \(Date(timeIntervalSince1970: server.checkedAt / 1000).formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(server.state == .connected ? Color.secondary : Color.orange)
                if let error = server.error { Text(error).font(.caption).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: pad != nil)
        }
    }

    @ViewBuilder
    private func mcpHeading(_ server: McpStatus) -> some View {
        let name = Text(server.name)
        let badge = Text(server.source == .bot ? "自定义" : "平台")
            .font(.caption2).padding(.horizontal, 6).background(.quaternary, in: Capsule())
        if pad != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { name; badge }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 4) { name; badge }
            }
        } else {
            HStack(spacing: 6) { name; badge }
        }
    }
}

private struct ModelSelectionView: View {
    let store: BotStore
    @Environment(\.padLayout) private var pad
    @State private var search = ""

    private var selection: ModelRef? { store.snapshot.models?.model }
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let config = store.snapshot.models
        let models = (config?.models ?? []).filter {
            query.isEmpty || "\($0.provider)/\($0.id)".localizedStandardContains(query)
        }
        let providers = Dictionary(grouping: models, by: \.provider)
        List {
            ForEach(providers.keys.sorted(), id: \.self) { provider in
                let options = (providers[provider] ?? []).sorted(by: precedes)
                Section(provider) {
                    if query.isEmpty {
                        let snapshots = options.filter { isSnapshot($0) && $0 != selection }
                        ForEach(options.filter { !isSnapshot($0) || $0 == selection }, id: \.self) { row($0) }
                        if !snapshots.isEmpty {
                            DisclosureGroup("历史快照（\(snapshots.count)）") {
                                ForEach(snapshots, id: \.self) { row($0) }
                            }
                        }
                    } else {
                        ForEach(options, id: \.self) { row($0) }
                    }
                }
            }
        }
        .padFormColumn()
        .overlay {
            if models.isEmpty && !query.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("模型")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "搜索模型或供应商")
    }

    private func row(_ model: ModelRef) -> some View {
        Button {
            if model != selection { store.selectModel(model) }
        } label: {
            HStack(alignment: pad != nil ? .firstTextBaseline : .center) {
                Text(model.id)
                    .fixedSize(horizontal: false, vertical: pad != nil)
                Spacer()
                if model == selection {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.primary)
        }
        .accessibilityAddTraits(model == selection ? .isSelected : [])
        .disabled(store.snapshot.models?.overridden != false)
    }

    private func isSnapshot(_ model: ModelRef) -> Bool {
        model.id.contains(/-[0-9]{4}-[0-9]{2}-[0-9]{2}$/)
    }

    private func precedes(_ first: ModelRef, _ second: ModelRef) -> Bool {
        if (first == selection) != (second == selection) { return first == selection }
        let firstLatest = first.id.hasSuffix("-latest")
        let secondLatest = second.id.hasSuffix("-latest")
        if firstLatest != secondLatest { return firstLatest }
        return first.id.localizedStandardCompare(second.id) == .orderedDescending
    }
}
