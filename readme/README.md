EMG Trainer — Export & Share

Purpose

This short README describes how to record EMG + IMU data with the app, export the recorded JSON file, and retrieve or share the exported file (Simulator and physical device).

Quick start

1. Build & run
- Open `EmgTrainer/EmgTrainer.xcodeproj` in Xcode.
- Select a Simulator (or your device) and click Run.

2. Record
- In the app, connect your EMG device (Start Scan → Connect).
- Press "Start Training" to begin collecting EMG + IMU data. The app records indefinitely until you stop.

3. Export
- Use the "Export Now" button to write the current recording to a JSON file in the app's Documents folder.
- Or use "Export & Share" to export and present the iOS share sheet (AirDrop, Save to Files, Mail, etc.).

Where files are saved

- Exported files are saved in the app Documents folder with the filename pattern:

  emg_recording_<unix_timestamp>.json

- The app bundle identifier in this project is: `com.emgtrainer.EmgTrainer`.

Retrieve exported files (Simulator)

Use these Terminal commands (bash) to copy exported JSONs from the booted simulator's app container to your Desktop:

```bash
APP_BUNDLE="com.emgtrainer.EmgTrainer"
APP_CONTAINER=$(xcrun simctl get_app_container booted "$APP_BUNDLE" data)

# list exported files
ls -la "$APP_CONTAINER/Documents" || echo "No Documents directory or app not installed in simulator."

# copy files to Desktop
mkdir -p "$HOME/Desktop/emg_exports"
cp "$APP_CONTAINER/Documents"/emg_recording_*.json "$HOME/Desktop/emg_exports/" 2>/dev/null && echo "Copied exports to $HOME/Desktop/emg_exports" || echo "No matching files found to copy."

open "$HOME/Desktop/emg_exports"
```

Retrieve exported files (physical device)

- Use Xcode: Window → Devices and Simulators → Devices → select your device → Installed Apps → select the app → gear menu → Download Container…
- Or use the in-app "Export & Share" to AirDrop / Save to Files directly from the device.

Export file format

The JSON file contains:
- recordedAt (unix timestamp)
- duration (seconds)
- emgSignal: array of numeric EMG values
- samplingRate: integer
- imuSamples: array of objects { timestamp, pitch, roll, yaw }

Troubleshooting

- No exported files:
  - Ensure the app actually collected data (EMG/IMU samples). If buffers are empty you'll see "No data to export." Use the app UI and ensure your peripheral is connected.

- Xcode Download Container fails with "Operation not permitted":
  - Try copying with `simctl` (commands above).
  - If GUI Download Container still fails, grant Xcode / Terminal Full Disk Access: System Settings → Privacy & Security → Full Disk Access, add Xcode/Terminal, restart, and retry.

Notes & tips

- Long recordings may use significant memory. For long durations, consider implementing chunked exports or streaming to disk.
- If precise sample timing matters, enable per-sample timestamps in the export (the app currently records IMU timestamps; consider adding per-sample EMG timestamps as well).

If you want, I can:
- Add a small debug button that injects simulated EMG samples (useful for testing in the Simulator).
- Change the export to include per-sample timestamps for EMG values.
- Add automatic chunked file writing to avoid large in-memory buffers.

