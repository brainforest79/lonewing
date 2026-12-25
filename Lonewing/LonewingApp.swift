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
                }, onSeededRun: { mode, seed in
                    scene.leaveLanding(mode: mode, seed: seed)
                    withAnimation(.easeOut(duration: 0.25)) { showLanding = false }
                })
                .transition(.opacity)
            }
        }
        .onAppear {
            MusicPlayer.shared.lobby()
            scene.onReturnToLobby = {
                withAnimation(.easeIn(duration: 0.25)) { showLanding = true }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}
