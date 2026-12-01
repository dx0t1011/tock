fn main() {
    match std::env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => {
            println!("cargo:rerun-if-changed=src/silent/macos.m");
            cc::Build::new()
                .file("src/silent/macos.m")
                .flag("-fobjc-arc")
                .compile("tock_context");
            for name in ["AppKit", "Carbon", "CoreAudio"] {
                println!("cargo:rustc-link-lib=framework={name}");
            }
        }
        Ok("windows") => {
            println!("cargo:rerun-if-changed=src/silent/windows.cpp");
            cc::Build::new()
                .cpp(true)
                .file("src/silent/windows.cpp")
                .compile("tock_context");
            for name in [
                "ole32",
                "oleaut32",
                "uuid",
                "shell32",
                "user32",
                "uiautomationcore",
            ] {
                println!("cargo:rustc-link-lib={name}");
            }
        }
        _ => panic!("Tock supports macOS and Windows"),
    }
    tauri_build::build()
}
