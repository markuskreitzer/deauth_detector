# Issue 03: Promiscuous Mode and Frame Capture

## Goal

Enable WiFi promiscuous mode on the ESP32 to capture raw 802.11 frames, including management frames like deauthentication packets.

## Description

This issue implements the core packet capture functionality by enabling promiscuous mode on the ESP32's WiFi hardware. In promiscuous mode, the WiFi chip receives all frames it can detect, not just those destined for its own MAC address. This is essential for detecting deauthentication attacks targeting other devices on the network.

## Priority

**High** - Core functionality for deauth detection.

## Acceptance Criteria

- [ ] Promiscuous mode successfully enabled on ESP32 WiFi interface
- [ ] Promiscuous callback registered and receiving frame data
- [ ] Raw 802.11 frames captured and logged
- [ ] Frame metadata extracted (RSSI, channel, timestamp, length)
- [ ] Management frames identified and separated from data frames
- [ ] No significant frame drops under normal load
- [ ] Promiscuous mode can be enabled/disabled without crashing
- [ ] Frame buffer properly handled to prevent memory leaks

## Implementation Notes

### Step 1: Enable Promiscuous Mode

Add promiscuous mode setup after WiFi initialization:

```rust
use esp_idf_sys::{
    esp, esp_wifi_set_promiscuous, esp_wifi_set_promiscuous_rx_cb,
    wifi_promiscuous_pkt_t, wifi_promiscuous_pkt_type_t,
};
use std::ffi::c_void;

// Promiscuous mode callback
unsafe extern "C" fn promiscuous_rx_cb(
    buf: *mut c_void,
    pkt_type: wifi_promiscuous_pkt_type_t,
) {
    if buf.is_null() {
        return;
    }
    
    let pkt = buf as *const wifi_promiscuous_pkt_t;
    let rx_ctrl = (*pkt).rx_ctrl;
    
    // Extract frame data
    let payload_len = rx_ctrl.sig_len as usize;
    let payload_ptr = &(*pkt).payload as *const u8;
    let payload = std::slice::from_raw_parts(payload_ptr, payload_len);
    
    // Log basic frame info
    log::debug!(
        "Frame captured - Type: {:?}, Length: {}, RSSI: {}, Channel: {}",
        pkt_type,
        payload_len,
        rx_ctrl.rssi,
        rx_ctrl.channel
    );
    
    // Process frame (will be expanded in Issue 04)
    process_frame(payload, &rx_ctrl);
}

fn process_frame(payload: &[u8], rx_ctrl: &esp_idf_sys::wifi_pkt_rx_ctrl_t) {
    // Placeholder - will be implemented in Issue 04
    if payload.len() > 0 {
        log::trace!("Processing frame of {} bytes", payload.len());
    }
}

fn enable_promiscuous_mode() -> anyhow::Result<()> {
    unsafe {
        // Set promiscuous callback
        esp!(esp_wifi_set_promiscuous_rx_cb(Some(promiscuous_rx_cb)))?;
        
        // Enable promiscuous mode
        esp!(esp_wifi_set_promiscuous(true))?;
        
        log::info!("Promiscuous mode enabled");
    }
    Ok(())
}
```

### Step 2: Configure Promiscuous Filter

Set up filtering to capture only management frames initially:

```rust
use esp_idf_sys::{
    esp_wifi_set_promiscuous_filter,
    wifi_promiscuous_filter_t,
    wifi_promiscuous_filter_type_t,
};

fn configure_promiscuous_filter() -> anyhow::Result<()> {
    let filter = wifi_promiscuous_filter_t {
        filter_mask: (wifi_promiscuous_filter_type_t::WIFI_PROMIS_FILTER_MASK_MGMT 
                    | wifi_promiscuous_filter_type_t::WIFI_PROMIS_FILTER_MASK_CTRL) as u32,
    };
    
    unsafe {
        esp!(esp_wifi_set_promiscuous_filter(&filter as *const _))?;
    }
    
    log::info!("Promiscuous filter configured for management and control frames");
    Ok(())
}
```

### Step 3: Channel Management

Optionally set a specific channel to monitor:

```rust
use esp_idf_sys::{esp_wifi_set_channel, wifi_second_chan_t};

fn set_wifi_channel(primary: u8) -> anyhow::Result<()> {
    unsafe {
        esp!(esp_wifi_set_channel(
            primary,
            wifi_second_chan_t::WIFI_SECOND_CHAN_NONE
        ))?;
    }
    log::info!("WiFi channel set to {}", primary);
    Ok(())
}
```

### Step 4: Frame Statistics

Add statistics tracking for monitoring:

```rust
use std::sync::atomic::{AtomicU64, Ordering};

static FRAME_COUNT: AtomicU64 = AtomicU64::new(0);
static MGMT_FRAME_COUNT: AtomicU64 = AtomicU64::new(0);

fn print_statistics() {
    log::info!(
        "Statistics - Total frames: {}, Management frames: {}",
        FRAME_COUNT.load(Ordering::Relaxed),
        MGMT_FRAME_COUNT.load(Ordering::Relaxed)
    );
}
```

### Step 5: Integration

Update main.rs to enable promiscuous mode after WiFi connection:

```rust
fn main() -> anyhow::Result<()> {
    // ... (previous WiFi initialization code)
    
    // Enable promiscuous mode
    configure_promiscuous_filter()?;
    enable_promiscuous_mode()?;
    
    log::info!("Deauth detector running in promiscuous mode");
    
    // Print statistics periodically
    loop {
        std::thread::sleep(std::time::Duration::from_secs(10));
        print_statistics();
    }
}
```

## Testing & Validation

1. **Enable Test**: Verify promiscuous mode enables without errors
2. **Capture Test**: Confirm frames are being received in callback
3. **Frame Count Test**: Generate WiFi traffic (browse web, ping) and verify frame counter increases
4. **Filter Test**: Verify management frames are captured (use WiFi analyzer to generate traffic)
5. **Performance Test**: Monitor for frame drops or memory issues over extended period (30+ minutes)
6. **Channel Test**: Set different channels (1-13) and verify capture works on each
7. **Disable Test**: Disable promiscuous mode and verify no frames are captured

## Troubleshooting

### Common Issues

**Issue**: No frames captured in promiscuous mode  
**Solution**: Verify promiscuous mode enabled successfully, check filter configuration

**Issue**: ESP32 crashes when enabling promiscuous mode  
**Solution**: Ensure WiFi is properly initialized first, check stack size

**Issue**: Very high frame rate causes buffer overflow  
**Solution**: Implement frame processing queue or increase callback processing speed

**Issue**: Only seeing data frames, no management frames  
**Solution**: Verify promiscuous filter includes MGMT frames

**Issue**: Frames captured on wrong channel  
**Solution**: ESP32 may switch channels when connected, consider disconnecting in station mode

## Resources

- [ESP32 Promiscuous Mode API](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-reference/network/esp_wifi.html#_CPPv425esp_wifi_set_promiscuous14wifi_promiscuous_filter_t)
- [802.11 Frame Format](https://en.wikipedia.org/wiki/802.11_Frame_Types)
- [ESP-IDF WiFi Sniffer Example](https://github.com/espressif/esp-idf/tree/master/examples/wifi/wifi_sniffer)
- [WiFi Frame Types Explained](https://mrncciew.com/2014/10/08/802-11-mgmt-beacon-frame/)

## Dependencies

- **Issue 01** (Project Setup) must be completed
- **Issue 02** (WiFi Initialization) must be completed

## Blocks

- **Issue 04** (Deauth Detection) depends on frame capture

## Estimated Effort

3-5 hours

## Notes

- Promiscuous mode has significant performance implications; careful buffer management is critical
- ESP32 can capture frames on a single channel at a time; channel hopping requires additional implementation
- When in station mode, ESP32 may automatically switch channels based on AP
- Management frames include: Beacon, Probe Request/Response, Association Request/Response, Deauthentication, Disassociation
- Consider implementing a ring buffer for frame processing if callback processing is slow
- Frame payload includes the full 802.11 frame including headers
- RSSI values can be used to estimate distance and filter nearby attacks
- Promiscuous mode increases power consumption
- Some ESP32 variants may have different frame buffer sizes
