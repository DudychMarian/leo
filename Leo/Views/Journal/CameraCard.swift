import SwiftUI
import AVFoundation

/// A live camera inside a card above the macro pill: ✕ to close, shutter in the middle, flip on the right.
/// The shot becomes a journal line, where a note can be added next to the photo.
struct CameraCard: View {
    let onPhoto: (UIImage) -> Void
    let onClose: () -> Void

    @State private var camera = CameraController()
    @State private var access: Access = .checking
    @State private var isCapturing = false

    enum Access { case checking, allowed, denied, unavailable }

    /// Whether Take Photo should be offered at all.
    static var isAvailable: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-fakeCamera") { return true }
        #endif
        return AVCaptureDevice.default(for: .video) != nil
    }

    var body: some View {
        ZStack {
            Color.black
            liveCamera
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 36, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
        .task { await start() }
        .onDisappear { camera.stop() }
    }

    @ViewBuilder
    private var liveCamera: some View {
        ZStack {
            switch access {
            case .allowed:
                CameraPreview(session: camera.session)
            case .denied:
                message("Allow camera access for Leo in Settings to take meal photos.")
            case .unavailable:
                message("There's no camera available here.")
            case .checking:
                EmptyView()
            }

            VStack {
                Spacer()
                HStack {
                    roundButton("Close", systemImage: "xmark", action: close)
                    Spacer()
                    shutter
                    Spacer()
                    roundButton("Switch camera", systemImage: "arrow.triangle.2.circlepath") { camera.flip() }
                        .disabled(access != .allowed)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
        }
    }

    private var shutter: some View {
        Button {
            guard !isCapturing else { return }
            isCapturing = true
            camera.capture { data in
                isCapturing = false
                guard let image = UIImage(data: data) else { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                camera.stop()
                onPhoto(image)
            }
        } label: {
            ZStack {
                Circle().fill(.white.opacity(0.25)).frame(width: 80, height: 80)
                Circle().fill(.white).frame(width: 64, height: 64)
                    .scaleEffect(isCapturing ? 0.88 : 1)
            }
        }
        .buttonStyle(.haptic(.plain))
        .disabled(access != .allowed)
        .accessibilityLabel("Take photo")
        .animation(.snappy(duration: 0.15), value: isCapturing)
    }

    private func roundButton(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .scaledFont(20, weight: .semibold)
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(.white.opacity(0.14), in: .circle)
        }
        .buttonStyle(.haptic(.plain))
        .accessibilityLabel(Text(title))
    }

    private func message(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.8))
            .multilineTextAlignment(.center)
            .padding(32)
    }

    private func close() {
        camera.stop()
        onClose()
    }

    private func start() async {
        guard AVCaptureDevice.default(for: .video) != nil else { access = .unavailable; return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: access = .allowed
        case .notDetermined: access = await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
        default: access = .denied
        }
        if access == .allowed { camera.start() }
    }
}

/// Runs the capture session on its own queue, away from the UI.
nonisolated final class CameraController: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "leo.camera")
    private var input: AVCaptureDeviceInput?
    private var position: AVCaptureDevice.Position = .back
    private var isConfigured = false
    private var onPhoto: (@MainActor @Sendable (Data) -> Void)?

    func start() {
        queue.async {
            self.configureIfNeeded()
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func flip() {
        queue.async {
            self.position = self.position == .back ? .front : .back
            self.useCamera(at: self.position)
        }
    }

    func capture(_ handler: @escaping @MainActor @Sendable (Data) -> Void) {
        queue.async {
            guard self.session.isRunning else { return }
            self.onPhoto = handler
            self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    private func configureIfNeeded() {
        guard !isConfigured else { return }
        isConfigured = true
        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        useCamera(at: position)
    }

    private func useCamera(at position: AVCaptureDevice.Position) {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let newInput = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        if let input { session.removeInput(input) }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            input = newInput
        } else if let input, session.canAddInput(input) {
            session.addInput(input)
        }
        session.commitConfiguration()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let handler = onPhoto, let data = photo.fileDataRepresentation() else { return }
        onPhoto = nil
        Task { @MainActor in handler(data) }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
