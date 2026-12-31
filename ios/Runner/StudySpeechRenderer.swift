import AVFoundation
import Flutter

/// Renders each study utterance to a playable file for the media player.
final class StudySpeechRenderer {
  private var active: StudySpeechJob?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "render":
      guard active == nil else {
        result(FlutterError(code: "busy", message: "Speech rendering is busy", details: nil))
        return
      }
      guard let args = call.arguments as? [String: Any],
            let text = args["text"] as? String, !text.isEmpty,
            let language = args["language"] as? String,
            let voice = AVSpeechSynthesisVoice(language: language) else {
        result(FlutterError(code: "voice", message: "Speech voice unavailable", details: nil))
        return
      }
      let job = StudySpeechJob { [weak self] value in
        self?.active = nil
        result(value)
      }
      active = job
      job.start(text: text, voice: voice)
    case "cancel":
      active?.cancel()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

private final class StudySpeechJob {
  private let synthesizer = AVSpeechSynthesizer()
  private let lock = NSLock()
  private let url = FileManager.default.temporaryDirectory
    .appendingPathComponent("kotabi-study-\(UUID().uuidString).caf")
  private let completion: (Any?) -> Void
  private var file: AVAudioFile?
  private var finished = false
  private var wroteAudio = false

  init(completion: @escaping (Any?) -> Void) {
    self.completion = completion
  }

  func start(text: String, voice: AVSpeechSynthesisVoice) {
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    utterance.rate = 0.45
    synthesizer.write(utterance) { [weak self] buffer in
      self?.consume(buffer)
    }
  }

  private func consume(_ buffer: AVAudioBuffer) {
    lock.lock()
    defer { lock.unlock() }
    guard !finished else { return }
    guard let pcm = buffer as? AVAudioPCMBuffer else {
      finishLocked(error: "Unexpected speech buffer")
      return
    }
    if pcm.frameLength == 0 {
      finishLocked(error: wroteAudio ? nil : "No speech audio was produced")
      return
    }
    do {
      if file == nil {
        file = try AVAudioFile(
          forWriting: url,
          settings: pcm.format.settings,
          commonFormat: pcm.format.commonFormat,
          interleaved: pcm.format.isInterleaved
        )
      }
      try file?.write(from: pcm)
      wroteAudio = true
    } catch {
      finishLocked(error: error.localizedDescription)
    }
  }

  private func finishLocked(error: String?) {
    finished = true
    file = nil
    let value: Any
    if let error = error {
      try? FileManager.default.removeItem(at: url)
      value = FlutterError(code: "render", message: error, details: nil)
    } else {
      value = url.path
    }
    DispatchQueue.main.async { [completion] in completion(value) }
  }

  func cancel() {
    lock.lock()
    let shouldStop = !finished
    if shouldStop { finishLocked(error: "Speech rendering cancelled") }
    lock.unlock()
    if shouldStop { synthesizer.stopSpeaking(at: .immediate) }
  }
}
