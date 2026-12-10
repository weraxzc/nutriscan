import SwiftUI
import UIKit
import PhotosUI
import VisionKit
import CoreImage

struct ScanView: View {
    @Environment(AppModel.self) private var model
    @State private var scanning = false
    @State private var photo: PhotosPickerItem?
    @State private var pasteText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if scanning {
                        QRScanner { text in
                            scanning = false
                            model.handleIncoming(text)
                        }
                        .frame(height: 340)
                        .listRowInsets(EdgeInsets())
                    }
                    Button(scanning ? "Stop camera" : "Scan with camera", systemImage: scanning ? "stop.circle" : "camera") {
                        scanning.toggle()
                    }
                    .disabled(!QRScanner.isAvailable)
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("From a photo or screenshot", systemImage: "photo")
                    }
                } footer: {
                    Text(QRScanner.isAvailable
                         ? "Is the code on this phone? Use Paste on the Log screen, or pick a screenshot."
                         : "Live scanning isn't available on this device. Pick a screenshot instead.")
                }

                Section("Paste the data") {
                    TextEditor(text: $pasteText)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 100)
                    Button("Use pasted data") {
                        if model.handleIncoming(pasteText) { pasteText = "" }
                    }
                    .disabled(pasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Scan")
            .onChange(of: photo) {
                guard let item = photo else { return }
                Task { await read(item) }
            }
            .onDisappear { scanning = false }
        }
    }

    @MainActor
    private func read(_ item: PhotosPickerItem) async {
        defer { photo = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let text = QRDecoder.decode(data) else {
            model.showToast("No QR code found in that image. Try cropping closer to the code.")
            return
        }
        model.handleIncoming(text)
    }
}

/// Reads a QR code from an image (a screenshot of Claude's reply, for example).
enum QRDecoder {
    static func decode(_ data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        guard let ciImage = CIImage(image: image) ?? image.cgImage.map({ CIImage(cgImage: $0) }) else { return nil }
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let features = detector?.features(in: ciImage) ?? []
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
    }
}

/// Live QR scanning with Apple's DataScanner (iPhone XS and newer).
struct QRScanner: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    @MainActor static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        private var done = false

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue {
                    done = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onCode(text)
                    return
                }
            }
        }
    }
}
