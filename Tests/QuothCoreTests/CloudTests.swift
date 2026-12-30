import Foundation
import Testing
@testable import QuothCore

/// Answers like a cloud API and remembers what Quoth sent.
final class FakeCloud: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var reply = ""
    nonisolated(unsafe) static var sent = Data()

    static func answer(_ status: Int, _ reply: String) -> URLSession {
        self.status = status; self.reply = reply; sent = Data()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeCloud.self]
        return URLSession(configuration: config)
    }

    /// The form fields of the last request, without the audio file.
    static var form: [String: String] {
        var fields: [String: String] = [:]
        for part in String(decoding: sent, as: UTF8.self).components(separatedBy: "Content-Disposition: form-data; name=\"").dropFirst() {
            let name = part.prefix(while: { $0 != "\"" })
            guard let value = part.range(of: "\r\n\r\n"), let end = part.range(of: "\r\n--"), !part.contains("filename=") else { continue }
            fields[String(name)] = String(part[value.upperBound..<end.lowerBound])
        }
        return fields
    }

    static var json: [String: Any] { (try? JSONSerialization.jsonObject(with: sent)) as? [String: Any] ?? [:] }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.sent = request.httpBody ?? request.httpBodyStream.map(Self.readAll) ?? Data()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.reply.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func readAll(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { data.append(contentsOf: buffer[..<n]) }
        return data
    }
}

@Suite(.serialized) struct CloudTests {
    let url = URL(string: "https://cloud.invalid/v1")!
    let samples = [Float](repeating: 0.1, count: 1600)
    let gone = #"{"error":{"message":"The model `gpt-4.1-mini` has been deprecated","type":"invalid_request_error","param":null,"code":"model_not_found"}}"#

    func transcribe(_ model: String, reply: String, language: String? = "nl") async throws -> TranscriptionResult {
        try await OpenAITranscriber(baseURL: url, model: model, apiKey: "test", session: FakeCloud.answer(200, reply))
            .transcribe(wav: WAVEncoder.encode(samples), language: language, prompt: "Priya, Quoth")
    }

    func chat(_ model: String, status: Int = 200, reply: String = #"{"choices":[{"message":{"content":"Hi."}}]}"#) -> ChatCompletionsCleaner {
        ChatCompletionsCleaner(baseURL: url, model: model, apiKey: "test", session: FakeCloud.answer(status, reply))
    }

    // MARK: speech

    @Test func gptTranscribeGetsTheFieldsItAccepts() async throws {
        let r = try await transcribe("gpt-transcribe", reply: #"{"text":" Hallo. ","languages":[{"code":"nl"}],"usage":{"type":"duration","seconds":1}}"#)
        #expect(FakeCloud.form == ["model": "gpt-transcribe", "response_format": "json", "languages[]": "nl", "prompt": "Priya, Quoth"])
        #expect(r == TranscriptionResult(text: "Hallo.", language: "nl"))
        // No language chosen: none is sent, and nothing reliably detected is fine.
        let auto = try await transcribe("gpt-transcribe", reply: #"{"text":"Hm","languages":[]}"#, language: nil)
        #expect(FakeCloud.form["languages[]"] == nil && FakeCloud.form["language"] == nil)
        #expect(auto == TranscriptionResult(text: "Hm", language: nil))
    }

    @Test func olderGPTSpeechModelsGetPlainJSON() async throws {
        _ = try await transcribe("gpt-4o-mini-transcribe", reply: #"{"text":"Hallo"}"#)
        #expect(FakeCloud.form == ["model": "gpt-4o-mini-transcribe", "response_format": "json", "language": "nl", "prompt": "Priya, Quoth"])
    }

    @Test func whisperRequestIsUnchanged() async throws {
        let r = try await transcribe("whisper-large-v3-turbo", reply: #"{"text":"Hallo","language":"Dutch"}"#)
        #expect(FakeCloud.form == ["model": "whisper-large-v3-turbo", "response_format": "verbose_json", "temperature": "0",
                                   "language": "nl", "prompt": "Priya, Quoth"])
        #expect(r.language == "Dutch")
    }

    // MARK: language models

    @Test(arguments: ["gpt-6-luna", "gpt-5.6-luna", "gpt-10"])
    func newGPTModelsAnswerWithoutThinkingFirst(model: String) async throws {
        #expect(try await chat(model).complete([ChatMessage(role: "user", content: "hi")], json: true, maxTokens: 64, contextTokens: nil) == "Hi.")
        let sent = FakeCloud.json
        #expect(Set(sent.keys) == ["model", "messages", "temperature", "max_completion_tokens", "reasoning_effort", "stream", "response_format"])
        #expect(sent["max_completion_tokens"] as? Int == 64 && sent["reasoning_effort"] as? String == "none" && sent["temperature"] as? Double == 0)
    }

    @Test(arguments: ["gpt-4.1-mini", "gpt-4o", "Qwen2.5-14B-Instruct-Q4_K_M.gguf", "gpt-audio-1.5", "mistral-large"])
    func otherModelsGetTheSameRequestAsBefore(model: String) async throws {
        _ = try await chat(model).complete([ChatMessage(role: "user", content: "hi")], json: false, maxTokens: 64, contextTokens: nil)
        let sent = FakeCloud.json
        #expect(Set(sent.keys) == ["model", "messages", "temperature", "max_tokens", "stream"])
        #expect(sent["max_tokens"] as? Int == 64 && sent["temperature"] as? Double == 0)
    }

    @Test(arguments: ["openai/gpt-oss-120b", "gpt-oss-20b-mxfp4.gguf"])
    func openGPTModelsThinkBrieflyAndGetRoomForIt(model: String) async throws {
        _ = try await chat(model).complete([ChatMessage(role: "user", content: "hi")], json: true, maxTokens: 64, contextTokens: nil)
        let sent = FakeCloud.json
        #expect(Set(sent.keys) == ["model", "messages", "temperature", "max_tokens", "reasoning_effort", "stream", "response_format"])
        #expect(sent["max_tokens"] as? Int == 564 && sent["reasoning_effort"] as? String == "low")
    }

    // MARK: retired models

    @Test func theOldDefaultIsReplacedButTypedNamesStay() throws {
        func model(_ saved: String) throws -> String {
            try JSONDecoder().decode(Settings.self, from: Data(#"{"cloudLLMModel":"\#(saved)"}"#.utf8)).cloudLLMModel
        }
        #expect(try model("llama-3.3-70b-versatile") == "openai/gpt-oss-120b")
        #expect(Settings().cloudLLMModel == "openai/gpt-oss-120b")
        for typed in ["gpt-4.1-mini", "gpt-6-luna", "meta-llama/llama-3.3-70b-instruct", ""] { #expect(try model(typed) == typed) }
    }

    @Test func aRetiredModelIsNamedPlainly() async throws {
        for (status, reply) in [(404, gone), (400, #"{"error":{"message":"decommissioned","type":"invalid_request_error","code":"model_decommissioned"}}"#)] {
            let error = await #expect(throws: QuothError.self) { try await chat("gpt-4.1-mini", status: status, reply: reply).clean("hi", level: .light, context: .init()) }
            #expect(error?.localizedDescription == "Your cloud service can't find “gpt-4.1-mini”. It may have been retired. Pick another model in Quoth → Models.")
        }
        let speech = OpenAITranscriber(baseURL: url, model: "gpt-4o-mini-transcribe", apiKey: "test", session: FakeCloud.answer(404, gone))
        let error = await #expect(throws: QuothError.self) { try await speech.transcribe(wav: WAVEncoder.encode(samples), language: nil, prompt: nil) }
        #expect(error?.localizedDescription.contains("“gpt-4o-mini-transcribe”") == true)
    }

    @Test(arguments: [#"{"error":{"message":"Incorrect API key","code":"invalid_api_key"}}"#, #"{"error":{"code":404,"message":"File Not Found"}}"#, "<html>Not found</html>"])
    func otherErrorsKeepTheirText(reply: String) async throws {
        let error = await #expect(throws: QuothError.self) { try await chat("gpt-6-luna", status: 404, reply: reply).clean("hi", level: .light, context: .init()) }
        #expect(error?.localizedDescription == "HTTP 404: \(reply)")
    }

    @Test func aModelYourProjectMayNotUseIsNotCalledRetired() async throws {
        let reply = #"{"error":{"message":"Project `proj_x` does not have access to model `gpt-6-luna`","type":"invalid_request_error","param":null,"code":"model_not_found"}}"#
        let error = await #expect(throws: QuothError.self) { try await chat("gpt-6-luna", status: 403, reply: reply).clean("hi", level: .light, context: .init()) }
        #expect(error?.localizedDescription == "HTTP 403: \(reply)")
    }

    @Test func dictationStillPastesWhenTheCleanupModelIsRetired() async throws {
        let p = DictationPipeline(transcriber: StubTranscriber(text: "um hi there"), cleaner: chat("gpt-4.1-mini", status: 404, reply: gone), llmTimeout: 5)
        let o = try await p.run(samples: samples, level: .light, languages: [], context: .init())
        #expect(o.modelNotFound && o.usedFallback && !o.final.isEmpty)
        #expect(o.fallbackReason?.contains("“gpt-4.1-mini”") == true)
        // Any other failure doesn't send people to Models.
        let busy = DictationPipeline(transcriber: StubTranscriber(text: "um hi there"), cleaner: chat("gpt-6-luna", status: 503, reply: "busy"), llmTimeout: 5)
        let other = try await busy.run(samples: samples, level: .light, languages: [], context: .init())
        #expect(!other.modelNotFound && other.usedFallback)
    }
}
