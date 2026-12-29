FLAGS = -c release --arch arm64 $(shell xcode-select -p | grep -q CommandLineTools && echo --build-system native)
APP = dist/stage/Simple Cleanup.app
SIGN_ID ?= -

app:
	swift build $(FLAGS)
	rm -rf dist
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$$(swift build $(FLAGS) --show-bin-path)/SimpleCleanup" "$(APP)/Contents/MacOS/"
	cp Resources/Info.plist "$(APP)/Contents/"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/"
	codesign --force --options runtime --entitlements Resources/App.entitlements --sign "$(SIGN_ID)" "$(APP)"

run: app
	-pkill -x SimpleCleanup
	open "$(APP)"

dmg: app
	ln -s /Applications dist/stage/Applications
	hdiutil create -volname "Simple Cleanup" -srcfolder dist/stage -ov -format UDZO dist/SimpleCleanup.dmg

clean:
	rm -rf .build dist

.PHONY: app run dmg clean
