import Foundation
import CTagLibBridge
import CTagLibBridgeInternalAPI

enum TrackerCommentSlots {
    nonisolated static func applies(to url: URL) -> Bool {
        ["s3m", "it", "xm"].contains(url.pathExtension.lowercased())
    }

    /// Text that TagLib will return, including blank lines for unused name slots.
    nonisolated static func projectedComment(_ values: [String], at url: URL) throws -> String {
        guard values.count <= 1 else {
            throw TagLibManagerError.unsupportedWritePolicy("A tracker comment accepts one text value.")
        }
        do {
            return try TagLibMetadataExtractor.projectedTrackerComment(values.first ?? "", at: url)
        } catch let error as NSError where error.domain == "TagLibMetadataExtractor" && error.code == 9291 {
            throw TagLibManagerError.unsupportedWritePolicy(error.localizedDescription)
        }
    }
}
