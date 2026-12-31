import Accelerate
import CoreVideo

/// Between the scanner's plain pictures and the buffers of the camera and Core ML.
extension RGBImage {
    /// A camera frame (32BGRA).
    init?(_ frame: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(frame) == kCVPixelFormatType_32BGRA else { return nil }
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(frame) else { return nil }
        let w = CVPixelBufferGetWidth(frame), h = CVPixelBufferGetHeight(frame)
        var src = vImage_Buffer(data: base, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: CVPixelBufferGetBytesPerRow(frame))
        self.init(width: w, height: h, pixels: [UInt8](unsafeUninitializedCapacity: w * h * 3) { b, n in
            var dst = vImage_Buffer(data: b.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 3)
            vImageConvert_BGRA8888toRGB888(&src, &dst, 0)
            n = w * h * 3
        })
    }

    /// Into a 32BGRA buffer of the same size.
    func write(to buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        pixels.withUnsafeBytes { raw in
            var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: raw.baseAddress), height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 3)
            var dst = vImage_Buffer(data: base, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: CVPixelBufferGetBytesPerRow(buffer))
            vImageConvert_RGB888toBGRA8888(&src, nil, 255, &dst, false, 0)
        }
    }
}
