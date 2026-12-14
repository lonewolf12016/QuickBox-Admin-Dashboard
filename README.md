# QuickBox Admin Dashboard

QuickBox Admin Dashboard is a SwiftUI app for people who administer a QuickBox Pro server from an iPhone, iPad or Mac. It shows installed services, system health, network activity and streaming sessions. Administrators can also start, stop and restart supported services.

**[Download the Xcode project](QAD-Source.zip)** to build the app. The archive preserves the folder structure, assets, entitlements and shared schemes. The three Swift files beside it are identical copies for browsing and comparing revisions on GitHub.

## Try the dashboard

1. Extract QAD-Source.zip and open QuickBox Admin Dashboard.xcodeproj in Xcode 27.2.
2. Select the QuickBox Admin Dashboard scheme and an iOS 27.2 simulator. Run the app.
3. On a fresh install, leave the sample address and both demo fields as supplied, then choose **Open demo dashboard**. This loads sample records without a QuickBox account.

For a signed build, choose your own development team for both targets. Replace `com.example.qad` consistently in the project, both entitlements and both Swift files that use the shared groups. Replace `EXAMPLETEA` with your App ID prefix. Configure the matching App Group and Keychain Sharing capabilities for the app and widget. Keep your signing configuration local.

## How it works

| Source | Where to look |
| --- | --- |
| [MyApp.swift](MyApp.swift) | The SwiftUI entry point opens ContentView. |
| [ContentView.swift](ContentView.swift) | Search for `QuickboxModel` for sign-in, refresh and service actions. Compare `startDemo()` with live requests in `QuickboxAPI`. Search for `APIKeychain` to inspect credential storage. |
| [QAD_Widgets.swift](QAD_Widgets.swift) | The widget reads a shared dashboard snapshot and can refresh data using shared credentials. |

### What data goes where?

- **QuickBox** receives sign-in and dashboard requests over HTTPS. An optional read API key enables additional monitoring. Service actions can affect a live server. Try the demo before connecting.
- **On device**, the app uses Keychain for remembered credentials and the read key. The server URL and preferences use UserDefaults. The app and widget share snapshots through an App Group and can share session information through Keychain. Widgets can display information on your device while the app is closed.
- **TVmaze** can receive series titles or identifiers and episode numbers when the app looks up television metadata and artwork. See the calls to `api.tvmaze.com` in ContentView.swift.

This source snapshot uses example identifiers and synthetic demo data. It excludes signing materials, developer settings, internal notes and store screenshots. When reporting issues, remove addresses, credentials, cookies, user names and viewing activity from logs and images.
