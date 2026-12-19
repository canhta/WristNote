# Driving the real iPhone and Watch from the Mac, in the background

Researched 2026-12-19 for #106, on Xcode 27.3 (27C47), macOS 27.3, iPhone 14 Pro Max on iOS 27.3 and Apple Watch SE 3 on watchOS 27. The aim: an agent taps, types, reads the screen and the logs on the owner's devices without the Mac's screen and without the owner. Sources:

- `--help` and `man` output on this Mac, run 2026-12-19 (`xcrun devicectl … --help`, `man xcodebuild`, `man log`). Quoted as "devicectl help".
- Apple documentation, read in its JSON form (`https://developer.apple.com/tutorials/data/documentation/<path>.json`). Links go to the normal pages.
- Project READMEs, docs and source on GitHub, read 2026-12-19.

**UNVERIFIED** marks anything no primary source confirmed. Nothing here was tried on the devices.

## Summary

| Tool | iOS 27 device | Watch | Mac screen | Installed here | Verdict |
|---|---|---|---|---|---|
| XCUITest (`xcodebuild test`) | yes | yes, after network pairing | no | yes (Xcode) | **Use** for all tapping and typing |
| `xcrun devicectl` | yes | once it is listed | no | yes (Xcode) | **Use** for install, launch, screenshots, pasteboard |
| pymobiledevice3 | yes | wired adapter only | no | no | **Use** for live iPhone logs and the accessibility list |
| Appium + WebDriverAgent | yes | no | no | no | Optional, for exploratory tapping |
| idb | install, launch; no accessibility | no | no | no | Skip |
| Maestro | not supported on real iPhones | no | — | no | Skip |
| Device Hub | yes | yes | **yes**, window in front | yes | Rejected by the owner |

## 1. XCUITest through xcodebuild

- `XCUIApplication(bundleIdentifier:)` "Creates a proxy for an application for the specified bundle identifier"; it is available on iOS and watchOS. If no matching build is found, "it launches the existing installed app for the requested bundle ID", so the same API reaches Settings (`com.apple.Preferences`) and other Apple apps ([init(bundleIdentifier:)](https://developer.apple.com/documentation/xcuiautomation/xcuiapplication/init(bundleidentifier:))).
- The accessibility tree: `debugDescription` may include "The entire tree of descendants rooted at the element", "for debugging only" ([debugDescription](https://developer.apple.com/documentation/xcuiautomation/xcuielement/debugdescription)). A test can print `app.debugDescription` into its log for an agent to read.
- Running it: `xcodebuild` takes `-xctestrun` ("a path to a test run specification") and `-only-testing:` (`xcodebuild -help`). Build once with `build-for-testing`, then repeat `test-without-building`. Nothing on the Mac's screen is involved.
- Values for the test: "Set an environment variable whose name is prefixed with TEST_RUNNER_ to have that variable passed, with its prefix stripped, to all test runner processes" (`man xcodebuild`). The test can pass values to the app through `launchEnvironment`, "The environment variables that pass to the application on launch" ([launchEnvironment](https://developer.apple.com/documentation/xcuiautomation/xcuiapplication/launchenvironment)); WristNote would need code that reads them, so prefer the pasteboard below.
- Device settings: the device needs Developer Mode, and "UI Automation must be enabled" under Settings > Developer ([Appium device setup](https://appium.github.io/appium-xcuitest-driver/latest/getting-started/device-setup/)). This is a one-time human step.
- Watch: Xcode 27 lists "Fixed: watchOS Unit and UI tests may not run on device. (178874363)" ([Xcode 27 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes)). A Watch UI test target can drive the Watch app once the Watch is a run destination (section 5). **UNVERIFIED** on our pair.
- Speed: each `test-without-building` run relaunches the runner; good for scripted flows, slow for one tap at a time. **UNVERIFIED** timing.

### Typed text and the secret

- `typeText(_:)` "Types a string into the element" ([typeText](https://developer.apple.com/documentation/xcuiautomation/xcuielement/typetext(_:))). Apple does not document whether the typed string is written to the activity log or the `.xcresult`; treat it as recorded (**UNVERIFIED**; #106 assumes the same). Never `typeText` the key.
- Safe path: put the key on the iPhone's pasteboard from the Mac, then have the test tap the SecureField and tap the system **Paste** menu item. `devicectl device pasteboard copy` "Reads data from stdin (or files specified by --file) and places it on the device pasteboard" (devicectl help). Feed it on stdin from `privates/.env`, never as an argument, so it is not in the process list or a log. The test log then shows only a tap on "Paste".
- Clear it afterwards: `printf '' | xcrun devicectl device pasteboard copy -d <device>`.
- Risk: Universal Clipboard may carry the iPhone's pasteboard to the owner's other devices for a short time. **UNVERIFIED**; Apple's note only says Device Hub "no longer attempts to synchronize pasteboard data provided by Universal Clipboard" ([Xcode 27 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes)).
- Check: after the run, `grep -r` the `.xcresult` bundle and the build log for the key. #106 requires this.

## 2. `xcrun devicectl` (Xcode 27.3)

From devicectl help:

- `device install app`, `device process launch` (with `-e` "A JSON-encoded dictionary of environment variables", `--terminate-existing`, `--console`), `terminate`, `openURL`.
- `device capture screenshot --device <device> --destination <path.png>` "Captures a screenshot from the device and saves it as a PNG file". `capture screenshot` and `screenrecording` need no Mac screen.
- `device pasteboard copy | paste | monitor`.
- `device settings appearance | audio | voiceover | reset`, `device simulate location | statusBar | shake`, `device info apps | processes | lockState | displays`.
- `device pairings list | pair | set-active` for watch and phone pairs.
- No tap, type or swipe, and no log stream. `--console` connects only the app's "standard streams", which do not carry `os_log`.

## 3. pymobiledevice3

- Install: `uv tool install --managed-python pymobiledevice3` ([README](https://github.com/doronz88/pymobiledevice3)). Latest release v11.78.1, 2026-12-18.
- On iOS 17.4 and later "pymobiledevice3 establishes the tunnel for you, in-process, with no root/admin and no extra software" ([iOS 17 tunnels](https://github.com/doronz88/pymobiledevice3/blob/master/docs/guides/ios17-tunnels.md)).
- Live logs: `syslog live` with `--subsystem` ("Keep only entries whose os_log subsystem matches this case-insensitive glob"), `--category`, `--process-name`, `--out` ([syslog.py](https://github.com/doronz88/pymobiledevice3/blob/master/pymobiledevice3/cli/syslog.py)).
- Screen and tree: `developer dvt screenshot`; `developer accessibility list-items` "List the accessibility elements of the foreground app by moving the inspector focus through them", plus `run-audit` ([accessibility CLI](https://github.com/doronz88/pymobiledevice3/blob/master/pymobiledevice3/cli/developer/accessibility/__init__.py)). It reads; it does not tap.
- Watch: support was added for a watch on a wired diagnostic adapter ("magicAWRT") ([#408](https://github.com/doronz88/pymobiledevice3/issues/408)). Over the air from the Mac: **UNVERIFIED**, assume no.
- Risk: unofficial use of private device services; a new iOS can break it until a release follows.

## 4. Appium XCUITest driver and WebDriverAgent

- WebDriverAgent is "a WebDriver server implementation for iOS", "linking `XCTest.framework`", for "iOS and tvOS" on devices and simulators ([WDA README](https://github.com/appium/WebDriverAgent)). No watchOS.
- On a real device, "the WDA application must have a valid provisioning profile", Developer Mode and UI Automation on ([device setup](https://appium.github.io/appium-xcuitest-driver/latest/getting-started/device-setup/)). We would sign it with our team through `-allowProvisioningUpdates` and the App Store Connect key.
- It gives an HTTP API (tap, type, swipe, page source, screenshot) that stays up between commands, which suits an agent exploring one tap at a time. It is the same XCTest underneath, so typed text has the same logging question as section 1.
- Active on iOS 27: driver v13.11.1 (2026-12-16), with issues filed against iOS 27.2 ([releases](https://github.com/appium/appium-xcuitest-driver/releases), [#3164](https://github.com/appium/appium-xcuitest-driver/issues/3164)).
- Cost: Node, `npm i -g appium`, `appium driver install xcuitest`, a signed WDA build. Not installed here (`brew info appium`: 4.1.0, "Not installed").

## 5. The Watch

- Device Hub can "pair iPhone, iPad and Apple Watch running iOS 27/iPadOS 27/watchOS 27 and later over a network", which "provides a more reliable experience for pairing watches" ([Xcode 27 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes)). Steps: same Wi-Fi, + > "Pair Nearby Device…", "enter the PIN that appears on your device"; "When pairing a watchOS device, the companion iPhone doesn't need to be present" ([Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)). This one-time step needs the owner.
- After that the Watch should appear in `devicectl list devices` and as an `xcodebuild` destination. Whether `capture screenshot` and `pasteboard` work on the Watch: **UNVERIFIED**.
- Watch logs: no verified live CLI. `log collect` takes `-u` (a device identifier) to "Collect system logs from paired device", and "Some commands require root privileges" (`man log`); it writes a `.logarchive` after the fact. Whether it reaches the Watch: **UNVERIFIED**.

## 6. idb, Maestro, Device Hub

- idb: "Accessibility operations are currently supported on iOS Simulators only. HID operations work on Simulators, and a subset works on Devices" ([idb ui docs](https://github.com/facebook/idb/blob/main/website/docs/idb/ui.mdx)). No accessibility tree on a device means no reliable tapping by label. Install is `brew tap meta/fb` plus `pip3 install fb-idb`, Python 3.10+ ([README](https://github.com/facebook/idb)); this Mac has Python 3.9.6.
- Maestro: physical iOS is not supported; real-device support is still the open issue [#686](https://github.com/mobile-dev-inc/Maestro/issues/686), and a December 2026 report says the code disables physical iPhone detection ([#3855](https://github.com/mobile-dev-inc/Maestro/issues/3855)). (`brew info maestro` on this Mac names an unrelated cask.)
- Device Hub: no AppleScript dictionary (`NSAppleScriptEnabled` absent, no `.sdef` in the bundle) and no CLI; its only URL scheme is `devices:` (`Info.plist` of `DeviceHub.app`). Input needs its window, which the owner rejected.

## Recommended setup for WristNote

One-time, by the owner: Settings > Developer > **Enable UI Automation** on the iPhone; pair the Watch in Device Hub with "Pair Nearby Device…" and its PIN; trust prompts.

Then, all from the command line (device `00008120-001439E936B8201E`):

```sh
DEVICE=00008120-001439E936B8201E
# Build once, signed through the App Store Connect key (values read from privates/.env, never printed)
xcodebuild build-for-testing -scheme WristNote -destination "id=$DEVICE" -derivedDataPath build/device \
  -allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
# Secret: stdin to the device pasteboard; the UI test taps the SecureField, then "Paste"
grep '^OPENAI_API_KEY=' privates/.env | cut -d= -f2- | tr -d '\n' | xcrun devicectl device pasteboard copy -d "$DEVICE"
xcodebuild test-without-building -xctestrun build/device/Build/Products/*.xctestrun \
  -destination "id=$DEVICE" -only-testing:WristNoteUITests/OpenAIKeyTests -resultBundlePath build/ui.xcresult
printf '' | xcrun devicectl device pasteboard copy -d "$DEVICE"
grep -rqF -f <(grep '^OPENAI_API_KEY=' privates/.env | cut -d= -f2-) build/ui.xcresult && echo LEAK  # key never on argv
# Look and listen
xcrun devicectl device capture screenshot -d "$DEVICE" --destination build/screen.png
pymobiledevice3 syslog live --subsystem 'com.canhta.wristnote' --out build/iphone.log
pymobiledevice3 developer accessibility list-items
# Install and launch outside a test
xcrun devicectl device install app -d "$DEVICE" build/device/Build/Products/Debug-iphoneos/WristNote.app
xcrun devicectl device process launch -d "$DEVICE" --terminate-existing com.canhta.wristnote
```

For #106: drive every tap through the XCUITest target; print `app.debugDescription` on failure; reach Settings with `XCUIApplication(bundleIdentifier: "com.apple.Preferences")`; use the pasteboard route for the key and keep the `.xcresult` grep as a test of the script. Add Appium only if agents need interactive, one-tap-at-a-time exploration.

## What still needs a human

- Enabling UI Automation, pairing the Watch and answering trust or PIN prompts.
- Wrist-down recording, raise-to-wake and anything that needs the Watch on a wrist: no tool here simulates wrist state.
- Watch flows until the Watch is a working `xcodebuild` destination, and Watch logs until a CLI path is confirmed.
- `transferFile` / `transferUserInfo` delivery and the Watch notification: a UI test can observe the result, but a human confirms it on the wrist.
- Real speech into the microphone, and the Apple Engine (needs a 15 Pro or newer).
