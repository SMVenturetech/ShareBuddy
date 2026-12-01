# XpenseSplit (`v1.1.0`)

Multi-user expense-sharing Android app built with **Flutter**, paired with a **Cloudflare Workers + Cloudflare D1 (SQLite)** backend and an in-browser web preview (`prototype/index.html`).

> *A product of SMVENTURE.*

---

## Features

- **Account & Verification:** Email/password login, **6-digit Email OTP verification on Sign Up**, **Forgot Password** reset via email OTP (Resend), and **In-App Account Deletion**.
- **Groups & Invites:** Create multi-currency groups (`INR`, `USD`, `EUR`, `GBP`, `AED`), join via **6-character Invite Code**, add members by email, or **Quick-Add friends from past trips**.
- **Flexible Expense Splits:** Equal, exact, and percentage splits; include/exclude specific members; tap any expense to **view split breakdown, edit, or delete**; split summary badges (`Split among 4/5 • Excl. ...`); 10 categories (`Food`, `Groceries`, `Fuel`, `Parking`, `Toll`, `Travel`, `Entertainment`, `Home`, `Shopping`, `Other`).
- **Smart Settlements & Balances:** Simplified debts, group-scoped **Settle Up** (only showing members belonging to the selected group), support for recording 3rd-party settlements between any two group members, **Category Spending Breakdown**, and **CSV Export**.
- **Grouped Activity Feed:** Activities grouped cleanly under collapsible/expandable group cards with `All Activity`, `You Lent`, and `You Borrowed` filters.
- **Completed Trips (Historic Archive):** Any group member can mark a group **Completed** (read-only archive with warning confirmation); **only the group creator** can **Reopen** it.
- **Profile & Per-Head Spend Stats:** Upload/edit profile picture & display name, view **Total Expenses You Spent On**, and see **Per-Head Cost & Your Share by Trip / Group**.
- **Light & Dark Mode:** `System`, `Light`, and `Dark` themes persisted locally, plus a quick **Sun/Moon switcher** right on the Home header.
- **Custom Branding:** Custom XpenseSplit adaptive Android launcher icon (`flutter_app/assets/icon/app_icon.png`) and `512×512` Play Store icon (`flutter_app/assets/icon/playstore_icon_512.png`).

---

## Project Structure

```text
ShareBuddy/
├── .github/workflows/
│   ├── build_apk.yml          # Runs tests, builds signed APK & AAB, publishes latest-test Release
│   └── deploy_backend.yml     # Migrates Cloudflare D1 schema/columns & deploys Worker API
├── cloudflare_backend/        # Cloudflare Worker REST API + Auth + D1 SQLite schema
│   ├── schema.sql
│   ├── wrangler.toml
│   └── src/
├── flutter_app/               # Flutter Android app (v1.1.0+2)
│   ├── pubspec.yaml
│   ├── assets/icon/           # app_icon.png (1024x1024) & playstore_icon_512.png (512x512)
│   ├── android/
│   ├── lib/
│   └── test/
└── prototype/
    └── index.html             # Single-file web preview synced with live Worker API
```

---

## GitHub Secrets Setup

Configure these in **GitHub (`SMVenturetech/ShareBuddy`) → Settings → Secrets and variables → Actions**:

### Backend (Required for `Deploy ShareBuddy Cloudflare Backend`)
1. `CLOUDFLARE_ACCOUNT_ID` — Cloudflare Account ID.
2. `CLOUDFLARE_API_TOKEN` — API token with **Workers Scripts: Edit** and **D1: Edit** permissions.
3. `JWT_SECRET` — Strong random string (32+ chars) for signing 30-day auth tokens and OTP HMACs.
4. `RESEND_API_KEY` — Resend API key from [resend.com](https://resend.com) (required for Sign Up & Password Reset OTP emails).
5. `RESEND_FROM` — Verified sender address (e.g. `XpenseSplit <noreply@mail.smventuretech.com>`).

### Play Store Release Signing (Optional for `Build XpenseSplit APK`)
If omitted, CI falls back to debug signing for test APKs. Add all 4 before uploading `.aab` to Google Play Console:
- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`
- `ANDROID_STORE_PASSWORD`

---

## Pushing Changes & Deploying

```powershell
cd C:\Users\sanoj.m\Downloads\MobileApp\ShareBuddy
git push origin main
```

- Pushing changes under `cloudflare_backend/**` automatically updates D1 (`sharebuddy-db`) and deploys `https://sharebuddy-api.sanumpzha.workers.dev`.
- Pushing changes under `flutter_app/**` runs `flutter test`, generates launcher icons, builds `.apk` & `.aab` (incrementing `versionCode` automatically via `${{ github.run_number }}`), and updates **`XpenseSplit-latest.apk`** under **GitHub → Releases (`latest-test`)**.

---

## Installing / Testing

- **Phone (1-tap download):** Open `SMVenturetech/ShareBuddy` → **Releases** → `XpenseSplit Latest Test Build` (`latest-test`) → download **`XpenseSplit-latest.apk`**.
- **Play Store bundle:** Download the **`XpenseSplit-release-aab`** (`app-release.aab`) artifact from **Actions → Build XpenseSplit APK**.
- **Browser preview:** Open [`prototype/index.html`](prototype/index.html) in Chrome/Edge.
