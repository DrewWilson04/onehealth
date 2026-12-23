import SwiftUI
import AVFoundation
import Vision
import VisionKit
import PulseCore

/// Live barcode camera. Pictures never leave the camera view; only the number is read.
private struct BarcodeCamera: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let c = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .itf14])],
                                          qualityLevel: .balanced, recognizesMultipleItems: false, isHighlightingEnabled: true)
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
        if !c.isScanning { try? c.startScanning() }
    }

    static func dismantleUIViewController(_ c: DataScannerViewController, coordinator: Coordinator) { c.stopScanning() }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in added {
                guard case .barcode(let b) = item, let raw = b.payloadStringValue,
                      let code = b.observation.symbology == .upce ? Barcode.normalizeUPCE(raw) : Barcode.normalize(raw) else { continue }
                onCode(code)
                return
            }
        }
    }
}

/// Scan a product, or type its number, and get its nutrition.
struct BarcodeScanView: View {
    var onFound: (FoodItem) -> Void
    var onTypeIn: () -> Void

    private enum Camera { case asking, on, off }
    @State private var camera = Camera.asking
    @State private var typed = ""
    @State private var looking = false
    @State private var message: String?
    /// The camera is off while another screen is on top.
    @State private var visible = true
    /// So coming back doesn't open the product still in view.
    @State private var lastFound: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                switch camera {
                case .asking: ProgressView().frame(maxWidth: .infinity, minHeight: 280)
                case .on:
                    Group {
                        if visible { BarcodeCamera { if $0 != lastFound { look($0) } } } else { Midnight.raised }
                    }
                        .frame(height: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay { if looking { ProgressView().controlSize(.large).padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)) } }
                        .accessibilityLabel("Camera. Point it at a barcode.")
                case .off:
                    Text("The camera isn't available. To scan, allow the camera for this app in the Settings app, or type the number below.")
                        .font(.subheadline).foregroundStyle(Midnight.secondary)
                }
                if let message {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(message).font(.subheadline).foregroundStyle(Midnight.text)
                        Button("Type in the label", action: onTypeIn).buttonStyle(PillButtonStyle())
                    }
                }
                HStack {
                    TextField("Barcode number", text: $typed).keyboardType(.numberPad)
                    Button("Look up") {
                        if let code = Barcode.normalize(typed) { look(code) } else { message = "That number doesn't look right. Check the digits under the barcode." }
                    }
                    .disabled(typed.isEmpty || looking)
                }
                .padding(16)
                .background(Midnight.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                FoodCredits()
            }
            .padding(20)
        }
        .background(Midnight.sheet.ignoresSafeArea())
        .navigationTitle("Scan a barcode")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .task {
            guard DataScannerViewController.isSupported else { camera = .off; return }
            camera = await AVCaptureDevice.requestAccess(for: .video) && DataScannerViewController.isAvailable ? .on : .off
        }
    }

    private func look(_ code: String) {
        guard !looking else { return }
        looking = true
        message = nil
        Task {
            defer { looking = false }
            do {
                if let f = try await FoodLookup.shared.product(barcode: code) {
                    lastFound = code
                    onFound(f)
                } else {
                    message = "No nutrition found for \(code)."
                }
            } catch { message = error.localizedDescription }
        }
    }
}

struct FoodCredits: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Only the name or barcode you look up is sent. Check the label if a number looks off.")
            Text("Food data from [USDA FoodData Central](https://fdc.nal.usda.gov) and [Open Food Facts](https://world.openfoodfacts.org), available under the [Open Database License](https://opendatacommons.org/licenses/odbl/1-0/).")
        }
        .font(.caption).foregroundStyle(Midnight.tertiary)
    }
}
