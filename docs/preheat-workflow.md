# Preheat / tare workflow (development branch)

Requires the matching Tinapa_Master_Preheat_Workflow firmware and Slave 438.63 calibration. Do not use for actual drying until firmware and Flutter build and hardware interlock tests pass. No database migration in this commit; existing Supabase data remains intact.

- Configure the C100FK02 setpoint physically. App target is only the MAX6675 readiness threshold.
- Confirm empty tray; automatic preparation sends prepare_drying:<target>:<seconds>.
- Master preheats, cuts heater power, monitors weight and temperature stability, and reports TARE_REQUIRED. Press the physical tare button with the empty tray.
- After tare settles, Master reports LOAD_FISH, then READY after stable positive weight.
- Confirm Start Drying. Master captures confirmedInitialWeightGrams and starts countdown. App records this initial weight, not the empty tray reading.
- Cancel preparation requests cooling. Keep machine supervised, use physical OFF if app connection fails. Negative valid readings remain visible, not suitable as initial load.
- Notifications require app polling and Android notification permission. App termination does not guarantee notifications or data collection.
- Legacy firmware without preparationStage disables automatic start in this branch.
- Manual process entry remains separate. SQLite and historical record schema migration are pending.

## Bench validation
1. With heater physically disconnected, verify system ON alone creates no history record.
2. Check unknown/old firmware disables automatic start; validate command error, Wi-Fi loss and physical OFF.
3. Test stale sensor packets, temperature/weight stability reset, tare failure and re-tare during loading.
4. Verify countdown and initial weight on explicit start, duplicate commands, reconnect, cooling and emergency cutoff.
5. Validate thermal ratings, airflow, independent overtemperature cutoff and constant reference mass at operating temperature before fish tests.
6. Run flutter analyze, flutter test, build APK; compile both ESP32 sketches and verify hardware. No runtime or compile validation was performed for this commit.
