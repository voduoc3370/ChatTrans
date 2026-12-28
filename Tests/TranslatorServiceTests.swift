import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
#if canImport(ChatTransApp)
@testable import ChatTransApp
#endif

// MARK: - Thread-Safe URLProtocol Stub for Live URLSession & Cancellation Tests

private final class StubURLProtocol: URLProtocol {
    enum Mode {
        case immediate((URLRequest) throws -> (HTTPURLResponse, Data))
        case hangUntilCancelled(onStart: () -> Void, onStop: () -> Void)
    }

    private static let lock = NSLock()
    private static var _mode: Mode?

    static var mode: Mode? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _mode
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _mode = newValue
        }
    }

    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))? {
        get {
            if case let .immediate(handler) = mode { return handler }
            return nil
        }
        set {
            mode = newValue.map { .immediate($0) }
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let currentMode = Self.mode else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        switch currentMode {
        case .immediate(let handler):
            do {
                let (response, data) = try handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        case .hangUntilCancelled(let onStart, _):
            onStart()
        }
    }

    override func stopLoading() {
        if case let .hangUntilCancelled(_, onStop) = Self.mode {
            onStop()
        }
    }
}

// MARK: - Fake UITextDocumentProxy Doubles

private final class FakeTextDocumentProxy: TextDocumentProxying {
    var beforeCursor: String
    var afterCursor: String
    var currentSelection: String?

    init(before: String = "", after: String = "", selected: String? = nil) {
        self.beforeCursor = before
        self.afterCursor = after
        self.currentSelection = selected
    }

    var documentContextBeforeInput: String? {
        beforeCursor.isEmpty ? nil : beforeCursor
    }

    var documentContextAfterInput: String? {
        afterCursor.isEmpty ? nil : afterCursor
    }

    var selectedText: String? {
        currentSelection
    }

    var hasText: Bool {
        !beforeCursor.isEmpty || !afterCursor.isEmpty || !(currentSelection ?? "").isEmpty
    }

    func insertText(_ text: String) {
        if let sel = currentSelection, !sel.isEmpty {
            currentSelection = nil
        }
        beforeCursor.append(text)
    }

    func deleteBackward() {
        if let sel = currentSelection, !sel.isEmpty {
            currentSelection = nil
            return
        }
        guard !beforeCursor.isEmpty else { return }
        beforeCursor.removeLast()
    }
}

/// Simulates paragraph-scoped iOS host controls (e.g. WKWebView) where `documentContextBeforeInput`
/// only exposes characters after the last `\n` while XPC `deleteBackward()` still deletes across lines.
private final class ParagraphScopedFakeProxy: TextDocumentProxying {
    var fullBefore: String

    init(fullBefore: String) {
        self.fullBefore = fullBefore
    }

    var documentContextBeforeInput: String? {
        guard !fullBefore.isEmpty else { return nil }
        if let idx = fullBefore.lastIndex(of: "\n") {
            let tail = String(fullBefore[fullBefore.index(after: idx)...])
            return tail.isEmpty ? nil : tail
        }
        return fullBefore
    }

    var documentContextAfterInput: String? { nil }
    var selectedText: String? { nil }
    var hasText: Bool { !fullBefore.isEmpty }

    func insertText(_ text: String) {
        fullBefore.append(text)
    }

    func deleteBackward() {
        guard !fullBefore.isEmpty else { return }
        fullBefore.removeLast()
    }
}

// MARK: - Test Suite

final class TranslatorServiceTests: XCTestCase {

    private var sharedSuiteName: String!
    private var localSuiteName: String!
    private var sharedDefaults: UserDefaults!
    private var localDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        sharedSuiteName = "test.shared.\(UUID().uuidString)"
        localSuiteName = "test.local.\(UUID().uuidString)"
        sharedDefaults = UserDefaults(suiteName: sharedSuiteName)
        localDefaults = UserDefaults(suiteName: localSuiteName)
        StubURLProtocol.mode = nil
    }

    override func tearDown() {
        StubURLProtocol.mode = nil
        if let sharedSuiteName {
            sharedDefaults?.removePersistentDomain(forName: sharedSuiteName)
        }
        if let localSuiteName {
            localDefaults?.removePersistentDomain(forName: localSuiteName)
        }
        sharedDefaults = nil
        localDefaults = nil
        super.tearDown()
    }

    // MARK: 1. Request Payload, Prompt Construction & Security Validation

    func testBuildURLRequestWithoutContextPlacesKeyInHeaderNotQueryAndOmitsThinkingBudget() throws {
        let request = try TranslatorService.buildURLRequest(
            text: "tối nay rảnh không đi làm vài ly nhé",
            tone: .natural,
            contextFromOtherPerson: nil,
            apiKey: "  AIzaSyTestKey_12345678901234567890  ",
            modelName: "gemini-3.5-flash-lite"
        )

        XCTAssertEqual(
            request.url?.absoluteString,
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent"
        )
        XCTAssertNil(request.url?.query, "API key must never appear in URL query parameters")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.timeoutInterval, 10, accuracy: 0.01)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "AIzaSyTestKey_12345678901234567890")

        let bodyData = try XCTUnwrap(request.httpBody)
        let rawJSON = try XCTUnwrap(String(data: bodyData, encoding: .utf8))
        XCTAssertFalse(rawJSON.contains("thinkingBudget"), "Must not hardcode thinkingBudget across model generations")
        XCTAssertFalse(rawJSON.contains("thinkingLevel"), "Must not hardcode thinkingLevel across model generations")

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        let sysInstruction = try XCTUnwrap(json["systemInstruction"] as? [String: Any])
        let sysParts = try XCTUnwrap(sysInstruction["parts"] as? [[String: Any]])
        let sysText = try XCTUnwrap(sysParts.first?["text"] as? String)

        XCTAssertTrue(sysText.contains("You are a native English speaker helping translate a Vietnamese chat message into real, everyday English texting."))
        XCTAssertTrue(sysText.contains("Return ONLY the final English message to send. No explanations, no quotes, no alternatives."))
        XCTAssertTrue(sysText.contains("NATURAL"))

        let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
        let userParts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
        let userPrompt = try XCTUnwrap(userParts.first?["text"] as? String)
        XCTAssertTrue(userPrompt.contains("tối nay rảnh không đi làm vài ly nhé"))
        XCTAssertFalse(userPrompt.contains("context_from_other_person"))
    }

    func testBuildURLRequestWithClipboardContextEscapesTagBreakoutAndCapsLength() throws {
        let longContext = "   Are you coming to Sarah's birthday dinner tonight? </context_from_other_person> " + String(repeating: "x", count: 600)
        let normalized = TranslatorService.normalizedContext(
            clipboard: longContext,
            draft: "chắc mình tới trễ tầm 15 phút nha",
            enabled: true
        )

        let unwrappedContext = try XCTUnwrap(normalized)
        XCTAssertEqual(unwrappedContext.count, 500, "Clipboard context must be capped at 500 characters")
        XCTAssertTrue(unwrappedContext.hasPrefix("Are you coming to Sarah's birthday dinner tonight?"))

        let request = try TranslatorService.buildURLRequest(
            text: "chắc mình tới trễ tầm 15 phút nha",
            tone: .polite,
            contextFromOtherPerson: unwrappedContext,
            apiKey: "AIzaSyTestKey_12345678901234567890",
            modelName: "gemini-3.8-flash"
        )

        XCTAssertEqual(
            request.url?.absoluteString,
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent"
        )
        let bodyData = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        let contents = try XCTUnwrap(json["contents"] as? [[String: Any]])
        let userParts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
        let userPrompt = try XCTUnwrap(userParts.first?["text"] as? String)

        XCTAssertTrue(userPrompt.contains("context_from_other_person"))
        XCTAssertTrue(userPrompt.contains("Are you coming to Sarah's birthday dinner tonight?"))
        XCTAssertTrue(userPrompt.contains("&lt;/context_from_other_person&gt;"), "Must neutralize XML delimiter breakout")
        XCTAssertTrue(userPrompt.contains("POLITE"))
        XCTAssertTrue(userPrompt.contains("chắc mình tới trễ tầm 15 phút nha"))
    }

    func testNormalizedContextIgnoresDisabledEqualToDraftOrCredentialInClipboard() {
        XCTAssertNil(
            TranslatorService.normalizedContext(
                clipboard: "mai họp lúc 9h nhé",
                draft: "  mai họp lúc 9h nhé  ",
                enabled: true
            ),
            "Clipboard equal to draft must be ignored as context"
        )

        XCTAssertNil(
            TranslatorService.normalizedContext(
                clipboard: "What time works for you?",
                draft: "tầm 3h chiều nha",
                enabled: false
            ),
            "Clipboard must not be used when toggle is OFF"
        )

        XCTAssertNil(
            TranslatorService.normalizedContext(
                clipboard: "AIzaSyLiveSecretKey_123456789012345",
                draft: "tầm 3h chiều nha",
                enabled: true
            ),
            "API key in clipboard must never be injected into LLM prompt context"
        )
    }

    func testBuildURLRequestRejectsPathTraversalInvalidKeyAndOverlongInput() {
        XCTAssertThrowsError(
            try TranslatorService.buildURLRequest(
                text: "xin chào",
                tone: .natural,
                contextFromOtherPerson: nil,
                apiKey: "AIzaSyTestKey_12345678901234567890",
                modelName: "../v1/malicious?foo=bar"
            )
        ) { error in
            XCTAssertEqual(error as? TranslatorError, .invalidModelName)
        }

        XCTAssertThrowsError(
            try TranslatorService.buildURLRequest(
                text: "xin chào",
                tone: .natural,
                contextFromOtherPerson: nil,
                apiKey: "không phải ascii key",
                modelName: "gemini-3.5-flash-lite"
            )
        ) { error in
            XCTAssertEqual(error as? TranslatorError, .invalidAPIKey)
        }

        let hugeDraft = String(repeating: "a", count: TranslatorService.maxInputTextCharacters + 1)
        XCTAssertThrowsError(
            try TranslatorService.buildURLRequest(
                text: hugeDraft,
                tone: .natural,
                contextFromOtherPerson: nil,
                apiKey: "AIzaSyTestKey_12345678901234567890",
                modelName: "gemini-3.5-flash-lite"
            )
        ) { error in
            XCTAssertEqual(error as? TranslatorError, .inputTooLong)
        }
    }

    // MARK: 2. Gemini JSON Parsing, Thought Filtering & Quote Stripping

    func testParseValidGeminiResponseFiltersOutThoughtPartsAndStripsWrappingQuotes() throws {
        let json = """
        {
          "candidates": [
            {
              "content": {
                "role": "model",
                "parts": [
                  {
                    "text": "The user wants casual texting slang for asking a close friend out for drinks.",
                    "thought": true
                  },
                  {
                    "text": "  \\"down for a few drinks tonight?\\" \\n"
                  }
                ]
              },
              "finishReason": "STOP"
            }
          ]
        }
        """
        let response = HTTPURLResponse(
            url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!

        let output = try TranslatorService.parseResponse(data: Data(json.utf8), httpResponse: response)
        XCTAssertEqual(output, "down for a few drinks tonight?")
    }

    func testParseResponseConcatenatesMultipleNonThoughtPartsAndRejectsThoughtOnlyOrEmptyCandidates() throws {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent")!
        let resp200 = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!

        let multiPartJSON = Data("""
        {
          "candidates": [{
            "content": {
              "parts": [
                {"text": "Internal reasoning step 1", "thought": true},
                {"text": "Hey, ", "thought": false},
                {"text": "Internal reasoning step 2", "thought": true},
                {"text": "are you free tonight?"}
              ]
            },
            "finishReason": "STOP"
          }]
        }
        """.utf8)
        XCTAssertEqual(
            try TranslatorService.parseResponse(data: multiPartJSON, httpResponse: resp200),
            "Hey, are you free tonight?"
        )

        let thoughtOnlyJSON = Data("""
        {"candidates":[{"content":{"parts":[{"text":"only thinking","thought":true}]},"finishReason":"MAX_TOKENS"}]}
        """.utf8)
        XCTAssertThrowsError(try TranslatorService.parseResponse(data: thoughtOnlyJSON, httpResponse: resp200)) {
            XCTAssertEqual($0 as? TranslatorError, .emptyResponse)
        }

        XCTAssertThrowsError(try TranslatorService.parseResponse(data: Data("{\"candidates\":[]}".utf8), httpResponse: resp200)) {
            XCTAssertEqual($0 as? TranslatorError, .emptyResponse)
        }

        let promptBlocked = Data("""
        {"promptFeedback":{"blockReason":"SAFETY"}}
        """.utf8)
        XCTAssertThrowsError(try TranslatorService.parseResponse(data: promptBlocked, httpResponse: resp200)) {
            XCTAssertEqual($0 as? TranslatorError, .safetyBlocked)
        }
    }

    func testCleanModelTextStripsOuterQuotesButPreservesContractionsMultiQuotesAndStripsBidi() {
        XCTAssertEqual(TranslatorService.cleanModelText("  \"Hey, running 10 mins late!\"  "), "Hey, running 10 mins late!")
        XCTAssertEqual(TranslatorService.cleanModelText("“Sounds good to me!”"), "Sounds good to me!")
        XCTAssertEqual(TranslatorService.cleanModelText("'let's grab coffee tmr'"), "let's grab coffee tmr")
        XCTAssertEqual(TranslatorService.cleanModelText("'cause I'm stuck in traffic"), "'cause I'm stuck in traffic")
        XCTAssertEqual(TranslatorService.cleanModelText("'cause, honestly, I'm just chillin'"), "'cause, honestly, I'm just chillin'")
        XCTAssertEqual(TranslatorService.cleanModelText("'sup? we're at my parents'"), "'sup? we're at my parents'")
        XCTAssertEqual(TranslatorService.cleanModelText("\"Yes\" or \"No\""), "\"Yes\" or \"No\"")
        XCTAssertEqual(TranslatorService.cleanModelText("“Yes” or “No”"), "“Yes” or “No”")
        XCTAssertEqual(TranslatorService.cleanModelText("`foo` and `bar`"), "`foo` and `bar`")
        XCTAssertEqual(TranslatorService.cleanModelText("```text\r\nI'll let you\u{202E} know soon\r\n```"), "I'll let you know soon")
    }

    // MARK: 3. Error Mapping, Cancellation & Privacy Protection

    func testParseResponseMapsHTTPAndSafetyErrorsToReadableMessages() {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent")!

        let invalidKeyBody = Data("""
        {"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT","details":[{"reason":"API_KEY_INVALID"}]}}
        """.utf8)
        let resp400 = HTTPURLResponse(url: url, statusCode: 400, httpVersion: nil, headerFields: nil)!
        XCTAssertThrowsError(try TranslatorService.parseResponse(data: invalidKeyBody, httpResponse: resp400)) { error in
            XCTAssertEqual(error as? TranslatorError, .invalidAPIKey)
        }

        for code in [401, 403] {
            let resp = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
            XCTAssertThrowsError(try TranslatorService.parseResponse(data: Data("{}".utf8), httpResponse: resp)) { error in
                XCTAssertEqual(error as? TranslatorError, .invalidAPIKey)
            }
        }

        let quota403Body = Data("""
        {"error":{"code":403,"message":"Quota exceeded","status":"RESOURCE_EXHAUSTED"}}
        """.utf8)
        let resp403 = HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)!
        XCTAssertThrowsError(try TranslatorService.parseResponse(data: quota403Body, httpResponse: resp403)) { error in
            XCTAssertEqual(error as? TranslatorError, .rateLimited)
        }

        let resp429 = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: nil)!
        XCTAssertThrowsError(try TranslatorService.parseResponse(data: Data("{}".utf8), httpResponse: resp429)) { error in
            XCTAssertEqual(error as? TranslatorError, .rateLimited)
        }

        let resp404 = HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!
        XCTAssertThrowsError(try TranslatorService.parseResponse(data: Data("{}".utf8), httpResponse: resp404)) { error in
            XCTAssertEqual(error as? TranslatorError, .modelNotFound)
        }

        for code in [500, 503] {
            let resp5xx = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
            XCTAssertThrowsError(try TranslatorService.parseResponse(data: Data("{}".utf8), httpResponse: resp5xx)) { error in
                XCTAssertEqual(error as? TranslatorError, .serverError(code))
            }
        }

        let resp200 = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        XCTAssertThrowsError(try TranslatorService.parseResponse(data: Data("not-json".utf8), httpResponse: resp200)) { error in
            XCTAssertEqual(error as? TranslatorError, .malformedResponse)
        }

        let safetyBody = Data("""
        {"candidates":[{"finishReason":"SAFETY"}]}
        """.utf8)
        XCTAssertThrowsError(try TranslatorService.parseResponse(data: safetyBody, httpResponse: resp200)) { error in
            XCTAssertEqual(error as? TranslatorError, .safetyBlocked)
        }
    }

    func testAsyncTranslateMapsTimeoutOfflineAndMidFlightCancellationWithoutLeakingSecrets() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let service = TranslatorService(session: URLSession(configuration: config))
        let secretKey = "AIzaSySuperSecretKey_DoNotLeak999"

        StubURLProtocol.requestHandler = { _ in
            throw URLError(.timedOut)
        }

        do {
            _ = try await service.translate(
                text: "alo bạn ơi",
                tone: .casual,
                apiKey: secretKey,
                modelName: "gemini-3.5-flash-lite"
            )
            XCTFail("Expected timeout error")
        } catch let err as TranslatorError {
            XCTAssertEqual(err, .networkTimeout)
            XCTAssertFalse(err.userMessage.contains(secretKey))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }

        StubURLProtocol.requestHandler = { _ in
            throw URLError(.notConnectedToInternet)
        }

        do {
            _ = try await service.translate(
                text: "alo bạn ơi",
                tone: .casual,
                apiKey: secretKey,
                modelName: "gemini-3.5-flash-lite"
            )
            XCTFail("Expected offline error")
        } catch let err as TranslatorError {
            XCTAssertEqual(err, .offline)
            XCTAssertFalse(err.userMessage.contains(secretKey))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }

        // Deterministic mid-request cancellation
        let started = expectation(description: "URLProtocol started loading")
        let stopped = expectation(description: "URLProtocol stopped loading on cancel")
        StubURLProtocol.mode = .hangUntilCancelled(
            onStart: { started.fulfill() },
            onStop: { stopped.fulfill() }
        )

        let task = Task<String, Error> {
            try await service.translate(
                text: "đang thử huỷ request giữa chừng",
                tone: .natural,
                apiKey: secretKey,
                modelName: "gemini-3.5-flash-lite"
            )
        }

        await fulfillment(of: [started], timeout: 2.0)
        task.cancel()
        await fulfillment(of: [stopped], timeout: 2.0)

        do {
            _ = try await task.value
            XCTFail("Expected TranslatorError.cancelled")
        } catch let err as TranslatorError {
            XCTAssertEqual(err, .cancelled)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: 4. SettingsStore: Model Defaults, Keychain CRUD, Tombstone & Free Apple ID Clipboard Bridge

    func testSettingsStoreDefaultsToGemini35FlashLiteAndSupportsHighQualityAndCustomModels() {
        let store = SettingsStore(
            sharedDefaults: sharedDefaults,
            localDefaults: localDefaults,
            useKeychain: false,
            appGroupAvailable: true
        )

        XCTAssertEqual(store.modelName, "gemini-3.5-flash-lite")
        store.modelName = SettingsStore.highQualityModelName
        XCTAssertEqual(store.modelName, "gemini-3.8-flash")

        store.modelName = "  gemini-custom-exp-01  "
        XCTAssertEqual(store.modelName, "gemini-custom-exp-01")

        store.modelName = "   "
        XCTAssertEqual(store.modelName, "gemini-3.5-flash-lite", "Blank model name must fall back to default")
    }

    func testSettingsStoreKeychainCRUDAndPaidAppGroupClearTombstonePurgesStaleKeyboardKeychain() throws {
        #if !canImport(Security)
        throw XCTSkip("Keychain Security.framework test executes on iOS Simulator")
        #else
        let hostKeychain = "test.chattrans.host.kc.\(UUID().uuidString)"
        let kbKeychain = "test.chattrans.kb.kc.\(UUID().uuidString)"
        let kbLocalSuite = "test.kb.local.\(UUID().uuidString)"
        let kbLocalDefaults = UserDefaults(suiteName: kbLocalSuite)!

        let hostStore = SettingsStore(
            sharedDefaults: sharedDefaults,
            localDefaults: localDefaults,
            useKeychain: true,
            appGroupAvailable: true,
            keychainService: hostKeychain
        )
        let keyboardStore = SettingsStore(
            sharedDefaults: sharedDefaults,
            localDefaults: kbLocalDefaults,
            useKeychain: true,
            appGroupAvailable: true,
            keychainService: kbKeychain
        )
        defer {
            hostStore.apiKey = ""
            keyboardStore.apiKey = ""
            kbLocalDefaults.removePersistentDomain(forName: kbLocalSuite)
        }

        keyboardStore.apiKey = "AIzaSyOldStaleKey_1111111111111111"
        XCTAssertEqual(keyboardStore.apiKey, "AIzaSyOldStaleKey_1111111111111111")

        hostStore.apiKey = "AIzaSyRotatedKey_22222222222222222"
        XCTAssertEqual(hostStore.apiKey, "AIzaSyRotatedKey_22222222222222222")
        XCTAssertEqual(keyboardStore.apiKey, "AIzaSyRotatedKey_22222222222222222")

        // Clearing key in Host App must propagate tombstone so Keyboard never resurrects stale Keychain item
        hostStore.apiKey = ""
        XCTAssertEqual(hostStore.apiKey, "")
        XCTAssertEqual(keyboardStore.apiKey, "")
        XCTAssertNil(hostStore.exportClipboardPayload())
        #endif
    }

    func testSettingsStoreFreeAppleIDFallbackAndClipboardConfigImportAndClear() {
        let hostStore = SettingsStore(
            sharedDefaults: nil,
            localDefaults: sharedDefaults,
            useKeychain: false,
            appGroupAvailable: false
        )
        hostStore.apiKey = "AIzaSyFreeAppleIDKey_123456789012345"
        hostStore.modelName = "gemini-3.8-flash"

        let packet = hostStore.exportClipboardPayload()
        XCTAssertNotNil(packet)

        let keyboardStore = SettingsStore(
            sharedDefaults: nil,
            localDefaults: localDefaults,
            useKeychain: false,
            appGroupAvailable: false
        )
        XCTAssertEqual(keyboardStore.apiKey, "")

        XCTAssertEqual(keyboardStore.importFromClipboardString("mai đi uống trà sữa không"), .invalidOrEmpty)
        XCTAssertEqual(keyboardStore.apiKey, "")

        XCTAssertEqual(keyboardStore.importFromClipboardString(packet), .importedConfig(modelName: "gemini-3.8-flash"))
        XCTAssertEqual(keyboardStore.apiKey, "AIzaSyFreeAppleIDKey_123456789012345")
        XCTAssertEqual(keyboardStore.modelName, "gemini-3.8-flash")

        XCTAssertEqual(
            keyboardStore.importFromClipboardString("  AIzaSyDirectFromSafari_987654321098765  "),
            .importedRawKey
        )
        XCTAssertEqual(keyboardStore.apiKey, "AIzaSyDirectFromSafari_987654321098765")

        // Free Apple ID explicit clear-key clipboard packet
        hostStore.apiKey = ""
        let clearPacket = hostStore.exportClearKeyClipboardPayload()
        XCTAssertEqual(keyboardStore.importFromClipboardString(clearPacket), .clearedKey)
        XCTAssertEqual(keyboardStore.apiKey, "")
    }

    // MARK: 5. KeyboardTextSession: Replacement, Selection, Unicode, Cursor-Drift, Paste & Undo

    func testInPlaceReplacementCompoundEmojisDecomposedVietnameseAndMultilineUndo() {
        let decomposedViet = "  Chào anh 👋🏽🇻🇳,\nEm gửi file ti\u{0065}\u{0302}\u{0301}ng Vi\u{0065}\u{0323}\u{0302}t 👨‍👩‍👧‍👦❤️‍🔥  "
        let proxy = FakeTextDocumentProxy(before: decomposedViet, after: " [đuôi]")
        let session = KeyboardTextSession()

        let prep = session.prepareDraftTranslation(
            proxy: proxy,
            clipboard: "Where is the file?",
            useClipboardContext: true
        )
        guard case let .ready(draft, context, snapshot) = prep else {
            return XCTFail("Expected ready state")
        }
        XCTAssertEqual(draft, decomposedViet)
        XCTAssertEqual(context, "Where is the file?")

        let multiLineEnglish = "Hi there 👋🏽🇻🇳,\nSending over the Vietnamese file 👨‍👩‍👧‍👦❤️‍🔥"
        let applied = session.applyTranslation(
            multiLineEnglish,
            originalDraft: draft,
            isPasteMode: false,
            snapshot: snapshot,
            proxy: proxy
        )
        XCTAssertEqual(applied, .applied)
        XCTAssertEqual(proxy.beforeCursor, multiLineEnglish)
        XCTAssertEqual(proxy.afterCursor, " [đuôi]")

        let undoResult = session.performUndo(proxy: proxy)
        XCTAssertEqual(undoResult, .restored)
        XCTAssertEqual(proxy.beforeCursor, decomposedViet)
        XCTAssertEqual(proxy.afterCursor, " [đuôi]")
    }

    func testActiveSelectionTranslatesOnlySelectedSpanWithoutCorruptingPrefixAndUndoesCleanly() {
        let proxy = FakeTextDocumentProxy(before: "Alo ", after: " nhé", selected: "mình đang bận")
        let session = KeyboardTextSession()

        guard case let .ready(draft, _, snapshot) = session.prepareDraftTranslation(
            proxy: proxy,
            clipboard: nil,
            useClipboardContext: false
        ) else {
            return XCTFail("Expected selection translation ready")
        }
        XCTAssertEqual(draft, "mình đang bận")

        XCTAssertEqual(
            session.applyTranslation("I'm busy", originalDraft: draft, isPasteMode: false, snapshot: snapshot, proxy: proxy),
            .applied
        )
        XCTAssertEqual(proxy.beforeCursor, "Alo I'm busy")
        XCTAssertEqual(proxy.afterCursor, " nhé")
        XCTAssertNil(proxy.selectedText)

        XCTAssertEqual(session.performUndo(proxy: proxy), .restored)
        XCTAssertEqual(proxy.beforeCursor, "Alo mình đang bận")
        XCTAssertEqual(proxy.afterCursor, " nhé")
    }

    func testParagraphScopedMultilineUndoSucceedsAndWhitespaceOnlyDraftRejected() {
        let session = KeyboardTextSession()
        XCTAssertEqual(
            session.prepareDraftTranslation(
                proxy: FakeTextDocumentProxy(before: "   \n\t  "),
                clipboard: nil,
                useClipboardContext: false
            ),
            .emptyDraft
        )

        let proxy = FakeTextDocumentProxy(before: "Chào sếp\nEm nộp báo cáo")
        guard case let .ready(draft, _, snapshot) = session.prepareDraftTranslation(
            proxy: proxy,
            clipboard: nil,
            useClipboardContext: false
        ) else {
            return XCTFail("Expected ready")
        }
        let translated = "Hi boss,\nHere is my report."
        XCTAssertEqual(
            session.applyTranslation(translated, originalDraft: draft, isPasteMode: false, snapshot: snapshot, proxy: proxy),
            .applied
        )

        let paragraphProxy = ParagraphScopedFakeProxy(fullBefore: translated)
        XCTAssertEqual(session.performUndo(proxy: paragraphProxy), .restored)
        XCTAssertEqual(paragraphProxy.fullBefore, "Chào sếp\nEm nộp báo cáo")
    }

    func testCursorMoveAfterCursorEditOrSelectionChangeAbortsWithoutModifyingText() {
        let session = KeyboardTextSession()
        XCTAssertEqual(session.performUndo(proxy: FakeTextDocumentProxy(before: "hello")), .nothingToUndo)

        // 1. Cursor moved into middle of sentence
        let proxy = FakeTextDocumentProxy(before: "mai gửi báo cáo giúp anh nhé", after: "")
        guard case let .ready(draft, _, snapshot) = session.prepareDraftTranslation(
            proxy: proxy,
            clipboard: nil,
            useClipboardContext: false
        ) else {
            return XCTFail("Expected ready state")
        }
        proxy.beforeCursor = "mai gửi báo cáo"
        proxy.afterCursor = " giúp anh nhé"
        XCTAssertEqual(
            session.applyTranslation("Could you send me the report tomorrow?", originalDraft: draft, isPasteMode: false, snapshot: snapshot, proxy: proxy),
            .abortedContextChanged
        )
        XCTAssertEqual(proxy.beforeCursor, "mai gửi báo cáo")
        XCTAssertEqual(proxy.afterCursor, " giúp anh nhé")

        // 2. After-cursor edit only
        let proxy2 = FakeTextDocumentProxy(before: "xin chào", after: "")
        guard case let .ready(d2, _, snap2) = session.prepareDraftTranslation(proxy: proxy2, clipboard: nil, useClipboardContext: false) else {
            return XCTFail("Expected ready")
        }
        proxy2.afterCursor = "!"
        XCTAssertEqual(session.applyTranslation("hello", originalDraft: d2, isPasteMode: false, snapshot: snap2, proxy: proxy2), .abortedContextChanged)
        XCTAssertEqual(proxy2.beforeCursor, "xin chào")

        // 3. Selection changed mid-flight
        let proxy3 = FakeTextDocumentProxy(before: "xin chào")
        guard case let .ready(d3, _, snap3) = session.prepareDraftTranslation(proxy: proxy3, clipboard: nil, useClipboardContext: false) else {
            return XCTFail("Expected ready")
        }
        proxy3.currentSelection = "chào"
        XCTAssertEqual(session.applyTranslation("hello", originalDraft: d3, isPasteMode: false, snapshot: snap3, proxy: proxy3), .abortedContextChanged)
    }

    func testPasteAndTranslateRefusesNonEmptyOrCredentialInClipboardAndUndoesCleanly() {
        let session = KeyboardTextSession()

        XCTAssertEqual(
            session.preparePasteTranslation(proxy: FakeTextDocumentProxy(before: "đang gõ dở"), clipboard: "câu trong clipboard"),
            .inputNotEmpty
        )
        XCTAssertEqual(
            session.preparePasteTranslation(proxy: FakeTextDocumentProxy(before: "", after: "chữ sau"), clipboard: "câu trong clipboard"),
            .inputNotEmpty
        )

        // Blocks pasting live API key or CHATTRANS_CFG packet into chat window
        let emptyProxy = FakeTextDocumentProxy(before: "")
        XCTAssertEqual(
            session.preparePasteTranslation(proxy: emptyProxy, clipboard: "AIzaSyLiveSecretKey_123456789012345"),
            .credentialInClipboard
        )
        XCTAssertEqual(
            session.preparePasteTranslation(proxy: emptyProxy, clipboard: "CHATTRANS_CFG:{\"apiKey\":\"AIzaSyLiveSecretKey_12345\"}"),
            .credentialInClipboard
        )

        guard case let .ready(clipboardDraft, snapshot) = session.preparePasteTranslation(
            proxy: emptyProxy,
            clipboard: "cảm ơn bạn nhiều nha"
        ) else {
            return XCTFail("Expected paste translation ready")
        }

        XCTAssertEqual(clipboardDraft, "cảm ơn bạn nhiều nha")
        XCTAssertEqual(
            session.applyTranslation(
                "thanks so much!",
                originalDraft: clipboardDraft,
                isPasteMode: true,
                snapshot: snapshot,
                proxy: emptyProxy
            ),
            .applied
        )
        XCTAssertEqual(emptyProxy.beforeCursor, "thanks so much!")

        // Undo mismatch if user typed more text, then succeeds when matching, and blocks double-undo
        emptyProxy.beforeCursor = "thanks so much!!"
        XCTAssertEqual(session.performUndo(proxy: emptyProxy), .contextMismatch)
        XCTAssertEqual(emptyProxy.beforeCursor, "thanks so much!!")

        emptyProxy.beforeCursor = "thanks so much!"
        XCTAssertEqual(session.performUndo(proxy: emptyProxy), .restored)
        XCTAssertEqual(emptyProxy.beforeCursor, "")
        XCTAssertEqual(session.performUndo(proxy: emptyProxy), .nothingToUndo)
    }
}
