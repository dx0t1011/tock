use super::{EventSender, Key, KeySource, Stroke};
use core_foundation::runloop::{kCFRunLoopCommonModes, CFRunLoop};
use core_graphics::event::*;
use std::sync::mpsc;

#[link(name = "CoreGraphics", kind = "framework")]
extern "C" {
    fn CGPreflightListenEventAccess() -> bool;
    fn CGRequestListenEventAccess() -> bool;
}

#[derive(Default)]
pub struct MacSource {
    run: Option<CFRunLoop>,
}

fn stroke(code: u16, down: bool) -> Stroke {
    let key = match code {
        49 => Key::Space,
        36 | 76 => Key::Enter,
        51 | 117 => Key::Backspace,
        54..=63 => Key::Modifier,
        64 | 79 | 80 | 90 | 96..=101 | 103 | 105..=107 | 109 | 111 | 113 | 118 | 120 | 122 => {
            Key::Function
        }
        _ => Key::Regular,
    };
    Stroke { key, down }
}

impl KeySource for MacSource {
    fn start(&mut self, tx: EventSender) -> Result<(), String> {
        if !unsafe { CGPreflightListenEventAccess() || CGRequestListenEventAccess() } {
            return Err("Enable Tock in System Settings → Privacy & Security → Input Monitoring, then quit and reopen Tock.".into());
        }
        let (ready, result) = mpsc::channel();
        std::thread::Builder::new()
            .name("tock-event-tap".into())
            .spawn(move || {
                let tap = CGEventTap::new(
                    CGEventTapLocation::Session,
                    CGEventTapPlacement::TailAppendEventTap,
                    CGEventTapOptions::ListenOnly,
                    vec![
                        CGEventType::KeyDown,
                        CGEventType::KeyUp,
                        CGEventType::FlagsChanged,
                    ],
                    move |_, kind, event| {
                        let down = match kind {
                            CGEventType::KeyDown => true,
                            CGEventType::KeyUp => false,
                            CGEventType::FlagsChanged => {
                                let code = event
                                    .get_integer_value_field(EventField::KEYBOARD_EVENT_KEYCODE);
                                let mask = match code {
                                    54 => 0x10,
                                    55 => 0x08,
                                    56 => 0x02,
                                    57 => 1 << 16,
                                    58 => 0x20,
                                    59 => 0x01,
                                    60 => 0x04,
                                    61 => 0x40,
                                    62 => 0x2000,
                                    63 => 1 << 23,
                                    _ => 0,
                                };
                                event.get_flags().bits() & mask != 0
                            }
                            _ => return CallbackResult::Keep,
                        };
                        let code = event.get_integer_value_field(EventField::KEYBOARD_EVENT_KEYCODE)
                            as u16;
                        tx.send(stroke(code, down));
                        CallbackResult::Keep
                    },
                );
                let Ok(tap) = tap else {
                    return;
                };
                let Ok(source) = tap.mach_port().create_runloop_source(0) else {
                    return;
                };
                let run = CFRunLoop::get_current();
                run.add_source(&source, unsafe { kCFRunLoopCommonModes });
                tap.enable();
                if ready.send(run).is_ok() {
                    CFRunLoop::run_current();
                }
            })
            .map_err(|e| e.to_string())?;
        self.run = Some(result.recv().map_err(|_| {
            "Could not start keyboard sounds. Check Input Monitoring permission and reopen Tock."
        })?);
        Ok(())
    }
    fn stop(&mut self) {
        if let Some(run) = self.run.take() {
            run.stop();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mock_tap_only_emits_sound_categories() {
        let queue = std::sync::Arc::new(crossbeam_queue::ArrayQueue::new(2));
        let sender = EventSender {
            queue: queue.clone(),
            worker: std::thread::current(),
        };
        sender.send(stroke(49, true));
        sender.send(stroke(51, false));
        sender.send(stroke(36, true));
        let space = queue.pop().unwrap();
        assert_eq!(space.key, Key::Space);
        assert!(space.down);
        let back = queue.pop().unwrap();
        assert_eq!(back.key, Key::Backspace);
        assert!(!back.down);
        assert!(queue.is_empty());
        assert_eq!(stroke(0, true).key, stroke(1, true).key);
    }
}
