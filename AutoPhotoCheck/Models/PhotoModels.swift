import Foundation
import Photos

enum AppScreen {
    case dateSelection
    case results
}

enum PhotoSource: String, CaseIterable, Identifiable {
    case all = "全部"
    case screenshot = "Screenshot"
    case whatsapp = "WhatsApp"
    case signal = "Signal"
    var id: String { rawValue }
}

enum DetectedSource: String, Codable {
    case screenshot
    case whatsapp
    case signal
    case other
    func matches(_ filter: PhotoSource) -> Bool {
        switch filter {
        case .all: return true
        case .screenshot: return self == .screenshot
        case .whatsapp: return self == .whatsapp
        case .signal: return self == .signal
        }
    }
}

enum DuplicateRole {
    case keep
    case delete
    var label: String {
        switch self {
        case .keep: return "建議保留"
        case .delete: return "建議刪除"
        }
    }
}

struct AlbumOption: Identifiable, Hashable {
    let id: String
    let title: String
    let count: Int
}

struct LibraryPhotoItem: Identifiable {
    let id: String
    let asset: PHAsset
    let year: Int
    let month: Int
    let creationDate: Date?
    let modificationDate: Date?
    let pixelWidth: Int
    let pixelHeight: Int
    let source: DetectedSource
    let filename: String
    let albumIDs: Set<String>
}

struct PhotoFingerprint: Codable {
    let sha256: String
    let dataSize: Int
    let hasPerceptual: Bool
    let dHash: UInt64
    let aHash: UInt64
    let avgR: Double
    let avgG: Double
    let avgB: Double
    let aspectRatio: Double
}

struct ScannedPhoto: Identifiable {
    let id: String
    let item: LibraryPhotoItem
    let fingerprint: PhotoFingerprint
    var asset: PHAsset { item.asset }
    var year: Int { item.year }
    var month: Int { item.month }
    var source: DetectedSource { item.source }
}

struct DuplicateGroupItem: Identifiable {
    let id: String
    let photo: ScannedPhoto
    let role: DuplicateRole
}

struct DuplicateGroup: Identifiable {
    let id: String
    let index: Int
    let isExact: Bool
    let items: [DuplicateGroupItem]
}

struct YearCount: Identifiable {
    let year: Int
    let count: Int
    var id: Int { year }
}

struct MonthCount: Identifiable {
    let month: Int
    let count: Int
    var id: Int { month }
}

struct BackupItem: Identifiable {
    let id: String
    let asset: PHAsset
    let creationDate: Date?
}
