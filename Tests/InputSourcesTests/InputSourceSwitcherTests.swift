import Foundation
import Testing
@testable import InputSources

@MainActor
struct InputSourceSwitcherTests {
    @Test func successfulRequestDoesNotSelectTwice() async {
        let target = getpid() + 1
        var requests: [pid_t] = []
        await InputSourceSwitcher.route(
            focusedPID: { target },
            request: { requests.append($0) },
            fallback: { Issue.record("TSM 成功後に再選択された") }
        )
        #expect(requests == [target])
    }

    @Test func missingFocusAndOwnProcessUsePublicAPI() async {
        for pid in [nil, getpid()] {
            var count = 0
            await InputSourceSwitcher.route(
                focusedPID: { pid },
                request: { _ in Issue.record("無効な入力先に送信された") },
                fallback: { count += 1 }
            )
            #expect(count == 1)
        }
    }

    @Test(arguments: [false, true])
    func failedRequestRespectsFocusChange(_ changed: Bool) async {
        var pid = getpid() + 1
        var count = 0
        await InputSourceSwitcher.route(
            focusedPID: { pid },
            request: { _ in
                if changed { pid += 1 }
                throw TextServicesManager.Failure.portUnavailable
            },
            fallback: { count += 1 }
        )
        #expect(count == (changed ? 0 : 1))
    }

    @Test func cancelledRequestDoesNotFallBack() async {
        await Task { @MainActor in
            await InputSourceSwitcher.route(
                focusedPID: { getpid() + 1 },
                request: { _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    throw CancellationError()
                },
                fallback: { Issue.record("キャンセル後に再選択された") }
            )
        }.value
    }

    @Test func replyValidation() throws {
        let key = "tsmInputModeReplyToServerErrorKey"
        func reply(_ value: Any) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: [key: value], format: .xml, options: 0)
        }
        try TextServicesManager.validate(nil)
        try TextServicesManager.validate(reply(0))
        #expect(throws: TextServicesManager.Failure.rejected(-50)) {
            try TextServicesManager.validate(reply(-50))
        }
        #expect(throws: TextServicesManager.Failure.invalidReply) {
            try TextServicesManager.validate(reply("unexpected"))
        }
        #expect(throws: TextServicesManager.Failure.invalidReply) {
            try TextServicesManager.validate(Data([0xff]))
        }
    }
}
