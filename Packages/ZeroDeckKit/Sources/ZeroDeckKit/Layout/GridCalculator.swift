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
        /// 버튼 수에 맞춰 키울 때의 최대 크기(버튼이 적을 때 화면을 크게 채움)
        public var maxFitSide: Double

        public init(preferredSide: Double = 120, minSide: Double = 88, maxSide: Double = 160,
                    gap: Double = 12, columnRange: ClosedRange<Int> = 3...10,
                    rowRange: ClosedRange<Int> = 2...8, maxFitSide: Double = 240) {
            self.preferredSide = preferredSide
            self.minSide = minSide
            self.maxSide = maxSide
            self.gap = gap
            self.columnRange = columnRange
            self.rowRange = rowRange
            self.maxFitSide = maxFitSide
        }

        public static let standard = Options()
    }

    /// - Parameter itemCount: 자동 배치에서 버튼 수를 주면, 한 화면에 모두 들어가는 가장 큰 크기로 키웁니다.
    ///   그 크기가 설정의 버튼 크기보다 작아지면(버튼이 많으면) 설정 크기로 고정하고 여러 화면으로 나눕니다.
    public static func compute(width: Double, height: Double, layout: GridLayout,
                               itemCount: Int? = nil, options: Options = .standard) -> GridMetrics {
        let w = max(width, 0), h = max(height, 0)
        switch layout {
        case .auto:
            if let n = itemCount, n > 0, let fit = fitAll(width: w, height: h, count: n, options: options) {
                return fit
            }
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

    /// 버튼 n개가 한 화면에 모두 들어가는 열·행 중 버튼이 가장 커지는 조합.
    /// 가장 큰 크기도 설정 크기(preferredSide)보다 작으면 nil(여러 화면으로 나눔).
    static func fitAll(width: Double, height: Double, count n: Int, options o: Options) -> GridMetrics? {
        var best: (c: Int, r: Int, side: Double)?
        for c in 1...max(1, min(n, o.columnRange.upperBound)) {
            let r = Int((Double(n) / Double(c)).rounded(.up))
            guard r <= o.rowRange.upperBound else { continue }
            let byW = (width - o.gap * Double(c - 1)) / Double(c)
            let byH = (height - o.gap * Double(r - 1)) / Double(r)
            let side = max(0, min(byW, byH, o.maxFitSide)).rounded(.down)
            if best == nil || side > best!.side { best = (c, r, side) }
        }
        guard let b = best, b.side >= o.preferredSide else { return nil }
        return GridMetrics(columns: b.c, rows: b.r, side: b.side, gap: o.gap, fellBackToAuto: false)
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
