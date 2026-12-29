# SwiftEcho

A native macOS music player built on [Echo](https://github.com/brahmkshatriya/echo). It keeps Echo's engine and its
extensions, and replaces the interface with one written in SwiftUI.

SwiftEcho is not an official Echo app. Please report its problems here, not to Echo's developers.

## What it does

- Plays music from Echo extensions and from folders and files on your Mac
- Home, Search and Library, with album, artist and playlist pages
- Lyrics, word by word where an extension offers them, and a queue you can rearrange
- A full-window player in four styles, which also plays videos
- Controls in the menu bar

Extensions that draw their own interface do not work yet. SwiftEcho comes without any
streaming extensions: add them from a file, a link or a shortcode.

## Install

You need a Mac with Apple silicon and macOS 14 or later.

1. Download the `.dmg` from [Releases](https://github.com/swipywimpy/SwiftEcho/releases/latest), open it and drag
   SwiftEcho to Applications.
2. Open SwiftEcho. macOS says that it can't check the app, because it isn't notarized by Apple. Close that message.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**. You only do this once per version.

After an update, macOS may ask for your login password so SwiftEcho can read the sign-ins it saved in your keychain.

SwiftEcho asks GitHub once a day whether there is a new version. You can turn that off in Settings → General.

## Build

You need Xcode 27, JDK 21 and Rust:

```
brew install openjdk@21 rustup
rustup default stable
```

Then open `apps/macos/EchoMac.xcodeproj` and run it. The first build takes a while, and downloads SDL3.

- `apps/macos/test.sh` runs the tests.
- `apps/macos/package.sh` makes the `.dmg`.

The interface is in `apps/macos/EchoMac`, and the Kotlin code that connects it to Echo's engine is in
`apps/macos/src`. Everything else is Echo, almost unchanged: `client` holds its engine, and the other folders in
`apps` hold its own apps.

## License

SwiftEcho is free software under the [GPL-3.0](LICENSE), as is Echo.

Echo is by Shivam Brahmkshatriya and contributors. SwiftEcho is by swipywimpy and Claude.
