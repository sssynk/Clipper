<p>
  <img src="logo.png" width="64" align="center" />
  <strong style="font-size: 2em;">&nbsp;Clipper</strong>
</p>

A lightweight macOS menu bar app that continuously records your screen in the background. Press **Cmd+Shift+X** at any time to save the last 30 seconds as an `.mp4` clip.

## Features

- **Always-on recording** — sits in your menu bar, captures video + system audio
- **Instant replay** — saves the last 30 seconds on demand, no need to start recording before something happens
- **Hardware-accelerated** — real-time H.264 encoding via VideoToolbox keeps CPU usage under 5%
- **Lightweight buffer** — ~23MB memory for 30s of 1080p, not raw frames
- **Global hotkey** — Cmd+Shift+X works from any app
- **Multi-display** — choose which display to capture

## Usage

1. Launch Clipper — it appears in the menu bar
2. Grant Screen Recording permission when prompted
3. Select a display and click **Start Recording**
4. When something happens you want to keep, press **Cmd+Shift+X** or click **Save Clip**
5. Clips are saved to `~/Movies/Clipper/`

## Requirements

- macOS 15.0+
- Screen Recording permission

## Architecture

| Component | Role |
|---|---|
| `ScreenRecorder` | Orchestrates SCStream capture and manages state |
| `VideoEncoder` | Real-time H.264 encoding via VTCompressionSession |
| `SampleRingBuffer` | Thread-safe 30-second circular buffer |
| `ClipSaver` | Writes buffered samples to .mp4 via AVAssetWriter |
| `HotkeyManager` | Global Cmd+Shift+X via Carbon RegisterEventHotKey |

## Building

Open `Clipper.xcodeproj` in Xcode 16+ and build. No external dependencies.
