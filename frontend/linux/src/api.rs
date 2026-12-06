//! HTTPS revisioned synchronization. Tokens stay in memory.
use crate::model::{Conflict, Record, Snapshot, Journal};
use reqwest::{blocking::Client, header::{HeaderMap, HeaderValue, AUTHORIZATION}, redirect::Policy, Url};
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, io::Read, time::Duration};

#[derive(Deserialize)]
struct Change { record: Option<Record>, conflict: Option<Conflict> }
#[derive(Deserialize)]
struct Page { history: String, cursor: i64, changes: Vec<Change>, more: bool, #[serde(default)] reset: bool }

#[derive(Clone, Deserialize, Serialize)]
pub struct ConnectionConfig { pub endpoint: String, pub token: String }

fn connection_path() -> std::path::PathBuf { gtk::glib::user_config_dir().join("dayos-linux").join("connection.json") }

pub fn load_connection() -> Result<Option<ConnectionConfig>, String> {
    use std::os::unix::fs::PermissionsExt;
    let path = connection_path();
    let metadata = match std::fs::symlink_metadata(&path) {
        Ok(metadata) => metadata,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(_) => return Err("Could not inspect private connection settings.".into()),
    };
    if !metadata.is_file() || metadata.file_type().is_symlink() || metadata.permissions().mode() & 0o077 != 0 {
        return Err("Connection settings must be a regular file accessible only to your user.".into());
    }
    if metadata.len() > 4096 { return Err("Connection settings exceed the size limit.".into()); }
    let bytes = std::fs::read(path).map_err(|_| "Could not read private connection settings.")?;
    let config: ConnectionConfig = serde_json::from_slice(&bytes).map_err(|_| "Private connection settings are invalid.")?;
    origin(&config.endpoint)?;
    if config.token.trim().is_empty() { return Err("Private connection settings have no device token.".into()); }
    Ok(Some(config))
}

pub fn save_connection(endpoint: &str, token: &str) -> Result<(), String> {
    use std::{io::Write, os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt}};
    origin(endpoint)?;
    if token.trim().is_empty() { return Err("Enter a device token.".into()); }
    let dest = connection_path();
    let parent = dest.parent().ok_or("No configuration directory")?;
    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(parent).map_err(|_| "Cannot create private configuration")?;
    std::fs::set_permissions(parent, std::fs::Permissions::from_mode(0o700)).map_err(|_| "Cannot protect private configuration")?;
    let tmp = parent.join(format!("connection-{}.tmp", gtk::glib::uuid_string_random()));
    let result = (|| -> Result<(), String> {
        let mut file = std::fs::OpenOptions::new().create_new(true).write(true).mode(0o600).open(&tmp).map_err(|_| "Cannot open private configuration")?;
        file.write_all(&serde_json::to_vec(&ConnectionConfig { endpoint: endpoint.into(), token: token.into() }).map_err(|_| "Cannot encode private configuration")?).map_err(|_| "Cannot write private configuration")?;
        file.sync_all().map_err(|_| "Cannot flush private configuration")?;
        std::fs::rename(&tmp, &dest).map_err(|_| "Cannot replace private configuration")?;
        if let Ok(dir) = std::fs::File::open(parent) { let _ = dir.sync_all(); }
        Ok(())
    })();
    if result.is_err() { let _ = std::fs::remove_file(tmp); }
    result
}

pub fn clear_connection() -> Result<(), String> {
    match std::fs::remove_file(connection_path()) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(_) => Err("Could not remove saved connection settings.".into()),
    }
}

fn origin(raw: &str) -> Result<Url, String> {
    let url = Url::parse(raw.trim()).map_err(|_| "Enter a valid HTTPS server origin.".to_string())?;
    if url.scheme() != "https" || url.host_str().is_none() || !url.username().is_empty() || url.password().is_some() || url.query().is_some() || url.fragment().is_some() || url.path() != "/" {
        return Err("Use an HTTPS origin only, with no path, credentials, query or fragment.".into());
    }
    Ok(url)
}
fn client(endpoint: &str, token: &str) -> Result<(Url, Client), String> {
    let base = origin(endpoint)?;
    if token.trim().is_empty() { return Err("Enter a device token.".into()); }
    let mut auth = HeaderValue::from_str(&format!("Bearer {}", token.trim())).map_err(|_| "Invalid token format.".to_string())?;
    auth.set_sensitive(true);
    let mut headers = HeaderMap::new(); headers.insert(AUTHORIZATION, auth);
    let client = Client::builder().default_headers(headers).redirect(Policy::none()).no_proxy()
        .connect_timeout(Duration::from_secs(5)).timeout(Duration::from_secs(15)).build().map_err(|_| "Could not initialize HTTPS client.".to_string())?;
    Ok((base, client))
}
pub fn snapshot(endpoint: &str, token: &str, proof: &str, base_snapshot: &Snapshot) -> Result<Snapshot, String> {
    let (base, client) = client(endpoint,token)?;
    let mut records = if proof.is_empty(){BTreeMap::new()}else{base_snapshot.records.iter().cloned().map(|r|(r.id.clone(),r)).collect::<BTreeMap<_,_>>()};
    let mut conflicts = if proof.is_empty(){BTreeMap::new()}else{base_snapshot.conflicts.iter().cloned().map(|c|(c.id.clone(),c)).collect::<BTreeMap<_,_>>()};
    let mut cursor = if proof.is_empty(){0}else{base_snapshot.cursor.max(0)};
    let mut history = if proof.is_empty(){None}else{Some(proof.to_string())}; let mut total_bytes = 0usize;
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
        if !page.more { return Ok(Snapshot { records: records.into_values().collect(), conflicts: conflicts.into_values().collect(), history: history.unwrap_or_default(), cursor }); }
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

#[derive(Deserialize)]
pub struct WriteResult { pub history: String, pub record: Option<Record>, pub conflict: Option<Conflict> }
pub fn write(endpoint: &str, token: &str, history: &str, path: &str, body: &serde_json::Value) -> Result<WriteResult,String> {
    if history.is_empty() { return Err("Refresh the workspace before writing.".into()); }
    if !["api/sync/mutations","api/sync/conflicts/resolve","api/sync/purge","api/sync/compact"].contains(&path) {return Err("Unsupported write route".into());}
    let (base, client)=client(endpoint,token)?;
    let response=client.post(base.join(path).map_err(|_|"Invalid API route")?).header("DayOS-History",history).json(body).send().map_err(|_|"Write not confirmed; queued edits remain safe.")?;
    if response.status().as_u16()==412 {return Err("Workspace history changed. Recovery required; no queued edits were discarded.".into());}
    if !response.status().is_success(){return Err(format!("Server rejected write (HTTP {}). Review the queued edit.",response.status().as_u16()));}
    let mut bytes=Vec::new(); response.take(4_000_001).read_to_end(&mut bytes).map_err(|_|"Could not read write receipt")?;
    if bytes.len()>4_000_000{return Err("Write receipt too large".into());}
    let result:WriteResult=serde_json::from_slice(&bytes).map_err(|_|"Invalid write receipt")?;
    if result.history.is_empty() {return Err("Missing workspace proof".into());} Ok(result)
}
fn journal_path()->std::path::PathBuf {gtk::glib::user_data_dir().join("dayos-linux").join("workspace.json")}
pub fn load_journal()->Result<Journal,String>{
    match std::fs::read(journal_path()) {Ok(data)=>serde_json::from_slice(&data).map_err(|_|"Workspace cache unreadable; preserved on disk.".into()),Err(e) if e.kind()==std::io::ErrorKind::NotFound=>Ok(Journal::default()),Err(_)=>Err("Could not open workspace cache".into())}
}
pub fn save_journal(j:&Journal)->Result<(),String>{
    use std::{io::Write,os::unix::fs::{DirBuilderExt,OpenOptionsExt}};
    let dest=journal_path();let parent=dest.parent().ok_or("No data directory")?;
    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(parent).map_err(|_|"Cannot create private cache")?;
    let tmp=parent.join(format!("workspace-{}.tmp",gtk::glib::uuid_string_random()));
    let result=(||->Result<(),String>{
        let mut file=std::fs::OpenOptions::new().create_new(true).write(true).mode(0o600).open(&tmp).map_err(|_|"Cannot open cache")?;
        file.write_all(&serde_json::to_vec(j).map_err(|_|"Cannot encode cache")?).map_err(|_|"Cannot write cache")?;
        file.sync_all().map_err(|_|"Cannot flush cache")?;std::fs::rename(&tmp,&dest).map_err(|_|"Cannot replace cache")?;
        // Best effort directory flush after atomic replacement; never report an unsaved edit after rename.
        if let Ok(dir)=std::fs::File::open(parent){let _=dir.sync_all();} Ok(())
    })(); if result.is_err(){let _=std::fs::remove_file(tmp);} result
}
pub fn sync(endpoint:&str,token:&str,mut j:Journal)->Result<Journal,String>{
    if !j.endpoint.is_empty() && j.endpoint!=endpoint {return Err("Different server: preserve or explicitly reset the local workspace first.".into());}
    j.endpoint=endpoint.into(); let baseline=j.snapshot.clone(); j.snapshot=snapshot(endpoint,token,&baseline.history,&baseline)?; save_journal(&j)?;
    while let Some(m)=j.outbox.first().cloned(){
        if j.snapshot.records.iter().any(|r|r.id==m.record.id&&r.purged){return Err("A queued record was permanently removed. Review Recovery before discarding the edit.".into());}
        let result=write(endpoint,token,&j.snapshot.history,"api/sync/mutations",&serde_json::to_value(&m).map_err(|_|"Cannot encode mutation")?)?;
        if result.record.is_none()&&result.conflict.is_none(){return Err("Missing mutation receipt".into());}
        let baseline=j.snapshot.clone();j.snapshot=snapshot(endpoint,token,&result.history,&baseline)?;j.outbox.remove(0);save_journal(&j)?;
    } Ok(j)
}

pub fn archive_journal()->Result<std::path::PathBuf,String>{
    let dest=journal_path();let archive=dest.with_file_name(format!("recovery-{}.json",gtk::glib::uuid_string_random()));
    std::fs::rename(&dest,&archive).map_err(|_|"Could not archive local workspace; nothing erased".to_string())?;Ok(archive)
}
