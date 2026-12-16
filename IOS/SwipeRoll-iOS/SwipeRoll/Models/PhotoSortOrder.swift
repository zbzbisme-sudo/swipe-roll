import Foundation
import Photos

enum PhotoSortOrder: String, CaseIterable, Identifiable {
    case newestFirst = "desc"
    case oldestFirst = "asc"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .newestFirst: return "最新优先"
        case .oldestFirst: return "最早优先"
        }
    }

    var isAscending: Bool {
        self == .oldestFirst
    }

    func toggled() -> PhotoSortOrder {
        self == .newestFirst ? .oldestFirst : .newestFirst
    }
}

enum SwipeDecision {
    case keep
    case pendingDelete
}

struct SwipeHistoryItem: Identifiable {
    let id = UUID()
    let asset: PHAsset
    let decision: SwipeDecision
}
