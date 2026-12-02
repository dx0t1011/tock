use super::*;
use std::io::{Read, Write};
use symphonia::core::{
    audio::SampleBuffer, codecs::DecoderOptions, errors::Error as DecodeError,
    formats::FormatOptions, io::MediaSourceStream, meta::MetadataOptions, probe::Hint,
};

fn decode(data: Vec<u8>) -> Result<Sample> {
    let stream = MediaSourceStream::new(Box::new(Cursor::new(data)), Default::default());
    let mut format = symphonia::default::get_probe()
        .format(
            &Hint::new(),
            stream,
            &FormatOptions::default(),
            &MetadataOptions::default(),
        )?
        .format;
    let track = format.default_track().ok_or("No audio track")?;
    let id = track.id;
    let mut decoder =
        symphonia::default::get_codecs().make(&track.codec_params, &DecoderOptions::default())?;
    let mut mono = Vec::new();
    let mut rate = 0;
    loop {
        let p = match format.next_packet() {
            Ok(p) => p,
            Err(DecodeError::IoError(e)) if e.kind() == std::io::ErrorKind::UnexpectedEof => break,
            Err(e) => return Err(e.into()),
        };
        if p.track_id() != id {
            continue;
        }
        let audio = decoder.decode(&p)?;
        let spec = *audio.spec();
        rate = spec.rate;
        if !(8000..=192000).contains(&rate) || spec.channels.count() == 0 {
            return Err("Invalid audio format".into());
        }
        let mut floats = SampleBuffer::<f32>::new(audio.capacity() as u64, spec);
        floats.copy_interleaved_ref(audio);
        for f in floats.samples().chunks_exact(spec.channels.count()) {
            mono.push(f.iter().sum::<f32>() / f.len() as f32);
        }
        if mono.len() > 8_000_000 {
            return Err("Audio sprite too long".into());
        }
    }
    if mono.is_empty() {
        return Err("Empty recording".into());
    }
    Ok(Sample { mono, rate })
}

fn extract(path: &Path, dir: &Path) -> Result<()> {
    let mut zip = zip::ZipArchive::new(fs::File::open(path)?)?;
    if zip.len() > 2048 {
        return Err("Too many archive entries".into());
    }
    let mut left = 64 * 1024 * 1024u64;
    for i in 0..zip.len() {
        let mut entry = zip.by_index(i)?;
        let name = entry.enclosed_name().ok_or("Invalid ZIP path")?;
        if name.to_string_lossy().contains(['\\', ':']) || entry.is_symlink() {
            return Err("Invalid ZIP entry".into());
        }
        let dest = dir.join(name);
        if entry.is_dir() {
            fs::create_dir_all(dest)?;
            continue;
        }
        if entry.size() > left {
            return Err("Archive exceeds 64 MB".into());
        }
        fs::create_dir_all(dest.parent().ok_or("Invalid path")?)?;
        let mut output = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(dest)?;
        let n = std::io::copy(&mut (&mut entry).take(left + 1), &mut output)?;
        left = left.checked_sub(n).ok_or("Archive exceeds 64 MB")?;
    }
    Ok(())
}

fn locate(root: &Path) -> Result<PathBuf> {
    let has = |p: &Path| p.join("manifest.json").is_file() || p.join("config.json").is_file();
    if has(root) {
        return Ok(root.into());
    }
    let dirs: Vec<_> = fs::read_dir(root)?
        .flatten()
        .filter(|e| e.file_type().is_ok_and(|t| t.is_dir()))
        .map(|e| e.path())
        .filter(|p| has(p))
        .collect();
    if dirs.len() == 1 {
        Ok(dirs[0].clone())
    } else {
        Err("Select one pack containing manifest.json or config.json".into())
    }
}

fn convert(source: &Source, stage: &Path) -> Result<Manifest> {
    let v: serde_json::Value = serde_json::from_slice(&source.read("config.json")?)?;
    let defs = v["defines"]
        .as_object()
        .ok_or("Mechvibes pack needs defines")?;
    let mut m = Manifest {
        id: String::new(),
        name: v["name"].as_str().unwrap_or("Imported pack").to_owned(),
        author: "User import".into(),
        license: "See original pack".into(),
        source: String::new(),
        family: String::new(),
        variant: String::new(),
        keys: BTreeMap::new(),
    };
    let sprite = v["sound"]
        .as_str()
        .filter(|s| !s.is_empty() && defs.values().any(|entry| entry.is_array()))
        .map(|file| source.read(file).and_then(decode))
        .transpose()?;
    fs::create_dir(stage.join("down"))?;
    let mut count = 0;
    for (code, value) in defs {
        let group = match code.as_str() {
            "57" => "space",
            "28" => "enter",
            "14" => "backspace",
            "29" | "42" | "54" | "56" => "modifier",
            _ => "regular",
        };
        let paths = m.keys.entry(format!("down.{group}")).or_default();
        if paths.len() >= 4 || value.is_null() {
            continue;
        }
        let sample = if let Some(file) = value.as_str() {
            decode(source.read(file)?)?
        } else {
            let range = value.as_array().ok_or("Invalid sprite range")?;
            let s = sprite.as_ref().ok_or("Missing audio sprite")?;
            let frame = |i: usize| -> Result<usize> {
                let ms = range
                    .get(i)
                    .and_then(|v| v.as_f64())
                    .filter(|v| v.is_finite() && *v >= 0.)
                    .ok_or("Invalid sprite time")?;
                Ok((ms * s.rate as f64 / 1000.).round() as usize)
            };
            let start = frame(0)?;
            let end = start
                .checked_add(frame(1)?)
                .ok_or("Invalid sprite length")?;
            Sample {
                rate: s.rate,
                mono: s
                    .mono
                    .get(start..end)
                    .ok_or("Slice beyond audio sprite")?
                    .to_vec(),
            }
        };
        if sample.mono.is_empty() || sample.mono.len() > sample.rate as usize * 10 {
            return Err("Invalid key duration".into());
        }
        let name = format!("down/{count}.wav");
        count += 1;
        let mut w = hound::WavWriter::create(
            stage.join(&name),
            hound::WavSpec {
                channels: 1,
                sample_rate: sample.rate,
                bits_per_sample: 16,
                sample_format: hound::SampleFormat::Int,
            },
        )?;
        for f in sample.mono {
            w.write_sample((f.clamp(-1., 1.) * 32767.) as i16)?;
        }
        w.finalize()?;
        paths.push(name);
    }
    Ok(m)
}

pub(super) fn install(path: &Path, root: &Path) -> Result<String> {
    fs::create_dir_all(root)?;
    let extracted = tempfile::tempdir()?;
    let folder = if path.is_dir() {
        path
    } else {
        extract(path, extracted.path())?;
        extracted.path()
    };
    let source = Source::Local(locate(folder)?);
    let stage = tempfile::Builder::new()
        .prefix(".import-")
        .tempdir_in(root)?;
    let mut m = if let Source::Local(ref dir) = source {
        if dir.join("manifest.json").is_file() {
            let m = source.manifest()?;
            source.load()?;
            let files: std::collections::BTreeSet<_> = m.keys.values().flatten().collect();
            let mut size = 0;
            for name in files {
                let bytes = source.read(name)?;
                size += bytes.len();
                if size > 32 * 1024 * 1024 {
                    return Err("Pack exceeds 32 MB".into());
                }
                let dest = stage.path().join(name);
                fs::create_dir_all(dest.parent().unwrap())?;
                fs::write(dest, bytes)?;
            }
            m
        } else {
            convert(&source, stage.path())?
        }
    } else {
        unreachable!()
    };
    let id = format!(
        "user-{}",
        stage
            .path()
            .file_name()
            .unwrap()
            .to_string_lossy()
            .trim_start_matches(".import-")
    );
    m.id = id.clone();
    fs::File::create(stage.path().join("manifest.json"))?
        .write_all(&serde_json::to_vec_pretty(&m)?)?;
    Source::Local(stage.path().into()).load()?;
    fs::rename(stage.path(), root.join(&id))?;
    Ok(id)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mechvibes_folder_and_nested_zip() {
        let input = tempfile::tempdir().unwrap();
        let out = tempfile::tempdir().unwrap();
        let config =
            br#"{"name":"fixture","sound":"click.wav","defines":{"30":[0,15],"57":[2,10]}}"#;
        let wav = include_bytes!("../audio/click.wav");
        fs::write(input.path().join("config.json"), config).unwrap();
        fs::write(input.path().join("click.wav"), wav).unwrap();
        let id = install(input.path(), out.path()).unwrap();
        assert!(out.path().join(id).join("down/0.wav").exists());
        let zip_path = input.path().join("source.zip");
        let mut zip = zip::ZipWriter::new(fs::File::create(&zip_path).unwrap());
        for (name, data) in [
            ("pack/config.json", config.as_slice()),
            ("pack/click.wav", wav.as_slice()),
        ] {
            zip.start_file(name, zip::write::SimpleFileOptions::default())
                .unwrap();
            zip.write_all(data).unwrap();
        }
        zip.finish().unwrap();
        assert!(install(&zip_path, out.path()).is_ok());
    }
    #[test]
    fn rejects_external_paths() {
        let t = tempfile::tempdir().unwrap();
        assert!(Source::Local(t.path().into()).read("../secret").is_err());
    }
}
