# Issue 08: Testing and Validation

## Goal

Implement comprehensive testing strategy including unit tests, integration tests, and field validation procedures to ensure reliability and correctness.

## Description

This issue focuses on creating a complete testing framework for the deauth detector. While embedded systems present unique testing challenges, we can implement unit tests for business logic, integration tests for component interaction, hardware-in-the-loop tests, and field validation procedures. The goal is to achieve high confidence in the system's reliability before production deployment.

## Priority

**Medium** - Important for production quality, but can be implemented incrementally.

## Acceptance Criteria

- [ ] Unit tests for frame parsing logic
- [ ] Unit tests for deauth detection algorithm
- [ ] Unit tests for configuration validation
- [ ] Mock objects for WiFi and network interfaces
- [ ] Integration tests for component interaction
- [ ] Hardware test procedures documented
- [ ] Field validation checklist created
- [ ] Performance benchmarks established
- [ ] Test coverage measured and documented
- [ ] Continuous integration configured (if applicable)
- [ ] Test utilities for generating test frames
- [ ] Automated test execution script

## Implementation Notes

### Step 1: Unit Tests for Frame Parsing

```rust
#[cfg(test)]
mod tests {
    use super::*;
    
    #[test]
    fn test_deauth_frame_parsing() {
        // Construct a valid deauth frame
        let deauth_frame: Vec<u8> = vec![
            0xC0, 0x00,  // Frame control: Type=Mgmt, Subtype=Deauth
            0x00, 0x00,  // Duration
            0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,  // DA (broadcast)
            0x00, 0x11, 0x22, 0x33, 0x44, 0x55,  // SA
            0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,  // BSSID
            0x00, 0x00,  // Sequence control
            0x07, 0x00,  // Reason code: 7 (Class 3 frame received)
        ];
        
        let result = parse_deauth_frame(&deauth_frame);
        assert!(result.is_some());
        
        let deauth = result.unwrap();
        assert_eq!(deauth.reason_code, 7);
        assert_eq!(deauth.bssid, [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]);
    }
    
    #[test]
    fn test_non_deauth_frame() {
        // Beacon frame (subtype 8)
        let beacon_frame: Vec<u8> = vec![
            0x80, 0x00,  // Frame control: Type=Mgmt, Subtype=Beacon
            0x00, 0x00,  // Duration
            // ... rest of frame
        ];
        
        let result = parse_deauth_frame(&beacon_frame);
        assert!(result.is_none());
    }
    
    #[test]
    fn test_truncated_frame() {
        let short_frame: Vec<u8> = vec![0xC0, 0x00];
        let result = parse_deauth_frame(&short_frame);
        assert!(result.is_none());
    }
}
```

### Step 2: Unit Tests for Detection Logic

```rust
#[cfg(test)]
mod detection_tests {
    use super::*;
    use std::time::{Duration, SystemTime};
    
    #[test]
    fn test_threshold_not_exceeded() {
        let detector = DeauthDetector::new(
            "TestSSID".to_string(),
            3,   // threshold
            10,  // window seconds
        );
        
        let deauth = create_test_deauth();
        
        // Send 2 deauths (below threshold of 3)
        assert_eq!(detector.process_deauth(&deauth), false);
        assert_eq!(detector.process_deauth(&deauth), false);
    }
    
    #[test]
    fn test_threshold_exceeded() {
        let detector = DeauthDetector::new(
            "TestSSID".to_string(),
            3,   // threshold
            10,  // window seconds
        );
        
        let deauth = create_test_deauth();
        
        // Send 3 deauths (meets threshold)
        detector.process_deauth(&deauth);
        detector.process_deauth(&deauth);
        let result = detector.process_deauth(&deauth);
        
        assert_eq!(result, true);
    }
    
    #[test]
    fn test_time_window_expiry() {
        let detector = DeauthDetector::new(
            "TestSSID".to_string(),
            2,   // threshold
            1,   // 1 second window
        );
        
        let deauth = create_test_deauth();
        
        detector.process_deauth(&deauth);
        
        // Wait for window to expire
        std::thread::sleep(Duration::from_secs(2));
        
        // This should not trigger alert (old deauth expired)
        let result = detector.process_deauth(&deauth);
        assert_eq!(result, false);
    }
    
    #[test]
    fn test_alert_cooldown() {
        let detector = DeauthDetector::new(
            "TestSSID".to_string(),
            2,   // threshold
            10,  // window
        );
        
        // Override cooldown for testing
        detector.alert_cooldown = Duration::from_secs(5);
        
        let deauth = create_test_deauth();
        
        // First alert
        detector.process_deauth(&deauth);
        assert_eq!(detector.process_deauth(&deauth), true);
        
        // Immediate retry (should be suppressed)
        detector.process_deauth(&deauth);
        assert_eq!(detector.process_deauth(&deauth), false);
        
        // Wait for cooldown
        std::thread::sleep(Duration::from_secs(6));
        
        // Should alert again
        detector.process_deauth(&deauth);
        assert_eq!(detector.process_deauth(&deauth), true);
    }
    
    fn create_test_deauth() -> DeauthInfo {
        DeauthInfo {
            bssid: [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF],
            destination: [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
            source: [0x11, 0x22, 0x33, 0x44, 0x55, 0x66],
            reason_code: 7,
            timestamp: SystemTime::now(),
        }
    }
}
```

### Step 3: Configuration Tests

```rust
#[cfg(test)]
mod config_tests {
    use super::*;
    
    #[test]
    fn test_valid_config() {
        let config = AppConfig {
            version: 1,
            wifi: WiFiConfig {
                ssid: "TestSSID".to_string(),
                password: "password123".to_string(),
                target_essid: "TargetSSID".to_string(),
            },
            pushover: PushoverConfigData {
                user_key: "test_user_key".to_string(),
                api_token: "test_api_token".to_string(),
                priority: 1,
                device: None,
            },
            detection: DetectionConfig {
                threshold: 3,
                window_seconds: 10,
                cooldown_seconds: 60,
                monitor_channel: Some(6),
            },
        };
        
        assert!(config.validate().is_ok());
    }
    
    #[test]
    fn test_invalid_ssid() {
        let mut config = create_valid_config();
        config.wifi.ssid = "".to_string();
        
        assert!(config.validate().is_err());
    }
    
    #[test]
    fn test_invalid_channel() {
        let mut config = create_valid_config();
        config.detection.monitor_channel = Some(15);  // Invalid channel
        
        assert!(config.validate().is_err());
    }
    
    #[test]
    fn test_invalid_priority() {
        let mut config = create_valid_config();
        config.pushover.priority = 10;  // Out of range
        
        assert!(config.validate().is_err());
    }
}
```

### Step 4: Mock Objects for Testing

```rust
#[cfg(test)]
pub struct MockPushoverClient {
    pub sent_messages: Arc<Mutex<Vec<(String, String)>>>,
    pub should_fail: bool,
}

#[cfg(test)]
impl MockPushoverClient {
    pub fn new() -> Self {
        Self {
            sent_messages: Arc::new(Mutex::new(Vec::new())),
            should_fail: false,
        }
    }
    
    pub fn send_notification(&self, title: &str, message: &str) -> Result<()> {
        if self.should_fail {
            return Err(DeauthDetectorError::PushoverApi(
                "Mock failure".to_string()
            ));
        }
        
        self.sent_messages.lock().unwrap().push(
            (title.to_string(), message.to_string())
        );
        Ok(())
    }
    
    pub fn get_sent_count(&self) -> usize {
        self.sent_messages.lock().unwrap().len()
    }
}
```

### Step 5: Integration Test Example

```rust
#[cfg(test)]
mod integration_tests {
    use super::*;
    
    #[test]
    fn test_end_to_end_detection_flow() {
        // Setup
        let detector = DeauthDetector::new("TestSSID".to_string(), 3, 10);
        let mock_pushover = MockPushoverClient::new();
        
        // Simulate deauth frames
        let deauth = create_test_deauth();
        
        for i in 0..5 {
            let should_alert = detector.process_deauth(&deauth);
            
            if should_alert {
                let _ = mock_pushover.send_notification(
                    "Test Alert",
                    "Deauth detected"
                );
            }
        }
        
        // Verify alert was sent
        assert_eq!(mock_pushover.get_sent_count(), 1);
    }
}
```

### Step 6: Hardware Test Procedures

Create `docs/testing/hardware-tests.md`:

```markdown
# Hardware Testing Procedures

## Pre-Deployment Tests

### 1. Flash and Boot Test
- [ ] Flash firmware to ESP32
- [ ] Verify device boots without errors
- [ ] Check serial output for initialization messages

### 2. WiFi Connectivity Test
- [ ] Configure WiFi credentials
- [ ] Verify connection to target network
- [ ] Check IP address assignment
- [ ] Verify connection persists for 30+ minutes

### 3. Promiscuous Mode Test
- [ ] Enable promiscuous mode
- [ ] Generate WiFi traffic on network
- [ ] Verify frames are captured (check logs)
- [ ] Monitor for frame drops

### 4. Deauth Detection Test
- [ ] Use aircrack-ng to send test deauth:
  `aireplay-ng --deauth 10 -a <BSSID> wlan0mon`
- [ ] Verify detection in logs
- [ ] Confirm threshold logic works correctly

### 5. Pushover Alert Test
- [ ] Configure Pushover credentials
- [ ] Trigger test alert
- [ ] Verify notification received on mobile device
- [ ] Check message content and formatting

### 6. Configuration Persistence Test
- [ ] Update configuration via serial
- [ ] Power cycle device
- [ ] Verify configuration retained

### 7. Long-Duration Stability Test
- [ ] Run device for 24+ hours
- [ ] Monitor for crashes or memory leaks
- [ ] Check watchdog didn't trigger
- [ ] Verify continuous operation

### 8. Error Recovery Test
- [ ] Disconnect WiFi AP temporarily
- [ ] Verify automatic reconnection
- [ ] Block Pushover API (firewall)
- [ ] Verify graceful handling and retry

## Performance Benchmarks

- Frame capture rate: ____ fps
- Detection latency: ____ ms
- Alert delivery time: ____ seconds
- Free heap after 24h: ____ bytes
- Average power consumption: ____ mA
```

### Step 7: Test Utilities

Create test frame generator:

```rust
#[cfg(test)]
pub fn generate_deauth_frame(
    bssid: [u8; 6],
    destination: [u8; 6],
    reason: u16,
) -> Vec<u8> {
    let mut frame = Vec::new();
    
    // Frame control
    frame.extend_from_slice(&[0xC0, 0x00]);
    
    // Duration
    frame.extend_from_slice(&[0x00, 0x00]);
    
    // Addresses
    frame.extend_from_slice(&destination);
    frame.extend_from_slice(&bssid);  // SA
    frame.extend_from_slice(&bssid);  // BSSID
    
    // Sequence control
    frame.extend_from_slice(&[0x00, 0x00]);
    
    // Reason code
    frame.extend_from_slice(&reason.to_le_bytes());
    
    frame
}
```

### Step 8: Test Execution Script

Create `test.sh`:

**IMPORTANT**: Unit tests run on the HOST machine (x86_64/aarch64), not on ESP32. The ESP32 build cannot execute tests - it can only verify compilation.

```bash
#!/bin/bash
set -e  # Exit on first error

echo "========================================"
echo "Deauth Detector Test Suite"
echo "========================================"

# Detect host target
HOST_TARGET=$(rustc -vV | grep host | awk '{print $2}')
echo "Host target: $HOST_TARGET"

# Step 1: Run unit tests on HOST (not ESP32)
echo ""
echo "Step 1: Running unit tests on host..."
echo "--------------------------------------"
# Tests must run on host - ESP32 target cannot execute tests
cargo test --lib --target "$HOST_TARGET"

# Step 2: Run integration tests on HOST
echo ""
echo "Step 2: Running integration tests on host..."
echo "--------------------------------------"
cargo test --tests --target "$HOST_TARGET"

# Step 3: Check code formatting
echo ""
echo "Step 3: Checking code formatting..."
echo "--------------------------------------"
cargo fmt -- --check

# Step 4: Run clippy linter (on host target first for faster feedback)
echo ""
echo "Step 4: Running clippy linter..."
echo "--------------------------------------"
cargo clippy --target "$HOST_TARGET" -- -D warnings

# Step 5: Verify ESP32 build compiles (cannot run tests on ESP32)
echo ""
echo "Step 5: Building for ESP32 (compile check only)..."
echo "--------------------------------------"
# Source ESP environment if available
if [ -f "$HOME/export-esp.sh" ]; then
    source "$HOME/export-esp.sh"
fi

cargo build --release --target xtensa-esp32-espidf

echo ""
echo "========================================"
echo "All tests completed successfully!"
echo "========================================"
echo ""
echo "Next steps:"
echo "  - Flash to hardware: cargo espflash flash --monitor"
echo "  - Run hardware tests: see docs/testing/hardware-tests.md"
```

**Makefile alternative** (create `Makefile`):

```makefile
.PHONY: test test-unit test-integration build-esp32 lint fmt check all

HOST_TARGET := $(shell rustc -vV | grep host | awk '{print $$2}')

all: check test build-esp32

test: test-unit test-integration

test-unit:
	@echo "Running unit tests on host..."
	cargo test --lib --target $(HOST_TARGET)

test-integration:
	@echo "Running integration tests on host..."
	cargo test --tests --target $(HOST_TARGET)

build-esp32:
	@echo "Building for ESP32..."
	cargo build --release --target xtensa-esp32-espidf

lint:
	@echo "Running clippy..."
	cargo clippy --target $(HOST_TARGET) -- -D warnings

fmt:
	@echo "Checking formatting..."
	cargo fmt -- --check

check: fmt lint
```

Usage: `make test` or `make all`

## Testing & Validation

1. **Unit Test Coverage**: Aim for >80% coverage on business logic
2. **Integration Tests**: Verify component interaction
3. **Hardware Tests**: Complete all hardware test procedures
4. **Performance Tests**: Measure and document performance metrics
5. **Stress Tests**: Run under high load (many frames, rapid deauths)
6. **Field Tests**: Deploy in real environment for 1+ week
7. **Recovery Tests**: Verify all error recovery paths

## Troubleshooting

### Common Issues

**Issue**: Tests fail on ESP32 but pass on host  
**Solution**: Some tests may need #[cfg(not(target_os = "esp-idf"))]

**Issue**: Integration tests timeout  
**Solution**: Increase test timeout or make tests more focused

**Issue**: Cannot run tests on hardware  
**Solution**: Use test fixtures and mocks for hardware-dependent code

**Issue**: Async test issues  
**Solution**: Ensure proper async runtime configured for ESP32

## Resources

- [Rust Testing Documentation](https://doc.rust-lang.org/book/ch11-00-testing.html)
- [cargo-test Documentation](https://doc.rust-lang.org/cargo/commands/cargo-test.html)
- [Embedded Testing Strategies](https://docs.rust-embedded.org/book/start/hardware.html)
- [ESP32 Test Framework](https://github.com/esp-rs/esp-idf-hal/tree/master/examples)

## Dependencies

- **Issue 01-07**: All previous issues should be substantially complete

## Blocks

None - this is validation of existing functionality.

## Estimated Effort

5-8 hours for initial test suite, ongoing maintenance

## Notes

- Not all code can be easily unit tested on host (hardware-specific code)
- Consider using feature flags to enable mock implementations
- Hardware-in-the-loop (HIL) testing is ideal but complex to set up
- Maintain a physical test setup with controlled WiFi environment
- Document expected values for all benchmarks
- Consider implementing automated field testing with telemetry
- Test coverage tools may not work perfectly with embedded Rust
- Some tests may need to run only on ESP32 hardware
- Consider implementing a test mode that cycles through scenarios automatically
- Keep test data sets small to fit in ESP32 memory
- Performance tests should run on actual hardware, not simulator

## Background Context

**Testing Architecture:**

```
┌─────────────────────────────────────────────────────────────┐
│                    Test Environment                          │
├─────────────────────────────────────────────────────────────┤
│  HOST (x86_64/aarch64)           │  ESP32 Hardware          │
│  ─────────────────────           │  ─────────────────       │
│  • Unit tests (cargo test)       │  • Integration tests     │
│  • Frame parsing logic           │  • WiFi functionality    │
│  • Detection algorithms          │  • Promiscuous mode      │
│  • Configuration validation      │  • Pushover API calls    │
│  • Mock-based HTTP tests         │  • Performance metrics   │
│                                  │  • Long-duration tests   │
└─────────────────────────────────────────────────────────────┘
```

**Conditional Compilation for Tests:**

Use `#[cfg]` attributes to handle platform-specific code:

```rust
// Code that only compiles/runs on ESP32
#[cfg(target_os = "espidf")]
fn esp32_specific_function() {
    // Uses ESP32-specific APIs
}

// Mock version for host testing
#[cfg(not(target_os = "espidf"))]
fn esp32_specific_function() {
    // Mock implementation for tests
}

// Tests that should NOT run on ESP32
#[cfg(test)]
#[cfg(not(target_os = "espidf"))]
mod tests {
    #[test]
    fn test_frame_parsing() {
        // This test runs on host only
    }
}
```

**Why Tests Run on Host:**
1. ESP32 cannot execute test binaries directly
2. Host testing provides faster iteration cycles
3. Business logic (parsing, detection) is platform-independent
4. Hardware-specific code is tested manually on device
