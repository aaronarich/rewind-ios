use laravel::auth::Authenticated;
use laravel::prelude::*;
use serde::Serialize;
use serde_json::json;

use crate::models::{Listen, ListenPolicy, User};

#[laravel::query]
pub struct SyncListensQuery {
    #[default = 0]
    #[validate(min_value(0))]
    pub after_id: i64,
    #[default = 1000]
    #[validate(min_value(1), max_value(1000))]
    pub limit: u64,
}

#[derive(Serialize)]
struct SyncListen {
    id: i64,
    artist_name: String,
    track_name: String,
    release_name: Option<String>,
    duration_ms: Option<i64>,
    isrc: Option<String>,
    external_id: Option<String>,
    source: String,
    artwork_url: Option<String>,
    played_at: laravel::time::Timestamp,
}

impl From<Listen> for SyncListen {
    fn from(listen: Listen) -> Self {
        Self {
            id: listen.id,
            artist_name: listen.artist_name,
            track_name: listen.track_name,
            release_name: listen.release_name,
            duration_ms: listen.duration_ms,
            isrc: listen.isrc,
            external_id: listen.external_id,
            source: listen.source,
            artwork_url: listen.artwork_url,
            played_at: listen.played_at,
        }
    }
}

/// Incremental cursor sync endpoint (`GET /api/sync/listens?after_id=0&limit=1000`).
/// Authenticated via `ApiTokens` (same token used for ListenBrainz `/1/submit-listens`).
pub async fn listens(
    Authenticated(user): Authenticated<User>,
    Query(query): Query<SyncListensQuery>,
) -> laravel::Result<Json<serde_json::Value>> {
    let total = Listen::query()
        .filter(Listen::user_id.eq(user.id))
        .count()
        .await?;

    // Request one extra row to determine `has_more` without a second query.
    let mut rows = Listen::query()
        .filter(Listen::user_id.eq(user.id) & Listen::id.gt(query.after_id))
        .order_by(Listen::id.asc())
        .limit(query.limit + 1)
        .get()
        .await?;

    let has_more = rows.len() as u64 > query.limit;
    if has_more {
        rows.truncate(query.limit as usize);
    }

    let next_after_id = rows.last().map(|row| row.id).or(Some(query.after_id));
    let listens: Vec<SyncListen> = rows.into_iter().map(SyncListen::from).collect();

    Ok(Json(json!({
        "username": user.username,
        "total": total,
        "next_after_id": next_after_id,
        "has_more": has_more,
        "server_time": laravel::now().timestamp(),
        "listens": listens,
    })))
}

/// Authenticated delete endpoint (`DELETE /api/sync/listens/{listen}`) for mobile companion apps.
pub async fn destroy(
    Authenticated(user): Authenticated<User>,
    listen: Listen,
) -> laravel::Result<Response> {
    if !user.can(ListenPolicy::delete, &listen).await? {
        return Err(laravel::abort(404));
    }

    listen.delete().await?;
    Ok(StatusCode::NO_CONTENT.into_response())
}
