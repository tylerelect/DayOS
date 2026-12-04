use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Record {
    pub id: String,
    pub kind: String,
    pub title: String,
    #[serde(default, skip_serializing_if="Option::is_none")] pub project_plan: Option<crate::project_plan::ProjectPlan>,
    #[serde(default)] pub body: String,
    #[serde(default)] pub project: String,
    #[serde(default)] pub due: String,
    #[serde(default)] pub start: String,
    #[serde(default)] pub end: String,
    #[serde(default)] pub profile: String,
    #[serde(default)] pub source: String,
    #[serde(default)] pub done: bool,
    #[serde(default)] pub deleted: bool,
    #[serde(default)] pub purged: bool,
    #[serde(default)] pub revision: i64,
    #[serde(default)] pub created: String,
    #[serde(default)] pub model: String,
    #[serde(default)] pub priority: String,
    #[serde(default)] pub recurrence: String,
    // Preserve fields owned by Apple, AI, and newer clients when editing.
    #[serde(flatten)] pub extra: BTreeMap<String, serde_json::Value>,
}
#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Conflict { pub id: String, pub local: Record, pub server: Record, pub resolved: bool }
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Snapshot { pub records: Vec<Record>, pub conflicts: Vec<Conflict>, #[serde(default)] pub history: String, #[serde(default)] pub cursor: i64 }
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Mutation { pub id: String, pub base: i64, pub record: Record }
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Journal { pub endpoint: String, pub snapshot: Snapshot, pub outbox: Vec<Mutation> }
impl Journal {
    pub fn visible(&self) -> Snapshot {
        let mut s = self.snapshot.clone();
        for m in &self.outbox {
            if let Some(r) = s.records.iter_mut().find(|r| r.id == m.record.id) { if !r.purged { *r=m.record.clone(); } }
            else { s.records.push(m.record.clone()); }
        }
        s
    }
}
impl Record {
    pub fn linked(&self) -> bool { ["appleBaseline","appleLink"].iter().any(|k| self.extra.get(*k).and_then(|v|v.as_str()).is_some_and(|v|!v.is_empty())) }
    pub fn remove(&mut self) { self.deleted=true; self.extra.remove("appleFutureEvents"); if self.linked() { self.extra.insert("appleDeleteRequested".into(), true.into()); if self.extra.get("appleRecurringReminder").and_then(|v|v.as_bool())==Some(true) { self.extra.insert("appleDeleteSeries".into(),true.into()); } } }
    pub fn restore(&mut self) { self.deleted=false; for k in ["appleDeleteRequested","appleDeleteSeries","appleOriginalRemoved","appleCopyRemoved"] {self.extra.remove(k);} }
}

pub const SECTIONS: &[(&str, &str)] = &[
    ("Today", "home"), ("Tasks", "tasks"), ("Academics", "academics"),
    ("Projects", "projects"), ("Calendar", "calendar"), ("Inbox", "inbox"),
    ("Overviews", "overviews"), ("Conflicts", "conflicts"), ("Recovery", "recovery"),
    ("Recently Deleted", "trash"), ("Settings", "settings"),
];
pub fn matches(r: &Record, section: usize, profile: &str, search: &str, date: &str) -> bool {
    if r.purged || r.deleted != (section == 9) { return false; }
    if profile != "All profiles" && !r.profile.is_empty() && r.profile != profile { return false; }
    let visible = match section {
        0 => r.kind == "task" && !r.done && (r.due.is_empty() || r.due.as_str() <= date || r.start.starts_with(date)),
        1 => r.kind == "task", 2 => r.kind == "subject" || (r.kind == "task" && r.profile == "School"),
        3 => r.kind == "project", 4 => (r.kind == "event" || r.kind == "task") &&
            (r.start.starts_with(date) || r.due == date || (r.kind == "event" && r.start.get(..10).is_some_and(|d| d < date) && r.end.get(..10).is_some_and(|d| d > date))),
        5 => r.kind == "source" || r.kind == "suggestion", 6 => r.kind == "overview", 9 => true, _ => false,
    };
    let q = search.to_lowercase();
    visible && (q.is_empty() || [&r.title, &r.body, &r.profile, &r.source, &r.due].iter().any(|s| s.to_lowercase().contains(&q)))
}
pub fn demo(today: &str) -> Snapshot {
    let data = [
        ("task", "Review lecture notes", "Review the examples and prepare questions for the next class.", "School", today, ""),
        ("task", "Work on programming assignment", "Finish the next milestone and run the tests.", "School", today, ""),
        ("task", "Plan the week", "Review deadlines and decide what to work on first.", "Personal", "", ""),
        ("task", "Read project documentation", "Outline the next steps.", "Work", today, ""),
        ("subject", "Computer science", "Course notes and assignments.", "School", "", ""),
        ("subject", "Mathematics", "Practice and review.", "School", "", ""),
        ("project", "DayOS Linux", "Native desktop interface exploration.", "Personal", "", ""),
        ("event", "Study session", "Sample scheduled event.", "School", "", "10:00"),
        ("event", "Workout", "Sample calendar item.", "Personal", "", "16:00"),
        ("source", "Example captured note", "A sample source for the inbox. No personal data was imported.", "", "", ""),
        ("overview", "Sample daily overview", "Focus on the nearest deadlines, then make time for scheduled work.", "", "", ""),
    ];
    Snapshot { records: data.iter().enumerate().map(|(i, &(kind,title,body,profile,due,start))| Record {
        id: format!("demo-{i}"), kind: kind.into(), title: title.into(), body: body.into(), profile: profile.into(), due: due.into(),
        start: if start.is_empty() { String::new() } else { format!("{today}T{start}:00") }, source: "Example data".into(), done: i == 3, ..Default::default()
    }).collect(), conflicts: vec![], history: String::new(), cursor: 0 }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn journal_retains_unknown_fields_and_never_overlays_purge() {
        let mut record: Record = serde_json::from_value(serde_json::json!({"id":"test","kind":"task","title":"Task","appleBaseline":"original","estimatedMinutes":30})).unwrap();
        record.title="Changed".into();
        assert_eq!(serde_json::to_value(&record).unwrap()["appleBaseline"],"original");
        let mut tombstone=record.clone();tombstone.purged=true;tombstone.deleted=true;tombstone.title.clear();
        let journal=Journal{endpoint:"https://example.test".into(),snapshot:Snapshot{records:vec![tombstone],..Default::default()},outbox:vec![Mutation{id:"m".into(),base:1,record}]};
        assert!(journal.visible().records[0].purged);
    }
    #[test] fn visibility() {
        let mut r = Record { kind: "task".into(), title: "Java exercise".into(), profile: "School".into(), due: "2026-12-03".into(), ..Default::default() };
        assert!(matches(&r, 0, "All profiles", "JAVA", "2026-12-03"));
        assert!(!matches(&r, 1, "Work", "", "2026-12-03"));
        r.done = true; assert!(!matches(&r, 0, "All profiles", "", "2026-12-03"));
        r.deleted = true; assert!(matches(&r, 9, "All profiles", "", "2026-12-03"));
        assert!(!matches(&r, 1, "All profiles", "", "2026-12-03"));
        r.purged = true; assert!(!matches(&r, 9, "All profiles", "", "2026-12-03"));
    }
}
