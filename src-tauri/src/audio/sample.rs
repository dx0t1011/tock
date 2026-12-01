use std::io::{Read, Seek};

#[derive(Clone)]
pub struct Sample {
    pub rate: u32,
    pub mono: Vec<f32>,
}

impl Sample {
    pub fn wav(reader: impl Read + Seek) -> Result<Self, String> {
        let mut wav = hound::WavReader::new(reader).map_err(|e| e.to_string())?;
        let spec = wav.spec();
        let channels = spec.channels as usize;
        if channels == 0
            || !(8000..=192000).contains(&spec.sample_rate)
            || wav.duration() == 0
            || wav.duration() > spec.sample_rate * 10
        {
            return Err("Expected a WAV sample lasting at most ten seconds".into());
        }
        let mut mono = Vec::with_capacity(wav.duration() as usize);
        let mut sum = 0.0;
        let mut count = 0;
        let mut add = |value: f32| -> Result<(), String> {
            if !value.is_finite() {
                return Err("Invalid WAV amplitude".into());
            }
            sum += value.clamp(-1., 1.);
            count += 1;
            if count == channels {
                mono.push(sum / channels as f32);
                sum = 0.;
                count = 0;
            }
            Ok(())
        };
        match spec.sample_format {
            hound::SampleFormat::Float => {
                for v in wav.samples::<f32>() {
                    add(v.map_err(|e| e.to_string())?)?;
                }
            }
            hound::SampleFormat::Int => {
                let scale = 2f32.powi(spec.bits_per_sample as i32 - 1);
                for v in wav.samples::<i32>() {
                    add(v.map_err(|e| e.to_string())? as f32 / scale)?;
                }
            }
        }
        if mono.is_empty() || count != 0 {
            return Err("Incomplete WAV frame".into());
        }
        Ok(Self {
            rate: spec.sample_rate,
            mono,
        })
    }

    pub fn resample(&self, rate: u32) -> Vec<f32> {
        let ratio = self.rate as f64 / rate as f64;
        (0..(self.mono.len() as f64 / ratio).ceil() as usize)
            .map(|i| {
                let at = i as f64 * ratio;
                let a = at as usize;
                let b = (a + 1).min(self.mono.len() - 1);
                self.mono[a] + (self.mono[b] - self.mono[a]) * at.fract() as f32
            })
            .collect()
    }
}
