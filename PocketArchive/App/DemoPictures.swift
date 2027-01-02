#if DEBUG
import Foundation

/// The demo catalog without its card pictures. They come from its folder instead, and so do its drawn set logos, one by one and a little
/// late, as they would from the server. Tests never ask the real one for anything: their screenshots are public, and card pictures don't belong there.
@MainActor enum DemoPictures {
    /// The folder of a catalog that has everything but card pictures.
    static func start(_ folder: URL, online: Bool) -> URL {
        let fm = FileManager.default, base = fm.temporaryDirectory.appendingPathComponent("demo-pictures-\(UUID().uuidString)", isDirectory: true)
        let pack = base.appendingPathComponent("pack", isDirectory: true), cards = folder.appendingPathComponent("images/cards", isDirectory: true)
        try? fm.createDirectory(at: pack.appendingPathComponent("images"), withIntermediateDirectories: true)
        func link(_ inside: String, but left: String) {
            for name in (try? fm.contentsOfDirectory(atPath: folder.appendingPathComponent(inside).path)) ?? [] where name != left {
                try? fm.createSymbolicLink(at: pack.appendingPathComponent(inside).appendingPathComponent(name), withDestinationURL: folder.appendingPathComponent(inside).appendingPathComponent(name))
            }
        }
        link("", but: "images"); link("images", but: "cards")
        OnlinePictures.shared = OnlinePictures(pack: pack, folder: base.appendingPathComponent("loaded", isDirectory: true), accepts: { !$0.isEmpty }) { url in
            let id = url.deletingPathExtension().lastPathComponent
            try? await Task.sleep(for: .milliseconds(150))
            let data = (try? Data(contentsOf: cards.appendingPathComponent("\(id.prefix(2))/\(id).jpg"))) ?? (try? Data(contentsOf: folder.appendingPathComponent("images/logos/\(id).png")))
            return OnlinePictures.Answer(data: data, status: data == nil ? 404 : 200)
        }
        PictureSupply.shared.pretend(online ? .free : .none)
        return pack
    }
}
#endif
