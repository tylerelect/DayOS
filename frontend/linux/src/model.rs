use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Record {
    pub id: String,
    pub kind: String,
    pub title: String,
    #[serde(default)] pub body: String,
    #[serde(default)] pub project: String,
    #[serde(default)] pub due: String,
    #[serde(default)] pub start: String,
    #[serde(default)] pub end: String,
    #[serde(default)] pub profile: String,
    #[serde(default)] pub source: String,
    #[serde(default)] pub done: bool,
    #[serde(default)] pub deleted: bool,
    #[serde(default)] pub revision: i64,
}
#[derive(Clone, Debug, Deserialize)]
pub struct Conflict { pub id: String, pub local: Record, pub server: Record, pub resolved: bool }
#[derive(Clone, Debug, Default)]
pub struct Snapshot { pub records: Vec<Record>, pub conflicts: Vec<Conflict> }

pub const SECTIONS: &[(&str, &str)] = &[
    ("Today", "home"), ("Tasks", "tasks"), ("Academics", "academics"),
    ("Projects", "projects"), ("Calendar", "calendar"), ("Inbox", "inbox"),
    ("Overviews", "overviews"), ("Conflicts", "conflicts"), ("Recovery", "recovery"),
    ("Recently Deleted", "trash"), ("Settings", "settings"),
];
pub fn matches(r: &Record, section: usize, profile: &str, search: &str, date: &str) -> bool {
    if r.deleted != (section == 9) { return false; }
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
    }).collect(), conflicts: vec![] }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn visibility() {
        let mut r = Record { kind: "task".into(), title: "Java exercise".into(), profile: "School".into(), due: "2026-12-03".into(), ..Default::default() };
        assert!(matches(&r, 0, "All profiles", "JAVA", "2026-12-03"));
        assert!(!matches(&r, 1, "Work", "", "2026-12-03"));
        r.done = true; assert!(!matches(&r, 0, "All profiles", "", "2026-12-03"));
        r.deleted = true; assert!(matches(&r, 9, "All profiles", "", "2026-12-03"));
        assert!(!matches(&r, 1, "All profiles", "", "2026-12-03"));
    }
}
