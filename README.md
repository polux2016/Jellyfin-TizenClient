# Jellyfin-TizenClient

A [Jellyfin](https://jellyfin.org) client for Samsung Smart TVs running Tizen, including every model of **Samsung The Frame**.

It packages the official [jellyfin-web](https://github.com/jellyfin/jellyfin-web) interface as a Tizen TV web app (`.wgt`). The wrapper is based on [jellyfin/jellyfin-tizen](https://github.com/jellyfin/jellyfin-tizen).

> This is a community project. It is not affiliated with or endorsed by the Jellyfin project or Samsung.

## Compatibility

| TV year | Tizen | Supported |
|---|---|---|
| 2017 (first The Frame) | 3.0 | ✅ minimum target (`required_version="3.0"`) |
| 2018–2025 | 4.0 – 9.0 | ✅ |

jellyfin-web is transpiled for Chrome 47+, the browser engine in Tizen 3.0, so one package runs on every supported year.

**Server requirement: Jellyfin 10.11.x.** The app bundles jellyfin-web from the `release-10.11.z` branch.
- 10.10 servers usually connect, but they are not supported.
- Servers older than 10.10 are refused with *"This server needs to be updated"*.

To target another server version, rebuild with `-WebRef` (for example `-WebRef release-10.10.z`).

## Prerequisites (Windows)

| Tool | Notes |
|---|---|
| Git | |
| Node.js 20+ with npm 9.6–10.x | jellyfin-web requires npm `<11` |
| [Tizen Studio 6.x CLI](https://developer.tizen.org/development/tizen-studio/download) | installed to `C:\tizen-studio` |
| Tizen packages `TV-SAMSUNG-Public-WebAppDevelopment` and `cert-add-on` | install with the package manager, see below |
| Samsung account | needed to create a Samsung certificate |

Install the Tizen packages from an **elevated** PowerShell:

```powershell
C:\tizen-studio\package-manager\package-manager-cli.exe install --accept-license TV-SAMSUNG-Public-WebAppDevelopment cert-add-on
```

## One-time setup

### 1. Enable Developer Mode on the TV

1. On the TV, open **Apps**.
2. Press **1 2 3 4 5** on the remote. On some remotes, use the on-screen number pad.
3. Switch **Developer mode** to **On**.
4. Enter the IP address of your PC.
5. Turn the TV off and on again. A *Developer Mode* banner appears in Apps.
6. Note the TV's IP address: **Settings → General → Network → Network Status → IP Settings**.

The TV and the PC must be on the same network.

### 2. Connect to the TV

```powershell
C:\tizen-studio\tools\sdb.exe connect <TV-IP>
C:\tizen-studio\tools\sdb.exe devices        # should list the TV, e.g. "192.168.1.50:26101  device  QE55LS03B"
```

### 3. Create a Samsung certificate

Retail Samsung TVs only install apps signed with a **Samsung** certificate that includes the TV's DUID (device ID).

1. Start the Certificate Manager: `C:\tizen-studio\tools\certificate-manager\certificate-manager.exe`.
2. Click **+** and choose **Samsung**, then **TV**.
3. Create a new certificate profile, for example `JellyfinTV`.
4. **Author certificate:** create a new one and set a password. Then sign in with your Samsung account in the browser window that opens.
5. **Distributor certificate:** choose privilege **Public** and add the TV's DUID.
   - If the TV is connected with `sdb`, the DUID is filled in automatically.
   - Otherwise, find it on the TV in the Developer Mode or Device Manager info.
6. Finish the wizard. The new profile becomes the active one.

Keep the generated files and passwords, stored by default in `C:\tizen-studio-data\keystore` and `%USERPROFILE%\SamsungCertificate`, private and backed up. **You need the same author certificate for every future update in the store.** Never commit them; `.gitignore` already excludes them.

### 4. Allow the certificate on the TV

```powershell
C:\tizen-studio\tools\ide\bin\tizen.bat install-permit -t <device-name-from-sdb-devices>
```

## Build and install

```powershell
# Full build: fetch and build jellyfin-web, prepare www/, package and sign dist/*.wgt
./scripts/build.ps1 -Profile JellyfinTV

# Build, install on the TV and launch
./scripts/build.ps1 -Profile JellyfinTV -Install -TvIp 192.168.1.50

# Repackage only (reuse the existing jellyfin-web build)
./scripts/build.ps1 -Profile JellyfinTV -SkipWeb -Install

# Build for a different server version
./scripts/build.ps1 -WebRef release-10.10.z
```

The script runs these steps:

1. Clones `jellyfin-web` into `.build/` and builds it with `USE_SYSTEM_FONTS=1`, which drops the bundled fonts to keep the package small.
2. Runs `npm ci`. Its `postinstall` gulp task copies the build into `www/` and injects `tizen.js`, `webapis.js` and a CSP tag.
3. Runs `tizen build-web` and `tizen package -t wgt`, which signs the app with your certificate profile.
4. With `-Install`, runs `tizen install` and `tizen run`.

## Testing in the TV emulator (no TV needed)

The Samsung TV emulator ships as the `TV-SAMSUNG-Public-Emulator` package, which runs the Tizen 10.0 TV image.

On AMD CPUs, and on Intel CPUs with Hyper-V, it needs the Windows feature **Windows Hypervisor Platform**. Enable it from an elevated PowerShell, then reboot:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform
```

1. **Start the emulator.** It takes about 20 seconds to boot.
   ```powershell
   C:\tizen-studio\tools\emulator\bin\em-cli.bat launch -n T-samsung-10.0-x86_64
   ```
2. **Allow the emulator in your certificate.** The emulator only accepts apps signed with a **Samsung** certificate whose distributor certificate includes the emulator's DUID.
   - Get the DUID with:
     ```powershell
     C:\tizen-studio\tools\sdb.exe shell 0 getduid
     ```
   - Add it in the Certificate Manager.
3. **Build, install and launch.**
   ```powershell
   ./scripts/build.ps1 -SkipWeb -Profile JellyfinSamsung -Install
   ```
4. **Control the app.**
   - Use the remote on the right side of the emulator window.
   - Or use the PC keyboard: arrow keys to move, Enter to select, Esc or Backspace for Back.

Video playback in the emulator uses software decoding, so it is not representative of a real TV. Test playback on real hardware before publishing.

## Debugging on the TV

```powershell
# Start the app in debug mode; the output prints a port number
C:\tizen-studio\tools\sdb.exe shell 0 debug JFTizenCli.JellyfinTizenClient

# Forward that port to the PC
C:\tizen-studio\tools\sdb.exe forward tcp:9222 tcp:<port>
```

Then open `chrome://inspect` in Chrome and add `localhost:9222`, or open `http://localhost:9222` directly, to get DevTools for the app running on the TV.

To debug unminified code, build with `-DevBuild`.

## Publishing to the Samsung TV app store

Apps are published through **Samsung Apps TV Seller Office**: <https://seller.samsungapps.com/tv>.

1. **Register as a seller.**
   - Sign in with your Samsung account and apply to become a seller (a Samsung partnership account).
   - Samsung approves this manually, and it can take days to weeks.
   - Individual sellers may be limited for some countries.
2. **Check naming and branding first.**
   - "Jellyfin" and its logo are trademarks of the Jellyfin project.
   - Before submitting, either get written permission from the Jellyfin team, or rename the app and replace the icon (for example "MyMedia – client for Jellyfin").
   - Samsung reviewers reject apps that look like they impersonate a brand.
3. **Prepare the package.**
   - Bump `version` in `config.xml`. Every upload needs a higher version.
   - Build with your Samsung certificate profile (`./scripts/build.ps1 -Profile JellyfinTV`).
   - When you register the app, Seller Office may assign its own 10-character **package ID**. If it does, update the `package` and `id` attributes in `config.xml` (and the app ID in `scripts/build.ps1`) to match before uploading.
4. **Create the app in Seller Office.**
   - Register a new application and choose the **TV model years** it is offered for (2017+).
   - Choose the **countries**.
   - Upload the `.wgt` from `dist/`.
5. **Fill in the store listing.**
   - Title and description for each language.
   - Icons and screenshots in Samsung's required sizes. Take real screenshots from the TV.
   - Age rating and category.
   - **Privacy policy URL**: the app sends data to the user's own Jellyfin server. Describe what is stored on the TV (server address and access token) and that nothing is sent to you.
6. **Pass the reviews.**
   - Samsung runs pre-test and certification checks: launch time, remote-control navigation, the Back/Exit key, no crashes, and content policy.
   - Reviewers need a way to test the app. Give them a **demo Jellyfin server URL with test credentials** in the review notes; this is mandatory, because the app is empty without a server.
7. **Release.** After certification, set the release date. Later updates follow the same steps with a higher version, signed with the **same author certificate**.

## License

GPL-2.0, the same license as jellyfin-web and jellyfin-tizen. See [LICENSE](LICENSE).
