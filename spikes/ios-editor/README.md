# iOS editor test (throwaway)

Answers one question before the engine is ported: do the parser, styler and
fragment drawing Dosa's Mac editor uses work on a TextKit 2 `UITextView`?

`prepare.py` copies the engine at the revision `Package.swift` pins into
`Engine/` and adapts it to UIKit with `Shim/AppKitShim.swift`. CI runs it on an
iOS Simulator (`.github/workflows/ci.yml`; until it is moved there, the copy
beside this file). Locally, with Xcode 26+ and
XcodeGen:

```
python3 prepare.py && xcodegen generate && open EditorSpike.xcodeproj
```

Nothing here ships. Delete the folder once the engine fork builds for iOS.
