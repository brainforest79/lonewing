import SwiftUI
import SpriteKit

@main
struct LonewingApp: App {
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

    @State private var showLanding = true

    var body: some View {
        ZStack {
            SpriteView(scene: scene,
                       preferredFramesPerSecond: 120,
                       options: [.ignoresSiblingOrder])
                .ignoresSafeArea()

            if showLanding {
                LandingView(onPlay: {
                    scene.leaveLanding()
                    withAnimation(.easeOut(duration: 0.25)) { showLanding = false }
                }, onSettings: {
                    // Hide the landing screen so touches reach the scene's settings screen.
                    showLanding = false
                    scene.onSettingsClosed = { showLanding = true }
                    scene.openSettings()
                }, onModes: {
                    // Same as settings: hide the landing screen so touches reach the scene's modes screen.
                    showLanding = false
                    scene.onModesClosed = { showLanding = true }
                    scene.openModes()
                }, onScores: {
                    showLanding = false
                    scene.onScoresClosed = { showLanding = true }
                    scene.openScores()
                }, onAbout: {
                    showLanding = false
                    scene.onAboutClosed = { showLanding = true }
                    scene.openAbout()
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
