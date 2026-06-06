import AVFoundation
import Speech
import Observation

/// Live dictation via iOS 26 `SpeechAnalyzer` + `SpeechTranscriber`.
@MainActor
@Observable
final class HarnessSpeechInput {
    var isRecording = false
    var volatileText = ""
    var finalizedText = ""
    var errorMessage: String?

    private var transcriber: SpeechTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var analyzerFormat: AVAudioFormat?
    private var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private var resultTask: Task<Void, Never>?
    private var audioTask: Task<Void, Never>?
    private let audioEngine = AVAudioEngine()
    private var bufferContinuation: AsyncStream<AVAudioPCMBuffer>.Continuation?
    private var converter: HarnessAudioBufferConverter?

    var displayText: String {
        if volatileText.isEmpty { return finalizedText }
        if finalizedText.isEmpty { return volatileText }
        return finalizedText + volatileText
    }

    func clearTranscript() {
        volatileText = ""
        finalizedText = ""
    }

    func toggleRecording() async {
        if isRecording {
            await stopRecording()
        } else {
            await startRecording()
        }
    }

    func startRecording() async {
        guard !isRecording else { return }
        errorMessage = nil
        volatileText = ""
        finalizedText = ""

        do {
            guard await requestMicrophoneAccess() else {
                errorMessage = "Microphone access is required for voice input."
                return
            }

            try configureAudioSession()
            try await setUpTranscriber()
            try await startAudioCapture()
            isRecording = true
        } catch {
            errorMessage = error.localizedDescription
            await tearDown()
        }
    }

    func stopRecording() async {
        guard isRecording else { return }
        isRecording = false

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        bufferContinuation?.finish()
        bufferContinuation = nil
        audioTask?.cancel()
        audioTask = nil

        inputBuilder?.finish()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        resultTask?.cancel()
        resultTask = nil

        await tearDown()
    }

    // MARK: - Transcriber

    private func setUpTranscriber() async throws {
        let locale = Locale.current
        guard await localeIsSupported(locale) else {
            throw HarnessSpeechInputError.localeNotSupported
        }

        let module = SpeechTranscriber(
            locale: locale,
            preset: .progressiveTranscription
        )
        transcriber = module

        let speechAnalyzer = SpeechAnalyzer(modules: [module])
        analyzer = speechAnalyzer

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw HarnessSpeechInputError.audioFormatUnavailable
        }
        analyzerFormat = format
        converter = HarnessAudioBufferConverter(outputFormat: format)

        try await ensureModel(for: module)

        let (stream, builder) = AsyncStream<AnalyzerInput>.makeStream()
        inputBuilder = builder
        try await speechAnalyzer.start(inputSequence: stream)

        resultTask = Task { [weak self] in
            guard let self else { return }
            do {
                for try await result in module.results {
                    await self.apply(result: result)
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func apply(result: SpeechTranscriber.Result) async {
        let chunk = String(result.text.characters)
        if result.isFinal {
            finalizedText += chunk
            volatileText = ""
        } else {
            volatileText = chunk
        }
    }

    private func localeIsSupported(_ locale: Locale) async -> Bool {
        let supported = await SpeechTranscriber.supportedLocales
        return supported.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) }
    }

    private func ensureModel(for module: SpeechTranscriber) async throws {
        let locale = Locale.current
        let installed = await Set(SpeechTranscriber.installedLocales)
        if installed.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) {
            return
        }
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) else {
            return
        }
        try await request.downloadAndInstall()
    }

    // MARK: - Audio capture

    private func startAudioCapture() async throws {
        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        let stream = AsyncStream<AVAudioPCMBuffer> { continuation in
            bufferContinuation = continuation
        }

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            self?.bufferContinuation?.yield(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        audioTask = Task { [weak self] in
            guard let self else { return }
            for await buffer in stream {
                await self.stream(buffer: buffer)
            }
        }
    }

    private func stream(buffer: AVAudioPCMBuffer) async {
        guard let inputBuilder, let converter, let analyzerFormat else { return }
        do {
            let converted = try converter.convert(buffer, to: analyzerFormat)
            inputBuilder.yield(AnalyzerInput(buffer: converted))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.duckOthers, .defaultToSpeaker])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func requestMicrophoneAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func tearDown() async {
        transcriber = nil
        analyzer = nil
        analyzerFormat = nil
        inputBuilder = nil
        converter = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

enum HarnessSpeechInputError: LocalizedError {
    case localeNotSupported
    case audioFormatUnavailable

    var errorDescription: String? {
        switch self {
        case .localeNotSupported:
            "Speech recognition is not available for this language."
        case .audioFormatUnavailable:
            "Could not configure audio for speech recognition."
        }
    }
}

// MARK: - Buffer conversion

private final class HarnessAudioBufferConverter {
    private let outputFormat: AVAudioFormat
    private var converter: AVAudioConverter?

    init(outputFormat: AVAudioFormat) {
        self.outputFormat = outputFormat
    }

    func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        if buffer.format == format {
            return buffer
        }

        if converter == nil || converter?.inputFormat != buffer.format {
            guard let created = AVAudioConverter(from: buffer.format, to: format) else {
                throw HarnessSpeechInputError.audioFormatUnavailable
            }
            converter = created
        }

        guard let converter else {
            throw HarnessSpeechInputError.audioFormatUnavailable
        }

        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw HarnessSpeechInputError.audioFormatUnavailable
        }

        var error: NSError?
        var consumed = false
        let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        converter.convert(to: output, error: &error, withInputFrom: inputBlock)
        if let error { throw error }
        return output
    }
}
