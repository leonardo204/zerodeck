import Foundation

// MARK: 아이패드 화면 설정(zerodeck_manage_ipad_settings)

extension DeckToolService {
    public func manageIPadSettings(args: [String: JSONValue]) throws -> JSONValue {
        let operation = (args["operation"]?.stringValue ?? "get").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch operation {
        case "get", "list":
            let config = try configStore.loadOrCreate()
            return serializeIPadSettings(config.ipadSettings, configVersion: config.version, operation: operation)
        case "describe":
            return describeIPadSettings()
        case "set", "update":
            let input = try ipadSettingsInput(args)
            guard !input.isEmpty else {
                throw DeckToolError("바꿀 값이 없습니다. \(IPadSettingKey.allCases.map(\.rawValue).joined(separator: ", ")) 중 하나 이상을 넣어 주세요. 허용 값은 operation: describe로 확인할 수 있습니다.")
            }
            var saved: IPadSettings?
            var changed: [String] = []
            let version = try mutateConfig { config in
                var s = config.ipadSettings ?? IPadSettings()
                let before = s
                for (key, value) in input {
                    try applyIPadSetting(key, value, to: &s)
                }
                changed = IPadSettingKey.allCases.filter { input[$0] != nil }.map(\.rawValue)
                if s != before || config.ipadSettings == nil { config.ipadSettings = s }
                saved = s
            }
            var result = serializeIPadSettings(saved, configVersion: version, operation: operation).objectValue ?? [:]
            result["changed"] = .array(changed.map(JSONValue.string))
            return .object(result)
        case "reset":
            let keys = try ipadSettingKeys(args)
            var saved: IPadSettings?
            let version = try mutateConfig { config in
                var s = config.ipadSettings ?? IPadSettings()
                for key in keys { s.set(key, from: .defaults) }
                config.ipadSettings = s
                saved = s
            }
            var result = serializeIPadSettings(saved, configVersion: version, operation: operation).objectValue ?? [:]
            result["reset"] = .array(keys.map { .string($0.rawValue) })
            return .object(result)
        default:
            throw DeckToolError("지원하지 않는 아이패드 설정 작업입니다: \(operation). get, set, reset, describe 중 하나를 써 주세요.")
        }
    }

    // MARK: 입력 읽기와 검증

    /// set 입력: 맨 위 인자 또는 settings 객체에서 항목 이름이 맞는 값을 모읍니다.
    func ipadSettingsInput(_ args: [String: JSONValue]) throws -> [IPadSettingKey: JSONValue] {
        var raw = args
        if let nested = args["settings"] {
            guard let obj = nested.objectValue else { throw DeckToolError("settings는 {항목 이름: 값} 형태의 객체여야 합니다.") }
            raw.merge(obj) { _, new in new }
        }
        let ignored: Set<String> = ["operation", "settings", "key", "keys"]
        var result: [IPadSettingKey: JSONValue] = [:]
        var unknown: [String] = []
        for (name, value) in raw where !ignored.contains(name) {
            guard let key = IPadSettingKey(rawValue: name) else {
                unknown.append(name)
                continue
            }
            result[key] = value
        }
        if !unknown.isEmpty {
            throw DeckToolError("알 수 없는 아이패드 설정 항목입니다: \(unknown.sorted().joined(separator: ", ")). 쓸 수 있는 항목은 \(IPadSettingKey.allCases.map(\.rawValue).joined(separator: ", "))입니다.")
        }
        return result
    }

    /// reset 대상: key 또는 keys. 없거나 "all"이면 전체입니다.
    func ipadSettingKeys(_ args: [String: JSONValue]) throws -> [IPadSettingKey] {
        var names = stringList(args["keys"])
        if let one = args["key"]?.stringValue { names.append(one) }
        names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if names.isEmpty || names.contains(where: { $0.lowercased() == "all" || $0 == "전체" }) { return IPadSettingKey.allCases }
        var keys: [IPadSettingKey] = []
        for name in names {
            guard let key = IPadSettingKey(rawValue: name) else {
                throw DeckToolError("알 수 없는 아이패드 설정 항목입니다: \(name). 쓸 수 있는 항목은 \(IPadSettingKey.allCases.map(\.rawValue).joined(separator: ", "))입니다.")
            }
            if !keys.contains(key) { keys.append(key) }
        }
        return keys
    }

    func applyIPadSetting(_ key: IPadSettingKey, _ value: JSONValue, to s: inout IPadSettings) throws {
        let label = "\(IPadSettingsCatalog.title(key))(\(key.rawValue))"
        func bool() throws -> Bool {
            if let b = value.boolValue { return b }
            switch value.stringValue?.trimmingCharacters(in: .whitespaces).lowercased() {
            case "true", "on", "켬", "켜기": return true
            case "false", "off", "끔", "끄기": return false
            default: throw DeckToolError("\(label)는 true 또는 false여야 합니다.")
            }
        }
        func choice(_ options: [(id: String, title: String)]) throws -> String {
            let list = options.map { "\($0.id)(\($0.title))" }.joined(separator: ", ")
            guard let text = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                throw DeckToolError("\(label)는 다음 중 하나여야 합니다: \(list)")
            }
            if let hit = options.first(where: { $0.id.lowercased() == text.lowercased() || $0.title == text }) { return hit.id }
            let partial = options.filter { $0.title.contains(text) }
            if partial.count == 1 { return partial[0].id }
            throw DeckToolError("\(label)에 쓸 수 없는 값입니다: \(text). 다음 중 하나를 써 주세요: \(list)")
        }
        func number(_ range: ClosedRange<Double>, _ label: String, _ v: JSONValue) throws -> Double {
            guard let d = v.doubleValue ?? v.stringValue.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), d.isFinite else {
                throw DeckToolError("\(label)는 숫자여야 합니다.")
            }
            guard range.contains(d) else {
                throw DeckToolError("\(label)는 \(Self.format(range.lowerBound))~\(Self.format(range.upperBound)) 사이여야 합니다.")
            }
            return d
        }
        switch key {
        case .theme: s.theme = try choice(IPadSettingsCatalog.themes)
        case .buttonLook: s.buttonLook = try choice(IPadSettingsCatalog.buttonLooks)
        case .nowPlayingVisibility: s.nowPlayingVisibility = try choice(IPadSettingsCatalog.nowPlayingOptions)
        case .buttonSide: s.buttonSide = try number(IPadSettingsCatalog.buttonSideRange, label, value)
        case .tapSound: s.tapSound = try bool()
        case .showPinnedBar: s.showPinnedBar = try bool()
        case .keepAwake: s.keepAwake = try bool()
        case .statAlerts: s.statAlerts = try bool()
        case .personalize: s.personalize = try bool()
        case .sidebarExpanded: s.sidebarExpanded = try bool()
        case .pinnedButtonSide: s.pinnedButtonSide = try pinnedButtonSide(value, label: label)
        case .statThresholds:
            guard let obj = value.objectValue else {
                throw DeckToolError("\(label)는 객체여야 합니다. 예: {\"cpuPercent\": 80, \"batteryPercent\": 15}")
            }
            let specs = IPadSettingsCatalog.thresholdSpecs
            let unknown = obj.keys.filter { k in !specs.contains { $0.key == k } }.sorted()
            guard unknown.isEmpty else {
                throw DeckToolError("알 수 없는 경고 기준 항목입니다: \(unknown.joined(separator: ", ")). 쓸 수 있는 항목은 \(specs.map(\.key).joined(separator: ", "))입니다.")
            }
            guard !obj.isEmpty else { throw DeckToolError("\(label)에 바꿀 기준이 없습니다. \(specs.map(\.key).joined(separator: ", ")) 중 하나 이상을 넣어 주세요.") }
            var t = s.statThresholds ?? StatThresholds()
            for spec in specs {
                guard let v = obj[spec.key] else { continue }
                t[keyPath: spec.keyPath] = try number(spec.range, "경고 기준 \(spec.title)(\(spec.key))", v)
            }
            s.statThresholds = t
        }
    }

    /// 고정 버튼 크기 입력: "auto"(자동, 0으로 저장), small, medium, large, xlarge(한국어 이름도 됨) 또는 40~120 숫자.
    /// 범위 밖 숫자는 고쳐 넣지 않고 오류로 돌려줍니다(buttonSide와 같은 방식).
    func pinnedButtonSide(_ value: JSONValue, label: String) throws -> Double {
        let range = IPadSettingsCatalog.pinnedButtonSideRange
        let names = IPadSettingsCatalog.pinnedButtonSizes.map { "\($0.id)(\($0.title))" }.joined(separator: ", ")
        let rule = "\(label)는 \(names) 중 하나이거나 \(Self.format(range.lowerBound))~\(Self.format(range.upperBound)) 사이 숫자여야 합니다."
        var number = value.doubleValue
        if number == nil, let text = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            if let hit = IPadSettingsCatalog.pinnedButtonSizes.first(where: {
                $0.id.lowercased() == text.lowercased() || $0.title == text || $0.title.replacingOccurrences(of: " ", with: "") == text
            }) {
                return hit.side ?? IPadSettingsCatalog.pinnedButtonSideAuto
            }
            number = Double(text.replacingOccurrences(of: "pt", with: "").trimmingCharacters(in: .whitespaces))
        }
        guard let d = number, d.isFinite, range.contains(d) else { throw DeckToolError(rule) }
        return d
    }

    // MARK: 결과

    func ipadSettingValue(_ key: IPadSettingKey, _ v: IPadSettingsValues) -> JSONValue {
        switch key {
        case .theme: .string(v.theme)
        case .buttonLook: .string(v.buttonLook)
        case .buttonSide: .double(v.buttonSide)
        case .tapSound: .bool(v.tapSound)
        case .showPinnedBar: .bool(v.showPinnedBar)
        case .keepAwake: .bool(v.keepAwake)
        case .nowPlayingVisibility: .string(v.nowPlayingVisibility)
        case .statAlerts: .bool(v.statAlerts)
        case .statThresholds:
            .object(Dictionary(uniqueKeysWithValues: IPadSettingsCatalog.thresholdSpecs.map { ($0.key, JSONValue.double(v.statThresholds[keyPath: $0.keyPath])) }))
        case .personalize: .bool(v.personalize)
        case .sidebarExpanded: .bool(v.sidebarExpanded)
        case .pinnedButtonSide: v.pinnedButtonSide.map(JSONValue.double) ?? .string("auto")
        }
    }

    func serializeIPadSettings(_ s: IPadSettings?, configVersion: Int, operation: String) -> JSONValue {
        let values = (s ?? IPadSettings()).applied(to: .defaults)
        let stored = Set(s?.storedKeys ?? [])
        var result: [String: JSONValue] = [
            "ok": .bool(true),
            "operation": .string(operation),
            "configVersion": .int(configVersion),
            "settings": .object(Dictionary(uniqueKeysWithValues: IPadSettingKey.allCases.map { ($0.rawValue, ipadSettingValue($0, values)) })),
            "unsetKeys": .array(IPadSettingKey.allCases.filter { !stored.contains($0) }.map { .string($0.rawValue) }),
            "note": .string("맥 설정 파일에 저장하고 연결된 아이패드에 바로 보냅니다. unsetKeys 항목은 맥에 값이 없어 아이패드마다 기기에 저장된 값을 쓰며, settings에는 기본값을 표시했습니다. 아이패드 앱 1.0.16 이상이 처음 연결되면 비어 있는 항목을 그 아이패드 값으로 채웁니다. 고정 버튼 크기(pinnedButtonSide)는 아이패드 앱 1.0.17부터 적용되며 \"auto\"는 자동입니다. 맥 상태 표시줄 크기와 항목은 zerodeck_manage_status_items로 바꿉니다.")
        ]
        let warnings = ipadVersionWarnings(keys: stored)
        if !warnings.isEmpty { result["warnings"] = .array(warnings.map(JSONValue.string)) }
        return .object(result)
    }

    /// 연결된 아이패드 가운데 공유 설정을 받지 못하는 예전 버전 안내
    /// - Parameter keys: 맥에 값이 있는 항목. 1.0.16 뒤에 추가한 항목이 있으면 그 항목을 모르는 아이패드도 따로 알립니다.
    func ipadVersionWarnings(keys: Set<IPadSettingKey> = []) -> [String] {
        guard let devices = host.devices?() else { return [] }
        let connected = devices.filter(\.connected)
        var warnings: [String] = []
        let old = connected.filter { !IPadSettingsSync.appReceivesShared($0.appVersion) }
        if !old.isEmpty {
            let names = old.map { "\($0.name)(\($0.appVersion ?? "1.0.15 이하"))" }.joined(separator: ", ")
            warnings.append("이 아이패드 버전은 이 설정을 아직 받지 못합니다: \(names). 아이패드 앱을 \(IPadSettingsSync.minimumAppVersion) 이상으로 업데이트하면 맥에 저장된 값이 적용됩니다. 그 전까지는 아이패드 설정 화면의 값을 그대로 씁니다.")
        }
        for key in IPadSettingKey.addedAfterSharedLaunch where keys.contains(key) {
            let missing = connected.filter { IPadSettingsSync.appReceivesShared($0.appVersion) && !key.isSupported(byAppVersion: $0.appVersion) }
            guard !missing.isEmpty else { continue }
            let names = missing.map { "\($0.name)(\($0.appVersion ?? "-"))" }.joined(separator: ", ")
            warnings.append("\(IPadSettingsCatalog.title(key))(\(key.rawValue))는 아이패드 앱 \(key.minimumAppVersion)부터 적용됩니다. 이 아이패드는 이 항목을 아직 적용하지 못합니다: \(names). 다른 항목은 그대로 적용되고, 맥에 저장한 값은 유지됩니다.")
        }
        return warnings
    }

    func describeIPadSettings() -> JSONValue {
        let d = IPadSettingsValues.defaults
        func options(_ list: [(id: String, title: String)]) -> JSONValue {
            .array(list.map { .object(["value": .string($0.id), "title": .string($0.title)]) })
        }
        let items: [JSONValue] = IPadSettingKey.allCases.map { key in
            var o: [String: JSONValue] = [
                "key": .string(key.rawValue),
                "title": .string(IPadSettingsCatalog.title(key)),
                "default": ipadSettingValue(key, d)
            ]
            switch key {
            case .theme:
                o["type"] = .string("string")
                o["allowed"] = options(IPadSettingsCatalog.themes)
                o["detail"] = .string("저전력은 검은 바탕을 쓰고 빛 번짐, 그림자, 움직임 효과를 끄며 맥 상태를 10초마다 받습니다.")
            case .buttonLook:
                o["type"] = .string("string")
                o["allowed"] = options(IPadSettingsCatalog.buttonLooks)
            case .nowPlayingVisibility:
                o["type"] = .string("string")
                o["allowed"] = options(IPadSettingsCatalog.nowPlayingOptions)
            case .buttonSide:
                o["type"] = .string("number")
                o["min"] = .double(IPadSettingsCatalog.buttonSideRange.lowerBound)
                o["max"] = .double(IPadSettingsCatalog.buttonSideRange.upperBound)
                o["detail"] = .string("화면 크기에 맞춤 배치에서 목표로 하는 버튼 크기입니다. 아이패드 설정 화면은 5 단위로 움직입니다.")
            case .pinnedButtonSide:
                o["type"] = .string("number 또는 \"auto\"")
                o["min"] = .double(IPadSettingsCatalog.pinnedButtonSideRange.lowerBound)
                o["max"] = .double(IPadSettingsCatalog.pinnedButtonSideRange.upperBound)
                o["allowed"] = .array(IPadSettingsCatalog.pinnedButtonSizes.map { size in
                    .object(["value": .string(size.id), "title": .string(size.title), "side": size.side.map(JSONValue.double) ?? .null])
                })
                o["detail"] = .string("화면 아래 고정 버튼 한 개의 최대 크기입니다. auto(자동)는 작은 화면 60, 큰 화면 72입니다. 버튼이 많아 폭이 모자라면 폭에 맞춰 줄어듭니다(최소 24). 아이패드 앱 1.0.17부터 적용됩니다.")
                o["minimumAppVersion"] = .string(key.minimumAppVersion)
            case .statThresholds:
                o["type"] = .string("object")
                o["fields"] = .array(IPadSettingsCatalog.thresholdSpecs.map { spec in
                    .object(["key": .string(spec.key), "title": .string(spec.title),
                             "min": .double(spec.range.lowerBound), "max": .double(spec.range.upperBound),
                             "step": .double(spec.step), "default": .double(d.statThresholds[keyPath: spec.keyPath])])
                })
                o["detail"] = .string("넣은 항목만 바꿉니다. 위험 기준은 주의 기준에서 정해진 폭(CPU +10%, 메모리 +7%, 디스크 +5%, 배터리 절반, 부하 1.5배)으로 정합니다.")
            default:
                o["type"] = .string("boolean")
            }
            return .object(o)
        }
        return .object([
            "ok": .bool(true),
            "operation": .string("describe"),
            "items": .array(items),
            "usage": .string("set은 항목 이름을 인자로 바로 넣거나 settings 객체로 넣습니다. 예: {operation: \"set\", theme: \"teal\", buttonSide: 110}. reset은 key 또는 keys로 항목을 고르고, 비우면 전체를 기본값으로 되돌립니다."),
            "note": .string("아이패드 앱 \(IPadSettingsSync.minimumAppVersion) 이상에서 적용됩니다. 기기마다 달라야 하는 값(페어링 정보, 인증서 지문, 처음 안내 표시 여부)은 여기에 없습니다.")
        ])
    }
}
