import AVFoundation
import Speech
import AudioToolbox

// Hardware with discrete channels may have no defined downmix to mono.
// Preserve the mic channel measured by the input meter on these devices.
struct MicChannels {
    private let mono: AVAudioFormat?
    init(_ format: AVAudioFormat) {
        let discrete = format.channelLayout?.layoutTag == (kAudioChannelLayoutTag_DiscreteInOrder | format.channelCount)
        if format.channelCount > 1, discrete || format.channelLayout == nil,
           format.commonFormat == .pcmFormatFloat32, !format.isInterleaved {
            mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1)
        } else {
            mono = nil
        }
    }
    func prepare(_ input: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        guard let mono, input.frameLength > 0, let source = input.floatChannelData?[0],
              let result = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: input.frameLength),
              let dest = result.floatChannelData?[0] else { return input }
        result.frameLength = input.frameLength
        dest.update(from: source, count: Int(input.frameLength))
        return result
    }
    static func map(_ converter: AVAudioConverter) {
        let input = converter.inputFormat
        let discrete = input.channelLayout?.layoutTag == (kAudioChannelLayoutTag_DiscreteInOrder | input.channelCount)
        if converter.outputFormat.channelCount == 1, input.channelCount > 1, discrete || input.channelLayout == nil {
            converter.channelMap = [0]
        }
    }
}
import Foundation

extension TurnMeter {
    func observe(_ buffer:AVAudioPCMBuffer) {
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        var sum: Double = 0
        if let samples = buffer.floatChannelData?[0] {
            for index in 0..<count {
                let value = Double(samples[index])
                sum += value * value
            }
        } else if let samples = buffer.int16ChannelData?[0] {
            for index in 0..<count {
                let value = Double(samples[index]) / 32768
                sum += value * value
            }
        } else { return }
        sample(rms:(sum/Double(count)).squareRoot(),at:ProcessInfo.processInfo.systemUptime)
    }
}

// Keep the audio render callback outside the main actor. It only forwards PCM buffers.
private func connectMicrophone(_ input: AVAudioInputNode, format: AVAudioFormat, meter:TurnMeter,
                               request: SFSpeechAudioBufferRecognitionRequest) {
    let channels = MicChannels(format)
    input.installTap(onBus:0,bufferSize:1024,format:format) { buffer,_ in
        let samples = channels.prepare(buffer)
        meter.observe(samples)
        request.append(samples)
    }
}

struct IncompleteSpeech: LocalizedError {
    var errorDescription:String? { "No final transcript received. Please repeat." }
}

struct InputStall: LocalizedError {
    var errorDescription: String? { "Microphone stream stalled. Check Sound → Input or try Direct live." }
}

struct Silence: LocalizedError {
    var errorDescription: String? { "No speech detected. Check your input device and try again." }
}

@MainActor final class VoiceInput {
    static func requestMicrophone() async throws {
        if AVCaptureDevice.authorizationStatus(for:.audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for:.audio)
        }
        guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else {
            throw Issue("Microphone · " + microphoneStatus + ". Check Voxa in Privacy & Security → Microphone.")
        }
    }
    static func requestPermissions() async throws {
        try await requestMicrophone()
        try Task.checkCancellation()
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void,Never>) in
                SFSpeechRecognizer.requestAuthorization { _ in continuation.resume() }
            }
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            throw Issue("Enable Voxa in Privacy & Security → Speech Recognition.")
        }
    }
    private(set) var streaming = false
    private var modernFinish: (() -> Void)?
    private var modernCancel: (() -> Void)?
    private var setup: Task<Void,Never>?
    private var audio: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var generation = UUID()
    private var meter = TurnMeter()
    var inputStatus: String { meter.inputStatus(at: ProcessInfo.processInfo.systemUptime) }
    private var pause: Task<Void,Never>?
    private var inputWatch: Task<Void,Never>?
    private var limit: Task<Void,Never>?
    private var last = ""
    private var ending = false
    private var completion: ((Result<String,Error>) -> Void)?

    func start(locale: String, useLocal: Bool, whisper: Bool = false, allowServer: Bool, systemChoice: Bool = false, echo: Bool, hints:[String], longPauses:Bool, liveTurn:((String)->Void)?, partial: @escaping (String) -> Void,
               ready: @escaping (Bool) -> Void, done: @escaping (Result<String,Error>) -> Void) {
        cancel()
        #if VOXA_SMOKE
        Smoke.simulate(ready: ready, partial: partial, done: done)
        return
        #endif
        meter = TurnMeter()
        let ticket = generation
        completion = done
        setup = Task { @MainActor [self] in
            if whisper, let liveTurn {
                do {
                    try await VoiceInput.requestMicrophone()
                    try Task.checkCancellation()
                    guard generation == ticket else { return }
                    let recognizer = Whisper()
                    modernCancel = { recognizer.cancel() }
                    try recognizer.start(meter:meter,longPauses:longPauses,echo:echo,result:{ [weak self] words in
                        guard self?.generation == ticket else { return }
                        partial(words)
                        liveTurn(words)
                    },failure:{ [weak self] message in
                        if self?.generation == ticket { self?.fail(message) }
                    })
                    streaming = true
                    monitorInput(ticket)
                    ready(true)
                    return
                } catch {
                    guard generation == ticket, !Task.isCancelled else { return }
                    modernCancel?()
                    modernCancel = nil
                }
            }
            if useLocal {
                #if compiler(>=6.2)
                if #available(macOS 26.0, *) {
                    do {
                        try await VoiceInput.requestMicrophone()
                        try Task.checkCancellation()
                        guard generation == ticket else { return }
                        let local = LocalSpeech()
                        let failure: (String)->Void = { [weak self] message in
                            guard let self, self.generation == ticket else { return }
                            self.fail("Local speech · " + message)
                        }
                        modernCancel = { local.cancel() }
                        try await local.begin(locale,meter:meter,echo:echo,hints:hints,longPauses:longPauses,liveTurn:liveTurn,update:{ [weak self] words in
                            guard let self, self.generation == ticket else { return }
                            if liveTurn != nil { partial(words) } else { self.receive(words,partial) }
                        },ended:{ [weak self] in
                            guard let self, self.generation == ticket else { return }
                            self.complete()
                        },failed:failure)
                        guard generation == ticket else { return }
                        modernFinish = { local.finish(failure) }
                        streaming = liveTurn != nil
                        monitorInput(ticket)
                        ready(true)
                        if liveTurn == nil { startLimit() }
                    } catch { if generation == ticket { fail(error.localizedDescription) } }
                    return
                }
                #endif
                fail("This version needs macOS 26 and a recent development kit for local speech.")
                return
            }
            do { try await VoiceInput.requestPermissions() }
            catch {
                if ticket == generation { fail(error.localizedDescription) }
                return
            }
            guard ticket == generation else { return }
            guard let speech = SFSpeechRecognizer(locale:Locale(identifier:locale)) else {
                fail("Speech is unavailable for this language. Choose another language in Settings."); return
            }
            let local = speech.supportsOnDeviceRecognition && !systemChoice
            guard local || allowServer || systemChoice else {
                fail("On-device recognition unavailable. Try English (US) or enable Apple online speech for your mode in Settings."); return
            }
            guard speech.isAvailable else { fail("Speech recognition is unavailable. Check Dictation settings or try again."); return }
            recognizer = speech
            let stream = SFSpeechAudioBufferRecognitionRequest()
            stream.requiresOnDeviceRecognition = local
            stream.shouldReportPartialResults = true
            stream.taskHint = .dictation
            stream.contextualStrings = hints
            let engine = AVAudioEngine()
            if echo {
                do { try configureLiveAudio(engine) }
                catch { fail(error.localizedDescription); return }
            }
            let input = engine.inputNode
            let format = input.outputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else { fail("Choose a microphone in System Settings → Sound → Input."); return }
            audio = engine
            request = stream
            connectMicrophone(input,format:format,meter:meter,request:stream)
            recognition = speech.recognitionTask(with:stream) { [weak self] result,error in
                let words = result?.bestTranscription.formattedString
                let final = result?.isFinal == true
                let issue = error.map { "\(($0 as NSError).domain) \(($0 as NSError).code) · \($0.localizedDescription)" }
                let silent = (error as NSError?)?.code == 1110
                Task { @MainActor [weak self] in
                    guard let self, self.generation == ticket else { return }
                    if let words { self.receive(words,partial) }
                    if final || (silent && self.last.isEmpty) { self.complete() }
                    else if let issue { self.fail("Recognition stopped. " + issue) }
                }
            }
            do {
                engine.prepare()
                try engine.start()
                monitorInput(ticket)
                ready(local)
                startLimit()
            } catch { fail("Cannot start microphone. " + error.localizedDescription) }
        }
    }
    private func receive(_ words:String, _ partial:(String)->Void) {
        guard words != last else { return }
        last = words
        partial(words)
        guard !ending else { return }
        pause?.cancel()
        let changed = ProcessInfo.processInfo.systemUptime
        let activity = meter
        pause = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for:.milliseconds(100))
                if Task.isCancelled { return }
                let now = ProcessInfo.processInfo.systemUptime
                if !activity.waiting(at:now,sinceChange:now-changed) { self?.finish(); return }
            }
        }
    }
    private func monitorInput(_ ticket: UUID) {
        inputWatch = Task { @MainActor [weak self] in
            var missed = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard let self, self.generation == ticket, !self.ending else { return }
                missed = self.inputStatus == "No input" ? missed + 1 : 0
                if missed >= 6 {
                    let callback = self.completion
                    self.cancel()
                    callback?(.failure(InputStall()))
                    return
                }
            }
        }
    }
    private func startLimit() {
        limit = Task { @MainActor [weak self] in
            try? await Task.sleep(for:.seconds(30))
            if !Task.isCancelled { self?.finish() }
        }
    }
    private func stopAudio() {
        if let audio { audio.stop(); audio.inputNode.removeTap(onBus:0); audio.reset() }
        audio = nil
    }
    func finish() {
        guard request != nil || modernFinish != nil, !ending else { return }
        ending = true
        stopAudio()
        request?.endAudio()
        modernFinish?()
        pause?.cancel()
        limit?.cancel()
        limit = Task { @MainActor [weak self] in
            if self?.modernFinish != nil {
                try? await Task.sleep(for:.seconds(8))
                if !Task.isCancelled { self?.fail("Local speech timed out. Please repeat the command.") }
                return
            }
            try? await Task.sleep(for:.seconds(2))
            guard !Task.isCancelled, let self else { return }
            if self.last.isEmpty { self.complete(); return }
            let callback = self.completion
            self.cancel()
            callback?(.failure(IncompleteSpeech()))
        }
    }
    private func complete() {
        guard !last.isEmpty else {
            let callback = completion
            cancel()
            callback?(.failure(Silence()))
            return
        }
        let result = last
        let callback = completion
        cancel()
        callback?(.success(result))
    }
    private func fail(_ message: String) {
        let callback = completion
        cancel()
        callback?(.failure(Issue(message)))
    }
    func cancel() {
        inputWatch?.cancel()
        inputWatch = nil
        streaming = false
        generation = UUID()
        modernCancel?()
        modernCancel = nil
        modernFinish = nil
        setup?.cancel(); setup = nil
        pause?.cancel(); limit?.cancel()
        stopAudio()
        recognition?.cancel()
        recognition = nil; recognizer = nil; request = nil
        completion = nil; ending = false; last = ""
    }
}

// Keep only an aggregate. No PCM buffer leaves the callback or reaches recognition.
private final class InputProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var frames = 0
    private var signal = false
    func attach(_ node: AVAudioInputNode, format: AVAudioFormat) {
        node.installTap(onBus:0,bufferSize:1024,format:format) { [self] buffer,_ in
            var heard = false
            if let channel = buffer.floatChannelData?[0] {
                for i in 0..<Int(buffer.frameLength) where abs(channel[i]) > 0.001 {
                    heard = true
                    break
                }
            }
            lock.lock()
            frames += Int(buffer.frameLength)
            signal = signal || heard
            lock.unlock()
        }
    }
    func report() -> String {
        lock.lock()
        defer { lock.unlock() }
        if frames == 0 { return "Access granted, no input buffers. Check Sound → Input." }
        return signal ? "Microphone signal detected" : "Audio received but quiet. Check mute and input volume."
    }
}

extension VoiceInput {
    static var microphoneStatus: String {
        switch AVCaptureDevice.authorizationStatus(for:.audio) {
        case .authorized: return "Granted"
        case .notDetermined: return "Not requested"
        case .restricted: return "Restricted"
        case .denied: return "Denied"
        @unknown default: return "Unknown"
        }
    }
    static var speechStatus: String {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return "Granted"
        case .notDetermined: return "Not requested"
        case .restricted: return "Restricted"
        case .denied: return "Denied"
        @unknown default: return "Unknown"
        }
    }
    static func testInput() async throws -> String {
        try await requestMicrophone()
        try Task.checkCancellation()
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let format = node.outputFormat(forBus:0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw Issue("Microphone allowed but no input device. Check System Settings → Sound → Input.")
        }
        let probe = InputProbe()
        probe.attach(node,format:format)
        defer { engine.stop(); node.removeTap(onBus:0) }
        engine.prepare()
        try engine.start()
        try await Task.sleep(for:.seconds(3))
        return probe.report()
    }
}
