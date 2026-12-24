#!/usr/bin/env python3
"""Record the README's animated examples.

Neovim hands its own render output to any client that attaches as a UI: `grid_line` events carrying
each cell's text and a highlight id, and `hl_attr_define` events carrying the colours behind those
ids. That is the same stream a terminal receives and paints, so capturing it and drawing the cells
with a monospace font gives a true frame of what iris put on screen, extmarks included, without
needing a terminal or a display. The one thing a terminal draws for itself is the cursor cell, so
this draws that from the cursor's own highlight.

Needs: nvim, Pillow, ffmpeg, and a monospace TTF. Nothing else.

Usage: python3 capture.py [scene ...]   (default: every scene)
"""
import os
import shutil
import struct
import subprocess
import sys
import threading
import time

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
COLS, ROWS = 84, 24
CW, CH = 9, 19                                     # cell size in pixels
FPS, SECONDS = 15, 2.4
FONT = next((p for p in (
    '/usr/share/fonts/TTF/IosevkaNerdFontMono-Regular.ttf',
    '/usr/share/fonts/TTF/JetBrainsMonoNerdFontMono-Regular.ttf',
    '/usr/share/fonts/TTF/DejaVuSansMono.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
) if os.path.exists(p)), None)
BOLD = FONT.replace('Regular', 'Bold') if FONT else None


# ----------------------------------------------------------------- msgpack, only what nvim uses

def pack(o):
    if o is None:
        return b'\xc0'
    if o is True:
        return b'\xc3'
    if o is False:
        return b'\xc2'
    if isinstance(o, int):
        if 0 <= o < 128:
            return struct.pack('B', o)
        if -32 <= o < 0:
            return struct.pack('b', o)
        if -0x80000000 <= o < 0x80000000:
            return b'\xd2' + struct.pack('>i', o)
        return b'\xd3' + struct.pack('>q', o)
    if isinstance(o, float):
        return b'\xcb' + struct.pack('>d', o)
    if isinstance(o, str):
        b = o.encode()
        if len(b) < 32:
            return struct.pack('B', 0xa0 | len(b)) + b
        return b'\xda' + struct.pack('>H', len(b)) + b
    if isinstance(o, (list, tuple)):
        head = struct.pack('B', 0x90 | len(o)) if len(o) < 16 else b'\xdc' + struct.pack('>H', len(o))
        return head + b''.join(pack(x) for x in o)
    if isinstance(o, dict):
        head = struct.pack('B', 0x80 | len(o)) if len(o) < 16 else b'\xde' + struct.pack('>H', len(o))
        return head + b''.join(pack(k) + pack(v) for k, v in o.items())
    raise TypeError(type(o))


class Reader:
    """Pulls one msgpack value at a time off a blocking stream."""

    def __init__(self, f):
        self.f = f

    def take(self, n):
        out = b''
        while len(out) < n:
            chunk = self.f.read(n - len(out))
            if not chunk:
                raise EOFError
            out += chunk
        return out

    def n(self, fmt, size):
        return struct.unpack(fmt, self.take(size))[0]

    def read(self):
        b = self.take(1)[0]
        if b < 0x80:
            return b
        if b >= 0xe0:
            return b - 256
        if 0x80 <= b <= 0x8f:
            return {self.read(): self.read() for _ in range(b & 0xf)}
        if 0x90 <= b <= 0x9f:
            return [self.read() for _ in range(b & 0xf)]
        if 0xa0 <= b <= 0xbf:
            return self.take(b & 0x1f).decode('utf-8', 'replace')
        if b == 0xc0:
            return None
        if b == 0xc2:
            return False
        if b == 0xc3:
            return True
        if b == 0xc4:
            return self.take(self.n('>B', 1))
        if b == 0xc5:
            return self.take(self.n('>H', 2))
        if b == 0xc6:
            return self.take(self.n('>I', 4))
        if b in (0xc7, 0xc8, 0xc9):                               # ext: buffer and window handles
            size = self.n(*{0xc7: ('>B', 1), 0xc8: ('>H', 2), 0xc9: ('>I', 4)}[b])
            self.take(1)
            return self.take(size)
        if b == 0xca:
            return self.n('>f', 4)
        if b == 0xcb:
            return self.n('>d', 8)
        if b in (0xcc, 0xcd, 0xce, 0xcf):
            return self.n(*{0xcc: ('>B', 1), 0xcd: ('>H', 2), 0xce: ('>I', 4), 0xcf: ('>Q', 8)}[b])
        if b in (0xd0, 0xd1, 0xd2, 0xd3):
            return self.n(*{0xd0: ('>b', 1), 0xd1: ('>h', 2), 0xd2: ('>i', 4), 0xd3: ('>q', 8)}[b])
        if b in (0xd4, 0xd5, 0xd6, 0xd7, 0xd8):                   # fixext
            size = 1 << (b - 0xd4)
            self.take(1)
            return self.take(size)
        if b in (0xd9, 0xda, 0xdb):
            return self.take(self.n(*{0xd9: ('>B', 1), 0xda: ('>H', 2), 0xdb: ('>I', 4)}[b])).decode('utf-8', 'replace')
        if b in (0xdc, 0xdd):
            return [self.read() for _ in range(self.n(*{0xdc: ('>H', 2), 0xdd: ('>I', 4)}[b]))]
        if b in (0xde, 0xdf):
            return {self.read(): self.read() for _ in range(self.n(*{0xde: ('>H', 2), 0xdf: ('>I', 4)}[b]))}
        raise ValueError(f'msgpack byte {b:#x}')


# ----------------------------------------------------------------- the screen nvim is drawing

class Screen:
    def __init__(self, cols, rows):
        self.cols, self.rows = cols, rows
        self.clear()
        self.hl = {0: {}}
        self.fg, self.bg = 0xd0d0d0, 0x101010
        self.cursor = (0, 0)
        self.cursor_hl = 0
        self.modes = []
        self.lock = threading.Lock()

    def clear(self):
        self.cells = [[(' ', 0) for _ in range(self.cols)] for _ in range(self.rows)]

    def handle(self, events):
        with self.lock:
            for ev in events:
                fn = getattr(self, '_' + ev[0], None)
                if fn:
                    for args in ev[1:]:
                        fn(*args)

    def _grid_resize(self, _g, cols, rows):
        self.cols, self.rows = cols, rows
        self.clear()

    def _grid_clear(self, _g):
        self.clear()

    def _default_colors_set(self, fg, bg, *_):
        if fg >= 0:
            self.fg = fg
        if bg >= 0:
            self.bg = bg

    def _hl_attr_define(self, hid, rgb, *_):
        self.hl[hid] = rgb

    def _mode_info_set(self, _enabled, modes):
        self.modes = modes

    def _mode_change(self, _name, idx):
        if idx < len(self.modes):
            self.cursor_hl = self.modes[idx].get('attr_id', 0)

    def _grid_cursor_goto(self, _g, row, col):
        self.cursor = (row, col)

    def _grid_scroll(self, _g, top, bot, left, right, rows, _cols):
        rng = range(top, bot - rows) if rows > 0 else range(bot - 1, top - rows - 1, -1)
        for y in rng:
            self.cells[y][left:right] = self.cells[y + rows][left:right]

    def _grid_line(self, _g, row, col, cells, *_):
        hid = 0
        for cell in cells:
            text = cell[0]
            if len(cell) > 1:
                hid = cell[1]
            for _ in range(cell[2] if len(cell) > 2 else 1):
                if col < self.cols and row < self.rows:
                    self.cells[row][col] = (text, hid)
                col += 1

    def snapshot(self):
        with self.lock:
            return ([row[:] for row in self.cells], dict(self.hl), self.fg, self.bg,
                    self.cursor, self.cursor_hl)


def rgb(v):
    return ((v >> 16) & 255, (v >> 8) & 255, v & 255)


def draw(shot, font, bold):
    cells, hl, dfg, dbg, cursor, chl = shot
    rows, cols = len(cells), len(cells[0])
    img = Image.new('RGB', (cols * CW, rows * CH), rgb(dbg))
    d = ImageDraw.Draw(img)
    for y, line in enumerate(cells):
        for x, (text, hid) in enumerate(line):
            a = hl.get(hid, {})
            fg, bg = a.get('foreground', dfg), a.get('background', dbg)
            if a.get('reverse'):
                fg, bg = bg, fg
            if (y, x) == cursor:
                ca = hl.get(chl, {})
                # a cursor highlight that only reverses takes the cell's own colours
                bg = ca.get('background', ca.get('foreground', fg))
                fg = ca.get('foreground', dbg) if 'background' in ca else dbg
            if bg != dbg:
                d.rectangle([x * CW, y * CH, (x + 1) * CW - 1, (y + 1) * CH - 1], fill=rgb(bg))
            if text and text != ' ':
                d.text((x * CW, y * CH + 1), text, font=bold if a.get('bold') else font, fill=rgb(fg))
    return img


# ----------------------------------------------------------------- the client

class Nvim:
    def __init__(self, argv):
        self.p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, cwd=ROOT)
        self.screen = Screen(COLS, ROWS)
        self.msgid, self.replies = 0, {}
        self.lock = threading.Lock()
        threading.Thread(target=self._pump, daemon=True).start()

    def _pump(self):
        r = Reader(self.p.stdout)
        try:
            while True:
                m = r.read()
                if m[0] == 1:
                    self.replies[m[1]] = (m[2], m[3])
                elif m[0] == 2 and m[1] == 'redraw':
                    self.screen.handle(m[2])
        except (EOFError, ValueError, struct.error):
            pass

    def call(self, method, *args):
        with self.lock:
            self.msgid += 1
            mid = self.msgid
            self.p.stdin.write(pack([0, mid, method, list(args)]))
            self.p.stdin.flush()
        for _ in range(4000):
            if mid in self.replies:
                err, res = self.replies.pop(mid)
                if err:
                    raise RuntimeError(f'{method}: {err}')
                return res
            time.sleep(.005)
        raise TimeoutError(method)

    def lua(self, src):
        return self.call('nvim_exec_lua', src, [])

    def close(self):
        try:
            self.p.stdin.close()
        except OSError:
            pass
        self.p.terminate()
        self.p.wait(timeout=5)


SETUP = f'''
vim.opt.termguicolors = true
vim.opt.number = true
vim.opt.signcolumn = 'yes'
vim.opt.laststatus = 2
vim.opt.ruler = false
vim.opt.showcmd = false
vim.opt.fillchars = {{ eob = ' ' }}
vim.cmd('syntax on')
vim.cmd('colorscheme habamax')
vim.cmd('edit {ROOT}/lua/iris/fx/oceanic.lua')
vim.cmd('normal! 1G')
require('iris').setup({{}})
'''


def record(scene, frames):
    # rtp before plugins load, so plugin/iris.lua defines :Iris the way a user has it
    nv = Nvim(['nvim', '--embed', '--clean', '--cmd', f'set rtp^={ROOT}'])
    nv.call('nvim_ui_attach', COLS, ROWS, {'rgb': True, 'ext_linegrid': True})
    nv.lua(SETUP)
    nv.lua(scene['setup'])
    # the command reports what it applied; that line is feedback, not part of the picture
    nv.lua("vim.api.nvim_echo({}, false, {}) vim.cmd('redraw')")
    time.sleep(.4)
    font = ImageFont.truetype(FONT, 15)
    bold = ImageFont.truetype(BOLD or FONT, 15)
    out = []
    step = 1.0 / FPS
    start = time.monotonic()
    for i in range(frames):
        target = start + i * step
        now = time.monotonic()
        if target > now:
            time.sleep(target - now)
        if scene.get('at') and i in scene['at']:
            nv.lua(scene['at'][i])
        out.append(draw(nv.screen.snapshot(), font, bold))
    nv.close()
    return out


def gif(frames, path):
    tmp = path + '.frames'
    os.makedirs(tmp, exist_ok=True)
    for i, f in enumerate(frames):
        f.save(os.path.join(tmp, f'{i:04d}.png'))
    pal = os.path.join(tmp, 'pal.png')
    common = ['-y', '-loglevel', 'error', '-framerate', str(FPS), '-i', os.path.join(tmp, '%04d.png')]
    subprocess.run(['ffmpeg', *common, '-vf', 'palettegen=max_colors=128:stats_mode=diff', pal], check=True)
    subprocess.run(['ffmpeg', *common, '-i', pal, '-lavfi',
                    'paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle', '-loop', '0', path], check=True)
    shutil.rmtree(tmp)
    return os.path.getsize(path)


# A scene runs exactly what the README's snippet beside it shows, so a published picture cannot
# drift from the code: change one and the other stops matching. Scenes with no snippet in the README
# yet are kept here because they are what the next examples are being shaped from.
SCENES = {
    # 1: every group in the window rotating through the wheel together
    'rainbow': {'setup': "vim.cmd('Iris window rainbow(speed=0.42)')"},
    # 7: the same look, now a wiring of primitives rather than a named effect
    'rain': {'setup': "vim.cmd('Iris background rain(density=0.003)')"},
    'speckle': {'setup': "vim.cmd([[Iris background galaxy(density=0.05, color='#3f4a5c')]])"},
    'glint': {'setup': "vim.cmd('Iris background glint(speed=0.3)')"},
    'tvstatic': {'setup': "vim.cmd('Iris void static(amount=0.25)')"},
    'wiring': {'setup': "local iris, n = require('iris'), require('iris.node')\n"
                        "iris.apply({ target = 'background', graph = n.colorize({\n"
                        "  of = n.shape({\n"
                        "    at = n.loop({ of = n.scatter({ density = 0.015, speed = 0.8 }), times = 3, delay = 0.2 }),\n"
                        "    kind = 'ring',\n"
                        "    radius = n.envelope({ from = 0.4, to = 6, shape = 'ease_out' }),\n"
                        "    fade = n.envelope({ from = 0.9, to = 0, shape = 'linear' }),\n"
                        "  }),\n"
                        "  color = '#9fd8ff',\n"
                        "}) })"},
    # 2: a dense field behind the text, the text itself untouched
    'oceanic': {'setup': "vim.cmd('Iris background oceanic(speed=0.3, frequency=2.4, intensity=0.7)')"},
    # 3: stars born and dying past the end of every line
    'galaxy': {'setup': "vim.cmd('Iris void galaxy(density=0.12, speed=0.7)')"},
    # 4: the same point effect landing on the characters instead of the gaps
    'cells': {'setup': "vim.cmd('Iris cells galaxy(density=0.1, speed=0.8)')"},
    # 5: one effect narrowed to the foreground, another to a named set of groups
    'scope': {'setup': "local iris, fx = require('iris'), require('iris.fx')\n"
                       "iris.apply({ target = 'window', channels = { 'fg' },\n"
                       "  effects = { fx.rainbow({ speed = 0.5, min_saturation = 0.65 }) } })\n"
                       "iris.apply({ target = 'group:chrome',\n"
                       "  effects = { fx.rainbow({ speed = 0.5, min_saturation = 0.65 }) } })"},
    # 6: a binding that only runs in insert mode, with the mode changing mid-recording
    'condition': {'setup': "local fx = require('iris.fx')\n"
                           "require('iris').setup({ bindings = {\n"
                           "  { target = 'window', when = 'mode:i',\n"
                           "    effects = { fx.toward({ color = '#2a6b3f', amount = 0.45 }) } },\n"
                           "} })",
                  'at': {8: "vim.api.nvim_feedkeys('i', 'n', false)",
                         26: "vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes('<Esc>', true, false, true), 'n', false)"}},
}


def main(names):
    assert FONT, 'no monospace TTF found'
    for name in names:
        t = time.monotonic()
        path = os.path.join(HERE, f'{name}.gif')
        size = gif(record(SCENES[name], int(FPS * SECONDS)), path)
        print(f'{name:12} {size / 1024:7.0f} KiB  {time.monotonic() - t:5.1f}s')


if __name__ == '__main__':
    main(sys.argv[1:] or list(SCENES))
