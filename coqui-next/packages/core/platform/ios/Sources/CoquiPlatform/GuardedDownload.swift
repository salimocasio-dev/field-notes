import Foundation

struct FetchFailure: Error {
    let code: String
    let message: String
    var status: Int?
}

struct DownloadedPage {
    let url: String
    let status: Int
    let contentType: String?
    let body: Data
}

/// The hard ceilings: JavaScript can only ask for less.
struct DownloadLimits {
    let maxBytes: Int
    let timeout: TimeInterval
    let maxRedirects: Int

    init(maxBytes: Double, timeoutMs: Double, maxRedirects: Double) {
        self.maxBytes = Int(Self.clamp(maxBytes, 0, 20 * 1024 * 1024))
        self.timeout = Self.clamp(timeoutMs, 1, 20_000) / 1000
        self.maxRedirects = Int(Self.clamp(maxRedirects, 0, 5))
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        value.isNaN ? high : min(max(value, low), high)
    }
}

private enum Verdict {
    case accept(HTTPURLResponse)
    case follow(URL)
    case fail(FetchFailure)
}

private let redirectStatuses: Set<Int> = [301, 302, 303, 307, 308]

/// One GET of one page, following redirects by hand so every hop is checked. The host is
/// resolved and vetted before each hop, and the address actually connected to is checked
/// after it; all state lives on `queue`.
final class GuardedDownload: NSObject, URLSessionDataDelegate {
    private let limits: DownloadLimits
    private let userAgent: String
    private let queue = DispatchQueue(label: "dev.salimocasio.coqui.platform.webpage")
    private var completion: ((Result<DownloadedPage, FetchFailure>) -> Void)?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var current: URL?
    private var redirects = 0
    private var verdict: Verdict?
    private var body = Data()
    private var connected: [String] = []

    init(limits: DownloadLimits, userAgent: String) {
        self.limits = limits
        self.userAgent = userAgent
    }

    func start(_ address: String, completion: @escaping (Result<DownloadedPage, FetchFailure>) -> Void) {
        queue.async {
            self.completion = completion
            guard let url = URL(string: address) else {
                self.finish(.failure(FetchFailure(code: "BAD_URL", message: "Not a URL")))
                return
            }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.httpCookieStorage = nil
            configuration.urlCache = nil
            configuration.urlCredentialStorage = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            // A proxy would resolve names itself and hide the connected address.
            configuration.connectionProxyDictionary = [:]
            configuration.timeoutIntervalForRequest = self.limits.timeout
            configuration.timeoutIntervalForResource = self.limits.timeout
            let delegateQueue = OperationQueue()
            delegateQueue.underlyingQueue = self.queue
            delegateQueue.maxConcurrentOperationCount = 1
            self.session = URLSession(
                configuration: configuration, delegate: self, delegateQueue: delegateQueue)
            // The deadline covers every hop, the name lookups included.
            self.queue.asyncAfter(deadline: .now() + self.limits.timeout) {
                self.finish(.failure(FetchFailure(code: "TIMEOUT", message: "Timed out")))
            }
            self.hop(url)
        }
    }

    private func finish(_ result: Result<DownloadedPage, FetchFailure>) {
        guard let completion = completion else { return }
        self.completion = nil
        task?.cancel()
        session?.invalidateAndCancel()
        completion(result)
    }

    private func hop(_ url: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            let failure = Self.vet(url)
            self.queue.async {
                guard self.completion != nil, let session = self.session else { return }
                if let failure = failure {
                    self.finish(.failure(failure))
                    return
                }
                var request = URLRequest(url: url)
                request.httpShouldHandleCookies = false
                request.setValue(self.userAgent, forHTTPHeaderField: "User-Agent")
                self.current = url
                self.verdict = nil
                self.body = Data()
                self.connected = []
                let task = session.dataTask(with: request)
                self.task = task
                task.resume()
            }
        }
    }

    /// Why this URL must not be requested, or nil. Looks the host up, so it blocks.
    static func vet(_ url: URL) -> FetchFailure? {
        let badUrl = FetchFailure(code: "BAD_URL", message: "Not an http or https URL with a host")
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            url.user == nil, url.password == nil, var host = url.host?.lowercased()
        else { return badUrl }
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host.isEmpty { return badUrl }
        if host == "localhost" || host.hasSuffix(".localhost") {
            return FetchFailure(code: "BLOCKED_ADDRESS", message: "\(host) is this device")
        }
        guard let addresses = resolve(host), !addresses.isEmpty else {
            return FetchFailure(code: "NETWORK", message: "\(host) could not be resolved")
        }
        if addresses.contains(where: BlockedAddress.isBlocked) {
            return FetchFailure(code: "BLOCKED_ADDRESS", message: "\(host) is a blocked address")
        }
        return nil
    }

    private static func resolve(_ host: String) -> [[UInt8]]? {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0 else { return nil }
        defer { freeaddrinfo(list) }
        var addresses: [[UInt8]] = []
        var entry = list
        while let info = entry?.pointee {
            if info.ai_family == AF_INET {
                info.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    var address = $0.pointee.sin_addr
                    addresses.append(withUnsafeBytes(of: &address) { Array($0) })
                }
            } else if info.ai_family == AF_INET6 {
                info.ai_addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                    var address = $0.pointee.sin6_addr
                    addresses.append(withUnsafeBytes(of: &address) { Array($0) })
                }
            }
            entry = info.ai_next
        }
        return addresses
    }

    private func judge(_ response: URLResponse?) -> Verdict {
        guard let response = response as? HTTPURLResponse, let url = current else {
            return .fail(FetchFailure(code: "NETWORK", message: "Not an HTTP response"))
        }
        let status = response.statusCode
        let location = response.value(forHTTPHeaderField: "Location")?
            .trimmingCharacters(in: .whitespaces)
        if redirectStatuses.contains(status), let location = location, !location.isEmpty {
            if redirects >= limits.maxRedirects {
                return .fail(FetchFailure(code: "TOO_MANY_REDIRECTS", message: "Too many redirects"))
            }
            guard let next = URL(string: location, relativeTo: url)?.absoluteURL else {
                return .fail(FetchFailure(code: "BAD_URL", message: "Bad redirect location"))
            }
            return .follow(next)
        }
        if !(200..<300).contains(status) {
            return .fail(FetchFailure(code: "HTTP_STATUS", message: "HTTP \(status)", status: status))
        }
        if response.expectedContentLength > Int64(limits.maxBytes) {
            return .fail(FetchFailure(code: "TOO_LARGE", message: "The page is too large"))
        }
        return .accept(response)
    }

    // Redirects are followed by `hop`, never by URLSession.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard dataTask === task else {
            completionHandler(.cancel)
            return
        }
        let judged = judge(response)
        verdict = judged
        if case .accept = judged {
            completionHandler(.allow)
        } else {
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask === task else { return }
        body.append(data)
        if body.count > limits.maxBytes {
            body = Data()
            verdict = .fail(FetchFailure(code: "TOO_LARGE", message: "The page is too large"))
            dataTask.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, task finished: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics
    ) {
        guard finished === task else { return }
        connected = metrics.transactionMetrics.compactMap { $0.remoteAddress }
    }

    func urlSession(_ session: URLSession, task finished: URLSessionTask, didCompleteWithError error: Error?) {
        guard finished === task, completion != nil else { return }
        // A name that changed between the lookup and the connection ends here: whatever
        // came from a blocked address is thrown away.
        let blocked = connected.contains { BlockedAddress.parse($0).map(BlockedAddress.isBlocked) ?? true }
        if blocked {
            finish(.failure(FetchFailure(code: "BLOCKED_ADDRESS", message: "Connected to a blocked address")))
            return
        }
        if verdict == nil, error == nil { verdict = judge(finished.response) }
        switch verdict {
        case .fail(let failure):
            finish(.failure(failure))
        case .follow(let next):
            if connected.isEmpty {
                finish(.failure(Self.unknownAddress))
                return
            }
            redirects += 1
            task = nil
            hop(next)
        case .accept(let response):
            if let error = error {
                finish(.failure(Self.transportFailure(error)))
            } else if connected.isEmpty {
                finish(.failure(Self.unknownAddress))
            } else {
                finish(.success(DownloadedPage(
                    // An HSTS upgrade happens inside URLSession; the response has the address used.
                    url: (response.url ?? current)?.absoluteString ?? "",
                    status: response.statusCode,
                    contentType: response.value(forHTTPHeaderField: "Content-Type"),
                    body: body)))
            }
        case nil:
            finish(.failure(error.map(Self.transportFailure)
                ?? FetchFailure(code: "NETWORK", message: "No response")))
        }
    }

    private static let unknownAddress = FetchFailure(
        code: "NETWORK", message: "The connected address is unknown")

    private static func transportFailure(_ error: Error) -> FetchFailure {
        let timedOut = (error as? URLError)?.code == .timedOut
        return FetchFailure(code: timedOut ? "TIMEOUT" : "NETWORK", message: error.localizedDescription)
    }
}
