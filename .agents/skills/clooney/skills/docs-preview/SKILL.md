---
name: docs-preview
description: Serve an offline GitHub-styled Markdown preview. Use to preview docs or Markdown, review README variants, or compare versions of a document.
---

# Docs preview

1. **Select files.** Use Files mode for a linked set of docs, Versions for all copies side by side on one scrolling page, stacked with labels on phones. Inputs are paths, directories or quoted globs, optionally `label=path`; there is no Git integration. See [README.md](README.md) for commands and root boundaries. Done: the selected files and labels match the review request.
2. **Serve.** Start [scripts/serve-preview.py](scripts/serve-preview.py) in the background with Python 3. Keep its printed URLs and stop command. It binds only to loopback, disables caching, and uses private Tailscale Serve when available. Use `--local-only` to skip Tailscale; never substitute a public tunnel. Done: the local URL loads and, when available, the Tailscale URL is ready for phone review.
3. **Review.** Share the URLs, mode and stop command. Check the chosen docs, relative links, images, light/dark toggle and narrow viewport. Remote images and links are deliberately inactive; select linked Markdown files explicitly and add `--root` only for needed local images outside the input roots. Refresh reads edits from disk. Done: requested docs render, unavailable resources explained.
4. **Stop.** When the user finishes the preview, run the printed stop command, including the Tailscale `off` command when present. Done: the server and its private proxy are stopped.
