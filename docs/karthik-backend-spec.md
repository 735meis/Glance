# Karthik — Backend Half 1: Capture, OCR & Intent

You own the **input side** of the pipeline: turning a tap/voice command and a camera frame into structured data that Sanjay's modules (Vision ID, Synthesis, Speech, Engine) can consume. Read [CLAUDE.md](../CLAUDE.md) and [SPEC.md](SPEC.md) first for full product context — this doc is just your slice.

You own these directories: `Glance/Capture/`, `Glance/OCR/`, `Glance/Intent/`. Do not touch `Glance/Vision/`, `Glance/Synthesis/`, `Glance/Speech/`, `Glance/Engine/`, or `Glance/UI/` — those are Sanjay's and Naman's.

## What you're building

### 1. Capture (`Glance/Capture/`)

- `CameraSessionManager`: wraps `AVCaptureSession`, manages permissions, starts/stops a live preview feed for Naman's UI to render.
- `FrameCapture`: on invocation (tap or voice command detected), grabs a short burst of frames (e.g. 3-5 over ~0.5s) and picks the sharpest/most-in-focus one — cheap heuristic is fine (e.g. compare Laplacian variance, or just take the last frame after a brief settle delay). Output: `CapturedFrame` (defined in `Engine/Contracts.swift`, owned by Sanjay — import it, don't redefine it).
- Keep the last `CapturedFrame` accessible for follow-up queries (session-level cache) — expose it via a simple getter; Sanjay's `Engine` module will read it for `QueryIntent.followUp`.

### 2. OCR (`Glance/OCR/`)

- `OCRService`: wraps `VNRecognizeTextRequest` (Vision framework) against a `CapturedFrame`. Use `.accurate` recognition level for menus/prescriptions/labels (accuracy matters more than speed here — you have a few hundred ms of budget).
- Output: `OCRResult { rawText, confidence }` (from `Engine/Contracts.swift`).
- Add light post-processing for two of the MVP tasks that need structured extraction, not just raw text:
  - **Expiration dates**: regex/heuristic to pull a date-like substring out of raw OCR text (handle formats like "EXP 03/2027", "Best By March 2027", "03 27").
  - **Prescription labels**: heuristic to isolate a dosage-looking line (e.g. "Take 1 tablet by mouth...", "500mg") from the rest of the label text. Don't overbuild this — a reasonable regex/keyword pass is enough for a hackathon demo, not a robust medical NLP system.
- These two helpers can live in `OCR/` as `ExpirationDateParser` and `PrescriptionParser`, each taking raw OCR text and returning an optional extracted string. Sanjay's `Synthesis` module will call these when `QueryIntent.checkStatus` matches.

### 3. Intent (`Glance/Intent/`)

- Voice input: use `Speech` framework (`SFSpeechRecognizer`) to transcribe the user's spoken query when they use voice invocation. (Tap invocation may just carry a default/implicit query like "read this" — check with Naman on how tap-only vs tap+voice-follow-up is wired in the UI.)
- `IntentRouter`: takes the transcribed/typed query string and classifies it into a `QueryIntent` (defined in `Engine/Contracts.swift`):
  - Keyword/phrase matching is fine for a hackathon — no need for an ML classifier. E.g.:
    - contains "read" → `.readText`
    - contains "which", "identify", "is this a" + object/color keyword → `.identifyObject(hint:)`
    - contains "expired", "dosage", "expiration", "is this on" → `.checkStatus(hint:)`
    - if there's an existing session (a previous answer this session) and the new query doesn't explicitly say "look again" / doesn't trigger a fresh capture → `.followUp(question:)`
  - Extract a `hint` substring where relevant (e.g. "black jacket" out of "which one is the black jacket") — simple substring-after-keyword logic is fine.

## Interfaces you implement (consumed by Sanjay's `Engine`)

```swift
protocol CaptureProviding {
   func captureFrame(completion: @escaping (CapturedFrame) -> Void)
   var lastFrame: CapturedFrame? { get }
}

protocol OCRProviding {
   func recognizeText(in frame: CapturedFrame, completion: @escaping (OCRResult) -> Void)
}

protocol IntentRouting {
   func classify(query: String, hasActiveSession: Bool) -> QueryIntent
}
```

Implement these against the shared structs in `Engine/Contracts.swift` — don't redefine your own versions of `CapturedFrame`, `QueryIntent`, or `OCRResult`. If you think a field is missing, flag it in the main thread before changing the contract, since Sanjay's `Engine` and Naman's `UI` both depend on it.

## MVP tasks you're responsible for enabling

- Read a page of text — OCR path.
- Read a menu or sign — OCR path.
- Read expiration dates — OCR + `ExpirationDateParser`.
- Read prescription labels — OCR + `PrescriptionParser`.

(Currency ID and clothing/object color are Sanjay's `Vision` module — your OCR output isn't involved there, but your `IntentRouter` still needs to route those queries to `.identifyObject`.)

## Definition of done

- Can capture a frame from a live camera session on tap.
- Can run OCR on a captured frame and get back reasonably accurate text for a printed page, a menu, an expiration date, and a prescription label (test with real physical objects, not just simulator screenshots — Vision OCR behaves differently on real camera input).
- Voice query transcription works for a few sample phrases per MVP task.
- `IntentRouter` correctly classifies each of the 6 MVP task types from a handful of representative sample phrases you write yourself.
- All three modules expose the protocols above so Sanjay can wire them into `GlanceEngine` without touching your code.

## Explicitly out of scope for you

- Object/currency/color identification (Sanjay, `Vision/`).
- Answer text generation/synthesis (Sanjay, `Synthesis/`).
- Speaking the answer aloud (Sanjay, `Speech/`).
- Any SwiftUI views (Naman, `UI/`).

## Suggested order of attack

1. Get `CameraSessionManager` showing a live preview (even in a throwaway test view) — unblocks everyone visually.
2. Get `OCRService` reading text off one real physical object (a page of text) end to end, printed to console.
3. Add `ExpirationDateParser` and `PrescriptionParser` against real sample objects.
4. Add `SFSpeechRecognizer` voice capture + `IntentRouter` keyword classification.
5. Ping Sanjay to integrate into `GlanceEngine` as soon as (1) and (2) work — don't wait until everything is perfect before the first integration pass.
