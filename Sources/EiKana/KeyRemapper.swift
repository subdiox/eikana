import AppKit
import CoreGraphics
import EiKanaCore
import os.log

/// 左右のコマンドキーの「単押し」を英数/かなキーに変換する。
/// 単押しかどうかの判定は `SinglePressDetector` に任せ、ここでは CGEvent との変換と
/// イベントタップの管理だけを行う。
@MainActor
final class KeyRemapper {
    private static let leftCommandKeyCode: Int64 = 55   // kVK_Command
    private static let rightCommandKeyCode: Int64 = 54  // kVK_RightCommand
    private static let eisuKeyCode: CGKeyCode = 102     // kVK_JIS_Eisu
    private static let kanaKeyCode: CGKeyCode = 104     // kVK_JIS_Kana

    // IOLLEvent.h の device-dependent flags。左右どちらの⌘が押されているかを
    // イベント自身のフラグから正確に判定するために使う。
    private static let leftCommandDeviceFlag: UInt64 = 0x0000_0008   // NX_DEVICELCMDKEYMASK
    private static let rightCommandDeviceFlag: UInt64 = 0x0000_0010  // NX_DEVICERCMDKEYMASK

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.subdiox.eikana", category: "KeyRemapper")

    /// タップのコールバックから main actor へ渡す、イベントのうち必要な値だけ
    private struct TapEvent: Sendable {
        let type: CGEventType
        let keyCode: Int64
        let flags: UInt64
    }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var detector = SinglePressDetector()

    var isRunning: Bool { eventTap != nil }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }

        var mask: CGEventMask = 0
        let types: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged,
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .scrollWheel,
        ]
        for type in types {
            mask |= CGEventMask(1) << type.rawValue
        }

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            // イベントは書き換えずにそのまま返す。所有権を増やさないよう passUnretained で返す
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let tapEvent = TapEvent(
                type: type,
                keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                flags: event.flags.rawValue
            )
            // ランループソースはメインランループに登録しているので、ここは必ずメインスレッド
            MainActor.assumeIsolated {
                Unmanaged<KeyRemapper>.fromOpaque(userInfo).takeUnretainedValue().handle(tapEvent)
            }
            return Unmanaged.passUnretained(event)
        }

        // - listenOnly: イベントを書き換えないので、入力をせき止めない listenOnly で十分。
        //   コールバックが詰まってもシステムの入力配送を巻き込まない。
        // - セッションレベル: HIDレベル (.cghidEventTap) に作ると macOS 26 では
        //   キー送信との組み合わせで入力システム全体がデッドロックする。
        // listenOnly が作れない環境(入力監視の扱いが異なる macOS など)では、従来の defaultTap に戻す。
        // どちらでもイベントはそのまま返すので挙動は同じ。
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        let makeTap = { (options: CGEventTapOptions) in
            CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: options,
                eventsOfInterest: mask,
                callback: callback,
                userInfo: userInfo
            )
        }
        guard let tap = makeTap(.listenOnly) ?? makeTap(.defaultTap) else {
            Self.logger.error("イベントタップの作成に失敗")
            return false
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Self.logger.info("イベントタップを開始")
        return true
    }

    func stop() {
        detector.reset()
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
    }

    private func handle(_ event: TapEvent) {
        switch event.type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // タイムアウト等でシステムに無効化されたら自動復帰する
            Self.logger.warning("タップが無効化されたため再有効化 (type: \(event.type.rawValue))")
            detector.reset()
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        default:
            if let side = detector.handle(Self.detectorInput(for: event), at: .now) {
                postKeyPress(side == .left ? Self.eisuKeyCode : Self.kanaKeyCode)
            }
        }
    }

    private static func detectorInput(for event: TapEvent) -> SinglePressDetector.Input {
        guard event.type == .flagsChanged else {
            // 通常のキー入力・クリック・スクロール
            return .otherInput
        }

        let side: CommandSide
        let ownFlag: UInt64
        let otherFlag: UInt64
        switch event.keyCode {
        case leftCommandKeyCode:
            (side, ownFlag, otherFlag) = (.left, leftCommandDeviceFlag, rightCommandDeviceFlag)
        case rightCommandKeyCode:
            (side, ownFlag, otherFlag) = (.right, rightCommandDeviceFlag, leftCommandDeviceFlag)
        default:
            // ⌘以外の修飾キー(shift 等)の変化
            return .otherInput
        }

        if event.flags & ownFlag != 0 {
            return .commandDown(side, otherCommandHeld: event.flags & otherFlag != 0)
        }
        return .commandUp(side)
    }

    private func postKeyPress(_ keyCode: CGKeyCode) {
        // タップのコールバック内から同期的に post すると、イベント配送がこのコールバックの
        // 完了を待ったままデッドロックし、システム全体の入力が固まる(強制再起動になる)。
        // Task で main actor の次のジョブに回し、コールバックを先に返す。
        Task {
            Self.logger.info("キー送出: \(keyCode)")
            let source = CGEventSource(stateID: .hidSystemState)
            CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)?.post(tap: .cghidEventTap)
            CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)?.post(tap: .cghidEventTap)
        }
    }
}
