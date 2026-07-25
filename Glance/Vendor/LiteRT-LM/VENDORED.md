Vendored from https://github.com/google-ai-edge/LiteRT-LM at tag v0.13.1 (Swift wrapper only, `swift/` + `Package.swift` + `LICENSE`).

Vendored locally (rather than referenced via a remote SPM URL dependency) for two reasons:
1. The upstream `Package.swift` declares `unsafeFlags` on the `LiteRTLM` target's linker settings, which Swift Package Manager refuses to allow for remote/URL dependencies — only for local path dependencies.
2. The v0.14.0 release's binary artifact checksums did not match the checksums declared in its own manifest (upstream packaging bug at the time this was vendored); v0.13.1 is the last tag confirmed to resolve and build cleanly.

To update: re-pull `swift/`, `Package.swift`, and `LICENSE` from a newer tag once it's confirmed to build (checksum + unsafe-flags issues resolved upstream).
