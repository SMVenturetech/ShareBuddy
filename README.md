# ShareBuddy 💸🤝

Multi-user expense-sharing Android app built with **Flutter** and powered by **Cloudflare Workers + Cloudflare D1 (SQLite)**.

---

## Project Structure

```
ShareBuddy/
├── .github/workflows/
│   ├── build_apk.yml          # Builds ShareBuddy Android APK on GitHub Actions
│   └── deploy_backend.yml     # Creates/updates Cloudflare D1 DB & deploys Worker
├── prototype/
│   └── index.html             # Instant in-browser UI preview (open in Chrome/Edge)
├── cloudflare_backend/        # Cloudflare Worker REST API + Auth + D1 SQLite schema
│   ├── schema.sql
│   ├── wrangler.toml
│   └── src/
└── flutter_app/               # Flutter Android APK codebase
    ├── pubspec.yaml
    ├── android/
    └── lib/
```

---

## Step 1: Create & Push the `ShareBuddy` Repo on `SMVenturetech`

1. On GitHub (`SMVenturetech`), create a **New Repository** named `ShareBuddy` (leave it empty — no README/gitignore).
2. In PowerShell, push this folder:
   ```powershell
   cd C:\Users\sanoj.m\Downloads\MobileApp\ShareBuddy
   git init -b main
   git add .
   git commit -m "Initial ShareBuddy Flutter app and Cloudflare backend"
   git remote add origin https://github.com/SMVenturetech/ShareBuddy.git
   git push -u origin main
   ```

---

## Step 2: Deploy Cloudflare Backend via GitHub Actions

In **GitHub (`SMVenturetech/ShareBuddy`) → Settings → Secrets and variables → Actions**, add these 3 repository secrets:

1. `CLOUDFLARE_ACCOUNT_ID` — your 32-character Cloudflare Account ID.
2. `CLOUDFLARE_API_TOKEN` — Cloudflare API token with **Workers Scripts: Edit** and **D1: Edit** permissions.
3. `JWT_SECRET` — any strong 32+ character random string for signing login tokens.

Then go to **Actions → Deploy ShareBuddy Cloudflare Backend → Run workflow**.
The workflow log will print your live Worker URL:
`https://sharebuddy-api.<your-subdomain>.workers.dev`

---

## Step 3: Build & Install the Android APK

1. In **GitHub → Actions → Build ShareBuddy APK**, download `ShareBuddy-release-apk` (`app-release.apk`) and install it on your Android phone.
2. Open **ShareBuddy**, tap **Server: ...** at the bottom of the Login screen, paste your Worker URL (`https://sharebuddy-api.<your-subdomain>.workers.dev`), tap **Test**, then **Save**.
3. Sign up, create a group, and share the **6-character Invite Code** with friends!
