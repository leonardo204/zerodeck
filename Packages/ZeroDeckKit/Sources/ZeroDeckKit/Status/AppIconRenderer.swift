#if os(macOS)
import AppKit

/// 맥 앱 아이콘을 PNG로 만듭니다(설계서 5절).
/// 아이패드 버튼을 가득 채우도록 아이콘 둘레의 투명 여백과 그림자를 잘라 내고 512px로 보냅니다.
public enum AppIconRenderer {
    public static let defaultSize = 512

    public static func png(forBundleId bundleId: String, size: Int = defaultSize, trimMargin: Bool = true) -> Data? {
        guard let data = render(bundleId, size: size, trimMargin: trimMargin) else { return nil }
        // 그림이 복잡해 이미지 전송 한도(512KB)를 넘으면 한 단계 작게 만듭니다.
        if data.count > ZeroDeckProtocol.maxAssetBytes, size > 256 {
            return png(forBundleId: bundleId, size: size * 3 / 4, trimMargin: trimMargin)
        }
        return data
    }

    private static func render(_ bundleId: String, size: Int, trimMargin: Bool) -> Data? {
        let url: URL?
        if bundleId == ActionTarget.defaultBrowser {
            // 기본 브라우저 버튼은 지금 기본으로 정해진 브라우저의 아이콘을 씁니다.
            url = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        } else {
            url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
        }
        guard let url else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        // 여백을 자를 때는 크게 그린 뒤 잘라 해상도를 유지합니다.
        let canvas = trimMargin ? size * 2 : size
        guard let full = draw(icon, size: canvas) else { return nil }
        guard trimMargin, let cg = full.cgImage, let box = opaqueSquare(cg),
              let cropped = cg.cropping(to: box) else {
            return trimMargin ? scaled(full, to: size) : full.representation(using: .png, properties: [:])
        }
        return scaled(NSBitmapImageRep(cgImage: cropped), to: size)
    }

    private static func draw(_ image: NSImage, size: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func scaled(_ rep: NSBitmapImageRep, to size: Int) -> Data? {
        let image = NSImage(size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
        image.addRepresentation(rep)
        return draw(image, size: size)?.representation(using: .png, properties: [:])
    }

    /// 거의 불투명한 픽셀(아이콘 본체)을 감싸는 정사각형. 반투명한 그림자는 제외합니다.
    static func opaqueSquare(_ image: CGImage, alphaThreshold: UInt8 = 200) -> CGRect? {
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = y * w * 4
            for x in 0..<w where pixels[row + x * 4 + 3] >= alphaThreshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // 메모리 버퍼의 첫 줄이 이미지 위쪽이므로 cropping 좌표와 같습니다.
        let side = max(maxX - minX + 1, maxY - minY + 1)
        let cx = Double(minX + maxX + 1) / 2, cy = Double(minY + maxY + 1) / 2
        var rect = CGRect(x: cx - Double(side) / 2, y: cy - Double(side) / 2, width: Double(side), height: Double(side))
        rect = rect.intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        return rect.width >= Double(w) * 0.3 ? rect : nil
    }
}
#endif
