# Karthik — Backend Half 1: Capture, Voice I/O, Intent & Orchestration

You own the **plumbing** of the pipeline: everything between the user tapping/speaking and a frame + intent landing in front of Sanjay's Gemma 3n model, plus everything between the model's answer and it being spoken back. Read [CLAUDE.md](../CLAUDE.md) and [SPEC.md](SPEC.md) first for full product context — this doc is just your slice.

You own these directories: `Glance/Capture/`, `Glance/VoiceIO/`, `Glance/Intent/`, `Glance/Engine/`. Do not touch `Glance/Model/` (Sanjay's Gemma integration) or `Glance/UI/` (Naman's) — but you do define the shared contracts in `Engine/Contracts.swift` that both of them build against, so coordinate any changes to those structs in the main thread before changing them.

## What you're building

### 1. Capture (`Capture/`)

- `CameraSessionManager`: wraps `AVCaptureSession`, manages permissions, starts/stops a live preview feed for Naman's UI to render.
- `FrameCapture`: on invocation (tap or voice command detected), grabs a frame (a short burst + sharpest-frame heuristic is a nice-to-have, but a single frame after a brief settle delay is a fine v1). Output: `CapturedFrame` (in `Engine/Contracts.swift`).
- Keep the last `CapturedFrame` accessible for follow-up queries (session-level cache) — expose it via a simple getter; your `Engine` orchestrator reads it for `QueryIntent.followUp`.

### 2. Voice I/O (`VoiceIO/`)

- **Speech in**: `SFSpeechRecognizer` (Speech framework) transcribes the user's spoken query when they use voice invocation. (Tap invocation may carry a default/implicit query like "read this" — confirm with Naman how tap-only vs tap+voice is wired in the UI.)
- **Speech out**: an `AVSpeechSynthesizer` wrapper that takes a `ModelAnswer.spokenText` and speaks it aloud. Keep it simple — one utterance at a time, cancel-and-restart if a new answer arrives mid-speech.

### 3. Intent (`Intent/`)

- `IntentRouter`: takes the transcribed/typed query string and classifies it into a `QueryIntent` (in `Engine/Contracts.swift`):
  - Keyword/phrase matching is fine for a hackathon — no need for an ML classifier. E.g.:
    - contains "read" → `.readText`
    - contains "which", "identify", "is this a" + object/color keyword → `.identifyObject(hint:)`
    - contains "expired", "dosage", "expiration", "is this on" → `.checkStatus(hint:)`
    - if there's an existing session (a previous answer this session) and the new query doesn't explicitly say "look again" / doesn't trigger a fresh capture → `.followUp(question:)`
  - Extract a `hint` substring where relevant (e.g. "black jacket" out of "which one is the black jacket") — simple substring-after-keyword logic is fine. This hint gets passed straight through to Sanjay's prompt builder, so keep it as close to the user's actual words as possible rather than over-normalizing it.

### 4. Engine (`Engine/`)

- `Engine/Contracts.swift`: the shared structs/protocols everyone builds against (`CapturedFrame`, `QueryIntent`, `ModelAnswer`, `GlanceEngineProtocol`, `GemmaModelClient`) — see CLAUDE.md for the current shape.
- `GlanceEngine`: implements `GlanceEngineProtocol`. On `handle(frame:intent:completion:)`, it does not do any model inference itself — it calls Sanjay's `GemmaModelClient.answer(frame:intent:completion:)`, and on success hands the resulting `ModelAnswer` to your `AVSpeechSynthesizer` wrapper to speak, then forwards it to the completion handler so the UI can also render `displayText`.
- This is the one place your code and Sanjay's code touch. Keep the seam thin: you call one method (`GemmaModelClient.answer`), you get back one `Result<ModelAnswer, Error>`. If Sanjay's model isn't ready yet, stub `GemmaModelClient` with a fake implementation that returns canned answers so you can build and test the rest of the pipeline without waiting on the model integration.

## Interfaces you implement (consumed by Naman's UI and by your own Engine)

```swift
protocol CaptureProviding {
   func captureFrame(completion: @escaping (CapturedFrame) -> Void)
   var lastFrame: CapturedFrame? { get }
}

protocol VoiceInputProviding {
   func startListening(completion: @escaping (String) -> Void)
   func stopListening()
}

protocol VoiceOutputProviding {
   func speak(_ text: String)
   func stop()
}

protocol IntentRouting {
   func classify(query: String, hasActiveSession: Bool) -> QueryIntent
}
```

Implement these against the shared structs in `Engine/Contracts.swift`. If you think a field is missing on `CapturedFrame`, `QueryIntent`, or `ModelAnswer`, flag it in the main thread before changing the contract, since Sanjay's `Model/` and Naman's `UI/` both depend on it.

## MVP tasks you're responsible for enabling

You enable the plumbing for all 6 tasks (capture → intent → orchestration → speech), but the actual "reading"/"identifying" is Sanjay's model. Concretely: make sure `IntentRouter` correctly classifies queries for all 6 tasks, and that `GlanceEngine` correctly routes any classified intent into `GemmaModelClient` and back out to speech — regardless of which of the 6 tasks Sanjay's model handles well by demo time.

## Definition of done

- Can capture a frame from a live camera session on tap.
- Voice query transcription works for a few sample phrases per MVP task.
- `IntentRouter` correctly classifies each of the 6 MVP task types from a handful of representative sample phrases you write yourself.
- `GlanceEngine` calls into a (possibly stubbed) `GemmaModelClient` and speaks whatever `ModelAnswer` comes back.
- Follow-up queries reuse `lastFrame` instead of forcing a recapture.
- All modules expose the protocols above so Naman can wire the UI against `GlanceEngineProtocol` without touching your internals.

## Explicitly out of scope for you

- Loading/running the Gemma 3n model, prompt construction, or parsing model output (Sanjay, `Model/`).
- Any SwiftUI views (Naman, `UI/`).

## Suggested order of attack

1. Get `CameraSessionManager` showing a live preview (even in a throwaway test view) — unblocks everyone visually.
2. Stub `GemmaModelClient` with canned answers and get `GlanceEngine` wired end-to-end: tap → capture → stub answer → spoken aloud. This gives Naman something real to build the UI against immediately.
3. Add `SFSpeechRecognizer` voice capture + `IntentRouter` keyword classification.
4. Swap the stub `GemmaModelClient` for Sanjay's real implementation as soon as it exists, even if it only handles 1-2 of the 6 tasks — integrate early and often, don't wait for it to be complete.
