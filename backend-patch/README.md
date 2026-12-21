# Optional Rewind Server Incremental Sync Patch

The Rewind iOS app **works immediately against an unpatched Rewind server** (falling back to `GET /api/users/{username}/recent` for read caching and using the built-in `POST /1/submit-listens` for Apple Music scrobbling).

Applying this tiny 2-endpoint patch to `aaronarich/rewind` unlocks:

1. **`GET /api/sync/listens?after_id=<id>&limit=1000`** — Fast cursor-based incremental mirroring of your entire history (up to 1,000 plays per request, works on private profiles too) using your existing Rewind API token (`Authorization: Token <token>`).
2. **`DELETE /api/sync/listens/{listen}`** — Allows swipe-to-delete in the iOS History tab to propagate back to the server.

## How to Apply to `aaronarich/rewind`

```bash
cp backend-patch/sync_handler.rs /path/to/rewind/src/http/handlers/sync.rs
cd /path/to/rewind
git apply /path/to/rewind_ios/backend-patch/rewind-sync-api.patch
cargo test
```

Once deployed, the iOS app automatically detects `/api/sync/listens` on the next sync and switches from `Public API (/recent)` to `Incremental Cursor (/api/sync)`.
