<img src="assets/icon.svg" width="64" height="64" alt="">

# API Keychain

A small, secure Material 3 app to store API keys and copy them in one tap.
Built with Flutter for **Android, Windows, Linux**, plus macOS and iOS.

- **Encrypted vault**: one master password, Argon2id + AES-256-GCM. Keys are
  never written to disk in plaintext.
- **One-tap copy**: the clipboard clears itself after 30 s (configurable), and
  only if it still holds the key you copied. On Android the clip is flagged
  sensitive, so it stays out of the clipboard preview and keyboard suggestions.
- **Auto-lock** after inactivity (1–60 min), on resume, or with `Ctrl+L`.
- **Android hardening**: screenshots and the recent-apps preview are blocked,
  and the app opts out of Android cloud backup.
- **Key details**: tap or long-press a key to see its spending limit, expiry
  date, planned deletion date and notes. Keys that expire or are due for
  deletion within a week are flagged in the list. Editing needs your
  fingerprint, face, screen lock or master password.
- **Material You**: uses dynamic color where the platform has it, or pick one
  of ten theme colors in Settings; light and dark follow the system.
- **Search** by name, service or notes; masked previews like `sk-p••••••••3f9a`.

![Screenshots](docs/screenshots/phone.png)

Cloud sync is planned but not built yet. See [docs/CLOUD_SYNC.md](docs/CLOUD_SYNC.md).

## Run and build

Requires Flutter 3.41+.

```sh
flutter pub get
flutter run                      # pick a connected device or desktop
flutter test

flutter build apk --release      # Android
flutter build linux --release    # Linux  -> build/linux/x64/release/bundle/
flutter build windows --release  # Windows (build on Windows)
```

Before publishing to the Play Store, configure a release signing key in
`android/app/build.gradle.kts`. It currently signs release builds with the
debug key.

## Releases

Two manual workflows in the Actions tab build installers from `main` and
publish them as a GitHub release: a Windows setup `.exe`, a Linux `.deb` and
`.tar.gz`, and an Android `.apk`.

- **Release** publishes `x.x.y`, bumping `y` of the last release (the first is
  `0.0.1`). Its notes list the pull requests merged since the last release.
  Enter a version to change `x.x`, e.g. `0.1.0`.
- **Pre-release** publishes `x.x.x.y`, a pre-release of the next release (the
  first is `0.0.1.1`). Its notes list the pull requests merged since the last
  pre-release.

The logo is the app's own key icon on its teal tile: `assets/icon.svg`, with
`assets/icon.png`, `assets/icon_foreground.png` (Android adaptive icon) and
`assets/icon_ios.png` (full square, since iOS rounds the corners itself) as
1024 px renders. The installer workflow regenerates the Android and Windows
icons from them with `dart run flutter_launcher_icons`, and the Linux `.deb`
ships `assets/icon.svg`. After changing the logo, run the same command locally
and commit the platform icons it updates, including iOS and macOS.

## Where data lives

The vault is a single file, `vault.akv`, in the app's private support directory
(on Linux, `~/.local/share/dev.apikeychain.api_keychain/`). The exact path is
shown in **Settings → Storage**. The file holds only ciphertext and public KDF
parameters, so copying it somewhere else is safe as a backup. **If you forget
the master password, nobody can recover the keys.**

## Project layout

```text
lib/
  main.dart                    bootstrap
  src/app.dart                 theme, lock/unlock routing, activity tracking
  src/secure_clipboard.dart    copy + delayed clear, Android sensitive flag
  src/vault/
    vault_crypto.dart          file format and encryption (pure, unit-tested)
    vault_controller.dart      vault lifecycle, auto-lock, persistence
    vault_storage.dart         storage interface (the cloud-sync seam) + file impl
    api_key_entry.dart         entry and settings models
  src/ui/                      setup/unlock, list, editor, settings screens
android/.../MainActivity.kt    FLAG_SECURE + sensitive clipboard channel
docs/SECURITY.md               threat model and crypto details
docs/CLOUD_SYNC.md             cloud storage plan
```
