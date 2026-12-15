import Carbon
import EiKanaCore
import os.log

@MainActor
enum InputSourceSwitcher {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.subdiox.eikana", category: "InputSourceSwitcher"
    )

    static func select(_ side: CommandSide) async {
        guard let source = target(for: side) else {
            logger.warning("切り替え先の入力ソースがありません")
            return
        }

        // 表示が既に目的の入力ソースでも、入力先の IME が無効な場合は再選択が必要。
        await route(
            focusedPID: TextServicesManager.focusedPID,
            request: { try await TextServicesManager.select(source, in: $0) },
            fallback: {
                let status = TISSelectInputSource(source)
                if status != noErr {
                    logger.error("入力ソースの変更に失敗: \(status)")
                }
            }
        )
    }

    static func route(
        focusedPID: () -> pid_t?,
        request: (pid_t) async throws -> Void,
        fallback: () -> Void
    ) async {
        guard !Task.isCancelled else { return }
        guard let pid = focusedPID(), pid != getpid() else {
            fallback()
            return
        }
        do {
            try await request(pid)
        } catch {
            // 応答待ちの間に別の切り替えやフォーカス移動があれば、古い要求を再送しない。
            guard !Task.isCancelled, focusedPID() == pid else { return }
            logger.debug("TSM の選択に失敗: \(String(describing: error), privacy: .public)")
            fallback()
        }
    }

    private static func target(for side: CommandSide) -> TISInputSource? {
        switch side {
        case .left: TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue()
        case .right: japaneseInputSource()
        }
    }

    private static func japaneseInputSource() -> TISInputSource? {
        // 複数の IME がある場合は直近の日本語 IME のひらがなモードを優先する。
        let preferred = TISCopyInputSourceForLanguage("ja" as CFString)?.takeRetainedValue()
        let filter = [
            kTISPropertyInputModeID as String: "com.apple.inputmethod.Japanese",
            kTISPropertyInputSourceIsSelectCapable as String: true
        ] as CFDictionary
        // 有効なひらがなモードがない場合は空配列ではなく nil が返る。
        guard let modes = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else {
            return nil
        }
        if let preferred, let bundle = bundleID(preferred),
           let match = modes.first(where: { bundleID($0) == bundle }) {
            return match
        }
        return modes.first
    }

    private static func bundleID(_ source: TISInputSource) -> String? {
        guard let value = TISGetInputSourceProperty(source, kTISPropertyBundleID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
    }
}
