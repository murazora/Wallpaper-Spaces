import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// A tiny, locally encoded video with a moving test bar. No audio track.
enum TestPattern {
    static func write(_ destination: URL) async throws {
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180
        ])
        writer.add(input)
        guard writer.startWriting() else { throw CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<30 {
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let buffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            let base = CVPixelBufferGetBaseAddress(buffer)!
            for y in 0..<180 {
                let line = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to: UInt32.self)
                for x in 0..<320 {
                    line[x] = abs(x - index * 10) < 18 ? 0xFFFFCC66 : 0xFF2D4586
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            for _ in 0..<200 where !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 15)) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw CocoaError(.fileWriteUnknown) }
    }

    static func poster(_ destination: URL, variant: Int) throws {
        let color = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 1920,
                                space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colors: [[CGFloat]] = [[0.18,0.13,0.42], [0.18,0.42,0.46], [0.7,0.32,0.31], [0.2,0.29,0.55], [0.16,0.23,0.27]]
        let a = colors[variant % colors.count]
        let sky = CGGradient(colorsSpace: color, colors: [
            CGColor(red: a[0], green: a[1], blue: a[2], alpha: 1),
            CGColor(red: min(1,a[0]+0.5), green: min(1,a[1]+0.35), blue: min(1,a[2]+0.4), alpha: 1)
        ] as CFArray, locations: [0,1])!
        context.drawLinearGradient(sky, start: .init(x: 0,y: 270), end: .init(x: 480,y: 0), options: [])
        context.setFillColor(CGColor(gray: 1, alpha: 0.62))
        context.fillEllipse(in: CGRect(x: 75 + variant * 41, y: 90 + variant * 12, width: 90, height: 90))
        for n in 0...2 {
            context.setFillColor(CGColor(red: a[0]/2, green: a[1]/2, blue: a[2]/2, alpha: 0.38))
            context.fillEllipse(in: CGRect(x: n*225-400, y: n*18-350, width: 620, height: 410))
        }
        guard let image = context.makeImage(), let dest = CGImageDestinationCreateWithURL(
            destination as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }
}
