import AVFoundation
import Foundation
import UIKit

public enum PosterFrameExtractor {
    /// Extracts a JPEG poster from the first few seconds of a local video file.
    /// Tries 1.0s first (to skip black fade-in frames) and falls back to 0.0s for short clips.
    public static func extractJPEG(from mediaURL: URL, maxDimension: CGFloat = 960) async -> Data? {
        await Task.detached(priority: .utility) {
            let asset = AVURLAsset(url: mediaURL)
            guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty else {
                return nil
            }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

            let candidateTimes: [CMTime] = [
                CMTime(seconds: 1.0, preferredTimescale: 600),
                CMTime(seconds: 0.2, preferredTimescale: 600),
                .zero
            ]
            for time in candidateTimes {
                if let result = try? await generator.image(at: time) {
                    let uiImage = UIImage(cgImage: result.image)
                    if let jpeg = uiImage.jpegData(compressionQuality: 0.82), !jpeg.isEmpty {
                        return jpeg
                    }
                }
            }
            return nil
        }.value
    }
}
