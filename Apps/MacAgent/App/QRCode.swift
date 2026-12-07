import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// 페어링 QR 코드 이미지(CoreImage). 화면에서 키울 때 흐려지지 않도록 모듈 하나를 정수 배로 키웁니다.
enum QRCode {
    static func image(_ text: String, scale: CGFloat = 8) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else {
            return nil
        }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
