import Foundation
import AVFoundation
import Speech

func configureLiveAudio(_ engine:AVAudioEngine) throws {
    // Configure both ends before reading the input format or installing a tap.
    _ = engine.outputNode
    do { try engine.inputNode.setVoiceProcessingEnabled(true) }
    catch { throw Issue("Voice processing unavailable. Use headphones and switch off Reduce speaker echo in Voice settings.") }
}

// SpeechAnalyzer processes microphone input locally. The older recognizer is
// configured separately so its authorization state cannot block this path.
enum SpeechSupport {
    static var modern: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) { return SpeechTranscriber.isAvailable }
        #endif
        return false
    }
    static func prepare(_ language: String) async throws -> String {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            _ = try await LocalSpeech.module(language, install:true)
            return "On-device speech ready · " + language
        }
        #endif
        throw Issue("This build needs macOS 26 and the macOS 26 SDK for local transcription.")
    }
}

#if compiler(>=6.2)
@available(macOS 26.0, *)
private final class MicrophonePipe: @unchecked Sendable {
    let output: AVAudioFormat
    let converter: AVAudioConverter
    let continuation: AsyncStream<AnalyzerInput>.Continuation
    init(_ format: AVAudioFormat, _ target: AVAudioFormat, _ stream: AsyncStream<AnalyzerInput>.Continuation) throws {
        guard format.sampleRate > 0, format.channelCount > 0,
              let conversion = AVAudioConverter(from:format,to:target) else {
            throw Issue("Check the input device under System Settings → Sound.")
        }
        output = target
        MicChannels.map(conversion)
        converter = conversion
        converter.primeMethod = .none
        continuation = stream
    }
    // The input tap is serial. Each converted buffer is consumed exactly once.
    func attach(_ node: AVAudioInputNode, format: AVAudioFormat, meter:TurnMeter, fail: @escaping @Sendable () -> Void) {
        node.installTap(onBus:0,bufferSize:2048,format:format) { [self] source,_ in
            let size = ceil(Double(source.frameLength)*output.sampleRate/format.sampleRate)+64
            guard let buffer = AVAudioPCMBuffer(pcmFormat:output,frameCapacity:AVAudioFrameCount(size)) else {
                fail(); return
            }
            var used = false
            var error: NSError?
            let status = converter.convert(to:buffer,error:&error) { _,flag in
                if used { flag.pointee = .noDataNow; return nil }
                used = true
                flag.pointee = .haveData
                return source
            }
            guard status != .error && error == nil else { fail(); return }
            if buffer.frameLength > 0 {
                meter.observe(buffer)
                if case .dropped = continuation.yield(AnalyzerInput(buffer:buffer)) { fail() }
            }
        }
    }
}

@available(macOS 26.0, *)
@MainActor final class LocalSpeech {
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var feed: AsyncStream<AnalyzerInput>.Continuation?
    private var reader: Task<Void,Never>?
    private var flush: Task<Void,Never>?
    private var endpoint: Task<Void,Never>?
    private var segments = LiveSegments()
    private var closing: Task<Void,Never>?
    private var attached = false
    private var cancelled = false

    static func module(_ language: String, install: Bool) async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo:Locale(identifier:language)) else {
            throw Issue("This speech model is unavailable. Try English (US) or select Legacy in Settings.")
        }
        let module = SpeechTranscriber(locale:locale,preset:.progressiveTranscription)
        if let download = try await AssetInventory.assetInstallationRequest(supporting:[module]) {
            guard install else { throw Issue("Choose Settings → Prepare local speech to download this language.") }
            try Task.checkCancellation()
            try await download.downloadAndInstall()
        }
        try Task.checkCancellation()
        guard case .installed = await AssetInventory.status(forModules:[module]) else {
            throw Issue("Language files are not ready. Check your connection and press Prepare local speech.")
        }
        return module
    }

    func begin(_ language:String, meter:TurnMeter, echo:Bool, hints:[String], longPauses:Bool, liveTurn:((String)->Void)?, update:@escaping (String) -> Void,
               ended:@escaping () -> Void, failed:@escaping (String) -> Void) async throws {
        let module = try await Self.module(language,install:true)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:[module]) else {
            throw Issue("No compatible speech format for this microphone.")
        }
        try Task.checkCancellation()
        let analyzer = SpeechAnalyzer(modules:[module])
        self.analyzer = analyzer
        let context = AnalysisContext()
        context.contextualStrings[.general] = hints
        try? await analyzer.setContext(context)
        try Task.checkCancellation()
        let (stream,continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy:.bufferingOldest(96))
        feed = continuation
        if echo { try configureLiveAudio(engine) }
        let node = engine.inputNode
        let device = node.outputFormat(forBus:0)
        let pipe = try MicrophonePipe(device,format,continuation)
        reader = Task { @MainActor [weak self] in
            var text = SpeechText()
            do {
                for try await item in module.results {
                    guard self?.cancelled == false, !Task.isCancelled else { return }
                    let words = String(item.text.characters)
                    if liveTurn != nil {
                        guard let self else { return }
                        if let previous = self.segments.accept(words,final:item.isFinal,now:ProcessInfo.processInfo.systemUptime) {
                            liveTurn?(previous)
                            guard !self.cancelled, !Task.isCancelled else { return }
                        }
                        update(self.segments.words)
                    } else {
                        update(text.receive(words,final:item.isFinal))
                    }
                }
                if self?.cancelled == false && !Task.isCancelled { ended() }
            } catch {
                if self?.cancelled == false && !Task.isCancelled { failed(error.localizedDescription) }
            }
        }
        try await analyzer.start(inputSequence:stream)
        try Task.checkCancellation()
        guard !cancelled else { throw CancellationError() }
        pipe.attach(node,format:device,meter:meter) { [weak self] in
            Task { @MainActor in
                if self?.cancelled == false { failed("Audio conversion stopped. Check your microphone and retry.") }
            }
        }
        attached = true
        engine.prepare()
        try engine.start()
        if let liveTurn {
            // Flush the current utterance without closing the audio input. Final
            // results are delivered asynchronously, so consume only on a later tick.
            endpoint = Task { @MainActor [weak self] in
                var requested: TimeInterval?
                while !Task.isCancelled {
                    try? await Task.sleep(for:.milliseconds(30))
                    guard !Task.isCancelled, let self, !self.cancelled else { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    guard !self.segments.words.isEmpty,
                          !meter.waiting(at:now,sinceChange:now-self.segments.changed,live:true,finalShortcut:self.segments.finalShortcut,longPauses:longPauses)
                    else { requested = nil; continue }
                    if self.segments.needsFinal {
                        if let start = requested {
                            if now-start > 3 {
                                // Discard unconfirmed words. The live coordinator can start a fresh stream.
                                failed("Transcript did not finalize. Repeat the phrase.")
                                return
                            }
                            continue
                        }
                        requested = now
                        if self.flush == nil {
                            self.flush = Task { @MainActor [weak self] in
                                defer { self?.flush = nil }
                                do { try await analyzer.finalize(through:nil) }
                                catch { if !Task.isCancelled { failed(error.localizedDescription) } }
                            }
                        }
                        continue
                    }
                    requested = nil
                    if let command = self.segments.take() { liveTurn(command) }
                }
            }
        }
    }

    private func closeInput() {
        if attached {
            engine.stop()
            engine.inputNode.removeTap(onBus:0)
            engine.reset()
            attached = false
        }
        feed?.finish()
        feed = nil
    }
    func finish(_ failed:@escaping (String) -> Void) {
        guard let analyzer, closing == nil else { return }
        closeInput()
        closing = Task { @MainActor [weak self] in
            do { try await analyzer.finalizeAndFinishThroughEndOfInput() }
            catch { if self?.cancelled == false { failed(error.localizedDescription) } }
        }
    }
    func cancel() {
        cancelled = true
        closeInput()
        flush?.cancel(); flush = nil
        endpoint?.cancel(); endpoint = nil
        reader?.cancel()
        closing?.cancel()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }
}
#endif
