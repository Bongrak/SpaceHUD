import Foundation

// 데스크톱 이름 규칙(순수 로직, Foundation만 씀). 하니스(tools/prediction-test, tools/monitor-test)가 같은 파일을 쓴다.
//
// 이름 키 (전체화면·좌우 분할 전체화면을 많이 쓰고 '최근 사용에 따라 Space 자동 재정렬'을 끈 경우를 기준으로 짰다)
//  - 일반 데스크톱: "desk:<디스플레이 UUID>:<그 모니터 안 일반 데스크톱 순번>". 전체화면 칸은 순번에서 뺀다.
//    전체화면을 풀었다 다시 만들면 새 칸이 맨 뒤에 생기므로, 전체화면 칸을 세면 일반 데스크톱 번호가 흔들린다.
//    디스플레이 UUID는 모니터(제조사·모델·일련번호)마다 고정이라 재부팅에도 같다. '디스플레이마다 별도 Space'를 끄면 "Main".
//  - 전체화면·분할 전체화면: "apps:<번들 ID들, 정렬해 쉼표로>". 칸 순번·스페이스 ID가 아니라 안에 든 앱 조합을 따라가서,
//    전체화면을 풀었다 다시 만들어도(새 스페이스가 맨 뒤에 생겨도) 같은 이름이 나온다. 좌우를 바꿔도 같은 키.
//    번들 ID를 못 읽으면 앱 이름으로 "apps:name:<이름들>".
//  - 예전 키("1", "2", 번호만)는 메인 모니터의 그 번호 칸이 일반 데스크톱이면 그 칸 키로 한 번 옮긴다(SpaceNames.migrateLegacy).
enum SpaceNames {
    static func deskKey(displayUUID: String, ordinal: Int) -> String {
        "desk:\(displayUUID):\(ordinal)"
    }

    /// 앱 조합 키. 순서와 중복은 상관없다(같은 조합이면 같은 키).
    static func appsKey(bundleIDs: [String], appNames: [String]) -> String {
        let ids = Array(Set(bundleIDs.filter { !$0.isEmpty })).sorted()
        if !ids.isEmpty { return "apps:" + ids.joined(separator: ",") }
        let names = Array(Set(appNames.filter { !$0.isEmpty })).sorted()
        return "apps:name:" + names.joined(separator: ",")
    }

    struct SpaceInfo {
        let isFullScreen: Bool
        let bundleIDs: [String]
        let appNames: [String]
    }

    /// 한 모니터의 칸 키 목록(칸 순서대로).
    static func keys(_ spaces: [SpaceInfo], displayUUID: String) -> [String] {
        var ordinal = 0
        return spaces.enumerated().map { i, s in
            if s.isFullScreen {
                // 앱을 하나도 못 알아낸 전체화면 칸(드묾)은 서로 이름을 나눠 갖지 않게 칸 자리로.
                if s.bundleIDs.allSatisfy({ $0.isEmpty }) && s.appNames.allSatisfy({ $0.isEmpty }) {
                    return "full:\(displayUUID):\(i + 1)"
                }
                return appsKey(bundleIDs: s.bundleIDs, appNames: s.appNames)
            }
            ordinal += 1
            return deskKey(displayUUID: displayUUID, ordinal: ordinal)
        }
    }

    /// 미션 컨트롤과 같은 꼴: "Safari", "Safari 및 메모"(영어: "Safari and Notes"). 같은 앱 두 칸이면 한 번만.
    /// 캐시를 채울 때(백그라운드) 부른다. 이어 붙이는 말은 HotStrings에 한 번 찾아 둔 값.
    static func joinApps(_ apps: [String]) -> String? {
        var seen = Set<String>()
        let uniq = apps.filter { !$0.isEmpty && seen.insert($0).inserted }
        return uniq.isEmpty ? nil : uniq.joined(separator: HotStrings.appsJoiner)
    }

    /// 전체화면 칸의 앱 이름들(왼쪽부터). "TileLayoutManager.TileSpaces"의 appName을 TileRect X로 정렬한다.
    static func tileAppNames(_ space: [String: Any]) -> [String] {
        guard let tlm = space["TileLayoutManager"] as? [String: Any],
              let tiles = tlm["TileSpaces"] as? [[String: Any]] else { return [] }
        let items: [(Double, Double, String)] = tiles.compactMap { t in
            guard let name = t["appName"] as? String, !name.isEmpty else { return nil }
            let r = t["TileRect"] as? [String: Any]
            let x = (r?["X"] as? NSNumber)?.doubleValue ?? 0
            let y = (r?["Y"] as? NSNumber)?.doubleValue ?? 0
            return (x, y, name)
        }
        return items.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { $0.2 }
    }

    /// 전체화면 칸 주인 pid(하나면 숫자, 분할이면 배열).
    static func ownerPIDs(_ space: [String: Any]) -> [Int32] {
        if let n = space["pid"] as? NSNumber { return [n.int32Value] }
        if let a = space["pid"] as? [NSNumber] { return a.map { $0.int32Value } }
        return []
    }

    static func defaultTitle(index: Int, isFullScreen: Bool, apps: [String]) -> String {
        if isFullScreen, let joined = joinApps(apps) { return joined }
        return HotStrings.desktop(index)
    }

    /// 디스플레이 UUID가 빈 키(폴백 디스플레이): "desk::1", "full::2"
    static func isUnresolvedKey(_ k: String) -> Bool {
        k.hasPrefix("desk::") || k.hasPrefix("full::")
    }

    static func isLegacyKey(_ k: String) -> Bool {
        !k.isEmpty && k.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// 전체화면 칸에 걸려 옮기지 않은 예전 이름을 보관하는 키("unplaced:2"). HUD는 안 쓰고 설정 창이 안내로만 보인다.
    static let unplacedPrefix = "unplaced:"

    /// 예전 번호 키("1", "2")를 메인 모니터 칸 키로 옮긴다. `mainKeys`는 메인 모니터 칸 키(1번부터 순서대로).
    ///  - 그 번호 칸이 일반 데스크톱이면 그 칸 키로 옮긴다(이미 새 키에 이름이 있으면 덮지 않음).
    ///  - 전체화면 칸이면 옮기지 않는다. 전체화면 칸 자리는 풀었다 다시 만들 때마다 바뀌어, 예전 번호 이름이 지금
    ///    그 자리 앱 조합(예: 다른 앱)에 영영 붙어 버린다. 지우지 않고 "unplaced:N"에 두고 설정 창에서 안내한다.
    ///  - 지금 칸 수보다 큰 번호는 그대로 남겨 두었다가 칸이 생기면 옮긴다.
    /// 돌려주는 값: (새 이름 사전, 처리한 개수)
    static func migrateLegacy(_ names: [String: String], mainKeys: [String]) -> (names: [String: String], moved: Int) {
        // 디스플레이 UUID를 아직 못 읽은 칸 목록(로그인 직후 CGS가 잠시 비어 폴백한 "desk::1" 등)으로는 옮기지 않는다.
        // 그 키는 진짜 UUID가 잡히면 다시 안 쓰이는 죽은 키라, 옮기면 예전 이름이 사라진다.
        guard !mainKeys.isEmpty, !mainKeys.contains(where: isUnresolvedKey) else { return (names, 0) }
        var out = names
        var moved = 0
        for (k, v) in names where isLegacyKey(k) {
            guard let n = Int(k), n >= 1, n <= mainKeys.count else { continue }
            let newKey = mainKeys[n - 1].hasPrefix("desk:") ? mainKeys[n - 1] : unplacedPrefix + k
            if out[newKey] == nil { out[newKey] = v }
            out.removeValue(forKey: k)
            moved += 1
        }
        return (out, moved)
    }
}
