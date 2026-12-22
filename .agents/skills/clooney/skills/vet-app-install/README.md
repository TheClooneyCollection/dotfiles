# vet-app-install

Before the agent installs or runs a new app, CLI or package, it checks that the download is the vendor's own release and shows you the evidence.

**Why:** I don't want agents risking anything when they install something new, and I want it confirmed that it really comes from the vendor. This checks the publisher, the package definition, the checksum and the signature before anything runs.

**Use it:** before any `brew install`, dmg, zip or installer download, or ask "is this official?" (是不是官方的).

## What it checks

- **Publisher:** the link is on the vendor's domain or in its verified GitHub org; mirrors and forks need your approval by name.
- **Package definition:** a brew cask or formula points at the vendor, and its sha256 matches the published checksum.
- **Download:** goes into an empty directory; install scripts are read first, with no `curl | sh` and no sudo.
- **Signature (macOS):** the vendor's Developer ID and notarization.
- **Fail = stop:** any failed check deletes the download and tells you which check failed.

It reports the source URL, checksum match, signer and Team ID.

## Needs

macOS for the signature checks (`codesign`, `spctl`); `gh` for the verified-org check; Homebrew when installing with brew.

Agent instructions: [SKILL.md](SKILL.md).
