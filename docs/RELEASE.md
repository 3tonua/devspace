# DevSpace 0.1.0 release checklist

This document is for a local candidate. It is not a public GitHub Release.

## Identity

- Version: 0.1.0
- Build: 1
- Bundle ID: `com.3tonua.devspace`
- GitHub: https://github.com/3tonua/devspace
- Signing for local builds: ad hoc (`CODE_SIGN_IDENTITY = -`)

Ad hoc signing is not a public installable build. Do not disable Gatekeeper.

## Build from source

```sh
swift test --package-path Packages/DevSpaceCore
xcodegen generate
xcodebuild -project DevSpace.xcodeproj -scheme DevSpace -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$PWD/.build/DerivedData" build
xcodebuild -project DevSpace.xcodeproj -scheme DevSpace -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$PWD/.build/DerivedData" build
```

On this Mac, wrap builds and tests with:

```sh
/Users/3ton/WEB/.grok-four-apps/scripts/with-mac-lock.sh DevSpace <command>
```

## Package

```sh
scripts/package.sh
```

The script writes `dist/DevSpace-0.1.0-macOS.zip` and a SHA-256 file. `dist/` stays out of Git.

After packaging, unzip to a temporary folder and check:

- `CFBundleIdentifier` is `com.3tonua.devspace`
- `CFBundleShortVersionString` is `0.1.0`
- `CFBundleVersion` is `1`
- The binary architecture matches the build Mac
- The app launches with `--demo` and without arguments

## Safety checks

- Tests use temporary directories and a replaceable Trash executor.
- Do not scan a real home folder or move the owner's data.
- System Trash from the app is a separate human check. Automated tests do not prove Finder restore behavior.
- If Trash cannot be confirmed, keep the analysis UI and Reveal in Finder, and leave cleanup disabled.

## Later public distribution

A later public build needs Developer ID signing, notarization and a stapled ticket. Those steps need Apple credentials that are not stored in this repository. This candidate does not upload anything to Apple, create a GitHub Release, tag a version or publish Homebrew.

## Next version

- Human verification of system Trash and restore on a throwaway folder
- Optional DMG
- Broader cleanup only after the same revalidation standard is proven
