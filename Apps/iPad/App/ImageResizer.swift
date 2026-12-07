import UIKit

enum ImageResizer {
    /// 가운데를 정사각형으로 잘라 size×size PNG로 만듭니다(설계서 5절 이미지 규칙: 최대 256px, 512KB).
    static func squarePNG(from data: Data, size: Int) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let scale = CGFloat(size) / side
        let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (CGFloat(size) - drawSize.width) / 2, y: (CGFloat(size) - drawSize.height) / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).pngData { _ in
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
        return png.count <= 512 * 1024 ? png : nil
    }
}
