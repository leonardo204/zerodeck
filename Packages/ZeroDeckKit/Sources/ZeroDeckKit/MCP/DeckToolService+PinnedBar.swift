import Foundation

// MARK: 화면 아래 고정 버튼 막대(zerodeck_manage_pinned_bar, 1.0.17부터)
//
// 표시 여부(showPinnedBar)와 크기(pinnedButtonSide)는 아이패드 화면 공유 설정에 저장합니다.
// zerodeck_manage_ipad_settings와 같은 저장 경로라 연결된 아이패드에 바로 적용됩니다.

extension DeckToolService {
    public func managePinnedBar(args: [String: JSONValue]) throws -> JSONValue {
        let operation = (args["operation"]?.stringValue ?? "status").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch operation {
        case "status", "get":
            let config = try configStore.loadOrCreate()
            return pinnedBarStatus(config, configVersion: config.version, operation: "status")
        case "set", "update":
            var input: [IPadSettingKey: JSONValue] = [:]
            if let size = args["size"], size != .null { input[.pinnedButtonSide] = size }
            if let visible = args["visible"], visible != .null { input[.showPinnedBar] = visible }
            guard !input.isEmpty else {
                throw DeckToolError("바꿀 값이 없습니다. size(auto, small, medium, large, xlarge 또는 40~120 숫자)나 visible(true, false)을 넣어 주세요.")
            }
            var saved: DeckConfig?
            let version = try mutateConfig { config in
                var s = config.ipadSettings ?? IPadSettings()
                let before = s
                // 표시 여부, 크기 순서로 검사합니다. 하나라도 틀리면 아무것도 저장하지 않습니다.
                for key in [IPadSettingKey.showPinnedBar, .pinnedButtonSide] {
                    if let value = input[key] { try applyIPadSetting(key, value, to: &s) }
                }
                if s != before || config.ipadSettings == nil { config.ipadSettings = s }
                saved = config
            }
            let current = try saved ?? configStore.loadOrCreate()
            var result = pinnedBarStatus(current, configVersion: version, operation: operation).objectValue ?? [:]
            result["changed"] = .array([IPadSettingKey.showPinnedBar, .pinnedButtonSide]
                .filter { input[$0] != nil }.map { .string($0.rawValue) })
            return .object(result)
        default:
            throw DeckToolError("지원하지 않는 고정 버튼 막대 작업입니다: \(operation). status, set 중 하나를 써 주세요.")
        }
    }

    func pinnedBarStatus(_ config: DeckConfig, configVersion: Int, operation: String) -> JSONValue {
        let shared = config.ipadSettings ?? IPadSettings()
        let values = shared.applied(to: .defaults)
        let sizeKey = IPadSettingKey.pinnedButtonSide
        var result: [String: JSONValue] = [
            "ok": .bool(true),
            "operation": .string(operation),
            "configVersion": .int(configVersion),
            "visible": .bool(values.showPinnedBar),
            "visibleStored": .bool(shared.has(.showPinnedBar)),
            "size": values.pinnedButtonSide.map(JSONValue.double) ?? .string("auto"),
            "sizeLabel": .string(IPadSettingsCatalog.pinnedButtonSizeLabel(values.pinnedButtonSide)),
            "sizeStored": .bool(shared.has(sizeKey)),
            "autoSize": .object([
                "compact": .double(IPadSettingsCatalog.pinnedButtonSideAutoCompact),
                "regular": .double(IPadSettingsCatalog.pinnedButtonSideAutoRegular)
            ]),
            "sizeOptions": .array(IPadSettingsCatalog.pinnedButtonSizes.map { size in
                .object(["value": .string(size.id), "title": .string(size.title), "side": size.side.map(JSONValue.double) ?? .null])
            }),
            "sizeRange": .object([
                "min": .double(IPadSettingsCatalog.pinnedButtonSideRange.lowerBound),
                "max": .double(IPadSettingsCatalog.pinnedButtonSideRange.upperBound)
            ]),
            "pinnedCount": .int(config.pinned.count),
            "maxPinned": .int(DeckConfig.maxPinned),
            "pinned": .array(config.pinned.map { .string($0.title) }),
            "note": .string("고정 버튼 크기는 버튼 한 개의 최대 크기입니다. 자동은 작은 화면 60, 큰 화면 72이고, 버튼이 많아 폭이 모자라면 폭에 맞춰 줄어듭니다(최소 24). 크기 설정은 아이패드 앱 1.0.17부터 적용됩니다. visibleStored, sizeStored가 false이면 맥에 값이 없어 아이패드마다 기기에 저장된 값을 쓰며, 위에는 기본값을 표시했습니다. 고정 버튼을 추가하거나 빼려면 zerodeck_move_button 또는 zerodeck_add_button을 씁니다.")
        ]
        if let devices = host.devices?() {
            result["devices"] = .array(devices.filter(\.connected).map { d in
                .object([
                    "name": .string(d.name),
                    "appVersion": d.appVersion.map(JSONValue.string) ?? .null,
                    "receivesSharedSettings": .bool(IPadSettingsSync.appReceivesShared(d.appVersion)),
                    "supportsSize": .bool(sizeKey.isSupported(byAppVersion: d.appVersion))
                ])
            })
        }
        let warnings = ipadVersionWarnings(keys: Set(shared.storedKeys))
        if !warnings.isEmpty { result["warnings"] = .array(warnings.map(JSONValue.string)) }
        return .object(result)
    }
}
