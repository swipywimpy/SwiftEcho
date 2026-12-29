# SwiftEcho

A native macOS music player built on [Echo](https://github.com/brahmkshatriya/echo). It keeps Echo's engine and
works with its `.ewasm` extensions, but replaces the interface with one written in SwiftUI.

SwiftEcho is not an official Echo app. Please report its problems [here](https://github.com/swipywimpy/SwiftEcho/issues), not to Echo's developers.

## What it can do

- Plays music from Echo's extensions, from folders, and from local files
- Plays videos too, in the full player and the small one
- Home, Search and Library, with album, artist and playlist pages
- Word by word lyrics (if the extension offers them), and a queue you can rearrange
- A full-window player in five styles
- Extensions can draw their own interface, if they are [made for SwiftEcho](#extensions-that-draw-their-own-interface)

## Install

You'll need a Mac with Apple silicon and macOS 14 or later.

1. Download the `.dmg` from [Releases](https://github.com/swipywimpy/SwiftEcho/releases/latest), open it and drag
   SwiftEcho to Applications.
2. Open SwiftEcho. When macOS says that it can't check the app, close that message.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**.

SwiftEcho comes without any streaming extensions: add them from a file, a link or a shortcode.
After an update, macOS may show a warning that it can't check the app or ask for your login password so SwiftEcho can read the sign-ins it saved in your keychain.

SwiftEcho asks GitHub once a day whether there is a new version. You can turn it off in Settings → General.

## Build

You need Xcode 27, JDK 21 and Rust:

```
brew install openjdk@21 rustup
rustup default stable
```

Then open `apps/macos/EchoMac.xcodeproj` and run it. The first build takes several minutes, and downloads SDL3.

- `apps/macos/test.sh` runs the tests.
- `apps/macos/package.sh` makes the `.dmg`.

The interface is in `apps/macos/EchoMac`, and the Kotlin code that connects it to Echo's engine is in
`apps/macos/src`. Everything else is Echo, almost unchanged: `client` holds its engine, and the other folders in
`apps` hold its own apps.

## Extensions that draw their own interface

These are `.edylib` files. They have to be made for SwiftEcho: the ones made for Echo do not load. SwiftEcho shows what
they draw in pages like Home.

**Only add ones you trust.** Unlike `.ewasm` extensions, they run without a sandbox.

To make one, build SwiftEcho first, then run this in your extension's folder:

```
./gradlew echoPackageMacosArm64 -PechoNativeHostSdk=<SwiftEcho's folder>/apps/macos/build/open-framework
```

## License

SwiftEcho is free software under the [GPL-3.0](LICENSE), as is Echo.

Echo by Shivam Brahmkshatriya and contributors. SwiftEcho by swipywimpy (and honourable mention Claude).
