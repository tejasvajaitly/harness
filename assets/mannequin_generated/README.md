# Human Mannequin Asset

Generated segmented mannequin for RealityKit prototyping.

Named selectable parts:

- `Torso`
- `Pelvis`
- `Head`
- `Neck`
- `LeftShoulder`
- `RightShoulder`
- `LeftUpperArm`
- `RightUpperArm`
- `LeftElbow`
- `RightElbow`
- `LeftForearm`
- `RightForearm`
- `LeftHand`
- `RightHand`
- `LeftHip`
- `RightHip`
- `LeftThigh`
- `RightThigh`
- `LeftKnee`
- `RightKnee`
- `LeftShin`
- `RightShin`
- `LeftFoot`
- `RightFoot`

Suggested RealityKit use:

```swift
let body = try await Entity(named: "HumanMannequin")
let torso = body.findEntity(named: "Torso")
```
