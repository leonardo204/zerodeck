#!/usr/bin/env swift
// zerodeck 아이콘 생성 스크립트(설계서 9절).
// CoreGraphics로 직접 그려 PNG를 만듭니다. 외부 도구가 필요 없습니다.
// 실행: swift scripts/make-icons.swift   (저장소 루트에서)

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - 경로

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let root: URL = {
    let fromScript = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
    if FileManager.default.fileExists(atPath: fromScript.appendingPathComponent("project.yml").path) {
        return fromScript
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}()

func dir(_ path: String) -> URL {
    let url = root.appendingPathComponent(path, isDirectory: true)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - 색

struct RGB {
    var r, g, b: CGFloat
    init(_ hex: UInt32) {
        r = CGFloat((hex >> 16) & 0xFF) / 255
        g = CGFloat((hex >> 8) & 0xFF) / 255
        b = CGFloat(hex & 0xFF) / 255
    }
    func cg(_ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func white(_ a: CGFloat) -> CGColor { CGColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
func black(_ a: CGFloat) -> CGColor { CGColor(srgbRed: 0, green: 0, blue: 0, alpha: a) }

func gradient(_ colors: [CGColor], _ locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: srgb, colors: colors as CFArray, locations: locations)!
}

// MARK: - 캔버스

func makeContext(_ w: Int, _ h: Int, opaque: Bool) -> CGContext {
    let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: srgb, bitmapInfo: info)!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    // 좌표계를 위가 0인 형태로 뒤집습니다.
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1, y: -1)
    return ctx
}

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    precondition(CGImageDestinationFinalize(dest), "PNG 저장 실패: \(url.path)")
}

func resized(_ image: CGImage, _ size: Int, opaque: Bool = false) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: srgb,
                        bitmapInfo: opaque ? CGImageAlphaInfo.noneSkipLast.rawValue
                                           : CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return ctx.makeImage()!
}

/// 회색조 변환(색조 모드 아이콘용)
func grayscale(_ image: CGImage) -> CGImage {
    let w = image.width, h = image.height
    let gray = CGColorSpaceCreateDeviceGray()
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: gray, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let g = ctx.makeImage()!
    // 다시 RGB(알파 없음)로 저장
    let out = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    out.draw(g, in: CGRect(x: 0, y: 0, width: w, height: h))
    return out.makeImage()!
}

// MARK: - 아이콘 그리기

enum Variant: String, CaseIterable { case A, B, C }
enum Mode: String, CaseIterable { case light, dark, tinted }

let teal = RGB(0x2EE6C5), tealDeep = RGB(0x14B8A6)

func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func drawBackground(_ ctx: CGContext, _ rect: CGRect, dark: Bool) {
    let top = dark ? RGB(0x0B0D1F) : RGB(0x1B1F4B)
    let bottom = dark ? RGB(0x2A1F6B) : RGB(0x5B3FD9)
    ctx.drawLinearGradient(gradient([top.cg(), bottom.cg()]),
                           start: CGPoint(x: rect.minX, y: rect.minY),
                           end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
    // 왼쪽 위 부드러운 빛
    ctx.drawRadialGradient(gradient([white(dark ? 0.06 : 0.10), white(0)]),
                           startCenter: CGPoint(x: rect.minX + rect.width * 0.22, y: rect.minY + rect.height * 0.18),
                           startRadius: 0,
                           endCenter: CGPoint(x: rect.minX + rect.width * 0.22, y: rect.minY + rect.height * 0.18),
                           endRadius: rect.width * 0.75, options: [])
    // 아래쪽 은은한 청록 반사
    ctx.drawRadialGradient(gradient([teal.cg(dark ? 0.10 : 0.14), teal.cg(0)]),
                           startCenter: CGPoint(x: rect.maxX - rect.width * 0.2, y: rect.maxY - rect.height * 0.15),
                           startRadius: 0,
                           endCenter: CGPoint(x: rect.maxX - rect.width * 0.2, y: rect.maxY - rect.height * 0.15),
                           endRadius: rect.width * 0.6, options: [])
}

/// 기본(꺼진) 버튼
func drawKey(_ ctx: CGContext, _ r: CGRect, radius: CGFloat, unit: CGFloat) {
    let path = roundedRect(r, radius)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10 * unit), blur: 22 * unit, color: black(0.35))
    ctx.addPath(path); ctx.setFillColor(white(0.12)); ctx.fillPath()
    ctx.restoreGState()
    // 위에서 아래로 살짝 밝아지는 면
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.drawLinearGradient(gradient([white(0.10), white(0.0)]),
                           start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
    ctx.restoreGState()
    // 위쪽 밝은 테두리
    ctx.saveGState()
    ctx.addPath(roundedRect(r.insetBy(dx: 1.5 * unit, dy: 1.5 * unit), radius - 1.5 * unit))
    ctx.setLineWidth(3 * unit)
    ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.drawLinearGradient(gradient([white(0.30), white(0.04)]),
                           start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
    ctx.restoreGState()
}

/// 켜진 버튼(청록 그라데이션, 바깥 빛)
func drawLitKey(_ ctx: CGContext, _ r: CGRect, radius: CGFloat, unit: CGFloat, ring: Bool) {
    let path = roundedRect(r, radius)
    // 바깥 빛 두 겹
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 70 * unit, color: teal.cg(0.55))
    ctx.addPath(path); ctx.setFillColor(teal.cg()); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 26 * unit, color: teal.cg(0.70))
    ctx.addPath(path); ctx.setFillColor(teal.cg()); ctx.fillPath()
    ctx.restoreGState()
    // 면
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    ctx.drawLinearGradient(gradient([RGB(0x5BF5DA).cg(), teal.cg(), tealDeep.cg()], [0, 0.45, 1]),
                           start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
    // 위쪽 반사광
    ctx.drawRadialGradient(gradient([white(0.45), white(0)]),
                           startCenter: CGPoint(x: r.midX, y: r.minY), startRadius: 0,
                           endCenter: CGPoint(x: r.midX, y: r.minY), endRadius: r.width * 0.7, options: [])
    ctx.restoreGState()
    // 테두리
    ctx.addPath(roundedRect(r.insetBy(dx: 1.5 * unit, dy: 1.5 * unit), radius - 1.5 * unit))
    ctx.setStrokeColor(white(0.45)); ctx.setLineWidth(3 * unit); ctx.strokePath()

    if ring {
        // "0" 모양 고리
        let rw = r.width * 0.46, rh = r.height * 0.58
        let ringRect = CGRect(x: r.midX - rw / 2, y: r.midY - rh / 2, width: rw, height: rh)
        let ringPath = CGPath(roundedRect: ringRect, cornerWidth: rw / 2, cornerHeight: rw / 2, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 4 * unit), blur: 10 * unit, color: RGB(0x0B5E55).cg(0.55))
        ctx.addPath(ringPath)
        ctx.setStrokeColor(white(1)); ctx.setLineWidth(22 * unit); ctx.strokePath()
        ctx.restoreGState()
    }
}

/// 1024 기준 정사각형 영역 rect 안에 아이콘 본문을 그립니다.
func drawArtwork(_ ctx: CGContext, in rect: CGRect, variant: Variant, dark: Bool) {
    drawBackground(ctx, rect, dark: dark)
    let unit = rect.width / 1024
    let cell = 200 * unit, gap = 44 * unit, radius = 48 * unit
    let total = cell * 3 + gap * 2
    let ox = rect.midX - total / 2, oy = rect.midY - total / 2

    func cellRect(_ col: Int, _ row: Int) -> CGRect {
        CGRect(x: ox + CGFloat(col) * (cell + gap), y: oy + CGFloat(row) * (cell + gap), width: cell, height: cell)
    }

    switch variant {
    case .A:
        for row in 0..<3 { for col in 0..<3 where !(row == 2 && col == 2) {
            drawKey(ctx, cellRect(col, row), radius: radius, unit: unit)
        } }
        drawLitKey(ctx, cellRect(2, 2), radius: radius, unit: unit, ring: true)

    case .B:
        // 기울어진 패널: 아래쪽 옆면을 그려 실물 버튼처럼 보이게 합니다.
        ctx.saveGState()
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.rotate(by: -8 * .pi / 180)
        ctx.translateBy(x: -rect.midX, y: -rect.midY - 10 * unit)
        // 패널 받침
        let plate = CGRect(x: ox - 40 * unit, y: oy - 40 * unit, width: total + 80 * unit, height: total + 80 * unit)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 30 * unit), blur: 50 * unit, color: black(0.45))
        ctx.addPath(roundedRect(plate.offsetBy(dx: 0, dy: 22 * unit), 80 * unit))
        ctx.setFillColor(RGB(0x0E1030).cg(0.9)); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(roundedRect(plate, 80 * unit))
        ctx.setFillColor(RGB(0x15183D).cg(0.85)); ctx.fillPath()
        ctx.addPath(roundedRect(plate.insetBy(dx: 1.5 * unit, dy: 1.5 * unit), 78 * unit))
        ctx.setStrokeColor(white(0.12)); ctx.setLineWidth(3 * unit); ctx.strokePath()
        for row in 0..<3 { for col in 0..<3 {
            let r = cellRect(col, row)
            let lit = row == 2 && col == 2
            // 옆면
            ctx.addPath(roundedRect(r.offsetBy(dx: 0, dy: 16 * unit), radius))
            ctx.setFillColor(lit ? RGB(0x0E8C7E).cg() : RGB(0x2A2C5E).cg()); ctx.fillPath()
            if lit { drawLitKey(ctx, r, radius: radius, unit: unit, ring: true) }
            else {
                ctx.addPath(roundedRect(r, radius)); ctx.setFillColor(RGB(0x3B3F7A).cg()); ctx.fillPath()
                drawKey(ctx, r, radius: radius, unit: unit)
            }
        } }
        ctx.restoreGState()

    case .C:
        let lit: Set<Int> = [0, 1, 2, 4, 6, 7, 8] // Z 모양: 위 3칸, 가운데, 아래 3칸
        for i in 0..<9 where !lit.contains(i) {
            drawKey(ctx, cellRect(i % 3, i / 3), radius: radius, unit: unit)
        }
        for i in lit.sorted() {
            drawLitKey(ctx, cellRect(i % 3, i / 3), radius: radius, unit: unit, ring: false)
        }
    }
}

func renderIOS(_ variant: Variant, _ mode: Mode) -> CGImage {
    let ctx = makeContext(1024, 1024, opaque: true)
    drawArtwork(ctx, in: CGRect(x: 0, y: 0, width: 1024, height: 1024), variant: variant, dark: mode == .dark)
    let image = ctx.makeImage()!
    return mode == .tinted ? grayscale(image) : image
}

/// macOS 아이콘 규격: 1024 캔버스 안 824 크기 둥근 사각형 본문, 아래쪽 그림자
func renderMac(_ variant: Variant) -> CGImage {
    let ctx = makeContext(1024, 1024, opaque: false)
    let body = CGRect(x: 100, y: 92, width: 824, height: 824)
    let path = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: black(0.40))
    ctx.addPath(path); ctx.setFillColor(RGB(0x1B1F4B).cg()); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    drawArtwork(ctx, in: body, variant: variant, dark: false)
    ctx.restoreGState()
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1, dy: 1), cornerWidth: 184, cornerHeight: 184, transform: nil))
    ctx.setStrokeColor(white(0.14)); ctx.setLineWidth(2); ctx.strokePath()
    return ctx.makeImage()!
}

/// 메뉴 막대 템플릿 아이콘(검정 + 투명)
enum MenuBarKind: String, CaseIterable { case Idle, Connected, Warning }

func renderMenuBar(_ kind: MenuBarKind, scale: Int) -> CGImage {
    let size = 18 * scale
    let ctx = makeContext(size, size, opaque: false)
    let s = CGFloat(scale)
    let cell: CGFloat = 4.6 * s, gap: CGFloat = 1.3 * s, line: CGFloat = 1.0 * s
    let total = cell * 3 + gap * 2
    let o = (CGFloat(size) - total) / 2
    ctx.setStrokeColor(black(1)); ctx.setFillColor(black(1)); ctx.setLineWidth(line)
    for row in 0..<3 { for col in 0..<3 {
        let r = CGRect(x: o + CGFloat(col) * (cell + gap), y: o + CGFloat(row) * (cell + gap), width: cell, height: cell)
        if kind == .Warning && row == 0 && col == 2 { continue }
        let path = roundedRect(r.insetBy(dx: line / 2, dy: line / 2), 0.7 * s)
        ctx.addPath(path)
        if kind == .Connected && row == 2 && col == 2 { ctx.fillPath() } else { ctx.strokePath() }
    } }
    if kind == .Warning {
        // 오른쪽 위 칸 대신 느낌표 원
        let r = CGRect(x: o + 2 * (cell + gap) - 0.6 * s, y: o - 0.6 * s, width: cell + 1.2 * s, height: cell + 1.2 * s)
        ctx.addEllipse(in: r); ctx.fillPath()
        ctx.setBlendMode(.clear)
        let bar = CGRect(x: r.midX - 0.55 * s, y: r.minY + 1.2 * s, width: 1.1 * s, height: r.height * 0.42)
        ctx.addPath(roundedRect(bar, 0.5 * s)); ctx.fillPath()
        ctx.addEllipse(in: CGRect(x: r.midX - 0.65 * s, y: r.maxY - 2.4 * s, width: 1.3 * s, height: 1.3 * s))
        ctx.fillPath()
        ctx.setBlendMode(.normal)
    }
    return ctx.makeImage()!
}

// MARK: - 출력

func writeJSON(_ object: Any, to url: URL) {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    try! data.write(to: url)
}

let conceptDir = dir("design/icons")
var concepts: [Variant: [Mode: CGImage]] = [:]
for v in Variant.allCases {
    for m in Mode.allCases {
        let image = renderIOS(v, m)
        concepts[v, default: [:]][m] = image
        writePNG(image, to: conceptDir.appendingPathComponent("concept-\(v.rawValue)-\(m.rawValue).png"))
    }
}

// 미리보기: 위 줄은 iOS 모양(둥근 마스크), 아래 줄은 맥 아이콘
do {
    let w = 3 * 360 + 4 * 40, h = 2 * 360 + 3 * 40 + 40
    let ctx = makeContext(w, h, opaque: true)
    ctx.setFillColor(RGB(0xE9E9EE).cg()); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    for (i, v) in Variant.allCases.enumerated() {
        let x = CGFloat(40 + i * 400)
        let r = CGRect(x: x, y: 40, width: 360, height: 360)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: black(0.25))
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 80, cornerHeight: 80, transform: nil))
        ctx.setFillColor(black(1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 80, cornerHeight: 80, transform: nil)); ctx.clip()
        ctx.saveGState()
        ctx.translateBy(x: r.minX, y: r.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(concepts[v]![.light]!, in: CGRect(x: 0, y: 0, width: 360, height: 360))
        ctx.restoreGState()
        ctx.restoreGState()
        let m = renderMac(v)
        ctx.saveGState()
        ctx.translateBy(x: x, y: CGFloat(440 + 360)); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(m, in: CGRect(x: 0, y: 0, width: 360, height: 360))
        ctx.restoreGState()
        let label = "시안 \(v.rawValue)" as NSString
        NSGraphicsContext.saveGraphicsState()
        let ns = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = ns
        label.draw(at: CGPoint(x: x + 150, y: CGFloat(h - 34)),
                   withAttributes: [.font: NSFont.systemFont(ofSize: 22, weight: .semibold),
                                    .foregroundColor: NSColor.darkGray])
        NSGraphicsContext.restoreGraphicsState()
    }
    writePNG(ctx.makeImage()!, to: conceptDir.appendingPathComponent("preview.png"))
}

// 아이패드 앱 아이콘(시안 B, 사용자 선택)
let selected = Variant.B
let iosAssets = dir("Apps/iPad/Assets.xcassets")
writeJSON(["info": ["author": "xcode", "version": 1]], to: iosAssets.appendingPathComponent("Contents.json"))
let iosIcon = dir("Apps/iPad/Assets.xcassets/AppIcon.appiconset")
for m in Mode.allCases {
    writePNG(concepts[selected]![m]!, to: iosIcon.appendingPathComponent("icon-\(m.rawValue).png"))
}
writeJSON([
    "images": [
        ["filename": "icon-light.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"],
        ["appearances": [["appearance": "luminosity", "value": "dark"]],
         "filename": "icon-dark.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"],
        ["appearances": [["appearance": "luminosity", "value": "tinted"]],
         "filename": "icon-tinted.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"]
    ],
    "info": ["author": "xcode", "version": 1]
], to: iosIcon.appendingPathComponent("Contents.json"))
let accent = dir("Apps/iPad/Assets.xcassets/AccentColor.colorset")
writeJSON([
    "colors": [["color": ["color-space": "srgb",
                          "components": ["alpha": "1.000", "red": "0.180", "green": "0.902", "blue": "0.773"]],
                "idiom": "universal"]],
    "info": ["author": "xcode", "version": 1]
], to: accent.appendingPathComponent("Contents.json"))

// 맥 에이전트 앱 아이콘
let macAssets = dir("Apps/MacAgent/Assets.xcassets")
writeJSON(["info": ["author": "xcode", "version": 1]], to: macAssets.appendingPathComponent("Contents.json"))
let macIcon = dir("Apps/MacAgent/Assets.xcassets/AppIcon.appiconset")
let macMaster = renderMac(selected)
var macImages: [[String: String]] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = pt * scale
        let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        writePNG(resized(macMaster, px), to: macIcon.appendingPathComponent(name))
        macImages.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(pt)x\(pt)"])
    }
}
writeJSON(["images": macImages, "info": ["author": "xcode", "version": 1]],
          to: macIcon.appendingPathComponent("Contents.json"))

// 메뉴 막대 템플릿 아이콘
for kind in MenuBarKind.allCases {
    let set = dir("Apps/MacAgent/Assets.xcassets/MenuBar\(kind.rawValue).imageset")
    writePNG(renderMenuBar(kind, scale: 1), to: set.appendingPathComponent("menubar-\(kind.rawValue.lowercased()).png"))
    writePNG(renderMenuBar(kind, scale: 2), to: set.appendingPathComponent("menubar-\(kind.rawValue.lowercased())@2x.png"))
    writeJSON([
        "images": [
            ["filename": "menubar-\(kind.rawValue.lowercased()).png", "idiom": "universal", "scale": "1x"],
            ["filename": "menubar-\(kind.rawValue.lowercased())@2x.png", "idiom": "universal", "scale": "2x"],
            ["idiom": "universal", "scale": "3x"]
        ],
        "info": ["author": "xcode", "version": 1],
        "properties": ["template-rendering-intent": "template"]
    ], to: set.appendingPathComponent("Contents.json"))
}

print("아이콘 생성 완료: \(root.path)")
