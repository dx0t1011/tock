use crate::input::{Key, Stroke};
use serde::{Deserialize, Serialize};
use std::sync::{Arc, RwLock};

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(default)]
pub struct Levels {
    pub volume: f32,
    pub modifiers: f32,
    pub keys: [bool; 6],
    pub releases: bool,
    pub device: Option<String>,
}
impl Default for Levels {
    fn default() -> Self {
        Self {
            volume: 0.45,
            modifiers: 0.65,
            keys: [true; 6],
            releases: true,
            device: None,
        }
    }
}
impl Levels {
    pub fn gain(&self, stroke: Stroke) -> Option<f32> {
        if !self.keys[stroke.key as usize] || !stroke.down && !self.releases {
            return None;
        }
        Some(
            self.volume
                * if stroke.key == Key::Modifier {
                    self.modifiers
                } else {
                    1.
                }
                * if stroke.down { 1. } else { 0.6 },
        )
    }
    pub fn valid(&self) -> bool {
        (0.0..=1.0).contains(&self.volume) && (0.0..=1.0).contains(&self.modifiers)
    }
}
#[derive(Clone, Default)]
pub struct Controls(pub Arc<RwLock<Levels>>);
#[tauri::command]
pub fn get_levels(state: tauri::State<Controls>) -> Levels {
    state.0.read().unwrap().clone()
}
#[tauri::command]
pub fn set_levels(state: tauri::State<Controls>, levels: Levels) -> Result<(), String> {
    if !levels.valid() {
        return Err("Volume must be between 0 and 1".into());
    }
    *state.0.write().unwrap() = levels;
    Ok(())
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn filters_and_volumes_affect_playback() {
        let mut l = Levels::default();
        let hit = Stroke {
            key: Key::Modifier,
            down: true,
        };
        assert_eq!(l.gain(hit), Some(l.volume * l.modifiers));
        l.keys[Key::Modifier as usize] = false;
        assert_eq!(l.gain(hit), None);
        l.releases = false;
        assert_eq!(
            l.gain(Stroke {
                key: Key::Space,
                down: false
            }),
            None
        );
    }
}
