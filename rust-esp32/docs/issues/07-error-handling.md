# Issue 07: Error Handling and Logging

## Goal

Implement comprehensive error handling, logging, and diagnostic capabilities for production deployment.

## Description

This issue focuses on making the application robust and maintainable by implementing proper error handling patterns, structured logging, panic handlers, watchdog timers, and diagnostic tools. The goal is to ensure the device can recover from errors gracefully and provide useful information for debugging issues in the field.

## Priority

**Medium** - Critical for production, but functional code can work with basic error handling.

## Acceptance Criteria

- [ ] Structured logging with multiple log levels (trace, debug, info, warn, error)
- [ ] Log output includes timestamps and module information
- [ ] Custom panic handler prevents device lockup
- [ ] Watchdog timer configured to reset on hangs
- [ ] Error types defined for different failure modes
- [ ] Result types used consistently throughout codebase
- [ ] Network errors handled gracefully with retries
- [ ] WiFi disconnection triggers reconnection logic
- [ ] Diagnostic information available via serial command
- [ ] Stack overflow detection configured
- [ ] Memory usage monitoring implemented
- [ ] Uptime and statistics tracking

## Implementation Notes

### Step 1: Configure Logging System

```rust
use esp_idf_svc::log::EspLogger;
use log::{Level, LevelFilter};

fn init_logging() {
    EspLogger::initialize_default();
    
    // Set log levels for different modules
    log::set_max_level(LevelFilter::Info);
    
    // More verbose logging for specific modules during development
    #[cfg(debug_assertions)]
    {
        log::set_max_level(LevelFilter::Debug);
    }
    
    log::info!("Logging system initialized");
}

// Use structured logging throughout
fn example_logging() {
    log::trace!("Detailed trace information");
    log::debug!("Debug information: value={}", 42);
    log::info!("Normal operation event");
    log::warn!("Warning: potentially problematic situation");
    log::error!("Error occurred: {}", "description");
}
```

### Step 2: Define Custom Error Types

```rust
use thiserror::Error;

#[derive(Error, Debug)]
pub enum DeauthDetectorError {
    #[error("WiFi error: {0}")]
    WiFi(#[from] esp_idf_svc::sys::EspError),
    
    #[error("Configuration error: {0}")]
    Config(String),
    
    #[error("Network error: {0}")]
    Network(String),
    
    #[error("Pushover API error: {0}")]
    PushoverApi(String),
    
    #[error("Frame parsing error: {0}")]
    FrameParsing(String),
    
    #[error("NVS storage error: {0}")]
    Storage(String),
    
    #[error("Timeout waiting for {0}")]
    Timeout(String),
    
    #[error("Device not initialized: {0}")]
    NotInitialized(String),
}

pub type Result<T> = std::result::Result<T, DeauthDetectorError>;
```

Add to Cargo.toml:

```toml
[dependencies]
thiserror = "1.0"
```

### Step 3: Implement Custom Panic Handler

```rust
use std::panic;

fn setup_panic_handler() {
    panic::set_hook(Box::new(|panic_info| {
        log::error!("PANIC occurred!");
        
        if let Some(location) = panic_info.location() {
            log::error!(
                "Panic at {}:{}:{}",
                location.file(),
                location.line(),
                location.column()
            );
        }
        
        if let Some(message) = panic_info.payload().downcast_ref::<&str>() {
            log::error!("Panic message: {}", message);
        }
        
        log::error!("Device will restart in 5 seconds...");
        
        // Allow time for log to flush
        std::thread::sleep(std::time::Duration::from_secs(5));
        
        // Restart ESP32
        unsafe {
            esp_idf_sys::esp_restart();
        }
    }));
}
```

### Step 4: Configure Watchdog Timer

```rust
use esp_idf_sys::{esp_task_wdt_init, esp_task_wdt_add, esp_task_wdt_reset};

const WATCHDOG_TIMEOUT_SECONDS: u32 = 30;

fn init_watchdog() -> anyhow::Result<()> {
    unsafe {
        esp!(esp_task_wdt_init(WATCHDOG_TIMEOUT_SECONDS, true))?;
        esp!(esp_task_wdt_add(std::ptr::null_mut()))?;
    }
    
    log::info!("Watchdog timer initialized ({}s timeout)", WATCHDOG_TIMEOUT_SECONDS);
    Ok(())
}

fn reset_watchdog() {
    unsafe {
        let _ = esp_task_wdt_reset();
    }
}

// Call periodically in main loop
fn main_loop() {
    loop {
        // Do work...
        
        reset_watchdog();
        std::thread::sleep(Duration::from_secs(5));
    }
}
```

### Step 5: WiFi Reconnection Logic

```rust
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

struct WiFiManager {
    wifi: BlockingWifi<EspWifi<'static>>,
    connected: Arc<AtomicBool>,
}

impl WiFiManager {
    fn new(wifi: BlockingWifi<EspWifi<'static>>) -> Self {
        Self {
            wifi,
            connected: Arc::new(AtomicBool::new(false)),
        }
    }
    
    fn ensure_connected(&mut self) -> Result<()> {
        if self.connected.load(Ordering::Relaxed) {
            // Check if still connected
            if self.wifi.is_connected().unwrap_or(false) {
                return Ok(());
            }
        }
        
        log::warn!("WiFi disconnected, attempting reconnection...");
        
        let mut retry_count = 0;
        const MAX_RETRIES: u32 = 5;
        
        while retry_count < MAX_RETRIES {
            match self.wifi.connect() {
                Ok(_) => {
                    log::info!("WiFi reconnected");
                    self.connected.store(true, Ordering::Relaxed);
                    return Ok(());
                }
                Err(e) => {
                    retry_count += 1;
                    log::warn!(
                        "Reconnection attempt {} failed: {:?}",
                        retry_count,
                        e
                    );
                    
                    if retry_count < MAX_RETRIES {
                        std::thread::sleep(Duration::from_secs(5));
                    }
                }
            }
        }
        
        self.connected.store(false, Ordering::Relaxed);
        Err(DeauthDetectorError::Network(
            "Failed to reconnect after max retries".to_string()
        ))
    }
}
```

### Step 6: Memory and Performance Monitoring

```rust
use esp_idf_sys::{heap_caps_get_free_size, heap_caps_get_largest_free_block, MALLOC_CAP_8BIT};

#[derive(Debug)]
struct SystemStats {
    uptime_seconds: u64,
    free_heap: usize,
    largest_free_block: usize,
    frame_count: u64,
    deauth_count: u64,
    alert_count: u64,
}

impl SystemStats {
    fn collect() -> Self {
        let free_heap = unsafe { heap_caps_get_free_size(MALLOC_CAP_8BIT) };
        let largest_block = unsafe { heap_caps_get_largest_free_block(MALLOC_CAP_8BIT) };
        
        Self {
            uptime_seconds: get_uptime_seconds(),
            free_heap,
            largest_free_block: largest_block,
            frame_count: FRAME_COUNT.load(Ordering::Relaxed),
            deauth_count: DEAUTH_COUNT.load(Ordering::Relaxed),
            alert_count: ALERT_COUNT.load(Ordering::Relaxed),
        }
    }
    
    fn log(&self) {
        log::info!("=== System Statistics ===");
        log::info!("Uptime: {}s", self.uptime_seconds);
        log::info!("Free heap: {} bytes", self.free_heap);
        log::info!("Largest free block: {} bytes", self.largest_free_block);
        log::info!("Frames captured: {}", self.frame_count);
        log::info!("Deauths detected: {}", self.deauth_count);
        log::info!("Alerts sent: {}", self.alert_count);
    }
}

fn get_uptime_seconds() -> u64 {
    unsafe {
        esp_idf_sys::esp_timer_get_time() / 1_000_000
    }
}
```

### Step 7: Diagnostic Commands

```rust
fn handle_diagnostic_command(cmd: &str) {
    match cmd {
        "stats" => {
            let stats = SystemStats::collect();
            stats.log();
        }
        "heap" => {
            let free = unsafe { heap_caps_get_free_size(MALLOC_CAP_8BIT) };
            log::info!("Free heap: {} bytes", free);
        }
        "reset" => {
            log::warn!("Resetting device...");
            std::thread::sleep(Duration::from_secs(1));
            unsafe { esp_idf_sys::esp_restart(); }
        }
        "wifi" => {
            // Print WiFi status
            log::info!("WiFi diagnostics...");
        }
        "help" => {
            log::info!("Available commands: stats, heap, reset, wifi, help");
        }
        _ => {
            log::warn!("Unknown command: {}", cmd);
        }
    }
}
```

### Step 8: Stack Overflow Protection

Configure in sdkconfig:

```
CONFIG_ESP_TASK_WDT=y
CONFIG_ESP_TASK_WDT_PANIC=y
CONFIG_FREERTOS_WATCHPOINT_END_OF_STACK=y
CONFIG_FREERTOS_THREAD_LOCAL_STORAGE_POINTERS=1
```

### Step 9: Error Recovery Integration

```rust
fn main() -> anyhow::Result<()> {
    // Initialize error handling systems
    init_logging();
    setup_panic_handler();
    init_watchdog()?;
    
    log::info!("Starting Deauth Detector ESP32");
    
    // Main application with error recovery
    loop {
        match run_application() {
            Ok(_) => {
                log::info!("Application exited normally");
                break;
            }
            Err(e) => {
                log::error!("Application error: {}", e);
                log::info!("Attempting recovery in 10 seconds...");
                std::thread::sleep(Duration::from_secs(10));
                // Loop will retry
            }
        }
        
        reset_watchdog();
    }
    
    Ok(())
}

fn run_application() -> Result<()> {
    // Load config
    let config_mgr = ConfigManager::new()
        .map_err(|e| DeauthDetectorError::Config(e.to_string()))?;
    
    // Initialize WiFi with retry
    let wifi = init_wifi_with_retry(&config_mgr.get().wifi)?;
    
    // Initialize other components
    enable_promiscuous_mode()?;
    
    // Main loop
    loop {
        std::thread::sleep(Duration::from_secs(10));
        reset_watchdog();
        
        // Periodic health checks
        SystemStats::collect().log();
    }
}
```

## Testing & Validation

1. **Logging Test**: Verify all log levels work correctly
2. **Panic Test**: Force a panic and verify handler executes, device restarts
3. **Watchdog Test**: Block main thread and verify watchdog resets device
4. **WiFi Reconnect Test**: Disable AP and verify automatic reconnection
5. **Memory Leak Test**: Run for extended period and monitor heap usage
6. **Stack Overflow Test**: Verify detection if recursive function causes overflow
7. **Diagnostic Commands Test**: Test all diagnostic serial commands
8. **Error Recovery Test**: Inject various errors and verify recovery

## Troubleshooting

### Common Issues

**Issue**: Panic handler not called  
**Solution**: Ensure panic handler set before any code that might panic

**Issue**: Watchdog constantly resetting device  
**Solution**: Increase timeout or ensure reset_watchdog() called frequently enough

**Issue**: Logs not visible  
**Solution**: Check baud rate (115200), verify USB connection, check log levels

**Issue**: Memory fragmentation  
**Solution**: Use appropriate memory allocation strategies, consider memory pools

## Resources

- [ESP-IDF Error Handling](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-guides/error-handling.html)
- [ESP-IDF Logging](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-reference/system/log.html)
- [Task Watchdog Timer](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-reference/system/wdts.html)
- [Rust Error Handling Best Practices](https://doc.rust-lang.org/book/ch09-error-handling.html)

## Dependencies

- **Issue 01** (Project Setup) must be completed
- All other issues benefit from proper error handling

## Blocks

None - enhances all functionality.

## Estimated Effort

4-6 hours

## Notes

- The watchdog timer is essential for unattended operation
- Consider implementing remote logging (syslog, MQTT) for production
- Memory fragmentation can be a problem on ESP32; monitor largest free block
- Stack size may need tuning based on actual usage patterns
- Panic handler should be lightweight to avoid secondary panics
- Consider implementing a "safe mode" that starts with minimal functionality
- FreeRTOS stack overflow detection is CPU-intensive but valuable in development
- Log to NVS before restart to preserve crash information
- Consider implementing exponential backoff for all retry logic
- The ESP32 has ~320KB of usable RAM; monitor usage carefully

## Background Context

**Why This Issue Matters:**

The deauth detector will run unattended for extended periods. Without proper error handling:
- WiFi disconnections could leave the device in a broken state
- Memory leaks could eventually crash the device
- Pushover API failures could prevent all future alerts
- Silent failures would make debugging impossible

**Error Categories:**

| Category | Example | Recovery Strategy |
|----------|---------|-------------------|
| Transient | WiFi hiccup, API timeout | Retry with backoff |
| Configuration | Invalid credentials | Enter config mode |
| Hardware | No WiFi module | Log and halt |
| Memory | Heap exhausted | Restart device |
| Logic | Unexpected frame format | Log and continue |

**Integration Points:**

This issue enhances all other issues:

```
┌─────────────────────────────────────────────────────────────┐
│                    Error Handling Layer                      │
├─────────────────────────────────────────────────────────────┤
│  Issue 02: WiFi         → WiFiManager with auto-reconnect    │
│  Issue 03: Promiscuous  → Frame drop detection, statistics   │
│  Issue 04: Detection    → Graceful handling of malformed     │
│  Issue 05: Pushover     → Retry logic, offline queue         │
│  Issue 06: Config       → Validation, fallback to defaults   │
└─────────────────────────────────────────────────────────────┘
```

**Recommended Implementation Order:**
1. Add `thiserror` and define error types (can do first)
2. Implement logging (early, helps debug everything)
3. Add watchdog (after main loop exists)
4. Add WiFi reconnection (after Issue 02)
5. Add memory monitoring (after system is running)
6. Add panic handler (last, as safety net)
