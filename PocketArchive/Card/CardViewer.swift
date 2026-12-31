import SwiftUI
import UIKit

/// The card alone in a dark room, in the colors of its picture: nothing lies over it. At rest it tilts under a finger; pinch or
/// double-tap to come up to six times closer, and drag to move around. Which card it is stands below it, close up too.
///
/// There is one finished bitmap in a scroll view and nothing else, and it tilts only at rest:
/// a mask, a blend or a shadow is worked out off screen at the size it is shown, and at six times the size each one takes the
/// phone's screen process about 200 MB (docs/VIEWER.md).
struct CardViewer: View {
    let card: Card
    let versions: [PicturedVersion]
    @State var shown: PicturedVersion.ID?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var missing = false
    @State private var pictured: URL?     // what `image` shows
    @State private var isRough = false    // a smaller one stands in for it
    private struct Attempt: Hashable { let imageID: String?; let round: Int }
    @State private var tilt = CardTilt()
    @State private var close = false
    @State private var foot: CGFloat = 96     // how high the words below the card are

    var body: some View {
        let version = versions.first { $0.id == shown } ?? versions.first
        GeometryReader { g in
            let whole = CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            let ratio = image.map { $0.size.height / max($0.size.width, 1) } ?? 88.0 / 63
            let below = max(130, foot + g.safeAreaInsets.bottom + 8)
            let w = min(whole.width - 52, (whole.height - 2 * below) / ratio), rest = CGSize(width: w, height: w * ratio)
            ZStack {
                Color(hex: "0B0A12")
                if let catalog = model.catalog {
                    LinearGradient(colors: catalog.glow(of: card).map { $0.opacity(0.30) } + [.clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                if let image {
                    ZoomPicture(image: image, rest: rest, label: [card.title, card.number, versions.count > 1 ? version?.name : nil].compactMap { $0 }.joined(separator: ", "),
                                margins: UIEdgeInsets(top: g.safeAreaInsets.top + 64, left: 20, bottom: below, right: 20),
                                onTilt: { t in
                                    if let t { withAnimation(.interactiveSpring) { tilt.drag(t, in: 320) } }
                                    else { withAnimation(.spring(duration: 0.6, bounce: 0.45)) { tilt.settle() } }
                                },
                                onClose: { c in close = c; if c { tilt.settle() } })
                    .rotation3DEffect(.degrees(tilt.x * 24), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                    .rotation3DEffect(.degrees(tilt.y * -20), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                } else if missing || version == nil {
                    // Of this version, or the reason why there is none; never the picture of another one.
                    CatalogImage(url: version.flatMap { model.catalog?.imageURL($0.imageID) }, absence: model.catalog?.isFixture == true ? .fixture : .notPublished, maxPixel: 900,
                                 card: card, explains: true).frame(width: rest.width)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: whole.width, height: whole.height)
            .offset(x: -g.safeAreaInsets.leading, y: -g.safeAreaInsets.top)
        }
        .background(Color(hex: "0B0A12").ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44).background(Color(white: 0.22, opacity: 0.92), in: Circle()) }
                .accessibilityLabel("Close").accessibilityIdentifier("viewer-close").padding(16)
        }
        .overlay(alignment: .bottom) { footer(version).onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { foot = $0 } }
        .environment(\.colorScheme, .dark)
        .accessibilityAction(.escape) { dismiss() }
        .task(id: Attempt(imageID: version?.imageID, round: PictureSupply.shared.round)) {
            guard let url = version.flatMap({ model.catalog?.imageURL($0.imageID) }) else { missing = true; return }
            if pictured == url && !isRough { return }
            let loaded = await ImageLoader.shared.image(at: url, maxPixel: 2400, card: true)
            guard !Task.isCancelled else { return }
            if loaded != nil || pictured != url { image = loaded; pictured = loaded == nil ? nil : url }   // the zoom stays where it is, so two versions compare spot by spot
            isRough = ImageLoader.shared.ready(PictureRequest(url: url, maxPixel: 2400, form: .card)) == nil
            missing = image == nil
        }
    }

    @ViewBuilder private func footer(_ version: PicturedVersion?) -> some View {
        VStack(spacing: 10) {
            VStack(spacing: 1) {
                Text(card.title).font(.headline).fits(2, downTo: 0.8)
                Text([model.catalog?.set(card.setID)?.englishName, model.catalog?.set(card.setID)?.code, card.number].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).opacity(0.8).fits(2, downTo: 0.85)
            }
            .multilineTextAlignment(.center).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 7)
            .background(Color(white: 0.16, opacity: 0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).padding(.horizontal, 20)
            .accessibilityElement(children: .combine).accessibilityIdentifier("viewer-card")
            if versions.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(versions) { v in
                            let on = v.id == version?.id
                            Button { shown = v.id } label: {
                                Text(v.name).font(.subheadline.weight(on ? .semibold : .medium)).lineLimit(1).foregroundStyle(on ? .black : .white)
                                    .padding(.horizontal, 14).frame(minHeight: 40).background(on ? Color.white : Color(white: 0.22, opacity: 0.92), in: Capsule())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("viewer-\(v.id)")
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            // Close up it goes, and its room stays: the card would jump back if there were more of it.
            Text(image == nil ? " " : "Drag to tilt. Pinch or double-tap to come closer.").font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.65)).opacity(close ? 0 : 1)
        }
        .padding(.bottom, 12)
    }
}

/// A version of a card that has a picture of its own.
struct PicturedVersion: Identifiable, Hashable {
    let id: String
    let name: String
    let imageID: String

    /// Which of them shows a version: its own picture, else the card's main one.
    static func shown(for version: CardVariant?, of card: Card, _ variants: [CardVariant]) -> String? {
        guard let version, version.imageExact, let image = version.imageID else { return nil }
        return all(of: card, variants).first { $0.imageID == image }?.id
    }

    /// The versions with pictures of their own, the card's main picture first. Versions that share a picture are one entry.
    static func all(of card: Card, _ variants: [CardVariant]) -> [PicturedVersion] {
        var out: [PicturedVersion] = [], seen = Set<String>()
        func add(_ id: String, _ name: String, _ image: String?) {
            if let image, seen.insert(image).inserted { out.append(PicturedVersion(id: id, name: name, imageID: image)) }
        }
        let main = variants.first { $0.variantID == card.imageVariant ?? card.defaultVariant } ?? variants.first
        if card.imageExact { add(main?.variantID ?? card.id, main?.name ?? card.title, card.imageID) }
        for v in variants where v.imageExact { add(v.variantID, v.name, v.imageID) }
        return out
    }
}

// MARK: One picture, close up

/// A picture in a scroll view that zooms the way Photos does. At rest one finger belongs to what is around it, the page that
/// scrolls or the card that tilts; two fingers always zoom and move it.
struct ZoomPicture: UIViewRepresentable {
    let image: UIImage
    /// The picture's size at rest, in the middle.
    let rest: CGSize
    let label: String
    /// Room to drag a corner clear of the buttons.
    var margins = UIEdgeInsets.zero
    /// Pictures that share a link stay at the same spot.
    var link: ZoomLink? = nil
    /// One finger at rest: how far it moved, nil when it lets go.
    var onTilt: ((CGSize?) -> Void)? = nil
    var onClose: (Bool) -> Void = { _ in }

    func makeUIView(context: Context) -> ZoomScroll { ZoomScroll() }
    func updateUIView(_ v: ZoomScroll, context: Context) {
        v.margins = margins; v.onClose = onClose; v.onTilt = onTilt
        v.show(image, rest: rest, label: label)
        link?.join(v)
    }
}

@MainActor final class ZoomScroll: UIScrollView, UIScrollViewDelegate {
    static let closest: CGFloat = 6
    var margins = UIEdgeInsets.zero
    var onClose: (Bool) -> Void = { _ in }
    var onTilt: ((CGSize?) -> Void)? { didSet { tilting.isEnabled = onTilt != nil } }
    weak var link: ZoomLink?
    private let picture = ZoomedImageView()
    private let tilting = UIPanGestureRecognizer()
    private let together = Together()
    private var source: UIImage?
    private var rest = CGSize.zero
    private var sharpening: Task<Void, Never>?
    private(set) var isClose = false

    init() {
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = 1; maximumZoomScale = Self.closest
        showsHorizontalScrollIndicator = false; showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .clear
        decelerationRate = .fast
        panGestureRecognizer.minimumNumberOfTouches = 2
        picture.isAccessibilityElement = true
        picture.accessibilityTraits = [.image, .adjustable]
        picture.accessibilityIdentifier = "zoom-picture"
        picture.step = { [weak self] by in self?.step(by) }
        picture.layer.minificationFilter = .trilinear
        picture.layer.allowsEdgeAntialiasing = true
        addSubview(picture)
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        twice.numberOfTapsRequired = 2
        addGestureRecognizer(twice)
        tilting.maximumNumberOfTouches = 1; tilting.isEnabled = false; tilting.delegate = together
        tilting.addTarget(self, action: #selector(tilted))
        addGestureRecognizer(tilting)
    }
    required init?(coder: NSCoder) { nil }

    func show(_ image: UIImage, rest size: CGSize, label: String) {
        picture.accessibilityLabel = label
        if source !== image {
            sharpening?.cancel(); sharpening = nil
            source = image; picture.image = image
            sharpen()
        }
        guard size.width > 0, abs(size.width - rest.width) > 0.5 || abs(size.height - rest.height) > 0.5 else { return }
        rest = size
        zoomScale = 1
        picture.frame = CGRect(origin: .zero, size: size)
        contentSize = size
        recenter(settle: true)
        tell()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !isClose && !isZooming && !isZoomBouncing { recenter(settle: true) }
    }

    /// Keeps the picture in the middle while it is smaller than the screen, and lets it be dragged `margins` past the edge when larger.
    private func recenter(settle: Bool = false) {
        let p = picture.frame.size, b = bounds.size, m = isClose ? margins : .zero
        let x = (b.width - p.width) / 2, y = (b.height - p.height) / 2
        let inset = UIEdgeInsets(top: max(m.top, y), left: max(m.left, x), bottom: max(m.bottom, y), right: max(m.right, x))
        if inset != contentInset { contentInset = inset }
        if settle, contentOffset != CGPoint(x: -inset.left, y: -inset.top) { contentOffset = CGPoint(x: -inset.left, y: -inset.top) }
    }

    /// The same spot as another picture.
    func match(_ o: ZoomScroll) {
        if zoomScale != o.zoomScale { zoomScale = o.zoomScale }
        if contentInset != o.contentInset { contentInset = o.contentInset }
        if contentOffset != o.contentOffset { contentOffset = o.contentOffset }
    }

    private func tell() {
        let c = zoomScale > 1.02
        picture.accessibilityValue = "\(Int((zoomScale * 100).rounded())) percent"
        guard c != isClose else { return }
        isClose = c
        panGestureRecognizer.minimumNumberOfTouches = c ? 1 : 2
        let onClose = onClose
        DispatchQueue.main.async { onClose(c) }   // not while SwiftUI is updating this view
    }

    /// Close up, the same picture with twice the pixels takes over: enlarged by the screen alone, edges smear.
    private func sharpen() {
        guard zoomScale > 1.5, sharpening == nil, let source else { return }
        sharpening = Task { [weak self] in
            let sharp = await ImageLoader.shared.enlarged(source)
            guard let self, !Task.isCancelled, let sharp, self.source === source else { return }
            self.picture.image = sharp
        }
    }

    private func come(to scale: CGFloat, at p: CGPoint) {
        let c = CGPoint(x: min(max(p.x, 0), rest.width), y: min(max(p.y, 0), rest.height))
        let s = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height), animated: true)
    }
    @objc private func tappedTwice(_ g: UITapGestureRecognizer) {
        if isClose { setZoomScale(1, animated: true) } else { come(to: 2.6, at: g.location(in: picture)) }
    }
    private func step(_ by: CGFloat) {
        let to = min(max(zoomScale * by, 1), Self.closest)
        if to <= 1.02 { setZoomScale(1, animated: true) } else { come(to: to, at: convert(CGPoint(x: bounds.midX, y: bounds.midY), to: picture)) }
    }

    @objc private func tilted(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began, .changed: let t = g.translation(in: superview); onTilt?(CGSize(width: t.x, height: t.y))
        case .ended, .cancelled, .failed: onTilt?(nil)
        default: break
        }
    }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        g === tilting ? !isClose && !isZooming : super.gestureRecognizerShouldBegin(g)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        if tilting.state == .began || tilting.state == .changed { tilting.isEnabled = false; tilting.isEnabled = true }   // lets go of the tilt
    }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { tell(); recenter(); link?.follow(self) }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { link?.follow(self) }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if scale > 1 && scale <= 1.02 { setZoomScale(1, animated: true) }
        sharpen()
    }

    /// A tilt that turns into a pinch goes over into it.
    private final class Together: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { other is UIPinchGestureRecognizer }
    }
}

/// VoiceOver's up and down flicks come closer and step back.
private final class ZoomedImageView: UIImageView {
    var step: ((CGFloat) -> Void)?
    override func accessibilityIncrement() { step?(1.6) }
    override func accessibilityDecrement() { step?(1 / 1.6) }
}

/// Several pictures at one spot: what a finger does to one, the others do too.
@MainActor final class ZoomLink {
    private let all = NSHashTable<ZoomScroll>.weakObjects()
    private var following = false
    func join(_ s: ZoomScroll) { if s.link !== self { s.link = self; all.add(s) } }
    func follow(_ s: ZoomScroll) {
        guard !following else { return }
        following = true; defer { following = false }
        for o in all.allObjects where o !== s { o.match(s) }
    }
    /// Everything back to its normal size.
    func reset() { all.allObjects.first?.setZoomScale(1, animated: true) }
}
