import Foundation

/// 0ms 예측(키보드 핑, 트랙패드 쓸기)의 번호 상태. 화면·CGS를 쓰지 않는 순수 로직이라
/// `tools/prediction-test/run.sh`로 화면 없이 시험한다.
///
/// 규칙
/// - 예측이 살아 있으면 그 위에서 한 칸 더 간다(연속 입력). `CGSGetActiveSpace`는 넘김이 끝날 때까지
///   옛 값일 수 있어서, 실제 값만 믿으면 맥이 받아 준 연속 입력을 놓친다.
/// - 키보드: macOS는 넘김 애니메이션 중 들어온 Ctrl+←/→를 버린다(실측: 1번에서 아주 빠르게 4번 →
///   화면 2번). 그래서 앞 예측 뒤 `keyboardDropWindow` 안에 온 핑은 번호를 올리지 않는다(hold).
///   그 뒤에 온 핑은 맥이 받아 주므로 한 칸 더 간다(천천히 연타하면 여러 칸을 정상으로 따라간다).
/// - 트랙패드: 맥이 넘김 중 쓸기를 이어서 받아 준다(--debug 로그 실측: 0.375초 간격 두 번 → 두 칸).
///   그래서 막는 시간 0, 예전처럼 연속 예측한다.
/// - 예측이 없으면 캐시의 확정 스페이스(realIndex, 확정 이벤트·2초 새로고침으로 맞춤)에서 한 칸 간다.
struct SpacePredictor {
    /// 키보드 핑: 앞 예측 뒤 이 시간 안에 온 핑은 macOS가 버리는 키로 보고 번호를 올리지 않는다.
    static let keyboardDropWindow: TimeInterval = 0.3
    /// 트랙패드: 막지 않는다.
    static let trackpadDropWindow: TimeInterval = 0
    /// 예측이 살아 있는 최대 시간(확정 이벤트가 안 오면 이 뒤로는 잊는다).
    static let lifetime: TimeInterval = 1.6
    /// 확정·새로고침 직전에 들어온 핑의 예측은 지우지 않는다(그 핑이 만든 이동이 아직 진행 중).
    static let keepRecent: TimeInterval = 0.25

    enum Decision: Equatable {
        case move(Int)   // 새 예측 위치(0부터)
        case hold(Int)   // 번호를 올리지 않음(현재 예측 위치)
        case none        // 끝 칸이라 움직일 곳이 없거나 없는 데스크톱 번호
    }

    private(set) var index: Int?
    private(set) var display: String?
    private(set) var direction: Int = 0
    private(set) var at: Date = .distantPast

    mutating func predict(
        display uuid: String,
        realIndex: Int,
        count: Int,
        delta: Int,
        targetIndex: Int?,
        dropWindow: TimeInterval,
        now: Date
    ) -> Decision {
        guard count > 0 else { return .none }
        var base = max(0, min(count - 1, realIndex))

        let chosen: Int
        if let target = targetIndex {
            guard target >= 1, target <= count else { return .none }
            chosen = target - 1
        } else {
            if let pending = index, display == uuid, delta != 0 {
                let age = now.timeIntervalSince(at)
                if age < Self.lifetime {
                    if age < dropWindow { return .hold(pending) }
                    base = max(0, min(count - 1, pending))
                }
            }
            chosen = max(0, min(count - 1, base + delta))
            if delta != 0 && chosen == base { return .none }
        }

        direction = (chosen - base).signum()
        index = chosen
        display = uuid
        at = now
        return .move(chosen)
    }

    /// 확정 이벤트(실제 스페이스가 바뀜). 실제 위치가 예측에 닿았거나 예측이 오래되면 예측을 지운다.
    mutating func confirm(display uuid: String, realIndex: Int, now: Date) {
        guard let pending = index, display == uuid else { return }
        let stillAhead = direction != 0 && (pending - realIndex) * direction > 0
        if !stillAhead || now.timeIntervalSince(at) > Self.keepRecent {
            clear()
        }
    }

    /// 전체 새로고침(resetPrediction) 뒤: 방금 들어온 핑이 아니면 예측을 지운다.
    mutating func resetAfterRefresh(now: Date) {
        if now.timeIntervalSince(at) > Self.keepRecent { clear() }
    }

    mutating func clear() {
        index = nil
        display = nil
        direction = 0
        at = .distantPast
    }
}
