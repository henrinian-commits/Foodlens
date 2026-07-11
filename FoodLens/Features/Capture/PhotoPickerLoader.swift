import Foundation
import PhotosUI
import SwiftUI

enum PhotoPickerLoadingError: LocalizedError {
    case unreadableImage

    var errorDescription: String? {
        "선택한 사진을 읽을 수 없어요. 다른 사진을 선택해 주세요."
    }
}

enum PhotoPickerLoader {
    static func loadData(from item: PhotosPickerItem) async throws -> Data {
        guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
            throw PhotoPickerLoadingError.unreadableImage
        }
        return data
    }
}
