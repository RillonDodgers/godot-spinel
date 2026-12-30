# Build a Spinel game for iPhone

[Spinel Pulse](../examples/pulse) is a one-node example for Apple Silicon Macs and arm64 iPhones running iOS 16 or later. Its original development build installed on an iPhone. Gameplay on the phone still needs a manual check. The commands below reproduce the build from the repository root.

## Prepare the Mac

1. Follow the [first build prerequisites](../README.md#first-build-on-apple-silicon-or-linux-x86-64) and run `mise install`. Use full Xcode with the iPhoneOS SDK. Check the active SDK with `xcrun --sdk iphoneos --show-sdk-path`.
2. Install the **Godot 4.8 stable standard** export templates through **Editor → Manage Export Templates**. Check that `~/Library/Application Support/Godot/export_templates/4.8.stable/ios.zip` exists. If you only installed the Mac template, extract `templates/ios.zip` from the matching export templates archive into that directory.
3. Sign in to Xcode with your Apple developer account. For the command-line build, have an Apple Development identity and a provisioning profile covering your team, bundle ID and phone. Check identities with `security find-identity -v -p codesigning`.

## Export the Xcode project

Replace the example values with your ten-character team ID and a bundle identifier you control. Keep the same shell for signing.

```sh
export IOS_TEAM=ABCDE12345
export IOS_BUNDLE=com.example.spinelpulse
mise run ios
```

The task builds the Mac editor bridge, stages the example in a temporary directory, then compiles godot-cpp, the Spinel runtime and Ruby gameplay for iPhoneOS. It combines them with the bridge in `libpulse.a`. The bridge calls `spinel_game()` directly. Godot exports the project and resource pack into `build/ios/`. Re-exporting can replace generated files there, so keep source edits in [examples/pulse](../examples/pulse).

## Build and verify a development-signed app

```sh
xcodebuild -project build/ios/Pulse.xcodeproj -scheme Pulse \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$PWD/build/ios/Derived" \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$IOS_TEAM" \
  CODE_SIGN_IDENTITY="Apple Development" PROVISIONING_PROFILE_SPECIFIER="" \
  IPHONEOS_DEPLOYMENT_TARGET=16.0 build

APP="$PWD/build/ios/Derived/Build/Products/Release-iphoneos/Pulse.app"
codesign --verify --deep --strict --verbose=2 "$APP"
plutil -extract CFBundleIdentifier raw "$APP/Info.plist"
```

Check for **BUILD SUCCEEDED**, a valid signature and the expected bundle ID. If Xcode reports that a profile is Xcode managed, leave automatic signing enabled and the profile specifier empty. For a missing profile, check the team and bundle ID under **Signing & Capabilities** in the generated project.

## Install on a physical phone

List physical devices and copy the identifier for the intended paired iPhone. Run the installation command only when you want to deploy.

```sh
xcrun devicectl list devices --filter "hardwareProperties.reality == 'physical'"
xcrun devicectl device install app --device "YOUR_PHONE_UDID" "$APP"
```

Look for **App installed** and your bundle ID. Open **Spinel Pulse** manually. The background should cycle from blue to teal, turn coral while you hold a touch, then resume cycling on release.

## Adapt the example

- Edit [main.rb](../examples/pulse/main.rb) and [main.tscn](../examples/pulse/main.tscn) or change the main scene in [project.godot](../examples/pulse/project.godot). Update the display name and supply a valid icon. A missing icon can stop the iOS export.
- Keep the archive name in [pulse.gdextension](../examples/pulse/pulse.gdextension) aligned with [tools/ios.rb](../tools/ios.rb). The `pulse` profile adds RenderingServer to the demo bindings. Touch input uses Godot’s mouse emulation.
- Repeat export and signing after Ruby changes. The script is compiled into the app. Replacing the resource pack alone leaves the old code in place.
- This experimental preset includes Ruby source in the pack. Treat the output as a development build. The example does not implement source stripping or App Store distribution.
