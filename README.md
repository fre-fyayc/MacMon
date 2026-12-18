# MacMon

A calm, lightweight resource monitor for the Mac. It groups processes by
app, so you see at a glance which app uses your CPU, memory, and GPU, and
it lives in the menu bar.

<p>
  <img src="docs/images/window.png" width="560" alt="The MacMon window: CPU, memory, and GPU totals, and a list of apps with their CPU, memory, and GPU use">
  <img src="docs/images/panel.png" width="280" alt="The menu bar panel: totals and the top apps">
</p>

- **Apps, not process soup.** Safari's web pages count toward Safari, Xcode's compilers toward Xcode. Open an app (→) to see its processes.
- **CPU, memory, and GPU** per app and for the whole Mac, plus network in and out (View > Show Network).
- **Menu bar:** CPU and memory in percent, a small CPU graph, or just an icon. Click it for the top apps; right-click for the menu.
- **Quit or force quit** an app or a single process (right-click a row).
- **Search** apps and processes (⌘F). Sort by CPU, Memory, or GPU (⌘1, ⌘2, ⌘3).
- **Uses almost nothing itself:** about 0.5 % CPU and 45 MB of memory. It measures every process only while the window or the menu bar panel is open.
- **Private:** no network access, no accounts, nothing leaves your Mac.

## Install

Requires macOS 26 or later, on Apple silicon or Intel.

1. Download `MacMon-<version>.zip` from [Releases](https://github.com/fre-fyayc/MacMon/releases/latest) and double-click it.
2. Move **MacMon** to your Applications folder.
3. Open it. MacMon isn't signed with an Apple Developer ID yet, so macOS stops it the first time with
   "Apple could not verify MacMon…". Click **Done**, then open
   **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to MacMon.
   You only do this once.

   Prefer Terminal? `xattr -dr com.apple.quarantine /Applications/MacMon.app` does the same.

To start MacMon when you log in: **Settings > General > Open MacMon at login**.
Closing the window keeps MacMon in the menu bar; quit it from the menu bar item (right-click > Quit MacMon).

## Settings

**MacMon > Settings…** (⌘,): how often the window updates (1, 2, or 5 seconds),
what the menu bar shows, how many top apps the panel lists, system processes,
network, Open at Login, and the accent color.

## Build from source

Needs Xcode 26 or later (for the Swift 6.2 toolchain); there is no Xcode project, just a Swift package.

```sh
./build.sh --open                 # build, install to ~/Applications, and open
swift test --scratch-path ~/Library/Developer/MacMon/test-build   # unit tests
tools/selftest.sh                 # the app's own checks on this Mac
tools/package.sh 1.0.0            # a universal release zip in dist/
```

`CLAUDE.md` and `ARCHITECTURE.md` describe the code; `docs/` holds the brief, the user stories, and the fix log.

## License

MIT, see [LICENSE](LICENSE).
