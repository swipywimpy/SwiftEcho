# SwiftEcho

A native macOS music player built on [Echo](https://github.com/brahmkshatriya/echo). Keeping Echo's engine and its
extension compatibility, and replaces the interface with one written in SwiftUI.

SwiftEcho is not an official Echo app. Please report its problems [here](https://github.com/swipywimpy/SwiftEcho/issues), not to Echo's developers.

# ! Extensions that draw their own interface do not work yet !

## What it does

- Plays music from Echo's extensions, from folders, and from local files
- Home, Search and Library, with album, artist and playlist pages
- Word by word lyrics (if extension offers them), and a queue you can rearrange
- A full-window player in five styles

## Install

You'll need a Mac with Apple silicon and macOS 14 or later.

1. Download the `.dmg` from [Releases](https://github.com/swipywimpy/SwiftEcho/releases/latest), open it and drag
   SwiftEcho to Applications.
2. Open SwiftEcho. When macOS says that it can't check the app, close that message.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**.

SwiftEcho comes without any streaming extensions: add them from a file, a link or a shortcode.
After an update, macOS may show warning that it can't check the app or ask for your login password so SwiftEcho can read the sign-ins it saved in your keychain.

SwiftEcho asks GitHub once a day whether there is a new version. You can turn it off in Settings → General.

## Build

You need Xcode 27, JDK 21 and Rust:

```
brew install openjdk@21 rustup
rustup default stable
```

Then open `apps/macos/EchoMac.xcodeproj` and run it. The first build takes a while, and downloads SDL3.

- `apps/macos/test.sh` runs the tests.
- `apps/macos/package.sh` makes the `.dmg`.

Extensions that draw their own interface (`.edylib`) have to be made for SwiftEcho, as the ones for Echo do not fit. After a
build, make yours with `./gradlew echoPackageMacosArm64 -PechoNativeHostSdk=<this folder>/apps/macos/build/open-framework`.
SwiftEcho shows what they draw in a feed. They run without the sandbox other extensions have.

The interface is in `apps/macos/EchoMac`, and the Kotlin code that connects it to Echo's engine is in
`apps/macos/src`. Everything else is Echo, almost unchanged: `client` holds its engine, and the other folders in
`apps` hold its own apps.

## License

SwiftEcho is free software under the [GPL-3.0](LICENSE), as is Echo.

Echo by Shivam Brahmkshatriya and contributors. SwiftEcho by swipywimpy (and honourable mention Claude).
