# Lonewing

An iOS game in Swift, SpriteKit and SwiftUI. The code is in `Lonewing/`.

## Folders

- `App/`: app start (`LonewingApp`), `Settings` and `MusicPlayer`.
- `Game/`: the game scene (`GameScene`, with its parts in `GameScene+Terrain`, `+Rocks`, `+MusicClock`, `+GhostRace`, `+VersusRace`, `+Markers`, `+Medals`, `+Result`, `+ShipLook`, `+Exhaust` and `+Sprint`; stored properties stay in `GameScene.swift` under the same titles), `GameMode`, the journey scale (`Journey`), `GhostRun`, `DebrisPassage` (when the space debris passes, and how the walls and rocks go away for it), `MonolithPassage` (the same for the monolith: no roof and low ground), `PlanetPassage` (the same for the living planet, and the sounds of the scenes), `BlackHolePassage` (the final scene at the end of a level: times, path of the camera, how the hole takes the ship, and the result after it), `VersusCourse` and `CourseGenerator` (the terrain walker and the rock beats, used by the scene and the Versus course).
- `Ships/`: the ship types (`Ships`), their paint (`ShipPaint`) and the ship nodes (`ShipNodes`).
- `Versus/`: the network race. Session, race, transport, local transport, the view and the opponent ship.
- `Background/`: the background. One file for each element (`SunItem`, `MoonItem` ...), `BackgroundItem` (the protocol, the world and the helpers) and `Landscape` (ridges, squares, stars, beams, speed lines).
- `Medals/`: medals, the medals screen and the easter eggs.
- `Art/`: drawn art for the tribute scenes, the mothership and the Ring Nebula, and the shaders of the space debris, the monolith, the living planet and the black hole.
- `Painted/`: the painted look (debug menu: PAINTED). `PaintedArt` has the strokes and the colors, `PaintedRidge` the ridges, `PaintedLook` the nodes and the shader. Only the picture: the course does not know about it.
- `Menus/`: the landing screen and its parts: splash, mode route, journey, icons and the debug menu.
- `Assets.xcassets` and `Assets/`: images and audio. `Assets/Images/Scenes` has the pictures of background scenes. Do not move them.

## Rules

- A new feature gets its own file. Do not add it to `GameScene.swift` if it can stand alone.
- Never change a saved key (UserDefaults) or the file format of `GhostRun` without a migration.
- The Versus course must be the same on all phones. After a change, compare the code (fingerprint) of the seeds 1 to 4.
- The Xcode project uses a synchronized folder. New files in `Lonewing/` join the target by themselves. Do not edit `project.pbxproj`.

## Adding a background element

- Add one case to `BackgroundElement` in `App/Settings.swift` (with its title).
- Write one new class in `Background/`, for example `WreckItem.swift`. It conforms to `BackgroundItem`. It owns its constants, nodes and state.
- Add one line to `backgroundItems` in `GameScene.swift`. The order of the list is the order of updates and of tints.
- An element reads only `BackgroundWorld`. It never gets the scene. It uses no random numbers.
- A drifting element uses `BackgroundDrift`. The scene needs no other change.
