# Issue 02: ESP32 WiFi Initialization

## Goal

Initialize the ESP32 WiFi subsystem in station mode and establish a connection to the target network.

## Description

This issue focuses on setting up the ESP32 WiFi driver and connecting to a WiFi network. This is a prerequisite for enabling promiscuous mode and capturing WiFi frames in later issues. The implementation should handle connection establishment, disconnection events, and provide status feedback.

## Priority

**High** - Required before promiscuous mode can be enabled.

## Acceptance Criteria

- [ ] WiFi driver initialized with proper configuration
- [ ] ESP32 successfully connects to specified WiFi network
- [ ] Connection status is logged (IP address obtained)
- [ ] Reconnection logic handles temporary disconnections
- [ ] WiFi credentials are configurable (hardcoded for now, see Issue 06 for NVS)
- [ ] Application continues running after WiFi initialization
- [ ] WiFi event handlers properly respond to connection/disconnection events

## Implementation Notes

### Step 1: Initialize WiFi Driver

Add WiFi initialization to `src/main.rs`:

```rust
use esp_idf_svc::{
    eventloop::EspSystemEventLoop,
    hal::prelude::Peripherals,
    wifi::{BlockingWifi, ClientConfiguration, Configuration, EspWifi},
};

fn main() -> anyhow::Result<()> {
    esp_idf_sys::link_patches();
    esp_idf_svc::log::EspLogger::initialize_default();
    
    log::info!("Starting WiFi initialization");
    
    let peripherals = Peripherals::take()?;
    let sys_loop = EspSystemEventLoop::take()?;
    
    // Initialize WiFi
    let mut wifi = BlockingWifi::wrap(
        EspWifi::new(peripherals.modem, sys_loop.clone(), None)?,
        sys_loop,
    )?;
    
    // Configure WiFi
    wifi.set_configuration(&Configuration::Client(ClientConfiguration {
        ssid: "YourSSID".try_into().unwrap(),
        password: "YourPassword".try_into().unwrap(),
        ..Default::default()
    }))?;
    
    // Start WiFi
    wifi.start()?;
    log::info!("WiFi started");
    
    // Connect to network
    wifi.connect()?;
    log::info!("WiFi connected");
    
    // Wait for IP
    wifi.wait_netif_up()?;
    log::info!("WiFi netif up");
    
    let ip_info = wifi.wifi().sta_netif().get_ip_info()?;
    log::info!("IP Address: {:?}", ip_info.ip);
    log::info!("Gateway: {:?}", ip_info.gw);
    
    // Keep application running
    loop {
        std::thread::sleep(std::time::Duration::from_secs(5));
        log::info!("WiFi still connected");
    }
}
```

### Step 2: Update Cargo.toml

Ensure these dependencies are present:

```toml
[dependencies]
anyhow = "1.0"
esp-idf-svc = { version = "0.48", features = ["binstart"] }
esp-idf-hal = "0.43"
esp-idf-sys = { version = "0.34", features = ["binstart"] }
log = "0.4"
```

### Step 3: Add Error Handling

Wrap the WiFi initialization in proper error handling:

```rust
fn wifi_init() -> anyhow::Result<BlockingWifi<EspWifi<'static>>> {
    let peripherals = Peripherals::take()
        .context("Failed to take peripherals")?;
    let sys_loop = EspSystemEventLoop::take()
        .context("Failed to take system event loop")?;
    
    let mut wifi = BlockingWifi::wrap(
        EspWifi::new(peripherals.modem, sys_loop.clone(), None)?,
        sys_loop,
    )?;
    
    wifi.set_configuration(&Configuration::Client(ClientConfiguration {
        ssid: "YourSSID".try_into().unwrap(),
        password: "YourPassword".try_into().unwrap(),
        ..Default::default()
    }))?;
    
    wifi.start()?;
    wifi.connect()?;
    wifi.wait_netif_up()?;
    
    Ok(wifi)
}
```

## Testing & Validation

1. **Compile Test**: Verify project compiles without errors
2. **Flash Test**: Flash to ESP32 hardware
3. **Connection Test**: Verify ESP32 connects to specified WiFi network
4. **Log Verification**: Check serial output shows:
   - "WiFi started"
   - "WiFi connected"
   - "WiFi netif up"
   - IP address assigned by DHCP
5. **Persistence Test**: Ensure connection remains stable for 5+ minutes
6. **Reconnection Test**: Temporarily disable WiFi AP and verify ESP32 reconnects when AP returns

## Troubleshooting

### Common Issues

**Issue**: WiFi connection fails with timeout  
**Solution**: Verify SSID and password are correct, check WiFi AP is 2.4GHz (ESP32 doesn't support 5GHz)

**Issue**: Compilation error about missing features  
**Solution**: Ensure "binstart" feature is enabled in esp-idf-svc dependency

**Issue**: ESP32 resets during WiFi initialization  
**Solution**: May indicate power supply issue, try external power source or better USB cable

**Issue**: Connection succeeds but no IP assigned  
**Solution**: Check DHCP is enabled on router, verify network isn't blocking new devices

## Resources

- [ESP-IDF WiFi Driver API](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-reference/network/esp_wifi.html)
- [esp-idf-svc WiFi Examples](https://github.com/esp-rs/esp-idf-svc/tree/master/examples)
- [ESP32 WiFi Station Mode](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-guides/wifi.html#esp32-wi-fi-station-general-scenario)

## Dependencies

- **Issue 01** (Project Setup) must be completed

## Blocks

- **Issue 03** (Promiscuous Mode) depends on WiFi initialization
- **Issue 05** (Pushover Integration) depends on network connectivity

## Estimated Effort

2-3 hours

## Notes

- ESP32 only supports 2.4GHz WiFi (802.11 b/g/n)
- Station mode is required before enabling promiscuous mode
- WiFi credentials are temporarily hardcoded; Issue 06 will add proper configuration
- Consider implementing a WiFi watchdog timer for production use
- The `BlockingWifi` wrapper simplifies connection management but may be replaced with async in future iterations
- Some ESP32 variants (ESP32-C3, ESP32-S3) may have slightly different WiFi initialization procedures
