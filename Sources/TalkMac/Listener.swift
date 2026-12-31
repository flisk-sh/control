// The microphone. Its sound goes to Hearer (TalkCore), which finds the speech and asks Flisk for the words.
import AVFoundation
import TalkCore

/// Turns whatever the microphone gives (and gives later, after a device change) into 16 kHz mono.
private final class Feeder: @unchecked Sendable {
  private let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(Ears.rate), channels: 1, interleaved: true)!
  private let out: @Sendable ([Int16]) -> Void
  private let lock = NSLock()
  private var converter: AVAudioConverter?
  init(_ out: @escaping @Sendable ([Int16]) -> Void) { self.out = out }

  func setInput(_ f: AVAudioFormat) { lock.lock(); converter = AVAudioConverter(from: f, to: target); lock.unlock() }

  func feed(_ buf: AVAudioPCMBuffer) {
    lock.lock(); let c = converter; lock.unlock()
    guard let c, c.inputFormat == buf.format else { return }
    let cap = AVAudioFrameCount(Double(buf.frameLength) * target.sampleRate / buf.format.sampleRate) + 32
    guard let o = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
    var given = false
    var err: NSError?
    c.convert(to: o, error: &err) { _, status in
      if given { status.pointee = .noDataNow; return nil }
      given = true; status.pointee = .haveData; return buf
    }
    if err == nil, o.frameLength > 0, let p = o.int16ChannelData { out(Array(UnsafeBufferPointer(start: p[0], count: Int(o.frameLength)))) }
  }
}

@MainActor
public final class Listener {
  private var engine: AVAudioEngine?
  private var feeder: Feeder?
  private var observer: NSObjectProtocol?
  private var hearer: Hearer?

  public init() {}

  public func start(onPartial: @escaping @MainActor (String) -> Void, onTurn: @escaping @MainActor (String) -> Void, onDeaf: @escaping @MainActor (Deaf) -> Void) throws {
    cancel()                                    // a second start() begins again cleanly
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw TalkError("The microphone is off. Turn it on in System Settings > Privacy & Security > Microphone.") }
    let h = Hearer(ask: LocalVoice.words(), onPartial: onPartial,
                          onTurn: { [weak self] t in self?.cancel(); onTurn(t) }, onDeaf: { [weak self] d in self?.cancel(); onDeaf(d) })
    let feeder = Feeder { [weak h] s in DispatchQueue.main.async { MainActor.assumeIsolated { h?.take(s) } } }
    let engine = AVAudioEngine()
    let format = engine.inputNode.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw TalkError("I cannot find a working microphone.") }
    feeder.setInput(format)
    Self.installTap(engine, format, feeder)
    engine.prepare()
    do { try engine.start() } catch {
      engine.inputNode.removeTap(onBus: 0)
      throw TalkError("I cannot find a working microphone.")
    }
    self.engine = engine; self.feeder = feeder; hearer = h
    // The microphone or its format changed (headphones, another device): carry on with the new format.
    observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.reconfigure() }
    }
  }

  public var hasSpeech: Bool { hearer?.hasSpeech ?? false }
  /// Turns the microphone off and waits for the words of everything said so far.
  public func finish() { engine?.stop(); hearer?.finish() }

  /// Stops listening and drops what was heard.
  public func cancel() {
    if let o = observer { NotificationCenter.default.removeObserver(o); observer = nil }
    engine?.stop()
    engine?.inputNode.removeTap(onBus: 0)
    hearer?.end(); hearer = nil; engine = nil; feeder = nil
  }

  private func reconfigure() {
    guard let engine, let feeder else { return }
    engine.inputNode.removeTap(onBus: 0)
    let f = engine.inputNode.outputFormat(forBus: 0)
    guard f.sampleRate > 0, f.channelCount > 0 else { return }   // device gone: wait for the next change
    feeder.setInput(f)
    Self.installTap(engine, f, feeder)
    if !engine.isRunning { engine.prepare(); try? engine.start() }
  }

  // Built outside the main actor on purpose: this closure runs on an audio thread.
  private nonisolated static func installTap(_ engine: AVAudioEngine, _ f: AVAudioFormat, _ feeder: Feeder) {
    engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: f) { buf, _ in feeder.feed(buf) }
  }
}
