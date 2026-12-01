use crate::audio::Audio;
use crossbeam_queue::ArrayQueue;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};
use std::thread;

#[cfg(target_os = "macos")]
mod macos;
#[cfg(any(windows, test))]
mod scancode;
#[cfg(windows)]
mod windows;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Key {
    Regular,
    Space,
    Enter,
    Backspace,
    Modifier,
    Function,
}

#[derive(Clone, Copy, Debug)]
pub struct Stroke {
    pub key: Key,
    pub down: bool,
}

#[derive(Clone)]
pub struct EventSender {
    queue: Arc<ArrayQueue<Stroke>>,
    worker: thread::Thread,
}
impl EventSender {
    pub fn send(&self, stroke: Stroke) {
        if self.queue.push(stroke).is_ok() {
            self.worker.unpark();
        }
    }
}

pub trait KeySource: Send + Sync {
    fn start(&mut self, tx: EventSender) -> Result<(), String>;
    fn stop(&mut self);
}

pub struct Input {
    status: String,
    source: Option<Box<dyn KeySource>>,
    worker: thread::JoinHandle<()>,
    stop: Arc<AtomicBool>,
}

impl Input {
    pub fn new(
        audio: Audio,
        silence: crate::silent::Silence,
        controls: crate::controls::Controls,
    ) -> Self {
        let queue = Arc::new(ArrayQueue::<Stroke>::new(256));
        let incoming = queue.clone();
        let stop = Arc::new(AtomicBool::new(false));
        let stopped = stop.clone();
        let worker = thread::spawn(move || {
            let mut last_hit = None::<std::time::Instant>;
            while !stopped.load(Ordering::Acquire) {
                let muted = silence.active();
                audio.mute(muted);
                while let Some(stroke) = incoming.pop() {
                    if muted {
                        continue;
                    }
                    last_hit = Some(std::time::Instant::now());
                    if let Some(gain) = controls.0.read().unwrap().gain(stroke) {
                        audio.play(stroke.key as usize + if stroke.down { 0 } else { 6 }, gain);
                    }
                }
                if last_hit.is_some_and(|t| t.elapsed() < std::time::Duration::from_secs(10)) {
                    thread::park_timeout(std::time::Duration::from_millis(100));
                } else {
                    thread::park();
                }
            }
        });
        let sender = EventSender {
            queue,
            worker: worker.thread().clone(),
        };
        #[cfg(target_os = "macos")]
        let mut source: Option<Box<dyn KeySource>> = Some(Box::new(macos::MacSource::default()));
        #[cfg(windows)]
        let mut source: Option<Box<dyn KeySource>> = Some(Box::new(windows::WinSource::default()));
        #[cfg(not(any(windows, target_os = "macos")))]
        let mut source: Option<Box<dyn KeySource>> = None;
        let status = match source.as_mut() {
            Some(source) => source.start(sender).err().unwrap_or_default(),
            None => "Input unavailable".into(),
        };
        Self {
            status,
            source,
            worker,
            stop,
        }
    }
}
impl Drop for Input {
    fn drop(&mut self) {
        if let Some(source) = self.source.as_mut() {
            source.stop();
        }
        self.stop.store(true, Ordering::Release);
        self.worker.thread().unpark();
    }
}

#[tauri::command]
pub fn input_status(input: tauri::State<Input>) -> String {
    input.status.clone()
}
