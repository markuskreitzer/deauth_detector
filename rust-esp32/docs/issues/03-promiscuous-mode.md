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
- [ ] Frame processing moved out of callback via queue (prevents watchdog resets)
- [ ] Callback performs minimal work (copy to queue only)

## Implementation Notes

### Step 1: Frame Processing Architecture (Critical)

**IMPORTANT**: The promiscuous callback runs in the WiFi driver's task context with a limited stack (~3KB). Heavy processing in the callback will cause:
- Watchdog timer resets
- Missed frames
- System instability

**Solution**: Use a queue to move frame data out of the callback for processing in the main task.

```rust
use std::sync::mpsc::{self, Sender, Receiver};
use std::sync::Mutex;

// Frame data structure for queue
#[derive(Clone)]
pub struct CapturedFrame {
    pub payload: Vec<u8>,
    pub rssi: i8,
    pub channel: u8,
    pub timestamp: u64,
    pub frame_type: u8,
}

// Global sender for the promiscuous callback
// Using Option<Mutex<Sender>> because callback is C FFI
static FRAME_SENDER: Mutex<Option<Sender<CapturedFrame>>> = Mutex::new(None);

pub fn init_frame_queue() -> Receiver<CapturedFrame> {
    let (tx, rx) = mpsc::channel();
    *FRAME_SENDER.lock().unwrap() = Some(tx);
    rx
}
```

### Step 2: Minimal Callback Implementation

The callback should ONLY copy data and send to queue:

```rust
use esp_idf_sys::{
    esp, esp_wifi_set_promiscuous, esp_wifi_set_promiscuous_rx_cb,
    wifi_promiscuous_pkt_t, wifi_promiscuous_pkt_type_t,
    esp_timer_get_time,
};
use std::ffi::c_void;

// Promiscuous mode callback - KEEP THIS MINIMAL
unsafe extern "C" fn promiscuous_rx_cb(
    buf: *mut c_void,
    pkt_type: wifi_promiscuous_pkt_type_t,
) {
    if buf.is_null() {
        return;
    }

    let pkt = buf as *const wifi_promiscuous_pkt_t;
    let rx_ctrl = (*pkt).rx_ctrl;

    // Quick filter: only process management frames (type 0)
    // This reduces queue pressure significantly
    let payload_len = rx_ctrl.sig_len as usize;
    if payload_len < 2 {
        return;
    }

    let payload_ptr = &(*pkt).payload as *const u8;
    let payload = std::slice::from_raw_parts(payload_ptr, payload_len);

    // Check frame type (first byte, bits 2-3)
    let frame_type = (payload[0] & 0x0C) >> 2;
    if frame_type != 0 {
        // Not a management frame, skip
        return;
    }

    // Copy payload to owned buffer (required - original buffer is reused)
    let frame = CapturedFrame {
        payload: payload.to_vec(),
        rssi: rx_ctrl.rssi as i8,
        channel: rx_ctrl.channel as u8,
        timestamp: esp_timer_get_time() as u64,
        frame_type: payload[0],
    };

    // Send to queue - non-blocking, drop if full
    if let Ok(guard) = FRAME_SENDER.try_lock() {
        if let Some(ref sender) = *guard {
            let _ = sender.send(frame); // Ignore errors (queue full)
        }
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

### Step 3: Frame Processing Task

Process frames in a separate task with adequate stack:

```rust
use std::thread;

fn start_frame_processor(rx: Receiver<CapturedFrame>) {
    // Spawn with adequate stack size for processing
    thread::Builder::new()
        .name("frame_processor".into())
        .stack_size(8192)  // 8KB stack for frame processing
        .spawn(move || {
            log::info!("Frame processor task started");

            for frame in rx {
                process_frame(&frame);

                // Update statistics
                FRAME_COUNT.fetch_add(1, Ordering::Relaxed);
            }

            log::warn!("Frame processor task ended");
        })
        .expect("Failed to spawn frame processor");
}

fn process_frame(frame: &CapturedFrame) {
    // Log basic frame info (debug level to avoid log spam)
    log::debug!(
        "Frame: type=0x{:02X}, len={}, RSSI={}, ch={}",
        frame.frame_type,
        frame.payload.len(),
        frame.rssi,
        frame.channel
    );

    // Detailed processing moved to Issue 04
    // This is where deauth detection will happen
}
```

### Step 4: Configure Promiscuous Filter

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

### Step 5: Channel Management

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

### Step 6: Frame Statistics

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

### Step 7: Integration

Update main.rs to enable promiscuous mode with queue-based processing:

```rust
fn main() -> anyhow::Result<()> {
    esp_idf_sys::link_patches();
    esp_idf_svc::log::EspLogger::initialize_default();

    log::info!("Starting Deauth Detector");

    // Initialize WiFi (Issue 02)
    let wifi = init_wifi()?;

    // Initialize NTP (Issue 02)
    let _sntp = init_ntp()?;

    // Initialize frame queue BEFORE enabling promiscuous mode
    let frame_rx = init_frame_queue();

    // Start frame processor task
    start_frame_processor(frame_rx);

    // Configure and enable promiscuous mode
    configure_promiscuous_filter()?;
    enable_promiscuous_mode()?;

    log::info!("Deauth detector running in promiscuous mode");

    // Main loop: print statistics and feed watchdog
    loop {
        std::thread::sleep(std::time::Duration::from_secs(10));
        print_statistics();

        // Check heap health
        let free_heap = unsafe {
            esp_idf_sys::heap_caps_get_free_size(esp_idf_sys::MALLOC_CAP_8BIT)
        };
        if free_heap < 10_000 {
            log::warn!("Low heap warning: {} bytes free", free_heap);
        }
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

- **CRITICAL**: Never do heavy processing in the promiscuous callback - use the queue architecture
- The callback runs in WiFi task context with ~3KB stack - overflow causes silent crashes
- Promiscuous mode has significant performance implications; careful buffer management is critical
- ESP32 can capture frames on a single channel at a time; channel hopping requires additional implementation
- When in station mode, ESP32 may automatically switch channels based on AP
- Management frames include: Beacon, Probe Request/Response, Association Request/Response, Deauthentication, Disassociation
- Frame payload includes the full 802.11 frame including headers
- RSSI values can be used to estimate distance and filter nearby attacks
- Promiscuous mode increases power consumption
- Some ESP32 variants may have different frame buffer sizes
- Use `try_lock()` in the callback to avoid blocking - it's better to drop frames than deadlock
- Monitor queue depth to detect if processing can't keep up with capture rate

## Background Context

This issue builds on Issue 02 (WiFi Initialization) and provides the foundation for Issue 04 (Deauth Detection). The queue architecture established here is critical - Issue 04's detection logic will consume frames from this queue.

**Data Flow:**
```
WiFi Hardware → Promiscuous Callback → Frame Queue → Frame Processor Task → Detection Logic (Issue 04)
```
