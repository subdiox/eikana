import AppKit
import CoreGraphics
import os.log

/// 左右のコマンドキーの「単押し」を英数/かなキーに変換する。
/// ⌘を押してから離すまでの間に他のキー入力・クリック・スクロールがあった場合は何もしないので、
/// ⌘C などのショートカットや ⌘クリックには影響しない。
final class KeyRemapper {
    private static let leftCommandKeyCode: Int64 = 55   // kVK_Command
    private static let rightCommandKeyCode: Int64 = 54  // kVK_RightCommand
    private static let eisuKeyCode: CGKeyCode = 102     // kVK_JIS_Eisu
    private static let kanaKeyCode: CGKeyCode = 104     // kVK_JIS_Kana

    // IOLLEvent.h の device-dependent flags。左右どちらの⌘が押されているかを
    // イベント自身のフラグから正確に判定するために使う。
    private static let leftCommandDeviceFlag: UInt64 = 0x0000_0008   // NX_DEVICELCMDKEYMASK
    private static let rightCommandDeviceFlag: UInt64 = 0x0000_0010  // NX_DEVICERCMDKEYMASK

    private static let logger = Logger(subsystem: "local.manabu.eikana", category: "KeyRemapper")

    /// キー送信は必ずタップのコールバックを抜けてから行う(下記 postKeyPress 参照)
    private let postQueue = DispatchQueue(label: "local.manabu.eikana.post")

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// 単押し判定中のキーコード。⌘が押されたらセットし、
    /// 離される前に他の入力があれば nil に戻す。
    private var candidateKeyCode: Int64?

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
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let remapper = Unmanaged<KeyRemapper>.fromOpaque(userInfo).takeUnretainedValue()
            remapper.handle(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }

        // タップは必ずセッションレベルに作る。HIDレベル (.cghidEventTap) に作ると
        // macOS 26 ではキー送信との組み合わせで入力システム全体がデッドロックする。
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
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
        candidateKeyCode = nil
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

    private func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // タイムアウト等でシステムに無効化されたら自動復帰する
            Self.logger.warning("タップが無効化されたため再有効化 (type: \(type.rawValue))")
            candidateKeyCode = nil
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        case .flagsChanged:
            handleFlagsChanged(event: event)
        default:
            // 通常のキー入力・クリック・スクロールが挟まったら単押しではない
            candidateKeyCode = nil
        }
    }

    private func handleFlagsChanged(event: CGEvent) {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

        let deviceFlag: UInt64
        switch keyCode {
        case Self.leftCommandKeyCode:
            deviceFlag = Self.leftCommandDeviceFlag
        case Self.rightCommandKeyCode:
            deviceFlag = Self.rightCommandDeviceFlag
        default:
            // ⌘以外の修飾キー(shift 等)の変化も単押しを打ち消す
            candidateKeyCode = nil
            return
        }

        let isKeyDown = event.flags.rawValue & deviceFlag != 0
        if isKeyDown {
            candidateKeyCode = keyCode
        } else {
            let shouldFire = candidateKeyCode == keyCode
            candidateKeyCode = nil
            if shouldFire {
                postKeyPress(keyCode == Self.leftCommandKeyCode ? Self.eisuKeyCode : Self.kanaKeyCode)
            }
        }
    }

    private func postKeyPress(_ keyCode: CGKeyCode) {
        // タップのコールバック内から同期的に post すると、イベント配送がこのコールバックの
        // 完了を待ったままデッドロックし、システム全体の入力が固まる(強制再起動になる)。
        // 必ず別キューに逃してコールバックを先に返す。
        postQueue.async {
            Self.logger.info("キー送出: \(keyCode)")
            let source = CGEventSource(stateID: .hidSystemState)
            CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)?.post(tap: .cghidEventTap)
            CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)?.post(tap: .cghidEventTap)
        }
    }
}
