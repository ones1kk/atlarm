import Foundation
@testable import AtlassianAPI

/// URLProtocol stub that is safe under Swift Testing's parallel execution.
///
/// Each session gets its own `X-Stub-ID` header, and handlers are looked up by that ID
/// instead of living in a single static variable that tests would overwrite.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    static let headerName = "X-Stub-ID"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]

    static func register(_ id: String, _ handler: @escaping Handler) {
        lock.withLock { handlers[id] = handler }
    }

    private static func handler(for request: URLRequest) -> Handler? {
        guard let id = request.value(forHTTPHeaderField: headerName) else { return nil }
        return lock.withLock { handlers[id] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

/// Records requests seen by a stub so that tests can inspect them afterwards.
final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { storage } }
    func append(_ r: URLRequest) { lock.withLock { storage.append(r) } }
}

struct StubbedClient {
    let client: AtlassianClient
    let log: RequestLog
}

/// Builds a client whose session routes every request to `handler`.
func makeStubbedClient(
    now: Date = Date(timeIntervalSince1970: 1_700_000_000),
    _ handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
) -> StubbedClient {
    let id = UUID().uuidString
    let log = RequestLog()
    StubURLProtocol.register(id) { request in
        log.append(request)
        return try handler(request)
    }
    let config = AtlassianClient.makeConfiguration()
    config.protocolClasses = [StubURLProtocol.self]
    config.httpAdditionalHeaders = [StubURLProtocol.headerName: id]
    let client = AtlassianClient(session: URLSession(configuration: config), now: { now })
    return StubbedClient(client: client, log: log)
}

func respond(
    _ request: URLRequest, status: Int = 200, headers: [String: String] = [:], body: Data
) -> (HTTPURLResponse, Data) {
    let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    return (response, body)
}

func fixture(_ name: String) throws -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
        throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name])
    }
    return try Data(contentsOf: url)
}

extension URLRequest {
    /// Inside URLProtocol a POST body arrives as `httpBodyStream`, not `httpBody`.
    func bodyData() -> Data {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }

    func jsonBody() throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: bodyData()) as? [String: Any] ?? [:]
    }
}

let credentials = Credentials(username: "user@example.com", token: "test-token")
