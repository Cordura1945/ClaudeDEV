import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// A separate picker from Foundry's terminal picker: never types into or submits a terminal.
struct DEVAttachmentPicker: UIViewControllerRepresentable {
    let pick: ([URL]) -> Void
    let cancel: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(owner: self) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: false)
        vc.allowsMultipleSelection = true
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let owner: DEVAttachmentPicker
        init(owner: DEVAttachmentPicker) { self.owner = owner }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { owner.pick(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { owner.cancel() }
    }
}

enum DEVAttachments {
    private static let images: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif"]
    static func copy(_ urls: [URL]) -> (paths: [String], failed: Int) {
        let fm = FileManager.default
        let root = Attachments.folder
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        guard DEVTranscript.inside(root, root: TerminalSession.projects) else { return ([], urls.count) }
        var paths: [String] = [], failed = max(0, urls.count - 10)
        for src in urls.prefix(10) {
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            let name = String(Attachments.safeName(src.lastPathComponent).prefix(120))
            let dst = root.appendingPathComponent(String(UUID().uuidString.prefix(8)) + "-" + name)
            // Pictures (HEIC too) become a JPEG in the size Claude looks at; too large ones would be refused.
            if images.contains(src.pathExtension.lowercased()), let data = try? Data(contentsOf: src, options: .mappedIfSafe), let jpeg = Screenshots.jpeg(from: data) {
                let picture = dst.deletingPathExtension().appendingPathExtension("jpg")
                if (try? jpeg.write(to: picture)) != nil { paths.append(picture.path); continue }
            }
            let coordinator = NSFileCoordinator()
            var copied = false
            coordinator.coordinate(readingItemAt: src, options: .withoutChanges, error: nil) { url in
                guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                      values.isRegularFile == true, values.isSymbolicLink != true, (values.fileSize ?? Int.max) <= 50_000_000 else { return }
                copied = (try? fm.copyItem(at: url, to: dst)) != nil
            }
            if copied { paths.append(dst.path) } else { failed += 1 }
        }
        return (paths, failed)
    }
}
