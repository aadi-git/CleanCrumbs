FLAGS = -c release $(shell xcode-select -p | grep -q CommandLineTools && echo --build-system native)
HOST_ARCH = $(shell uname -m)
VERSION ?= $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
BUILD_VERSION ?= $(shell printf '%s\n' "$(VERSION)" | awk -F. 'NF != 3 || $$1 !~ /^[0-9]+$$/ || $$2 !~ /^[0-9]+$$/ || $$3 !~ /^[0-9]+$$/ || $$1 >= 1000 || $$2 >= 1000 || $$3 >= 1000 { exit 1 } { printf "%d", $$1 * 1000000 + $$2 * 1000 + $$3 }')
SIGN_ID ?= -

app: app-$(HOST_ARCH)

app-arm64:
	test -n "$(BUILD_VERSION)" || (echo "VERSION must be a semantic version with numeric components below 1000." >&2; exit 1)
	swift build $(FLAGS) --arch arm64 --scratch-path .build/arm64
	rm -rf "dist/stage-arm64"
	mkdir -p "dist/stage-arm64/Clean Crumbs.app/Contents/MacOS" "dist/stage-arm64/Clean Crumbs.app/Contents/Resources"
	cp "$$(swift build $(FLAGS) --arch arm64 --scratch-path .build/arm64 --show-bin-path)/CleanCrumbs" "dist/stage-arm64/Clean Crumbs.app/Contents/MacOS/CleanCrumbs"
	cp Resources/Info.plist "dist/stage-arm64/Clean Crumbs.app/Contents/"
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" -c "Set :CFBundleVersion $(BUILD_VERSION)" "dist/stage-arm64/Clean Crumbs.app/Contents/Info.plist"
	cp Resources/AppIcon.icns "dist/stage-arm64/Clean Crumbs.app/Contents/Resources/"
	codesign --force --options runtime --entitlements Resources/App.entitlements --sign "$(SIGN_ID)" "dist/stage-arm64/Clean Crumbs.app"

app-x86_64:
	test -n "$(BUILD_VERSION)" || (echo "VERSION must be a semantic version with numeric components below 1000." >&2; exit 1)
	swift build $(FLAGS) --arch x86_64 --scratch-path .build/x86_64
	rm -rf "dist/stage-x86_64"
	mkdir -p "dist/stage-x86_64/Clean Crumbs.app/Contents/MacOS" "dist/stage-x86_64/Clean Crumbs.app/Contents/Resources"
	cp "$$(swift build $(FLAGS) --arch x86_64 --scratch-path .build/x86_64 --show-bin-path)/CleanCrumbs" "dist/stage-x86_64/Clean Crumbs.app/Contents/MacOS/CleanCrumbs"
	cp Resources/Info.plist "dist/stage-x86_64/Clean Crumbs.app/Contents/"
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" -c "Set :CFBundleVersion $(BUILD_VERSION)" "dist/stage-x86_64/Clean Crumbs.app/Contents/Info.plist"
	cp Resources/AppIcon.icns "dist/stage-x86_64/Clean Crumbs.app/Contents/Resources/"
	codesign --force --options runtime --entitlements Resources/App.entitlements --sign "$(SIGN_ID)" "dist/stage-x86_64/Clean Crumbs.app"

run: app
	open "dist/stage-$(HOST_ARCH)/Clean Crumbs.app"

dmg: dmg-arm64 dmg-x86_64
	rm -f dist/CleanCrumbs.dmg dist/CleanCrumbs.zip

dmg-arm64: app-arm64
	ln -sfn /Applications "dist/stage-arm64/Applications"
	hdiutil create -volname "Clean Crumbs Apple Silicon" -srcfolder "dist/stage-arm64" -ov -format UDZO dist/CleanCrumbs-AppleSilicon-arm64.dmg

dmg-x86_64: app-x86_64
	ln -sfn /Applications "dist/stage-x86_64/Applications"
	hdiutil create -volname "Clean Crumbs Intel" -srcfolder "dist/stage-x86_64" -ov -format UDZO dist/CleanCrumbs-Intel-x86_64.dmg

clean:
	rm -rf .build dist

.PHONY: app app-arm64 app-x86_64 run dmg dmg-arm64 dmg-x86_64 clean
