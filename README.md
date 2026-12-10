# Parsonage for iPhone

The SwiftUI client for the Parsonage family app. The bottom tabs are Week, Calendar, Meals, Groceries, and Journal. Open Family from the account menu on any tab. Sign in with email and password, including authenticator or recovery codes. Plan meals, maintain recipes and shopping lists, shop the whole list in the order of the store you're in, add calendar events, and choose reminders for individual events. Calendar offers Agenda, 3-Day, and Month views. Event details identify the source calendar and family members. Month displays colored event titles and multi-day bars. The Journal tab is the family's shared journal: write an entry and add photos from the library or camera.

To start a journal entry from the Home Screen, long-press the app icon and choose **New Journal Entry**, or add the Parsonage widget. Both open `parsonage://journal/new`.

The **Today** widget (small, medium, large and Lock Screen) shows what's left on today's family calendar and the day's planned meals, and switches to tomorrow at midnight. Tapping it opens the Week tab on today (`parsonage://today`). It reads the sign-in and the family that's showing in the app through the app group `group.com.haydenindustries.parsonage`, and keeps its last good copy for when Parsonage can't be reached. Signing out clears it.

## Run locally

1. Open `Parsonage.xcodeproj` in Xcode.
2. Select the **Parsonage** scheme and an iPhone simulator, then click **Run**.
3. Sign in with an existing Parsonage account. Create an account, accept invitations, or manage account security on the [Parsonage website](https://parsonage.haydenindustries.com/app).

The app targets iOS 17 or later. The project file is checked in. When adding or removing source files, run `xcodegen generate` from the repository root to regenerate it. To run on a physical device, select your signing team in Xcode for both the **Parsonage** app and the **ParsonageWidget** extension. Both targets use the App Groups capability with `group.com.haydenindustries.parsonage` (already in their entitlements files); with automatic signing, Xcode registers the group the first time you build.

Run the simulator tests with **Product → Test** in Xcode. They cover the week response, month date boundaries, and overlapping and multi-day event bars.
