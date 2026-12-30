import MediaPlayer

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// The system's playback controls for a meeting's recording, method channel `agentconnect/playback`: the lock screen
/// and Control Center, a headset's buttons, the Mac's Now Playing. Dart plays the sound and says what to show; what a
/// person does there goes back to Dart. The Mac's target builds this same file.
final class Playback: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private var targets: [(MPRemoteCommand, Any)] = []

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    let channel = FlutterMethodChannel(name: "agentconnect/playback", binaryMessenger: messenger)
    registrar.addMethodCallDelegate(Playback(channel: channel), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "show":
      show(call.arguments as? [String: Any] ?? [:])
      result(nil)
    case "hide":
      hide()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func show(_ now: [String: Any]) {
    listen()
    let playing = now["playing"] as? Bool ?? false
    let speed = now["speed"] as? Double ?? 1
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: now["title"] as? String ?? "",
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(now["positionMs"] as? Int ?? 0) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
    ]
    if let length = now["lengthMs"] as? Int {
      info[MPMediaItemPropertyPlaybackDuration] = Double(length) / 1000
    }
    let center = MPNowPlayingInfoCenter.default()
    center.nowPlayingInfo = info
    #if os(macOS)
      center.playbackState = playing ? .playing : .paused
    #endif
  }

  private func hide() {
    for (command, target) in targets {
      command.removeTarget(target)
      command.isEnabled = false
    }
    targets = []
    let center = MPNowPlayingInfoCenter.default()
    center.nowPlayingInfo = nil
    #if os(macOS)
      center.playbackState = .stopped
    #endif
  }

  private func listen() {
    guard targets.isEmpty else { return }
    let center = MPRemoteCommandCenter.shared()
    add(center.playCommand) { ("play", nil) }
    add(center.pauseCommand) { ("pause", nil) }
    let toggle = center.togglePlayPauseCommand
    toggle.isEnabled = true
    targets.append(
      (
        toggle,
        toggle.addTarget { [weak self] _ in
          let rate = MPNowPlayingInfoCenter.default().nowPlayingInfo?[
            MPNowPlayingInfoPropertyPlaybackRate] as? Double
          self?.channel.invokeMethod((rate ?? 0) > 0 ? "pause" : "play", arguments: nil)
          return .success
        }
      ))
    center.skipBackwardCommand.preferredIntervals = [15]
    add(center.skipBackwardCommand) { ("skip", -15000) }
    center.skipForwardCommand.preferredIntervals = [15]
    add(center.skipForwardCommand) { ("skip", 15000) }
    let seek = center.changePlaybackPositionCommand
    seek.isEnabled = true
    targets.append(
      (
        seek,
        seek.addTarget { [weak self] event in
          guard let event = event as? MPChangePlaybackPositionCommandEvent else {
            return .commandFailed
          }
          self?.channel.invokeMethod("seek", arguments: Int(event.positionTime * 1000))
          return .success
        }
      ))
  }

  private func add(_ command: MPRemoteCommand, _ call: @escaping () -> (String, Int?)) {
    command.isEnabled = true
    let target = command.addTarget { [weak self] _ in
      let (method, argument) = call()
      self?.channel.invokeMethod(method, arguments: argument)
      return .success
    }
    targets.append((command, target))
  }
}
