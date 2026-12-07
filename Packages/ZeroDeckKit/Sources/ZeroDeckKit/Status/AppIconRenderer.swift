#if os(macOS)
import AppKit

/// 맥 앱 아이콘을 128px PNG로 만듭니다(설계서 5절).
public enum AppIconRenderer {
    public static func png(forBundleId bundleId: String, size: Int = 128) -> Data? {
        let url: URL?
        if bundleId == ActionTarget.defaultBrowser {
            // 기본 브라우저 버튼은 지금 기본으로 정해진 브라우저의 아이콘을 씁니다.
            url = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        } else {
            url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
        }
        guard let url else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
#endif
