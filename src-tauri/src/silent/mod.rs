use serde::{Deserialize, Serialize};
use std::sync::{Arc, RwLock};

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
pub struct Rules {
    pub enabled: bool,
    pub apps: Vec<String>,
}
impl Default for Rules {
    fn default() -> Self {
        Self {
            enabled: true,
            apps: [
                "us.zoom.xos",
                "com.microsoft.teams",
                "com.microsoft.teams2",
                "com.apple.FaceTime",
                "zoom.exe",
                "ms-teams.exe",
                "teams.exe",
            ]
            .map(str::to_owned)
            .into(),
        }
    }
}
impl Rules {
    fn mutes(&self, protected: bool, app: &str) -> bool {
        self.enabled && (protected || self.apps.iter().any(|id| id.eq_ignore_ascii_case(app)))
    }
}
#[derive(Clone, Default)]
pub struct Silence(pub Arc<RwLock<Rules>>);
extern "C" {
    fn tock_context(app: *mut u8, len: usize) -> bool;
}
impl Silence {
    pub fn active(&self) -> bool {
        let rules = self.0.read().unwrap();
        if !rules.enabled {
            return false;
        }
        let mut name = [0u8; 1024];
        let protected = unsafe { tock_context(name.as_mut_ptr(), name.len()) };
        let end = name.iter().position(|&b| b == 0).unwrap_or(name.len());
        rules.mutes(protected, std::str::from_utf8(&name[..end]).unwrap_or(""))
    }
}
#[tauri::command]
pub fn get_silence(state: tauri::State<Silence>) -> Rules {
    state.0.read().unwrap().clone()
}
#[tauri::command]
pub fn set_silence(state: tauri::State<Silence>, mut rules: Rules) -> Result<(), String> {
    rules.apps = rules
        .apps
        .iter()
        .map(|s| s.trim().to_owned())
        .filter(|s| !s.is_empty())
        .collect();
    if rules.apps.len() > 128 || rules.apps.iter().any(|s| s.len() > 255) {
        return Err("Use up to 128 application IDs of at most 255 bytes".into());
    }
    *state.0.write().unwrap() = rules;
    Ok(())
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn protected_apps_and_master_switch() {
        let mut rules = Rules::default();
        assert!(rules.mutes(true, ""));
        assert!(rules.mutes(false, "ZOOM.EXE"));
        assert!(!rules.mutes(false, "notzoom.exe"));
        rules.apps.clear();
        assert!(!rules.mutes(false, "Zoom.exe"));
        rules.enabled = false;
        assert!(!rules.mutes(true, ""));
    }
}
