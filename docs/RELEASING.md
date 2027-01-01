# Releasing

Installers are built by GitHub Actions (`.github/workflows/release.yml`). The repository needs a GitHub remote
first; none is set up yet:

```sh
git remote add origin git@github.com:<owner>/reqly.git
git push -u origin main
```

## A release

1. Set `version:` in `apps/reqly_app/pubspec.yaml`, for example `0.2.0+2`. The part before `+` is the release
   version, the part after it the build number. Set the same two values in `apps/reqly_app/lib/app_version.dart`.
2. In `CHANGELOG.md`, rename `## [Unreleased]` to `## [0.2.0] - <date>` and start a new empty Unreleased
   section above it. Run `make changelog` to copy it into the app. `make check` fails if the versions or the
   copy do not match, or the version has no section.
3. Commit, then tag and push:

   ```sh
   git tag v0.2.0
   git push origin v0.2.0
   ```

4. The workflow checks that the tag matches the pubspec version and that `CHANGELOG.md` has a section for it,
   and builds on macOS, Windows and Linux. It then publishes a GitHub release whose notes are that section
   (`tool/changelog_notes.sh`), followed by the list of commits. A version with a hyphen, such as
   `0.2.0-beta.1`, is published as a pre-release.

To try the packaging without publishing, open **Actions → Release → Run workflow**. The files appear as workflow
artifacts (`reqly-macos`, `reqly-windows`, `reqly-linux`).

## What is built

| OS | File | Notes |
| --- | --- | --- |
| macOS 11+ | `Reqly-<v>-macos.dmg` | Universal (Apple silicon and Intel). Drag to Applications. |
| Windows 10+ x64 | `Reqly-<v>-windows-x64-setup.exe` | Inno Setup. Installs for the current user without an administrator prompt; all users can be picked instead. Visual C++ runtime included. |
| Windows 10+ x64 | `Reqly-<v>-windows-x64.zip` | Portable: unzip and run `reqly.exe`. |
| Debian, Ubuntu x64 | `reqly_<v>_amd64.deb` | Installs to `/opt/reqly` with `reqly` on the path. Depends on GTK 3, libsecret and keybinder. |
| Linux x64 | `Reqly-<v>-linux-x86_64.AppImage` | Runs on most distributions. Needs GTK 3 and libsecret from the system. |
| Linux x64 | `Reqly-<v>-linux-x64.tar.gz` | Portable: unpack and run `./reqly`. |
| All | `SHA256SUMS.txt` | Checksums of every file. |

Uninstalling leaves the user's data in place: the database in the app support folder and the secret values in the
system keychain (on Windows, the encrypted `flutter_secure_storage.dat` next to the database).

## Signing (optional)

Without signing, macOS says the app "cannot be opened because the developer cannot be verified" (right-click,
Open, to run it the first time). Windows SmartScreen also warns. Add these repository secrets
(**Settings → Secrets and variables → Actions**) to sign. Each platform switches on by itself when its secrets
are present.

### macOS: Developer ID and notarisation

| Secret | Value |
| --- | --- |
| `MACOS_CERTIFICATE_P12` | Your "Developer ID Application" certificate and key, exported as .p12, then `base64 -i cert.p12` |
| `MACOS_CERTIFICATE_PASSWORD` | The .p12 export password |
| `MACOS_SIGNING_IDENTITY` | For example `Developer ID Application: Your Name (TEAMID)` |
| `APPLE_ID` | The Apple ID used for notarisation |
| `APPLE_TEAM_ID` | Your 10-character team ID |
| `APPLE_APP_PASSWORD` | An app-specific password for that Apple ID |

The app is signed with the hardened runtime and `macos/Runner/Release.entitlements`. Then the disk image is signed,
notarised with `notarytool` and stapled. With only the certificate secrets, the app is signed but not notarised.

### Windows: Authenticode

| Secret | Value |
| --- | --- |
| `WINDOWS_CERTIFICATE_PFX` | The code signing certificate as .pfx, then base64 |
| `WINDOWS_CERTIFICATE_PASSWORD` | Its password |

`reqly.exe` and the installer are signed with SHA-256 and a DigiCert timestamp. Certificates kept on a hardware
token or in a cloud HSM need a different signing step. Replace the two `signtool` steps for that.

### Linux

Not signed. `SHA256SUMS.txt` lets users check the downloads.

## Packaging locally

- macOS: `make dmg` builds a release and writes `dist/Reqly-<v>-macos.dmg` (ad-hoc signed).
- Linux (on a Debian or Ubuntu machine): `flutter build linux --release`, then
  `packaging/linux/package.sh <version> dist`.
- Windows: `flutter build windows --release`, copy the three Visual C++ DLLs next to `reqly.exe` as the workflow
  does, then `iscc /DAppVersion=<version> packaging\windows\reqly.iss`.
