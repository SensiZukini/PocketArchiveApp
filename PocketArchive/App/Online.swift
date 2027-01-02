import Foundation

/// The servers the app itself asks, and all it asks them. Both belong to CardCorpus. Anything else, such as a search on eBay, opens in
/// the browser, and only when someone taps it.
///
/// What a request tells them: which sets, cards or pictures it is about, and what every web server sees, an internet address and the
/// time. Asking for the prices of a collection names the sets its cards are from, so it does say something about the collection.
enum OnlineSource: String, CaseIterable, Sendable {
    case prices = "prices.cardcorpus.com", pictures = "img.cardcorpus.com"
    var host: String { rawValue }

    /// The switch a build has for it, in Info.plist. `xcodebuild ENABLE_CARD_IMAGES=NO` makes an app that never asks for pictures.
    var key: String { switch self { case .prices: "OnlinePrices"; case .pictures: "OnlinePictures" } }
    /// Only a clear yes counts.
    func isBuiltIn(_ info: [String: Any]? = Self.build) -> Bool { info?[key] as? String == "YES" }
    private static let build: [String: Any]? = {
        #if DEBUG   // the build people get may be one without prices: this shows it in a test
        if ProcessInfo.processInfo.arguments.contains("-withoutPrices") { return Bundle.main.infoDictionary?.filter { $0.key != OnlineSource.prices.key } }
        #endif
        return Bundle.main.infoDictionary
    }()

    /// Asks without leaving traces: no cookies, nothing kept on disk by the system, and headers that say nothing about the phone.
    static func session(timeout: TimeInterval, atOnce: Int = 6) -> URLSession {
        URLSession(configuration: configuration(timeout: timeout, atOnce: atOnce), delegate: SameServer(), delegateQueue: nil)
    }
    static func configuration(timeout: TimeInterval, atOnce: Int = 6) -> URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = timeout; c.httpMaximumConnectionsPerHost = atOnce
        c.urlCache = nil; c.urlCredentialStorage = nil
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never
        c.httpAdditionalHeaders = ["User-Agent": "PocketArchive", "Accept-Language": "en"]
        return c
    }
    /// Whether a request may go there: to one of the two servers, encrypted.
    static func allows(_ url: URL?) -> Bool { url?.scheme == "https" && url?.host.map { h in allCases.contains { $0.host == h } } == true }
}

/// A server may send a request on, but only to itself.
final class SameServer: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(Self.follows(task.originalRequest?.url, to: request.url) ? request : nil)
    }
    static func follows(_ from: URL?, to: URL?) -> Bool { OnlineSource.allows(to) && from?.host == to?.host }
}

/// Whether the prices' server may be asked, for code that runs anywhere. The app sets it together with what its pages see.
final class OnlineGate: @unchecked Sendable {
    static let prices = OnlineGate()
    private let lock = NSLock()
    private var yes = false
    var isOpen: Bool {
        get { lock.lock(); defer { lock.unlock() }; return yes }
        set { lock.lock(); yes = newValue; lock.unlock() }
    }
}

/// What someone was told about these requests, and what they said. Until then nothing is asked for.
struct OnlineConsent: Equatable, Sendable {
    /// Goes up when the explanation changes in a way that needs a new answer.
    static let current = 1
    private static let versionKey = "onlineVersion", dateKey = "onlineAnswered", pricesKey = "marketPrices"
    static let keys: Set<String> = [versionKey, dateKey, pricesKey]

    /// The explanation that was answered last; 0 for none.
    var version = 0
    var answered: Date?
    var prices = false

    var isAnswered: Bool { version >= Self.current }

    /// What was answered just now. A build without prices doesn't ask about them, so its yes is none to prices in a later build.
    static func given(prices: Bool, offered: Bool = OnlineSource.prices.isBuiltIn()) -> OnlineConsent {
        OnlineConsent(version: current, answered: Date(), prices: prices && offered)
    }

    static func stored(in d: UserDefaults = .standard) -> OnlineConsent {
        OnlineConsent(version: d.integer(forKey: versionKey), answered: d.object(forKey: dateKey) as? Date, prices: d.bool(forKey: pricesKey))
    }
    func store(in d: UserDefaults = .standard) {
        d.set(version, forKey: Self.versionKey); d.set(answered, forKey: Self.dateKey); d.set(prices, forKey: Self.pricesKey)
    }
}
