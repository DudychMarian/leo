# App Store release checklist

## 1. Make it yours (in Xcode → target Leo → Signing & Capabilities / Build Settings)
- [ ] **App name.** App Store names must be unique, so check "Leo" is free. Search the App Store and
      App Store Connect, then change `INFOPLIST_KEY_CFBundleDisplayName`. Also update the text that says "Leo"
      (camera prompt, export file name, notification alert).
- [ ] **Bundle ID.** Change `com.example.leo` to a reverse-DNS ID you own, e.g. `uk.co.yourname.leo`.
- [ ] **Team.** Select your Apple Developer team. This needs a paid Apple Developer Program membership.
- [ ] **AppConfig.swift.** Set `privacyPolicyURL` and `supportEmail`.
- [x] **Icon.** Made from your Leo fox logo (`Design/leo-logo.webp`). Re-export a sharper 1024×1024 PNG from the original artwork if you have one.

## 2. Privacy
- [ ] Host `PRIVACY.md` at a public URL. App Store Connect requires a privacy policy URL.
- [ ] App Privacy questionnaire in App Store Connect: **Photos** and **Other User Content** are collected,
      used for App Functionality, **not linked** to the user, **not used for tracking** (AI estimates).
      This matches `PrivacyInfo.xcprivacy`.
- [x] `PrivacyInfo.xcprivacy` declares photos and user content for AI estimates, no tracking, UserDefaults (CA92.1).
- [x] The app asks for consent before the first AI estimate and names Anthropic (App Review 5.1.2(i)).

## 2b. Backend for calorie estimates
- [ ] Deploy `Backend/` to Vercel (see `Backend/README.md`) with `ANTHROPIC_API_KEY` and `LEO_APP_TOKEN` set.
- [ ] In `AppConfig.swift`, set the Release `estimateURL` and `apiToken` to match.
- [ ] Give App Review a note that estimates need network access and how to try one.
- [x] Camera usage description is set. Photo library access goes through PhotosPicker, which needs no permission.
- [x] Export compliance: `ITSAppUsesNonExemptEncryption = NO`.

## 3. Test on a real device
- [ ] Camera capture, photo library, editing and deleting entries
- [ ] Reminders fire, and denying notifications shows the "Open Settings" alert
- [ ] CSV export opens in Files or Numbers
- [ ] Dark mode, Dynamic Type at its largest size, VoiceOver on the main flows
- [ ] Fresh install with no data: empty states make sense

## 4. Build and upload
- [ ] Bump `MARKETING_VERSION` (1.0) and `CURRENT_PROJECT_VERSION` (build number, +1 for every upload).
- [ ] Xcode → set the destination to *Any iOS Device* → **Product → Archive**.
- [ ] Organizer → **Distribute App → App Store Connect → Upload**.
- [ ] Try the build with TestFlight first.

## 5. App Store Connect listing
- [ ] Create the app record: name, primary language, bundle ID, SKU.
- [ ] Category: Health & Fitness (or Food & Drink).
- [ ] Screenshots: 6.9" iPhone (1320×2868) is required. Run the simulator with `-seedSampleData -inMemoryStore`
      and use ⌘S to save screenshots. Use your own food photos, not stock images or anything from other apps.
- [ ] Description, keywords, support URL, privacy policy URL, age rating (4+).
- [ ] Review notes: "No login required. All data is stored locally on the device."
- [ ] Health claims: describe it as a journal for awareness. Don't make medical or diet-treatment claims
      (App Review Guideline 1.4.1).
