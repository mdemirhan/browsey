// Small movies made for a test with AVFoundation: one frame, and the metadata asked for
import AVFoundation
import CoreVideo
import Foundation

public enum TestMovies {
    public struct Failed: Error {
        public var reason: String
    }

    /// A movie of one 16 × 16 frame (or `width` by `height`, shown turned by `transform`, as a phone held upright
    /// writes it) at `url`, of `type`, with `metadata`: each item's identifier and its text, as a camera or an app
    /// writes them (`.quickTimeMetadataCreationDate`, "2026-05-14T18:02:11+0300"). Its header's creation time is when
    /// it is written, as AVFoundation sets it. About a kilobyte.
    public static func write(
        _ url: URL, type: AVFileType = .mov, metadata: [(AVMetadataIdentifier, String)] = [], width: Int = 16,
        height: Int = 16, transform: CGAffineTransform = .identity
    ) async throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: type)
        writer.metadata = metadata.map { identifier, text in
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = text as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            return item
        }
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        input.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        writer.add(input)
        guard writer.startWriting() else { throw Failed(reason: "\(String(describing: writer.error))") }
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
        guard let buffer else { throw Failed(reason: "no pixel buffer") }
        while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
        guard adaptor.append(buffer, withPresentationTime: .zero) else {
            throw Failed(reason: "\(String(describing: writer.error))")
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 1, timescale: 30))
        await writer.finishWriting()
        guard writer.status == .completed else { throw Failed(reason: "\(String(describing: writer.error))") }
    }
}
