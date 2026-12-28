# Seneb office sync

> Supabase server files and setup SQL are maintained privately; restore them at their original paths before running the server setup instructions.

The mobile and desktop clients use the same Supabase account ID. Only an office owner starts
the synchronizer. Staff accounts with narrower permissions must not receive a full office
snapshot. Device-specific settings outside the office database, subscription state and
authentication tokens stay local.

## Initial rollout

1. Keep an independent encrypted backup of each existing office and its recovery details.
2. Open the authoritative office on the first updated device using its owner account.
   In Settings, choose Office sync and Sync now. Wait for confirmation.
3. Sign in to the same account on a fresh installation. Verify representative records and
   open an attachment. A device that already has a different office will report a conflict.
4. Test a change in each direction. Reopen a detail view if it only loads data on entry.

## Operation and recovery

The local database remains authoritative for unsent changes. With the app running, Drift
updates schedule sync after three seconds. The client checks for a newer revision every
45 seconds and on resume. Manual sync requests a full comparison. A verified installation
may reopen a saved office offline until the earlier of the cached token expiry margin
and one hour. Remote revocation requires connectivity to reach an offline device.

Office rows, Word content and embedded attachments are compressed together and encrypted
using AES-GCM with an account-derived key. The server holds the account key material.
This does not protect against compromise of the Supabase administrator. Each changed
snapshot uses up to 96 chunks of 512 KiB base64 each (36 MiB encrypted in total).
Large snapshots require additional RAM and upload bandwidth. Only the latest committed
version is retained. Maintain separate backups.

A per-account revision check prevents a late writer from replacing a newer snapshot.
Changes to different rows merge using the previous row hashes. Conflicting edits to one
row, incompatible financial operations or different office owners stop synchronization.
Keep backups from both devices. Reconcile the affected records with the owner before
resuming. There is no automatic overwrite or conflict-resolution screen.

## Backend verification

The database requires the account key and device migrations before
`supabase/migrations/202612130001_office_sync.sql`. The public RPC intentionally uses
SECURITY DEFINER with an empty search path and restricted grants. The caller cannot
choose a user ID. Every operation checks the active user and registered session.
`supabase/tests/office_sync.sql` tests access, revocation, stale writes and atomic
publication in a rolled-back transaction. The Flutter tests in
`test/unit/office_sync_test.dart` use two separate encrypted databases and a fake transport.
