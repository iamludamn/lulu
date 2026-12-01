import Foundation

@main struct ExperienceChecks {
    @MainActor static func main() async throws {
        checkScrollThresholds()
        checkPadLayout()
        checkChatObjectContext()
        checkPreferencesUpgrade()
        try await checkDraftPersistence()
        print("iOS experience checks passed")
    }

    private static func checkPadLayout() {
        func layout(_ width: CGFloat, _ height: CGFloat, accessibility: Bool = false) -> PadLayout {
            PadLayout(width: width, height: height, accessibilityText: accessibility)
        }

        let narrow = layout(320, 720)
        let compact = layout(599, 720)
        let portrait = layout(744, 1133)
        let landscape = layout(1133, 744)
        precondition(narrow.galleryColumns == 1 && compact.galleryColumns == 3)
        precondition(compact.widthTier == .compact && compact.panelColumns == 1)
        precondition(layout(600, 720).widthTier == .medium)
        precondition(layout(879, 720).widthTier == .medium)
        precondition(layout(880, 720).widthTier == .wide)
        precondition(portrait.panelColumns == 2 && portrait.galleryColumns == 4 && portrait.galleryToolbar)
        precondition(landscape.panelColumns == 3 && landscape.galleryColumns == 6 && landscape.galleryToolbar)
        precondition(!compact.galleryToolbar && compact.chatBubbleMargin < portrait.chatBubbleMargin)
        precondition(layout(920, 740).galleryColumns == 5)
        precondition(layout(744, 1133, accessibility: true).galleryColumns == 3)
        precondition(layout(1133, 744, accessibility: true).galleryColumns == 4)
        precondition(narrow.formWidth == 320 && narrow.chatWidth == 320 && narrow.noteWidth == 320)
        precondition(portrait.formWidth == 520 && portrait.chatWidth == 632 && portrait.noteWidth == 660)
        precondition(landscape.chatWidth == 632 && landscape.panelWidth == 1024 && landscape.galleryWidth == 1080)
        precondition(landscape.chatPaneWidth == 472 && landscape.width - landscape.chatPaneWidth == 661)
        precondition(landscape.chatDetailPlacement(.closed) == .closed)
        precondition(landscape.chatDetailPlacement(.automatic) == .alongside)
        precondition(landscape.chatDetailPlacement(.expanded) == .full)
        precondition(portrait.chatDetailPlacement(.automatic) == .full)
        precondition(layout(1024, 1366).chatDetailPlacement(.automatic) == .full)
        precondition(layout(810, 650).chatDetailPlacement(.automatic) == .full)
        precondition(layout(1133, 744, accessibility: true).chatDetailPlacement(.automatic) == .full)
        precondition(landscape.readerWidth == 700 && landscape.voiceTranscriptWidth == 560)
        precondition(narrow.readerWidth == 320 && narrow.voiceTranscriptWidth == 320)
        precondition(landscape.panelSpan(small: true, space: false) == 1)
        precondition(landscape.panelSpan(small: false, space: false) == 2)
        precondition(landscape.panelSpan(small: true, space: true) == 3)
        precondition(portrait.panelSpan(small: false, space: true) == 2)
        precondition(compact.panelSpan(small: false, space: true) == 1)
        precondition(landscape.panelRows([1, 2, 2, 3, 1, 1], span: { $0 }) == [[1, 2], [2], [3], [1, 1]])
        precondition(portrait.voiceMode == .portrait && landscape.voiceMode == .landscape)
        precondition(compact.voiceMode == .compact)
        precondition(layout(1133, 519).voiceMode == .compact && layout(1133, 519).shortHeight)
        precondition(layout(1133, 520).voiceMode == .landscape && !layout(1133, 520).shortHeight)
        precondition(layout(1133, 620, accessibility: true).voiceMode == .compact)
        precondition(layout(1133, 640, accessibility: true).voiceMode == .landscape)
    }

    private static func checkChatObjectContext() {
        let space = ChatObjectContext(title: "资料", source: .space(id: "example", artifact: "artifact://spaces/example/index.html@3"))
        precondition(space.message("继续看看？") == "关于 Space「资料」（example，artifact://spaces/example/index.html@3）\n\n继续看看？")
        let reply = ChatObjectContext(title: "全文", source: .reply(id: "call-example", summary: "这是摘要。"))
        precondition(reply.message("帮我补充一段。\n用列表。") == "关于「全文」（回复 ID：call-example）\n回复摘要：这是摘要。\n\n帮我补充一段。\n用列表。")
    }

    private static func checkScrollThresholds() {
        var state = ChatBottomState()
        state.update(distance: 160, userScrolling: false)
        precondition(state.pinned && !state.showJump)
        state.update(distance: 64, userScrolling: true)
        precondition(state.pinned && !state.showJump)
        state.update(distance: 65, userScrolling: true)
        precondition(!state.pinned && state.showJump)
        state.update(distance: 40, userScrolling: true)
        precondition(!state.pinned && state.showJump)
        state.update(distance: 12, userScrolling: false)
        precondition(!state.pinned && state.showJump)
        state.update(distance: 24, userScrolling: true)
        precondition(state.pinned && !state.showJump)
        state.update(distance: 160, userScrolling: true)
        state.followLatest()
        state.update(distance: 100, userScrolling: false)
        precondition(state.pinned && !state.showJump)
        state.update(distance: 100, userScrolling: true)
        precondition(!state.pinned && state.showJump)
    }

    @MainActor private static func checkPreferencesUpgrade() {
        let suite = "lulu.preferences.check.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("No defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let readSuffix = "longReply.read.https://example.com.main.row-id"
        let weather = Data([1, 2, 3])
        defaults.set("https://example.com", forKey: "pistack.server")
        defaults.set("old", forKey: "pistack.wallpaper")
        defaults.set("new", forKey: AppPreferences.wallpaper)
        defaults.set("unsent", forKey: "pistack.draft.main")
        defaults.set(true, forKey: "pistack.\(readSuffix)")
        defaults.set(weather, forKey: "pistack.weather.Singapore")

        AppPreferences.migrateLegacyKeys(in: defaults, domain: suite)
        precondition(defaults.string(forKey: AppPreferences.server) == "https://example.com")
        precondition(defaults.string(forKey: AppPreferences.wallpaper) == "new")
        precondition(defaults.bool(forKey: "lulu.\(readSuffix)"))
        precondition(defaults.data(forKey: "lulu.weather.Singapore") == weather)
        precondition(defaults.persistentDomain(forName: suite)?.keys.contains { $0.hasPrefix("pistack.") } == false)

        let draft = ChatDraft(botId: "main", defaults: defaults)
        precondition(draft.text == "unsent")
        draft.text = ""
        AppPreferences.migrateLegacyKeys(in: defaults, domain: suite)
        precondition(ChatDraft(botId: "main", defaults: defaults).text == "")
    }

    @MainActor private static func checkDraftPersistence() async throws {
        let suite = "lulu.experience.check.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("No defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let draft = ChatDraft(botId: "bot", defaults: defaults)
        let key = "lulu.draft.bot"
        draft.text = "first"
        draft.text = "latest"
        precondition(defaults.string(forKey: key) == nil)
        try await Task.sleep(for: .milliseconds(600))
        precondition(defaults.string(forKey: key) == "latest")
        draft.text = "background"
        draft.flush()
        precondition(ChatDraft(botId: "bot", defaults: defaults).text == "background")
        draft.text = "unsent"
        draft.text = ""
        try await Task.sleep(for: .milliseconds(500))
        precondition(defaults.string(forKey: key) == nil)
    }
}
