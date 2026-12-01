use crossbeam_queue::ArrayQueue;
use std::sync::Arc;
pub const CAPACITY: usize = 64;
const FADE: usize = 64;

#[derive(Clone, Copy)]
pub struct Hit {
    pub sample: usize,
    pub gain: f32,
}

#[derive(Clone, Copy, Default)]
struct Voice {
    sample: usize,
    position: usize,
    gain: f32,
    last: f32,
    tail: f32,
    remaining: usize,
}

pub struct Mixer {
    bank: Vec<Vec<f32>>,
    voices: [Voice; CAPACITY],
    count: usize,
    steal: usize,
    level: usize,
    hits: Arc<ArrayQueue<Hit>>,
}

impl Mixer {
    pub fn new(bank: Vec<Vec<f32>>, hits: Arc<ArrayQueue<Hit>>) -> Self {
        Self {
            bank,
            hits,
            count: 0,
            steal: 0,
            level: FADE,
            voices: [Voice::default(); CAPACITY],
        }
    }

    fn trigger(&mut self, hit: Hit) {
        if hit.sample >= self.bank.len() {
            return;
        }
        let (index, tail) = if self.count < CAPACITY {
            self.count += 1;
            (self.count - 1, 0.)
        } else {
            let i = self.steal;
            self.steal = (i + 1) % CAPACITY;
            (i, self.voices[i].last)
        };
        self.voices[index] = Voice {
            sample: hit.sample,
            gain: hit.gain,
            tail,
            remaining: if tail == 0. { 0 } else { FADE },
            ..Voice::default()
        };
    }

    #[cfg(test)]
    pub fn render<T: cpal::Sample + cpal::FromSample<f32>>(
        &mut self,
        output: &mut [T],
        channels: usize,
    ) {
        self.render_gated(output, channels, false)
    }
    pub fn render_gated<T: cpal::Sample + cpal::FromSample<f32>>(
        &mut self,
        output: &mut [T],
        channels: usize,
        muted: bool,
    ) {
        // Bound callback work even while another thread floods the queue.
        for _ in 0..self.hits.capacity() {
            let Some(hit) = self.hits.pop() else { break };
            if !muted {
                self.trigger(hit);
            }
        }
        if self.count == 0 {
            output.fill(T::EQUILIBRIUM);
            return;
        }
        for frame in output.chunks_mut(channels) {
            let mut sum = 0.;
            let mut i = 0;
            while i < self.count {
                let v = &mut self.voices[i];
                let pcm = &self.bank[v.sample];
                let frac = v.remaining as f32 / FADE as f32;
                v.last = pcm.get(v.position).copied().unwrap_or(0.) * v.gain * (1. - frac)
                    + frac * v.tail;
                sum += v.last;
                v.remaining = v.remaining.saturating_sub(1);
                v.position += 1;
                if v.position >= pcm.len() && v.remaining == 0 {
                    self.count -= 1;
                    self.voices.swap(i, self.count);
                } else {
                    i += 1;
                }
            }
            self.level = if muted {
                self.level.saturating_sub(1)
            } else {
                (self.level + 1).min(FADE)
            };
            frame.fill(T::from_sample(
                (sum * self.level as f32 / FADE as f32).clamp(-1., 1.),
            ));
            if self.level == 0 {
                self.count = 0;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        thread,
        time::{Duration, Instant},
    };

    #[test]
    fn channels_match_and_stolen_voices_fade() {
        let q = Arc::new(ArrayQueue::new(128));
        let mut mixer = Mixer::new(vec![vec![0.01; 128], vec![0.; 128]], q.clone());
        for _ in 0..64 {
            q.push(Hit {
                sample: 0,
                gain: 1.,
            })
            .ok()
            .unwrap();
        }
        let mut frame = [0f32; 2];
        mixer.render(&mut frame, 2);
        for _ in 0..64 {
            q.push(Hit {
                sample: 1,
                gain: 1.,
            })
            .ok()
            .unwrap();
        }
        let mut fade = [0f32; 132];
        mixer.render(&mut fade, 2);
        assert_eq!(frame, [fade[0], fade[1]]);
        assert!((frame[0] - 0.64).abs() < 0.0001);
        assert!(fade.windows(2).all(|p| p[0] >= p[1]));
        assert_eq!(fade[131], 0.);
    }

    #[test]
    fn internal_latency_p95() {
        // Simulate a 128-frame device at 48 kHz, with asynchronous input.
        let q = Arc::new(ArrayQueue::new(256));
        let mut mixer = Mixer::new(vec![vec![0.5]], q.clone());
        let (tx, rx) = std::sync::mpsc::channel();
        let stop = Arc::new(std::sync::atomic::AtomicBool::new(false));
        let done = stop.clone();
        let render = thread::spawn(move || {
            let mut out = [0f32; 128];
            while !done.load(std::sync::atomic::Ordering::Relaxed) {
                mixer.render(&mut out, 1);
                if out[0] != 0. {
                    tx.send(Instant::now()).unwrap();
                }
                // General-purpose sleep can coalesce to ~16 ms on hosted VMs.
                // The device clock advances every 128 / 48000 seconds.
                let next_block = Instant::now() + Duration::from_micros(2667);
                while Instant::now() < next_block {
                    std::hint::spin_loop();
                }
            }
        });
        let mut times = Vec::new();
        for _ in 0..128 {
            let start = Instant::now();
            q.push(Hit {
                sample: 0,
                gain: 1.,
            })
            .ok()
            .unwrap();
            times.push(rx.recv_timeout(Duration::from_secs(2)).unwrap() - start);
        }
        stop.store(true, std::sync::atomic::Ordering::Relaxed);
        render.join().unwrap();
        times.sort();
        eprintln!("Internal queue to PCM, p95 = {:?}", times[121]);
        assert!(times[121] < Duration::from_millis(10));
    }
}
