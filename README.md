<p align="center">
  <img src="QAD.png" width="112" alt="QuickBox Admin Dashboard green cube logo">
</p>

<h1 align="center">QuickBox Admin Dashboard</h1>

<p align="center">
  Monitor your QuickBox Pro server and manage its services from your iPhone, iPad or Mac.
</p>

<p align="center">
  <strong><a href="https://apps.apple.com/app/id6838845611">Download free on the App Store</a></strong>
</p>

## Try the dashboard

Install the app from the App Store. On first launch, leave the demo details in place and tap **Open demo dashboard**. Explore the screens with sample data and service controls disabled. You can try it without a server, Xcode or a GitHub download.

To manage a live server, sign in with your QuickBox Pro administrator account over HTTPS. Some system and network details require a read API key.

<table>
  <tr><th width="33%">Applications</th><th width="33%">System</th><th width="33%">Streaming</th></tr>
  <tr>
    <td width="33%"><img src="Applications.png" width="100%" alt="Demo services showing running, stopped and update states"></td>
    <td width="33%"><img src="System.png" width="100%" alt="CPU, memory, swap and disk usage with live graphs"></td>
    <td width="33%"><img src="Streaming.png" width="100%" alt="Active playback, transcoding counts and recent library additions"></td>
  </tr>
</table>

## What you can do

- **Manage services.** See which apps are running, spot available updates and start, stop or restart supported services.
- **Check server health.** Track CPU, memory, swap and storage usage. Check uptime and compare installed versions when troubleshooting.
- **Investigate slow connections.** Compare live upload and download rates with link capacity. Review speed tests, latency and packet loss where available.
- **Monitor streaming activity.** See active sessions, distinguish direct playback from transcoding and browse recent movie and TV additions. The dashboard shows playback activity for administrators. Media stays in your player.
- **Keep an eye on the server with widgets.** See a snapshot of dashboard activity without opening the app.

## How the app handles data

The app sends sign-in requests and service commands to the QuickBox server you configure. On a live server, restarting a service can interrupt other users.

Remembered credentials and the optional read key use Apple Keychain. The app saves preferences and the server address in UserDefaults. The widget can access shared dashboard snapshots and session information, so consider what others can see on your screen.

For TV artwork and episode details, the app can send a series title or identifier and episode numbers to TVmaze.

## Explore the source

The repository is here for anyone who wants to inspect how the app works.

| File | What to look for |
| --- | --- |
| [MyApp.swift](MyApp.swift) | The SwiftUI entry point opens the dashboard. |
| [ContentView.swift](ContentView.swift) | Follow `QuickboxModel` for sign-in and refresh, `QuickboxAPI` for requests and `APIKeychain` for credential storage. Compare live behaviour with `startDemo()`. |
| [QAD_Widgets.swift](QAD_Widgets.swift) | See how widgets read shared snapshots and refresh their data. |

<details>
<summary>Build the project in Xcode</summary>

Extract the [source archive](QAD-Source.zip) and open `QuickBox Admin Dashboard.xcodeproj` in Xcode 27.2. Select the QuickBox Admin Dashboard scheme and an iOS 27.2 simulator, then run the app.

For a signed build, choose your own development team for both targets. Replace `com.example.qad` consistently in the project, both entitlements and both Swift files that use the shared groups. Replace `EXAMPLETEA` with your App ID prefix. Configure matching App Group and Keychain Sharing capabilities for the app and widget. Keep signing settings local.

</details>

When reporting issues, remove addresses, credentials, cookies, user names and viewing activity from logs and images.
