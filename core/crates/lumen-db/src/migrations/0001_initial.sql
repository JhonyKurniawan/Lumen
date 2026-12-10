CREATE TABLE media (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    source_id TEXT NOT NULL,
    remote_id TEXT NOT NULL,
    kind TEXT NOT NULL,
    title TEXT NOT NULL,
    cover_url TEXT,
    url TEXT NOT NULL,
    details_json TEXT,
    updated_at INTEGER NOT NULL,
    UNIQUE(source_id, remote_id)
);

CREATE TABLE episode (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    media_id INTEGER NOT NULL REFERENCES media(id) ON DELETE CASCADE,
    remote_id TEXT NOT NULL,
    number REAL NOT NULL,
    title TEXT,
    released_at INTEGER,
    UNIQUE(media_id, remote_id)
);

CREATE TABLE library_entry (
    media_id INTEGER PRIMARY KEY REFERENCES media(id) ON DELETE CASCADE,
    added_at INTEGER NOT NULL,
    last_watched_at INTEGER
);

CREATE TABLE category (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    kind TEXT NOT NULL,
    name TEXT NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0,
    UNIQUE(kind, name)
);

CREATE TABLE library_category (
    media_id INTEGER NOT NULL REFERENCES library_entry(media_id) ON DELETE CASCADE,
    category_id INTEGER NOT NULL REFERENCES category(id) ON DELETE CASCADE,
    PRIMARY KEY (media_id, category_id)
);

CREATE TABLE progress (
    episode_id INTEGER PRIMARY KEY REFERENCES episode(id) ON DELETE CASCADE,
    position_ms INTEGER NOT NULL DEFAULT 0,
    duration_ms INTEGER NOT NULL DEFAULT 0,
    completed INTEGER NOT NULL DEFAULT 0,
    updated_at INTEGER NOT NULL
);

CREATE TABLE history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    media_id INTEGER NOT NULL REFERENCES media(id) ON DELETE CASCADE,
    episode_id INTEGER NOT NULL REFERENCES episode(id) ON DELETE CASCADE,
    position_ms INTEGER NOT NULL DEFAULT 0,
    watched_at INTEGER NOT NULL,
    device_id TEXT NOT NULL
);

CREATE TABLE skip_mark (
    media_id INTEGER PRIMARY KEY REFERENCES media(id) ON DELETE CASCADE,
    intro_start_ms INTEGER,
    intro_end_ms INTEGER,
    outro_start_ms INTEGER,
    updated_at INTEGER NOT NULL
);

CREATE TABLE download (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    episode_id INTEGER NOT NULL REFERENCES episode(id) ON DELETE CASCADE,
    location TEXT NOT NULL CHECK (location IN ('pc', 'hp')),
    state TEXT NOT NULL CHECK (state IN ('queued', 'waiting_pc', 'downloading', 'paused', 'done', 'failed')),
    quality TEXT,
    server TEXT,
    path TEXT,
    bytes_done INTEGER NOT NULL DEFAULT 0,
    bytes_total INTEGER,
    error TEXT,
    created_at INTEGER NOT NULL,
    finished_at INTEGER
);

CREATE TABLE release_observation (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    media_id INTEGER NOT NULL REFERENCES media(id) ON DELETE CASCADE,
    episode_number REAL NOT NULL,
    detected_at INTEGER NOT NULL
);

CREATE TABLE schedule_state (
    media_id INTEGER PRIMARY KEY REFERENCES media(id) ON DELETE CASCADE,
    predicted_weekday INTEGER,
    predicted_minute INTEGER,
    confidence REAL NOT NULL DEFAULT 0.0,
    status TEXT NOT NULL CHECK (status IN ('on_time', 'late', 'hiatus')),
    next_check_at INTEGER NOT NULL
);

CREATE TABLE extension (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    version TEXT NOT NULL,
    kinds_json TEXT NOT NULL,
    abi_version INTEGER NOT NULL,
    enabled INTEGER NOT NULL DEFAULT 1,
    repo_url TEXT,
    sha256 TEXT NOT NULL,
    settings_json TEXT NOT NULL DEFAULT '{}'
);

CREATE TABLE repo (
    url TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    public_key TEXT NOT NULL
);

CREATE TABLE setting (
    key TEXT PRIMARY KEY,
    value_json TEXT NOT NULL
);

CREATE TABLE change_log (
    seq INTEGER PRIMARY KEY AUTOINCREMENT,
    entity TEXT NOT NULL,
    entity_key TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    hlc TEXT NOT NULL,
    device_id TEXT NOT NULL
);

CREATE TABLE peer (
    device_id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    token_hash TEXT NOT NULL,
    cert_fingerprint TEXT NOT NULL,
    last_sync_hlc TEXT
);

CREATE INDEX idx_media_kind ON media(kind);
CREATE INDEX idx_episode_media ON episode(media_id, number);
CREATE INDEX idx_history_watched ON history(watched_at DESC);
CREATE INDEX idx_download_state ON download(state);
CREATE INDEX idx_download_episode ON download(episode_id);
CREATE INDEX idx_release_obs_media ON release_observation(media_id, detected_at DESC);
CREATE INDEX idx_change_log_hlc ON change_log(hlc);
