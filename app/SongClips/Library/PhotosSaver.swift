import Foundation
import Photos

/// The Photos settings. Settings › Photos changes them.
enum PhotosSettings {
    static let enabledKey = "photosEnabled"
    static let albumNameKey = "photosAlbumName"
    /// The local identifier of the album the app made, so a rename in Photos does not make a second album.
    static let albumIDKey = "photosAlbumID"
    /// The album name that `albumIDKey` belongs to.
    static let albumIDNameKey = "photosAlbumIDName"

    /// New clips go to Photos unless the person turns it off.
    static var isEnabled: Bool { isEnabled(in: .standard) }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        // bool(forKey:) also reads "NO" from a launch argument (-photosEnabled NO).
        defaults.object(forKey: enabledKey) == nil ? true : defaults.bool(forKey: enabledKey)
    }

    /// The album name from the settings, or the app name when the setting is empty.
    static var albumName: String {
        normalizedAlbumName(UserDefaults.standard.string(forKey: albumNameKey))
    }

    static func normalizedAlbumName(_ name: String?) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? AppInfo.name : trimmed
    }
}

/// Saves clips to the Photos library, in the app's album when the app has full access.
enum PhotosSaver {
    enum Outcome: Equatable, Sendable {
        case savedToAlbum(String)
        /// Add-only access: the clip is in Photos, but the app cannot see or make albums.
        case savedWithoutAlbum

        var message: String {
            switch self {
            case .savedToAlbum(let album):
                "Added to the “\(album)” album in Photos."
            case .savedWithoutAlbum:
                "Added to Photos, but not to an album: the app can only add to Photos. To use the album, allow full access in System Settings › Privacy & Security › Photos."
            }
        }
    }

    struct AccessDenied: LocalizedError {
        var errorDescription: String? {
            "The app cannot add to Photos. Allow it in System Settings › Privacy & Security › Photos."
        }
    }

    /// Saves the video. The first call asks for Photos access.
    static func save(video: URL, albumName: String = PhotosSettings.albumName) async throws -> Outcome {
        switch await fullAccess() {
        case .authorized:
            let album = try await album(named: albumName)
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: video)
                if let placeholder = request?.placeholderForCreatedAsset,
                   let albumRequest = PHAssetCollectionChangeRequest(for: album) {
                    albumRequest.addAssets([placeholder] as NSArray)
                }
            }
            return .savedToAlbum(album.localizedTitle ?? albumName)
        default:
            // Full access is off. Add-only access still lets the app save the clip.
            guard await addOnlyAccess() == .authorized else { throw AccessDenied() }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: video)
            }
            return .savedWithoutAlbum
        }
    }

    private static func fullAccess() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .notDetermined else { return status }
        return await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    private static func addOnlyAccess() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        guard status == .notDetermined else { return status }
        return await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    }

    /// The saved album for this name, else an album with this title, else a new album.
    private static func album(named name: String) async throws -> PHAssetCollection {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: PhotosSettings.albumIDNameKey) == name,
           let id = defaults.string(forKey: PhotosSettings.albumIDKey),
           let saved = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject {
            return saved
        }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", name)
        var album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
        if album == nil {
            nonisolated(unsafe) var newID: String?
            try await PHPhotoLibrary.shared().performChanges {
                newID = PHAssetCollectionChangeRequest
                    .creationRequestForAssetCollection(withTitle: name)
                    .placeholderForCreatedAssetCollection.localIdentifier
            }
            if let newID {
                album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [newID], options: nil).firstObject
            }
        }
        guard let album else {
            throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "The “\(name)” album could not be made in Photos."])
        }
        defaults.set(album.localIdentifier, forKey: PhotosSettings.albumIDKey)
        defaults.set(name, forKey: PhotosSettings.albumIDNameKey)
        return album
    }
}
