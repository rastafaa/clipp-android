# Clipp for iOS, this fork

Upstream's iOS app plus:

- **A widget** for the Home and Lock Screen with your newest clips. Tap one to copy it.
- **Saving images** from the history to Photos, as the original file, and sharing them.
- **A two-pane layout** on an unfolded iPhone Duo and on iPad: the list on one side, the open item on the other.

It has its own bundle ID, so it installs next to the App Store version. Pair it like any other device.

## Installing

**With a Mac** and Xcode 27.1 or later:

1. Run `./scripts/setup_ios_vcpkg.sh`.
2. Create `ios/Config/Identity.local.xcconfig` with `DEVELOPMENT_TEAM = <your team ID>`.
3. Open `ios/Clipp.xcodeproj`, pick your iPhone and press Run.

**Without a Mac**, download `Clipp-ios-unsigned` from the latest [iOS CI run](https://github.com/rastafaa/clipp-android/actions/workflows/ios-ci.yml) and install the IPA with a sideloading tool, which signs it with your Apple ID or a certificate. The tool must keep the app's extensions, or there is no widget. A certificate must come with an app group: it is how the app and widget share data, and Clipp uses whichever one it finds.

Apps signed with a free Apple ID stop working after 7 days and need reinstalling. With someone else's certificate, the app stops when it is revoked, and other apps signed with it can read what Clipp shares with its widget.

## How the widget updates

The widget fetches from your other devices itself, so it doesn't need the app to be open. iOS decides when: expect every 15 to 60 minutes, more often if you look at it a lot. The refresh button fetches right away. The phone must be on the same network as one of your devices.

- Other devices need this fork's build to send a list with images. From any other version, the widget gets one item per refresh: its newest text.
- Images over 2 MB don't fit in the memory iOS gives a widget. They appear once you open the app.
- Tapping a clip opens Clipp, which copies it. iOS doesn't let a widget write to the clipboard.

## Code

| Path | What |
| --- | --- |
| `Clipp/` | The app |
| `ClippWidget/` | The widget extension |
| `ClippShareExtension/` | The share sheet extension |
| `Shared/` | The widget's data and layout, used by both app and widget |
| `Config/Identity.xcconfig` | Bundle ID, app group and team |

Launch a Debug build with `-ClippDemo` for sample data, `-ClippDemoImage` to also open an image, or `-ClippDemoWidget` for the widget layouts. `scripts/ios_screenshots.sh` captures all three.
