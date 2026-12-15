import Carbon
import AppKit
import CoreGraphics
import EiKanaCore
import os.log

/// 左右のコマンドキーの「単押し」を英数/かなの入力ソース切り替えに使う。
/// 単押しかどうかの判定は `SinglePressDetector` に任せ、ここでは CGEvent との変換と
/// イベントタップの管理だけを行う。
@MainActor
final class KeyRemapper {
    private static let leftCommandKeyCode: Int64 = 55   // kVK_Command
    private static let rightCommandKeyCode: Int64 = 54  // kVK_RightCommand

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

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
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
                // 入力ソースの変更はタップのコールバックを抜けてから行う。
                Task { [weak self] in
                    guard self?.isRunning == true else { return }
                    Self.selectInputSource(for: side)
                }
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

    static func selectInputSource(for side: CommandSide) {
        let source = side == .left
            ? TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue()
            : japaneseInputSource()
        guard let source else {
            logger.warning("切り替え先の入力ソースがありません")
            return
        }
        let status = TISSelectInputSource(source)
        if status != noErr {
            logger.error("入力ソースの変更に失敗: \(status)")
        }
    }

    private static func japaneseInputSource() -> TISInputSource? {
        // 複数の IME がある場合は直近の日本語 IME のひらがなモードを優先する。
        let preferred = TISCopyInputSourceForLanguage("ja" as CFString)?.takeRetainedValue()
        let filter = [
            kTISPropertyInputModeID as String: "com.apple.inputmethod.Japanese",
            kTISPropertyInputSourceIsSelectCapable as String: true
        ] as CFDictionary
        let modes = TISCreateInputSourceList(filter, false).takeRetainedValue() as! [TISInputSource]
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
