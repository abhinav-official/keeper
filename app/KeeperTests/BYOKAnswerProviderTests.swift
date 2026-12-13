import XCTest
@testable import Keeper

final class BYOKAnswerProviderTests: XCTestCase {

    func testDisabledBYOKIsBlocked() async {
        let provider = BYOKAnswerProvider(
            keyStore: InMemoryBYOKKeyStore(key: "secret"),
            settingsProvider: { ChatSettings(route: .byok, byokEnabled: false, byokDisclosureAcknowledged: true, byokEndpoint: "https://example.com/v1/chat/completions", byokModel: "m") }
        )
        do {
            _ = try await provider.generate(system: "sys", user: "user")
            XCTFail("expected byokDisabled")
        } catch let e as ChatFailure {
            XCTAssertEqual(e, .byokDisabled)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testMissingKeyIsBlocked() async {
        let provider = BYOKAnswerProvider(
            keyStore: InMemoryBYOKKeyStore(key: nil),
            settingsProvider: { ChatSettings(route: .byok, byokEnabled: true, byokDisclosureAcknowledged: true, byokEndpoint: "https://example.com/v1/chat/completions", byokModel: "m") }
        )
        do {
            _ = try await provider.generate(system: "sys", user: "user")
            XCTFail("expected byokMissingKey")
        } catch let e as ChatFailure {
            XCTAssertEqual(e, .byokMissingKey)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testDisclosureRequiredIsBlocked() async {
        let provider = BYOKAnswerProvider(
            keyStore: InMemoryBYOKKeyStore(key: "secret"),
            settingsProvider: { ChatSettings(route: .byok, byokEnabled: true, byokDisclosureAcknowledged: false, byokEndpoint: "https://example.com/v1/chat/completions", byokModel: "m") }
        )
        do {
            _ = try await provider.generate(system: "sys", user: "user")
            XCTFail("expected byokDisclosureRequired")
        } catch let e as ChatFailure {
            XCTAssertEqual(e, .byokDisclosureRequired)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testRequestContainsOnlyContextAndQuestionAndParsesAnswer() async throws {
        let captured = RequestCapture()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBYOKURLProtocol.self]
        let session = URLSession(configuration: config)
        MockBYOKURLProtocol.handler = { request in
            captured.record(request: request)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            let body = #"{"choices":[{"message":{"content":"Answer [cite: /tmp/a.md | 2026-12-10 10:00]"}}]}"#
            return (response, Data(body.utf8))
        }
        defer { MockBYOKURLProtocol.handler = nil }

        let provider = BYOKAnswerProvider(
            keyStore: InMemoryBYOKKeyStore(key: "super-secret-key"),
            settingsProvider: { ChatSettings(route: .byok, byokEnabled: true, byokDisclosureAcknowledged: true, byokEndpoint: "https://example.com/v1/chat/completions", byokModel: "test-model") },
            session: session
        )

        let answer = try await provider.generate(system: "SYSTEM RULES", user: "QUESTION+CONTEXT")
        XCTAssertTrue(answer.contains("Answer"))

        let req = try XCTUnwrap(captured.request)
        let body = try XCTUnwrap(captured.bodyString)
        // Only question/context in messages
        XCTAssertTrue(body.contains("SYSTEM RULES"))
        XCTAssertTrue(body.contains("QUESTION+CONTEXT"))
        XCTAssertTrue(body.contains("test-model"))
        // Key is in Authorization header, not in body and not logged by us.
        XCTAssertFalse(body.contains("super-secret-key"))
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer super-secret-key")
        XCTAssertEqual(req.url?.absoluteString, "https://example.com/v1/chat/completions")
    }

    func testProviderErrorIsMappedPlainly() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockBYOKURLProtocol.self]
        let session = URLSession(configuration: config)
        MockBYOKURLProtocol.handler = { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data("unauthorized".utf8))
        }
        defer { MockBYOKURLProtocol.handler = nil }

        let provider = BYOKAnswerProvider(
            keyStore: InMemoryBYOKKeyStore(key: "super-secret-key"),
            settingsProvider: { ChatSettings(route: .byok, byokEnabled: true, byokDisclosureAcknowledged: true, byokEndpoint: "https://example.com/v1/chat/completions", byokModel: "m") },
            session: session
        )
        do {
            _ = try await provider.generate(system: "s", user: "u")
            XCTFail("expected error")
        } catch let e as ChatFailure {
            XCTAssertEqual(e.plainMessage, "I couldn't get an answer from your BYOK provider just now. Try again.")
            // Must not leak the key.
            XCTAssertFalse(e.plainMessage.contains("super-secret-key"))
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testParseAnswerText() throws {
        let data = Data(#"{"choices":[{"message":{"content":"hello [cite: /tmp/a.md | 2026-12-10 10:00]"}}]}"#.utf8)
        XCTAssertEqual(try BYOKAnswerProvider.parseAnswerText(from: data), "hello [cite: /tmp/a.md | 2026-12-10 10:00]")
    }
}

private final class RequestCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var _request: URLRequest?
    private var _bodyString: String?

    var request: URLRequest? { lock.lock(); defer { lock.unlock() }; return _request }
    var bodyString: String? { lock.lock(); defer { lock.unlock() }; return _bodyString }

    func record(request: URLRequest) {
        lock.lock()
        _request = request
        if let body = request.httpBody {
            _bodyString = String(data: body, encoding: .utf8)
        } else if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
            defer { buffer.deallocate() }
            var data = Data()
            while stream.hasBytesAvailable {
                let n = stream.read(buffer, maxLength: 4096)
                if n > 0 { data.append(buffer, count: n) } else { break }
            }
            _bodyString = String(data: data, encoding: .utf8)
        }
        lock.unlock()
    }
}

private final class MockBYOKURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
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
