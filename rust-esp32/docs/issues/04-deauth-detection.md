# Issue 04: Deauth Frame Detection Logic

## Goal

Implement parsing and detection of 802.11 deauthentication frames targeting specific ESSIDs.

## Description

This issue implements the core detection logic for identifying deauthentication frames in captured 802.11 traffic. It includes parsing the frame structure, extracting relevant fields (BSSID, destination, reason code), and matching against target ESSIDs. The implementation should minimize false positives while reliably detecting genuine deauth attacks.

## Priority

**Critical** - Core functionality of the deauth detector.

## Acceptance Criteria

- [ ] 802.11 management frame header correctly parsed
- [ ] Deauthentication frames identified by frame type and subtype
- [ ] BSSID (AP MAC address) extracted from frames
- [ ] Destination MAC address extracted (target of deauth)
- [ ] Deauth reason code parsed and logged
- [ ] Target ESSID matched against detected deauth frames
- [ ] Detection threshold implemented (multiple deauths trigger alert)
- [ ] Rate limiting prevents alert spam
- [ ] Statistics tracked (total deauths, deauths per ESSID)
- [ ] False positives minimized (legitimate disconnections vs attacks)
- [ ] Frame parsing handles unaligned memory access safely
- [ ] BSSID cache uses lock-free or safe concurrency patterns

## Implementation Notes

### Step 1: Define 802.11 Frame Structures

Create frame parsing structures:

```rust
// 802.11 Management Frame Header
#[repr(C, packed)]
struct Ieee80211MgmtHeader {
    frame_control: u16,
    duration: u16,
    da: [u8; 6],        // Destination address
    sa: [u8; 6],        // Source address (transmitter)
    bssid: [u8; 6],     // BSSID (AP MAC)
    sequence_control: u16,
}

// Deauth frame has header + reason code (2 bytes)
#[repr(C, packed)]
struct Ieee80211DeauthFrame {
    header: Ieee80211MgmtHeader,
    reason_code: u16,
}

// Frame Control field bit layout
const FC_TYPE_MGMT: u16 = 0x00;
const FC_SUBTYPE_DEAUTH: u16 = 0xC0;

fn is_deauth_frame(frame_control: u16) -> bool {
    let frame_type = frame_control & 0x0C;
    let frame_subtype = frame_control & 0xF0;
    
    frame_type == FC_TYPE_MGMT && frame_subtype == FC_SUBTYPE_DEAUTH
}
```

### Step 2: Parse Deauth Frames (Safe Implementation)

**IMPORTANT**: ESP32 may fault on unaligned memory access. Never cast raw pointers to packed structs. Use byte-by-byte parsing instead:

```rust
/// Minimum size for a deauth frame (header + reason code)
const DEAUTH_FRAME_MIN_SIZE: usize = 26; // 24-byte header + 2-byte reason

fn parse_deauth_frame(payload: &[u8]) -> Option<DeauthInfo> {
    // Validate minimum frame size
    if payload.len() < DEAUTH_FRAME_MIN_SIZE {
        return None;
    }

    // Parse frame control (bytes 0-1, little-endian)
    let frame_control = u16::from_le_bytes([payload[0], payload[1]]);

    if !is_deauth_frame(frame_control) {
        return None;
    }

    // Parse addresses using safe byte slicing
    // Duration: bytes 2-3 (skip)
    // Destination Address (DA): bytes 4-9
    // Source Address (SA): bytes 10-15
    // BSSID: bytes 16-21
    // Sequence Control: bytes 22-23 (skip)
    // Reason Code: bytes 24-25

    let mut destination = [0u8; 6];
    let mut source = [0u8; 6];
    let mut bssid = [0u8; 6];

    destination.copy_from_slice(&payload[4..10]);
    source.copy_from_slice(&payload[10..16]);
    bssid.copy_from_slice(&payload[16..22]);

    // Parse reason code (bytes 24-25, little-endian)
    let reason_code = u16::from_le_bytes([payload[24], payload[25]]);

    Some(DeauthInfo {
        bssid,
        destination,
        source,
        reason_code,
        timestamp: std::time::SystemTime::now(),
    })
}

// Alternative: If you must use structs, use read_unaligned
fn parse_deauth_frame_unaligned(payload: &[u8]) -> Option<DeauthInfo> {
    if payload.len() < std::mem::size_of::<Ieee80211DeauthFrame>() {
        return None;
    }

    // Use read_unaligned for safe unaligned access
    let frame = unsafe {
        std::ptr::read_unaligned(payload.as_ptr() as *const Ieee80211DeauthFrame)
    };

    let frame_control = u16::from_le(frame.header.frame_control);

    if !is_deauth_frame(frame_control) {
        return None;
    }

    Some(DeauthInfo {
        bssid: frame.header.bssid,
        destination: frame.header.da,
        source: frame.header.sa,
        reason_code: u16::from_le(frame.reason_code),
        timestamp: std::time::SystemTime::now(),
    })
}

#[derive(Debug, Clone)]
struct DeauthInfo {
    bssid: [u8; 6],
    destination: [u8; 6],
    source: [u8; 6],
    reason_code: u16,
    timestamp: std::time::SystemTime,
}

impl DeauthInfo {
    fn format_mac(mac: &[u8; 6]) -> String {
        format!(
            "{:02X}:{:02X}:{:02X}:{:02X}:{:02X}:{:02X}",
            mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]
        )
    }
    
    fn log(&self) {
        log::info!(
            "Deauth detected - BSSID: {}, Dest: {}, Reason: {}",
            Self::format_mac(&self.bssid),
            Self::format_mac(&self.destination),
            self.reason_code
        );
    }
}
```

### Step 3: ESSID Matching (Concurrency-Safe)

**Design Decision**: There are two approaches for BSSID-to-ESSID matching:

**Option A: Pre-configured target BSSID (Recommended for prototype)**

Skip dynamic ESSID lookup entirely. Configure the target network's BSSID directly:

```rust
/// Pre-configured target BSSID - avoids beacon parsing complexity
/// Find your AP's BSSID with: `iw dev wlan0 link` or router admin page
struct DetectorConfig {
    target_bssid: Option<[u8; 6]>,  // If Some, match by BSSID
    target_essid: Option<String>,   // If Some, match by ESSID (requires beacon cache)
}

fn is_target_network(bssid: &[u8; 6], config: &DetectorConfig) -> bool {
    // Fast path: direct BSSID match
    if let Some(ref target) = config.target_bssid {
        return bssid == target;
    }

    // Slow path: ESSID lookup (requires beacon cache)
    if let Some(ref target_essid) = config.target_essid {
        if let Some(essid) = get_essid_for_bssid(bssid) {
            return essid == *target_essid;
        }
    }

    false
}
```

**Option B: Dynamic ESSID lookup via beacon cache**

If you need ESSID matching, use a thread-safe cache that's updated from the frame processor task (NOT from the promiscuous callback):

```rust
use std::collections::HashMap;
use std::sync::RwLock;

// RwLock allows multiple readers, single writer
// Only updated from frame processor task, never from callback
static BSSID_TO_ESSID: RwLock<HashMap<[u8; 6], String>> = RwLock::new(HashMap::new());

/// Called from frame processor task when a beacon frame is received
fn update_bssid_cache_from_beacon(payload: &[u8]) {
    // Parse beacon frame to extract BSSID and ESSID
    if let Some((bssid, essid)) = parse_beacon_for_essid(payload) {
        // Write lock - blocks readers briefly
        if let Ok(mut cache) = BSSID_TO_ESSID.write() {
            cache.insert(bssid, essid);
        }
    }
}

/// Called during deauth processing - read-only access
fn get_essid_for_bssid(bssid: &[u8; 6]) -> Option<String> {
    // Read lock - multiple concurrent readers allowed
    if let Ok(cache) = BSSID_TO_ESSID.read() {
        cache.get(bssid).cloned()
    } else {
        None
    }
}

/// Parse beacon frame for BSSID and ESSID
fn parse_beacon_for_essid(payload: &[u8]) -> Option<([u8; 6], String)> {
    // Beacon frame structure:
    // Bytes 0-1: Frame control
    // Bytes 4-9: DA (usually broadcast)
    // Bytes 10-15: SA (AP MAC)
    // Bytes 16-21: BSSID
    // Bytes 24+: Fixed parameters (12 bytes), then tagged parameters

    if payload.len() < 38 {  // Minimum beacon size
        return None;
    }

    // Check it's a beacon (subtype 8)
    let frame_control = u16::from_le_bytes([payload[0], payload[1]]);
    let subtype = (frame_control >> 4) & 0x0F;
    if subtype != 8 {
        return None;
    }

    let mut bssid = [0u8; 6];
    bssid.copy_from_slice(&payload[16..22]);

    // Parse tagged parameters starting at byte 36
    // Look for SSID tag (tag number 0)
    let mut pos = 36;
    while pos + 2 <= payload.len() {
        let tag_number = payload[pos];
        let tag_length = payload[pos + 1] as usize;

        if pos + 2 + tag_length > payload.len() {
            break;
        }

        if tag_number == 0 {  // SSID tag
            let ssid_bytes = &payload[pos + 2..pos + 2 + tag_length];
            if let Ok(ssid) = String::from_utf8(ssid_bytes.to_vec()) {
                return Some((bssid, ssid));
            }
        }

        pos += 2 + tag_length;
    }

    None
}
```

**Important Notes:**
- Never call `lock()` or `write()` from the promiscuous callback - it will deadlock
- The RwLock approach allows detection to proceed while beacon cache is being updated
- Cache has bounded size in practice (limited APs in range)
- Consider adding cache expiry for APs that go offline

### Step 4: Detection Threshold and Rate Limiting

Implement threshold-based detection:

```rust
use std::collections::VecDeque;
use std::time::{Duration, SystemTime};

struct DeauthDetector {
    target_essid: String,
    deauth_history: Mutex<VecDeque<SystemTime>>,
    threshold: usize,
    window_seconds: u64,
    last_alert: Mutex<Option<SystemTime>>,
    alert_cooldown: Duration,
}

impl DeauthDetector {
    fn new(target_essid: String, threshold: usize, window_seconds: u64) -> Self {
        Self {
            target_essid,
            deauth_history: Mutex::new(VecDeque::new()),
            threshold,
            window_seconds,
            last_alert: Mutex::new(None),
            alert_cooldown: Duration::from_secs(60),
        }
    }
    
    fn process_deauth(&self, deauth: &DeauthInfo) -> bool {
        // Check if this deauth is for our target network
        if !is_target_network(&deauth.bssid, &self.target_essid) {
            return false;
        }
        
        let now = SystemTime::now();
        let mut history = self.deauth_history.lock().unwrap();
        
        // Add this deauth to history
        history.push_back(now);
        
        // Remove old entries outside the time window
        let cutoff = now - Duration::from_secs(self.window_seconds);
        while let Some(&oldest) = history.front() {
            if oldest < cutoff {
                history.pop_front();
            } else {
                break;
            }
        }
        
        // Check if threshold exceeded
        if history.len() >= self.threshold {
            // Check cooldown period
            let mut last_alert = self.last_alert.lock().unwrap();
            let should_alert = match *last_alert {
                Some(last) => now.duration_since(last).unwrap_or(Duration::ZERO) >= self.alert_cooldown,
                None => true,
            };
            
            if should_alert {
                *last_alert = Some(now);
                log::warn!(
                    "DEAUTH ATTACK DETECTED on {} - {} deauths in {} seconds",
                    self.target_essid,
                    history.len(),
                    self.window_seconds
                );
                return true;
            }
        }
        
        false
    }
}
```

### Step 5: Integration

Update promiscuous callback to use detector:

```rust
static DETECTOR: Lazy<DeauthDetector> = Lazy::new(|| {
    DeauthDetector::new(
        "YourTargetESSID".to_string(),
        3,  // Threshold: 3 deauths
        10, // Within 10 seconds
    )
});

unsafe extern "C" fn promiscuous_rx_cb(
    buf: *mut c_void,
    pkt_type: wifi_promiscuous_pkt_type_t,
) {
    // ... (extract payload as before)
    
    // Parse as deauth frame
    if let Some(deauth) = parse_deauth_frame(payload) {
        deauth.log();
        
        // Check if attack detected
        if DETECTOR.process_deauth(&deauth) {
            // Trigger alert (will be implemented in Issue 05)
            trigger_pushover_alert(&deauth);
        }
    }
}
```

## Testing & Validation

1. **Frame Parsing Test**: Use known deauth frames to verify parsing logic
2. **Detection Test**: Generate test deauth frames and verify detection
3. **Threshold Test**: Verify threshold logic (2 deauths = no alert, 3+ = alert)
4. **Cooldown Test**: Verify alert cooldown prevents spam
5. **ESSID Filtering Test**: Verify only target ESSID triggers alerts
6. **False Positive Test**: Legitimate disconnections should not trigger alerts
7. **Performance Test**: High frame rate should not cause crashes or frame drops

### Test Tools

- **ESP32 Deauther**: Hardware tool to generate test deauth frames
- **aircrack-ng**: `aireplay-ng --deauth` to generate deauth packets
- **scapy**: Python script to craft specific deauth frames for testing

## Troubleshooting

### Common Issues

**Issue**: All frames identified as deauth frames  
**Solution**: Check frame_control byte order and bitmask logic

**Issue**: BSSID never matches target ESSID  
**Solution**: Ensure beacon frames are being parsed to populate BSSID cache

**Issue**: Threshold never triggers  
**Solution**: Check time window logic and SystemTime comparisons

**Issue**: False positives from legitimate disconnects  
**Solution**: Increase threshold or implement burst detection logic

## Resources

- [802.11 Deauth Frame Format](https://mrncciew.com/2014/10/08/802-11-mgmt-deauth-disassociation-frames/)
- [Deauth Reason Codes](https://documentation.meraki.com/MR/Wi-Fi_Basics_and_Best_Practices/802.11_Association%2F%2FAuthentication%2F%2FDeauthentication_Status%2FReason_Codes)
- [WiFi Frame Types](https://en.wikipedia.org/wiki/802.11_Frame_Types)
- [Understanding Deauth Attacks](https://www.aircrack-ng.org/doku.php?id=deauthentication)

## Dependencies

- **Issue 01** (Project Setup) must be completed
- **Issue 02** (WiFi Initialization) must be completed
- **Issue 03** (Promiscuous Mode) must be completed

## Blocks

- **Issue 05** (Pushover Integration) will use detection results

## Estimated Effort

4-6 hours

## Notes

- Deauth frames have type=0 (management), subtype=12 (0xC0 >> 4)
- Common reason codes: 1=Unspecified, 2=Previous auth no longer valid, 3=Deauth leaving, 6=Class 2 frame from non-authenticated station
- Broadcast deauths (DA = FF:FF:FF:FF:FF:FF) are often indicators of attacks
- Some legitimate disconnections will generate deauth frames (device going to sleep, roaming)
- Consider implementing additional heuristics: RSSI analysis, burst detection, blacklist known-good APs
- Frame control field is little-endian, but some 802.11 fields may be big-endian - verify each field
- Channel hopping would allow detecting attacks on multiple channels but increases complexity
- Memory usage should be monitored with the deauth history buffer
- **Always use byte-by-byte parsing or `read_unaligned`** - never cast pointers to packed structs
- For prototype: use direct BSSID matching to avoid beacon parsing complexity

## Background Context

This issue consumes frames from the queue established in Issue 03. The detection logic runs in the frame processor task, which has adequate stack space for complex operations.

**Integration with Issue 03:**
```rust
fn process_frame(frame: &CapturedFrame) {
    // Check for beacon frames - update ESSID cache
    let subtype = (frame.payload[0] >> 4) & 0x0F;
    if subtype == 8 {  // Beacon
        update_bssid_cache_from_beacon(&frame.payload);
        return;
    }

    // Check for deauth frames
    if let Some(deauth) = parse_deauth_frame(&frame.payload) {
        deauth.log();
        if DETECTOR.process_deauth(&deauth) {
            // Trigger alert (Issue 05)
            send_deauth_alert(&deauth, DETECTOR.get_recent_count());
        }
    }
}
```

**Testing Tip:** Use `aireplay-ng --deauth 5 -a <BSSID> wlan0mon` to generate test deauth frames against your own network.
