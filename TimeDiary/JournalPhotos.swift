import AVFoundation
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UIKit

struct JournalPhoto {
    let jpeg: Data
    let quarter: Int
    var assetID: String?
}

enum PhotoFiles {
    static func root(testing: Bool = Launch.testing) -> URL {
        if testing {
            return FileManager.default.temporaryDirectory.appendingPathComponent("TimeDiaryUITests/photos", isDirectory: true)
        }
        return DiaryFile.url(testing: false).deletingLastPathComponent().appendingPathComponent("photos", isDirectory: true)
    }

    static func url(_ name: String) -> URL? {
        guard name.hasSuffix(".jpg"), UUID(uuidString: String(name.dropLast(4))) != nil else { return nil }
        return root().appendingPathComponent(name)
    }

    static func save(_ jpeg: Data) throws -> String {
        var directory = root()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if !Launch.testing {
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
            }
        }
        let filename = UUID().uuidString + ".jpg"
        try jpeg.write(to: directory.appendingPathComponent(filename), options: .atomic)
        return filename
    }

    static func image(_ name: String, maxSize: Int = 400) -> UIImage? {
        guard let url = url(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return thumbnail(source, maxSize: maxSize)
    }

    static func jpeg(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return thumbnail(source, maxSize: 1600)?.jpegData(compressionQuality: 0.8)
    }

    static func jpeg(_ image: UIImage) -> Data? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longest = max(pixels.width, pixels.height)
        guard longest > 0 else { return nil }
        let scale = min(1, 1600 / longest)
        let size = CGSize(width: max(1, floor(pixels.width * scale)), height: max(1, floor(pixels.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func thumbnail(_ source: CGImageSource, maxSize: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

@MainActor
extension DiaryStore {
    func addPhotos(_ photos: [JournalPhoto], to day: String, auto: Bool = false) -> Bool {
        var log = diary.log(day)
        var remaining = log.photoCapacity(pro: hasPro)
        var known = Set(log.photoIDs ?? [])
        var added: [String] = []
        var quotaReached = false
        var saveFailed = false
        for photo in photos {
            if auto, let id = photo.assetID, known.contains(id) { continue }
            guard remaining > 0 else { quotaReached = true; break }
            do {
                let name = try PhotoFiles.save(photo.jpeg)
                log.photos = log.photos ?? [:]
                log.photos?[photo.quarter, default: []].append(name)
                if let id = photo.assetID, known.insert(id).inserted {
                    log.photoIDs = (log.photoIDs ?? []) + [id]
                }
                added.append(name)
                remaining -= 1
            } catch {
                saveFailed = true
            }
        }
        if !added.isEmpty {
            let saved = change {
                $0.days[day] = log
                if auto && !hasPro { $0.samples.insert(Premium.autoPhotos.rawValue) }
            }
            if !saved {
                for file in added.compactMap(PhotoFiles.url) { try? FileManager.default.removeItem(at: file) }
            }
        }
        if saveFailed { notice = L.t("error.file") }
        return quotaReached
    }

    func removePhoto(_ name: String, from day: String, quarters: Range<Int>) {
        let previous = diary.log(day)
        guard let key = previous.photos?.first(where: { quarters.contains($0.key) && $0.value.contains(name) })?.key,
              let url = PhotoFiles.url(name) else { return }
        var log = previous
        log.photos?[key]?.removeAll { $0 == name }
        if log.photos?[key]?.isEmpty == true { log.photos?.removeValue(forKey: key) }
        if log.photos?.isEmpty == true { log.photos = nil }
        guard change({ $0.days[day] = log }) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch where (error as NSError).code == NSFileNoSuchFileError {
            return
        } catch {
            change { $0.days[day] = previous }
            notice = L.t("error.file")
        }
    }
}

enum TodayPhotoLibrary {
    static func authorization() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined { return await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        return status
    }

    static func photos(on date: Date, calendar: Calendar, grain: Grain, excluding ids: Set<String>) async -> [JournalPhoto] {
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", start as NSDate, end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 30
        let assets = PHAsset.fetchAssets(with: .image, options: options)
        var result: [JournalPhoto] = []
        for index in 0..<assets.count {
            let asset = assets.object(at: index)
            guard !ids.contains(asset.localIdentifier), let taken = asset.creationDate,
                  let data = await imageData(asset), let jpeg = PhotoFiles.jpeg(data) else { continue }
            result.append(JournalPhoto(jpeg: jpeg, quarter: Days.photoQuarter(of: taken, grain: grain, calendar: calendar),
                                       assetID: asset.localIdentifier))
        }
        return result
    }

    private static func imageData(_ asset: PHAsset) async -> Data? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
                guard info?[PHImageResultIsDegradedKey] as? Bool != true else { return }
                continuation.resume(returning: data)
            }
        }
    }
}

struct JournalCamera: UIViewControllerRepresentable {
    let onImage: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage) }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onImage: (UIImage?) -> Void
        init(onImage: @escaping (UIImage?) -> Void) { self.onImage = onImage }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onImage(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onImage(nil) }
    }
}

struct CellPhotos: View {
    @EnvironmentObject private var store: DiaryStore
    let day: String
    let quarters: Range<Int>
    @State private var selection: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var capturedImage: UIImage?
    @Binding var photoPaywall: Bool
    @State private var loading = false
    @State private var problem: String?

    private var capacity: Int { store.diary.log(day).photoCapacity(pro: store.hasPro) }

    var body: some View {
        let names = store.diary.log(day).photoNames(in: quarters)
        Section(L.t("journal.photos")) {
            if Launch.seededJournal {
                Button { saveSeedPhoto() } label: { Label(L.t("journal.photo.add"), systemImage: "plus") }
                    .accessibilityIdentifier("cell.photos.testAdd")
            }
            if !names.isEmpty {
                JournalPhotoStrip(names: names) { store.removePhoto($0, from: day, quarters: quarters) }
            }
            if capacity == 0 {
                Button { photoPaywall = true } label: { Label(L.t("journal.photo.choose"), systemImage: "photo.on.rectangle") }
                    .accessibilityIdentifier("cell.photos.choose")
            } else {
                PhotosPicker(selection: $selection, maxSelectionCount: store.hasPro ? nil : capacity + 1, matching: .images) {
                    Label(L.t("journal.photo.choose"), systemImage: "photo.on.rectangle")
                }
                .accessibilityIdentifier("cell.photos.choose")
                .disabled(loading)
            }
            Button(action: openCamera) { Label(L.t("journal.photo.camera"), systemImage: "camera") }
                .disabled(loading)
            if loading { ProgressView() }
        }
        .onChange(of: selection) { _, items in
            guard !items.isEmpty else { return }
            load(items, start: quarters.lowerBound)
        }
        .fullScreenCover(isPresented: $camera, onDismiss: saveCapture) {
            JournalCamera { image in
                capturedImage = image
                camera = false
            }
            .ignoresSafeArea()
        }
        .alert(L.t("notice.title"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button(L.t("ok")) { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private func load(_ items: [PhotosPickerItem], start: Int) {
        loading = true
        Task {
            defer { loading = false; selection = [] }
            var photos: [JournalPhoto] = []
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                let compressed = await Task.detached(priority: .userInitiated) { PhotoFiles.jpeg(data) }.value
                guard let jpeg = compressed else { continue }
                photos.append(JournalPhoto(jpeg: jpeg, quarter: start, assetID: item.itemIdentifier))
            }
            if photos.isEmpty { problem = L.t("journal.photo.failed") }
            else { save(photos) }
        }
    }

    private func openCamera() {
        guard capacity > 0 else { photoPaywall = true; return }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            problem = L.t("journal.camera.unavailable")
            return
        }
        Task {
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            if status == .authorized {
                camera = true
            } else if status == .notDetermined, await AVCaptureDevice.requestAccess(for: .video) {
                camera = true
            } else {
                problem = L.t("journal.camera.denied")
            }
        }
    }

    private func saveSeedPhoto() {
        if let jpeg = Seed.photo(named: "seedPark") ?? Seed.photo(color: .systemTeal) {
            save([JournalPhoto(jpeg: jpeg, quarter: quarters.lowerBound)])
        }
    }

    private func saveCapture() {
        guard let image = capturedImage else { return }
        capturedImage = nil
        guard let jpeg = PhotoFiles.jpeg(image) else { problem = L.t("journal.photo.failed"); return }
        save([JournalPhoto(jpeg: jpeg, quarter: quarters.lowerBound)])
    }

    private func save(_ photos: [JournalPhoto]) {
        if store.addPhotos(photos, to: day) { photoPaywall = true }
    }
}

struct JournalPhotoStrip: View {
    let names: [String]
    var onRemove: ((String) -> Void)?
    @State private var preview: FileItem?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    if let image = PhotoFiles.image(name) {
                        ZStack(alignment: .topTrailing) {
                            Button {
                                if let url = PhotoFiles.url(name) { preview = FileItem(url: url) }
                            } label: {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 76, height: 64).clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain).accessibilityLabel(L.t("journal.photo.view"))
                            if let onRemove {
                                Button(role: .destructive) { onRemove(name) } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.body).foregroundStyle(.white, Theme.chocolate)
                                        .padding(4).frame(width: 32, height: 32, alignment: .topTrailing)
                                }
                                .buttonStyle(.plain).accessibilityLabel(L.t("journal.photo.remove"))
                            }
                        }
                    }
                }
            }
        }
        .frame(height: 64)
        .sheet(item: $preview) { file in
            NavigationStack {
                Group {
                    if let image = UIImage(contentsOfFile: file.url.path) {
                        Image(uiImage: image).resizable().scaledToFit()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.cream.ignoresSafeArea())
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(L.t("close")) { preview = nil } }
                }
            }
        }
    }
}
