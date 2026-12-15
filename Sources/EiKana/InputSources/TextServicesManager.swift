import Carbon
import Foundation

/// 入力メニューと同様、キー入力先の Text Services Manager に選択を依頼する。
/// 非公開の ABI とメッセージ形式はここだけで扱う。
enum TextServicesManager {
    enum Failure: Error, Equatable {
        case unavailable
        case encoding
        case portUnavailable
        case transport(Int32)
        case invalidReply
        case rejected(Int)
    }

    private struct API {
        typealias Focus = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<DarwinBoolean>) -> OSStatus
        typealias ProcessID = @convention(c) (UnsafePointer<ProcessSerialNumber>, UnsafeMutablePointer<pid_t>) -> OSStatus
        typealias Encode = @convention(c) (TISInputSource, UnsafeMutablePointer<Unmanaged<AnyObject>?>) -> DarwinBoolean
        typealias Connect = @convention(c) (CFAllocator?, CFString, pid_t) -> Unmanaged<CFMessagePort>?

        let focus: Focus
        let processID: ProcessID
        let encode: Encode
        let connect: Connect

        init?() {
            guard let process = dlopen(nil, RTLD_LAZY) else { return nil }
            defer { dlclose(process) }
            guard let focus = dlsym(process, "CPSGetKeyFocusProcess"),
                  let pid = dlsym(process, "GetProcessPID"),
                  let encode = dlsym(process, "_CreateFlattenedInputSource"),
                  let connect = dlsym(process, "CFMessagePortCreatePerProcessRemote")
            else { return nil }

            self.focus = unsafeBitCast(focus, to: Focus.self)
            processID = unsafeBitCast(pid, to: ProcessID.self)
            self.encode = unsafeBitCast(encode, to: Encode.self)
            self.connect = unsafeBitCast(connect, to: Connect.self)
        }
    }

    private static let api = API()

    // 非アクティブパネルに入力中の場合、最前面アプリとキー入力先は一致しない。
    @MainActor
    static func focusedPID() -> pid_t? {
        guard let api else { return nil }
        var serial = ProcessSerialNumber()
        var flag: DarwinBoolean = false
        var pid: pid_t = 0
        guard api.focus(&serial, &flag) == noErr,
              api.processID(&serial, &pid) == noErr, pid > 0 else { return nil }
        return pid
    }

    @MainActor
    static func select(_ source: TISInputSource, in pid: pid_t) async throws {
        guard let api else { throw Failure.unavailable }
        var value: Unmanaged<AnyObject>?
        guard api.encode(source, &value).boolValue,
              let descriptor = value?.takeRetainedValue() else { throw Failure.encoding }
        let payload = ["tsmInputSourceSelectedInpSrcKey": descriptor]
        let data = try PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
        try await transport.send(data, to: pid)
    }

    // 同期 IPC はメインランループから離し、イベントタップの処理を妨げない。
    private static let transport = Transport()

    private actor Transport {
        func send(_ data: Data, to pid: pid_t) throws {
            try Task.checkCancellation()
            let name = "com.apple.tsm.portname" as CFString
            guard let port = api?.connect(nil, name, pid)?.takeRetainedValue() else {
                throw Failure.portUnavailable
            }
            let selectInputSource: Int32 = 7
            let timeout: CFTimeInterval = 0.2
            var response: Unmanaged<CFData>?
            let result = CFMessagePortSendRequest(
                port, selectInputSource, data as CFData, timeout, timeout,
                CFRunLoopMode.defaultMode.rawValue, &response
            )
            let reply = response?.takeRetainedValue()
            guard result == kCFMessagePortSuccess else { throw Failure.transport(result) }
            try validate(reply as Data?)
        }
    }

    static func validate(_ data: Data?) throws {
        guard let data, !data.isEmpty else { return }
        guard let reply = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { throw Failure.invalidReply }
        guard let value = reply["tsmInputModeReplyToServerErrorKey"] else { return }
        guard let code = value as? Int else { throw Failure.invalidReply }
        if code != 0 { throw Failure.rejected(code) }
    }
}
