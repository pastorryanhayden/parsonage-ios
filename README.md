# Parsonage for iPhone

The SwiftUI client for the Parsonage family app. This first version supports email/password sign-in with authenticator or recovery codes, a seven-day agenda with meals, and a monthly calendar with named event bars.

## Run locally

1. Open `Parsonage.xcodeproj` in Xcode.
2. Select the **Parsonage** scheme and an iPhone simulator, then click **Run**.
3. Sign in with an existing Parsonage account. Create an account, accept invitations, or manage calendar reminders on the [Parsonage website](https://parsonage.haydenindustries.com/app).

The app targets iOS 17 or later. The project file is checked in. When adding or removing source files, run `xcodegen generate` from the repository root to regenerate it. To run on a physical device, select your signing team in Xcode.

Run the simulator tests with **Product → Test** in Xcode. They cover the week response, month date boundaries, and overlapping and multi-day event bars.
