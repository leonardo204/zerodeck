import Foundation

public struct GridMetrics: Equatable, Sendable {
    public var columns: Int
    public var rows: Int
    /// 버튼 한 변 길이(pt)
    public var side: Double
    public var gap: Double
    /// 고정 격자가 너무 작아 자동 배치로 대체했는지
    public var fellBackToAuto: Bool

    public var slotsPerScreen: Int { columns * rows }

    /// 항목 수에 필요한 하위 화면 개수(최소 1)
    public func screenCount(itemCount: Int) -> Int {
        max(1, Int((Double(itemCount) / Double(slotsPerScreen)).rounded(.up)))
    }

    /// 격자 전체 크기
    public var contentWidth: Double { Double(columns) * side + Double(columns - 1) * gap }
    public var contentHeight: Double { Double(rows) * side + Double(rows - 1) * gap }
}

/// 창 크기 → 열, 행, 버튼 크기(설계서 8절). 기기 모델명이 아니라 실제 영역 크기만 봅니다.
public enum GridCalculator {
    public struct Options: Equatable, Sendable {
        /// 자동 배치에서 목표로 하는 버튼 크기. 설정의 "버튼 크기"로 바꿉니다.
        public var preferredSide: Double
        /// 이보다 작으면 누르기 어렵다고 보는 최소 크기
        public var minSide: Double
        public var maxSide: Double
        public var gap: Double
        public var columnRange: ClosedRange<Int>
        public var rowRange: ClosedRange<Int>

        public init(preferredSide: Double = 120, minSide: Double = 88, maxSide: Double = 160,
                    gap: Double = 12, columnRange: ClosedRange<Int> = 3...10,
                    rowRange: ClosedRange<Int> = 2...8) {
            self.preferredSide = preferredSide
            self.minSide = minSide
            self.maxSide = maxSide
            self.gap = gap
            self.columnRange = columnRange
            self.rowRange = rowRange
        }

        public static let standard = Options()
    }

    public static func compute(width: Double, height: Double, layout: GridLayout,
                               options: Options = .standard) -> GridMetrics {
        let w = max(width, 0), h = max(height, 0)
        switch layout {
        case .auto:
            return auto(width: w, height: h, options: options)
        case .fixed(let c, let r):
            let columns = max(1, c), rows = max(1, r)
            let side = fittingSide(width: w, height: h, columns: columns, rows: rows, options: options)
            if side < options.minSide * 0.75 {
                var m = auto(width: w, height: h, options: options)
                m.fellBackToAuto = true
                return m
            }
            return GridMetrics(columns: columns, rows: rows, side: side, gap: options.gap, fellBackToAuto: false)
        }
    }

    static func auto(width: Double, height: Double, options o: Options) -> GridMetrics {
        let columns = clamp(Int(((width + o.gap) / (o.preferredSide + o.gap)).rounded(.down)), o.columnRange)
        let rows = clamp(Int(((height + o.gap) / (o.preferredSide + o.gap)).rounded(.down)), o.rowRange)
        let side = fittingSide(width: width, height: height, columns: columns, rows: rows, options: o)
        return GridMetrics(columns: columns, rows: rows, side: side, gap: o.gap, fellBackToAuto: false)
    }

    static func fittingSide(width: Double, height: Double, columns: Int, rows: Int, options o: Options) -> Double {
        let byW = (width - o.gap * Double(columns - 1)) / Double(columns)
        let byH = (height - o.gap * Double(rows - 1)) / Double(rows)
        return max(0, min(byW, byH, o.maxSide)).rounded(.down)
    }

    static func clamp(_ v: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(v, range.lowerBound), range.upperBound)
    }
}
