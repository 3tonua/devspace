# Working on DevSpace

DevSpace is a macOS window app that measures developer disk usage and frees
space only after an explicit, reviewed action. Keep it independent from other
apps.

## Project conventions

- Swift 6, strict concurrency, macOS 14+, bundle ID `com.3tonua.devspace`.
  Use XcodeGen with a root `project.yml` and a shared `DevSpace` scheme.
  Keep generated projects out of Git. Use local ad hoc signing for Debug.
- `App/` owns the window, settings and lifecycle. Keep UI state on the main actor.
- `Packages/DevSpaceCore/` is a local Swift package. It owns typed models,
  scanning, classification, safety checks and trash plans. Keep it free of
  AppKit and SwiftUI. Inject clock, storage and filesystem where needed.
- Prefer Apple frameworks and small testable components. Keep UI strings
  localizable. Use English for public docs, identifiers and commit messages.

## Safety and privacy

- Public repository. Use invented examples in tests, screenshots and docs.
  Never commit real home paths, project names or disk inventories.
- Never use `rm -rf`, physical delete fallbacks, sudo, Trash emptying,
  process killing or automatic cleanup.
- v1 may move only confirmed inactive per-project Xcode DerivedData directories
  inside an allowed root, and only through the system Trash after revalidation.
- Tests must use temporary directories and a replaceable Trash executor.
  Do not move the user's real data.
- Demo and test runs must work offline and must not scan the home folder.

## Validation once the scaffold exists

```sh
swift test --package-path Packages/DevSpaceCore
xcodegen generate
xcodebuild -project DevSpace.xcodeproj -scheme DevSpace -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$PWD/.build/DerivedData" build
git diff --check
```
