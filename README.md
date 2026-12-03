# LOCKED

Native iOS digital-discipline app. One combined daily limit across your social apps. When it's reached, the apps lock, your accountability partner gets a one-time unlock code by email, and everything auto-unlocks after 60 minutes if no code is used.

**Stack:** SwiftUI (iOS 17+) · FamilyControls / ManagedSettings / DeviceActivity · StoreKit 2 · Supabase (Auth, Postgres + RLS, Edge Functions) · Resend (email)

---

## 1. What's in the box

```
App/                    SwiftUI app (onboarding → auth → Today / Activity / Modes / Settings)
Shared/Core/            Code shared with every extension: config store, shield engine,
                        DeviceActivity scheduler, lockout coordinator, backend client, keychain
Shared/UI/              Design system (Forged Carbon / Titanium / Modena), tachometer gauge
Extensions/Monitor/     DeviceActivityMonitor — thresholds, schedules, lockout timer
Extensions/ShieldConfig/ Branded shield shown over blocked apps
Extensions/ShieldAction/ Shield buttons ("Send / Resend unlock code")
Extensions/Report/      DeviceActivityReport — usage gauge + Premium analytics (on-device only)
supabase/               Migrations (schema, RLS, triggers) + 13 edge functions
web/partner.html        Static page partners use to accept/decline (host anywhere)
Config/                 xcconfig (your IDs/keys) + StoreKit test config
project.yml             XcodeGen spec → generates LOCKED.xcodeproj
```

## 2. How enforcement works (and stays reliable)

| Piece | Mechanism |
|---|---|
| Combined daily limit | One `DeviceActivity` monitor (00:00–23:59) with **cumulative** events across all selected apps: stage 0 = limit, stage n = limit + n × relock allowance. |
| Lockout | Monitor extension applies a named `ManagedSettingsStore` shield and starts a one-shot 60-minute `DeviceActivity` interval. |
| Unlock code | Extension calls `issue-unlock-code` with a revocable **device key** (extensions can't safely share Supabase's rotating refresh token). Server generates a 6-digit code, stores only an HMAC, emails partner(s) via Resend. |
| Early unlock | App sends the code to `verify-unlock-code` (5 attempts, single-use, expires at auto-unlock). Server ends the lockout; app lifts the shield. |
| Auto-unlock | `intervalDidEnd` of the 60-min interval → `ShieldEngine.reconcile()`. |
| Self-healing | Every process calls `ShieldEngine.reconcile()` (idempotent: config + state → shields). The app, shield action and monitor all heal a missed callback. |
| Essentials | Never shielded — excluded even inside blocked categories, Strict lockouts, Sleep and Focus. Phone/emergency always work (iOS guarantees this). |
| Anti-impulse | Limit **increases** apply tomorrow; decreases apply now. Apps/essentials/partners can't be changed while restrictions are active. |
| Tamper alert | If Screen Time access is revoked in Settings, partners are emailed (`report-tamper`). |
| Strict Mode (Premium) | Lockouts block everything but essentials, `denyAppRemoval` during lockouts, Focus can't end early. |

Usage data never leaves the device — it's only rendered inside the Report extension (Apple's privacy model). Only lockout events sync.

## 3. Apple setup

1. **Request the Family Controls (Distribution) entitlement** — required for TestFlight/App Store: <https://developer.apple.com/contact/request/family-controls-distribution>. Request it for **all five** bundle IDs:
   `com.ewddigital.locked`, `.monitor`, `.shield-config`, `.shield-action`, `.report` (Development works immediately; approval usually takes days to weeks.)
2. In Certificates, Identifiers & Profiles, create the App Group `group.com.ewddigital.locked` and enable it (plus Family Controls) on all five identifiers. Enable **Sign in with Apple** on the main app ID.
3. Edit `Config/Locked.xcconfig`: Team ID, bundle ID, App Group, Supabase URL + anon key.
4. App Store Connect → create subscription group **LOCKED Premium** with `locked.premium.monthly` ($9.99, 7-day free trial optional) and `locked.premium.yearly` ($59.99).
5. App Store Connect → App Information → **App Store Server Notifications (V2)** URL:
   `https://<project-ref>.supabase.co/functions/v1/app-store-notifications`

## 4. Supabase setup

```bash
brew install supabase/tap/supabase
supabase login
supabase link --project-ref <project-ref>
supabase db push                                   # runs the migration
cp supabase/.env.example supabase/.env             # fill in values
supabase secrets set --env-file supabase/.env
supabase functions deploy                          # deploys all functions (config.toml sets verify_jwt)
```

Dashboard settings:
- **Auth → URL configuration:** add `locked://auth-callback` to redirect URLs.
- **Auth → Providers → Apple:** enable, client ID = your bundle ID (native sign-in).
- **Auth → SMTP:** use Resend's SMTP so confirmation emails come from your domain.

**Resend:** verify your sending domain, create an API key, set `EMAIL_FROM` (e.g. `LOCKED <unlock@yourdomain.com>`).

**Partner page:** put your Supabase URL + anon key into `web/partner.html`, host it (e.g. `yourdomain.com/partner`), and set `PARTNER_PAGE_URL`. This keeps email link-scanners from auto-accepting/declining.


## 5. Build

On a Mac with Xcode 16+:
```bash
brew install xcodegen
xcodegen generate
open LOCKED.xcodeproj
```
Run on a **physical iPhone** — Screen Time APIs don't function in the Simulator.

**Building from Windows (no Mac):**
1. Push the project to GitHub. `.github/workflows/ios-build.yml` compiles it on GitHub's Macs, which catches compile errors.
2. Connect the repo to **Codemagic** and follow the setup notes at the top of `codemagic.yaml` (App Store Connect API key, App IDs, device UDID).
3. Run **LOCKED · development build**. Codemagic creates the certificates and profiles automatically and produces a signed `.ipa`.
4. Install it on your registered iPhone with an over-the-air link (for example, upload the `.ipa` to Diawi and open the link on the phone).
5. Once Apple approves the Family Controls distribution entitlement, run **LOCKED · TestFlight** to ship to TestFlight and the App Store.

Don't re-sign the `.ipa` with Sideloadly or AltStore: that strips the Family Controls entitlement and blocking stops working.

Before submitting, update `AppConfig.privacyURL` to your real privacy policy.

## 6. Testing checklist

- Set a 5-minute limit with one app, use it → warning is skipped (<15 min), shield appears at 5 min, partner email arrives.
- Enter the code → apps unlock; use 15 more minutes → relock (stage 1), new code.
- Don't enter a code → apps unlock at the 60-minute mark, even with LOCKED closed.
- Airplane mode at lockout → shield "Send unlock code" button and reopening the app both retry.
- Turn off Screen Time access for LOCKED in Settings → partner gets a tamper email; Today shows "Protection is off".
- StoreKit: the scheme uses `Config/LOCKED.storekit` for local purchases.

## 7. Platform limits worth knowing

- iOS reports usage only to the Report extension; the app can't read minutes directly (the gauge is rendered by the extension).
- `DeviceActivity` intervals must be ≥ 15 minutes (Focus sessions and schedules enforce this).
- App/category tokens are device-specific; a new iPhone asks you to re-pick apps (the rest of your setup restores from your account).
- A user can always remove Screen Time access in Settings — LOCKED can't prevent that, so it alerts the partner instead.

## 8. Adult Content Protection (Premium)

On by default for Premium accounts. Settings live in `protection_settings` and **can't be changed by the client directly**. Every change goes through `protection-update`:

| Change | What happens |
|---|---|
| Tightening (block more, lower age limit, turn on Strict…) | Applied immediately; partners emailed |
| Weakening, with a partner | Partner emailed a one-time **approval code**; nothing changes until it's entered |
| Weakening, no partner | Applies immediately (add a partner to require approval) |

**Enforcement layers (Apple APIs only):**

| Layer | API | Covers |
|---|---|---|
| Adult website filter | `webContent.blockedByFilter = .auto(...)` | Safari/WebKit + in-app browsers. Private Browsing is unavailable while a filter is active |
| Curated + custom domains | `.auto`/`.specific` sharded across named stores (40 per store, because iOS silently ignores more than ~50) | `blocklist_domains` table (editable from the dashboard) + user list |
| SafeSearch | `NEDNSSettingsManager` → CleanBrowsing DoH (Adult filter; Family filter in Strict, which also forces YouTube Restricted Mode and blocks proxy/VPN sites) | All apps using system DNS |
| Explicit media | `media.denyExplicitContent`, `denyBookstoreErotica` | Music, podcasts, books |
| High-risk apps | `appStore.maximumRating`, always-on app shields, `denyAppInstallation` | Hides apps above an age rating, blocks chosen apps, stops installing new ones |
| Strict bypass prevention | `denyAppRemoval`, `dateAndTime.requireAutomaticDateAndTime`, stricter DNS | Deleting LOCKED, changing the clock, using proxies |

**Alerts to partners:** every applied change, any approval request, PIN set or reset, 5 wrong PINs (which also locks settings for 15 min), DNS filter switched off, Screen Time access revoked, LOCKED signed in again on a device (reinstall), and the subscription ending. Sign-out, account deletion and removing your only partner are blocked while protection is on.

**What iOS does not allow:** no app can scan images or video inside other apps. LOCKED filters what it can detect (websites, DNS, search, Apple media) and *restricts* apps it can't inspect. The app UI says this plainly. An active VPN can override system DNS (block VPN apps, or use Strict Mode). Apple's `.auto` filter only applies to WebKit, so on EU devices, non-WebKit browsers should be listed as high-risk apps.

**Setup:** run the second migration. Deploy `protection-update`, `protection-approve` and `protection-pin`. Enable the **Network Extensions → DNS Settings** capability on the app ID (already in `project.yml`).

## 9. Men / Women styles (visual identity)

Users choose **Men** or **Women** on the very first onboarding screen and can switch any time in **Settings › Style**. It is purely visual (Men is stored as `original` in code and the database): every feature, limit, protection layer, unlock flow and price is identical.

| | Men | Women |
|---|---|---|
| Palette | Matte black · soft silver · signal yellow | Espresso · warm ivory · blush pink · champagne gold |
| Type | SF Pro bold, extended sans wordmark | New York serif headings, numbers and wordmark |
| Surfaces | Crumpled matte texture | Satin sheen with a soft blush glow |
| Shapes | 18 pt cards, 22 pt buttons | 22 pt cards, pill buttons, lighter icon weights |
| App icon | Yellow // on black | Champagne // on espresso (alternate icon) |

How it works:
- `ThemeIdentity` lives in the App Group, so the shield screens and the Screen Time report extension render in the same identity.
- Every semantic colour resolves per identity *and* per light/dark at render time (`Color.themed`).
- Switching rebuilds the view tree. Navigation, tab and all data live in `AppModel`/`SharedStore`, so nothing is lost.
- The choice is saved through onboarding, written to `profiles.theme_identity` at sign-up, and restored on sign-in on any device (run migration `20261112020000_theme_identity.sql`).
- The Home Screen icon follows the identity via `setAlternateIconName` (iOS shows a brief confirmation).
