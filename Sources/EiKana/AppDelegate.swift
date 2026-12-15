import AppKit
import CoreGraphics
import ServiceManagement
import Sparkle

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let remapper = KeyRemapper()
    private let updateDriverDelegate = UpdateDriverDelegate()
    /// 自動アップデート(Sparkle)。設定は Info.plist の SU* キー
    private lazy var updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: updateDriverDelegate
    )
    private var permissionTask: Task<Void, Never>?

    private var statusLineItem: NSMenuItem?
    private var toggleItem: NSMenuItem?
    private var loginMenuItem: NSMenuItem?

    private static let enabledDefaultsKey = "remapEnabled"

    private var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledDefaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledDefaultsKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if handOffToRunningInstance() { return }
        _ = updaterController
        setupStatusItem()

        let crashedLastTime = checkAndClearCrashGuard()
        if crashedLastTime {
            // 前回、変換動作中に強制終了された形跡がある。フリーズの無限ループを
            // 防ぐため、自動では再開せずユーザーの操作を待つ。
            isEnabled = false
            showCrashGuardAlert()
        }

        if isEnabled && !CGPreflightListenEventAccess() {
            Task { self.promptForInputMonitoring() }
        }
        updateRemapperState()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopRemapper()
    }

    /// 動作中にアプリケーションフォルダなどから開き直されたとき。
    /// メニューバーのアイコンを消してしまっても、ここから表示を戻したり終了したりできるようにする。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        restoreStatusItem()
        return false
    }

    // MARK: - クラッシュガード
    // 変換動作中はマーカーファイルを置き、正常終了時に消す。
    // 起動時にマーカーが残っていたら前回はフリーズ→強制再起動だった可能性が高い。

    private lazy var crashGuardURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EiKana", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tap-active")
    }()

    private func checkAndClearCrashGuard() -> Bool {
        let exists = FileManager.default.fileExists(atPath: crashGuardURL.path)
        try? FileManager.default.removeItem(at: crashGuardURL)
        return exists
    }

    private func showCrashGuardAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "キー変換を停止した状態で起動しました"
        alert.informativeText = "前回、キー変換の動作中にMacが正常終了しなかった形跡があります。安全のため変換はオフになっています。メニューバーの「⌘あ」から「左⌘→英数 / 右⌘→かな」を選ぶと再開できます。"
        alert.runModal()
    }

    private func startRemapper() {
        guard !remapper.isRunning else { return }
        if remapper.start() {
            try? Data().write(to: crashGuardURL)
        }
    }

    private func stopRemapper() {
        remapper.stop()
        try? FileManager.default.removeItem(at: crashGuardURL)
    }

    // MARK: - 多重起動防止

    /// すでに別のプロセスが動いていれば、そちらを開き直して(= 再表示を頼んで)自分は終了する。
    /// - Returns: 終了する場合は true
    private func handOffToRunningInstance() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier,
              let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                  .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier })
        else { return false }

        if let url = running.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
                Task { @MainActor in NSApp.terminate(nil) }
            }
        } else {
            NSApp.terminate(nil)
        }
        return true
    }

    // MARK: - メニューバー

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // ⌘ドラッグでメニューバーから外せるようにし、外した状態は autosaveName で保存される。
        // 外したあとは、アプリを開き直すと restoreStatusItem() で戻せる
        item.autosaveName = "EikanaStatusItem"
        item.behavior = .removalAllowed
        item.button?.title = "⌘あ"
        item.button?.toolTip = "Eikana — 左⌘で英数 / 右⌘でかな"

        let menu = NSMenu()
        menu.delegate = self

        let statusLine = NSMenuItem(title: "状態を確認中…", action: nil, keyEquivalent: "")
        menu.addItem(statusLine)
        statusLineItem = statusLine

        menu.addItem(.separator())

        let toggle = NSMenuItem(
            title: "左⌘→英数 / 右⌘→かな",
            action: #selector(toggleEnabled(_:)),
            keyEquivalent: ""
        )
        toggle.target = self
        menu.addItem(toggle)
        toggleItem = toggle

        let login = NSMenuItem(
            title: "ログイン時に起動",
            action: #selector(toggleLoginItem(_:)),
            keyEquivalent: ""
        )
        login.target = self
        menu.addItem(login)
        loginMenuItem = login

        menu.addItem(.separator())

        let monitoringSettings = NSMenuItem(
            title: "入力監視設定を開く…",
            action: #selector(openInputMonitoringSettings(_:)),
            keyEquivalent: ""
        )
        monitoringSettings.target = self
        menu.addItem(monitoringSettings)

        let update = NSMenuItem(
            title: "アップデートを確認…",
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
            keyEquivalent: ""
        )
        update.target = updaterController
        menu.addItem(update)

        let bugReport = NSMenuItem(
            title: "バグを報告…",
            action: #selector(reportBug(_:)),
            keyEquivalent: ""
        )
        bugReport.target = self
        menu.addItem(bugReport)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "Eikana を終了",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApp
        menu.addItem(quit)

        item.menu = menu
        statusItem = item
        refreshMenuState()
    }

    private func restoreStatusItem() {
        statusItem?.isVisible = true

        // システム設定でメニューバーへの表示が許可されていないと、アプリ側からは表示できない。
        // その場合でも終了や設定変更ができるよう、ダイアログを出す
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Eikana は動作中です"
        alert.informativeText = "メニューバーに「⌘あ」を表示しました。表示されない場合は、システム設定の「メニューバー」で Eikana を許可してください。"
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "メニューバーの設定を開く…")
        alert.addButton(withTitle: "Eikana を終了")
        switch alert.runModal() {
        case .alertSecondButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        case .alertThirdButtonReturn:
            NSApp.terminate(nil)
        default:
            break
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshMenuState()
    }

    private func refreshMenuState() {
        let trusted = CGPreflightListenEventAccess()
        if !trusted {
            statusLineItem?.title = "⚠️ 入力監視の許可が必要です"
        } else if remapper.isRunning {
            statusLineItem?.title = "動作中"
        } else {
            statusLineItem?.title = "オフ"
        }
        toggleItem?.state = isEnabled ? .on : .off
        loginMenuItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
        statusItem?.button?.appearsDisabled = !(trusted && remapper.isRunning)
    }

    // MARK: - 入力監視許可

    private func promptForInputMonitoring() {
        guard isEnabled, !CGPreflightListenEventAccess() else {
            updateRemapperState()
            return
        }

        // macOS が許可ダイアログを再表示しない場合も、設定への導線を用意する。
        NSApp.activate(ignoringOtherApps: true)
        if CGRequestListenEventAccess() {
            updateRemapperState()
            return
        }
        let alert = NSAlert()
        alert.messageText = "入力監視を許可してください"
        alert.informativeText = "Eikanaは左右の⌘キーの単押しを検出するために入力監視を使います。システム設定の「入力監視」で「Eikana」をオンにしてください。"
        alert.addButton(withTitle: "入力監視の設定を開く")
        alert.addButton(withTitle: "あとで")
        if alert.runModal() == .alertFirstButtonReturn {
            openInputMonitoringSettings(nil)
        }

        // 許可されたら自動で変換を開始する
        permissionTask?.cancel()
        permissionTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                if CGPreflightListenEventAccess() {
                    self.permissionTask = nil
                    self.updateRemapperState()
                    return
                }
            }
        }
    }

    // MARK: - 状態更新

    private func updateRemapperState() {
        if isEnabled && CGPreflightListenEventAccess() {
            startRemapper()
        } else {
            stopRemapper()
        }
        refreshMenuState()
    }

    // MARK: - メニュー操作

    @objc private func toggleEnabled(_ sender: NSMenuItem) {
        isEnabled.toggle()
        if isEnabled && !CGPreflightListenEventAccess() {
            promptForInputMonitoring()
        }
        updateRemapperState()
    }

    @objc private func toggleLoginItem(_ sender: NSMenuItem) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "ログイン項目の変更に失敗しました"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        refreshMenuState()
    }

    @objc private func reportBug(_ sender: NSMenuItem) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let body = """
        ■ どんな不具合ですか？
        （ここに書いてください）

        ■ 直前に何をしましたか？（再現手順）
        （ここに書いてください）

        ---
        アプリ: Eikana v\(version)
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        """

        // GitHub Issues の新規作成画面を、タイトルと本文を埋めた状態で開く
        var components = URLComponents(string: "https://github.com/subdiox/eikana/issues/new")!
        components.queryItems = [
            URLQueryItem(name: "title", value: "【バグ報告】Eikana v\(version)"),
            URLQueryItem(name: "body", value: body),
            URLQueryItem(name: "labels", value: "bug"),
        ]
        guard let url = components.url else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openInputMonitoringSettings(_ sender: NSMenuItem?) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") else { return }
        NSWorkspace.shared.open(url)
    }
}

/// メニューバー常駐アプリ向けに、定期チェックで見つかったアップデートを
/// 前面に割り込まずに知らせる(Sparkle の "gentle reminders")
final class UpdateDriverDelegate: NSObject, SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
