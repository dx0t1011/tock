use crate::{
    audio::Audio,
    controls::{Controls, Levels},
    packs::Catalog,
    silent::{Rules, Silence},
};
use serde::{Deserialize, Serialize};
use std::{
    fs,
    io::{self, Write},
    path::PathBuf,
    sync::Mutex,
};
use tauri::Manager;

#[derive(Clone, Deserialize, Serialize)]
#[serde(default)]
pub struct Settings {
    version: u32,
    pub pack: String,
    pub levels: Levels,
    pub silence: Rules,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            version: 1,
            pack: "studio".into(),
            levels: Levels::default(),
            silence: Rules::default(),
        }
    }
}
impl Settings {
    fn parse(bytes: &[u8]) -> Result<Self, String> {
        let mut v: serde_json::Value = serde_json::from_slice(bytes).map_err(|e| e.to_string())?;
        let obj = v.as_object_mut().ok_or("Settings must be an object")?;
        if obj.get("version").is_none_or(|v| v.as_u64() == Some(0)) {
            // The unversioned schema stored the master volume at the top level.
            if let Some(volume) = obj.remove("volume") {
                let levels = obj.entry("levels").or_insert_with(|| serde_json::json!({}));
                levels
                    .as_object_mut()
                    .ok_or("Invalid levels")?
                    .entry("volume")
                    .or_insert(volume);
            }
            obj.insert("version".into(), 1.into());
        }
        let s: Settings = serde_json::from_value(v).map_err(|e| e.to_string())?;
        s.validate()?;
        Ok(s)
    }
    fn validate(&self) -> Result<(), String> {
        if self.version != 1 {
            return Err(format!("Unsupported settings version {}", self.version));
        }
        if !self.levels.valid()
            || self.silence.apps.len() > 128
            || self.silence.apps.iter().any(|a| a.len() > 255)
        {
            return Err("Invalid settings values".into());
        }
        Ok(())
    }
}
pub struct Store {
    path: PathBuf,
    settings: Mutex<Settings>,
}
impl Store {
    pub fn open(path: PathBuf) -> Result<(Self, Settings), String> {
        let settings = match fs::read(&path) {
            Ok(bytes) => Settings::parse(&bytes)?,
            Err(e) if e.kind() == io::ErrorKind::NotFound => Settings::default(),
            Err(e) => return Err(e.to_string()),
        };
        Ok((
            Self {
                path,
                settings: Mutex::new(settings.clone()),
            },
            settings,
        ))
    }
    fn stage(&self, s: &Settings) -> Result<tempfile::NamedTempFile, String> {
        let root = self.path.parent().ok_or("Missing settings directory")?;
        fs::create_dir_all(root).map_err(|e| e.to_string())?;
        let mut tmp = tempfile::NamedTempFile::new_in(root).map_err(|e| e.to_string())?;
        serde_json::to_writer_pretty(&mut tmp, s).map_err(|e| e.to_string())?;
        tmp.flush()
            .and_then(|_| tmp.as_file().sync_all())
            .map_err(|e| e.to_string())?;
        Ok(tmp)
    }
    pub fn recovered(&self, s: &Settings) {
        *self.settings.lock().unwrap() = s.clone();
    }
}
fn edit(app: &tauri::AppHandle, change: impl FnOnce(&mut Settings)) -> Result<(), String> {
    let store = app.state::<Store>();
    let mut saved = store.settings.lock().unwrap();
    let mut next = saved.clone();
    change(&mut next);
    next.validate()?;
    let tmp = store.stage(&next)?;
    let audio = app.state::<Audio>();
    let catalog = app.state::<Catalog>();
    let pack_changed = next.pack != saved.pack;
    let device_changed = next.levels.device != saved.levels.device;
    if device_changed {
        audio.device(next.levels.device.clone())?;
    }
    if pack_changed {
        if let Err(e) = catalog.select(next.pack.clone(), &audio) {
            if device_changed {
                let _ = audio.device(saved.levels.device.clone());
            }
            return Err(e);
        }
    }
    if let Err(e) = tmp.persist(&store.path) {
        if pack_changed {
            let _ = catalog.select(saved.pack.clone(), &audio);
        }
        if device_changed {
            let _ = audio.device(saved.levels.device.clone());
        }
        return Err(e.to_string());
    }
    *app.state::<Controls>().0.write().unwrap() = next.levels.clone();
    *app.state::<Silence>().0.write().unwrap() = next.silence.clone();
    *saved = next;
    Ok(())
}
#[tauri::command]
pub async fn set_levels(app: tauri::AppHandle, mut levels: Levels) -> Result<(), String> {
    edit(&app, |s| {
        levels.device = s.levels.device.clone();
        s.levels = levels;
    })
}
#[tauri::command]
pub async fn set_silence(app: tauri::AppHandle, mut rules: Rules) -> Result<(), String> {
    rules.apps = rules
        .apps
        .into_iter()
        .map(|s| s.trim().to_owned())
        .filter(|s| !s.is_empty())
        .collect();
    edit(&app, |s| s.silence = rules)
}
#[tauri::command]
pub async fn set_pack(app: tauri::AppHandle, id: String) -> Result<(), String> {
    edit(&app, |s| s.pack = id)
}
#[tauri::command]
pub async fn set_output(app: tauri::AppHandle, name: Option<String>) -> Result<(), String> {
    edit(&app, |s| s.levels.device = name)
}
#[tauri::command]
pub async fn reset_settings(app: tauri::AppHandle) -> Result<(), String> {
    edit(&app, |s| *s = Settings::default())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn migrate_flat_volume_and_keep_pack() {
        let s = Settings::parse(br#"{"pack":"cream","volume":0.18}"#).unwrap();
        assert_eq!(s.version, 1);
        assert_eq!(s.pack, "cream");
        assert_eq!(s.levels.volume, 0.18);
        assert!(s.silence.enabled);
    }
    #[test]
    fn future_and_invalid_values_rejected() {
        assert!(Settings::parse(br#"{"version":2}"#).is_err());
        assert!(Settings::parse(br#"{"levels":{"volume":1.2}}"#).is_err());
    }
    #[test]
    fn settings_survive_reopen() {
        let d = tempfile::tempdir().unwrap();
        let path = d.path().join("Tock/settings.json");
        let (store, mut s) = Store::open(path.clone()).unwrap();
        s.pack = "felt".into();
        s.silence.enabled = false;
        store.stage(&s).unwrap().persist(&path).unwrap();
        let (_, s) = Store::open(path).unwrap();
        assert_eq!(s.pack, "felt");
        assert!(!s.silence.enabled);
    }
}
