# iOSbuild

Standalone SwiftUI iOS client and manual macOS build workflow for Zhigeng Assistant.

- Run **Actions → Build iOS unsigned IPA → Run workflow**. The artifact contains an unsigned IPA and SHA-256 checksum. Artifacts expire after three days.
- The build uses a standard macOS runner and no signing keys, backend credentials, or private repository token.
- A small public catalog metadata snapshot and ordinary cover assets are bundled for first launch. The app refreshes them from its public API at runtime. Article bodies are not included in the source repository or initial app bundle; the app retains its ordinary online reading and local caching features.
- An unsigned IPA must be signed separately before installation. No source license or rights to third-party publications are granted by this repository.
- The main application website, mini program, backend and private repository are independent.
