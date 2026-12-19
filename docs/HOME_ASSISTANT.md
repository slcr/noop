# iOS Home Assistant export

The iOS Home Assistant integration is configured by the device owner. It has no NOOP-operated
intermediary and is off until enabled.

## Configure the connection

1. In NOOP, open **More → Data → Home Assistant**.
2. Enter the base URL of the Home Assistant instance, without an `/api` suffix. Use HTTPS when the
   instance is reachable beyond a trusted private network.
3. Paste a Home Assistant long-lived access token and choose an optional **Entity prefix** (default
   `noop`; use distinct prefixes such as `noop_chris` and `noop_laura` when multiple phones export
   to the same Home Assistant instance).
4. Choose **Save connection**. NOOP stores the token in iOS Keychain
   (`AfterFirstUnlockThisDeviceOnly` so background syncs work while locked).
5. Choose **Test connection** (verifies `/api/` without sending health data), then **Send latest
   data now** and enable **Automatically push in background & after sync**.

## Background delivery

When automatic export is enabled, NOOP pushes updates in the background without needing to open the
app:
- Immediately after every BLE strap offload and deferred background re-score (`BGProcessingTask`).
- Every 30 minutes while alive in the background over `bluetooth-central`.
- On periodic iOS `BGAppRefreshTask` wakes (automatically kept scheduled while enabled) and app exit.

## Published entities

With prefix `<p>` (default `noop`), NOOP writes state-backed sensors with `device_class`,
`state_class`, and icon metadata — no Home Assistant YAML required:

- **Core scores & vitals:** `sensor.<p>_recovery`, `sensor.<p>_strain`, `sensor.<p>_heart_rate`,
  `sensor.<p>_hrv` (with `sdnn_ms` attribute), `sensor.<p>_resting_hr`, `sensor.<p>_spo2`,
  `sensor.<p>_respiratory_rate`, `sensor.<p>_skin_temp`, `sensor.<p>_skin_temp_deviation`,
  `sensor.<p>_steps`, `sensor.<p>_active_calories`
- **Sleep:** `sensor.<p>_sleep_hours`, `sensor.<p>_sleep_deep_hours`, `sensor.<p>_sleep_rem_hours`,
  `sensor.<p>_sleep_light_hours`, `sensor.<p>_sleep_efficiency`, `sensor.<p>_sleep_disturbances`,
  `sensor.<p>_sleep_start`, `sensor.<p>_sleep_end`
- **Strap & status:** `sensor.<p>_strap_battery`, `binary_sensor.<p>_strap_charging`,
  `sensor.<p>_last_sync`, `sensor.<p>_status`

Missing measurements are omitted. The API creates state-backed entities when first published; they
repopulate automatically on the next background push after a Home Assistant restart.
