"""Add the browser loading screen to a fresh Godot release before compression."""
import argparse
import base64
import hashlib
import io
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / 'Project/project-keynes/assets/ui/tabletop'


def artwork():
    from PIL import Image, ImageOps

    def image(name):
        with Image.open(ART / (name + '.webp')) as source:
            return source.convert('RGBA')

    def encode(im, width, quality):
        im.thumbnail((width, 1600), Image.Resampling.LANCZOS)
        output = io.BytesIO()
        im.save(output, 'WEBP', quality=quality, method=6)
        return base64.b64encode(output.getvalue()).decode('ascii')

    # Match the fully opened tabletop in papercut_atlas_backdrop.gd.
    stage = image('harbour')
    w, h = stage.size
    if (w, h) != (1672, 941):
        raise ValueError('unreviewed harbour dimensions')
    for name, left, foot in [('quay', 465, 717), ('moored_ship', 1304, 716)]:
        layer = image(name)
        stage.alpha_composite(layer, (left, foot - layer.height))
    stage.alpha_composite(image('pennant').resize((211, 50)), (1340, 49))
    for name, x, y, scale in [('vendor', .59, .60, .26), ('porter', .71, .86, .35), ('smith', .48, .94, .44)]:
        actor = image(name)
        if name != 'smith':
            actor = ImageOps.mirror(actor)
        height = round(h * scale)
        actor = actor.resize((round(actor.width * height / actor.height), height), Image.Resampling.LANCZOS)
        stage.alpha_composite(actor, (round(w * x - actor.width / 2), round(h * y - height)))
    return encode(stage.convert('RGB'), 1280, 81), encode(image('scroll'), 340, 78)


def patch(html, worker, menu):
    script = '<script src="ProjectKeynes.js"></script>'
    failure = 'function displayFailureNotice(err) {'
    hidden = "setStatusMode('hidden');"
    if 'pk-front' in html or any(html.count(token) != 1 for token in (script, failure, hidden, 'id="status"')):
        raise ValueError('unexpected or already patched Godot shell')
    html = html.replace(script, menu + '\n' + script)
    html = html.replace(failure, failure + '\n\t\twindow.pkCloseFront?.();')
    # A stale cached game without the handoff must still expose its own menu.
    html = html.replace(hidden, hidden + '\n\t\t\twindow.pkFrontStarted?.();\n\t\t\tif(window.pkCloseFront) setTimeout(() => window.pkCloseFront?.(), 10000);')
    digest = hashlib.sha256((html + worker).encode('utf8')).hexdigest()[:16]
    worker, n = re.subn(r"const CACHE_VERSION = '[a-f0-9|]+';", f"const CACHE_VERSION = '{digest}';", worker)
    if n != 1:
        raise ValueError('unexpected service worker cache version')
    return html, worker


def install(root):
    html, worker = root / 'ProjectKeynes.html', root / 'ProjectKeynes.service.worker.js'
    menu = Path(__file__).with_name('web').joinpath('pk_front_menu.html').read_text('utf8')
    stage, scroll = artwork()
    menu = menu.replace('__STAGE__', stage).replace('__SCROLL__', scroll)
    page, sw = patch(html.read_bytes().decode(), worker.read_bytes().decode(), menu)
    html.write_bytes(page.encode())
    worker.write_bytes(sw.encode())
    print(f'[front-menu] added {len(menu.encode())} bytes before compression')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', required=True, type=Path)
    install(parser.parse_args().root)
