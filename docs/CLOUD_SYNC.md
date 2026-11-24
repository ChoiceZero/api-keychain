# Cloud sync: plan

Status: **planned, not implemented.** This document is the design to build from.

## Goals

1. **Zero-knowledge.** The cloud only ever stores ciphertext. Neither the
   storage provider nor we can read keys. The master password and DEK never
   leave the device unencrypted.
2. **Multi-device**: Android, Windows and Linux can all edit, and conflicts
   merge without losing entries.
3. **Offline-first.** The local file stays the source of truth, the app works
   without a connection, and sync catches up later.
4. **No backend to run** for the first version.

## Why the current design is already sync-ready

- The whole vault is one self-contained, opaque file (`vault.akv`): public KDF
  parameters, the wrapped DEK and the encrypted payload. Uploading it as-is is
  safe.
- A new device only needs the file and the master password, because the DEK
  wrapper travels with it. No key exchange is needed.
- All storage goes through `VaultStorage` (`lib/src/vault/vault_storage.dart`),
  so encryption and UI code don't need to change.
- `revision` is authenticated, which is the basis for rollback detection.

## Options considered

| | A. Bring your own storage (recommended first) | B. Our own sync backend |
| --- | --- | --- |
| What | Google Drive app folder, OneDrive app folder, Dropbox, WebDAV (Nextcloud and others) | Small API (e.g. Supabase, or a Go/Rust service with Postgres and S3) storing encrypted records |
| Cost and ops | None for us; the user's own quota | Hosting, accounts, uptime, abuse handling, GDPR |
| Trust | User picks the provider; self-hosting possible with WebDAV | Users must trust our infrastructure, even with E2EE |
| Granularity | Whole-file sync with optimistic concurrency | Per-entry records, real-time push |
| Enables | Backup and multi-device | Plus sharing and teams, audit log, push updates |
| Effort | Medium | High |

**Recommendation:** ship option A with two providers first: **Google Drive
`appDataFolder`** (covers most Android users, and works on desktop) and
**WebDAV** (self-hosters, Nextcloud, many NAS boxes). Add OneDrive or Dropbox
afterwards. Revisit option B only if sharing or teams become a goal.

## Format changes needed (vault v2)

The v1 payload is a plain list, which can't merge deletions. v2 adds:

```jsonc
{
  "format": "api-keychain-vault",
  "version": 2,
  "vaultId": "uuid",            // refuse to merge two different vaults
  "revision": 42,               // highest revision seen, plus one, on each save
  "kdf": { ... },
  "wrappedKeys": [              // was a single wrappedKey
    { "type": "password", "kdf": { ... }, "box": { ... } }
    // later: { "type": "recovery" }, { "type": "device", "deviceId": ... }
  ],
  "payload": { ... }            // encrypted, see below
}
```

Encrypted payload:

```jsonc
{
  "entries": [ { "id", "name", "secret", "service", "notes",
                 "createdAt", "updatedAt", "updatedBy": "deviceId" } ],
  "tombstones": [ { "id", "deletedAt", "deletedBy" } ],   // purge after 90 days
  "settings": { ... }
}
```

v1 files are migrated in place on first unlock.

## Storage interface changes

```dart
abstract interface class RemoteVaultStore {
  /// Returns null if no remote vault exists yet.
  Future<RemoteBlob?> download();

  /// Uploads only if the remote copy still has [ifMatch]; null means it must
  /// not exist yet. Throws [RemoteConflict] otherwise.
  Future<String /* new etag */> upload(String contents, {String? ifMatch});
}

class RemoteBlob { final String contents; final String etag; }
```

Every provider can do this. Drive has file `version` and `If-Match`, WebDAV
has `ETag` and `If-Match`, OneDrive and Dropbox have `eTag` and `rev`. The
local `FileVaultStorage` keeps working unchanged. A `SyncEngine` sits between
`VaultController` and the remote store.

## Sync algorithm

```text
on save (local):  write local file → mark dirty → schedule push (debounced 2 s)
on push:          upload(local, ifMatch: lastEtag)
                    ok       → lastEtag = new etag, clean
                    conflict → pull, merge, push again (bounded retries)
on pull (app start, resume, every 5 min while unlocked, "Sync now"):
                  download → open with the in-memory DEK
                    same vaultId? else stop and tell the user
                    remote.revision < highestSeen? → possible rollback: warn and don't apply
                  merge(local, remote) → save local → push if changed
```

**Merge** runs per entry `id`, on decrypted data, on the device:

- Present on one side only: keep it, unless the other side has a tombstone
  newer than its `updatedAt`.
- Present on both: newer `updatedAt` wins, with `updatedBy` as the
  deterministic tie-break. Optional: keep the losing secret as a "conflicted
  copy" entry when the two secrets differ, so a key is never silently lost.
- Settings: last writer wins.
- `revision = max(local, remote) + 1`.

**Password changed on another device.** The remote DEK wrapper changed but the
DEK didn't, so the in-memory DEK still decrypts the payload. On the next
unlock the old password fails against the new wrapper, and the app says "Your
master password was changed on another device."

## Credentials and auth

- **Android**: `google_sign_in` with the `drive.appdata` scope.
- **Windows and Linux**: OAuth 2.0 loopback redirect with PKCE in the system
  browser (`googleapis_auth` or the `oauth2` package), because `google_sign_in`
  has no Linux support.
- **WebDAV**: URL, username and app password.
- Refresh tokens and WebDAV passwords go in the OS secret store via
  `flutter_secure_storage` (Android Keystore, Windows Credential Manager,
  libsecret on Linux, Keychain on macOS/iOS). Never in the vault file or in
  plain preferences.

## UI

- **Settings → Cloud sync**: pick a provider, sign in, see the last sync time
  and a "Sync now" button, and disconnect, with the choice to keep or delete
  the remote copy.
- Small sync status icon in the vault app bar: synced, syncing, offline, or
  error.
- First device: "Upload this vault". New device: on the setup screen, a
  "Restore from cloud" choice next to "Create vault".
- Conflict and rollback warnings use dialogs that explain what happened. The
  app never auto-resolves anything destructive.

## Security considerations

- The provider can attack the file offline. Argon2id at 64 MiB is the main
  defense, so when sync is turned on: raise the minimum password strength
  (for example, a score of 3 or higher) and consider stronger KDF parameters.
- Metadata the provider sees: file size (roughly the number of entries), save
  times and how often it changes. Optional: pad the payload to 4 KiB buckets.
- Rollback and replay: authenticated `revision` plus a locally stored
  `highestSeen` per `vaultId`.
- Never log tokens or decrypted content. HTTPS only, and no custom certificate
  bypass.

## Milestones

1. **Vault v2 format** with migration, tombstones, `vaultId` and `updatedBy`,
   plus merge-function unit tests. Pure Dart, no network.
2. **`SyncEngine` + `RemoteVaultStore`**, with an in-memory fake store to test
   conflicts, retries and rollback.
3. **WebDAV provider.** Simplest auth, easy to test against a local Nextcloud
   or `rclone serve webdav`.
4. **Google Drive `appDataFolder` provider**: Android sign-in, then the
   desktop loopback flow.
5. **UI**: settings page, status indicator, restore-from-cloud onboarding.
6. Later: OneDrive and Dropbox, a recovery-key wrapper, and per-device
   wrappers for biometric unlock.
