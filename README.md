# Clean Crumbs

A macOS app that finds data left behind by removed apps, and uninstalls apps together with their related files. File and GUI-app removals go to the Trash. Supported CLI tools are removed through their package manager after a separate confirmation; that action is not Trash-based.

## Build

Requires an Apple Silicon or Intel Mac running macOS 13 or later, with Xcode or the Command Line Tools to build.

- `make run` builds a universal app and opens it
- `make dmg` creates a universal `dist/CleanCrumbs.dmg`

In VS Code, press Cmd+Shift+B to run.

## GitHub Releases

Push a version tag to build the DMG and ZIP, then publish both as assets on a GitHub Release:

```sh
git tag v0.7.1
git push origin v0.7.1
```

The tag supplies `CFBundleShortVersionString` for release builds. `CFBundleVersion` is derived from the semantic version. In-app updates are future scope; users currently download new versions manually from GitHub Releases. The Sparkle dependency was removed because macOS rejected its ad-hoc-signed framework at launch.

Builds are still ad-hoc signed by default. This removes the observed Sparkle loader failure, but does not make the app Apple-trusted; downloaded builds may still show Gatekeeper warnings or be refused. For local development, sign with an available Apple Development identity:

```sh
make run SIGN_ID="Apple Development: Your Name (TEAMID)"
```

For general distribution without signing warnings, use Developer ID signing and notarization.

### Release checklist

- [ ] Run tests and build the universal DMG and ZIP from a version tag.
- [ ] Verify the app launches from the downloaded DMG on macOS 13+ with Apple Silicon and Intel.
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
