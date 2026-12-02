mod import;
use crate::audio::{sample::Sample, Audio};
use include_dir::{include_dir, Dir};
use serde::{Deserialize, Serialize};
use std::{
    collections::{BTreeMap, HashMap},
    fs,
    io::Cursor,
    path::{Path, PathBuf},
    sync::Mutex,
};

static BUNDLED: Dir = include_dir!("$CARGO_MANIFEST_DIR/../packs");
pub const GROUPS: [&str; 6] = [
    "regular",
    "space",
    "enter",
    "backspace",
    "modifier",
    "function",
];
type Result<T> = std::result::Result<T, Box<dyn std::error::Error + Send + Sync>>;

#[derive(Clone, Deserialize, Serialize)]
pub struct Manifest {
    pub id: String,
    pub name: String,
    pub author: String,
    pub license: String,
    #[serde(default)]
    pub source: String,
    /// Клавиатура и вариант записи: интерфейс собирает их в одну строку с подвыбором.
    #[serde(default)]
    pub family: String,
    #[serde(default)]
    pub variant: String,
    pub keys: BTreeMap<String, Vec<String>>,
}
pub struct Bank {
    pub samples: Vec<Sample>,
    mapping: [Vec<usize>; 12],
}
impl Bank {
    pub fn pick(&self, group: usize, rng: &mut u32) -> Option<usize> {
        let options = self.mapping.get(group)?;
        if options.is_empty() {
            return None;
        }
        *rng ^= *rng << 13;
        *rng ^= *rng >> 17;
        *rng ^= *rng << 5;
        Some(options[*rng as usize % options.len()])
    }
}
enum Source {
    Built(&'static Dir<'static>),
    Local(PathBuf),
}
impl Source {
    fn read(&self, name: &str) -> Result<Vec<u8>> {
        let path = Path::new(name);
        if path
            .components()
            .any(|c| !matches!(c, std::path::Component::Normal(_)))
            || name.contains(['\\', ':'])
        {
            return Err("Invalid sample path".into());
        }
        match self {
            Self::Built(d) => Ok(d
                .get_file(d.path().join(path))
                .ok_or("Missing bundled resource")?
                .contents()
                .to_vec()),
            Self::Local(dir) => {
                let root = dir.canonicalize()?;
                let file = root.join(path).canonicalize()?;
                if !file.starts_with(&root)
                    || !file.is_file()
                    || file.metadata()?.len() > 32 * 1024 * 1024
                {
                    return Err("Invalid or oversized pack resource".into());
                }
                Ok(fs::read(file)?)
            }
        }
    }
    fn manifest(&self) -> Result<Manifest> {
        Ok(serde_json::from_slice(&self.read("manifest.json")?)?)
    }
    fn load(&self) -> Result<Bank> {
        let m = self.manifest()?;
        if m.keys.get("down.regular").is_none_or(Vec::is_empty) {
            return Err("Pack needs down.regular samples".into());
        }
        let mut samples = Vec::new();
        let mut seen = HashMap::new();
        let mut frames = 0usize;
        let mut mapping: [Vec<usize>; 12] = Default::default();
        for (i, list) in mapping.iter_mut().enumerate() {
            let direction = if i < 6 { "down" } else { "up" };
            let category = format!("{direction}.{}", GROUPS[i % 6]);
            let fallback = format!("{direction}.regular");
            if let Some(paths) = m.keys.get(&category).or_else(|| m.keys.get(&fallback)) {
                // Записи на каждую клавишу: 100 сэмплов по ~130 мс — это ~13 с звука,
                // лимит по декодированным кадрам ниже всё равно сработает раньше.
                if paths.len() > 160 {
                    return Err("Too many variations".into());
                }
                for path in paths {
                    let index = match seen.get(path) {
                        Some(&i) => i,
                        None => {
                            let s = Sample::wav(Cursor::new(self.read(path)?))?;
                            frames += s.mono.len();
                            if frames > 4_000_000 {
                                return Err("Decoded pack exceeds 16 MB".into());
                            }
                            let i = samples.len();
                            samples.push(s);
                            seen.insert(path.clone(), i);
                            i
                        }
                    };
                    list.push(index);
                }
            }
        }
        Ok(Bank { samples, mapping })
    }
}
pub struct Catalog {
    root: PathBuf,
    selected: Mutex<String>,
}
impl Catalog {
    pub fn new(root: PathBuf) -> Self {
        Self {
            root,
            selected: Mutex::new(String::new()),
        }
    }
    fn source(&self, id: &str) -> Result<Source> {
        if id.is_empty()
            || id.len() > 100
            || !id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
        {
            return Err("Invalid pack ID".into());
        }
        if let Some(d) = BUNDLED.get_dir(id) {
            Ok(Source::Built(d))
        } else {
            Ok(Source::Local(self.root.join(id)))
        }
    }
    pub fn load(&self, id: &str) -> Result<Bank> {
        self.source(id)?.load()
    }
    pub fn restore(&self, id: &str) {
        *self.selected.lock().unwrap() = id.to_owned();
    }
    pub fn selected(&self) -> String {
        self.selected.lock().unwrap().clone()
    }
    /// Первый доступный пак: набор меняется между версиями, хардкод тут не живёт.
    pub fn first_id(&self) -> Option<String> {
        let list = self.list();
        let preferred = list
            .iter()
            .find(|item| item.family == "Rainy 75" && item.variant == "Recorded")
            .or_else(|| list.iter().find(|item| item.family == "Rainy 75"))
            .or_else(|| list.first());
        preferred.map(|item| item.id.clone())
    }

    fn list(&self) -> Vec<Manifest> {
        let mut list: Vec<_> = BUNDLED
            .dirs()
            .filter_map(|d| Source::Built(d).manifest().ok())
            .collect();
        if let Ok(files) = fs::read_dir(&self.root) {
            for entry in files.flatten() {
                if entry.file_name().to_string_lossy().starts_with('.') {
                    continue;
                }
                if let Ok(m) = Source::Local(entry.path()).manifest() {
                    list.push(m);
                }
            }
        }
        // Клавиатура пользователя первой, варианты — в привычном порядке.
        fn family_rank(family: &str) -> u8 {
            if family == "Rainy 75" { 0 } else { 1 }
        }
        fn variant_rank(variant: &str) -> u8 {
            match variant {
                "Creamy" => 0,
                "Clacky" => 1,
                "Thocky" => 2,
                "Recorded" => 3,
                _ => 9,
            }
        }
        list.sort_by(|a, b| {
            family_rank(&a.family)
                .cmp(&family_rank(&b.family))
                .then_with(|| a.family.cmp(&b.family))
                .then_with(|| variant_rank(&a.variant).cmp(&variant_rank(&b.variant)))
                .then_with(|| a.name.cmp(&b.name))
        });
        list
    }
    pub fn select(&self, id: String, audio: &Audio) -> std::result::Result<(), String> {
        let mut current = self.selected.lock().unwrap();
        let bank = self.load(&id).map_err(|e| e.to_string())?;
        audio.replace(bank)?;
        *current = id;
        Ok(())
    }
}
#[tauri::command]
pub fn get_packs(state: tauri::State<Catalog>) -> (String, Vec<Manifest>) {
    (state.selected(), state.list())
}

#[tauri::command]
pub async fn import_pack(
    state: tauri::State<'_, Catalog>,
    folder: bool,
) -> std::result::Result<Option<String>, String> {
    let dialog = rfd::AsyncFileDialog::new().set_title("Import a sound pack");
    let file = if folder {
        dialog.pick_folder().await
    } else {
        dialog.add_filter("ZIP archive", &["zip"]).pick_file().await
    };
    let Some(file) = file else {
        return Ok(None);
    };
    let path = file.path().to_owned();
    let root = state.root.clone();
    tauri::async_runtime::spawn_blocking(move || {
        import::install(&path, &root)
            .map(Some)
            .map_err(|e| e.to_string())
    })
    .await
    .map_err(|e| e.to_string())?
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn every_bundled_pack_plays() {
        let temp = tempfile::tempdir().unwrap();
        let c = Catalog::new(temp.path().into());
        assert!(c.list().len() >= 8);
        for m in c.list() {
            let b = c.load(&m.id).unwrap();
            assert!(b.pick(0, &mut 123).is_some());
            assert!(!b.samples.is_empty());
        }
    }
}
