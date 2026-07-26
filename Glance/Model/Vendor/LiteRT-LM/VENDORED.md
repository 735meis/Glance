Vendored from https://github.com/google-ai-edge/LiteRT-LM at tag v0.14.0, commit `80f301ff9a3b02c2c1e7be2dd1a567752f7b51b6` (Swift wrapper only, `swift/` + `Package.swift` + `LICENSE`).

Vendored locally (rather than referenced via a remote SPM URL dependency) for two reasons:
1. The upstream `Package.swift` declares `unsafeFlags` on the `LiteRTLM` target's linker settings, which Swift Package Manager refuses to allow for remote/URL dependencies — only for local path dependencies.
2. Keeping the wrapper and prebuilt native runtime on the same pinned release avoids ABI drift.

The v0.14.0 tag's manifest contains stale checksums. These manifests pin the SHA-256 digests published by GitHub for the release assets on 2026-07-10:
- iOS: `dddac2f6713ed65eaf01c18e115d9fec22184adf575cc7856a21387e8ba937e1`
- macOS: `450615483509aaa6d34b321fdc6862e41a224b674468ab10aff64ebe113d21b7`

Swift Package Manager verifies those checksums when resolving each binary artifact.

The published v0.14.0 macOS binary omits several newly declared optional C APIs. The Swift wrapper guards those optional calls by platform so Glance's test-only macOS mirror still compiles; Glance does not use those optional sampler, streaming-tool-call, or preface-rendering APIs.

To update: re-pull `swift/`, `Package.swift`, and `LICENSE` from a newer tag and keep both vendored copies in sync.
