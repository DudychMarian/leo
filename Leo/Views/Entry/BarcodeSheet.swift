import SwiftUI
import SwiftData
import VisionKit
import AVFoundation

/// Scan (or type) a barcode, look it up, pick the number of servings, add it to the meal.
/// Unknown barcodes can be filled in by hand and are remembered for next time.
struct BarcodeSheet: View {
    enum Phase: Equatable {
        case scanning
        case lookingUp(String)
        case found(code: String, product: BarcodeLookup.Product, isOwn: Bool)
        case notFound(String)
        case failed(String)
    }

    /// The food plus where its numbers came from, for the entry's details.
    struct Added {
        let item: FoodItem
        let description: String
        let reasoning: String
        let confidence: Int
        let sources: [EstimateSource]
    }

    let onAdd: (Added) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var phase: Phase = .scanning
    @State private var isTorchOn = false

    // Fields for a product we don't know yet.
    @State private var customName = ""
    @State private var customServing = "1 serving"
    @State private var customNutrition = Nutrition.zero

    var body: some View {
        if phase == .scanning {
            scanner
        } else {
            results
        }
    }

    @ViewBuilder
    private var results: some View {
        switch phase {
        case .lookingUp:
            ZStack {
                PageBackground()
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large).tint(Color.accentColor)
                    Text("Looking up barcode…").font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                .leoGlass(in: .rect(cornerRadius: 24, style: .continuous), interactive: false)
            }
        case let .found(code, product, isOwn):
            ProductReview(
                code: code,
                product: product,
                isOwn: isOwn,
                onAdd: { added in
                    onAdd(added)
                    dismiss()
                },
                onClose: { dismiss() },
                onRescan: { phase = .scanning },
                onEnterByHand: {
                    customName = product.name
                    customServing = product.servingDescription
                    customNutrition = product.perServing
                    phase = .notFound(code)
                }
            )
        default:
            messages
        }
    }

    private var messages: some View {
        NavigationStack {
            Group {
                switch phase {
                case .scanning:
                    EmptyView()
                case .lookingUp:
                    ProgressView("Looking it up…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .found:
                    EmptyView()
                case .notFound(let code):
                    customForm(code: code)
                case .failed(let code):
                    ContentUnavailableView {
                        Label("Couldn't look that up", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("Check your connection and try again.")
                    } actions: {
                        Button("Try again") { Task { await lookUp(code) } }
                        Button("Enter it by hand") { phase = .notFound(code) }
                    }
                }
            }
            .navigationTitle("Scan Barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if phase != .scanning {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Scan again") { phase = .scanning }
                    }
                }
            }
        }
    }

    /// Full-screen camera with a dashed frame to aim at.
    private var scanner: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if BarcodeScannerView.isAvailable {
                BarcodeScannerView { code in
                    setTorch(false)
                    Task { await lookUp(code) }
                }
                .ignoresSafeArea()
                // The camera view swallowed taps meant for the buttons above it; it doesn't need any.
                .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Scan Barcode")
                            .font(.title2.bold())
                        Text("Point Leo at a packaged-food barcode and we'll look it up for you.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer(minLength: 8)
                    if Self.torchDevice != nil {
                        circleButton(isTorchOn ? "Torch off" : "Torch on",
                                     systemImage: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill",
                                     tint: isTorchOn ? .yellow : nil) {
                            setTorch(!isTorchOn)
                        }
                    }
                    circleButton("Close", systemImage: "xmark") {
                        setTorch(false)
                        dismiss()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                Spacer()

                ScanFrame(hint: BarcodeScannerView.isAvailable
                    ? "Hold steady once the barcode is in frame."
                    : "Camera scanning isn't available on this device.")
                    .padding(.horizontal, 32)

                Spacer()

                Text("Leo only scans packaged-food barcodes here. If we can't find it, you'll be able to fall back to photo logging.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 32)
                .padding(.bottom, 12)
            }
            .foregroundStyle(.white)
            .buttonStyle(.haptic(.plain))
        }
        .preferredColorScheme(.dark)
    }

    /// A 44-point round glass button, easy to hit over the camera.
    private func circleButton(_ title: LocalizedStringKey, systemImage: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint == nil ? Color.white : Color.black)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .leoGlass(in: .circle, tint: tint)
        .accessibilityLabel(Text(title))
    }

    /// The back camera the scanner runs on. On phones with several lenses VisionKit uses the
    /// combined camera, and the torch has to be switched there to light up.
    private static var torchDevice: AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        for type in types {
            if let device = AVCaptureDevice.default(type, for: .video, position: .back), device.hasTorch { return device }
        }
        return nil
    }

    private func setTorch(_ on: Bool) {
        guard let device = Self.torchDevice else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
            isTorchOn = on
        } catch {
            isTorchOn = false
        }
    }

    private func customForm(code: String) -> some View {
        Form {
            Section {
                Text("Type the numbers from the pack. Leo will remember them for this barcode next time.")
                    .foregroundStyle(.secondary)
            }
            Section {
                TextField("Product name", text: $customName)
                TextField("Serving, e.g. 1 bar (40 g)", text: $customServing)
            } footer: {
                Text("Barcode \(code)")
            }
            Section("Per serving") {
                NumberField(title: "Calories", unit: "kcal", value: $customNutrition.calories)
                NumberField(title: "Protein", unit: "g", value: $customNutrition.protein)
                NumberField(title: "Carbs", unit: "g", value: $customNutrition.carbs)
                NumberField(title: "Fat", unit: "g", value: $customNutrition.fat)
            }
            Section {
                Button {
                    let name = customName.trimmingCharacters(in: .whitespaces)
                    context.insert(CustomFood(barcode: code, name: name, servingDescription: customServing, nutrition: customNutrition))
                    try? context.save()
                    let item = FoodItem(name: name, quantity: customServing, nutrition: customNutrition, source: .barcode)
                    onAdd(Added(
                        item: item,
                        description: String(localized: "\(name), \(customServing). Added by you for barcode \(code)."),
                        reasoning: "",
                        confidence: 0,
                        sources: []
                    ))
                    dismiss()
                } label: {
                    Text("Save and add").frame(maxWidth: .infinity)
                }
                .buttonStyle(.haptic(.borderedProminent))
                .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
    }

    private func lookUp(_ raw: String) async {
        let code = raw.filter(\.isNumber)
        guard !code.isEmpty else { return }
        phase = .lookingUp(code)

        // Foods the user added by hand win over the public database.
        let descriptor = FetchDescriptor<CustomFood>(predicate: #Predicate { $0.barcode == code })
        if let saved = try? context.fetch(descriptor).first {
            phase = .found(code: code, product: BarcodeLookup.Product(name: saved.name, servingDescription: saved.servingDescription, perServing: saved.nutrition), isOwn: true)
            return
        }
        do {
            if let product = try await BarcodeLookup.lookup(code) {
                phase = .found(code: code, product: product, isOwn: false)
            } else {
                customName = ""
                customServing = String(localized: "1 serving")
                customNutrition = .zero
                phase = .notFound(code)
            }
        } catch {
            phase = .failed(code)
        }
    }
}

/// The dashed rounded frame you line the barcode up in.
private struct ScanFrame: View {
    let hint: LocalizedStringKey

    var body: some View {
        RoundedRectangle(cornerRadius: 32, style: .continuous)
            .strokeBorder(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [14, 10]))
            .frame(height: 240)
            .overlay {
                VStack(spacing: 14) {
                    Image(systemName: "barcode.viewfinder")
                        .scaledFont(34, weight: .regular)
                    Text(hint)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
            }
            .accessibilityElement(children: .combine)
    }
}

/// Live camera barcode scanning with VisionKit (real devices only).
struct BarcodeScannerView: UIViewControllerRepresentable {
    static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        private var didScan = false

        init(onScan: @escaping (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !didScan else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                    didScan = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onScan(value)
                    return
                }
            }
        }
    }
}
