# Convenience targets. Everything also works without make – see README.md.
.PHONY: app run test install dmg icon clean

app:            ## Build build/7zMac.app
	./scripts/build-app.sh

run: app        ## Build and start the app
	open build/7zMac.app

test:           ## Run unit tests
	swift test

install:        ## Build and copy to /Applications
	./scripts/install.sh

dmg:            ## Build dist/7zMac-<version>.dmg and .zip for a GitHub release
	./scripts/make-dmg.sh

icon:           ## Re-generate Resources/AppIcon.icns
	./scripts/make-icon.sh

clean:
	rm -r .build build dist 2>/dev/null || true
