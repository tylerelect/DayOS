//! Read-only snapshot adapter for the existing DayOS API. No POST routes or on-disk token.
use crate::model::{Conflict, Record, Snapshot};
use reqwest::{blocking::Client, header::{HeaderMap, HeaderValue, AUTHORIZATION}, redirect::Policy, Url};
use serde::Deserialize;
use std::{collections::BTreeMap, io::Read, time::Duration};

#[derive(Deserialize)]
struct Change { record: Option<Record>, conflict: Option<Conflict> }
#[derive(Deserialize)]
struct Page { history: String, cursor: i64, changes: Vec<Change>, more: bool, #[serde(default)] reset: bool }

fn origin(raw: &str) -> Result<Url, String> {
    let url = Url::parse(raw.trim()).map_err(|_| "Enter a valid HTTPS server origin.".to_string())?;
    if url.scheme() != "https" || url.host_str().is_none() || !url.username().is_empty() || url.password().is_some() || url.query().is_some() || url.fragment().is_some() || url.path() != "/" {
        return Err("Use an HTTPS origin only, with no path, credentials, query or fragment.".into());
    }
    Ok(url)
}
pub fn snapshot(endpoint: &str, token: &str) -> Result<Snapshot, String> {
    let base = origin(endpoint)?;
    if token.trim().is_empty() { return Err("Enter a device token.".into()); }
    let mut auth = HeaderValue::from_str(&format!("Bearer {}", token.trim())).map_err(|_| "Invalid token format.".to_string())?;
    auth.set_sensitive(true);
    let mut headers = HeaderMap::new(); headers.insert(AUTHORIZATION, auth);
    let client = Client::builder().default_headers(headers).redirect(Policy::none()).no_proxy()
        .connect_timeout(Duration::from_secs(5)).timeout(Duration::from_secs(15)).build().map_err(|_| "Could not initialize HTTPS client.".to_string())?;
    let mut records = BTreeMap::new(); let mut conflicts = BTreeMap::new();
    let mut cursor = 0; let mut history = None::<String>; let mut total_bytes = 0usize;
    for _ in 0..1000 {
        let mut url = base.join("api/sync/changes").map_err(|_| "Invalid server URL.".to_string())?;
        url.query_pairs_mut().append_pair("after", &cursor.to_string());
        let mut req = client.get(url);
        if let Some(h) = &history { req = req.header("DayOS-History", h.as_str()); }
        let response = req.send().map_err(|_| "Connection failed. Check the address, network, and trusted CA certificate.".to_string())?;
        if response.status().as_u16() == 412 { return Err("Server history changed during refresh. No snapshot was replaced.".into()); }
        if !response.status().is_success() { return Err(format!("Server returned HTTP {}.", response.status().as_u16())); }
        let mut bytes = Vec::new(); response.take(16 * 1024 * 1024 + 1).read_to_end(&mut bytes).map_err(|_| "Could not read response.".to_string())?;
        total_bytes += bytes.len();
        if bytes.len() > 16 * 1024 * 1024 || total_bytes > 64 * 1024 * 1024 { return Err("Snapshot exceeds the preview's data limit.".into()); }
        let page: Page = serde_json::from_slice(&bytes).map_err(|_| "Incompatible DayOS sync response.".to_string())?;
        if page.reset || page.history.is_empty() || page.cursor < cursor || (page.more && page.cursor == cursor) { return Err("Server history or pagination is invalid. No snapshot was replaced.".into()); }
        cursor = page.cursor; history = Some(page.history);
        for c in page.changes {
            if let Some(r) = c.record { records.insert(r.id.clone(), r); }
            if let Some(c) = c.conflict { conflicts.insert(c.id.clone(), c); }
        }
        if !page.more { return Ok(Snapshot { records: records.into_values().collect(), conflicts: conflicts.into_values().collect() }); }
    }
    Err("Snapshot exceeded the preview's page limit.".into())
}
#[cfg(test)] mod tests {
    use super::*;
    #[test] fn origin_validation() {
        assert!(origin("https://localhost:8000").is_ok());
        for s in ["http://localhost:8000", "https://a.example/path", "https://x:y@a.example", "https://a.example/?x=y", "https://a.example/#fragment"] { assert!(origin(s).is_err(), "{s}"); }
    }
}
