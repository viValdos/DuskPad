# DuskPad for iPhone

DuskPad turns a landscape iPhone and an extended game controller into a second screen and input device for Cemu. This is an independent fork of [Moonlight for iOS](https://github.com/moonlight-stream/moonlight-ios). Moonlight handles the video and Windows input. Cemu reads both input slots directly from the phone using [Cemuhook DSU](https://v1993.github.io/cemuhook-protocol/).

[Download the unsigned iPhone IPA](https://github.com/viValdos/DuskPad/releases) · [Device build](https://github.com/viValdos/DuskPad/actions/workflows/ipa.yml) · [Profile generator](DuskPad/Profile.py)

## First connection

1. Set Windows to **Extend**. Run Sunshine on the PC with its **Desktop** app, hardware HEVC, keyboard and mouse enabled, and controller forwarding and UPnP disabled. Keep it on your trusted LAN. If the service uses manual startup, start it before opening DuskPad.
2. Sign the release IPA yourself, install on an iPhone with iOS 18 or later, and allow local network access. Connect your controller before you play. For a GameSir X5 Lite use Switch mode. Keep the sticks centered and the buttons released while Cemu loads.
3. Pair with the PC using Sunshine’s local PIN page. If discovery fails, add the PC by its LAN IPv4 address. DuskPad opens **Desktop** on the paired host and requests 1920 × 1080 at 60 fps, 20 Mbps, hardware HEVC preferred, SDR and no extra frame pacing. It leaves sound enabled on the PC. Auto-connect can be turned off in **Setup**.
4. Open **Setup → Live test** for the phone’s Wi-Fi address. The DSU server accepts IPv4 requests from the streaming PC on the same subnet. DSU has no pairing or encryption of its own. Never forward UDP 26760 to the internet.
5. On the PC, run the following command from the repository root with Python 3.9 or later. Replace both placeholders. It creates a new named profile and refuses to overwrite an existing one.

```text
python DuskPad/Profile.py <phone-Wi-Fi-IPv4> "<your-Cemu-controllerProfiles-folder>"
```

6. In Cemu, back up your settings and controller profiles, open **Options → Input settings**, choose player 1, **Wii U GamePad**, load **DuskPad**, and save. Both DSU controllers belong to that same player. Controller 1 carries controls, motion, touch and Home. Controller 2 carries Mic and Screen with motion off. Open the phone stream before starting Cemu. Cemu 2.6 can require a profile reload after the phone address changes or a long network interruption.
7. Enable **Options → Separate GamePad view**. With a title running, move that window to the capture display and press **F11** while it has focus. Put the main game window on the other screen.

## During play

| Control | Action |
| --- | --- |
| Pad / Win | Switch between DSU touchscreen and absolute desktop input. GamePad is the default. The video always fits inside the side controls. |
| Home | Send the DSU touchpad-click field to Cemu’s Home mapping. Cemu version and title determine what happens. |
| Blow / Screen | Hold to simulate blowing or show the GamePad screen on the main Cemu view. These are digital commands. |
| TV 2 / PC 1 | Send Sunshine’s Ctrl+Alt+Shift+F2 or F1 shortcut. This selects the capture output and leaves the windows in place. The number follows Sunshine’s display order. The button shows the requested output because Sunshine sends no confirmation. |
| Keys | Toggle the Moonlight keyboard in Windows mode. Tap to click, hold to right-click, drag to move a held left button, and use two fingers to scroll. |
| Center | Hold the phone at your preferred tilt and tap to set the neutral grip. This aligns the sensor axes to gravity. The game controls its own camera heading. |
| Setup | Set the initial capture display, auto-connect, gyro sensitivity, axis order and individual inversions. Use Live test to inspect packets, touch, sticks, motion and Moonlight statistics. Disconnect here. |

**Physical face positions** are right A, bottom B, top X and left Y. Plus, Minus, both stick clicks, both shoulder pairs and the D-pad go to DSU. Home, Menu and Options request disabled system gestures. iOS may reserve certain actions.

**Diagnostics.** Two subscribed slots normally total about 200 packets per second. The network latency shown by Moonlight is its estimated round trip. Host processing time, when available, is separate. Neither measures complete finger-to-screen delay.

**Recovery.** On suspension DuskPad releases all inputs, stops streaming and closes its socket. After unlock, return to DuskPad to reconnect. If Cemu has stopped polling, reload the input profile with DuskPad connected. Reserve the iPhone’s current Wi-Fi address on the router to keep the profile valid.

## Build and test

Clone this fork recursively. The single manual workflow uses the standard `xcode-27` runner. It tests the C core and profile generator, runs the upstream dependency installer, downloads the iOS platform and builds the Moonlight scheme for an unsigned Release on iPhone. The app is named DuskPad, with bundle ID `io.github.viValdos.DuskPad`. The workflow publishes an IPA and SHA-256 checksum for a new version tag. No signing material is needed.

```sh
git clone --recursive https://github.com/viValdos/DuskPad.git
cd DuskPad
python3 -m unittest discover -s DuskPad/Tests -v
```

The test harness uses the system C compiler. On Windows set `DUSKPAD_ZIG` to a Zig executable. For a loopback-only Cemu check, generate the profile with `loopback` instead of an address and run `python DuskPad/Tests/fake_phone.py --mode sweep` before loading **DuskPad Test**. The first five seconds are neutral for calibration. The [freestanding diagnostic](DuskPad/Probe/diagnostic.c) can be built with `python DuskPad/Probe/build.py` and Zig 0.15.2. Enable Cemu OSConsole logging and check a sweep using `python DuskPad/Tests/check_vpad.py <path-to-log>`. Keep local profiles, diagnostics logs, paired identities and all emulator data out of git.

## License and credits

DuskPad is distributed under [GPL-3.0](LICENSE.txt), retaining upstream copyright notices. Moonlight and its dependencies remain the work of their respective authors. Sunshine and Cemu are separate projects. This fork is unaffiliated with Nintendo, GameSir and the upstream projects. No game files, console keys, controller profiles containing local addresses, or signing identities are distributed.

---

## Upstream Moonlight documentation

# Moonlight iOS/tvOS

[![CI](https://github.com/moonlight-stream/moonlight-ios/actions/workflows/ci.yml/badge.svg)](https://github.com/moonlight-stream/moonlight-ios/actions/workflows/ci.yml)

[Moonlight for iOS/tvOS](https://moonlight-stream.org) is an open source client for [Sunshine](https://github.com/LizardByte/Sunshine) and NVIDIA GameStream. Moonlight for iOS/tvOS allows you to stream your full collection of games and apps from your powerful desktop computer to your iOS device or Apple TV.

Moonlight also has a [PC client](https://github.com/moonlight-stream/moonlight-qt) and [Android client](https://github.com/moonlight-stream/moonlight-android).

Check out [the Moonlight wiki](https://github.com/moonlight-stream/moonlight-docs/wiki) for more detailed project information, setup guide, or troubleshooting steps.

[![Moonlight for iOS and tvOS](https://moonlight-stream.org/images/App_Store_Badge_135x40.svg)](https://apps.apple.com/us/app/moonlight-game-streaming/id1000551566)

## Building
* Install Xcode from the [App Store page](https://apps.apple.com/us/app/xcode/id497799835)
* Run `git clone --recursive https://github.com/moonlight-stream/moonlight-ios.git`
  *  If you've already clone the repo without `--recursive`, run `git submodule update --init --recursive`
* Run `python3 setup-deps.py` from within `moonlight-ios/` to download prebuilt dependencies
  * Perform `git submodule update --init --recursive` and `python3 setup-deps.py` each time you pull new changes from the Git repository
* Open Moonlight.xcodeproj in Xcode
* To run on a real device, you will need to locally modify the signing options:
    * Click on "Moonlight" at the top of the left sidebar
    * Click on the "Signing & Capabilities" tab
    * Under "Targets", select "Moonlight" (for iOS/iPadOS) or "Moonlight TV" (for tvOS)
    * In the "Team" dropdown, select your name. If your name doesn't appear, you may need to sign into Xcode with your Apple account.
    * Change the "Bundle Identifier" to something different. You can add your name or some random letters to make it unique.
    * Now you can select your Apple device in the top bar as a target and click the Play button to run.
