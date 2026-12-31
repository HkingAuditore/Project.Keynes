"""Run the packaged Web entry under both header policies in a fresh browser profile."""
import argparse
import functools
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import threading
import time
from urllib.parse import urlsplit

from playwright.sync_api import sync_playwright


class Assets(SimpleHTTPRequestHandler):
    def end_headers(self):
        if self.server.isolated:
            self.send_header("Cross-Origin-Opener-Policy", "same-origin")
            self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, *args):
        pass

    def copyfile(self, source, outputfile):
        # Closing the context cancels speculative browser fetches.
        try:
            super().copyfile(source, outputfile)
        except (ConnectionResetError, BrokenPipeError):
            pass

    def do_POST(self):
        self.rfile.read(int(self.headers.get('Content-Length', 0)))
        self.send_response(204)
        self.end_headers()


def exercise(browser, root, case, isolated, query, expected, days, timeout):
    handler = functools.partial(Assets, directory=str(root))
    with ThreadingHTTPServer(('127.0.0.1', 0), handler) as server:
        server.isolated = isolated
        threading.Thread(target=server.serve_forever, daemon=True).start()
        context = browser.new_context(is_mobile=case == 'mobile', has_touch=case == 'mobile',
                                      viewport={'width': 844, 'height': 390} if case == 'mobile' else {'width': 960, 'height': 540})
        try:
            page = context.new_page()
            seen, errors, milestones = [], [], []

            def log(msg):
                text = msg.text
                if '[autotest]' in text or '[web-start]' in text or 'Godot Engine' in text:
                    print(case, text[:300], flush=True)
                    milestones.append(text)
                if msg.type == 'error' and len(errors) < 10:
                    print(case, 'console', text[:240], flush=True)
                    errors.append(text[:350])

            page.on('console', log)
            page.on('pageerror', lambda error: errors.append(str(error)[:350]) if len(errors)<10 else None)
            context.on('request', lambda request: seen.append(urlsplit(request.url).path.lstrip('/')))
            if case == 'blocked':
                page.add_init_script("Object.defineProperty(window, 'SharedArrayBuffer', {value:undefined});")
            if case == 'no-gl':
                page.add_init_script("HTMLCanvasElement.prototype.getContext = () => null")
            url = f'http://127.0.0.1:{server.server_port}/ProjectKeynes.html?{query}'
            if days:
                url += f'&autotest=1&days={days}&size=40x28&speed=2&seed=20260727&quality=low'
            page.goto(url, wait_until='domcontentloaded', timeout=timeout*1000)
            assert page.evaluate('window.pkRuntime') == expected
            assert page.evaluate('window.crossOriginIsolated') == isolated
            end = time.monotonic()+timeout
            while time.monotonic() < end:
                page.wait_for_timeout(300)
                notice = page.evaluate("document.getElementById('status-notice')?.textContent || ''")
                if case == 'no-gl' and 'WebGL2' in notice:
                    assert not any(s.endswith(('.wasm','.pck')) for s in seen)
                    break
                if notice or any('autotest_fail' in m for m in milestones):
                    raise AssertionError(notice or 'game rejected session')
                if days:
                    if any('autotest_pass' in m for m in milestones):
                        break
                elif page.evaluate("!document.getElementById('status') && !document.getElementById('pk-front')"):
                    break
            else:
                raise AssertionError('boot timeout')
            if case != 'no-gl':
                compat = expected == 'compat'
                exe = 'PKCompat' if compat else 'ProjectKeynes'
                other = 'ProjectKeynes' if compat else 'PKCompat'
                assert 'ProjectKeynes.pck' in seen
                for suffix in ['.js','.wasm','.side.wasm']:
                    assert exe+suffix in seen and other+suffix not in seen, (suffix, seen[:20])
                native = {s for s in seen if s.startswith('libdots_ext.') and s.endswith('.wasm')}
                assert len(native) == 1 and ('.nothreads.' in next(iter(native))) == compat, native
            print(case, 'PASS', expected, flush=True)
        except Exception:
            print(case, 'errors', errors, 'requests', seen[:22], flush=True)
            raise
        finally:
            context.close()
            server.shutdown()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path('WebBuild'))
    parser.add_argument('--browser', help='local Chromium or Edge executable')
    parser.add_argument('--days', type=int, default=0)
    parser.add_argument('--timeout', type=int, default=180)
    parser.add_argument('--case', action='append', choices=['mobile', 'desktop', 'manual', 'blocked', 'no-gl'])
    args = parser.parse_args()
    cases = [('mobile', False, '', 'compat'), ('desktop', True, '', 'standard'),
             ('manual', True, 'runtime=compat', 'compat'), ('blocked', True, '', 'compat'),
             ('no-gl', True, '', 'standard')]
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=args.browser, headless=True,
                                    args=['--enable-unsafe-swiftshader'])
        try:
            for row in cases:
                if not args.case or row[0] in args.case:
                    exercise(browser, args.root, *row, args.days, args.timeout)
        finally:
            browser.close()
