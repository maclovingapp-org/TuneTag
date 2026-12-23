import Foundation

/// Fetches JSON and images, one request at a time per host, no faster than each service allows.
public actor WebClient {
    /// MusicBrainz asks every app to say what it is. The app sets this at launch.
    public static let defaultUserAgent = "TagEditor/1.0"

    private let session: URLSession
    private let userAgent: String
    private var nextSlot: [String: ContinuousClock.Instant] = [:]

    public init(userAgent: String = WebClient.defaultUserAgent, configuration: URLSessionConfiguration = .ephemeral) {
        configuration.timeoutIntervalForRequest = 20
        configuration.httpCookieStorage = nil
        session = URLSession(configuration: configuration)
        self.userAgent = userAgent
    }

    public func data(from url: URL) async throws -> Data {
        // MusicBrainz often says it is busy and answers a few seconds later.
        for attempt in 0..<5 {
            try await waitForSlot(url.host() ?? "")
            var request = URLRequest(url: url)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response): (Data, URLResponse)
            do { (data, response) = try await session.data(for: request) }
            catch let error as URLError where error.code == .cancelled { throw CancellationError() }
            catch let error as URLError where error.code == .notConnectedToInternet {
                throw TuneTagError("You’re offline. Connect to the internet and try again.")
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch status {
            case 200..<300: return data
            case 404: throw LookupError.notFound
            case 429, 503:
                if attempt < 4 { try await Task.sleep(for: .seconds([1, 2, 4, 6][attempt])) }
            default: throw TuneTagError("The service answered with an error (\(status)). Try again later.")
            }
        }
        throw TuneTagError("The service is busy. Try again in a minute.")
    }

    /// Reserves the next free moment before waiting, so parallel callers queue instead of all going at once.
    private func waitForSlot(_ host: String) async throws {
        let gap: Duration = host.contains("musicbrainz.org") ? .milliseconds(1100) : .milliseconds(150)
        let now = ContinuousClock.now
        let slot = max(now, nextSlot[host] ?? now)
        nextSlot[host] = slot + gap
        if slot > now { try await Task.sleep(until: slot, clock: .continuous) }
    }
}

public enum LookupError: Error, Sendable { case notFound }
