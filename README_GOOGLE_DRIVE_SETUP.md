# LockDX — Google Drive Setup Guide (100% Free, Zero Backend Server)

LockDX stores everything directly inside **your own Google Drive** using two strictly separated OAuth scopes:

- `https://www.googleapis.com/auth/drive.appdata` — Hidden app-private folder storing **AES-256-GCM encrypted** passwords, custom entry names, encrypted password folders, notes, Recycle Bin items, and `vault_manifest.enc`.
- `https://www.googleapis.com/auth/drive.file` — Visible regular Drive folder named **`LockDX Vault`** storing **unencrypted** normal files inside 5 default subfolders (`Documents`, `Photos`, `Videos`, `APKs`, `Other Files`) plus any custom folders you create inside LockDX.

> **No custom server, no Firebase, no Google Photos library scope, and zero billing required.**

---

## Step 1: Create a Free Google Cloud Project & Enable Google Drive API

1. Open [Google Cloud Console](https://console.cloud.google.com/).
2. Click **Select a project → New Project**, name it `LockDX`, and click **Create**.
3. Go to **APIs & Services → Library**.
4. Search for **Google Drive API**, open it, and click **Enable**.

---

## Step 2: Configure the OAuth Consent Screen

1. Go to **APIs & Services → OAuth consent screen** (or **Google Auth Platform**).
2. Choose **External** and click **Create**.
3. Fill in:
   - **App name:** `LockDX`
   - **User support email:** your Gmail address
   - **Developer contact email:** your Gmail address
4. Add **Scopes** (click **Add or Remove Scopes**):
   - `https://www.googleapis.com/auth/drive.appdata`
   - `https://www.googleapis.com/auth/drive.file`
5. Under **Test users**, add **your Gmail address** (required while app publishing status is *Testing*).
6. Save and finish.

---

## Step 3: Get Your APK SHA-1 Fingerprint

If you installed the APK built with the **default debug signing fallback**, run:

```bash
keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android
```

Or to inspect the exact SHA-1 of a downloaded `.apk` file:

```bash
keytool -printcert -jarfile app-release.apk
```

Copy the **`SHA1`** value (example format: `AA:BB:CC:DD:...`).

---

## Step 4: Create the Android OAuth Client ID

1. Go to **APIs & Services → Credentials → Create Credentials → OAuth client ID**.
2. Choose **Application type:** `Android`.
3. Set:
   - **Name:** `LockDX Android`
   - **Package name:** `com.ajaydx.lockdx`
   - **SHA-1 certificate fingerprint:** paste the SHA-1 from Step 3.
4. Click **Create**.

Wait ~5 minutes for Google OAuth propagation, then open LockDX and tap **Sign In with Google**.

---

## Step 5 (Optional): Fixed Release Keystore in GitHub Secrets

If you build APKs through `.github/workflows/build_apk.yml` and want the **same SHA-1 across every future APK update** (so Google Sign-In never breaks and Android installs updates smoothly without uninstalling):

1. Generate a keystore once:
   ```bash
   keytool -genkey -v -keystore lockdx-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias lockdx
   ```
2. Base64-encode it:
   ```bash
   base64 -w 0 lockdx-upload.jks
   ```
3. In your GitHub repo **Settings → Secrets and variables → Actions**, add:
   - `ANDROID_KEYSTORE_BASE64`
   - `ANDROID_KEYSTORE_PASSWORD`
   - `ANDROID_KEY_ALIAS` (`lockdx`)
   - `ANDROID_KEY_PASSWORD`
4. Add the release keystore SHA-1 to your Android OAuth Client ID in Google Cloud Console.

When these secrets are absent, Gradle automatically falls back to debug signing so CI builds always succeed.

---

## Privacy & File Behavior Notes

- **Split storage:** Encrypted passwords never appear in My Drive. Unencrypted files in `LockDX Vault` stay normal and readable directly in Google Drive without needing LockDX.
- **Large files & APKs:** Single Vault files up to **500 MB** are supported using Google Drive v3 `uploadType=resumable` chunked uploads (256 KB-aligned chunks streamed from disk via `RandomAccessFile` with live `%` progress).
- **Safe `.apk` handling:** LockDX intentionally does **not** request `REQUEST_INSTALL_PACKAGES`. Use **Save to Downloads**, **Share**, or **Open in Google Drive** and install from Files.
- **Google Photos:** LockDX does not request Google Photos library access; pick photos/videos directly from the Vault `+` button to save them inside `LockDX Vault`.
