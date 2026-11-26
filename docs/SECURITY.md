# Security design

## Vault format (v1)

```text
master password ──Argon2id(salt, m=64 MiB, t=3, p=1)──▶ KEK (256-bit)
KEK ──AES-256-GCM──▶ wrappedKey = Enc(DEK)
DEK ──AES-256-GCM──▶ payload    = Enc({entries, settings})
```

- The **DEK** (data-encryption key) is random and generated once per vault.
  The password only protects the DEK, so changing the password re-wraps one
  key instead of re-encrypting everything. Later unlock methods (biometrics,
  recovery key, more devices) can each add their own wrapper of the same DEK.
- Every encryption uses a fresh random 96-bit nonce. GCM authenticates the
  ciphertext, so a wrong password or any modification is detected.
- The payload's associated data includes the `revision` number, so the
  plaintext revision can't be edited to make an old file look new. A client
  that remembers the highest revision it has seen can then refuse a rollback.
  This matters for sync.
- KDF parameters are stored in the file and checked against safe bounds when
  opened, so a crafted file can't hang the app or run it out of memory. The
  parameters can be raised in later versions without breaking old vaults.
- Writes go to a temp file that is then renamed over the vault, so a crash
  never leaves a half-written vault. On Linux and macOS the file is `chmod 600`.

Implementation: `lib/src/vault/vault_crypto.dart`, tests in `test/vault_test.dart`.

## Export and import

- **Export is gated.** Before exporting, the OS must confirm the device owner
  (fingerprint, face, or the device PIN/pattern/password, via `local_auth`).
  Where it can't check (Linux, no screen lock set, a failed attempt or a
  lockout), the app asks for the master password instead, which is never a
  weaker proof. Dismissing the prompt cancels the export.
- **The export is its own vault file.** It gets a fresh data key and is
  sealed with a password chosen for the file (same Argon2id + AES-256-GCM
  format), so it shares nothing with the live vault and stays readable after
  the master password changes.
- **The export dialog warns before writing anything:** the file holds every
  key, only its password protects it and offline guessing is unlimited, a
  forgotten password can't be reset, old exports outlive password changes,
  and it shouldn't go through email, chat or shared folders. The person must
  tick an acknowledgement before exporting.
- **Import merges and never deletes.** New keys are added; a key in both
  keeps whichever copy was edited last. A summary is shown before anything
  is written. Import isn't gated, since it only adds data to an unlocked
  vault.

Implementation: `lib/src/ui/backup_flows.dart`, `lib/src/backup_platform.dart`,
tests in `test/backup_test.dart`.

## What it protects against

| Threat | Mitigation |
| --- | --- |
| Stolen or copied vault file, lost backup | Argon2id + AES-256-GCM; offline guessing costs 64 MiB per attempt |
| Shoulder surfing | Keys masked by default, revealed only on request |
| Screenshots, screen recording, recent-apps preview (Android) | `FLAG_SECURE` |
| Clipboard left holding a key | Auto-clear after a timeout; Android sensitive-clip flag |
| Device left unlocked | Inactivity auto-lock, checked again on app resume |
| Someone with the unlocked device exporting everything | Export needs the OS owner check or the master password |
| Keyboard learning or suggestions capturing keys | IME suggestions and personalised learning turned off on secret fields |

## What it does not protect against

- **Malware or anyone with control of the unlocked device.** While the vault
  is unlocked, decrypted keys are in process memory. Dart cannot reliably wipe
  memory, so locking drops every reference, but the bytes stay in memory until
  they are garbage-collected and overwritten.
- **Clipboard history tools.** Windows clipboard history (Win+V) and cloud
  clipboard, KDE Klipper and similar tools may keep a copy. *Planned:* on
  Windows, add the `ExcludeClipboardContentFromMonitorProcessing` /
  `CanIncludeInClipboardHistory=0` clipboard formats through a method channel
  in the Windows runner, the same way the Android channel works.
- **Weak master passwords.** The app requires at least 8 characters and shows a
  strength meter. A long passphrase is strongly recommended, especially once
  cloud sync exists.
- **Background clipboard reads on Android 10+.** If the app is in the
  background when the timer fires, Android may not let it check the clipboard,
  so it skips the wipe rather than overwrite something else. Android 13+
  clears the clipboard on its own after a while.

## Roadmap

1. Windows clipboard-history exclusion (see above).
2. Biometric or OS-keystore quick unlock: an extra DEK wrapper sealed by a key
   held in Android Keystore, Windows Hello or the macOS/iOS Keychain. The master
   password stays required after restarts and every N days.
3. Printable recovery key, as one more DEK wrapper.
