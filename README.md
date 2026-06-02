# SideChannel

A lightweight macOS menubar app that listens to your meetings and feeds you AI-powered context on demand. Supports multiple simultaneous channels — one per app — each with its own live transcript window.

> "Catch me up — I just joined."
> "What did they decide about pricing?"
> "What should I say next?"

## Core Concept

Each meeting app is a **channel**. Each channel captures both the app audio (other participants) and your microphone (you). Each channel gets its own window: **transcript on the left, AI chat on the right**. Speaker labels distinguish `[You]` from `[Meeting]`. Timestamps from Whisper are used to interleave mic and meeting transcriptions chronologically.

```
┌─────────────────────────────────────────────────────────────┐
│ SideChannel — Zoom                          🔊 🎙️     ─ □ x │
├────────────────────────────┬────────────────────────────────┤
│        TRANSCRIPT          │           AI CHAT              │
│                            │                                │
│ [Meeting] Hey everyone,    │  You: What was the decision    │
│ let's get started.         │  on the API deadline?          │
│                            │                                │
│ [Meeting] So the API       │  AI: They agreed to push it    │
│ deadline — are we still    │  to March 15. Reason: waiting  │
│ targeting March 1st?       │  on the auth team to finalize  │
│                            │  the OAuth flow.               │
│ [You] I think we need      │                                │
│ two more weeks for auth.   │  You: What should I say next?  │
│                            │                                │
│ [Meeting] Makes sense.     │  AI: They haven't asked you    │
│ Let's push to March 15.    │  yet — but when they do, you   │
│ What about the frontend?   │  could confirm your team is    │
│                            │  on track for the March 15     │
│                            │  date with no blockers.        │
│                            │                                │
├────────────────────────────┼────────────────────────────────┤
│ ▓▓▓░░░░░░                  │  [Ask anything...]        ⏎   │
└────────────────────────────┴────────────────────────────────┘
```

## Features

### Multi-Channel Audio
- **Per-app capture** — each channel taps a single application (Zoom, Teams, Meet, Slack, etc.)
- **Mic per channel** — your mic is captured independently within each channel for speaker labeling
- **Add/remove channels live** — spin up a new channel mid-session
- **Independent mute** — mute meeting audio and/or mic separately per channel
- **Mute from menubar** — quick mute/unmute controls in the menubar popup without opening the window

### Live Transcript Windows
- Each channel spawns its own window
- Speaker-labeled: `[You]` (mic/blue) vs `[Meeting]` (app audio/orange)
- Timestamp-interleaved — mic and meeting segments sorted chronologically using Whisper timestamps
- Text appears in real-time, split on silence gaps
- Scrolls automatically, compact minimal UI

### AI Layer
- **Ask about any channel** — "What's happening in the Zoom call?"
- **Ask across all channels** — "Summarize everything from the last 10 minutes"
- **"Catch me up"** — join late, get briefed instantly
- **"What should I do next?"** — get suggested actions/talking points
- **"What did they say about X?"** — search across all transcripts

### Transcription Engine (from TapYap)
- **Groq** — Whisper large-v3-turbo, fast, free tier
- **SAP AI Core** — Whisper via SAP's managed AI platform
- Silence detection splits audio into chunks → sends to Whisper → streams text back
- 16kHz mono WAV, chunked on gaps

### LLM Backends
- **Groq** — LLaMA models, fast inference
- **SAP AI Core** — GPT-4 / Claude via SAP's GenAI Hub
- Pluggable adapter pattern (same as TapYap's `SpeechAdapter` protocol)

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│                  SideChannel (SwiftUI)                   │
├───────────────┬─────────────────┬───────────────────────┤
│ Channel Mgr   │  Transcript UI  │   AI Chat Interface   │
│ (add/remove/  │  (per-channel   │   (query any/all      │
│  mute)        │   floating win) │    channels)          │
├───────────────┴─────────────────┴───────────────────────┤
│              Audio Engine (per channel)                  │
│  ScreenCaptureKit (per-app tap) + Core Audio (mic)      │
├─────────────────────────────────────────────────────────┤
│           Transcription Adapters (SpeechAdapter)        │
│              Groq Whisper  |  SAP AI Core Whisper       │
├─────────────────────────────────────────────────────────┤
│                    LLM Adapters                          │
│              Groq LLaMA  |  SAP AI Core GenAI Hub       │
└─────────────────────────────────────────────────────────┘
```

### Audio Flow (per channel)
```
App (e.g. Zoom) ──→ ScreenCaptureKit ──→ Float32→Int16 ──┐
                                                          ├──→ Silence Detection (500ms gap)
Microphone ──→ AVAudioEngine ──→ Downsample to 16kHz ────┘         │
                                                                    ▼
                                                         AudioChunk (WAV + startTime)
                                                                    │
                                                                    ▼
                                                         Whisper API → [TranscribedSegment]
                                                                    │
                                                         chunk.startTime + segment.startOffset
                                                                    │
                                                                    ▼
                                                         Insert sorted by absolute timestamp
                                                         (interleaves [You] and [Meeting])
```

## UI

### Menubar
- Click to show channel list
- Each channel shows: name, meeting mute toggle, mic mute toggle
- Click channel name to focus its window
- Quick-add channel (pick from running apps)
- Settings / API keys

### Channel Window (one per channel)
- **Header**: meeting mute + mic mute (with level meters)
- **Split view**: transcript left, AI chat right
- Transcript side: speaker-labeled, auto-scrolls, timestamped
- Chat side: conversational AI — ask anything about this channel's transcript
- Close window = stop that channel

### Mute Behavior
- Muting flushes buffered audio (transcribes it) then stops recording
- Unmuting resumes recording immediately
- Both meeting and mic can be muted independently
- Controls available in both the channel window header and the menubar popup

## Storage

```
~/.sidechannel/
  config.json          # API keys, adapter selection, language
  logs/
    sidechannel.log    # file-based logging (works without Xcode)
  debug_audio/         # saved WAV chunks for debugging (timestamped)
```

## Config

Stored at `~/.sidechannel/config.json`. Also reads `GROQ_API_KEY` and `SAP_AI_CORE_KEY` environment variables.

```json
{
  "speechAdapter": "groq",
  "llmAdapter": "groq",
  "groqApiKey": "gsk_...",
  "sapCredentialsJson": "{...}",
  "language": "en"
}
```

## Tech Stack (minimal code, modern APIs)

| Layer | Tech | Why |
|-------|------|-----|
| UI | SwiftUI + `@Observable` (macOS 14+) | Declarative, zero boilerplate state management |
| Concurrency | Swift Concurrency (async/await, actors) | No GCD/semaphores, thread-safe by default |
| Audio capture | ScreenCaptureKit `SCStream` | Per-app audio tap, no virtual drivers |
| Mic capture | `AVAudioEngine` | Tap audio buffers directly, no file I/O |
| Networking | async URLSession | Native, no dependencies |
| Storage | File system (JSON + Markdown) | Simple, greppable, no database |
| Dependencies | **Zero** | Pure Apple frameworks only |

Target: macOS 14 Sonoma+ (for `@Observable`), Xcode 15+, Swift 5.9+

## Build

```bash
brew install xcodegen    # if not already installed
xcodegen generate
xcodebuild -scheme SideChannel -configuration Debug build
```

Note: `xcodegen generate` overwrites entitlements. After generating, restore `SideChannel.entitlements` (sandbox disabled, audio-input, network.client, files.user-selected.read-write).

## Requirements

- macOS 14 Sonoma+
- Xcode 15+
- xcodegen
- API key: Groq or SAP AI Core credentials

## Permissions

1. **Microphone** — for mic capture (your voice)
2. **Screen Recording** — required for ScreenCaptureKit per-app audio taps
3. **API keys** — stored in `~/.sidechannel/config.json` or env vars

## License

MIT
