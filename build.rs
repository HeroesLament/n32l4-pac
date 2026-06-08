use std::env;
use std::fs;
use std::path::PathBuf;

fn main() {
    if env::var_os("CARGO_FEATURE_RT").is_some() {
        let out = &PathBuf::from(env::var_os("OUT_DIR").unwrap());
        println!("cargo:rustc-link-search={}", out.display());

        let device_file = if env::var_os("CARGO_FEATURE_N32L403").is_some() {
            "src/n32l403/device.x"
        } else if env::var_os("CARGO_FEATURE_N32L406").is_some() {
            "src/n32l406/device.x"
        } else {
            panic!("No device feature selected: enable one of n32l403, n32l406");
        };

        fs::copy(device_file, out.join("device.x")).unwrap();
        println!("cargo:rerun-if-changed={}", device_file);
    }
    println!("cargo:rerun-if-changed=build.rs");
}
