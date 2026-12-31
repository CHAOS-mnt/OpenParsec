SDK = Frameworks/ParsecSDK.framework
SIM = build/sim

# parsec sdk has no arm64 for sims, retag a copy of a device sdk
sim:
	mkdir -p $(SIM)/Frameworks
	cp -R OpenParsec.xcodeproj $(SIM)
	cp -R $(SDK) $(SIM)/Frameworks
	ln -sfn ../../OpenParsec $(SIM)/OpenParsec
	ln -sfn ../../Resources $(SIM)/Resources
	vtool -arch arm64 -set-build-version iossim 14.0 14.5 -replace -output $(SIM)/$(SDK)/ParsecSDK $(SDK)/ParsecSDK
	xcodebuild -quiet -project $(SIM)/OpenParsec.xcodeproj -scheme OpenParsec \
		-destination 'generic/platform=iOS Simulator' -derivedDataPath $(SIM)/DerivedData \
		ARCHS=arm64 EXCLUDED_ARCHS= PRODUCT_BUNDLE_IDENTIFIER=com.aigch.OpenParsec
	xcrun simctl install booted $(SIM)/DerivedData/Build/Products/Debug-iphonesimulator/OpenParsec.app
	xcrun simctl launch booted com.aigch.OpenParsec

.PHONY: sim
