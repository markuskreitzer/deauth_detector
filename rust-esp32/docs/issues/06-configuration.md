# Issue 06: Configuration Management

## Goal

Implement a robust configuration system using ESP32 Non-Volatile Storage (NVS) to store WiFi credentials, Pushover API keys, and detection parameters.

## Description

This issue replaces hardcoded configuration values with a proper configuration management system. Configuration will be stored in ESP32's NVS (flash memory) and can be updated without recompiling the firmware. The implementation should support configuration via serial interface, web interface, or compile-time defaults.

## Priority

**Medium** - Important for deployment flexibility, but functional code can work with hardcoded values initially.

## Acceptance Criteria

- [ ] Configuration structure defined with all required parameters
- [ ] NVS partition configured in build system
- [ ] Configuration can be written to NVS
- [ ] Configuration can be read from NVS on boot
- [ ] Default configuration used when NVS is empty
- [ ] Configuration validation prevents invalid values
- [ ] Configuration can be updated via serial commands
- [ ] Configuration changes take effect after restart
- [ ] Sensitive data (passwords, API keys) stored securely
- [ ] Configuration version managed for future compatibility

## Implementation Notes

### Step 1: Define Configuration Structure

```rust
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
struct AppConfig {
    version: u32,
    wifi: WiFiConfig,
    pushover: PushoverConfigData,
    detection: DetectionConfig,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct WiFiConfig {
    ssid: String,
    password: String,
    target_essid: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct PushoverConfigData {
    user_key: String,
    api_token: String,
    priority: i32,
    device: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct DetectionConfig {
    threshold: usize,            // Number of deauths to trigger alert
    window_seconds: u64,         // Time window for threshold
    cooldown_seconds: u64,       // Cooldown between alerts
    monitor_channel: Option<u8>, // Optional fixed channel
}

impl Default for AppConfig {
    fn default() -> Self {
        Self {
            version: 1,
            wifi: WiFiConfig {
                ssid: "".to_string(),
                password: "".to_string(),
                target_essid: "".to_string(),
            },
            pushover: PushoverConfigData {
                user_key: "".to_string(),
                api_token: "".to_string(),
                priority: 1,
                device: None,
            },
            detection: DetectionConfig {
                threshold: 3,
                window_seconds: 10,
                cooldown_seconds: 60,
                monitor_channel: None,
            },
        }
    }
}
```

### Step 2: Implement NVS Storage

```rust
use esp_idf_svc::nvs::{EspDefaultNvsPartition, EspNvs, NvsDefault};
use std::sync::{Arc, Mutex};

const CONFIG_NAMESPACE: &str = "deauth_cfg";
const CONFIG_KEY: &str = "config";

struct ConfigManager {
    nvs: Arc<Mutex<EspNvs<NvsDefault>>>,
    current_config: Arc<Mutex<AppConfig>>,
}

impl ConfigManager {
    fn new() -> anyhow::Result<Self> {
        let nvs_partition = EspDefaultNvsPartition::take()?;
        let nvs = EspNvs::new(nvs_partition, CONFIG_NAMESPACE, true)?;
        
        let config = Self::load_from_nvs(&nvs)
            .unwrap_or_else(|e| {
                log::warn!("Failed to load config from NVS: {}, using defaults", e);
                AppConfig::default()
            });
        
        Ok(Self {
            nvs: Arc::new(Mutex::new(nvs)),
            current_config: Arc::new(Mutex::new(config)),
        })
    }
    
    fn load_from_nvs(nvs: &EspNvs<NvsDefault>) -> anyhow::Result<AppConfig> {
        let mut buf = vec![0u8; 4096];  // Max config size
        let len = nvs.get_blob(CONFIG_KEY, &mut buf)?
            .ok_or_else(|| anyhow::anyhow!("Config not found in NVS"))?;
        
        let config: AppConfig = serde_json::from_slice(&buf[..len])?;
        log::info!("Configuration loaded from NVS (version {})", config.version);
        Ok(config)
    }
    
    fn save(&self) -> anyhow::Result<()> {
        let config = self.current_config.lock().unwrap();
        let json = serde_json::to_vec(&*config)?;
        
        let mut nvs = self.nvs.lock().unwrap();
        nvs.set_blob(CONFIG_KEY, &json)?;
        
        log::info!("Configuration saved to NVS");
        Ok(())
    }
    
    fn get(&self) -> AppConfig {
        self.current_config.lock().unwrap().clone()
    }
    
    fn update<F>(&self, f: F) -> anyhow::Result<()>
    where
        F: FnOnce(&mut AppConfig),
    {
        let mut config = self.current_config.lock().unwrap();
        f(&mut *config);
        drop(config);  // Release lock before saving
        
        self.save()
    }
}
```

### Step 3: Configuration Validation

```rust
impl AppConfig {
    fn validate(&self) -> anyhow::Result<()> {
        // WiFi validation
        if self.wifi.ssid.is_empty() {
            return Err(anyhow::anyhow!("WiFi SSID cannot be empty"));
        }
        if self.wifi.ssid.len() > 32 {
            return Err(anyhow::anyhow!("WiFi SSID too long (max 32 chars)"));
        }
        if self.wifi.password.len() > 64 {
            return Err(anyhow::anyhow!("WiFi password too long (max 64 chars)"));
        }
        if self.wifi.target_essid.is_empty() {
            return Err(anyhow::anyhow!("Target ESSID cannot be empty"));
        }
        
        // Pushover validation
        if self.pushover.user_key.is_empty() {
            return Err(anyhow::anyhow!("Pushover user key cannot be empty"));
        }
        if self.pushover.api_token.is_empty() {
            return Err(anyhow::anyhow!("Pushover API token cannot be empty"));
        }
        if !(-2..=2).contains(&self.pushover.priority) {
            return Err(anyhow::anyhow!("Pushover priority must be between -2 and 2"));
        }
        
        // Detection validation
        if self.detection.threshold == 0 {
            return Err(anyhow::anyhow!("Detection threshold must be > 0"));
        }
        if self.detection.window_seconds == 0 {
            return Err(anyhow::anyhow!("Detection window must be > 0"));
        }
        if let Some(ch) = self.detection.monitor_channel {
            if !(1..=13).contains(&ch) {
                return Err(anyhow::anyhow!("Monitor channel must be 1-13"));
            }
        }
        
        Ok(())
    }
}
```

### Step 4: Serial Configuration Interface

```rust
use std::io::{self, BufRead, Write};

fn handle_config_command(config_mgr: &ConfigManager, command: &str) -> anyhow::Result<()> {
    let parts: Vec<&str> = command.split_whitespace().collect();
    
    match parts.get(0).map(|s| *s) {
        Some("show") => {
            let config = config_mgr.get();
            println!("{:#?}", config);
        }
        Some("set") if parts.len() >= 3 => {
            let key = parts[1];
            let value = parts[2..].join(" ");
            
            config_mgr.update(|cfg| {
                match key {
                    "wifi.ssid" => cfg.wifi.ssid = value,
                    "wifi.password" => cfg.wifi.password = value,
                    "wifi.target_essid" => cfg.wifi.target_essid = value,
                    "pushover.user_key" => cfg.pushover.user_key = value,
                    "pushover.api_token" => cfg.pushover.api_token = value,
                    "detection.threshold" => {
                        cfg.detection.threshold = value.parse().unwrap_or(3)
                    }
                    "detection.window_seconds" => {
                        cfg.detection.window_seconds = value.parse().unwrap_or(10)
                    }
                    _ => log::warn!("Unknown config key: {}", key),
                }
            })?;
            
            println!("Configuration updated. Restart to apply changes.");
        }
        Some("reset") => {
            // Safety: require confirmation for reset
            println!("WARNING: This will reset all configuration to defaults!");
            println!("Type 'yes' to confirm:");
            // In a real implementation, read user input here
            // For now, this is a placeholder showing the safety pattern
            config_mgr.update(|cfg| *cfg = AppConfig::default())?;
            println!("Configuration reset to defaults");
        }
        Some("validate") => {
            let config = config_mgr.get();
            match config.validate() {
                Ok(_) => println!("Configuration is valid"),
                Err(e) => println!("Configuration validation failed: {}", e),
            }
        }
        _ => {
            println!("Config commands: show, set <key> <value>, reset, validate");
        }
    }
    
    Ok(())
}
```

### Step 5: Integration with Main Application

```rust
fn main() -> anyhow::Result<()> {
    esp_idf_sys::link_patches();
    esp_idf_svc::log::EspLogger::initialize_default();
    
    log::info!("Starting Deauth Detector ESP32");
    
    // Load configuration
    let config_mgr = ConfigManager::new()?;
    let config = config_mgr.get();
    
    // Validate configuration
    if let Err(e) = config.validate() {
        log::error!("Configuration invalid: {}", e);
        log::error!("Please configure the device using serial commands");
        // Enter configuration mode
        configuration_mode(config_mgr)?;
        return Ok(());
    }
    
    log::info!("Configuration loaded and validated");
    
    // Initialize components with config
    let wifi = init_wifi(&config.wifi)?;
    init_pushover(config.pushover.user_key, config.pushover.api_token);
    let detector = DeauthDetector::new(
        config.wifi.target_essid,
        config.detection.threshold,
        config.detection.window_seconds,
    );
    
    // Start monitoring
    enable_promiscuous_mode()?;
    
    log::info!("Deauth detector running");
    
    loop {
        std::thread::sleep(Duration::from_secs(10));
    }
}
```

## Testing & Validation

1. **NVS Write Test**: Set configuration values and verify they're persisted
2. **NVS Read Test**: Restart ESP32 and verify configuration is loaded correctly
3. **Default Config Test**: Erase NVS and verify defaults are used
4. **Validation Test**: Try setting invalid values and verify rejection
5. **Serial Interface Test**: Use serial commands to update configuration
6. **Persistence Test**: Verify configuration survives power cycles
7. **Migration Test**: Update config version and verify backward compatibility

## Troubleshooting

### Common Issues

**Issue**: NVS initialization fails  
**Solution**: Erase NVS partition with `esptool.py erase_region` or flash with `--erase-all`

**Issue**: Configuration not persisting  
**Solution**: Check NVS partition is defined in partitions.csv, verify write permissions

**Issue**: Serialization error  
**Solution**: Check buffer size is sufficient for JSON, verify serde features enabled

**Issue**: Config changes not taking effect  
**Solution**: Ensure application is restarted after config update

## Resources

- [ESP-IDF NVS Documentation](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-reference/storage/nvs_flash.html)
- [esp-idf-svc NVS API](https://docs.rs/esp-idf-svc/latest/esp_idf_svc/nvs/)
- [ESP32 Partition Tables](https://docs.espressif.com/projects/esp-idf/en/latest/esp32/api-guides/partition-tables.html)

## Dependencies

- **Issue 01** (Project Setup) must be completed
- **Issue 02** (WiFi Initialization) will use config
- **Issue 04** (Deauth Detection) will use config
- **Issue 05** (Pushover Integration) will use config

## Blocks

None - enhances existing functionality.

## Estimated Effort

3-5 hours

## Notes

- NVS encryption can be enabled for sensitive data storage
- Consider implementing a web-based configuration interface for better UX
- Configuration structure should be version-controlled for future migrations
- Default partition table includes NVS, but custom partitions may be needed for larger configs
- NVS has wear leveling built-in, but excessive writes should be avoided
- Consider implementing configuration backup/restore via serial
- For production, implement secure boot to prevent config tampering
- JSON is human-readable but larger than binary formats; consider alternatives if space is tight
- Configuration validation should run before any hardware initialization
- Consider adding a factory reset button (GPIO) for emergency config reset

## Background Context

**What This Issue Replaces:**

Currently (in Issues 02-05), credentials and settings are hardcoded:

```rust
// Before (hardcoded - bad for deployment)
wifi.set_configuration(&Configuration::Client(ClientConfiguration {
    ssid: "YourSSID".try_into().unwrap(),
    password: "YourPassword".try_into().unwrap(),
    ..Default::default()
}))?;
```

After this issue:

```rust
// After (configurable - good for deployment)
let config = config_mgr.get();
wifi.set_configuration(&Configuration::Client(ClientConfiguration {
    ssid: config.wifi.ssid.as_str().try_into().unwrap(),
    password: config.wifi.password.as_str().try_into().unwrap(),
    ..Default::default()
}))?;
```

**Configuration Flow:**

```
Boot → Load NVS → Validate Config → Valid? → Start Application
                                      │
                                      └─► Invalid → Enter Config Mode (serial)
```

**What Gets Configured:**
| Setting | Description | Example |
|---------|-------------|---------|
| wifi.ssid | Network to connect to | "HomeNetwork" |
| wifi.password | WiFi password | "secret123" |
| wifi.target_essid | Network to monitor for attacks | "HomeNetwork" |
| pushover.user_key | Pushover user key | "u..." |
| pushover.api_token | Pushover API token | "a..." |
| detection.threshold | Deauths to trigger alert | 3 |
| detection.window_seconds | Time window | 10 |
| detection.cooldown_seconds | Cooldown between alerts | 60 |
