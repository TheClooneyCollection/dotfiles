#!/usr/bin/env python3
"""Local, no-store Markdown preview. Run with --help for input examples."""
import argparse
import atexit
from contextlib import ExitStack
import functools
import glob
import http.server
import ipaddress
import json
import mimetypes
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import sys
import threading
from urllib.parse import parse_qs, unquote, urlsplit

ASSETS = Path(__file__).resolve().parents[1] / 'assets'
MARKDOWN = {'.md', '.markdown'}
IMAGES = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg', '.avif', '.ico'}
CSP = "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"


def contained(path, root):
    try:
        parts = path.resolve().relative_to(root.resolve()).parts
        return not any(part.startswith('.') for part in parts)
    except (ValueError, OSError):
        return False


def markdown_files(root):
    for directory, dirs, files in os.walk(root, followlinks=False):
        dirs[:] = sorted(name for name in dirs
                         if not name.startswith('.') and name != 'node_modules')
        for name in sorted(files):
            if not name.startswith('.') and Path(name).suffix.lower() in MARKDOWN:
                yield Path(directory) / name


def file_tree(entries):
    # Keep display paths separate from resolved paths and image permissions.
    roots = {root for root, label, _, _ in entries if not label}
    # For unrelated inputs, show only enough parent names to distinguish them.
    prefixes = {}
    if roots:
        common = Path(os.path.commonpath(list(roots)))
        depth = 1
        if common not in roots:
            while len({root.parts[-depth:] for root in roots}) < len(roots):
                depth += 1
        for root in roots:
            parts = root.relative_to(common).parts
            prefixes[root] = parts if common in roots else parts[-depth:]
    tree = {}
    for index, (root, label, relative, name) in enumerate(entries):
        folder = tree
        prefix = (label,) if label else prefixes[root]
        for part in prefix + relative.parts[:-1]:
            folder = folder.setdefault(part, {})
        folder[index] = {'id': str(index), 'name': name}

    def children(folder):
        def order(key):
            if isinstance(key, str):
                return (2, key.casefold())
            filename = entries[key][2].name.casefold()
            return ({'readme.md': 0, 'skill.md': 1}.get(filename, 3), folder[key]['name'].casefold())

        return [{'name': key, 'children': children(folder[key])} if isinstance(key, str) else folder[key]
                for key in sorted(folder, key=order)]

    return children(tree)


class Preview:
    def __init__(self, inputs, mode='files', roots=()):
        self.mode = mode
        self.docs = []
        self.roots = [Path(root).resolve(strict=True) for root in roots]
        if any(not root.is_dir() for root in self.roots):
            raise ValueError('--root must be a directory')
        entries = []
        for spec in inputs:
            label, pattern = (spec.split('=', 1) if '=' in spec and not Path(spec).exists()
                              else ('', spec))
            pattern = os.path.expanduser(pattern)
            matches = sorted(glob.glob(pattern, recursive=True)) if glob.has_magic(pattern) else [pattern]
            if not matches:
                raise ValueError('No matches: ' + pattern)
            base = Path(pattern).absolute()
            while glob.has_magic(str(base)):
                base = base.parent
            for match in matches:
                path = Path(match).absolute()
                root = path if path.is_dir() else path.parent
                candidates = sorted(markdown_files(path)) if path.is_dir() else [path]
                self.roots.append(root.resolve())
                for candidate in candidates:
                    if not contained(candidate, root) or candidate.suffix.lower() not in MARKDOWN:
                        continue
                    if not candidate.is_file():
                        raise ValueError('Not a file: ' + str(candidate))
                    resolved = candidate.resolve()
                    if mode == 'files' and any(doc['path'] == resolved for doc in self.docs):
                        continue
                    relative = str(candidate.relative_to(root))
                    title = (label + (' / ' + relative if path.is_dir() or len(matches) > 1 else '')) if label else relative
                    self.docs.append({'id': str(len(self.docs)), 'label': title, 'path': resolved})
                    if mode == 'files':
                        group = base if glob.has_magic(pattern) else root
                        named = label and (path.is_dir() or len(matches) > 1)
                        entries.append((group, label if named else '', candidate.relative_to(group),
                                        candidate.name if named else label or candidate.name))
        if not self.docs:
            raise ValueError('No Markdown files selected')
        if mode == 'versions' and len(self.docs) < 2:
            raise ValueError('Versions mode needs at least two Markdown inputs')

        if mode == 'files':
            self.tree = file_tree(entries)

    def doc(self, ident):
        return next((doc for doc in self.docs if doc['id'] == ident), None)

    def allowed(self, path):
        return any(contained(path, root) for root in self.roots)

    def resolve(self, ident, href):
        doc = self.doc(ident)
        if not doc:
            return {'kind': 'unavailable'}
        url = urlsplit(href)
        if url.scheme or url.netloc or href.startswith('/') or '\\' in href:
            return {'kind': 'external'}
        path = (doc['path'].parent / unquote(url.path)).resolve() if url.path else doc['path']
        if not self.allowed(path):
            return {'kind': 'unavailable'}
        target = next((item for item in self.docs if item['path'] == path), None)
        if target:
            return {'kind': 'document', 'id': target['id'], 'anchor': unquote(url.fragment)}
        if path.suffix.lower() in IMAGES and path.is_file():
            return {'kind': 'image'}
        return {'kind': 'unavailable'}

    def response(self, raw):
        url = urlsplit(raw)
        path = unquote(url.path)
        args = parse_qs(url.query)
        ident = args.get('id', [''])[0]
        href = args.get('href', [''])[0]
        if path == '/api/catalog':
            catalog = {'mode': self.mode, 'docs': [{k: d[k] for k in ('id', 'label')} for d in self.docs]}
            if self.mode == 'files':
                catalog['tree'] = self.tree
            return self.json(catalog)
        if path == '/api/doc':
            doc = self.doc(ident)
            if doc and self.allowed(doc['path']):
                return self.json({'text': doc['path'].read_text(encoding='utf-8')})
        elif path == '/api/resolve':
            return self.json(self.resolve(ident, href))
        elif path == '/image' and self.resolve(ident, href)['kind'] == 'image':
            target = (self.doc(ident)['path'].parent / unquote(urlsplit(href).path)).resolve()
            return 200, mimetypes.guess_type(target.name)[0] or 'application/octet-stream', target.read_bytes()
        elif path == '/' or path.startswith('/assets/'):
            target = ASSETS / ('index.html' if path == '/' else path[len('/assets/'):])
            if contained(target, ASSETS) and target.is_file():
                return 200, mimetypes.guess_type(target.name)[0] or 'application/octet-stream', target.read_bytes()
        return 404, 'text/plain', b'Not found'

    @staticmethod
    def json(value):
        return 200, 'application/json', json.dumps(value).encode()


class NoStore(http.server.BaseHTTPRequestHandler):
    # Same no-store serving pattern as design-lab, with explicit routes.
    def __init__(self, *args, preview, **kwargs):
        self.preview = preview
        super().__init__(*args, **kwargs)

    def end_headers(self):
        self.send_header('Cache-Control', 'no-store, max-age=0')
        self.send_header('Content-Security-Policy', CSP + ('; sandbox' if unquote(urlsplit(self.path).path) == '/image' else ''))
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Referrer-Policy', 'no-referrer')
        super().end_headers()

    def do_GET(self):
        hosts = self.headers.get_all('Host', [])
        if len(hosts) != 1 or hosts[0].lower() not in self.server.allowed_hosts:
            self.send_error(421, 'Unrecognized preview host')
            return
        try:
            status, mime, body = self.preview.response(self.path)
        except (OSError, ValueError, UnicodeError):
            status, mime, body = 404, 'text/plain', b'File unavailable'
        self.send_response(status)
        self.send_header('Content-Type', mime + ('; charset=utf-8' if mime.startswith('text/') else ''))
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(body)

    do_HEAD = do_GET


def tailnet(port, run):
    """Return (URL, warning); runner injection keeps tests off the real tailnet."""
    try:
        status = run(['tailscale', 'status', '--json'])
        data = json.loads(status.stdout) if status.returncode == 0 else {}
        dns = data.get('Self', {}).get('DNSName', '').rstrip('.')
        if data.get('BackendState') != 'Running' or not re.fullmatch(r'[A-Za-z0-9.-]+', dns):
            return None, 'Tailscale unavailable; use the local URL.'
        result = run(['tailscale', 'serve', '--bg', '--https=' + str(port), str(port)])
        if result.returncode:
            return None, 'Tailscale serve failed; use the local URL. ' + result.stderr.strip()
        return 'https://' + dns + ':' + str(port), None
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None, 'Tailscale unavailable; use the local URL.'


class TailnetProxy:
    """Own one Serve endpoint; close is safe from both finally and atexit."""
    def __init__(self, port, run):
        self.port, self.run, self.active = port, run, False

    def start(self):
        url, warning = tailnet(self.port, self.run)
        self.active = url is not None
        return url, warning

    def close(self):
        if not self.active:
            return
        try:
            result = self.run(['tailscale', 'serve', '--https=' + str(self.port), 'off'])
            if result.returncode == 0:
                self.active = False
                return
        except (OSError, subprocess.TimeoutExpired):
            pass
        print('Cleanup failed; run tailscale serve --https=' + str(self.port) + ' off', file=sys.stderr)


def terminate(signum, frame):
    raise SystemExit(128 + signum)


def route_address():
    # UDP connect selects a route without sending a packet.
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.connect(('192.0.2.1', 80))
        return sock.getsockname()[0]


def lan_ip(address=route_address):
    ip = ipaddress.IPv4Address(address())
    if not any(ip in ipaddress.ip_network(net) for net in ('10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16')):
        raise ValueError('No private LAN IPv4 address on the default route. Check Wi-Fi or use --local-only.')
    return str(ip)


def serve(servers):
    with ExitStack() as stack:
        for server in servers[1:]:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            stack.callback(server.shutdown)
        servers[0].serve_forever()


def main(argv=None, *, detect=lan_ip, bind=http.server.ThreadingHTTPServer, listen=serve,
         run=functools.partial(subprocess.run, capture_output=True, text=True, timeout=15)):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('inputs', nargs='+', help='Files, directories or quoted globs; optional label=path')
    parser.add_argument('--mode', choices=['files', 'versions'], default='files')
    parser.add_argument('--root', action='append', default=[], help='Additional allowed image root (repeatable)')
    parser.add_argument('--port', type=int, default=0, help='0 selects a free port')
    access = parser.add_mutually_exclusive_group()
    access.add_argument('--local-only', action='store_true', help='Loopback only, without Tailscale')
    access.add_argument('--lan', action='store_true', help='Expose to every device on a trusted LAN without Tailscale')
    args = parser.parse_args(argv)
    with ExitStack() as stack:
        try:
            preview = Preview(args.inputs, args.mode, args.root)
            hosts = ['127.0.0.1'] + ([detect()] if args.lan else [])
            handler = functools.partial(NoStore, preview=preview)
            servers = []
            port = args.port
            for host in hosts:
                server = bind((host, port), handler)
                stack.callback(server.server_close)
                servers.append(server)
                port = server.server_address[1]
        except (ValueError, OSError) as error:
            parser.error(str(error))

        allowed = {f'{host}:{port}' for host in hosts + ['localhost']}
        previous_term = signal.signal(signal.SIGTERM, terminate)
        stack.callback(signal.signal, signal.SIGTERM, previous_term)
        tail_url = None
        if not (args.local_only or args.lan):
            proxy = TailnetProxy(port, run)
            atexit.register(proxy.close)
            stack.callback(proxy.close)
            tail_url, warning = proxy.start()
            if tail_url:
                allowed.add(urlsplit(tail_url).netloc.lower())
            print('Tailscale: ' + tail_url if tail_url else warning, flush=True)
        for server in servers:
            server.allowed_hosts = allowed
        print(f'Local: http://127.0.0.1:{port}', flush=True)
        if args.lan:
            print(f'LAN: http://{hosts[1]}:{port}', flush=True)
        print('Stop: kill ' + str(os.getpid()) + ('; tailscale serve --https=' + str(port) + ' off' if tail_url else ''), flush=True)
        try:
            listen(servers)
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()
