---
name: vet-app-install
description: Check that an app, CLI or package is the vendor's own release before installing or running it. Use before any brew install, dmg, zip or installer download, and when the user asks 是不是官方的 or "is this official".
---

# Vet an app install

1. **Publisher.** Find the vendor's official page. The download link must be on the vendor's domain or in its verified GitHub org (`gh api orgs/NAME --jq .is_verified`). A third-party mirror or fork needs the user's approval by name.
2. **Package definition.** For brew, read the cask or formula (`brew cat`, or the file in homebrew-cask). `url` and `homepage` must point to the vendor. The sha256 must match the vendor's published checksum or the GitHub release asset `digest`.
3. **Download.** Put it in a new, empty directory. Read install scripts before running them. No `curl | sh`, no sudo.
4. **Signature (macOS).** `codesign -dv` must show the vendor's Developer ID, and `spctl --assess -vv` must say Notarized. When there is no checksum, the signature is the proof.
5. **Fail = stop.** If any check fails, delete the download, don't run it, and tell the user which check failed.
6. **Report.** Give the user the evidence: source URL, checksum match, signer and Team ID.

Done: every step has evidence, or the install stopped at the step that failed.
