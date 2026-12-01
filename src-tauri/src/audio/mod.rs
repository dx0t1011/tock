use crate::packs::Bank;
#[cfg(test)]
use std::io::Cursor;
mod mixer;
pub mod sample;
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use crossbeam_queue::ArrayQueue;
use mixer::{Hit, Mixer};
use sample::Sample;
use std::sync::atomic::{AtomicBool, Ordering};
use std::{
    sync::{
        mpsc::{self, RecvTimeoutError, SyncSender},
        Arc,
    },
    time::Duration,
};

const IDLE: Duration = Duration::from_secs(12);

enum Request {
    Play(Hit),
    Pack(Box<Bank>, mpsc::Sender<Result<(), String>>),
    SetDevice(Option<String>, mpsc::Sender<Result<(), String>>),
}

#[derive(Clone)]
pub struct Audio(SyncSender<Request>, Arc<AtomicBool>);

impl Audio {
    pub fn start(mut bank: Bank) -> Self {
        let (tx, rx) = mpsc::sync_channel(256);
        let muted = Arc::new(AtomicBool::new(false));
        let gate = muted.clone();
        std::thread::Builder::new()
            .name("tock-output".into())
            .spawn(move || {
                let mut rng = 0x5badf00du32;
                let mut device = None;
                let mut output = Output::open(&bank.samples, None, &gate).ok();
                let mut playing = false;
                loop {
                    let event = if playing {
                        rx.recv_timeout(IDLE)
                    } else {
                        rx.recv().map_err(|_| RecvTimeoutError::Disconnected)
                    };
                    match event {
                        Ok(Request::Play(mut hit)) => {
                            let Some(index) = bank.pick(hit.sample, &mut rng) else {
                                continue;
                            };
                            hit.sample = index;
                            if output.as_ref().is_some_and(|o| {
                                o.failed.load(std::sync::atomic::Ordering::Relaxed)
                            }) {
                                output = None;
                                playing = false;
                            }
                            if output.is_none() {
                                output = Output::open(&bank.samples, device.as_deref(), &gate).ok();
                            }
                            if let Some(o) = &output {
                                let _ = o.queue.push(hit);
                                if !playing {
                                    playing = o.stream.play().is_ok();
                                    if !playing {
                                        output = None;
                                    }
                                }
                            }
                        }
                        Ok(Request::Pack(next, reply)) => {
                            let result = Output::open(&next.samples, device.as_deref(), &gate);
                            match result {
                                Ok(o) => {
                                    output = Some(o);
                                    bank = *next;
                                    playing = false;
                                    let _ = reply.send(Ok(()));
                                }
                                Err(_) if output.is_none() => {
                                    bank = *next;
                                    let _ = reply.send(Ok(()));
                                }
                                Err(e) => {
                                    let _ = reply.send(Err(e));
                                }
                            }
                        }
                        Ok(Request::SetDevice(name, reply)) => {
                            let result =
                                Output::open(&bank.samples, name.as_deref(), &gate).map(|next| {
                                    output = Some(next);
                                    device = name;
                                    playing = false;
                                });
                            let _ = reply.send(result);
                        }
                        Err(RecvTimeoutError::Timeout) => {
                            if let Some(o) = &output {
                                if o.stream.pause().is_err() {
                                    output = None;
                                }
                            }
                            playing = false;
                        }
                        Err(RecvTimeoutError::Disconnected) => break,
                    }
                }
            })
            .expect("start output thread");
        Self(tx, muted)
    }

    pub fn replace(&self, bank: Bank) -> Result<(), String> {
        let (tx, rx) = mpsc::channel();
        self.0
            .send(Request::Pack(Box::new(bank), tx))
            .map_err(|e| e.to_string())?;
        rx.recv().map_err(|e| e.to_string())?
    }

    pub fn mute(&self, value: bool) {
        self.1.store(value, Ordering::Release);
    }

    pub fn play(&self, sample: usize, gain: f32) {
        if self.1.load(Ordering::Acquire) {
            return;
        }
        let _ = self.0.try_send(Request::Play(Hit {
            sample,
            gain: gain.clamp(0., 1.),
        }));
    }

    fn device(&self, name: Option<String>) -> Result<(), String> {
        let (tx, rx) = mpsc::channel();
        self.0
            .send(Request::SetDevice(name, tx))
            .map_err(|e| e.to_string())?;
        rx.recv().map_err(|e| e.to_string())?
    }
}

struct Output {
    stream: cpal::Stream,
    queue: Arc<ArrayQueue<Hit>>,
    failed: Arc<std::sync::atomic::AtomicBool>,
}

impl Output {
    fn open(bank: &[Sample], name: Option<&str>, gate: &Arc<AtomicBool>) -> Result<Self, String> {
        let host = cpal::default_host();
        let device = match name {
            Some(name) => host
                .output_devices()
                .map_err(|e| e.to_string())?
                .find(|d| d.name().ok().as_deref() == Some(name)),
            None => host.default_output_device(),
        }
        .ok_or("Output device unavailable")?;
        let format = device.default_output_config().map_err(|e| e.to_string())?;
        let mut config = format.config();
        if let cpal::SupportedBufferSize::Range { min, max } = format.buffer_size() {
            config.buffer_size = cpal::BufferSize::Fixed(128u32.clamp(*min, *max));
        }
        let queue = Arc::new(ArrayQueue::new(256));
        let failed = Arc::new(std::sync::atomic::AtomicBool::new(false));
        macro_rules! stream {
            ($t:ty) => {{
                let mut mixer = Mixer::new(
                    bank.iter()
                        .map(|s| s.resample(config.sample_rate.0))
                        .collect(),
                    queue.clone(),
                );
                let channels = config.channels as usize;
                let gate = gate.clone();
                let failed = failed.clone();
                device.build_output_stream(
                    &config,
                    move |out: &mut [$t], _| {
                        mixer.render_gated(out, channels, gate.load(Ordering::Acquire))
                    },
                    move |_| failed.store(true, std::sync::atomic::Ordering::Relaxed),
                    None,
                )
            }};
        }
        let stream = match format.sample_format() {
            cpal::SampleFormat::F32 => stream!(f32),
            cpal::SampleFormat::I16 => stream!(i16),
            cpal::SampleFormat::I32 => stream!(i32),
            cpal::SampleFormat::U16 => stream!(u16),
            cpal::SampleFormat::F64 => stream!(f64),
            _ => return Err("Unsupported output sample format".into()),
        }
        .map_err(|e| e.to_string())?;
        stream.pause().map_err(|e| e.to_string())?;
        Ok(Self {
            stream,
            queue,
            failed,
        })
    }
}

#[tauri::command]
pub fn preview(
    audio: tauri::State<Audio>,
    levels: tauri::State<crate::controls::Controls>,
    silence: tauri::State<crate::silent::Silence>,
) {
    audio.mute(silence.active());
    audio.play(0, levels.0.read().unwrap().volume);
}

#[tauri::command]
pub fn output_devices() -> Result<Vec<String>, String> {
    Ok(cpal::default_host()
        .output_devices()
        .map_err(|e| e.to_string())?
        .filter_map(|d| d.name().ok())
        .collect())
}

#[tauri::command]
pub async fn set_output(
    audio: tauri::State<'_, Audio>,
    name: Option<String>,
) -> Result<(), String> {
    audio.device(name)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn preload_and_resample() {
        let s = Sample::wav(Cursor::new(include_bytes!("click.wav"))).unwrap();
        let doubled = s.resample(s.rate * 2);
        assert_eq!(doubled.len(), s.mono.len() * 2);
        assert_eq!(doubled[10], s.mono[5]);
        assert!(Sample::wav(Cursor::new([0u8; 32])).is_err());
    }
    #[test]
    #[ignore = "requires a physical default output"]
    fn device_smoke() {
        let sample = Sample::wav(Cursor::new(include_bytes!("click.wav"))).unwrap();
        let out = Output::open(&[sample], None, &Arc::new(AtomicBool::new(false))).unwrap();
        out.queue
            .push(Hit {
                sample: 0,
                gain: 0.25,
            })
            .ok()
            .unwrap();
        out.stream.play().unwrap();
        std::thread::sleep(Duration::from_millis(150));
        assert!(out.queue.is_empty());
        out.stream.pause().unwrap();
    }
}
