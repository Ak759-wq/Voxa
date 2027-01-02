import AppKit
import AVFoundation
import AudioToolbox

// Only the test binary replaces the microphone with final transcripts.
// The real SwiftUI panel, live coordinator and macOS launcher run normally.
@MainActor enum Smoke {
    static var started = false
    static var turn = 0
    static var interruptions = 0
    static let commands = ["Open Calculator", "Open TextEdit"]

    static func simulate(ready: (Bool) -> Void, partial: @escaping (String) -> Void,
                         done: @escaping (Result<String,Error>) -> Void) {
        ready(true)
        if turn == 1 && interruptions < 2 {
            interruptions += 1
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                done(.failure(InputStall()))
            }
            return
        }
        guard turn < commands.count else { return }
        let command = commands[turn]
        turn += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            partial(command)
            done(.success(command))
        }
    }

    static func run(_ session: Session) {
        guard !started else { return }
        started = true
        let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 4)!
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channelLayout: layout)
        let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048)!
        input.frameLength = 2048
        for c in 0..<4 {
            for i in 0..<2048 {
                input.floatChannelData![c][i] = c == 0 ? Float(sin(Double(i) * 0.1)) * 0.2 : 0
            }
        }
        let mono = MicChannels(format).prepare(input)
        precondition(mono.format.channelCount == 1 && mono.floatChannelData![0][10] > 0.1)
        let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false)!
        let converter = AVAudioConverter(from: format, to: output)!
        MicChannels.map(converter)
        let pcm = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 800)!
        var used = false
        var error: NSError?
        let status = converter.convert(to: pcm, error: &error) { _, flag in
            if used { flag.pointee = .noDataNow; return nil }
            used = true
            flag.pointee = .haveData
            return input
        }
        precondition(status != .error && pcm.frameLength > 0)
        let meter = TurnMeter()
        meter.observe(pcm)
        precondition(meter.inputStatus(at:ProcessInfo.processInfo.systemUptime) == "Sound")
        print("Four-channel PCM retained sound in both speech paths")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if let file = ProcessInfo.processInfo.environment["VOXA_AUDIO_TEST"] {
                do {
                    precondition(Whisper.available)
                    let audio = try AVAudioFile(forReading:URL(fileURLWithPath:file),commonFormat:.pcmFormatInt16,interleaved:false)
                    let samples = AVAudioPCMBuffer(pcmFormat:audio.processingFormat,frameCapacity:AVAudioFrameCount(audio.length))!
                    try audio.read(into:samples)
                    let words = try await Whisper().transcribe(Array(UnsafeBufferPointer(start:samples.int16ChannelData![0],count:Int(samples.frameLength))))
                    print("Bundled Whisper heard",words)
                    guard words.localizedCaseInsensitiveContains("calculator") else { exit(1) }
                } catch { print(error); exit(1) }
            }
            @MainActor func preview(_ name:String) {
                guard let path = ProcessInfo.processInfo.environment["VOXA_PREVIEW"],
                      let view = session.mainWindow?.contentView,
                      let image = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { return }
                view.cacheDisplay(in:view.bounds,to:image)
                try? image.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path).appendingPathComponent(name + ".png"))
            }
            preview("Home")
            Panel(session: session).startLive()
            var lastStatus = ""
            for _ in 0..<250 {
                try? await Task.sleep(for: .milliseconds(100))
                if lastStatus != session.status {
                    lastStatus = session.status
                    print(lastStatus)
                }
                if session.history.filter({ $0.hasPrefix("Verified · ") }).count >= 2,
                   session.live, session.listening, !session.busy {
                    preview("Live")
                    precondition(interruptions == 2)
                    print("Recovered twice between commands")
                    print("Both native launches verified and listening resumed")
                    exit(0)
                }
            }
            print("Smoke failed at turn", turn, session.phase, session.status, session.history)
            exit(1)
        }
    }
}
