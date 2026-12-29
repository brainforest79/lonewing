# Lonewing (working title)

A tribute to "Alone..." by Laser Dog.

## Run on your iPhone
1. Open Lonewing.xcodeproj in Xcode 16 or later.
2. Select the Lonewing target > Signing & Capabilities. Select your Team.
3. Connect your iPhone. Select it as the run destination.
4. Push Run (Cmd+R).

## Controls
Drag up and down anywhere on the screen. Tap to start and to restart.

## Tuning
Change the tuning values in two files:
- `Lonewing/Game/GameScene.swift`: the values under "Tuning" and under the group titles (Sprint, ghost race, music clock).
- `Lonewing/Game/VersusCourse.swift`: `LevelTuning` (speeds and rocks of each level) and `CourseRules` (the rules shared by the game and the Versus course).
