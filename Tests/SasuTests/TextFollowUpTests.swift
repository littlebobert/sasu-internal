import XCTest
@testable import Sasu

final class TextFollowUpTests: XCTestCase {
    func testPromptAnswersFromTranscriptWithoutScreenshot() {
        let prompt = AIRequestSupport.buildTextFollowUpPrompt(
            prompt: "Why is は used here?",
            translationSourceLanguage: .japanese,
            conversationContext: "You: Selected text: 今日は暑いですね\n\nSasu: It's hot today, isn't it?",
            preferredLanguages: ["en-US"]
        )

        XCTAssertTrue(prompt.hasPrefix("Conversation context so far:"))
        XCTAssertTrue(prompt.contains("Selected text: 今日は暑いですね"))
        XCTAssertTrue(prompt.contains("User request:\nWhy is は used here?"))
        XCTAssertTrue(prompt.contains("No screenshot or image is attached."))
        XCTAssertTrue(prompt.contains("Do not wrap the answer in JSON."))
        XCTAssertFalse(prompt.contains("actionSuggestion"))
        XCTAssertFalse(prompt.contains("red crosshair"))
        XCTAssertFalse(prompt.contains("Frontmost app:"))
    }

    func testPromptOmitsContextSectionWhenTranscriptIsEmpty() {
        let prompt = AIRequestSupport.buildTextFollowUpPrompt(
            prompt: "Explain this",
            translationSourceLanguage: .japanese,
            conversationContext: nil,
            preferredLanguages: ["en-US"]
        )

        XCTAssertTrue(prompt.hasPrefix("User request:\nExplain this"))
        XCTAssertFalse(prompt.contains("Conversation context so far:"))
    }

    func testAnswerLanguageFollowsInterfaceLanguage() {
        let expectations: [(locale: String, instruction: String)] = [
            ("en-US", "Answer in the same language as the user's request"),
            ("ja-JP", "Always answer in Japanese"),
            ("zh-Hans-CN", "Always answer in Simplified Chinese"),
            ("zh-Hant-TW", "Always answer in Traditional Chinese")
        ]

        for expectation in expectations {
            let instructions = TranslationDirection.textFollowUpLanguageBehaviorInstructions(
                for: [expectation.locale],
                sourceLanguage: .english
            )

            XCTAssertTrue(instructions.contains(expectation.instruction), expectation.locale)
            XCTAssertTrue(
                instructions.contains("expect the source language to be English"),
                expectation.locale
            )
            XCTAssertFalse(instructions.contains("actionSuggestion"), expectation.locale)
        }
    }

    func testOpenAIRequestCarriesPromptAndContextButNoImage() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordingURLProtocol.self]
        RecordingURLProtocol.stream = """
        data: {"type":"response.output_text.delta","delta":"は marks the topic."}

        data: [DONE]

        """
        let client = OpenAIClient(session: URLSession(configuration: configuration))

        let answer = try await client.answerTextFollowUp(
            credential: .openAIAPIKey("test-key"),
            modelID: "gpt-5.6",
            reasoningEffort: "medium",
            serviceTier: "auto",
            translationSourceLanguage: .japanese,
            prompt: "Why is は used here?",
            conversationContext: "You: Selected text: 今日は暑いですね"
        )

        XCTAssertEqual(answer, "は marks the topic.")
        let body = try XCTUnwrap(RecordingURLProtocol.lastRequestBody)
        XCTAssertTrue(body.contains("Why is は used here?"))
        XCTAssertTrue(body.contains("今日は暑いですね"))
        XCTAssertFalse(body.contains("input_image"))
        XCTAssertFalse(body.contains("image_url"))
    }

    func testAnthropicRequestCarriesPromptAndContextButNoImage() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordingURLProtocol.self]
        RecordingURLProtocol.stream = """
        data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"は marks the topic."}}

        data: {"type":"message_stop"}

        """
        let client = AnthropicClient(session: URLSession(configuration: configuration))

        let answer = try await client.answerTextFollowUp(
            credential: .anthropicAPIKey("test-key"),
            modelID: "claude-opus-5",
            reasoningEffort: "high",
            translationSourceLanguage: .japanese,
            prompt: "Why is は used here?",
            conversationContext: "You: Selected text: 今日は暑いですね"
        )

        XCTAssertEqual(answer, "は marks the topic.")
        let body = try XCTUnwrap(RecordingURLProtocol.lastRequestBody)
        XCTAssertTrue(body.contains("Why is は used here?"))
        XCTAssertTrue(body.contains("今日は暑いですね"))
        XCTAssertFalse(body.contains("\"type\":\"image\""))
    }
}

private final class RecordingURLProtocol: URLProtocol {
    static var stream = ""
    static var lastRequestBody: String?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequestBody = Self.bodyString(of: request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": "text/event-stream",
                "x-request-id": "req_text_follow_up"
            ]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.stream.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    // URLSession hands a URLProtocol the body as a stream, not as httpBody.
    private static func bodyString(of request: URLRequest) -> String? {
        if let body = request.httpBody {
            return String(data: body, encoding: .utf8)
        }
        guard let stream = request.httpBodyStream else { return nil }

        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return String(data: data, encoding: .utf8)
    }
}
