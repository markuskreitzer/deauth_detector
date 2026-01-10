# Issue 01: Project Setup and Toolchain Installation

## Goal

Set up the Rust development environment for ESP32 and create the initial project structure with all necessary configuration files.

## Description

This issue covers the foundational setup required to begin ESP32 development in Rust. It includes installing the ESP32 Rust toolchain, creating the Cargo project structure, and configuring the build system for ESP32 targets.

## Priority

**Critical** - Must be completed first as all other issues depend on this setup.

## Acceptance Criteria

- [ ] Rust toolchain (1.70+) installed on development machine
- [ ] `espup` installed and ESP toolchain configured
- [ ] `cargo-espflash` installed for flashing ESP32 devices
- [ ] `Cargo.toml` created with appropriate ESP32 dependencies
- [ ] `.cargo/config.toml` configured for ESP32 target
- [ ] `src/main.rs` created with minimal "Hello World" example
- [ ] Project successfully compiles for ESP32 target
- [ ] Project successfully flashes to ESP32 hardware
- [ ] Serial monitor displays output from ESP32

## Implementation Notes

### Step 1: Install Rust

```bash
# Install Rust via rustup (if not already installed)
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
source $HOME/.cargo/env
```

### Step 2: Install ESP32 Toolchain

```bash
# Install espup - the ESP Rust toolchain installer
cargo install espup

# Install ESP32 toolchain
espup install

# Source the environment (add to ~/.bashrc or ~/.zshrc for persistence)
source ~/export-esp.sh
```

### Step 3: Install Flashing Tool

```bash
# Install cargo-espflash for flashing ESP32
cargo install cargo-espflash
```

### Step 4: Create Cargo.toml

Create a `Cargo.toml` with the following structure:

```toml
[package]
name = "deauth-detector-esp32"
version = "0.1.0"
authors = ["Your Name <your.email@example.com>"]
edition = "2021"
license = "MIT"

[dependencies]
esp-idf-svc = { version = "0.48", features = ["binstart"] }
esp-idf-hal = "0.43"
esp-idf-sys = { version = "0.34", features = ["binstart"] }
log = "0.4"
embedded-svc = "0.27"

[build-dependencies]
embuild = "0.31"

[profile.release]
opt-level = "s"  # Optimize for size

[profile.dev]
debug = true
opt-level = "z"  # Optimize for size even in dev
```

### Step 5: Configure .cargo/config.toml

```toml
[build]
target = "xtensa-esp32-espidf"

[target.xtensa-esp32-espidf]
linker = "ldproxy"
runner = "espflash flash --monitor"

[unstable]
build-std = ["std", "panic_abort"]

[env]
ESP_IDF_VERSION = "v5.1"
```

### Step 6: Create Minimal main.rs

```rust
use esp_idf_sys as _; // Required for linking

fn main() {
    // Initialize ESP-IDF services
    esp_idf_sys::link_patches();
    
    // Initialize logging
    esp_idf_svc::log::EspLogger::initialize_default();
    
    log::info!("Deauth Detector ESP32 - Starting");
    
    loop {
        log::info!("Hello from ESP32!");
        std::thread::sleep(std::time::Duration::from_secs(1));
    }
}
```

### Step 7: Create build.rs (if needed)

```rust
fn main() {
    embuild::espidf::sysenv::output();
}
```

## Testing & Validation

1. **Compile Test**: Run `cargo build` and verify successful compilation
2. **Size Check**: Run `cargo size --release` to check binary size
3. **Flash Test**: Connect ESP32 and run `cargo espflash flash --monitor`
4. **Output Verification**: Confirm "Hello from ESP32!" appears in serial monitor every second

## Troubleshooting

### Common Issues

**Issue**: `espup install` fails with Python errors  
**Solution**: Ensure Python 3.7+ is installed and accessible in PATH

**Issue**: Compilation errors about missing `esp-idf`  
**Solution**: Verify environment is sourced (`source ~/export-esp.sh`)

**Issue**: Flash fails with "No serial port found"  
**Solution**: Check USB cable connection and driver installation for CP210x/CH340 chips

**Issue**: Permission denied on /dev/ttyUSB0 (Linux)  
**Solution**: Add user to dialout group: `sudo usermod -a -G dialout $USER` (logout/login required)

## Resources

- [Rust on ESP32 Book](https://esp-rs.github.io/book/installation/index.html)
- [espup Documentation](https://github.com/esp-rs/espup)
- [ESP-IDF API Reference](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-reference/index.html)
- [cargo-espflash GitHub](https://github.com/esp-rs/espflash)

## Dependencies

None - this is the foundation issue.

## Blocks

All other issues depend on this issue being completed.

## Estimated Effort

2-4 hours (depending on familiarity with Rust and ESP32 tooling)

## Notes

- Version numbers in this issue may need updating as the ecosystem evolves
- macOS users may need to install libusb: `brew install libusb`
- Windows users should use WSL2 for the best development experience
- Consider using VS Code with rust-analyzer and ESP-IDF extensions
- The initial binary size will be relatively large (500KB-1MB) due to ESP-IDF framework

## Background Context

**Project Overview:**

This is a WiFi deauthentication attack detector for ESP32. The device:
1. Connects to a WiFi network (Issue 02)
2. Enables promiscuous mode to capture raw 802.11 frames (Issue 03)
3. Parses frames to detect deauthentication attacks (Issue 04)
4. Sends push notifications via Pushover API when attacks are detected (Issue 05)

**Issue Dependency Graph:**

```
Issue 01 (Setup) ─┬─► Issue 02 (WiFi) ─┬─► Issue 03 (Promiscuous) ─► Issue 04 (Detection)
                  │                    │                                      │
                  │                    └─► Issue 05 (Pushover) ◄──────────────┘
                  │
                  ├─► Issue 06 (Config) - can be done in parallel
                  ├─► Issue 07 (Error Handling) - can be done in parallel
                  └─► Issue 08 (Testing) - after core functionality
```

**Hardware Requirements:**
- ESP32 development board (ESP32-DevKitC, ESP32-WROOM, etc.)
- USB cable for programming and power
- 2.4GHz WiFi network for testing
- Optional: Second device to generate test traffic

**Recommended ESP32 Variants:**
- ESP32 (original) - Full support for promiscuous mode
- ESP32-S3 - Good alternative with more memory
- Avoid: ESP32-C3/C6 for this project (different WiFi implementation)
