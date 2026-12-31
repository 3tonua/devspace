# DevSpace

See how much disk space developer tools use, which projects own that data, and what can be separated from active builds. Safety matters more than potential savings.

DevSpace is a native macOS window app. It measures artifacts only in folders you choose, explains why a path is protected, and never deletes data without an explicit confirmation.

## What it measures

On the first release DevSpace recognizes:

- Xcode DerivedData, split by project folder
- SwiftPM `.build`
- `node_modules`

When recognition is reliable it also reports informational categories: simulator data, Xcode archives, Android SDK, Gradle, Docker and Git worktrees. Those categories are never offered for cleanup.

It shows allocated disk size separately from logical size. Last modified is not last use. APFS clones and Trash do not guarantee immediate free space. Inaccessible parts are unknown, not zero.

## Cleanup scope

Version 0.1.0 can move only recognized inactive per-project Xcode DerivedData directories to the system Trash, and only after:

1. You select rows yourself. Nothing is preselected.
2. Review Selection shows the object count and size estimate.
3. A second confirmation lists the exact paths.
4. DevSpace rechecks bounds, type, volume, file identity, DerivedData structure and activity.

If anything changed, it refuses and asks you to rescan. There is no `rm -rf`, physical-delete fallback, automatic cleanup, Trash emptying or process killing. Other categories stay analysis only, with Reveal in Finder.

## Requirements

- macOS 14 or later
- Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Build

```sh
git clone https://github.com/3tonua/devspace.git
cd devspace
swift scripts/build-app-icon.swift
xcodegen generate
xcodebuild -project DevSpace.xcodeproj -scheme DevSpace -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$PWD/.build/DerivedData" build
```

The Debug app is:

```text
.build/DerivedData/Build/Products/Debug/DevSpace.app
```

Local builds use ad hoc signing. That is not a public installable release.

## First launch

1. Open DevSpace.
2. Choose a folder that contains projects or a DerivedData tree. DevSpace does not scan your home folder on its own.
3. Wait for the background scan, or cancel it.
4. Read Occupied and Available to move. Inspect a row for the path, detection source and protection reason.
5. Select only rows marked Available for Review, then Review Selection.

To add the standard Xcode DerivedData folder, enable it in Settings. That location is used only after you turn the option on.

## Demo

```sh
.build/DerivedData/Build/Products/Debug/DevSpace.app/Contents/MacOS/DevSpace --demo
```

Demo mode uses fictional projects, temporary settings and a visible Demo label. It does not read real folders, use the network, write the system pasteboard or move files to Trash.

## Tests

```sh
swift test --package-path Packages/DevSpaceCore
```

Tests create their own temporary directories and use a replaceable Trash executor. They do not move real user data.

## Permissions and data

DevSpace reads folders you select. It does not use accounts, telemetry or background uploads. Settings stay in the app's defaults on this Mac. Demo settings use a separate suite and are cleared at launch.

To remove local data, delete the app and its defaults domain `com.3tonua.devspace`. Demo leftovers, if any, use `com.3tonua.devspace.demo`.

## Limitations

- Trash is limited to inactive Xcode DerivedData with a confirmed internal structure.
- If Xcode or a build tool is running, or the shared Mac build lock is held, DerivedData stays protected.
- System Trash restore should be checked by a person on a throwaway folder. Automated tests use a replaceable executor.
- Hard links and nested directories are counted once. Outward symbolic links are not followed.
- Cloud placeholders are not downloaded.

## License

MIT. See [LICENSE](LICENSE).
