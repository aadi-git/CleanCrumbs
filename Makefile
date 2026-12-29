FLAGS = -c release $(shell xcode-select -p | grep -q CommandLineTools && echo --build-system native)
APP = dist/stage/Clean Crumbs.app
VERSION ?= $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
BUILD_VERSION ?= $(shell printf '%s\n' "$(VERSION)" | awk -F. 'NF != 3 || $$1 !~ /^[0-9]+$$/ || $$2 !~ /^[0-9]+$$/ || $$3 !~ /^[0-9]+$$/ || $$1 >= 1000 || $$2 >= 1000 || $$3 >= 1000 { exit 1 } { printf "%d", $$1 * 1000000 + $$2 * 1000 + $$3 }')
SIGN_ID ?= -

app:
	test -n "$(BUILD_VERSION)" || (echo "VERSION must be a semantic version with numeric components below 1000." >&2; exit 1)
	swift build $(FLAGS) --arch arm64 --scratch-path .build/arm64
	swift build $(FLAGS) --arch x86_64 --scratch-path .build/x86_64
	rm -rf dist
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	lipo -create \
		"$$(swift build $(FLAGS) --arch arm64 --scratch-path .build/arm64 --show-bin-path)/CleanCrumbs" \
		"$$(swift build $(FLAGS) --arch x86_64 --scratch-path .build/x86_64 --show-bin-path)/CleanCrumbs" \
		-output "$(APP)/Contents/MacOS/CleanCrumbs"
	cp Resources/Info.plist "$(APP)/Contents/"
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" -c "Set :CFBundleVersion $(BUILD_VERSION)" "$(APP)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/"
	codesign --force --options runtime --entitlements Resources/App.entitlements --sign "$(SIGN_ID)" "$(APP)"

run: app
	-pkill -x CleanCrumbs
	open "$(APP)"

dmg: app
	ditto -c -k --sequesterRsrc --keepParent "$(APP)" dist/CleanCrumbs.zip
	ln -s /Applications dist/stage/Applications
	hdiutil create -volname "Clean Crumbs" -srcfolder dist/stage -ov -format UDZO dist/CleanCrumbs.dmg

clean:
	rm -rf .build dist

.PHONY: app run dmg clean
