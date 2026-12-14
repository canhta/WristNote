# Minimum OS is iOS 27 and watchOS 27

The PRD targeted 26, but third-party access to Apple's Private Cloud Compute model through Foundation Models (the default AI path in ADR-0001) starts at iOS 27 and watchOS 27, and on iOS 26 the on-device model holds only about 4K tokens, too little for a meeting without heavy chunking. We accept losing users who have not updated, in exchange for a free, keyless default. Source: `docs/research/apple-only-path.md`.
