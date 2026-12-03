mod api;
mod model;
mod theme;

use gtk::{gdk, glib, prelude::*};
use model::{Record, Snapshot, SECTIONS};
use std::{cell::RefCell, rc::Rc, sync::mpsc, time::Duration};
use theme::Preferences;

type VBox = gtk::Box;
const PROFILES: &[&str] = &["All profiles", "School", "Work", "Personal"];
const MODES: &[&str] = &["Light", "Dark", "System"];
const ACCENTS: &[&str] = &["Luna blue", "Olive green", "Silver", "Desktop theme"];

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
fn choose(values: &[&str], current: &str) -> gtk::DropDown { let d = gtk::DropDown::from_strings(values); d.set_selected(values.iter().position(|v| *v == current).unwrap_or(0) as u32); d }
fn empty(parent: &VBox, message: &str) { parent.append(&styled(message, "muted")); }
fn record_icon(kind: &str) -> &str { match kind { "task" => "tasks", "event" => "calendar", "subject" => "academics", "project" => "projects", "overview" => "overviews", _ => "inbox" } }

struct State {
    snapshot: Snapshot, demo: bool, loading: bool, prefs: Preferences,
    section: usize, back: Vec<usize>, forward: Vec<usize>, profile: String, query: String,
    selected_date: String, endpoint: String, token: String, status: String, next_id: usize,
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
        self.status.set_text(&s.status); self.mode_status.set_text(if s.loading { "Connecting…" } else if s.demo { "Sample workspace · local only" } else { "Server snapshot · read-only" });
        self.back.set_sensitive(!s.back.is_empty()); self.forward.set_sensitive(!s.forward.is_empty());
        self.new.set_sensitive(s.demo && !s.loading); self.refresh.set_sensitive(!s.loading);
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
            8 => ("Recovery", "Review the limitations of this frontend preview.".into(), "recovery"), 9 => ("Recently Deleted", "View deleted records.".into(), "trash"),
            _ => ("Settings", "Personalize DayOS and connect to your server.".into(), "settings"),
        };
        let banner = hbox(7); banner.add_css_class("banner"); banner.append(&icon(symbol, 24)); let titles = vbox(1);
        titles.append(&styled(heading, "page-title")); titles.append(&styled(&subtitle, "muted")); banner.append(&titles); self.page.append(&banner);
        if section == 10 { self.settings(); return; }
        if section == 8 { let (p,b) = panel("Restore-safe preview"); b.append(&text("This client does not upload edits or maintain a durable outbox. Use the existing DayOS clients to recover pending writes or resolve server history changes. Failed refreshes leave the current snapshot visible.")); self.page.append(&p); return; }
        if section == 7 {
            let (p,b) = panel("Unresolved conflicts");
            for c in snapshot.conflicts.iter().filter(|c| !c.resolved) {
                b.append(&styled(&c.local.title, "record-title"));
                b.append(&text(&format!("Incoming (revision {}): {}\n{}\n\nServer (revision {}): {}\n{}",c.local.revision,c.local.title,c.local.body,c.server.revision,c.server.title,c.server.body)));
                b.append(&gtk::Separator::new(gtk::Orientation::Horizontal));
            }
            if !snapshot.conflicts.iter().any(|c| !c.resolved) { empty(&b, "No unresolved conflicts in this workspace."); }
            b.append(&styled("Resolve conflicts in an existing DayOS client.", "muted")); self.page.append(&p); return;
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
        }
        if section == 4 {
            let (p,b) = panel("Date navigator"); let cal = gtk::Calendar::new();
            if let Ok(d) = glib::DateTime::from_iso8601(&format!("{date}T12:00:00"), Some(&glib::TimeZone::local())) { cal.select_day(&d); }
            cal.set_halign(gtk::Align::Start); b.append(&cal); self.page.append(&p);
            let ui = self.clone(); cal.connect_day_selected(move |c| { let chosen = c.date().format("%Y-%m-%d").map(|d| d.to_string()).unwrap_or_else(|_| today());
                let changed = { let mut s=ui.state.borrow_mut(); if s.selected_date == chosen { false } else { s.selected_date=chosen; true } }; if changed { ui.render(); }
            });
        }
        let active_date = if section == 4 { date } else { today() };
        let mut records: Vec<_> = snapshot.records.into_iter().filter(|r| model::matches(r,section,&profile,&query,&active_date)).collect();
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
            let check = gtk::CheckButton::new(); check.set_active(r.done); check.set_sensitive(demo && !self.state.borrow().loading); check.set_tooltip_text(Some(&format!("Toggle completion: {}",r.title))); row.append(&check);
            let ui=self.clone(); let id=r.id.clone(); check.connect_toggled(move |c| { { let mut s=ui.state.borrow_mut(); if !s.demo || s.loading {return;} if let Some(r)=s.snapshot.records.iter_mut().find(|r|r.id==id){r.done=c.is_active();} } ui.render(); });
        }
        row.append(&icon(record_icon(&r.kind),16)); let description = vbox(1); description.set_hexpand(true);
        let title = styled(&r.title,"record-title"); description.append(&title);
        let meta = [&r.profile, &r.due, &r.start, &r.source].iter().filter(|s| !s.is_empty()).map(|s|s.as_str()).collect::<Vec<_>>().join("  ·  ");
        if !meta.is_empty() { description.append(&styled(&meta,"muted")); }
        let link=gtk::Button::new(); link.add_css_class("record-link"); link.set_hexpand(true); link.set_child(Some(&description)); link.set_tooltip_text(Some(if demo {"Open sample record"} else {"View server record"})); row.append(&link);
        let ui=self.clone(); link.connect_clicked(move |_|ui.editor(Some(r.clone()))); parent.append(&row);
    }
    fn editor(self: &Rc<Self>, existing: Option<Record>) {
        let writable={let s=self.state.borrow();s.demo && !s.loading};
        if existing.is_none() && !writable { return; }
        let default_kind=match self.state.borrow().section {2=>"subject",3=>"project",4=>"event",5=>"source",6=>"overview",_=>"task"};
        let original=existing.unwrap_or_else(||Record{kind:default_kind.into(),source:"Example data".into(),..Default::default()});
        let dialog=gtk::Dialog::builder().transient_for(&self.window).modal(true).title(if writable {"DayOS record"}else{"Record details · read-only"}).default_width(480).build();
        let content=dialog.content_area(); content.add_css_class("dialog-content"); theme::apply(&content, &self.state.borrow().prefs); content.set_spacing(4);
        let title=gtk::Entry::new(); title.set_text(&original.title); title.set_editable(writable); content.append(&label("Title")); content.append(&title);
        let kinds=["task","subject","project","event","source","overview","suggestion","setting"]; let kind=choose(&kinds,&original.kind); kind.set_sensitive(writable); content.append(&label("Type"));content.append(&kind);
        let profiles=["Unassigned","School","Work","Personal"]; let profile=choose(&profiles,&original.profile);profile.set_sensitive(writable);content.append(&label("Profile"));content.append(&profile);
        let due=gtk::Entry::new();due.set_text(&original.due);due.set_placeholder_text(Some("YYYY-MM-DD"));due.set_editable(writable);content.append(&label("Due date"));content.append(&due);
        let start=gtk::Entry::new();start.set_text(&original.start);start.set_placeholder_text(Some("YYYY-MM-DD or ISO 8601"));start.set_editable(writable);content.append(&label("Scheduled start"));content.append(&start);
        let notes=gtk::TextView::new(); notes.set_wrap_mode(gtk::WrapMode::WordChar);notes.set_editable(writable);notes.buffer().set_text(&original.body); let scroll=gtk::ScrolledWindow::builder().min_content_height(100).child(&notes).build();content.append(&label("Notes"));content.append(&scroll);
        let warning=text("");content.append(&warning);
        let actions=hbox(6); actions.add_css_class("dialog-actions"); actions.set_halign(gtk::Align::End);
        if writable {
            if !original.id.is_empty() {
                let remove=button(if original.deleted{"Restore sample"}else{"Delete sample"},if original.deleted{"recovery"}else{"trash"});
                let d=dialog.downgrade(); remove.connect_clicked(move |_|{if let Some(d)=d.upgrade(){d.response(gtk::ResponseType::Other(1));}}); actions.append(&remove);
            }
            let save=button("Save sample","save"); let d=dialog.downgrade(); save.connect_clicked(move |_|{if let Some(d)=d.upgrade(){d.response(gtk::ResponseType::Accept);}}); actions.append(&save);
        }
        let close=gtk::Button::with_label("Close"); close.set_size_request(76,-1); let d=dialog.downgrade(); close.connect_clicked(move |_|{if let Some(d)=d.upgrade(){d.response(gtk::ResponseType::Close);}}); actions.append(&close); content.append(&actions);
        let ui=self.clone();
        dialog.connect_response(move |d,response| {
            if response==gtk::ResponseType::Accept || response==gtk::ResponseType::Other(1) {
                let mut s=ui.state.borrow_mut(); if !s.demo || s.loading {d.close();return;}
                let mut r=original.clone();
                if response==gtk::ResponseType::Accept {
                    if title.text().trim().is_empty(){warning.set_text("A title is required.");return;}
                    if !due.text().is_empty() && glib::DateTime::from_iso8601(&format!("{}T12:00:00",due.text()),Some(&glib::TimeZone::local())).is_err(){warning.set_text("Enter a valid due date (YYYY-MM-DD).");return;}
                    r.title=title.text().to_string(); r.kind=kinds[kind.selected() as usize].into(); r.profile=if profile.selected()==0{String::new()}else{profiles[profile.selected() as usize].into()};r.due=due.text().to_string();r.start=start.text().to_string();let buf=notes.buffer();r.body=buf.text(&buf.start_iter(),&buf.end_iter(),true).to_string();
                    if r.id.is_empty(){s.next_id+=1;r.id=format!("new-{}",s.next_id);}
                } else {r.deleted=!r.deleted;}
                if let Some(old)=s.snapshot.records.iter_mut().find(|old|old.id==r.id){*old=r;}else{s.snapshot.records.push(r);}
                s.status="Sample record updated · not synchronized".into(); drop(s); ui.render();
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
        let (p,b)=panel("Server connection · read-only"); b.append(&text("Use the existing DayOS HTTPS API. Credentials stay in memory for this session. The system must trust your DayOS CA. No server writes are supported."));
        let url=gtk::Entry::new();url.set_placeholder_text(Some("https://your-dayos-server:8000"));url.set_text(&endpoint);b.append(&label("Server origin"));b.append(&url);
        let token=gtk::PasswordEntry::new();token.set_show_peek_icon(true);token.set_placeholder_text(Some("Device token"));b.append(&label("Device token (enter for a new connection)"));b.append(&token);
        let actions=hbox(8);let connect=button("Load server snapshot","recovery");connect.set_sensitive(!loading);actions.append(&connect);let reset=button(if demo{"Reset sample data"}else{"Return to sample data"},"home");reset.set_sensitive(!loading);actions.append(&reset);b.append(&actions);
        let ui=self.clone();connect.connect_clicked(move|_|{let secret=token.text().to_string();let endpoint=url.text().to_string();token.set_text("");if !secret.is_empty(){ui.load_server(endpoint,secret);}else{let s=ui.state.borrow();if s.endpoint==endpoint&&!s.token.is_empty(){let secret=s.token.clone();drop(s);ui.load_server(endpoint,secret);}else{drop(s);ui.state.borrow_mut().status="Enter a device token for this server.".into();ui.update_chrome();}}});
        let ui=self.clone();reset.connect_clicked(move|_|{let mut s=ui.state.borrow_mut();if s.loading{return;}s.demo=true;s.token.clear();s.endpoint.clear();s.snapshot=model::demo(&today());s.status="Sample workspace restored".into();drop(s);ui.render();});self.page.append(&p);
        let (p,b)=panel("About DayOS for Linux");b.append(&text("Native Rust + GTK 4 · frontend preview\nNo browser engine, Electron, WebView or backend modifications. Apple integrations, offline sync, recurrence expansion and local intelligence are not ported."));self.page.append(&p);
    }
    fn load_server(self: &Rc<Self>, endpoint:String, token:String) {
        {let mut s=self.state.borrow_mut();if s.loading{return;}s.loading=true;s.status="Loading HTTPS snapshot…".into();} self.render();
        let (tx,rx)=mpsc::channel();let e=endpoint.clone();let t=token.clone();std::thread::spawn(move||{let _=tx.send(api::snapshot(&e,&t));});let ui=self.clone();
        glib::timeout_add_local(Duration::from_millis(100),move||{match rx.try_recv(){
            Ok(result)=>{let mut s=ui.state.borrow_mut();s.loading=false;match result{Ok(snapshot)=>{s.snapshot=snapshot;s.demo=false;s.endpoint=endpoint.clone();s.token=token.clone();s.status="Server snapshot loaded successfully".into();},Err(error)=>{s.status=error;}}drop(s);ui.render();glib::ControlFlow::Break},
            Err(mpsc::TryRecvError::Empty)=>glib::ControlFlow::Continue,Err(mpsc::TryRecvError::Disconnected)=>{let mut s=ui.state.borrow_mut();s.loading=false;s.status="Connection worker stopped.".into();drop(s);ui.render();glib::ControlFlow::Break}
        }});
    }
    fn refresh(self: &Rc<Self>) { let (demo,endpoint,token,loading)={let s=self.state.borrow();(s.demo,s.endpoint.clone(),s.token.clone(),s.loading)};if loading{return;}if demo{self.state.borrow_mut().status="Sample workspace refreshed (no server connection)".into();self.render();}else{self.load_server(endpoint,token);} }
}

fn build(app:&gtk::Application) {
    theme::install();
    let window=gtk::ApplicationWindow::builder().application(app).title("DayOS").default_width(900).default_height(640).build();
    window.set_size_request(680,480); // Do not set a titlebar or cursor: GTK/compositor owns both.
    let prefs=Preferences::load();let root=vbox(0);root.add_css_class("dayos");theme::apply(&root,&prefs);window.set_child(Some(&root));
    let menu=hbox(2);menu.add_css_class("menu-strip");let (file,file_items)=menu_button("File",&["New sample record","Refresh workspace","Quit"]);let (view,view_items)=menu_button("View",&["Today","Appearance settings"]);let (help,help_items)=menu_button("Help",&["About DayOS","Recovery information"]);menu.append(&file);menu.append(&view);menu.append(&help);root.append(&menu);
    let toolbar=hbox(4);toolbar.add_css_class("toolbar");let back=button("Back","back");let forward=button("Forward","forward");let new=button("New","new");let refresh=button("Refresh","recovery");let appearance=button("Settings","settings");for b in [&back,&forward,&new,&refresh,&appearance]{toolbar.append(b);}let path=styled("DayOS / Today","muted");path.set_hexpand(true);toolbar.append(&path);root.append(&toolbar);
    let filters=hbox(5);filters.add_css_class("toolbar");filters.append(&label("Profile:"));let profile=choose(PROFILES,PROFILES[0]);filters.append(&profile);let search=gtk::SearchEntry::new();search.set_placeholder_text(Some("Search this section…"));search.set_hexpand(true);filters.append(&search);let toggle=button("Light / Dark","sun");filters.append(&toggle);root.append(&filters);
    let workspace=hbox(0);workspace.set_vexpand(true);root.append(&workspace);
    let side=vbox(6);side.add_css_class("sidebar");let brand=hbox(7);brand.append(&icon("sun",24));let brand_title=styled("DayOS","group-header");brand.append(&brand_title);side.append(&brand);
    let mut nav=Vec::new();for (title,indices) in [("Planner",0..7),("Workspace",7..11)]{let group=vbox(1);group.add_css_class("sidebar-card");group.append(&styled(title,"group-header"));for i in indices{let b=button(SECTIONS[i].0,SECTIONS[i].1);b.add_css_class("nav-button");b.set_halign(gtk::Align::Fill);group.append(&b);nav.push(b);}side.append(&group);}
    let side_scroll=gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).vscrollbar_policy(gtk::PolicyType::Automatic).child(&side).build();workspace.append(&side_scroll);
    let page=vbox(7);page.add_css_class("content");page.set_hexpand(true);let scroll=gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).vscrollbar_policy(gtk::PolicyType::Automatic).hexpand(true).vexpand(true).child(&page).build();workspace.append(&scroll);
    let footer=hbox(10);footer.add_css_class("statusbar");footer.append(&icon("info",16));let status=label("");status.set_hexpand(true);status.set_ellipsize(gtk::pango::EllipsizeMode::End);footer.append(&status);let mode_status=label("");footer.append(&mode_status);root.append(&footer);
    let state=State{snapshot:model::demo(&today()),demo:true,loading:false,prefs,section:0,back:vec![],forward:vec![],profile:PROFILES[0].into(),query:String::new(),selected_date:today(),endpoint:String::new(),token:String::new(),status:"Ready".into(),next_id:0};
    let ui=Rc::new(Ui{window:window.clone(),root,page,status,mode_status,path,nav,back,forward,new,refresh,search,state:RefCell::new(state)});
    for (i,b) in ui.nav.iter().enumerate(){let u=ui.clone();b.connect_clicked(move |_|u.navigate(i));}
    let u=ui.clone();ui.back.connect_clicked(move |_|u.step(true));let u=ui.clone();ui.forward.connect_clicked(move |_|u.step(false));let u=ui.clone();ui.new.connect_clicked(move |_|u.editor(None));let u=ui.clone();ui.refresh.connect_clicked(move |_|u.refresh());let u=ui.clone();appearance.connect_clicked(move |_|u.navigate(10));
    let u=ui.clone();profile.connect_selected_notify(move|d|{u.state.borrow_mut().profile=PROFILES[d.selected() as usize].into();u.render();});let u=ui.clone();ui.search.connect_search_changed(move|e|{let changed={let mut s=u.state.borrow_mut();let q=e.text().to_string();if [7,8,10].contains(&s.section)||s.query==q{false}else{s.query=q;true}};if changed{u.render();}});
    let u=ui.clone();toggle.connect_clicked(move |_|{u.preference(|p|{let dark=p.mode=="Dark"||(p.mode=="System"&&theme::desktop_dark());if p.accent=="Desktop theme"{p.accent="Luna blue".into();}p.mode=if dark{"Light"}else{"Dark"}.into();});if u.state.borrow().section==10{u.render();}});
    let u=ui.clone();file_items[0].connect_clicked(move |_|u.editor(None));let u=ui.clone();file_items[1].connect_clicked(move |_|u.refresh());let w=window.clone();file_items[2].connect_clicked(move |_|w.close());
    let u=ui.clone();view_items[0].connect_clicked(move |_|u.navigate(0));let u=ui.clone();view_items[1].connect_clicked(move |_|u.navigate(10));let u=ui.clone();help_items[0].connect_clicked(move |_|u.navigate(10));let u=ui.clone();help_items[1].connect_clicked(move |_|u.navigate(8));
    // Poll only local desktop appearance; never poll the network automatically.
    let weak=Rc::downgrade(&ui);glib::timeout_add_local(Duration::from_secs(2),move||{if let Some(u)=weak.upgrade(){let s=u.state.borrow();if s.prefs.mode=="System"{theme::apply(&u.root,&s.prefs);}glib::ControlFlow::Continue}else{glib::ControlFlow::Break}});
    ui.render();window.present();
}
fn main() { let app=gtk::Application::builder().application_id("io.github.dayos.Linux").build();app.connect_activate(|app|{if let Some(w)=app.active_window(){w.present();}else{build(app);}});app.run(); }
