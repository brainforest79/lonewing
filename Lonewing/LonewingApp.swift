import SwiftUI
import SpriteKit

@main
struct LonewingApp: App {
    init() {
        // Before the landing screen reads the levels: keep the levels that are open open.
        GameMode.migrateUnlocks()
        // The logbook is filled one time from the saved results, then the medals that they deserve.
        Logbook.shared.fillFromSavedResultsIfNeeded()
        // The medals that the saved results already deserve (no message).
        MedalStore.shared.awardFromSavedResults()
    }

    var body: some Scene {
        WindowGroup {
            GameContainerView()
        }
    }
}

struct GameContainerView: View {
    @State private var scene: GameScene = {
        let scene = GameScene(size: CGSize(width: 1, height: 1))
        scene.scaleMode = .resizeFill
        return scene
    }()

    /// The first screen (title + PLAY); PLAY opens the lobby.
    @State private var showSplash = true
    @State private var showLanding = false
    /// Versus: the state lives here, not in the scene. Nothing runs on the network until the page opens.
    @State private var versus = VersusSession()
    @State private var showVersus = false

    var body: some View {
        ZStack {
            SpriteView(scene: scene,
                       preferredFramesPerSecond: 120,
                       options: [.ignoresSiblingOrder])
                .ignoresSafeArea()

            if showSplash {
                SplashView(onPlay: {
                    withAnimation(.easeOut(duration: 0.25)) {
                        showSplash = false
                        showLanding = true
                    }
                }, onVersus: {
                    withAnimation(.easeOut(duration: 0.25)) { showVersus = true }
                })
                // The title screen stays in place but gives way to Versus (and to the race on the scene).
                .opacity(showVersus ? 0 : 1)
                .allowsHitTesting(!showVersus)
                .accessibilityHidden(showVersus)
                .transition(.opacity)
            }

            if showVersus {
                VersusView(session: versus, onClose: {
                    withAnimation(.easeOut(duration: 0.25)) { showVersus = false }
                })
                .transition(.opacity)
            }

            if showLanding {
                LandingView(onPlay: { mode in
                    scene.leaveLanding(mode: mode)
                    withAnimation(.easeOut(duration: 0.25)) { showLanding = false }
                }, onSettings: {
                    // Hide the landing screen so touches reach the scene's settings screen.
                    showLanding = false
                    scene.onSettingsClosed = { showLanding = true }
                    scene.openSettings()
                }, onScores: {
                    showLanding = false
                    scene.onScoresClosed = { showLanding = true }
                    scene.openScores()
                }, onAbout: {
                    showLanding = false
                    scene.onAboutClosed = { showLanding = true }
                    scene.openAbout()
                }, onBack: {
                    // Back to the first screen, where PLAY and VERSUS are.
                    withAnimation(.easeOut(duration: 0.25)) {
                        showLanding = false
                        showSplash = true
                    }
                }, onSeededRun: { mode, seed in
                    scene.leaveLanding(mode: mode, seed: seed)
                    withAnimation(.easeOut(duration: 0.25)) { showLanding = false }
                })
                .transition(.opacity)
            }
        }
        .onAppear {
            MusicPlayer.shared.lobby()
            // Versus: the session shows its race in the scene; the scene tells the session about the player's ship.
            versus.display = scene
            scene.raceReporter = versus
            scene.onReturnToLobby = {
                withAnimation(.easeIn(duration: 0.25)) { showLanding = true }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}
