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

### Step 2: Parse Deauth Frames

Implement frame parsing in the promiscuous callback:

```rust
fn parse_deauth_frame(payload: &[u8]) -> Option<DeauthInfo> {
    if payload.len() < std::mem::size_of::<Ieee80211DeauthFrame>() {
        return None;
    }
    
    let frame_ptr = payload.as_ptr() as *const Ieee80211DeauthFrame;
    let frame = unsafe { &*frame_ptr };
    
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

### Step 3: ESSID Matching

Implement ESSID lookup via BSSID:

```rust
use std::collections::HashMap;
use std::sync::Mutex;

// Cache of BSSID -> ESSID mappings learned from beacon frames
static BSSID_TO_ESSID: Mutex<HashMap<[u8; 6], String>> = Mutex::new(HashMap::new());

fn update_bssid_cache_from_beacon(payload: &[u8]) {
    // Parse beacon frame to extract BSSID and ESSID
    // (Simplified - actual implementation needs full beacon parsing)
    if let Some(essid) = extract_essid_from_beacon(payload) {
        let bssid = extract_bssid_from_frame(payload);
        let mut cache = BSSID_TO_ESSID.lock().unwrap();
        cache.insert(bssid, essid);
    }
}

fn get_essid_for_bssid(bssid: &[u8; 6]) -> Option<String> {
    let cache = BSSID_TO_ESSID.lock().unwrap();
    cache.get(bssid).cloned()
}

fn is_target_network(bssid: &[u8; 6], target_essid: &str) -> bool {
    if let Some(essid) = get_essid_for_bssid(bssid) {
        essid == target_essid
    } else {
        false
    }
}
```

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
- The 802.11 spec is big-endian for multi-byte fields in management frames
- Channel hopping would allow detecting attacks on multiple channels but increases complexity
- Memory usage should be monitored with the deauth history buffer
