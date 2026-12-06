mod api;
mod model;
mod theme;
mod project_plan;
mod project_ui;

use gtk::{gdk, glib, prelude::*};
use model::{Record, Snapshot, Journal, Mutation, SECTIONS};
use std::{cell::RefCell, rc::Rc, sync::mpsc, time::Duration};
use theme::Preferences;

type VBox = gtk::Box;
const PROFILES: &[&str] = &["All profiles", "School", "Work", "Personal"];
const MODES: &[&str] = &["Light", "Dark", "System"];
const ACCENTS: &[&str] = &["Luna blue", "Olive green", "Silver", "Desktop theme"];
const DEFAULT_SERVER_ORIGIN: &str = "https://192.168.0.115:8000";

fn vbox(spacing: i32) -> VBox { gtk::Box::new(gtk::Orientation::Vertical, spacing) }
fn hbox(spacing: i32) -> VBox { gtk::Box::new(gtk::Orientation::Horizontal, spacing) }
fn label(value: &str) -> gtk::Label { let l = gtk::Label::new(Some(value)); l.set_xalign(0.0); l }
fn text(value: &str) -> gtk::Label { let l = label(value); l.set_wrap(true); l.set_wrap_mode(gtk::pango::WrapMode::WordChar); l }
fn styled(value: &str, class: &str) -> gtk::Label { let l = text(value); l.add_css_class(class); l }
fn icon(name: &str, size: i32) -> gtk::Image {
    let data: &'static [u8] = match name {
        "home" => include_bytes!("../assets/home.svg"), "tasks" => include_bytes!("../assets/tasks.svg"),
        "academics" => include_bytes!("../assets/academics.svg"), "projects" => include_bytes!("../assets/projects.svg"),
        "calendar" => include_bytes!("../assets/calendar.svg"), "inbox" => include_bytes!("../assets/inbox.svg"),
        "overviews" => include_bytes!("../assets/overviews.svg"), "conflicts" => include_bytes!("../assets/conflicts.svg"),
        "recovery" => include_bytes!("../assets/recovery.svg"), "trash" => include_bytes!("../assets/trash.svg"),
        "settings" => include_bytes!("../assets/settings.svg"), "back" => include_bytes!("../assets/back.svg"),
        "forward" => include_bytes!("../assets/forward.svg"), "new" => include_bytes!("../assets/new.svg"),
        "save" => include_bytes!("../assets/save.svg"),
        "sun" => include_bytes!("../assets/sun.svg"), "check" => include_bytes!("../assets/check.svg"),
        _ => include_bytes!("../assets/info.svg"),
    };
    let image = gtk::gdk_pixbuf::Pixbuf::from_read(std::io::Cursor::new(data)).ok()
        .map(|p| gtk::Image::from_paintable(Some(&gdk::Texture::for_pixbuf(&p))))
        .unwrap_or_else(|| gtk::Image::from_icon_name("image-missing"));
    image.set_pixel_size(size); image
}
fn button(name: &str, symbol: &str) -> gtk::Button {
    let b = gtk::Button::new(); let row = hbox(4); row.append(&icon(symbol, 16)); row.append(&label(name)); b.set_child(Some(&row)); b.set_tooltip_text(Some(name)); b
}
fn menu_button(title: &str, items: &[&str]) -> (gtk::MenuButton, Vec<gtk::Button>) {
    let menu = gtk::MenuButton::builder().label(title).build();
    let popover = gtk::Popover::new(); let body = vbox(0); let mut buttons = Vec::new();
    for item in items { let b=gtk::Button::with_label(item); let p=popover.clone(); b.connect_clicked(move |_|p.popdown());body.append(&b);buttons.push(b); }
    popover.set_child(Some(&body)); menu.set_popover(Some(&popover)); (menu,buttons)
}
fn panel(title: &str) -> (VBox, VBox) {
    let outer = vbox(0); outer.add_css_class("panel"); outer.append(&styled(title, "panel-title"));
    let body = vbox(4); body.add_css_class("panel-body"); outer.append(&body); (outer, body)
}
fn today() -> String { glib::DateTime::now_local().ok().and_then(|d| d.format("%Y-%m-%d").ok()).map(|s| s.to_string()).unwrap_or_else(|| "2026-01-01".into()) }
fn date_label() -> String { glib::DateTime::now_local().ok().and_then(|d| d.format("%A, %B %e, %Y").ok()).map(|s| s.to_string()).unwrap_or_else(today) }
fn parse_day(value:&str)->Option<glib::DateTime>{glib::DateTime::from_iso8601(&format!("{value}T12:00:00"),Some(&glib::TimeZone::local())).ok()}
fn format_day(value:&glib::DateTime)->String{value.format("%Y-%m-%d").map(|v|v.to_string()).unwrap_or_else(|_|today())}
fn calendar_shift(date:&str,view:&str,step:i32)->String{let Some(day)=parse_day(date)else{return today()};let shifted=match view{"Week"=>day.add_days(step*7),"Month"=>day.add_months(step),_=>day.add_days(step)};shifted.map(|d|format_day(&d)).unwrap_or_else(|_|date.into())}
fn calendar_grid_start(date:&str,view:&str)->String{let Some(day)=parse_day(date)else{return today()};let anchor=if view=="Month"{day.add_days(1-day.day_of_month())}else{Ok(day.clone())};let Ok(anchor)=anchor else{return date.into()};let offset=anchor.day_of_week() as i32-1;anchor.add_days(-offset).map(|d|format_day(&d)).unwrap_or_else(|_|date.into())}
fn choose(values: &[&str], current: &str) -> gtk::DropDown { let d = gtk::DropDown::from_strings(values); d.set_selected(values.iter().position(|v| *v == current).unwrap_or(0) as u32); d }
fn empty(parent: &VBox, message: &str) { parent.append(&styled(message, "muted")); }
fn record_icon(kind: &str) -> &str { match kind { "task" => "tasks", "event" => "calendar", "subject" => "academics", "project" => "projects", "overview" => "overviews", _ => "inbox" } }

struct State {
    snapshot: Snapshot, journal: Option<Journal>, demo: bool, loading: bool, prefs: Preferences,
    section: usize, back: Vec<usize>, forward: Vec<usize>, profile: String, query: String,
    selected_date: String, calendar_view: String, endpoint: String, token: String, status: String, pending_purge: std::collections::BTreeMap<String,String>,
}
struct Ui {
    window: gtk::ApplicationWindow, root: VBox, page: VBox, status: gtk::Label, mode_status: gtk::Label,
    path: gtk::Label, nav: Vec<gtk::Button>, back: gtk::Button, forward: gtk::Button,
    new: gtk::Button, refresh: gtk::Button, search: gtk::SearchEntry, state: RefCell<State>,
}
impl Ui {
    fn navigate(self: &Rc<Self>, section: usize) {
        { let mut s = self.state.borrow_mut(); if s.section != section { let old = s.section; s.back.push(old); s.forward.clear(); s.section = section; s.query.clear(); } }
        self.search.set_text(""); self.render();
    }
    fn step(self: &Rc<Self>, backwards: bool) {
        { let mut s = self.state.borrow_mut(); let target = if backwards { s.back.pop() } else { s.forward.pop() };
            if let Some(target) = target { let old = s.section; if backwards { s.forward.push(old); } else { s.back.push(old); } s.section = target; s.query.clear(); } }
        self.search.set_text(""); self.render();
    }
    fn preference(self: &Rc<Self>, update: impl FnOnce(&mut Preferences)) {
        let mut s = self.state.borrow_mut(); update(&mut s.prefs); theme::apply(&self.root, &s.prefs);
        if s.prefs.accent == "Desktop theme" { s.prefs.mode = "System".into(); theme::apply(&self.root, &s.prefs); }
        if s.prefs.save().is_err() { s.status = "Appearance changed, but could not save preferences.".into(); }
        drop(s); self.update_chrome();
    }
    fn update_chrome(&self) {
        let s = self.state.borrow(); self.path.set_text(&format!("DayOS  /  {}", SECTIONS[s.section].0));
        self.status.set_text(&s.status); self.mode_status.set_text(if s.loading { "Connecting…" } else if s.demo { "Sample workspace · local only" } else { "Synced workspace / offline edits" });
        self.back.set_sensitive(!s.back.is_empty()); self.forward.set_sensitive(!s.forward.is_empty());
        self.new.set_sensitive(!s.loading && (s.demo || s.journal.is_some())); self.refresh.set_sensitive(!s.loading);
        self.search.set_sensitive(![7, 8, 10].contains(&s.section));
        for (i, b) in self.nav.iter().enumerate() { if i == s.section { b.add_css_class("selected"); } else { b.remove_css_class("selected"); } }
    }
    fn render(self: &Rc<Self>) {
        self.update_chrome(); while let Some(child) = self.page.first_child() { self.page.remove(&child); }
        let (section, profile, query, date, snapshot, demo) = { let s = self.state.borrow(); (s.section, s.profile.clone(), s.query.clone(), s.selected_date.clone(), s.snapshot.clone(), s.demo) };
        let (heading, subtitle, symbol) = match section {
            0 => ("Today", date_label(), "sun"), 1 => ("Tasks", "Manage your work and upcoming deadlines.".into(), "tasks"),
            2 => ("Academics", "Subjects and school tasks.".into(), "academics"), 3 => ("Projects", "Organize your ongoing projects.".into(), "projects"),
            4 => ("Calendar", "Choose a date to see scheduled work and events.".into(), "calendar"), 5 => ("Inbox", "Captured sources and suggestions.".into(), "inbox"),
            6 => ("Overviews", "Read saved planning overviews.".into(), "overviews"), 7 => ("Conflicts", "Compare preserved server and incoming versions.".into(), "conflicts"),
            8 => ("Recovery", "Review queued changes and workspace history.".into(), "recovery"), 9 => ("Recently Deleted", "View deleted records.".into(), "trash"),
            _ => ("Settings", "Personalize DayOS and connect to your server.".into(), "settings"),
        };
        let banner = hbox(7); banner.add_css_class("banner"); banner.append(&icon(symbol, 24)); let titles = vbox(1);
        titles.append(&styled(heading, "page-title")); titles.append(&styled(&subtitle, "muted")); banner.append(&titles); self.page.append(&banner);
        if section == 10 { self.settings(); return; }
        if section == 8 {
            let (p,b)=panel("Recovery and queued edits"); b.append(&text("Queued changes are stored privately until acknowledged. A changed server history pauses writes. Refresh to retry; export your local workspace before explicitly accepting a restored server."));
            let pending=self.state.borrow().journal.as_ref().map(|j|j.outbox.clone()).unwrap_or_default();
            for m in &pending { b.append(&text(&format!("Queued: {} (base revision {})",m.record.title,m.base))); }
            let refresh=button("Retry synchronization","recovery");let ui=self.clone();refresh.connect_clicked(move |_|ui.refresh());b.append(&refresh);
            let reset=button("Archive local data and accept restored server…","recovery");let ui=self.clone();reset.connect_clicked(move |_|ui.reset_workspace());b.append(&reset);self.page.append(&p);return;
        }
        if section == 7 {
            let (p,b) = panel("Unresolved conflicts");
            for c in snapshot.conflicts.iter().filter(|c| !c.resolved) {
                b.append(&styled(&c.local.title, "record-title"));
                b.append(&text(&format!("Incoming (revision {}): {}\n{}\n\nServer (revision {}): {}\n{}",c.local.revision,c.local.title,c.local.body,c.server.revision,c.server.title,c.server.body)));
                if let (Ok(local),Ok(server))=(serde_json::to_value(&c.local),serde_json::to_value(&c.server)) {
                    let local=local.as_object().cloned().unwrap_or_default();let server=server.as_object().cloned().unwrap_or_default();
                    let fields=local.keys().chain(server.keys()).cloned().collect::<std::collections::BTreeSet<_>>();
                    let differences=fields.into_iter().filter_map(|key|{let a=local.get(&key);let z=server.get(&key);if a==z{return None;}let left=a.map(|v|v.to_string()).unwrap_or_else(||"(missing)".into());let right=z.map(|v|v.to_string()).unwrap_or_else(||"(missing)".into());Some(format!("{key}\nIncoming: {left}\nServer: {right}"))}).collect::<Vec<_>>();
                    if !differences.is_empty(){let exp=gtk::Expander::new(Some(&format!("Compare changed fields ({})",differences.len())));let data=vbox(3);for difference in differences{data.append(&text(&difference));}exp.set_child(Some(&data));b.append(&exp);}
                }
                if c.local.project_plan!=c.server.project_plan {
                    let exp=gtk::Expander::new(Some("Compare project plans"));let data=vbox(3);
                    for (caption,plan) in [("Incoming",&c.local.project_plan),("Server",&c.server.project_plan)] {data.append(&text(&format!("{caption}: {}",plan.as_ref().map(|p|format!("Enabled: {} · {} min extra per {} · {}% speed · {} study days (mask {}) · {} min capacity\n{}",p.enabled,p.extra_minutes,if p.extra_per_lesson{"lesson"}else{"section"},p.speed_percent,p.study_days,p.mask(),p.daily_capacity.unwrap_or(0),p.tsv())).unwrap_or_else(||"No plan".into()))));}
                    exp.set_child(Some(&data));b.append(&exp);
                }
                if !demo {
                    for (caption,choice) in [("Keep incoming","local"),("Keep server","server")] {
                        if choice=="local" && c.server.purged {continue;}
                        let control=button(caption,"check");let ui=self.clone();let id=c.id.clone();let revision=c.server.revision;
                        control.connect_clicked(move |_|ui.write_action("api/sync/conflicts/resolve",serde_json::json!({"id":id,"choice":choice,"expected":revision}))); b.append(&control);
                    }
                }
                b.append(&gtk::Separator::new(gtk::Orientation::Horizontal));
            }
            if !snapshot.conflicts.iter().any(|c| !c.resolved) { empty(&b, "No unresolved conflicts in this workspace."); }
            b.append(&styled("Choices are checked against the current server revision.", "muted")); self.page.append(&p); return;
        }
        if section == 0 {
            let now = today(); let tasks: Vec<_> = snapshot.records.iter().filter(|r| model::matches(r,1,&profile,"",&now)).collect();
            let done = tasks.iter().filter(|r| r.done).count(); let due = tasks.iter().filter(|r| !r.done && r.due == now).count();
            let overdue = tasks.iter().filter(|r| !r.done && !r.due.is_empty() && r.due < now).count();
            let row = hbox(5);
            for (title,n,symbol) in [("Overdue",overdue,"conflicts"),("Due today",due,"calendar"),("Completed",done,"check")] {
                let stat = hbox(5); stat.add_css_class("stat"); stat.set_hexpand(true); stat.append(&icon(symbol,20)); let col = vbox(2); col.append(&styled(&n.to_string(),"stat-number")); col.append(&styled(title,"muted")); stat.append(&col); row.append(&stat);
            }
            self.page.append(&row);
            let (p,b) = panel("Task progress"); let bar = gtk::ProgressBar::new(); bar.set_fraction(if tasks.is_empty() { 0.0 } else { done as f64/tasks.len() as f64 }); bar.set_show_text(true); bar.set_text(Some(&format!("{done} of {} tasks completed",tasks.len()))); b.append(&bar); self.page.append(&p);
            let mut recurring: std::collections::BTreeMap<String, Vec<Record>> = std::collections::BTreeMap::new();
            for record in snapshot.records.iter().filter(|r| !r.deleted && !r.purged && !r.recurrence.trim().is_empty()) {
                recurring.entry(record.title.trim().to_lowercase()).or_default().push(record.clone());
            }
            if !recurring.is_empty() {
                let (p, body) = panel("Recurring activities");
                let expander = gtk::Expander::new(Some(&format!("Activities ({})", recurring.len())));
                let groups = vbox(4);
                for records in recurring.values() {
                    let heading = records.first().map(|r| r.title.as_str()).unwrap_or("Recurring activity");
                    let group = gtk::Expander::new(Some(&format!("{} · {} occurrences", heading, records.len())));
                    let rows = vbox(2);
                    for record in records { rows.append(&text(&format!("{}{}", if record.done { "✓ " } else { "" }, record.title))); }
                    group.set_child(Some(&rows)); groups.append(&group);
                }
                expander.set_child(Some(&groups)); body.append(&expander); self.page.append(&p);
            }
            let projects=snapshot.records.iter().filter(|r|model::matches(r,3,&profile,&query,&now)&&!r.done&&r.project_plan.as_ref().is_some_and(|p|p.enabled&&p.items.iter().any(|i|i.completed<i.count))).cloned().collect::<Vec<_>>();
            if !projects.is_empty(){let(p,b)=panel("Active projects");for project in projects{self.record_row(&b,project,demo);}self.page.append(&p);}
        }
        if section == 4 { self.calendar(&date, &snapshot, &profile, &query); }
        let active_date = if section == 4 { date } else { today() };
        let mut records: Vec<_> = snapshot.records.into_iter().filter(|r| model::matches(r,section,&profile,&query,&active_date)||(section==9 && self.state.borrow().pending_purge.contains_key(&r.id))).collect();
        records.sort_by(|a,b| a.done.cmp(&b.done).then_with(|| a.due.is_empty().cmp(&b.due.is_empty())).then_with(|| a.due.cmp(&b.due)).then_with(|| a.start.cmp(&b.start)).then_with(|| a.title.cmp(&b.title)));
        let title = if section == 0 { "Daily plan".into() } else if section == 4 { format!("Schedule for {active_date}") } else { format!("{} · {} items",heading,records.len()) };
        let (p,b) = panel(&title); p.add_css_class("record-list");
        if records.is_empty() { empty(&b, "No matching items."); }
        for r in records { self.record_row(&b, r, demo); }
        self.page.append(&p);
        if section == 0 {
            let (p,b) = panel("Today's calendar"); p.add_css_class("record-list"); let mut events: Vec<_> = self.state.borrow().snapshot.records.iter().filter(|r| r.kind == "event" && model::matches(r,4,&profile,&query,&active_date)).cloned().collect();
            events.sort_by(|a,b| a.start.cmp(&b.start)); if events.is_empty() { empty(&b,"No events today."); }
            for event in events { self.record_row(&b,event,demo); } self.page.append(&p);
        }
        if demo { self.page.append(&styled("Sample data only. Changes are temporary and never sent to a server.","muted")); }
    }
    fn record_row(self: &Rc<Self>, parent: &VBox, r: Record, demo: bool) {
        let row = hbox(4); row.add_css_class("record-row");
        if r.kind == "task" && !r.deleted {
            let check = gtk::CheckButton::new(); check.set_active(r.done); check.set_sensitive(!self.state.borrow().loading); check.set_tooltip_text(Some(&format!("Toggle completion: {}",r.title))); row.append(&check);
            let ui=self.clone(); let original=r.clone(); check.connect_toggled(move |c| { let mut updated=original.clone(); updated.done=c.is_active();ui.save_record(updated); });
        }
        row.append(&icon(record_icon(&r.kind),16)); let description = vbox(1); description.set_hexpand(true);
        let title = styled(&r.title,"record-title"); description.append(&title);
        let meta = [&r.profile, &r.due, &r.start, &r.source].iter().filter(|s| !s.is_empty()).map(|s|s.as_str()).collect::<Vec<_>>().join("  ·  ");
        if !meta.is_empty() { description.append(&styled(&meta,"muted")); }
        if r.kind=="project"&&!r.deleted { project_ui::append_progress(&description,&r,&self.state.borrow().snapshot.records); }
        let link=gtk::Button::new(); link.add_css_class("record-link"); link.set_hexpand(true); link.set_child(Some(&description)); link.set_tooltip_text(Some(if demo {"Open sample record"} else {"Edit server record"})); row.append(&link);
        if (r.deleted || self.state.borrow().pending_purge.contains_key(&r.id)) && !demo {
            let waiting=self.state.borrow().pending_purge.contains_key(&r.id);
            let b=button(if waiting{"Undo (5 seconds)"}else{"Remove permanently…"},"trash");let ui=self.clone();let record=r.clone();
            b.connect_clicked(move |_|{if ui.state.borrow().pending_purge.contains_key(&record.id){ui.state.borrow_mut().pending_purge.remove(&record.id);ui.render();}else{ui.confirm_purge(vec![record.clone()],None,false);}});row.append(&b);
        }
        let ui=self.clone(); link.connect_clicked(move |_|ui.editor(Some(r.clone()))); parent.append(&row);
    }
    fn calendar(self: &Rc<Self>, date: &str, snapshot: &Snapshot, profile: &str, query: &str) {
        let view = self.state.borrow().calendar_view.clone();
        let (p,b) = panel(&format!("{view} · {date}"));
        let controls=hbox(6);
        let picker=choose(&["Agenda","Day","Week","Month"],&view);
        let ui=self.clone(); picker.connect_selected_notify(move |w| {let names=["Agenda","Day","Week","Month"];let mut s=ui.state.borrow_mut();s.calendar_view=names.get(w.selected() as usize).unwrap_or(&"Agenda").to_string();drop(s);ui.render();});
        controls.append(&picker);
        for (caption,step) in [("‹",-1),("Today",0),("›",1)] {
            let button=gtk::Button::with_label(caption);let ui=self.clone();let current=date.to_string();let mode=view.clone();
            button.connect_clicked(move |_| {let chosen=if step==0{today()}else{calendar_shift(&current,&mode,step)};ui.state.borrow_mut().selected_date=chosen;ui.render();});controls.append(&button);
        }
        let actions=hbox(4);actions.set_halign(gtk::Align::End);
        for (caption,kind,target) in [("New task","task","reminders"),("New reminder","task","reminders"),("New event","event","calendar")] {
            let button=gtk::Button::with_label(caption);let ui=self.clone();let day=date.to_string();let kind=kind.to_string();let target=target.to_string();
            button.connect_clicked(move |_| {let mut r=Record{kind:kind.clone(),due:day.clone(),source:"Linux".into(),..Default::default()};if kind=="event"{r.start=format!("{day}T09:00:00");r.end=format!("{day}T10:00:00");}r.extra.insert("appleTarget".into(),target.clone().into());ui.editor(Some(r));});actions.append(&button);
        }
        b.append(&controls);b.append(&actions);
        if view=="Agenda" {
            let cal=gtk::Calendar::new();if let Ok(d)=glib::DateTime::from_iso8601(&format!("{date}T12:00:00"),Some(&glib::TimeZone::local())){cal.select_day(&d);}cal.set_halign(gtk::Align::Start);b.append(&cal);
            let ui=self.clone();cal.connect_day_selected(move|c|{let chosen=c.date().format("%Y-%m-%d").map(|d|d.to_string()).unwrap_or_else(|_|today());ui.state.borrow_mut().selected_date=chosen;ui.render();});
        } else {
            let base=calendar_grid_start(date,&view);let grid=gtk::Grid::new();grid.set_column_homogeneous(true);grid.set_row_homogeneous(true);grid.set_column_spacing(4);grid.set_row_spacing(4);
            let weekdays=["Mon","Tue","Wed","Thu","Fri","Sat","Sun"];
            if view!="Day" {for (col,name) in weekdays.iter().enumerate(){let l=label(name);l.add_css_class("muted");grid.attach(&l,col as i32,0,1,1);}}
            let count=if view=="Week"{7}else if view=="Day"{1}else{42};
            for i in 0..count {let day=calendar_shift(&base,"Day",i);let cell=gtk::Button::new();cell.set_halign(gtk::Align::Fill);cell.set_valign(gtk::Align::Fill);let items=snapshot.records.iter().filter(|r|model::matches(r,4,profile,query,&day)).collect::<Vec<_>>();let col=if view=="Day"{0}else{i%7};let row=if view=="Day"{0}else{i/7+1};let body=vbox(2);body.append(&label(&day[8..10]));for item in items.iter().take(2){body.append(&text(&item.title));}if items.len()>2{body.append(&label(&format!("+{} more",items.len()-2)));}cell.set_child(Some(&body));let selected=day==date;if selected{cell.add_css_class("suggested-action");}let ui=self.clone();let clicked_view=view.clone();cell.connect_clicked(move |_|{ui.state.borrow_mut().selected_date=day.clone();if clicked_view!="Day"{ui.state.borrow_mut().calendar_view="Day".into();}ui.render();});grid.attach(&cell,col as i32,row,1,1);}
            b.append(&grid);
        }
        self.page.append(&p);
    }
    fn editor(self: &Rc<Self>, existing: Option<Record>) {
        if existing.as_ref().is_some_and(|r|r.kind=="project"&&!r.deleted) || (existing.is_none() && self.state.borrow().section==3) { self.project_editor(existing);return; }
        let writable={let s=self.state.borrow();!s.loading && (s.demo || s.journal.is_some())};
        if existing.is_none() && !writable { return; }
        let default_kind=match self.state.borrow().section {2=>"subject",3=>"project",4=>"event",5=>"source",6=>"overview",_=>"task"};
        let original=existing.unwrap_or_else(||Record{kind:default_kind.into(),source:"Linux".into(),..Default::default()});
        let dialog=gtk::Dialog::builder().transient_for(&self.window).modal(true).title(if writable {"DayOS record"}else{"Record details · sync busy"}).default_width(480).build();
        let area=dialog.content_area(); let content=vbox(4); content.add_css_class("dialog-content"); theme::apply(&content, &self.state.borrow().prefs); let form_scroll=gtk::ScrolledWindow::builder().vexpand(true).min_content_height(380).max_content_height(580).propagate_natural_height(true).child(&content).build(); area.append(&form_scroll);
        let title=gtk::Entry::new(); title.set_text(&original.title); title.set_editable(writable); content.append(&label("Title")); content.append(&title);
        let kinds=["task","subject","project","event","source","overview","suggestion","setting"]; let kind=choose(&kinds,&original.kind); kind.set_sensitive(writable && original.id.is_empty()); content.append(&label("Type"));content.append(&kind);
        let profiles=["Unassigned","School","Work","Personal"]; let profile=choose(&profiles,&original.profile);profile.set_sensitive(writable);content.append(&label("Profile"));content.append(&profile);
        let due=gtk::Entry::new();due.set_text(&original.due);due.set_placeholder_text(Some("YYYY-MM-DD"));due.set_editable(writable);content.append(&label("Due date"));content.append(&due);
        let start=gtk::Entry::new();start.set_text(&original.start);start.set_placeholder_text(Some("YYYY-MM-DD or ISO 8601"));start.set_editable(writable);content.append(&label("Scheduled start"));content.append(&start);
        let end=gtk::Entry::new();end.set_text(&original.end);end.set_placeholder_text(Some("YYYY-MM-DD or ISO 8601"));end.set_editable(writable);content.append(&label("Scheduled end"));content.append(&end);
        let mut projects:Vec<(String,String)>=self.state.borrow().snapshot.records.iter().filter(|r|!r.deleted&&!r.purged&&["project","subject"].contains(&r.kind.as_str())).map(|r|(r.id.clone(),format!("{} · {}",r.title,if r.source.is_empty(){r.kind.as_str()}else{r.source.as_str()}))).collect();
        projects.sort_by(|a,b|a.1.cmp(&b.1));projects.insert(0,(String::new(),"No project".into()));
        if !projects.iter().any(|p|p.0==original.project){projects.push((original.project.clone(),"Current project (unavailable)".into()));}
        let labels:Vec<&str>=projects.iter().map(|p|p.1.as_str()).collect();let project=choose(&labels,projects.iter().find(|p|p.0==original.project).map(|p|p.1.as_str()).unwrap_or("No project"));project.set_sensitive(writable);content.append(&label("Project"));content.append(&project);
        let priorities=["none","low","medium","high"];let priority=choose(&priorities,&original.priority);content.append(&label("Task priority"));content.append(&priority);
        let repeat=gtk::Entry::new();repeat.set_text(&original.recurrence);repeat.set_editable(writable);content.append(&label("Repeat rule (optional)"));content.append(&repeat);
        let all_day=gtk::CheckButton::with_label("All-day event (start and exclusive end dates)");all_day.set_active(original.extra.get("allDay").and_then(|v|v.as_bool())==Some(true));all_day.set_sensitive(writable);content.append(&all_day);
        let apple=gtk::CheckButton::with_label("Approve Apple copy");apple.set_active(original.extra.get("appleApproved").and_then(|v|v.as_bool())==Some(true));apple.set_sensitive(writable);content.append(&apple);
        let targets=["calendar","reminders"];let target=choose(&targets,original.extra.get("appleTarget").and_then(|v|v.as_str()).filter(|v|targets.contains(v)).unwrap_or(if original.kind=="event"{"calendar"}else{"reminders"}));target.set_sensitive(writable);content.append(&label("Apple destination"));content.append(&target);
        let notes=gtk::TextView::new(); notes.set_wrap_mode(gtk::WrapMode::WordChar);notes.set_editable(writable);notes.buffer().set_text(&original.body); let scroll=gtk::ScrolledWindow::builder().min_content_height(100).child(&notes).build();content.append(&label("Notes"));content.append(&scroll);
        let warning=text("");content.append(&warning);
        let actions=hbox(6); actions.add_css_class("dialog-actions"); actions.set_halign(gtk::Align::End);
        if writable {
            if !original.id.is_empty() {
                let remove=button(if original.deleted{"Restore"}else{"Delete…"},if original.deleted{"recovery"}else{"trash"});
                let d=dialog.downgrade(); remove.connect_clicked(move |_|{if let Some(d)=d.upgrade(){d.response(gtk::ResponseType::Other(1));}}); actions.append(&remove);
            }
            let save=button("Save","save"); let d=dialog.downgrade(); save.connect_clicked(move |_|{if let Some(d)=d.upgrade(){d.response(gtk::ResponseType::Accept);}}); actions.append(&save);
        }
        let close=gtk::Button::with_label("Close"); close.set_size_request(76,-1); let d=dialog.downgrade(); close.connect_clicked(move |_|{if let Some(d)=d.upgrade(){d.response(gtk::ResponseType::Close);}}); actions.append(&close); content.append(&actions);
        let ui=self.clone();
        dialog.connect_response(move |d,response| {
            if response==gtk::ResponseType::Accept || response==gtk::ResponseType::Other(1) {
                if ui.state.borrow().loading {d.close();return;}
                let mut r=original.clone();
                if response==gtk::ResponseType::Accept {
                    if title.text().trim().is_empty(){warning.set_text("A title is required.");return;}
                    if !due.text().is_empty() && glib::DateTime::from_iso8601(&format!("{}T12:00:00",due.text()),Some(&glib::TimeZone::local())).is_err(){warning.set_text("Enter a valid due date (YYYY-MM-DD).");return;}
                    r.title=title.text().to_string(); r.kind=kinds[kind.selected() as usize].into(); r.profile=if profile.selected()==0{String::new()}else{profiles[profile.selected() as usize].into()};r.due=due.text().to_string();r.start=start.text().to_string();let buf=notes.buffer();r.body=buf.text(&buf.start_iter(),&buf.end_iter(),true).to_string();
                    r.end=end.text().to_string();r.project=projects.get(project.selected() as usize).map(|p|p.0.clone()).unwrap_or_default();r.recurrence=repeat.text().to_string();
                    if r.kind=="event"&&all_day.is_active(){
                        if r.start.len()!=10||r.end.len()!=10||r.start>=r.end||[&r.start,&r.end].iter().any(|v|glib::DateTime::from_iso8601(&format!("{v}T12:00:00"),Some(&glib::TimeZone::local())).is_err()){warning.set_text("All-day events require valid start and exclusive end dates.");return;}
                        r.extra.insert("allDay".into(),true.into());
                    } else if r.kind=="event"||r.kind=="task" {
                        let parse=|v:&str|glib::DateTime::from_iso8601(v,Some(&glib::TimeZone::local())).ok();
                        let a=parse(&r.start);let b=parse(&r.end);
                        if (!r.start.is_empty()&&a.is_none())||(!r.end.is_empty()&&b.is_none())||b.as_ref().is_some_and(|end|a.as_ref().map_or(true,|start|end.to_unix()<=start.to_unix())){warning.set_text("Use valid ISO 8601 times; end must follow start.");return;}
                        if r.kind=="event"{r.extra.insert("allDay".into(),false.into());}
                        if r.start!=original.start {if let Some(a)=a{if let Ok(v)=a.format("%Y-%m-%dT%H:%M:%S%:z"){r.start=v.to_string();}}}
                        if r.end!=original.end {if let Some(b)=b{if let Ok(v)=b.format("%Y-%m-%dT%H:%M:%S%:z"){r.end=v.to_string();}}}
                    }
                    if ["event","task"].contains(&r.kind.as_str()) {r.extra.insert("appleApproved".into(),apple.is_active().into());r.extra.insert("appleTarget".into(),targets[target.selected() as usize].into());}
                    r.priority=if r.kind=="task"{priorities[priority.selected() as usize].into()}else{String::new()};
                    if r.id.is_empty(){r.id=glib::uuid_string_random().to_string();r.created=glib::DateTime::now_utc().ok().and_then(|d|d.format("%Y-%m-%dT%H:%M:%SZ").ok()).map(|x|x.to_string()).unwrap_or_else(today);}
                } else {
                    if r.deleted {r.restore();} else {d.close();ui.confirm_remove(r);return;}
                }
                ui.save_record(r);
            } d.close();
        }); dialog.present();
    }
    fn settings(self: &Rc<Self>) {
        let (prefs,endpoint,loading,demo)={let s=self.state.borrow();(s.prefs.clone(),s.endpoint.clone(),s.loading,s.demo)};
        let (p,b)=panel("Appearance");
        b.append(&text("Classic Luna controls, cream panels and colorful icons. Window decorations, cursor and scaling follow your Linux desktop."));
        let mode=choose(MODES,&prefs.mode); let accent=choose(ACCENTS,&prefs.accent); let compact=gtk::CheckButton::with_label("Compact navigation and record rows");compact.set_active(prefs.compact);
        b.append(&label("Light / dark mode"));b.append(&mode);b.append(&label("Color scheme"));b.append(&accent);b.append(&compact);
        mode.set_sensitive(prefs.accent!="Desktop theme");
        let ui=self.clone();mode.connect_selected_notify(move|d|{ui.preference(|p|p.mode=MODES[d.selected() as usize].into());});
        let ui=self.clone();accent.connect_selected_notify(move|d|{ui.preference(|p|p.accent=ACCENTS[d.selected() as usize].into());ui.render();});
        let ui=self.clone();compact.connect_toggled(move|c|ui.preference(|p|p.compact=c.is_active()));
        self.page.append(&p);
        let (p,b)=panel("Server connection"); b.append(&text("Use the existing DayOS HTTPS API. Credentials stay in memory unless you save them privately on this device for automatic connection at launch. Your system must trust the DayOS CA. Edits are queued privately and synchronized using server revisions."));
        let url=gtk::Entry::new();url.set_placeholder_text(Some("https://your-dayos-server:8000"));url.set_text(if endpoint.is_empty(){DEFAULT_SERVER_ORIGIN}else{&endpoint});b.append(&label("Server origin"));b.append(&url);
        let token=gtk::PasswordEntry::new();token.set_show_peek_icon(true);token.set_placeholder_text(Some("Device token"));b.append(&label("Device token (enter for a new connection)"));b.append(&token);
        let remember=gtk::CheckButton::with_label("Remember token privately on this device and connect automatically at launch");remember.set_active(api::load_connection().ok().flatten().is_some());b.append(&remember);
        let actions=hbox(8);let connect=button("Connect / synchronize","recovery");connect.set_sensitive(!loading);actions.append(&connect);let reset=button(if demo{"Reset sample data"}else{"Return to sample data"},"home");reset.set_sensitive(!loading);actions.append(&reset);b.append(&actions);
        let ui=self.clone();connect.connect_clicked(move|_|{let typed=token.text().to_string();let endpoint=url.text().to_string();let should_remember=remember.is_active();token.set_text("");let secret=if !typed.is_empty(){Some(typed)}else{let s=ui.state.borrow();(s.endpoint==endpoint&&!s.token.is_empty()).then(||s.token.clone())};let Some(secret)=secret else{ui.state.borrow_mut().status="Enter a device token for this server.".into();ui.update_chrome();return;};let stored=if should_remember{api::save_connection(&endpoint,&secret)}else{api::clear_connection()};if let Err(error)=stored{ui.state.borrow_mut().status=error;ui.update_chrome();return;}ui.load_server(endpoint,secret);});
        let ui=self.clone();reset.connect_clicked(move|_|{let mut s=ui.state.borrow_mut();if s.loading{return;}s.demo=true;s.pending_purge.clear();s.token.clear();s.snapshot=model::demo(&today());s.status="Sample workspace restored".into();drop(s);ui.render();});self.page.append(&p);
        let (p,b)=panel("Storage cleanup");let cutoff=gtk::Entry::new();cutoff.set_placeholder_text(Some("YYYY-MM-DD"));cutoff.set_text(&glib::DateTime::now_local().ok().and_then(|d|d.add_years(-1).ok()).and_then(|d|d.format("%Y-%m-%d").ok()).map(|v|v.to_string()).unwrap_or_else(today));b.append(&label("Records older than"));b.append(&cutoff);
        let completed=gtk::CheckButton::with_label("Include completed task history");b.append(&completed);b.append(&text("Only already-deleted records are selected by default, using their creation date. Completed tasks use their completion date. Apple links and conflicts are protected."));
        let cleanup=button("Review cleanup…","trash");cleanup.set_sensitive(!demo&&!loading);let ui=self.clone();cleanup.connect_clicked(move |_|{let date=cutoff.text().to_string();if date.len()!=10||date>today()||glib::DateTime::from_iso8601(&format!("{date}T12:00:00"),Some(&glib::TimeZone::local())).is_err(){return;}let include=completed.is_active();let candidates=ui.state.borrow().snapshot.records.iter().filter(|r|!r.purged&&r.kind!="setting"&&((r.deleted&&r.created.get(..10).is_some_and(|d|d<date.as_str()))||(include&&r.kind=="task"&&r.done&&r.recurrence.is_empty()&&r.extra.get("completedAt").and_then(|v|v.as_str()).and_then(|d|d.get(..10)).is_some_and(|d|d<date.as_str())))).cloned().collect::<Vec<_>>();ui.confirm_purge(candidates,Some(date),include);});b.append(&cleanup);
        let undo=button("Undo pending removal","recovery");undo.set_sensitive(!self.state.borrow().pending_purge.is_empty());let ui=self.clone();undo.connect_clicked(move |_|{ui.state.borrow_mut().pending_purge.clear();ui.render();});b.append(&undo);
        let compact=button("Compact server database…","recovery");compact.set_sensitive(!demo&&!loading);let ui=self.clone();compact.connect_clicked(move |_|{let d=gtk::MessageDialog::builder().transient_for(&ui.window).modal(true).text("Compact server database?").secondary_text("Sync metadata and tombstones are preserved.").buttons(gtk::ButtonsType::OkCancel).build();let u=ui.clone();d.connect_response(move|dialog,r|{if r==gtk::ResponseType::Ok{u.write_action("api/sync/compact",serde_json::json!({"confirm":true}));}dialog.close();});d.present();});b.append(&compact);self.page.append(&p);
        let (p,b)=panel("About DayOS for Linux");b.append(&text("Native Rust + GTK 4\nLocal editing and revisioned server sync. Apple operations are mediated by paired Apple devices. Native recurrence expansion and local intelligence are not ported."));self.page.append(&p);
    }
    fn load_server(self: &Rc<Self>, endpoint:String, token:String) {
        let j=match api::load_journal(){Ok(j)=>j,Err(e)=>{self.state.borrow_mut().status=e;self.render();return;}};
        if !j.endpoint.is_empty()&&j.endpoint!=endpoint {self.state.borrow_mut().status="Different server. Archive local data in Recovery first.".into();self.render();return;}
        {let mut s=self.state.borrow_mut();if s.loading{return;}s.loading=true;s.status="Synchronizing HTTPS workspace…".into();} self.render();
        let (tx,rx)=mpsc::channel();let e=endpoint.clone();let t=token.clone();std::thread::spawn(move||{let _=tx.send(api::sync(&e,&t,j));});let ui=self.clone();
        glib::timeout_add_local(Duration::from_millis(100),move||{match rx.try_recv(){
            Ok(result)=>{let mut s=ui.state.borrow_mut();s.loading=false;match result{Ok(j)=>{s.snapshot=j.visible();s.journal=Some(j);s.demo=false;s.endpoint=endpoint.clone();s.token=token.clone();s.status="Workspace synchronized".into();},Err(error)=>{if let Ok(j)=api::load_journal(){if j.endpoint==endpoint&&!j.snapshot.history.is_empty(){s.snapshot=j.visible();s.journal=Some(j);s.demo=false;s.endpoint=endpoint.clone();s.token=token.clone();}}s.status=error;}}drop(s);ui.render();glib::ControlFlow::Break},
            Err(mpsc::TryRecvError::Empty)=>glib::ControlFlow::Continue,Err(mpsc::TryRecvError::Disconnected)=>{let mut s=ui.state.borrow_mut();s.loading=false;s.status="Connection worker stopped.".into();drop(s);ui.render();glib::ControlFlow::Break}
        }});
    }
    fn save_record(self:&Rc<Self>,r:Record) -> bool {
        let mut s=self.state.borrow_mut(); if s.loading {return false;}
        if s.demo {if let Some(old)=s.snapshot.records.iter_mut().find(|old|old.id==r.id){*old=r;}else{s.snapshot.records.push(r);}s.status="Sample record saved".into();drop(s);self.render();return true;}
        let mut j=match s.journal.clone(){Some(j)=>j,None=>return false};
        if r.purged||j.outbox.iter().any(|m|m.record.id==r.id){s.status="This record has a pending edit. Sync it before editing again.".into();drop(s);self.render();return false;}
        if j.snapshot.records.iter().any(|old|old.id==r.id&&(old.purged||old.revision!=r.revision)){s.status="Record changed. Reopen the editor.".into();drop(s);self.render();return false;}
        j.outbox.push(Mutation{id:glib::uuid_string_random().to_string(),base:r.revision,record:r});
        if let Err(e)=api::save_journal(&j){s.status=e;drop(s);self.render();return false;}
        s.snapshot=j.visible();s.journal=Some(j);s.status="Edit saved locally; pending sync".into();let can_sync=!s.token.is_empty();drop(s);self.render();if can_sync {self.refresh();} true
    }
    // Queue reviewed project study tasks in one durable local transaction. Server
    // still validates each booking, preserving rejected drafts for Recovery.
    fn save_study_batch(self:&Rc<Self>,records:Vec<Record>)->bool {
        if records.is_empty(){return false;}
        let mut s=self.state.borrow_mut();if s.loading{return false;}
        if s.demo {s.snapshot.records.extend(records);s.status="Sample study tasks saved".into();drop(s);self.render();return true;}
        let mut j=match s.journal.clone(){Some(j)=>j,None=>return false};
        if records.iter().any(|r|r.purged||r.deleted||r.revision!=0||j.snapshot.records.iter().any(|old|old.id==r.id)||j.outbox.iter().any(|m|m.record.id==r.id)){return false;}
        for r in records{j.outbox.push(Mutation{id:glib::uuid_string_random().to_string(),base:0,record:r});}
        if let Err(e)=api::save_journal(&j){s.status=e;drop(s);self.render();return false;}
        s.snapshot=j.visible();s.journal=Some(j);s.status="Study tasks saved locally; pending sync".into();let can_sync=!s.token.is_empty();drop(s);self.render();if can_sync{self.refresh();}true
    }
    fn confirm_remove(self:&Rc<Self>,r:Record){
        let d=gtk::MessageDialog::builder().transient_for(&self.window).modal(true).text("Move to Recently Deleted?").secondary_text("Linked Apple items may be removed by a paired Apple device, including the original recurring reminder series. Historical records are not automatically selected.").buttons(gtk::ButtonsType::OkCancel).build();
        let ui=self.clone();d.connect_response(move|dialog,response|{if response==gtk::ResponseType::Ok{let mut updated=r.clone();updated.remove();ui.save_record(updated);}dialog.close();});d.present();
    }
    fn confirm_purge(self:&Rc<Self>,records:Vec<Record>,before:Option<String>,completed:bool){
        if records.is_empty(){self.state.borrow_mut().status="No eligible old records".into();self.render();return;}
        let d=gtk::MessageDialog::builder().transient_for(&self.window).modal(true).text(format!("Permanently remove {} record(s)?",records.len())).secondary_text("Undo is available for five seconds in Recently Deleted or Storage cleanup. Backups may remain.").buttons(gtk::ButtonsType::OkCancel).build();let ui=self.clone();
        d.connect_response(move|dialog,response|{if response==gtk::ResponseType::Ok{ui.schedule_purge(records.clone(),before.clone(),completed);}dialog.close();});d.present();
    }
    fn schedule_purge(self:&Rc<Self>,records:Vec<Record>,before:Option<String>,completed:bool){
        let ticket=glib::uuid_string_random().to_string();let proof={let mut s=self.state.borrow_mut();if s.demo||s.loading||s.token.is_empty(){return;}let Some(j)=s.journal.as_ref() else{return};let proof=j.snapshot.history.clone();for r in &records {s.pending_purge.entry(r.id.clone()).or_insert(ticket.clone());}proof};self.render();let ui=self.clone();
        glib::timeout_add_local_once(Duration::from_secs(5),move||{
            let (endpoint,token,mut j,selected)={let mut s=ui.state.borrow_mut();let selected=records.into_iter().filter(|r|s.pending_purge.get(&r.id)==Some(&ticket)).collect::<Vec<_>>();for r in &selected{s.pending_purge.remove(&r.id);}if selected.is_empty()||s.loading||s.demo||s.token.is_empty(){drop(s);ui.render();return;}let Some(j)=s.journal.clone()else{return};let unchanged=selected.iter().all(|expected|j.snapshot.records.iter().find(|current|current.id==expected.id).is_some_and(|current|current.revision==expected.revision&&!current.purged&&(current.deleted||(before.is_some()&&completed&&current.done))&&!j.snapshot.conflicts.iter().any(|c|!c.resolved&&(c.local.id==expected.id||c.server.id==expected.id))));if j.snapshot.history!=proof||!j.outbox.is_empty()||!unchanged{s.status="Workspace or selected records changed; removal cancelled. Review again.".into();drop(s);ui.render();return;}s.loading=true;(s.endpoint.clone(),s.token.clone(),j,selected)};
            ui.render();let(tx,rx)=mpsc::channel();std::thread::spawn(move||{let total=selected.len();let mut skipped=0;let mut latest_proof=proof.clone();for (index,r) in selected.into_iter().enumerate(){match api::write(&endpoint,&token,&latest_proof,"api/sync/purge",&serde_json::json!({"id":r.id,"expected":r.revision,"before":before.as_deref().unwrap_or(""),"completed":completed})){Ok(receipt)=>latest_proof=receipt.history,Err(_)=>{skipped=total-index;break;}}}j.snapshot.history=latest_proof;let result=api::sync(&endpoint,&token,j);let _=tx.send((result,skipped));});let u=ui.clone();glib::timeout_add_local(Duration::from_millis(100),move||match rx.try_recv(){Ok((result,skipped))=>{let mut s=u.state.borrow_mut();s.loading=false;match result{Ok(j)=>{s.snapshot=j.visible();s.journal=Some(j);s.status=format!("Cleanup finished; {skipped} skipped or unconfirmed.");},Err(e)=>s.status=e}drop(s);u.render();glib::ControlFlow::Break},Err(mpsc::TryRecvError::Empty)=>glib::ControlFlow::Continue,Err(_)=>{u.state.borrow_mut().loading=false;u.render();glib::ControlFlow::Break}});
        });
    }
    fn write_action(self:&Rc<Self>,path:&'static str,body:serde_json::Value){
        let (e,t,j)={let mut s=self.state.borrow_mut();if s.loading||s.demo||s.token.is_empty(){return;}let Some(j)=s.journal.clone() else{return};if !j.outbox.is_empty(){s.status="Sync queued changes first".into();drop(s);self.render();return;}s.loading=true;(s.endpoint.clone(),s.token.clone(),j)};
        self.render();let (tx,rx)=mpsc::channel();let endpoint=e.clone();let token=t.clone();std::thread::spawn(move||{let result=api::write(&endpoint,&token,&j.snapshot.history,path,&body).and_then(|_|api::sync(&endpoint,&token,j));let _=tx.send(result);});let ui=self.clone();
        glib::timeout_add_local(Duration::from_millis(100),move||match rx.try_recv(){Ok(result)=>{let mut s=ui.state.borrow_mut();s.loading=false;match result{Ok(j)=>{s.snapshot=j.visible();s.journal=Some(j);s.status="Workspace updated".into();},Err(e)=>s.status=e}drop(s);ui.render();glib::ControlFlow::Break},Err(mpsc::TryRecvError::Empty)=>glib::ControlFlow::Continue,Err(_)=>{ui.state.borrow_mut().loading=false;ui.render();glib::ControlFlow::Break}});
    }
    fn reset_workspace(self:&Rc<Self>){
        let d=gtk::MessageDialog::builder().transient_for(&self.window).modal(true).text("Archive this local workspace?").secondary_text("The local journal and queued edits will be preserved in a private recovery file. They will no longer be uploaded automatically. Reconnect to load the restored workspace.").buttons(gtk::ButtonsType::OkCancel).build();let ui=self.clone();
        d.connect_response(move|dialog,response|{if response==gtk::ResponseType::Ok&&!ui.state.borrow().loading{match api::archive_journal(){Ok(path)=>{let mut s=ui.state.borrow_mut();s.journal=Some(Journal::default());s.pending_purge.clear();s.demo=true;s.snapshot=model::demo(&today());s.token.clear();s.status=format!("Archived: {}. Reconnect in Settings.",path.display());drop(s);ui.render();},Err(e)=>{ui.state.borrow_mut().status=e;ui.render();}}}dialog.close();});d.present();
    }
    fn refresh(self: &Rc<Self>) { let (demo,endpoint,token,loading)={let s=self.state.borrow();(s.demo,s.endpoint.clone(),s.token.clone(),s.loading)};if loading{return;}if demo{self.state.borrow_mut().status="Sample workspace refreshed (no server connection)".into();self.render();}else{self.load_server(endpoint,token);} }
}

fn build(app:&gtk::Application) {
    theme::install();
    let window=gtk::ApplicationWindow::builder().application(app).title("DayOS").default_width(900).default_height(640).build();
    window.set_size_request(680,480); // Do not set a titlebar or cursor: GTK/compositor owns both.
    let prefs=Preferences::load();let root=vbox(0);root.add_css_class("dayos");theme::apply(&root,&prefs);window.set_child(Some(&root));
    let menu=hbox(2);menu.add_css_class("menu-strip");let (file,file_items)=menu_button("File",&["New record","Refresh workspace","Quit"]);let (view,view_items)=menu_button("View",&["Today","Appearance settings"]);let (help,help_items)=menu_button("Help",&["About DayOS","Recovery information"]);menu.append(&file);menu.append(&view);menu.append(&help);root.append(&menu);
    let toolbar=hbox(4);toolbar.add_css_class("toolbar");let back=button("Back","back");let forward=button("Forward","forward");let new=button("New","new");let refresh=button("Refresh","recovery");let appearance=button("Settings","settings");for b in [&back,&forward,&new,&refresh,&appearance]{toolbar.append(b);}let path=styled("DayOS / Today","muted");path.set_hexpand(true);toolbar.append(&path);root.append(&toolbar);
    let filters=hbox(5);filters.add_css_class("toolbar");filters.append(&label("Profile:"));let profile=choose(PROFILES,PROFILES[0]);filters.append(&profile);let search=gtk::SearchEntry::new();search.set_placeholder_text(Some("Search this section…"));search.set_hexpand(true);filters.append(&search);let toggle=button("Light / Dark","sun");filters.append(&toggle);root.append(&filters);
    let workspace=hbox(0);workspace.set_vexpand(true);root.append(&workspace);
    let side=vbox(6);side.add_css_class("sidebar");let brand=hbox(7);brand.append(&icon("sun",24));let brand_title=styled("DayOS","group-header");brand.append(&brand_title);side.append(&brand);
    let mut nav=Vec::new();for (title,indices) in [("Planner",0..7),("Workspace",7..11)]{let group=vbox(1);group.add_css_class("sidebar-card");group.append(&styled(title,"group-header"));for i in indices{let b=button(SECTIONS[i].0,SECTIONS[i].1);b.add_css_class("nav-button");b.set_halign(gtk::Align::Fill);group.append(&b);nav.push(b);}side.append(&group);}
    let side_scroll=gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).vscrollbar_policy(gtk::PolicyType::Automatic).child(&side).build();workspace.append(&side_scroll);
    let page=vbox(7);page.add_css_class("content");page.set_hexpand(true);let scroll=gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).vscrollbar_policy(gtk::PolicyType::Automatic).hexpand(true).vexpand(true).child(&page).build();workspace.append(&scroll);
    let footer=hbox(10);footer.add_css_class("statusbar");footer.append(&icon("info",16));let status=label("");status.set_hexpand(true);status.set_ellipsize(gtk::pango::EllipsizeMode::End);footer.append(&status);let mode_status=label("");footer.append(&mode_status);root.append(&footer);
    let loaded=api::load_journal();let journal=loaded.as_ref().ok().cloned();let cached=journal.as_ref().filter(|j|!j.snapshot.history.is_empty());let connection_result=api::load_connection();let connection=connection_result.as_ref().ok().and_then(|c|c.clone());let initial_status=connection_result.err().or_else(||loaded.err()).unwrap_or_else(||"Ready · reconnect to synchronize".into());let endpoint=cached.map(|j|j.endpoint.clone()).or_else(||connection.as_ref().map(|c|c.endpoint.clone())).unwrap_or_else(||DEFAULT_SERVER_ORIGIN.into());let state=State{snapshot:cached.map(|j|j.visible()).unwrap_or_else(||model::demo(&today())),journal:journal.clone(),demo:cached.is_none(),loading:false,prefs,section:0,back:vec![],forward:vec![],profile:PROFILES[0].into(),query:String::new(),selected_date:today(),calendar_view:"Agenda".into(),endpoint,token:String::new(),status:initial_status,pending_purge:std::collections::BTreeMap::new()};
    let ui=Rc::new(Ui{window:window.clone(),root,page,status,mode_status,path,nav,back,forward,new,refresh,search,state:RefCell::new(state)});
    for (i,b) in ui.nav.iter().enumerate(){let u=ui.clone();b.connect_clicked(move |_|u.navigate(i));}
    let u=ui.clone();ui.back.connect_clicked(move |_|u.step(true));let u=ui.clone();ui.forward.connect_clicked(move |_|u.step(false));let u=ui.clone();ui.new.connect_clicked(move |_|u.editor(None));let u=ui.clone();ui.refresh.connect_clicked(move |_|u.refresh());let u=ui.clone();appearance.connect_clicked(move |_|u.navigate(10));
    let u=ui.clone();profile.connect_selected_notify(move|d|{u.state.borrow_mut().profile=PROFILES[d.selected() as usize].into();u.render();});let u=ui.clone();ui.search.connect_search_changed(move|e|{let changed={let mut s=u.state.borrow_mut();let q=e.text().to_string();if [7,8,10].contains(&s.section)||s.query==q{false}else{s.query=q;true}};if changed{u.render();}});
    let u=ui.clone();toggle.connect_clicked(move |_|{u.preference(|p|{let dark=p.mode=="Dark"||(p.mode=="System"&&theme::desktop_dark());if p.accent=="Desktop theme"{p.accent="Luna blue".into();}p.mode=if dark{"Light"}else{"Dark"}.into();});if u.state.borrow().section==10{u.render();}});
    let u=ui.clone();file_items[0].connect_clicked(move |_|u.editor(None));let u=ui.clone();file_items[1].connect_clicked(move |_|u.refresh());let w=window.clone();file_items[2].connect_clicked(move |_|w.close());
    let u=ui.clone();view_items[0].connect_clicked(move |_|u.navigate(0));let u=ui.clone();view_items[1].connect_clicked(move |_|u.navigate(10));let u=ui.clone();help_items[0].connect_clicked(move |_|u.navigate(10));let u=ui.clone();help_items[1].connect_clicked(move |_|u.navigate(8));
    // Poll only local desktop appearance; never poll the network automatically.
    let weak=Rc::downgrade(&ui);glib::timeout_add_local(Duration::from_secs(2),move||{if let Some(u)=weak.upgrade(){let s=u.state.borrow();if s.prefs.mode=="System"{theme::apply(&u.root,&s.prefs);}glib::ControlFlow::Continue}else{glib::ControlFlow::Break}});
    ui.render();window.present();if let Some(connection)=connection{ui.load_server(connection.endpoint,connection.token);}
}
fn main() { let app=gtk::Application::builder().application_id("io.github.dayos.Linux").build();app.connect_activate(|app|{if let Some(w)=app.active_window(){w.present();}else{build(app);}});app.run(); }
