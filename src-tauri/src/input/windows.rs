use super::{scancode, EventSender, KeySource, Stroke};
use std::{
    cell::OnceCell,
    ptr::{null, null_mut},
    sync::mpsc,
};
use windows_sys::Win32::{
    Foundation::{LPARAM, LRESULT, WPARAM},
    System::{LibraryLoader::GetModuleHandleW, Threading::GetCurrentThreadId},
    UI::WindowsAndMessaging::*,
};

thread_local! { static SENDER: OnceCell<EventSender> = const { OnceCell::new() }; }

unsafe extern "system" fn hook(code: i32, message: WPARAM, data: LPARAM) -> LRESULT {
    if code == HC_ACTION as i32 {
        let down = match message as u32 {
            WM_KEYDOWN | WM_SYSKEYDOWN => Some(true),
            WM_KEYUP | WM_SYSKEYUP => Some(false),
            _ => None,
        };
        if let Some(down) = down {
            // Windows guarantees KBDLLHOOKSTRUCT for HC_ACTION during this call.
            let k = &*(data as *const KBDLLHOOKSTRUCT);
            let key = scancode::category(k.scanCode, k.flags & LLKHF_EXTENDED != 0);
            SENDER.with(|slot| {
                if let Some(tx) = slot.get() {
                    tx.send(Stroke { key, down });
                }
            });
        }
    }
    CallNextHookEx(null_mut(), code, message, data)
}

#[derive(Default)]
pub struct WinSource {
    thread: Option<(u32, std::thread::JoinHandle<()>)>,
}
impl KeySource for WinSource {
    fn start(&mut self, sender: EventSender) -> Result<(), String> {
        let (ready, rx) = mpsc::channel();
        let thread = std::thread::Builder::new()
            .name("tock-keyboard-hook".into())
            .spawn(move || unsafe {
                SENDER.with(|slot| {
                    let _ = slot.set(sender);
                });
                let mut msg: MSG = std::mem::zeroed();
                PeekMessageW(&mut msg, null_mut(), 0, 0, PM_NOREMOVE);
                let handle =
                    SetWindowsHookExW(WH_KEYBOARD_LL, Some(hook), GetModuleHandleW(null()), 0);
                if handle.is_null() {
                    let _ = ready.send(Err(std::io::Error::last_os_error().to_string()));
                    return;
                }
                if ready.send(Ok(GetCurrentThreadId())).is_ok() {
                    while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
                        TranslateMessage(&msg);
                        DispatchMessageW(&msg);
                    }
                }
                UnhookWindowsHookEx(handle);
            })
            .map_err(|e| e.to_string())?;
        let id = rx.recv().map_err(|e| e.to_string())??;
        self.thread = Some((id, thread));
        Ok(())
    }
    fn stop(&mut self) {
        if let Some((id, thread)) = self.thread.take() {
            if unsafe { PostThreadMessageW(id, WM_QUIT, 0, 0) } != 0 {
                let _ = thread.join();
            }
        }
    }
}
