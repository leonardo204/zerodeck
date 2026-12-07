import AVFoundation
import SwiftUI
import VisionKit

/// 맥 메뉴 막대 창의 페어링 QR 코드를 읽는 카메라 화면(VisionKit)
struct QRScannerSheet: View {
    let onFound: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("QR 코드로 페어링")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                }
        }
        .task {
            if cameraStatus == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if !DataScannerViewController.isSupported {
            notice("이 기기에서는 QR 코드 스캔을 쓸 수 없습니다. \"번호로 연결\"을 이용해 주세요.")
        } else {
            switch cameraStatus {
            case .authorized:
                ZStack(alignment: .bottom) {
                    DataScannerRepresentable { text in
                        onFound(text)
                        dismiss()
                    }
                    .ignoresSafeArea(edges: .bottom)
                    Text("맥 메뉴 막대의 zerodeck 아이콘에서 \"새 아이패드 연결\"을 누르고, 나타난 QR 코드를 화면 안에 비춰 주세요.")
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .padding(14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                        .padding(24)
                }
            case .denied, .restricted:
                VStack(spacing: 14) {
                    notice("카메라 접근이 꺼져 있습니다. 설정 > zerodeck에서 카메라를 허용하거나 \"번호로 연결\"을 이용해 주세요.")
                    Button("설정 열기") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            default:
                ProgressView()
            }
        }
    }

    private func notice(_ text: String) -> some View {
        Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary).padding(32)
    }
}

private struct DataScannerRepresentable: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                           qualityLevel: .balanced,
                                           recognizesMultipleItems: false,
                                           isHighFrameRateTrackingEnabled: false,
                                           isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (String) -> Void
        private var done = false
        init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue,
                   text.lowercased().hasPrefix("zerodeck://") {
                    done = true
                    dataScanner.stopScanning()
                    onFound(text)
                    return
                }
            }
        }
    }
}
