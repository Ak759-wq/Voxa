import AVFoundation
import Foundation

// Keep capturing while an earlier utterance is being transcribed.
private final class Utterances: @unchecked Sendable {
    let stream: AsyncStream<[Int16]>
    private let sink: AsyncStream<[Int16]>.Continuation
    private var frames = [Int16]()
    private var quiet = 0
    private var voiced = 0
    private var overflow = false

    init() {
        (stream,sink) = AsyncStream.makeStream(bufferingPolicy:.bufferingNewest(2))
    }

    func attach(_ node:AVAudioInputNode, meter:TurnMeter, longPauses:Bool) throws {
        let source = node.outputFormat(forBus:0)
        guard source.channelCount > 0, source.sampleRate > 0,
              let target = AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:16000,channels:1,interleaved:false),
              let converter = AVAudioConverter(from:source,to:target) else { throw Issue("Select a microphone in Sound settings.") }
        MicChannels.map(converter)
        converter.primeMethod = .none
        node.installTap(onBus:0,bufferSize:1024,format:source) { [self] input,_ in
            let cap = AVAudioFrameCount(ceil(16000 * Double(input.frameLength) / source.sampleRate)) + 64
            guard let output = AVAudioPCMBuffer(pcmFormat:target,frameCapacity:cap) else { return }
            var used = false
            var error: NSError?
            let status = converter.convert(to:output,error:&error) { _,flag in
                if used { flag.pointee = .noDataNow; return nil }
                used = true
                flag.pointee = .haveData
                return input
            }
            guard status != .error, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return }
            meter.observe(output)
            let chunk = UnsafeBufferPointer(start:samples,count:Int(output.frameLength))
            let power = chunk.reduce(0.0) { $0 + Double($1)*Double($1) } / Double(chunk.count)
            if power > 180 * 180 {
                voiced += chunk.count
                quiet = 0
            } else { quiet += chunk.count }
            if !overflow { frames.append(contentsOf:chunk) }
            if voiced == 0 && frames.count > 4800 { frames.removeFirst(frames.count-4800) }
            if frames.count > 16_000 * 25 { overflow = true; frames.removeAll() }
            if quiet > (longPauses ? 15200 : 9600) && voiced > 0 {
                if !overflow && voiced >= 2400 { sink.yield(frames) }
                frames.removeAll(keepingCapacity:true)
                voiced = 0
                quiet = 0
                overflow = false
            }
        }
    }
    func close() { sink.finish() }
}

@MainActor final class Whisper {
    static var available: Bool {
        Bundle.main.url(forResource:"ggml-tiny.en",withExtension:"bin") != nil &&
        Bundle.main.url(forAuxiliaryExecutable:"whisper-cli") != nil
    }
    private let engine = AVAudioEngine()
    private let input = Utterances()
    private var worker: Task<Void,Never>?
    private var process: Process?
    private var attached = false

    func start(meter:TurnMeter, longPauses:Bool, echo:Bool, result:@escaping(String)->Void, failure:@escaping(String)->Void) throws {
        if echo { try configureLiveAudio(engine) }
        try input.attach(engine.inputNode,meter:meter,longPauses:longPauses)
        attached = true
        engine.prepare()
        try engine.start()
        worker = Task { [weak self, stream = input.stream] in
            for await samples in stream {
                guard let self, !Task.isCancelled else { return }
                do {
                    let words = try await self.transcribe(samples)
                    guard !Task.isCancelled else { return }
                    if !words.isEmpty && !words.hasPrefix("[") && !words.hasPrefix("(") { result(words) }
                } catch {
                    if !Task.isCancelled { failure(error.localizedDescription) }
                    return
                }
            }
        }
    }

    func transcribe(_ samples:[Int16]) async throws -> String {
        guard let binary = Bundle.main.url(forAuxiliaryExecutable:"whisper-cli"),
              let model = Bundle.main.url(forResource:"ggml-tiny.en",withExtension:"bin") else { throw Issue("Whisper unavailable. Select Apple Speech.") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:folder) }
        let wav = folder.appendingPathComponent("turn.wav")
        let bytes = UInt32(samples.count * 2)
        var data = Data("RIFF".utf8)
        func put<T: FixedWidthInteger>(_ number:T) {
            withUnsafeBytes(of:number.littleEndian) { data.append(contentsOf:$0) }
        }
        put(bytes+36)
        data.append(Data("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(16000))
        put(UInt32(32000)); put(UInt16(2)); put(UInt16(16))
        data.append(Data("data".utf8)); put(bytes)
        samples.withUnsafeBytes { data.append(contentsOf:$0) }
        try data.write(to:wav)
        let job = Process()
        job.executableURL = binary
        job.arguments = ["-m",model.path,"-f",wav.path,"-nt","-np","-t","4","-otxt","-of",folder.appendingPathComponent("result").path]
        job.standardOutput = FileHandle.nullDevice
        job.standardError = FileHandle.nullDevice
        try job.run()
        process = job
        defer { if job.isRunning { job.terminate() }; process = nil }
        for _ in 0..<300 {
            if !job.isRunning { break }
            try await Task.sleep(for:.milliseconds(50))
        }
        guard !job.isRunning, job.terminationStatus == 0 else { throw Issue("Whisper could not transcribe. Try Apple Speech.") }
        return try String(contentsOf:folder.appendingPathComponent("result.txt"),encoding:.utf8)
            .split(whereSeparator:{$0.isNewline}).joined(separator:" ").trimmingCharacters(in:.whitespacesAndNewlines)
    }

    func cancel() {
        worker?.cancel()
        if let process, process.isRunning { process.terminate() }
        engine.stop()
        if attached { engine.inputNode.removeTap(onBus:0); attached = false }
        input.close()
    }
}
