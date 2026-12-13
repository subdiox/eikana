/// 左右どちらの⌘キーか
public enum CommandSide: Sendable, Equatable {
    case left
    case right
}

/// 左右の⌘キーの「単押し」を判定する状態機械。
///
/// 次のいずれかが起きたら、その押下は単押しとみなさない:
/// - ⌘を押している間に、他のキー入力・修飾キー変化・クリック・スクロールがあった
/// - もう片方の⌘を押したまま押した(両方の⌘を同時に押している)
/// - 押してから離すまでが `maxPressDuration` を超えた(長押し)
public struct SinglePressDetector: Sendable {
    public enum Input: Sendable {
        /// ⌘が押された。`otherCommandHeld` は反対側の⌘がすでに押されているか
        case commandDown(CommandSide, otherCommandHeld: Bool)
        /// ⌘が離された
        case commandUp(CommandSide)
        /// ⌘以外の入力(キー・他の修飾キー・クリック・スクロール)
        case otherInput
    }

    public static let defaultMaxPressDuration: Duration = .seconds(1)

    public var maxPressDuration: Duration

    private var candidate: (side: CommandSide, pressedAt: ContinuousClock.Instant)?

    public init(maxPressDuration: Duration = Self.defaultMaxPressDuration) {
        self.maxPressDuration = maxPressDuration
    }

    /// 入力を1つ処理し、単押しが成立したらその側を返す。
    public mutating func handle(_ input: Input, at now: ContinuousClock.Instant) -> CommandSide? {
        switch input {
        case let .commandDown(side, otherCommandHeld):
            candidate = otherCommandHeld ? nil : (side, now)
            return nil
        case let .commandUp(side):
            defer { candidate = nil }
            guard let candidate, candidate.side == side,
                  candidate.pressedAt.duration(to: now) <= maxPressDuration
            else { return nil }
            return side
        case .otherInput:
            candidate = nil
            return nil
        }
    }

    /// 判定中の状態を捨てる(タップの再有効化時など)
    public mutating func reset() {
        candidate = nil
    }
}
