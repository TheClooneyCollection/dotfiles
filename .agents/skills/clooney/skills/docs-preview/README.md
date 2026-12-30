# Docs preview

Read Markdown in a GitHub-styled browser preview, or compare copies side by side. Rendering is fully offline, with light and dark themes, tables, task lists, fenced-code highlighting and heading links.

**Why:** I review docs changes, README variants and doc restructures, before they land, and I want to read them the way GitHub shows them, switch between files or compare versions side by side, on my laptop or my phone.

Use it to preview a linked documentation set, review README variants, or compare versions of a document. It needs Python 3 and a browser. Tailscale is optional for private phone access; no package install or CDN is needed to run the preview.

## Run

From this repository root (adjust the script path when installed elsewhere):

```sh
python3 skills/docs-preview/scripts/serve-preview.py README.md 'docs/**/*.md'
python3 skills/docs-preview/scripts/serve-preview.py 'Guide=docs' 'Reference=reference'
python3 skills/docs-preview/scripts/serve-preview.py --mode versions 'A=drafts/a.md' 'B=drafts/b.md'
```

Run the command in the background to keep working. It prints the local URL, a Tailscale URL when available, and an exact stop command. `--port 0` (the default) picks a free port. `--local-only` keeps the preview on loopback and skips Tailscale. It never opens a browser window itself.

**Use `--lan` only on trusted networks.** It exposes the preview to every device on the local network. Run `python3 skills/docs-preview/scripts/serve-preview.py --lan README.md` and open the printed LAN URL on a phone on the same Wi-Fi. This mode skips Tailscale and cannot be combined with `--local-only`. It listens on loopback and the private IPv4 address selected by the default route. A VPN may change that route.

Files mode groups selected documents in a collapsible folder tree beside the document or above it on phones. The current file is highlighted. Its parent folders open automatically, including when you follow a relative link to another document or heading. Other folders start closed. Each folder lists `README.md` and `SKILL.md` first.

Directories recursively select `.md` and `.markdown` files, pruning hidden directories and `node_modules` before descent. Quote globs so the script expands them. Versions mode shows every selected version in a labeled column on one page that scrolls as a whole. On a narrow screen the versions stack one after another, each with its own label. It compares file contents, without Git, a diff engine or automatic live reload. Refresh to read edits; restart to change the selection.

## Local resources and privacy

Each file grants its containing directory as an image root; each directory input grants that directory. A glob grants each matching file's containing directory. `--root assets` adds an image root when a relative image is outside those roots. Only selected Markdown and image files are served: hidden paths, directory listings, other file types and symlink escapes are rejected. Do not choose unnecessarily broad roots.

The server disables caching. By default, with a running tailnet it uses `tailscale serve --bg --https=<port> <port>`, exposes the preview to your tailnet, and prints `tailscale serve --https=<port> off` as part of cleanup. A failed Tailscale setup falls back to loopback. Normal exit, Ctrl-C and SIGTERM automatically disable the owned Serve endpoint; the printed command remains a fallback for forced termination or cleanup failure. Requests must use the exact loopback host, enabled LAN address or detected tailnet hostname and selected port.

The browser makes no external requests. Remote links and images are inactive, and unselected documents stay unavailable. Raw HTML is sanitized; scripts, embedded pages, forms and custom CSS do not run. Local SVG images render as images, with a restrictive content policy. This is a review preview, not an exact reproduction of GitHub's full rendering service.

## Files

- `SKILL.md`: agent workflow.
- `scripts/serve-preview.py`: Python standard-library server and input selection.
- `assets/`: browser UI and vendored rendering dependencies.
- [assets/vendor/README.md](assets/vendor/README.md): pinned versions, upstream sources, checksums and licenses.

## Development checks

`python3 tools/test_docs_preview.py` exercises selection, refresh, paths, responses, LAN access and Tailscale with fixtures and an in-memory socket. It uses no network or real Tailscale configuration. From the repository root, the optional `node tools/test_docs_preview_browser.cjs` checks rendering and interactions with temporary documents and loopback servers, blocking every external request. It needs Playwright and Chromium; `PLAYWRIGHT_MODULE` and `CHROME_BIN` can point to existing installations.
