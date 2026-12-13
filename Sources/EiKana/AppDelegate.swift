import AppKit
import ApplicationServices
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let remapper = KeyRemapper()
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
        terminateIfAlreadyRunning()
        setupStatusItem()

        let crashedLastTime = checkAndClearCrashGuard()
        if crashedLastTime {
            // 前回、変換動作中に強制終了された形跡がある。フリーズの無限ループを
            // 防ぐため、自動では再開せずユーザーの操作を待つ。
            isEnabled = false
            showCrashGuardAlert()
        }

        if !AXIsProcessTrusted() {
            promptForAccessibility()
        }
        updateRemapperState()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopRemapper()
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

    private func terminateIfAlreadyRunning() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !others.isEmpty {
            NSApp.terminate(nil)
        }
    }

    // MARK: - メニューバー

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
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

        let ax = NSMenuItem(
            title: "アクセシビリティ設定を開く…",
            action: #selector(openAccessibilitySettings(_:)),
            keyEquivalent: ""
        )
        ax.target = self
        menu.addItem(ax)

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

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshMenuState()
    }

    private func refreshMenuState() {
        let trusted = AXIsProcessTrusted()
        if !trusted {
            statusLineItem?.title = "⚠️ アクセシビリティの許可が必要です"
        } else if remapper.isRunning {
            statusLineItem?.title = "動作中"
        } else {
            statusLineItem?.title = "オフ"
        }
        toggleItem?.state = isEnabled ? .on : .off
        loginMenuItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
        statusItem?.button?.appearsDisabled = !(trusted && remapper.isRunning)
    }

    // MARK: - アクセシビリティ許可

    private func promptForAccessibility() {
        // kAXTrustedCheckOptionPrompt はグローバル変数で Swift 6 では参照できないため、同じ値の文字列を使う
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)

        // 許可されたら自動で変換を開始する
        permissionTask?.cancel()
        permissionTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                if AXIsProcessTrusted() {
                    self.permissionTask = nil
                    self.updateRemapperState()
                    return
                }
            }
        }
    }

    // MARK: - 状態更新

    private func updateRemapperState() {
        if isEnabled && AXIsProcessTrusted() {
            startRemapper()
        } else {
            stopRemapper()
        }
        refreshMenuState()
    }

    // MARK: - メニュー操作

    @objc private func toggleEnabled(_ sender: NSMenuItem) {
        isEnabled.toggle()
        if isEnabled && !AXIsProcessTrusted() {
            promptForAccessibility()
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

        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "manablog.ai@gmail.com"
        components.queryItems = [
            URLQueryItem(name: "subject", value: "【バグ報告】Eikana v\(version)"),
            URLQueryItem(name: "body", value: body),
        ]
        guard let url = components.url else { return }
        if !NSWorkspace.shared.open(url) {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "メールクライアントを開けませんでした"
            alert.informativeText = "お手数ですが manablog.ai@gmail.com へ直接お送りください。"
            alert.runModal()
        }
    }

    @objc private func openAccessibilitySettings(_ sender: NSMenuItem) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }
}
