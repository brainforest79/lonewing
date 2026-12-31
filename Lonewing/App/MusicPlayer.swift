import AVFoundation
import UIKit

/// Plays the lobby music on the landing screen and the game music during play, each in an endless loop.
final class MusicPlayer: NSObject {

    static let shared = MusicPlayer()

    private enum Track: String {
        case lobby = "LobbyMusic", game = "GameMusic"

        var fileExtension: String { self == .lobby ? "mp3" : "m4a" }
    }

    // Volume for each part of the game (0.0 to 1.0).
    private let lobbyVolume: Float = 0.6
    private let menuVolume: Float = 0.35
    private let gameVolume: Float = 0.8
    private let crashVolume: Float = 0.15

    /// Length of the crossfade between the lobby and game tracks, in seconds.
    private let crossfadeDuration: TimeInterval = 1.8

    private let thrusterVolume: Float = 0.5

    /// The sounds of the scenes, with their volumes (0.0 to 1.0). Change the volumes here. (The level of the music
    /// meanwhile, and all the times, are in `DebrisPassage`, `PlanetPassage` and `BlackHolePassage`.)
    let debrisRumble = SceneSound(file: "spaceDebris", volume: 0.8)
    let planetSound = SceneSound(file: "livingPlanet", volume: 1)
    let blackHoleSound = SceneSound(file: "blackHole", volume: 1)
    /// The whole game track, but dull and far away, with the same length: it plays at the same place as the game track.
    let farMusic = SceneSound(file: "blackHoleMusic", volume: 0.8, setting: .music)
    private var sceneSounds: [SceneSound] { [debrisRumble, planetSound, blackHoleSound, farMusic] }

    // Engine sound that loops while a run is in progress. It uses AVAudioEngine instead of
    // AVAudioPlayer: the buffer loops without a gap, and the pitch changes smoothly (changing
    // AVAudioPlayer.rate every frame causes clicks).
    private let thrusterEngine = AVAudioEngine()
    private let thrusterNode = AVAudioPlayerNode()
    private let thrusterPitch = AVAudioUnitVarispeed()
    private var thrusterBuffer: AVAudioPCMBuffer?
    private var thrustersWanted = false
    /// True while the game's pause screen is up: coming back to the app must not start the music or the thrusters.
    private var heldPaused = false
    private var thrusterRate: Float = 1
    private var thrusterLevel: Float = 1

    private var engineLevel: Float = 1
    private var engineRate: Float = 1
    /// The part of its normal volume that the game music has now: below 1 while a scene with a sound passes.
    private var musicShare: Float = 1

    private var players: [Track: AVAudioPlayer] = [:]
    private var current: Track = .lobby
    private var currentVolume: Float = 0.6

    private override init() {
        super.init()
        // .ambient obeys the silent switch and does not stop music from other apps.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)

        for track in [Track.lobby, .game] {
            guard let url = Bundle.main.url(forResource: track.rawValue, withExtension: track.fileExtension) else {
                print("MusicPlayer: \(track.rawValue).\(track.fileExtension) is not in the app bundle")
                continue
            }
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.numberOfLoops = -1
                player.volume = 0
                player.prepareToPlay()
                players[track] = player
            } catch {
                print("MusicPlayer: cannot open \(track.rawValue): \(error)")
            }
        }

        setUpThrusters()

        // Start again after a phone call or when the player comes back to the app.
        NotificationCenter.default.addObserver(self, selector: #selector(resume),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pause),
                                               name: UIApplication.willResignActiveNotification, object: nil)
    }

    // Lobby <-> game switches swap tracks, so they get a longer crossfade.
    // Each of these also ends the lower music of a scene.
    func lobby() { musicShare = 1; play(.lobby, volume: lobbyVolume, duration: crossfadeDuration) }
    func menu(fade: TimeInterval? = nil) { musicShare = 1; play(.game, volume: menuVolume, duration: fade ?? crossfadeDuration) }
    func game() { musicShare = 1; play(.game, volume: gameVolume, duration: 0.3) }
    func crash() { musicShare = 1; play(.game, volume: crashVolume, duration: 0.1) }

    /// Position in the game track that the player hears now, in seconds: the player's
    /// currentTime minus the output latency. `nil` when the game track is not playing.
    var gameTrackTime: TimeInterval? {
        guard let player = players[.game], player.isPlaying else { return nil }
        var time = player.currentTime - AVAudioSession.sharedInstance().outputLatency
        if time < 0 { time += player.duration }
        return time
    }

    /// Moves the game track by a small step (it never restarts), also across the loop point. The volume goes down
    /// for a moment around the jump, so there is no click.
    func shiftGameTrack(by delta: TimeInterval) {
        guard let player = players[.game], player.isPlaying, delta.isFinite else { return }
        let wanted = current == .game ? currentVolume : player.volume
        player.setVolume(0, fadeDuration: 0.03)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self, weak player] in
            guard let self, let player, player.isPlaying else { return }
            let duration = player.duration
            var time = (player.currentTime + delta).truncatingRemainder(dividingBy: duration)
            if time < 0 { time += duration }
            player.currentTime = time
            player.setVolume(self.current == .game ? self.currentVolume * self.musicShare : wanted, fadeDuration: 0.08)
        }
    }

    /// Length of the game track in seconds (176.8 if the file is missing).
    var gameTrackDuration: TimeInterval { players[.game]?.duration ?? 176.8 }

    private func setUpThrusters() {
        guard let url = Bundle.main.url(forResource: "ThrustersSound", withExtension: "mp3") else {
            print("MusicPlayer: ThrustersSound.mp3 is not in the app bundle")
            return
        }
        do {
            // Decode the whole sound into memory so it can loop seamlessly.
            let file = try AVAudioFile(forReading: url)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                frameCapacity: AVAudioFrameCount(file.length)) else { return }
            try file.read(into: buffer)
            thrusterBuffer = buffer

            thrusterEngine.attach(thrusterNode)
            thrusterEngine.attach(thrusterPitch)
            thrusterEngine.connect(thrusterNode, to: thrusterPitch, format: buffer.format)
            thrusterEngine.connect(thrusterPitch, to: thrusterEngine.mainMixerNode, format: buffer.format)
            thrusterNode.volume = thrusterVolume
            thrusterEngine.prepare()
        } catch {
            print("MusicPlayer: cannot open ThrustersSound: \(error)")
        }
    }

    /// Starts the looping thruster sound (respects the "SOUND EFFECTS" setting).
    func startThrusters() {
        thrustersWanted = true
        guard Setting.soundEffects.isOn, let buffer = thrusterBuffer, !thrusterNode.isPlaying else { return }
        do {
            if !thrusterEngine.isRunning { try thrusterEngine.start() }
        } catch {
            print("MusicPlayer: cannot start thruster engine: \(error)")
            return
        }
        thrusterRate = 1
        thrusterLevel = 1
        setEngine(level: 1, rate: 1)
        thrusterPitch.rate = 1
        thrusterNode.volume = thrusterVolume
        thrusterNode.scheduleBuffer(buffer, at: nil, options: .loops)
        thrusterNode.play()
    }

    /// Shifts the thruster pitch and loudness with the ship's vertical speed.
    /// `intensity` runs from -1 (full speed down) to 1 (full speed up).
    func updateThrusters(intensity: Float) {
        guard thrusterNode.isPlaying else { return }
        let value = max(-1, min(1, intensity))
        // Ease toward the target so the sound never jumps between frames.
        let targetRate = (1 + value * 0.2) * engineRate
        let targetLevel = (1 + abs(value) * 0.3) * engineLevel
        thrusterRate += (targetRate - thrusterRate) * 0.15
        thrusterLevel += (targetLevel - thrusterLevel) * 0.15
        thrusterPitch.rate = thrusterRate
        thrusterNode.volume = thrusterVolume * thrusterLevel
    }

    func stopThrusters() {
        thrustersWanted = false
        silenceThrusters()
    }

    private func silenceThrusters() {
        thrusterNode.stop()
        thrusterEngine.pause()
    }

    // MARK: Sounds of the scenes

    /// Fades the sounds of the scenes out. The next run opens them again.
    func stopSceneSounds() {
        sceneSounds.forEach { $0.stop() }
    }

    /// Called every frame of a run that has a scene with a sound: the part of its normal volume that the game music
    /// gets. The music itself runs on.
    func lowerMusic(to share: Float) {
        guard share != musicShare else { return }
        // Normally very small steps. A large one (the sound started late) gets a soft fade.
        let fade = abs(share - musicShare) > 0.1 ? SceneSound.fade : 0.05
        musicShare = share
        guard current == .game, Setting.music.isOn else { return }
        players[.game]?.setVolume(currentVolume * share, fadeDuration: fade)
    }

    /// Makes the thrusters quieter and lower (1 = normal). `updateThrusters` uses the values.
    func setEngine(level: Float, rate: Float) {
        engineLevel = level
        engineRate = rate
    }

    /// Call after the "SOUND EFFECTS" setting changed.
    func soundEffectsChanged() {
        if !Setting.soundEffects.isOn { stopSceneSounds() }
        if Setting.soundEffects.isOn, thrustersWanted { startThrusters() } else { silenceThrusters() }
    }

    /// Call after the "BG MUSIC" setting changed.
    func settingsChanged() {
        if Setting.music.isOn {
            play(current, volume: currentVolume, duration: 0.6)
        } else {
            players.values.forEach { $0.pause() }
        }
    }

    private func play(_ track: Track, volume: Float, duration: TimeInterval) {
        current = track
        currentVolume = volume
        guard Setting.music.isOn else { return }

        // Fade out whichever track is not wanted, then fade the wanted one in.
        for (other, player) in players where other != track && player.isPlaying {
            player.setVolume(0, fadeDuration: duration)
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
                if self?.current != other { player.pause() }
            }
        }
        guard let player = players[track] else { return }
        if !player.isPlaying { player.play() }
        player.setVolume(track == .game ? volume * musicShare : volume, fadeDuration: duration)
    }

    /// Pauses the music and the thrusters (the game's pause screen).
    func pauseAll() {
        heldPaused = true
        pause()
    }

    /// Continues the music and the thrusters after the pause screen.
    func resumeAll() {
        heldPaused = false
        resume()
    }

    /// The pause screen ended without RESUME (the game was reset): only the music continues. The caller
    /// decides what happens to the thrusters.
    func releasePause() {
        heldPaused = false
        guard Setting.music.isOn, let player = players[current], !player.isPlaying else { return }
        player.play()
    }

    @objc private func resume() {
        guard !heldPaused else { return }   // the pause screen is up: it continues after RESUME
        if thrustersWanted { startThrusters() }
        guard Setting.music.isOn, let player = players[current], !player.isPlaying else { return }
        player.play()
    }

    @objc private func pause() {
        players.values.forEach { $0.pause() }
        sceneSounds.forEach { $0.pause() }   // `follow` continues them
        silenceThrusters()
    }
}

/// A sound that belongs to one scene of the background and follows its picture (space debris, living planet, black hole).
final class SceneSound {
    static let fade: TimeInterval = 0.6   // the fade after a crash, a finish or a reset

    private let file: String
    private let volume: Float
    private let setting: Setting               // the setting that turns it off
    private var player: AVAudioPlayer?         // only in a run that has the scene
    private var retry: TimeInterval = 0        // after a failed start: not again before this position
    private(set) var hasStarted = false

    init(file: String, volume: Float, setting: Setting = .soundEffects) {
        self.file = file
        self.volume = volume
        self.setting = setting
    }

    /// Opens the sound for a new run, away from the main thread, so no frame is lost. Without the file it stays silent.
    func prepare() {
        stop()
        guard setting.isOn else { return }
        guard let url = Bundle.main.url(forResource: file, withExtension: "mp3") else {
            print("MusicPlayer: \(file).mp3 is not in the app bundle")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.volume = volume
                player.prepareToPlay()
                DispatchQueue.main.async { self.player = player }
            } catch {
                print("MusicPlayer: cannot open \(self.file): \(error)")
            }
        }
    }

    /// Called every frame of a run with the place in the sound that belongs to the picture (below 0: not yet). Starts
    /// the sound there, or continues it there after a pause; does nothing while it plays.
    func follow(at position: TimeInterval) {
        // Not in the last half second: the sound can end a little before the picture.
        guard let player, !player.isPlaying, position >= retry, position < player.duration - 0.5,
              setting.isOn else { return }
        if abs(player.currentTime - position) > 0.05 { player.currentTime = position }
        if player.play() { hasStarted = true } else { retry = position + 1 }
    }

    /// The part of its normal volume that the sound has (1 = normal).
    func setLevel(_ level: Float) { player?.volume = volume * level }

    func pause() { player?.pause() }

    /// Fades the sound out. The next run gets a new player.
    func stop() {
        retry = 0
        hasStarted = false
        guard let player else { return }
        self.player = nil
        guard player.isPlaying else { return }
        player.setVolume(0, fadeDuration: Self.fade)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fade) { player.stop() }
    }
}
