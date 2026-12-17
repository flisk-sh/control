// Hears the person. Apple's on-device recognizer only: if the language is not downloaded we say so, we never
// fall back to Apple's servers. Audio stays in memory and is never written to disk.
import AVFoundation
import Speech
import TalkCore

/// Turns whatever the microphone gives (and gives later, after a device change) into 16 kHz mono for the recognizer.
private final class Feeder: @unchecked Sendable {
  private let request: SFSpeechAudioBufferRecognitionRequest
  private let target = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
  private let lock = NSLock()
  private var converter: AVAudioConverter?
  init(_ r: SFSpeechAudioBufferRecognitionRequest) { request = r }

  func setInput(_ f: AVAudioFormat) { lock.lock(); converter = AVAudioConverter(from: f, to: target); lock.unlock() }

  func feed(_ buf: AVAudioPCMBuffer) {
    lock.lock(); let c = converter; lock.unlock()
    guard let c, c.inputFormat == buf.format else { return }
    let cap = AVAudioFrameCount(Double(buf.frameLength) * 16_000 / buf.format.sampleRate) + 32
    guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
    var given = false
    var err: NSError?
    c.convert(to: out, error: &err) { _, status in
      if given { status.pointee = .noDataNow; return nil }
      given = true; status.pointee = .haveData; return buf
    }
    if err == nil, out.frameLength > 0 { request.append(out) }
  }
}

@MainActor
public final class Listener {
  private let locale: Locale
  private var engine: AVAudioEngine?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var feeder: Feeder?
  private var observer: NSObjectProtocol?
  private var generation = 0
  private var turn: Turn?
  private var onPartial: (@MainActor (String) -> Void)?, onDeaf: (@MainActor (Deaf) -> Void)?

  public init(locale: Locale) { self.locale = locale }

  public func start(onPartial: @escaping @MainActor (String) -> Void, onTurn: @escaping @MainActor (String) -> Void, onDeaf: @escaping @MainActor (Deaf) -> Void) throws {
    cancel()                                    // a second start() begins again cleanly
    guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
      throw TalkError("Speech recognition is off. Turn it on in System Settings > Privacy & Security > Speech Recognition.")
    }
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
      throw TalkError("The microphone is off. Turn it on in System Settings > Privacy & Security > Microphone.")
    }
    let language = locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    guard let recognizer = SFSpeechRecognizer(locale: locale) else { throw TalkError("I cannot hear \(language) yet.") }
    guard recognizer.supportsOnDeviceRecognition else {
      throw TalkError("\(language) is not on this Mac yet. Add it in System Settings > Keyboard > Dictation and wait for the download. I never send your voice to Apple.")
    }
    guard recognizer.isAvailable else { throw TalkError("Speech recognition is not ready. Try again in a moment.") }

    let req = SFSpeechAudioBufferRecognitionRequest()
    req.requiresOnDeviceRecognition = true      // always
    req.shouldReportPartialResults = true
    req.taskHint = .dictation
    req.addsPunctuation = true
    let feeder = Feeder(req)

    let engine = AVAudioEngine()
    let format = engine.inputNode.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw TalkError("I cannot find a microphone.") }
    feeder.setInput(format)
    Self.installTap(engine, format, feeder)
    engine.prepare()
    do { try engine.start() } catch {
      engine.inputNode.removeTap(onBus: 0)
      throw TalkError("I could not start the microphone.")
    }

    generation += 1
    let gen = generation
    self.onPartial = onPartial; self.onDeaf = onDeaf
    turn = Turn(done: { [weak self] t in self?.cancel(); onTurn(t) }, quiet: { [weak self] in self?.cancel(); onDeaf(.quiet) })
    self.engine = engine; request = req; self.feeder = feeder
    task = Self.makeTask(recognizer, req) { [weak self] t, final, deaf in
      Task { @MainActor in self?.heard(gen, t, final, deaf) }
    }
    // The microphone or its format changed (headphones, another device): carry on with the new format.
    observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.reconfigure(gen) }
    }
  }

  /// Stops listening and drops what was heard.
  public func cancel() { halt(); teardown() }

  // MARK: inside

  private func heard(_ gen: Int, _ t: String?, _ final: Bool, _ deaf: Deaf?) {
    guard gen == generation else { return }
    if let t { onPartial?(t); turn?.heard(t) }
    if let deaf, deaf != .quiet { let f = onDeaf; cancel(); f?(deaf) } else if final { turn?.finish() }
  }

  private func halt() {
    if let o = observer { NotificationCenter.default.removeObserver(o); observer = nil }
    engine?.stop()
    engine?.inputNode.removeTap(onBus: 0)
  }

  private func teardown() {
    generation += 1                             // late results from the old task are ignored
    task?.cancel(); task = nil
    turn?.end(); turn = nil
    request = nil; engine = nil; feeder = nil; onPartial = nil; onDeaf = nil
  }

  private func reconfigure(_ gen: Int) {
    guard gen == generation, let engine, let feeder else { return }
    engine.inputNode.removeTap(onBus: 0)
    let f = engine.inputNode.outputFormat(forBus: 0)
    guard f.sampleRate > 0, f.channelCount > 0 else { return }   // device gone: wait for the next change
    feeder.setInput(f)
    Self.installTap(engine, f, feeder)
    if !engine.isRunning { engine.prepare(); try? engine.start() }
  }

  // Built outside the main actor on purpose: these closures run on audio and recognizer threads.
  private nonisolated static func installTap(_ engine: AVAudioEngine, _ f: AVAudioFormat, _ feeder: Feeder) {
    engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: f) { buf, _ in feeder.feed(buf) }
  }
  private nonisolated static func makeTask(_ r: SFSpeechRecognizer, _ req: SFSpeechAudioBufferRecognitionRequest,
                                           _ out: @escaping @Sendable (String?, Bool, Deaf?) -> Void) -> SFSpeechRecognitionTask {
    r.recognitionTask(with: req) { result, error in
      if let result { out(result.bestTranscription.formattedString, result.isFinal, nil) }
      else if let error { out(nil, true, Deaf.why(error as NSError)) }
    }
  }
}
