# Issue 05: Pushover API Integration

## Goal

Integrate Pushover API to send real-time push notifications when deauthentication attacks are detected.

## Description

This issue implements HTTPS communication with the Pushover API to send push notifications to configured devices. The implementation must handle authentication, message formatting, retry logic, and error handling. Notifications should include relevant information about the detected attack (ESSID, number of deauths, timestamp).

## Priority

**High** - Required for alerting functionality.

## Acceptance Criteria

- [ ] HTTPS client configured with proper TLS certificates
- [ ] Pushover API credentials configured (user key, API token)
- [ ] HTTP POST request to Pushover API successfully sent
- [ ] Pushover API response parsed and validated
- [ ] Error handling for network failures
- [ ] Retry logic for transient failures
- [ ] Message formatting includes relevant attack details
- [ ] Message priority configurable (normal, high, emergency)
- [ ] Rate limiting prevents excessive API calls
- [ ] API call latency does not block frame processing
- [ ] HTTP thread has adequate stack size for TLS operations (8KB+)

## Implementation Notes

### Step 1: Add HTTP Client Dependencies

Update Cargo.toml:

```toml
[dependencies]
# ... existing dependencies
embedded-svc = "0.27"
esp-idf-svc = { version = "0.48", features = ["binstart", "experimental"] }
serde = { version = "1.0", default-features = false, features = ["derive"] }
serde_json = { version = "1.0", default-features = false, features = ["alloc"] }
```

### Step 2: Define Pushover Configuration

```rust
#[derive(Clone)]
struct PushoverConfig {
    user_key: String,
    api_token: String,
    device: Option<String>,  // Optional specific device
    priority: i32,           // -2 to 2
}

impl PushoverConfig {
    fn new(user_key: String, api_token: String) -> Self {
        Self {
            user_key,
            api_token,
            device: None,
            priority: 1,  // High priority by default
        }
    }
}
```

### Step 3: Implement Pushover Client

```rust
use esp_idf_svc::http::client::{Configuration as HttpConfig, EspHttpConnection};
use embedded_svc::http::{client::Client as HttpClient, Method, Headers};

struct PushoverClient {
    config: PushoverConfig,
}

impl PushoverClient {
    fn new(config: PushoverConfig) -> Self {
        Self { config }
    }
    
    fn send_notification(
        &self,
        title: &str,
        message: &str,
    ) -> anyhow::Result<()> {
        log::info!("Sending Pushover notification: {}", title);
        
        // Create HTTP client
        let http_config = HttpConfig {
            use_global_ca_store: true,
            crt_bundle_attach: Some(esp_idf_sys::esp_crt_bundle_attach),
            ..Default::default()
        };
        
        let mut client = HttpClient::wrap(
            EspHttpConnection::new(&http_config)?
        );
        
        // Prepare form data
        let form_data = format!(
            "token={}&user={}&message={}&title={}&priority={}{}",
            urlencoding::encode(&self.config.api_token),
            urlencoding::encode(&self.config.user_key),
            urlencoding::encode(message),
            urlencoding::encode(title),
            self.config.priority,
            self.config.device.as_ref()
                .map(|d| format!("&device={}", urlencoding::encode(d)))
                .unwrap_or_default()
        );
        
        // Make request
        let url = "https://api.pushover.net/1/messages.json";
        let content_length_header = format!("{}", form_data.len());
        let headers = [
            ("Content-Type", "application/x-www-form-urlencoded"),
            ("Content-Length", content_length_header.as_str()),
        ];
        
        let mut request = client.request(Method::Post, url, &headers)?;
        request.write_all(form_data.as_bytes())?;
        request.flush()?;
        
        let mut response = request.submit()?;
        let status = response.status();
        
        // Read response body
        let mut body = Vec::new();
        response.read_to_end(&mut body)?;
        let body_str = String::from_utf8_lossy(&body);
        
        if status >= 200 && status < 300 {
            log::info!("Pushover notification sent successfully");
            log::debug!("Response: {}", body_str);
            Ok(())
        } else {
            log::error!("Pushover API error: {} - {}", status, body_str);
            Err(anyhow::anyhow!("Pushover API returned status {}", status))
        }
    }
}
```

### Step 4: Add URL Encoding Dependency

Add to Cargo.toml:

```toml
[dependencies]
urlencoding = "2.1"
```

### Step 5: Integrate with Deauth Detection

Create notification function in main application:

```rust
use std::sync::Mutex;
use once_cell::sync::Lazy;

static PUSHOVER_CLIENT: Lazy<Mutex<Option<PushoverClient>>> = 
    Lazy::new(|| Mutex::new(None));

fn init_pushover(user_key: String, api_token: String) {
    let config = PushoverConfig::new(user_key, api_token);
    let client = PushoverClient::new(config);
    *PUSHOVER_CLIENT.lock().unwrap() = Some(client);
    log::info!("Pushover client initialized");
}

fn send_deauth_alert(deauth_info: &DeauthInfo, count: usize) {
    let title = "Deauth Attack Detected".to_string();
    let message = format!(
        "Network under attack!\nBSSID: {}\nTarget: {}\nDeauths: {} in last 10 seconds\nReason Code: {}",
        DeauthInfo::format_mac(&deauth_info.bssid),
        DeauthInfo::format_mac(&deauth_info.destination),
        count,
        deauth_info.reason_code
    );

    // Send in separate task to avoid blocking frame processing
    // CRITICAL: Use adequate stack size for HTTPS+TLS operations
    std::thread::Builder::new()
        .name("pushover_alert".into())
        .stack_size(8192)  // 8KB minimum for HTTPS+TLS
        .spawn(move || {
            if let Ok(guard) = PUSHOVER_CLIENT.lock() {
                if let Some(ref client) = *guard {
                    match client.send_notification(&title, &message) {
                        Ok(_) => log::info!("Alert sent successfully"),
                        Err(e) => log::error!("Failed to send alert: {}", e),
                    }
                } else {
                    log::error!("Pushover client not initialized");
                }
            }
        })
        .expect("Failed to spawn alert thread");
}
```

### Step 6: Add Retry Logic

Enhance with retry mechanism:

```rust
fn send_notification_with_retry(
    &self,
    title: &str,
    message: &str,
    max_retries: u32,
) -> anyhow::Result<()> {
    let mut attempts = 0;
    
    loop {
        attempts += 1;
        
        match self.send_notification(title, message) {
            Ok(_) => return Ok(()),
            Err(e) => {
                if attempts >= max_retries {
                    log::error!("Failed after {} attempts: {}", attempts, e);
                    return Err(e);
                }
                
                let delay = Duration::from_secs(2u64.pow(attempts - 1));  // Exponential backoff
                log::warn!("Attempt {} failed, retrying in {:?}: {}", attempts, delay, e);
                std::thread::sleep(delay);
            }
        }
    }
}
```

## Testing & Validation

1. **API Credentials Test**: Verify credentials with Pushover's validation endpoint
2. **Send Test**: Send test notification and verify receipt on mobile device
3. **Message Format Test**: Verify message includes all relevant details
4. **Network Error Test**: Disconnect WiFi temporarily and verify retry logic
5. **Rate Limit Test**: Trigger multiple alerts and verify rate limiting works
6. **Performance Test**: Verify alert sending doesn't block frame processing
7. **TLS Test**: Verify HTTPS connection uses proper certificate validation

### Test Notification

```rust
fn send_test_notification() -> anyhow::Result<()> {
    let config = PushoverConfig::new(
        "YOUR_USER_KEY".to_string(),
        "YOUR_API_TOKEN".to_string(),
    );
    let client = PushoverClient::new(config);
    
    client.send_notification(
        "Deauth Detector Test",
        "ESP32 deauth detector is online and operational"
    )?;
    
    Ok(())
}
```

## Troubleshooting

### Common Issues

**Issue**: TLS handshake fails  
**Solution**: Ensure `crt_bundle_attach` is configured, verify time is set correctly on ESP32

**Issue**: HTTP request times out  
**Solution**: Check WiFi connection, increase timeout in HTTP config

**Issue**: 400 Bad Request from Pushover  
**Solution**: Verify API credentials, check URL encoding of parameters

**Issue**: ESP32 crashes when sending notification  
**Solution**: Check stack size, ensure HTTP client is not used from interrupt context

**Issue**: Notifications not received on device  
**Solution**: Verify user key matches Pushover account, check device is registered

## Resources

- [Pushover API Documentation](https://pushover.net/api)
- [Pushover Message Parameters](https://pushover.net/api#messages)
- [ESP-IDF HTTP Client](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-reference/protocols/esp_http_client.html)
- [esp-idf-svc HTTP Examples](https://github.com/esp-rs/esp-idf-svc/tree/master/examples)

## Dependencies

- **Issue 01** (Project Setup) must be completed
- **Issue 02** (WiFi Initialization) must be completed for network connectivity
- **Issue 04** (Deauth Detection) provides events to trigger notifications

## Blocks

None - this is a leaf functionality.

## Estimated Effort

4-6 hours

## Notes

- Pushover free tier has no rate limits, but excessive API calls should still be avoided
- Emergency priority (2) requires confirmation from user, may not be suitable for automated alerts
- Consider implementing a local notification queue if Wi-Fi is temporarily unavailable
- **TLS certificate validation requires accurate time** - NTP must be configured (Issue 02)
- **Thread stack size is critical**: Use `thread::Builder::new().stack_size(8192)` minimum
- Default thread stack (4KB) is insufficient for HTTPS+TLS and will cause stack overflow
- Pushover supports HTML formatting in messages for better readability
- Consider adding sound selection for different alert types
- Message length limit is 1024 characters; longer messages are truncated
- API response includes message ID for tracking
- Rate limiting should coordinate with Issue 04's cooldown logic
- For production, consider storing failed alerts in flash and retrying later
- If you see "stack overflow" or random crashes during HTTPS, increase stack size to 12KB

## Background Context

This issue depends on:
- **Issue 02**: WiFi connection and NTP time sync (required for TLS)
- **Issue 04**: Deauth detection events trigger alerts

**Prerequisite Check:**
```rust
fn verify_prerequisites() -> bool {
    // Check time is synchronized (required for TLS)
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs();

    // If time is before 2024, NTP hasn't synced
    if now < 1704067200 {  // 2024-01-01 00:00:00 UTC
        log::error!("System time not synchronized - TLS will fail!");
        return false;
    }

    true
}
```

**Thread Stack Sizing Guide:**
| Operation | Minimum Stack |
|-----------|---------------|
| Simple HTTP (no TLS) | 4KB |
| HTTPS with TLS | 8KB |
| HTTPS + JSON parsing | 10KB |
| Conservative/safe | 12KB |
