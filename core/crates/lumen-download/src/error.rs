use thiserror::Error;

#[derive(Debug, Error)]
pub enum DownloadError {
    #[error("kesalahan basis data: {0}")]
    Db(#[from] lumen_db::DbError),
    #[error("kesalahan SQLite: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("kesalahan jaringan: {0}")]
    Net(#[from] lumen_net::NetError),
    #[error("permintaan HTTP gagal: {0}")]
    Http(#[from] reqwest::Error),
    #[error("URL tidak valid: {0}")]
    Url(#[from] url::ParseError),
    #[error("kesalahan IO: {0}")]
    Io(#[from] std::io::Error),
    #[error("judul harus disimpan ke Library terlebih dahulu sebelum diunduh")]
    LibraryRequired,
    #[error("tidak ada sumber video yang dapat diunduh")]
    NoSource,
    #[error("unduhan dijeda")]
    Paused,
    #[error("unduhan dibatalkan")]
    Cancelled,
    #[error("aplikasi ditutup saat mengunduh")]
    Interrupted,
    #[error("{0}")]
    Message(String),
}
