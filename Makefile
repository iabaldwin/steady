.DEFAULT_GOAL := help

.PHONY: help build test check run simulators generate open configure-google

help:
	@echo 'make run         Build and launch in an available iPhone simulator'
	@echo 'make build       Build the iOS simulator app'
	@echo 'make test        Run core tests'
	@echo 'make check       Build and test'
	@echo 'make simulators  List available simulator devices'
	@echo 'make generate    Regenerate the Xcode project from project.yml'
	@echo 'make configure-google  Set the Google iOS OAuth client ID'
	@echo 'make open        Open the project in Xcode'
	@echo 'Optional: make run SIMULATOR_ID=<device-UDID>'

build:
	xcodebuild -quiet -project Steady.xcodeproj -scheme Steady \
		-sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
		-derivedDataPath .build-ios -clonedSourcePackagesDirPath .packages \
		CODE_SIGNING_ALLOWED=NO build

test:
	swift test --disable-sandbox --scratch-path .build-core --cache-path .swift-cache

check: build test

run: build
	python3 scripts/run-simulator.py "$(SIMULATOR_ID)"

simulators:
	xcrun simctl list devices available

generate:
	xcodegen generate --spec project.yml

open:
	open Steady.xcodeproj

configure-google:
	python3 scripts/configure-google.py "$(CLIENT_ID)"
