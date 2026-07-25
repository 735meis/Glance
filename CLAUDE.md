# Glance — CLAUDE.md

Read this first in every session opened in this repo. It's the shared source of truth for the team so nobody has to re-explain context. Product details live in [docs/SPEC.md](docs/SPEC.md); your specific role's spec is linked below — read that too before writing code.

## What this is

Glance is a private, on-device visual assistant for blind and low-vision users. The user taps a button or speaks a command, points the phone camera at something, asks a precise question ("what bill is this?", "read this label"), and gets a short spoken answer. It is explicitly NOT a "describe everything" always-on camera app — every action is user-initiated, one frame at a time.

Hackathon build. Native iOS app. SwiftUI + AVFoundation + Speech + AVSpeechSynthesizer handle capture/voice/audio, and an **on-device Gemma 3n model** (not cloud) handles the actual vision+language understanding (OCR, object/currency/label identification, answer generation). No backend server, no cloud API calls in the shipped demo — the model ships bundled with the app and runs fully locally, so it works with zero internet connectivity.

> Note: an earlier pass of this build used Apple's native Vision framework + hand-written per-task identifiers instead of an LLM. That code has been removed — we've pivoted to a single on-device model doing the heavy lifting instead of task-specific native vision code, but kept the same project name (Glance).

## Team

| Person | Role | Tool | Spec |
|---|---|---|---|
| Sanjay Vellore | Backend half 2 — on-device Gemma 3n integration, prompting, model-output parsing | Claude Code | [docs/sanjay-backend-spec.md](docs/sanjay-backend-spec.md) |
| Karthik Tummala | Backend half 1 — capture pipeline, voice I/O, intent routing, orchestration engine | Claude Code | [docs/karthik-backend-spec.md](docs/karthik-backend-spec.md) |
| Naman Jain | UI/UX (SwiftUI) + PWA landing/demo page | Codex | [docs/naman-ui-pwa-spec.md](docs/naman-ui-pwa-spec.md) |

Sanjay is running the main coordination thread. Karthik and Naman should each work in their own session/session-per-module using the handoff prompts in [docs/HANDOFF_PROMPTS.md](docs/HANDOFF_PROMPTS.md) — don't paste full spec text back into the main thread, just link the doc.

Both backend halves are expected to be **partial** at hackathon's end — that's normal, not a failure state. Ship whatever subset of the 6 MVP tasks works end-to-end; don't block the demo on 100% coverage.

## MVP scope — build exactly these 6 tasks, nothing more

1. Read a page of text (book/document OCR).
2. Read a menu or sign.
3. Identify currency bills ($1 vs $20 etc.).
4. Read expiration dates (e.g., milk carton).
5. Read prescription labels (name + dosage).
6. Identify clothing color or a common object ("which one is the black jacket?").

Everything else in the original brainstorm (keys, lost items, stove status, doors/signs, cooked-vs-burnt food) is explicitly out of scope for the hackathon build. Do not add it.

## Repo layout

```
Glance/
 App/            Entry point, app lifecycle — Naman
 UI/             SwiftUI views, view models — Naman
 Capture/        AVFoundation camera session, frame burst capture — Karthik
 VoiceIO/        Speech framework (speech in), AVSpeechSynthesizer wrapper (speech out) — Karthik
 Intent/         Voice/tap query parsing → task routing — Karthik
 Engine/         Orchestrator (ties capture → Gemma → speech out) + shared contracts/protocols — Karthik
 Model/          Gemma 3n runtime integration, prompt templates, output parsing — Sanjay
docs/
 SPEC.md                    Full product spec
 karthik-backend-spec.md
 sanjay-backend-spec.md
 naman-ui-pwa-spec.md
 HANDOFF_PROMPTS.md
```

## The contract between modules

Everyone builds against these shared types (defined in `Engine/Contracts.swift`, owned by Karthik as part of the orchestration layer, changes coordinated in the main thread — don't fork these silently):

```swift
struct CapturedFrame {
   let image: CVPixelBuffer
   let timestamp: Date
}

enum QueryIntent {
   case readText
   case identifyObject(hint: String)   // e.g. "black jacket"
   case checkStatus(hint: String)      // e.g. "expiration date", "dosage"
   case followUp(question: String)     // reuses last CapturedFrame, no recapture
}

struct ModelAnswer {
   let spokenText: String   // short, e.g. "That is a $20 bill."
   let displayText: String  // same or slightly expanded, for large-text mode
}

protocol GlanceEngineProtocol {
   func handle(frame: CapturedFrame, intent: QueryIntent, completion: @escaping (ModelAnswer) -> Void)
}

protocol GemmaModelClient {
   func answer(frame: CapturedFrame, intent: QueryIntent, completion: @escaping (Result<ModelAnswer, Error>) -> Void)
}
```

Karthik owns `CapturedFrame`, `QueryIntent` production, and the `GlanceEngineProtocol` implementation (orchestration: capture → call into `GemmaModelClient` → speak result). Sanjay owns `GemmaModelClient` — loading the Gemma 3n model, building the per-task prompt, running inference, and parsing raw model output into `ModelAnswer`. Naman's UI only ever talks to `GlanceEngineProtocol` — never reaches into Capture/Intent/Model internals directly. This is what lets all three of you build in parallel without merging into each other's files.

## Pipeline (for reference — see SPEC.md for full detail)

Tap/voice → capture frame → parse intent → build task-specific prompt → run Gemma 3n inference on frame + prompt → parse into short answer → speak aloud (+ show large text).

## Conventions

- Swift, SwiftUI, iOS native only. No servers, no cloud API calls in the shipped demo path — an external VLM call is allowed only behind a dev-only flag for testing, never in the demo build.
- The Gemma 3n model itself must run fully on-device (bundled with the app or downloaded once to local storage) — no per-request network calls to Google or anyone else.
- Answers are short sentences, not paragraphs. See SPEC.md "Important behavior" examples.
- Every module should be testable in isolation (sample images/audio in, expected struct out) before wiring into the full pipeline — don't wait for integration to find out capture or model inference is broken.
- Commit small, commit often — this is a 7-hour build, don't let integration happen once at the end.
- It is normal and expected for Karthik's and Sanjay's halves to be incomplete at the end — build the pipeline so partial pieces (e.g. only 3 of 6 tasks working through Gemma) still produce a working demo end-to-end.

## Do not

- Do not build "describe everything I see" — stay scoped to the 6 MVP tasks.
- Do not make it always-on / passive camera. Every action is user-initiated.
- Do not add cloud dependency to the demo path — the model must run locally.
- Do not add settings screens, accounts, or social features.
- Do not scope-creep past the 6 tasks above, even if a 7th feels easy.
