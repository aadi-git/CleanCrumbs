# Clean Crumbs

A macOS app that finds data left behind by removed apps, and uninstalls apps together with their related files. File and GUI-app removals go to the Trash. Supported CLI tools are removed through their package manager after a separate confirmation; that action is not Trash-based.

## What Clean Crumbs does

- **Find leftovers:** Choose a Basic scan of common cache, log, saved-state, and preference locations, or use Advanced to select from all supported Library locations. A scan started from the Dashboard opens the Clean page when it finishes. Review the exact path, size, and reason each item was matched before selecting anything.
- **Uninstall apps:** Remove an app and any related files you choose. App bundles and selected files are moved to Trash so you can review or restore them. If an app is still running, ask it to quit normally; Clean Crumbs shows progress while waiting, and nothing is removed until you confirm again.
- **Clean up:** Review caches, app data, logs, preferences, web data, and launch agents by category. Items are not selected automatically.
- **Manage CLI tools:** Inspect tools installed by Homebrew, global npm, pipx, uv, or Cargo. Unmanaged commands are inventory-only; supported manager removals require a separate confirmation and are not moved to Trash.
- **Review and settings:** Check scan activity, see where the app looks, and open macOS Full Disk Access settings if a folder cannot be read.

Scanning and cleanup run on your Mac without telemetry. For now, updates are downloaded manually from GitHub Releases; in-app updating is future scope.

### Settings

![Clean Crumbs Settings](docs/screenshots/settings.png)

### Dashboard

![Clean Crumbs Dashboard](docs/screenshots/dashboard.png)

### Clean

![Clean Crumbs scan results](docs/screenshots/clean.png)

### Cleanup review

![Clean Crumbs cleanup review](docs/screenshots/cleanup.png)

### Uninstall

![Clean Crumbs uninstall](docs/screenshots/uninstall.png)

### Activity

![Clean Crumbs activity](docs/screenshots/activity.png)

## Build

Requires an Apple Silicon or Intel Mac running macOS 13 or later, with Xcode or the Command Line Tools to build.

- `make run` builds and opens the app for the current Mac
- `make dmg` creates separate Apple Silicon and Intel DMGs in `dist/`
- `make dmg-arm64` or `make dmg-x86_64` builds only one architecture

## GitHub Releases

Push a version tag to build and publish separate Apple Silicon and Intel DMGs:

```sh
git tag v0.7.3
git push origin v0.7.3
```

Every release tag must have a matching `docs/releases/<tag>.md` file; the release workflow publishes those notes with the DMGs. The tag supplies `CFBundleShortVersionString` for release builds. `CFBundleVersion` is derived from the semantic version. In-app updates are future scope; users currently download new versions manually from GitHub Releases. The Sparkle dependency was removed because macOS rejected its ad-hoc-signed framework at launch.

Choose `CleanCrumbs-AppleSilicon-arm64.dmg` for M-series Macs, or `CleanCrumbs-Intel-x86_64.dmg` for Intel Macs. Each DMG contains only its matching executable architecture.

Builds are still ad-hoc signed by default. This removes the observed Sparkle loader failure, but does not make the app Apple-trusted; downloaded builds may still show Gatekeeper warnings or be refused. For local development, sign with an available Apple Development identity:

```sh
make run SIGN_ID="Apple Development: Your Name (TEAMID)"
```

For general distribution without signing warnings, use Developer ID signing and notarization.

### Release checklist

- [ ] Run tests and build both architecture-specific DMGs from a version tag.
- [ ] Verify each DMG launches on its matching Mac architecture with macOS 13+.
- [ ] Document that updates are manual and link users to the latest GitHub Release.
- [ ] Revisit Developer ID signing/notarization before promising warning-free distribution.
- [ ] Revisit in-app updates as a future feature.

## CLI tools and privacy

The Uninstall page can inventory and remove command-line tools managed by Homebrew formulae/casks, global npm, pipx, uv, and Cargo. It may show unmanaged commands found in common user-writable executable folders, but will not remove those or Go-installed binaries. CLI removal invokes the owning package manager as the current user, never with `sudo`, and is not recoverable through Trash. Review the manager, package, executables, and install location before confirming.

Scanning and cleanup run locally with no telemetry. The app does not check for updates; opening the releases link in Settings is an explicit user action.

## Warning

Matches are estimates. Review every item before moving it to the Trash.

## License

MIT
