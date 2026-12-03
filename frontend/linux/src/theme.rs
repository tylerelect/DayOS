use gtk::{gdk, prelude::*};
use serde::{Deserialize, Serialize};
use std::{fs, path::PathBuf};

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
pub struct Preferences { pub mode: String, pub accent: String, pub compact: bool }
impl Default for Preferences { fn default() -> Self { Self { mode: "Light".into(), accent: "Luna blue".into(), compact: true } } }
fn path() -> PathBuf { gtk::glib::user_config_dir().join("dayos-linux").join("appearance.json") }
impl Preferences {
    pub fn load() -> Self {
        let mut p: Self = fs::read(path()).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        if !["Light", "Dark", "System"].contains(&p.mode.as_str()) { p.mode = "Light".into(); }
        if !["Luna blue", "Olive green", "Silver", "Desktop theme"].contains(&p.accent.as_str()) { p.accent = "Luna blue".into(); }
        p
    }
    pub fn save(&self) -> Result<(), String> {
        let dest = path(); let parent = dest.parent().ok_or("No config directory")?;
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        let temp = dest.with_extension("tmp");
        fs::write(&temp, serde_json::to_vec_pretty(self).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        fs::rename(temp, dest).map_err(|e| e.to_string())
    }
}
pub fn install() {
    let provider = gtk::CssProvider::new(); provider.load_from_data(include_str!("../assets/luna.css"));
    if let Some(display) = gdk::Display::default() { gtk::style_context_add_provider_for_display(&display, &provider, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION); }
}
pub fn desktop_dark() -> bool {
    // GNOME preference (Ubuntu), with GTK fallback on other desktops.
    if let Some(schema) = gtk::gio::SettingsSchemaSource::default().and_then(|s| s.lookup("org.gnome.desktop.interface", true)) {
        if schema.has_key("color-scheme") {
            let settings = gtk::gio::Settings::new_full(&schema, None::<&gtk::gio::SettingsBackend>, None);
            if settings.string("color-scheme").as_str() == "prefer-dark" { return true; }
            if settings.string("color-scheme").as_str() == "prefer-light" { return false; }
        }
    }
    gtk::Settings::default().map(|s| s.is_gtk_application_prefer_dark_theme()).unwrap_or(false)
}
pub fn apply(root: &gtk::Box, prefs: &Preferences) {
    for c in ["light", "dark", "blue", "olive", "silver", "desktop", "compact"] { root.remove_css_class(c); }
    root.add_css_class("dayos");
    if prefs.accent == "Desktop theme" {
        root.add_css_class("desktop");
        if prefs.compact { root.add_css_class("compact"); }
        return;
    }
    root.add_css_class(if prefs.mode == "Dark" || (prefs.mode == "System" && desktop_dark()) { "dark" } else { "light" });
    root.add_css_class(match prefs.accent.as_str() { "Olive green" => "olive", "Silver" => "silver", "Desktop theme" => "desktop", _ => "blue" });
    if prefs.compact { root.add_css_class("compact"); }
}
