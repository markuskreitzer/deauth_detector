# Rust ESP32 Deauth Detector

![Rust](https://img.shields.io/badge/rust-1.70+-orange.svg)
![ESP32](https://img.shields.io/badge/platform-ESP32-blue.svg)
![License](https://img.shields.io/badge/license-MIT-green.svg)

A Rust-based WiFi deauthentication detector for ESP32 microcontrollers with Pushover alert integration.

## Project Overview

This project aims to port the Python-based deauth detector to run on ESP32 microcontrollers using Rust. The ESP32 platform offers several advantages:

- **Low Power**: ESP32 consumes significantly less power than a Raspberry Pi, ideal for battery-powered or always-on deployments
- **Compact Form Factor**: Small physical footprint makes deployment easier
- **Built-in WiFi**: Native WiFi capabilities with promiscuous mode support
- **Cost Effective**: Lower cost per unit compared to Raspberry Pi solutions
- **Real-time Performance**: Bare-metal or RTOS execution for reliable packet capture

### Goals

1. Detect WiFi deauthentication frames targeting specific ESSIDs
2. Send real-time alerts via Pushover API when attacks are detected
3. Minimize false positives through configurable thresholds
4. Provide robust error handling and logging
5. Enable easy configuration and deployment

## Prerequisites

Before beginning development, ensure you have the following:

### Hardware
- ESP32 development board (ESP32-WROOM-32, ESP32-C3, or similar)
- USB cable for programming and power
- Computer for development (Linux, macOS, or Windows)

### Software
- **Rust**: Version 1.70 or higher
- **espup**: Tool for installing Rust ESP toolchain
- **cargo-espflash**: For flashing ESP32 devices
- **ESP-IDF**: Espressif IoT Development Framework (installed via espup)

### Accounts & API Keys
- **Pushover Account**: Sign up at [pushover.net](https://pushover.net/)
- **Pushover API Token**: Create an application to get your API token
- **Pushover User Key**: Found in your Pushover dashboard

## Development Roadmap

This project is organized into atomic, incremental issues that guide the development process. Each issue represents an independent, testable milestone.

### Issue-Driven Development

All development tasks are documented as individual issues in the `docs/issues/` directory. This approach provides:

- **Clear Objectives**: Each issue has specific goals and acceptance criteria
- **Incremental Progress**: Build functionality step-by-step
- **Easy Tracking**: Monitor progress through issue completion
- **Collaboration Ready**: Multiple developers can work on different issues
- **Knowledge Base**: Issues serve as documentation for implementation decisions

### Issue Overview

The issues are designed to be completed roughly in order, though some can be parallelized:

1. **[01-project-setup.md](docs/issues/01-project-setup.md)** - Set up Rust toolchain and project structure
2. **[02-wifi-initialization.md](docs/issues/02-wifi-initialization.md)** - Initialize ESP32 WiFi subsystem
3. **[03-promiscuous-mode.md](docs/issues/03-promiscuous-mode.md)** - Enable promiscuous mode and capture frames
4. **[04-deauth-detection.md](docs/issues/04-deauth-detection.md)** - Implement deauth frame parsing and detection
5. **[05-pushover-integration.md](docs/issues/05-pushover-integration.md)** - Integrate Pushover API for alerts
6. **[06-configuration.md](docs/issues/06-configuration.md)** - Add configuration management
7. **[07-error-handling.md](docs/issues/07-error-handling.md)** - Implement comprehensive error handling
8. **[08-testing.md](docs/issues/08-testing.md)** - Add tests and validation

### How to Use This Repository

1. **Start with Prerequisites**: Ensure your development environment is set up (Issue 01)
2. **Review Issues**: Read through each issue to understand the implementation plan
3. **Implement Incrementally**: Work through issues one at a time
4. **Test Thoroughly**: Each issue includes acceptance criteria for validation
5. **Document Learnings**: Update issue notes with implementation details or challenges

## Project Structure

```
rust-esp32/
├── README.md                 # This file
├── Cargo.toml                # Rust package manifest
├── .cargo/
│   └── config.toml           # Cargo configuration for ESP32
├── src/
│   └── main.rs               # Main application entry point (to be implemented)
├── docs/
│   └── issues/               # Detailed issue specifications
│       ├── 01-project-setup.md
│       ├── 02-wifi-initialization.md
│       ├── 03-promiscuous-mode.md
│       ├── 04-deauth-detection.md
│       ├── 05-pushover-integration.md
│       ├── 06-configuration.md
│       ├── 07-error-handling.md
│       └── 08-testing.md
└── build.rs                  # Build script (if needed)
```

## Quick Start (Post-Implementation)

Once development is complete, the workflow will be:

```bash
# 1. Install Rust ESP toolchain
cargo install espup
espup install

# 2. Source the environment
source ~/export-esp.sh

# 3. Configure settings (create config.toml in project root)
# See Issue 06 for configuration format

# 4. Build and flash to ESP32
cargo espflash flash --release --monitor

# 5. Monitor logs
# Logs will appear in serial monitor
```

## Configuration Example

Configuration will be embedded or stored in NVS (Non-Volatile Storage). Example structure:

```toml
[wifi]
ssid = "YourNetworkSSID"
password = "YourNetworkPassword"
target_essid = "NetworkToMonitor"

[pushover]
user_key = "your_user_key_here"
api_token = "your_api_token_here"

[detection]
notification_cooldown_seconds = 60
deauth_threshold = 3
```

## Technical Architecture

### Core Components

1. **WiFi Driver**: ESP-IDF WiFi driver with promiscuous mode enabled
2. **Frame Parser**: Parse 802.11 management frames to identify deauth packets
3. **Detection Logic**: Filter frames by target ESSID and track deauth events
4. **HTTP Client**: HTTPS client for Pushover API communication
5. **Configuration Manager**: Store and retrieve configuration from NVS
6. **Logger**: Output debug and operational information

### Key Dependencies (Expected)

- `esp-idf-svc`: ESP-IDF services for Rust
- `esp-idf-hal`: Hardware abstraction layer
- `embedded-svc`: Embedded services traits
- `log`: Logging facade
- `serde`: Serialization/deserialization for configuration
- `reqwest` or `esp-idf-sys`: HTTP client functionality

## Resources & References

### ESP32 Rust Development
- [esp-rs GitHub Organization](https://github.com/esp-rs)
- [Rust on ESP Book](https://esp-rs.github.io/book/)
- [esp-idf-svc Documentation](https://docs.rs/esp-idf-svc/)
- [ESP32 Promiscuous Mode](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-reference/network/esp_wifi.html#_CPPv425esp_wifi_set_promiscuous14wifi_promiscuous_filter_t)

### WiFi Frame Analysis
- [802.11 Frame Format](https://en.wikipedia.org/wiki/802.11_Frame_Types)
- [Deauthentication Attack Overview](https://www.wifi-professionals.com/2019/01/4-way-handshake)
- [WiFi Management Frames](https://mrncciew.com/2014/10/08/802-11-mgmt-deauth-disassociation-frames/)

### Pushover API
- [Pushover API Documentation](https://pushover.net/api)
- [Pushover Message Priority](https://pushover.net/api#priority)

## Security Considerations

- **Store credentials securely**: Use ESP32 NVS encryption for sensitive data
- **HTTPS only**: Always use encrypted connections for Pushover API
- **Rate limiting**: Implement notification cooldown to prevent alert spam
- **Legal compliance**: Only monitor networks you own or have authorization to monitor

## Contributing

Contributions are welcome! Please:

1. Review existing issues before starting work
2. Follow the established code style
3. Add tests for new functionality
4. Update documentation as needed

## License

This project is licensed under the MIT License - see the [LICENSE](../LICENSE) file for details.

## Acknowledgments

- Based on the Python deauth_detector project in this repository
- Built with the excellent esp-rs ecosystem
- Inspired by the need for low-power, dedicated WiFi monitoring devices

## Status

🚧 **Project Status**: Planning & Scaffolding Phase

This project is currently in the planning stage. The folder structure and issue-based roadmap are established, but functional implementation has not yet begun. Follow the issues in `docs/issues/` to track development progress.
