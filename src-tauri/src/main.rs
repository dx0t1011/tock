#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod audio;
mod config;
mod controls;
mod input;
mod packs;
mod silent;

use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    Manager, WebviewWindowBuilder,
};

fn toggle_panel(app: &tauri::AppHandle, tray: tauri::Rect) -> tauri::Result<()> {
    if let Some(window) = app.get_webview_window("panel") {
        return window.close();
    }
    let config = &app.config().app.windows[0];
    let window = WebviewWindowBuilder::from_config(app, config)?.build()?;
    let scale = window.scale_factor()?;
    let origin = tray.position.to_physical::<i32>(scale);
    let extent = tray.size.to_physical::<u32>(scale);
    let size = window.outer_size()?;
    if let Some(monitor) = app.monitor_from_point(origin.x.into(), origin.y.into())? {
        let area = monitor.work_area();
        let x = origin.x + (extent.width as i32 - size.width as i32) / 2;
        let y = if origin.y > area.position.y + area.size.height as i32 / 2 {
            origin.y - size.height as i32
        } else {
            origin.y + extent.height as i32
        };
        let clamp = |p: i32, lo: i32, hi: i32| p.clamp(lo, hi.max(lo));
        window.set_position(tauri::PhysicalPosition::new(
            clamp(
                x,
                area.position.x,
                area.position.x + area.size.width as i32 - size.width as i32,
            ),
            clamp(
                y,
                area.position.y,
                area.position.y + area.size.height as i32 - size.height as i32,
            ),
        ))?;
    }
    window.show()?;
    window.set_focus()
}

#[tauri::command]
fn close_panel(window: tauri::WebviewWindow) -> Result<(), String> {
    window.close().map_err(|e| e.to_string())
}
#[tauri::command]
fn open_project() -> Result<(), String> {
    #[cfg(target_os = "macos")]
    let mut cmd = std::process::Command::new("open");
    #[cfg(windows)]
    let mut cmd = {
        let mut c = std::process::Command::new("rundll32.exe");
        c.arg("url.dll,FileProtocolHandler");
        c
    };
    cmd.arg("https://github.com/dx0t1011/tock")
        .spawn()
        .map(|_| ())
        .map_err(|e| e.to_string())
}
fn main() {
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|_, _, _| {}))
        .invoke_handler(tauri::generate_handler![
            audio::preview,
            audio::output_devices,
            config::set_output,
            input::input_status,
            silent::get_silence,
            config::set_silence,
            controls::get_levels,
            config::set_levels,
            config::reset_settings,
            close_panel,
            open_project,
            packs::get_packs,
            config::set_pack,
            packs::import_pack
        ])
        .setup(|app| {
            let root = app.path().config_dir()?.join("Tock");
            let (store, mut settings) = config::Store::open(root.join("settings.json"))?;
            let catalog = packs::Catalog::new(root.join("packs"));
            let bank = match catalog.load(&settings.pack) {
                Ok(b) => b,
                Err(_) => {
                    let fallback = catalog
                        .first_id()
                        .ok_or_else(|| std::io::Error::other("no bundled packs"))?;
                    settings.pack = fallback.clone();
                    catalog.load(&fallback).map_err(std::io::Error::other)?
                }
            };
            catalog.restore(&settings.pack);
            let audio = audio::Audio::start(bank);
            if let Some(device) = settings.levels.device.clone() {
                if audio.device(Some(device)).is_err() {
                    settings.levels.device = None;
                }
            }
            store.recovered(&settings);
            let silence = silent::Silence(std::sync::Arc::new(std::sync::RwLock::new(
                settings.silence,
            )));
            let controls =
                controls::Controls(std::sync::Arc::new(std::sync::RwLock::new(settings.levels)));
            app.manage(store);
            app.manage(catalog);
            app.manage(input::Input::new(
                audio.clone(),
                silence.clone(),
                controls.clone(),
            ));
            app.manage(controls);
            app.manage(silence);
            app.manage(audio);
            #[cfg(target_os = "macos")]
            app.set_activation_policy(tauri::ActivationPolicy::Accessory);
            let quit = MenuItem::with_id(app, "quit", "Quit Tock", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&quit])?;
            let panel_lock = std::sync::Arc::new(std::sync::Mutex::new(()));
            let tray = TrayIconBuilder::new()
                .icon_templated(tauri::image::Image::from_bytes(include_bytes!(
                    "../icons/tray18.png"
                ))?)
                .tooltip("Tock")
                .menu(&menu)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, event| {
                    if event.id == "quit" {
                        app.exit(0)
                    }
                })
                .on_tray_icon_event(move |tray, event| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        rect,
                        ..
                    } = event
                    {
                        let app = tray.app_handle().clone();
                        let lock = panel_lock.clone();
                        // WebView2 creation must leave the native event handler first.
                        tauri::async_runtime::spawn_blocking(move || {
                            let _guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                            if let Err(error) = toggle_panel(&app, rect) {
                                eprintln!("Opening panel: {error}");
                            }
                        });
                    }
                })
                .build(app)?;
            // TrayIcon is reference-counted; dropping it removes the icon immediately.
            app.manage(tray);
            // Отладочный запуск панели без клика по трею: TOCK_PANEL=1 npm run tauri dev
            #[cfg(debug_assertions)]
            if std::env::var("TOCK_PANEL").is_ok() {
                // Окно строим уже после запуска цикла событий, иначе webview остаётся пустым.
                let handle = app.handle().clone();
                std::thread::spawn(move || {
                    std::thread::sleep(std::time::Duration::from_millis(600));
                    let inside = handle.clone();
                    let _ = handle.run_on_main_thread(move || {
                        // В dev фронтенд живёт на vite, а не в бандле: адрес задаём явно.
                        let url: tauri::Url = "http://localhost:1420/".parse().expect("dev url");
                        let builder = WebviewWindowBuilder::new(
                            &inside,
                            "panel",
                            tauri::WebviewUrl::External(url),
                        )
                        .inner_size(900.0, 720.0)
                        .resizable(false)
                        .decorations(false)
                        .transparent(true);
                        match builder.build() {
                            Ok(window) => {
                                let _ = window.center();
                                let _ = window.show();
                            }
                            Err(error) => eprintln!("TOCK_PANEL: panel not created: {error}"),
                        }
                    });
                });
            }
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("initialize Tock")
        .run(|_, event| {
            if let tauri::RunEvent::ExitRequested {
                api, code: None, ..
            } = event
            {
                api.prevent_exit();
            }
        });
}

#[cfg(test)]
mod tests {
    #[test]
    fn panel_is_lazy_and_hidden() {
        let config: tauri::Config =
            serde_json::from_str(include_str!("../tauri.conf.json")).unwrap();
        assert_eq!(config.app.windows.len(), 1);
        let panel = &config.app.windows[0];
        assert!(!panel.create && !panel.visible && panel.transparent && !panel.decorations);
        // Панель выросла: слева колонка разделов, справа настройки.
        assert_eq!((panel.width, panel.height), (900., 720.));
    }
}
