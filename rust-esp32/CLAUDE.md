# Claude Code Instructions - ESP32 Deauth Detector

## Project Overview

This is a WiFi deauthentication attack detector for ESP32, written in Rust. The device monitors 802.11 management frames in promiscuous mode and sends push notifications via Pushover when deauth attacks are detected.

## Development Environment Setup

### Prerequisites

```bash
# 1. Install Rust (if not already installed)
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
source $HOME/.cargo/env

# 2. Install ESP32 Rust toolchain
cargo install espup
espup install

# 3. Source ESP environment (add to ~/.bashrc or ~/.zshrc)
source ~/export-esp.sh

# 4. Install flashing tool
cargo install cargo-espflash
```

### Verify Setup

```bash
# Check toolchain is installed
rustup show

# Should show xtensa-esp32-espidf target
```

## Building and Flashing

```bash
# Build for ESP32
cargo build --release

# Flash and monitor (connect ESP32 via USB first)
cargo espflash flash --monitor

# Just monitor serial output
cargo espflash monitor
```

## Testing

**Important**: Unit tests run on the HOST machine, not ESP32.

```bash
# Run tests on host
cargo test --lib --target x86_64-unknown-linux-gnu

# Or use the test script
./scripts/create-github-issues.sh  # If you need to create issues

# Check formatting
cargo fmt -- --check

# Run linter (on host)
cargo clippy -- -D warnings
```

## Project Structure

```
rust-esp32/
├── src/
│   └── main.rs          # Application entry point
├── docs/
│   └── issues/          # Implementation guides (01-08)
├── scripts/
│   └── create-github-issues.sh
├── Cargo.toml           # Dependencies
├── .cargo/
│   └── config.toml      # ESP32 target configuration
└── build.rs             # Build script for ESP-IDF
```

## Key Implementation Issues

| Issue | Description | Priority |
|-------|-------------|----------|
| 01 | Project Setup | Critical |
| 02 | WiFi + NTP | High |
| 03 | Promiscuous Mode | High |
| 04 | Deauth Detection | Critical |
| 05 | Pushover API | High |
| 06 | Configuration (NVS) | Medium |
| 07 | Error Handling | Medium |
| 08 | Testing | Medium |

## Critical Implementation Notes

### 1. Promiscuous Callback - Keep Minimal
The WiFi callback runs with ~3KB stack. Heavy processing causes watchdog resets.

```rust
// BAD - Don't do processing in callback
unsafe extern "C" fn promiscuous_rx_cb(...) {
    parse_frame(...);  // Too heavy!
    detect_attack(...);  // Will crash!
}

// GOOD - Just queue the frame
unsafe extern "C" fn promiscuous_rx_cb(...) {
    let frame = CapturedFrame { payload: payload.to_vec(), ... };
    FRAME_SENDER.try_lock().ok().and_then(|s| s.as_ref().map(|tx| tx.send(frame)));
}
```

### 2. Frame Parsing - Avoid Unaligned Access
ESP32 faults on unaligned memory access. Use byte-by-byte parsing:

```rust
// BAD - Will fault on ESP32
let frame = unsafe { &*(payload.as_ptr() as *const PackedStruct) };

// GOOD - Safe byte parsing
let frame_control = u16::from_le_bytes([payload[0], payload[1]]);
destination.copy_from_slice(&payload[4..10]);
```

### 3. Thread Stack Sizes
Default 4KB is insufficient for HTTPS/TLS:

```rust
std::thread::Builder::new()
    .stack_size(8192)  // 8KB minimum for HTTPS
    .spawn(|| { ... })
```

### 4. NTP Required for TLS
Must sync time before any HTTPS calls:

```rust
let sntp = EspSntp::new_default()?;
while sntp.get_sync_status() != SyncStatus::Completed {
    std::thread::sleep(Duration::from_secs(1));
}
// Now safe to make HTTPS requests
```

## Configuration

For development, create `credentials.toml` (gitignored):

```toml
wifi_ssid = "YourNetwork"
wifi_password = "YourPassword"
pushover_user_key = "your_user_key"
pushover_api_token = "your_api_token"
target_bssid = "AA:BB:CC:DD:EE:FF"
```

## Hardware

- **Recommended**: ESP32-DevKitC, ESP32-WROOM-32
- **Also works**: ESP32-S3
- **Avoid**: ESP32-C3, ESP32-C6 (different WiFi implementation)

## Common Issues

| Problem | Solution |
|---------|----------|
| Build fails with missing esp-idf | Run `source ~/export-esp.sh` |
| Flash permission denied | `sudo usermod -a -G dialout $USER` (logout required) |
| Watchdog resets | Move processing out of promiscuous callback |
| TLS handshake fails | Ensure NTP time sync completed |
| Stack overflow in HTTPS | Increase thread stack to 8KB+ |
| No frames captured | Check promiscuous filter, verify 2.4GHz network |

## Debugging

```bash
# Monitor with verbose logging
RUST_LOG=debug cargo espflash flash --monitor

# Check heap usage (in code)
let free = unsafe { esp_idf_sys::heap_caps_get_free_size(esp_idf_sys::MALLOC_CAP_8BIT) };
log::info!("Free heap: {} bytes", free);
```

## Dependencies (Cargo.toml)

```toml
[dependencies]
esp-idf-svc = { version = "0.48", features = ["binstart"] }
esp-idf-hal = "0.43"
esp-idf-sys = { version = "0.34", features = ["binstart"] }
anyhow = "1.0"
log = "0.4"
serde = { version = "1.0", features = ["derive"] }
serde_json = "1.0"
```

## Documentation

Full implementation details are in `docs/issues/01-08*.md`. Each issue contains:
- Acceptance criteria
- Step-by-step implementation
- Code examples
- Troubleshooting guides
