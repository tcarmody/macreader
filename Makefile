.PHONY: setup run run-dotenv test clean init-db rebuild app app-build app-sign app-verify app-run app-clean ios ios-project ios-device ios-device-run ios-run ios-clean format typecheck

# Setup development environment. uv installs the Python in .python-version
# (3.14) itself, so the system python3 doesn't matter. Install uv once with
# `brew install uv`.
setup:
	uv sync
	@# The style tool (private repository): summaries and briefs get its automatic fixes
	@# when it is checked out, and are left as written when it isn't (backend/house_style.py).
	@git submodule update --init vendor/style || \
		echo "No access to the style repository: skipping the style fixes."
	mkdir -p data
	@echo "Setup complete. Secrets come from Railway (railway login && railway link),"
	@echo "or copy .env.example to .env to work without it."
	@echo "Run 'make run' to start the server."

# Run development server. Secrets come from Railway's "development"
# environment when the CLI is linked and logged in, else from .env (see
# scripts/with_secrets.py). `make run-dotenv` skips Railway.
run:
	uv run python scripts/with_secrets.py -m uvicorn backend.server:app --reload --port 5005

run-dotenv:
	SECRETS_SOURCE=dotenv uv run uvicorn backend.server:app --reload --port 5005

# Run tests
test:
	uv run pytest backend/tests/ -v

# Clean generated files
clean:
	rm -rf __pycache__ .pytest_cache
	find . -type d -name "__pycache__" -not -path "./.venv/*" -exec rm -rf {} + 2>/dev/null || true
	find . -type f -name "*.pyc" -not -path "./.venv/*" -delete 2>/dev/null || true

# Initialize database
init-db:
	uv run python -c "from backend.database import Database; from pathlib import Path; Database(Path('data/articles.db'))"
	@echo "Database initialized at data/articles.db"

# Full rebuild
rebuild: clean setup init-db
	@echo "Rebuild complete."

# macOS app (SwiftPM, no Xcode required). Built by dpcommon-macapp from the
# shared package; config is [tool.dpcommon.macapp] in pyproject.toml.
app:
	uv run dpcommon-macapp app

app-build:
	uv run dpcommon-macapp build

app-sign:
	uv run dpcommon-macapp sign

app-verify:
	uv run dpcommon-macapp verify

app-run:
	uv run dpcommon-macapp run

app-clean:
	rm -rf app/Reader/.build app/Reader/build

# Reader for iOS (app/Reader/ReaderiOS). Needs Xcode, an iOS Simulator runtime
# and XcodeGen (`brew install xcodegen`). xcodebuild only works from Xcode.app,
# so these targets point at it even when xcode-select names the Command Line
# Tools. IOS_SIMULATOR picks the simulator `make ios-run` boots.
IOS_DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
IOS_SIMULATOR ?= iPhone 17
IOS_DERIVED := app/Reader/build/ios
IOS_APP := $(IOS_DERIVED)/Build/Products/Debug-iphonesimulator/Reader.app

# The Apple developer team ID, from the environment. With it, Simulator
# builds carry the team's Keychain prefix, which the share extension needs
# to read the key the app saved.
IOS_TEAM ?=
IOS_TEAM_SETTING = $(if $(IOS_TEAM),DEVELOPMENT_TEAM=$(IOS_TEAM),)

ios-project:
	cd app/Reader/ReaderiOS && xcodegen generate --quiet

# Signed ad hoc ("Sign to Run Locally"), which needs no Apple account. An
# unsigned build has no application identifier, so iOS refuses it the Keychain
# (error -34018) and sign-in can't save the API key.
ios: ios-project
	DEVELOPER_DIR=$(IOS_DEVELOPER_DIR) xcodebuild -project app/Reader/ReaderiOS/ReaderiOS.xcodeproj \
		-scheme ReaderiOS -configuration Debug -destination 'generic/platform=iOS Simulator' \
		-derivedDataPath $(IOS_DERIVED) CODE_SIGN_IDENTITY=- $(IOS_TEAM_SETTING) build

# For an iPhone or iPad: signed with the developer team in IOS_TEAM (the
# ten-character team ID), with Xcode managing the profiles. Xcode must be
# signed in to the Apple account (Xcode > Settings > Accounts).
#
# Set IOS_DEVICE to a connected device's identifier (from
# `xcrun devicectl list devices`) to build for that device. Xcode registers
# a device with the team only when it is the build's destination, and a
# team with no registered device can't get a profile at all. The first
# build for a new device can fail once on a profile that isn't on disk yet;
# run it again.
IOS_DEVICE ?=
IOS_DEVICE_DESTINATION = $(if $(IOS_DEVICE),id=$(IOS_DEVICE),generic/platform=iOS)
IOS_DEVICE_APP := $(IOS_DERIVED)/Build/Products/Debug-iphoneos/Reader.app

ios-device: ios-project
	@test -n "$(IOS_TEAM)" || (echo "Set IOS_TEAM to the developer team ID"; exit 1)
	DEVELOPER_DIR=$(IOS_DEVELOPER_DIR) xcodebuild -project app/Reader/ReaderiOS/ReaderiOS.xcodeproj \
		-scheme ReaderiOS -configuration Debug -destination '$(IOS_DEVICE_DESTINATION)' \
		-derivedDataPath $(IOS_DERIVED) DEVELOPMENT_TEAM=$(IOS_TEAM) \
		-allowProvisioningUpdates -allowProvisioningDeviceRegistration build

# Install the device build on IOS_DEVICE and start it.
ios-device-run: ios-device
	@test -n "$(IOS_DEVICE)" || (echo "Set IOS_DEVICE to the device's identifier"; exit 1)
	DEVELOPER_DIR=$(IOS_DEVELOPER_DIR) xcrun devicectl device install app --device "$(IOS_DEVICE)" $(IOS_DEVICE_APP)
	DEVELOPER_DIR=$(IOS_DEVELOPER_DIR) xcrun devicectl device process launch --device "$(IOS_DEVICE)" com.tcarmody.Reader

ios-run: ios
	-DEVELOPER_DIR=$(IOS_DEVELOPER_DIR) xcrun simctl boot "$(IOS_SIMULATOR)"
	DEVELOPER_DIR=$(IOS_DEVELOPER_DIR) xcrun simctl install "$(IOS_SIMULATOR)" $(IOS_APP)
	DEVELOPER_DIR=$(IOS_DEVELOPER_DIR) xcrun simctl launch "$(IOS_SIMULATOR)" com.tcarmody.Reader

ios-clean:
	rm -rf $(IOS_DERIVED) app/Reader/ReaderiOS/ReaderiOS.xcodeproj

# Format code
format:
	uv run --with black black backend/

# Type check
typecheck:
	uv run --with mypy mypy backend/
