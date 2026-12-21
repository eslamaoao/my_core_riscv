"""Generate the AutoRV IF-stage block diagrams.

One description per diagram produces:
  * a page in AutoRV_IF_stage.drawio (open and edit in draw.io / diagrams.net)
  * an SVG (svg/) and a PNG (this folder, drawn with Pillow) for the spec doc
"""
import html
import pathlib

OUT = pathlib.Path(__file__).resolve().parent
FONTS = {False: ('C:/Windows/Fonts/arial.ttf', 'LiberationSans-Regular.ttf'),
         True: ('C:/Windows/Fonts/arialbd.ttf', 'LiberationSans-Bold.ttf')}

KIND = {
    'outer': ('#f7fbff', '#6c8ebf', False),
    'block': ('#dae8fc', '#6c8ebf', False),
    'logic': ('#ffe6cc', '#d79b00', False),
    'reg':   ('#fff2cc', '#d6b656', False),
    'mem':   ('#d5e8d4', '#82b366', False),
    'mux':   ('#e1d5e7', '#9673a6', False),
    'ext':   ('#f5f5f5', '#666666', True),
    'group': ('none',    '#666666', True),
    'state': ('#dae8fc', '#6c8ebf', False),
    'tag':   ('#f8cecc', '#b85450', False),
    'lane':  ('#fbfbfb', '#999999', True),
}
WIRE = {'data': '#000000', 'ctrl': '#b85450'}
CW = 6.6  # approx. width of one 12 px character


def esc(s):
    return html.escape(s, quote=True)


class Dia:
    def __init__(self, name, w, h):
        self.name, self.w, self.h = name, w, h
        self.items = []

    # ---- primitives -------------------------------------------------
    def box(self, x, y, w, h, lines, kind='logic', fs=12, align='center', valign='top', bold_first=True):
        if isinstance(lines, str):
            lines = lines.split('\n')
        self.items.append(('box', dict(x=x, y=y, w=w, h=h, lines=lines, kind=kind, fs=fs,
                                       align=align, valign=valign, bold=bold_first)))

    def ellipse(self, cx, cy, w, h, lines, kind='state', fs=12):
        if isinstance(lines, str):
            lines = lines.split('\n')
        self.items.append(('ell', dict(x=cx - w / 2, y=cy - h / 2, w=w, h=h, lines=lines, kind=kind, fs=fs)))

    def mux(self, x, y, w, h, label=''):
        self.items.append(('mux', dict(x=x, y=y, w=w, h=h, label=label)))

    def text(self, x, y, s, fs=12, anchor='start', bold=False, color='#000000', bg=False):
        self.items.append(('text', dict(x=x, y=y, s=s, fs=fs, anchor=anchor, bold=bold, color=color, bg=bg)))

    def wire(self, pts, kind='data', arrow=True, width=1.3):
        self.items.append(('wire', dict(pts=pts, kind=kind, arrow=arrow, width=width)))

    def dot(self, x, y, kind='data'):
        self.items.append(('dot', dict(x=x, y=y, kind=kind)))

    def label(self, x, y, s, anchor='start', fs=11, kind='data'):
        self.text(x, y, s, fs=fs, anchor=anchor, color=('#7a2e2b' if kind == 'ctrl' else '#1a1a1a'), bg=True)

    # ---- SVG ----------------------------------------------------------
    def svg(self):
        o = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" '
             f'viewBox="0 0 {self.w} {self.h}" font-family="Helvetica, Arial, sans-serif">',
             '<defs>',
             '<marker id="ad" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
             '<path d="M0 0L10 5L0 10z" fill="#000000"/></marker>',
             '<marker id="ac" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
             '<path d="M0 0L10 5L0 10z" fill="#b85450"/></marker>',
             '</defs>',
             f'<rect x="0" y="0" width="{self.w}" height="{self.h}" fill="#ffffff"/>']
        for t, a in self.items:
            if t == 'box':
                fill, stroke, dashed = KIND[a['kind']]
                da = ' stroke-dasharray="6 4"' if dashed else ''
                o.append(f'<rect x="{a["x"]}" y="{a["y"]}" width="{a["w"]}" height="{a["h"]}" rx="8" '
                         f'fill="{fill}" stroke="{stroke}" stroke-width="1.3"{da}/>')
                o.append(self._svg_lines(a))
            elif t == 'ell':
                fill, stroke, _ = KIND[a['kind']]
                o.append(f'<ellipse cx="{a["x"] + a["w"] / 2}" cy="{a["y"] + a["h"] / 2}" rx="{a["w"] / 2}" '
                         f'ry="{a["h"] / 2}" fill="{fill}" stroke="{stroke}" stroke-width="1.3"/>')
                a2 = dict(a, align='center', valign='middle', bold=True)
                o.append(self._svg_lines(a2))
            elif t == 'mux':
                x, y, w, h = a['x'], a['y'], a['w'], a['h']
                fill, stroke, _ = KIND['mux']
                pts = f'{x},{y} {x + w},{y + h * 0.2} {x + w},{y + h * 0.8} {x},{y + h}'
                o.append(f'<polygon points="{pts}" fill="{fill}" stroke="{stroke}" stroke-width="1.3"/>')
                if a['label']:
                    a2 = dict(x=x, y=y, w=w, h=h, lines=a['label'].split('\n'), fs=11,
                              align='center', valign='middle', bold=False)
                    o.append(self._svg_lines(a2))
            elif t == 'text':
                lines = a['s'].split('\n')
                fw = ' font-weight="bold"' if a['bold'] else ''
                halo = (' stroke="#ffffff" stroke-width="4" paint-order="stroke" stroke-linejoin="round"'
                        if a['bg'] else '')
                for i, ln in enumerate(lines):
                    o.append(f'<text x="{a["x"]}" y="{a["y"] + i * (a["fs"] + 3)}" font-size="{a["fs"]}" '
                             f'text-anchor="{a["anchor"]}" fill="{a["color"]}"{fw}{halo}>{esc(ln)}</text>')
            elif t == 'wire':
                col = WIRE[a['kind']]
                pts = ' '.join(f'{x},{y}' for x, y in a['pts'])
                mk = (' marker-end="url(#ac)"' if a['kind'] == 'ctrl' else ' marker-end="url(#ad)"') if a['arrow'] else ''
                o.append(f'<polyline points="{pts}" fill="none" stroke="{col}" stroke-width="{a["width"]}"{mk}/>')
            elif t == 'dot':
                o.append(f'<circle cx="{a["x"]}" cy="{a["y"]}" r="3.2" fill="{WIRE[a["kind"]]}"/>')
        o.append('</svg>')
        return '\n'.join(o)

    def _svg_lines(self, a):
        fs = a['fs']
        lh = fs + 4
        n = len(a['lines'])
        if a['valign'] == 'middle':
            y0 = a['y'] + a['h'] / 2 - (n * lh) / 2 + fs
        else:
            y0 = a['y'] + fs + 7
        if a['align'] == 'center':
            x, anchor = a['x'] + a['w'] / 2, 'middle'
        else:
            x, anchor = a['x'] + 10, 'start'
        out = []
        for i, ln in enumerate(a['lines']):
            fw = ' font-weight="bold"' if (i == 0 and a['bold']) else ''
            out.append(f'<text x="{x}" y="{y0 + i * lh}" font-size="{fs}" text-anchor="{anchor}" fill="#000000"{fw}>{esc(ln)}</text>')
        return '\n'.join(out)

    # ---- PNG (Pillow) ---------------------------------------------------
    def png(self, path, S=2):
        from PIL import Image, ImageDraw, ImageFont
        im = Image.new('RGB', (int(self.w * S), int(self.h * S)), '#ffffff')
        dr = ImageDraw.Draw(im)
        fonts = {}

        def font(fs, bold=False):
            k = (round(fs * S), bold)
            if k not in fonts:
                # Arial on Windows, Liberation Sans (same letter widths) on Linux
                for name in FONTS[bold]:
                    try:
                        fonts[k] = ImageFont.truetype(name, k[0])
                        break
                    except OSError:
                        continue
                else:
                    raise OSError('No usable font found, see FONTS')
            return fonts[k]

        def P(x, y):
            return (x * S, y * S)

        def dashed(pts, col, w):
            import math
            for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
                L = math.hypot(x1 - x0, y1 - y0)
                if L == 0:
                    continue
                t = 0
                while t < L:
                    t2 = min(t + 6, L)
                    dr.line([P(x0 + (x1 - x0) * t / L, y0 + (y1 - y0) * t / L),
                             P(x0 + (x1 - x0) * t2 / L, y0 + (y1 - y0) * t2 / L)], fill=col, width=int(w * S))
                    t += 10

        def lines_text(a):
            fs = a['fs']; lh = fs + 4; n = len(a['lines'])
            y0 = a['y'] + a['h'] / 2 - (n * lh) / 2 + fs if a['valign'] == 'middle' else a['y'] + fs + 7
            if a['align'] == 'center':
                x, anc = a['x'] + a['w'] / 2, 'ms'
            else:
                x, anc = a['x'] + 10, 'ls'
            for i, ln in enumerate(a['lines']):
                if ln:
                    dr.text(P(x, y0 + i * lh), ln, fill='#000000', font=font(fs, i == 0 and a['bold']), anchor=anc)

        def arrowhead(p0, p1, col):
            import math
            (x0, y0), (x1, y1) = p0, p1
            ang = math.atan2(y1 - y0, x1 - x0)
            L, W = 8, 3.6
            bx, by = x1 - L * math.cos(ang), y1 - L * math.sin(ang)
            pts = [P(x1, y1), P(bx + W * math.sin(ang), by - W * math.cos(ang)), P(bx - W * math.sin(ang), by + W * math.cos(ang))]
            dr.polygon(pts, fill=col)

        for t, a in self.items:
            if t == 'box':
                fill, stroke, dash = KIND[a['kind']]
                box = [P(a['x'], a['y']), P(a['x'] + a['w'], a['y'] + a['h'])]
                if dash:
                    if fill != 'none':
                        dr.rounded_rectangle(box, radius=8 * S, fill=fill)
                    x, y, w, h = a['x'], a['y'], a['w'], a['h']
                    dashed([(x + 8, y), (x + w - 8, y)], stroke, 1.3); dashed([(x + 8, y + h), (x + w - 8, y + h)], stroke, 1.3)
                    dashed([(x, y + 8), (x, y + h - 8)], stroke, 1.3); dashed([(x + w, y + 8), (x + w, y + h - 8)], stroke, 1.3)
                    for cx, cy, st in [(x, y, 180), (x + w - 16, y, 270), (x, y + h - 16, 90), (x + w - 16, y + h - 16, 0)]:
                        dr.arc([P(cx, cy), P(cx + 16, cy + 16)], st, st + 90, fill=stroke, width=int(1.3 * S))
                else:
                    dr.rounded_rectangle(box, radius=8 * S, fill=fill, outline=stroke, width=int(1.3 * S))
                lines_text(a)
            elif t == 'ell':
                fill, stroke, _ = KIND[a['kind']]
                dr.ellipse([P(a['x'], a['y']), P(a['x'] + a['w'], a['y'] + a['h'])], fill=fill, outline=stroke, width=int(1.3 * S))
                lines_text(dict(a, align='center', valign='middle', bold=True))
            elif t == 'mux':
                x, y, w, h = a['x'], a['y'], a['w'], a['h']
                fill, stroke, _ = KIND['mux']
                dr.polygon([P(x, y), P(x + w, y + h * 0.2), P(x + w, y + h * 0.8), P(x, y + h)], fill=fill, outline=stroke, width=int(1.3 * S))
                if a['label']:
                    lines_text(dict(x=x, y=y, w=w, h=h, lines=a['label'].split('\n'), fs=11, align='center', valign='middle', bold=False))
            elif t == 'text':
                anc = {'start': 'ls', 'middle': 'ms', 'end': 'rs'}[a['anchor']]
                for i, ln in enumerate(a['s'].split('\n')):
                    kw = dict(stroke_width=int(2 * S), stroke_fill='#ffffff') if a['bg'] else {}
                    dr.text(P(a['x'], a['y'] + i * (a['fs'] + 3)), ln, fill=a['color'], font=font(a['fs'], a['bold']), anchor=anc, **kw)
            elif t == 'wire':
                col = WIRE[a['kind']]
                pts = list(a['pts'])
                if a['arrow']:
                    (x0, y0), (x1, y1) = pts[-2], pts[-1]
                    import math
                    L = math.hypot(x1 - x0, y1 - y0) or 1
                    pts[-1] = (x1 - (x1 - x0) / L * 6, y1 - (y1 - y0) / L * 6)
                dr.line([P(*q) for q in pts], fill=col, width=max(2, int(a['width'] * S)), joint='curve')
                if a['arrow']:
                    arrowhead(a['pts'][-2], a['pts'][-1], col)
            elif t == 'dot':
                dr.ellipse([P(a['x'] - 3.2, a['y'] - 3.2), P(a['x'] + 3.2, a['y'] + 3.2)], fill=WIRE[a['kind']])
        im.save(path)

    # ---- draw.io ------------------------------------------------------
    def drawio(self, page_id):
        cells = ['<mxCell id="0"/>', '<mxCell id="1" parent="0"/>']
        n = 2

        def cid():
            nonlocal n
            n += 1
            return f'{page_id}-{n}'

        for t, a in self.items:
            if t in ('box', 'ell'):
                fill, stroke, dashed = KIND[a['kind']]
                lines = a['lines']
                bold = a.get('bold', True)
                val = '<br>'.join((f'<b>{esc(ln)}</b>' if (i == 0 and bold) else esc(ln)) for i, ln in enumerate(lines))
                if t == 'ell':
                    shape = 'ellipse;'
                    va, al = 'middle', 'center'
                else:
                    shape = 'rounded=1;arcSize=6;'
                    va, al = a['valign'], a['align']
                style = (f'{shape}whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};'
                         f'fontSize={a["fs"]};verticalAlign={va};align={al};spacingLeft=6;spacingRight=6;'
                         f'spacingTop=2;{"dashed=1;" if dashed else ""}')
                cells.append(f'<mxCell id="{cid()}" value="{esc(val)}" style="{style}" vertex="1" parent="1">'
                             f'<mxGeometry x="{a["x"]}" y="{a["y"]}" width="{a["w"]}" height="{a["h"]}" as="geometry"/></mxCell>')
            elif t == 'mux':
                fill, stroke, _ = KIND['mux']
                val = esc(a['label']).replace('\n', '&lt;br&gt;')
                style = (f'shape=trapezoid;perimeter=trapezoidPerimeter;direction=south;size=0.2;'
                         f'whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};fontSize=11;')
                cells.append(f'<mxCell id="{cid()}" value="{val}" style="{style}" vertex="1" parent="1">'
                             f'<mxGeometry x="{a["x"]}" y="{a["y"]}" width="{a["w"]}" height="{a["h"]}" as="geometry"/></mxCell>')
            elif t == 'text':
                lines = a['s'].split('\n')
                fs = a['fs']
                w = max(len(ln) for ln in lines) * fs * 0.58 + 10
                h = len(lines) * (fs + 3) + 6
                if a['anchor'] == 'start':
                    x, al = a['x'] - 4, 'left'
                elif a['anchor'] == 'middle':
                    x, al = a['x'] - w / 2, 'center'
                else:
                    x, al = a['x'] - w + 4, 'right'
                y = a['y'] - fs - 2
                val = '<br>'.join(esc(ln) for ln in lines)
                if a['bold']:
                    val = f'<b>{val}</b>'
                style = (f'text;html=1;align={al};verticalAlign=top;fontSize={fs};fontColor={a["color"]};'
                         f'spacing=0;spacingLeft=4;spacingRight=4;'
                         f'{"labelBackgroundColor=#ffffff;" if a["bg"] else ""}')
                cells.append(f'<mxCell id="{cid()}" value="{esc(val)}" style="{style}" vertex="1" parent="1">'
                             f'<mxGeometry x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" as="geometry"/></mxCell>')
            elif t == 'wire':
                col = WIRE[a['kind']]
                (sx, sy), (tx, ty) = a['pts'][0], a['pts'][-1]
                mids = ''.join(f'<mxPoint x="{x}" y="{y}"/>' for x, y in a['pts'][1:-1])
                arr = 'endArrow=block;endFill=1;endSize=5;' if a['arrow'] else 'endArrow=none;'
                style = f'edgeStyle=none;html=1;rounded=0;strokeColor={col};strokeWidth={a["width"]};{arr}'
                geo = (f'<mxGeometry relative="1" as="geometry"><mxPoint x="{sx}" y="{sy}" as="sourcePoint"/>'
                       f'<mxPoint x="{tx}" y="{ty}" as="targetPoint"/>'
                       + (f'<Array as="points">{mids}</Array>' if mids else '') + '</mxGeometry>')
                cells.append(f'<mxCell id="{cid()}" style="{style}" edge="1" parent="1">{geo}</mxCell>')
            elif t == 'dot':
                col = WIRE[a['kind']]
                cells.append(f'<mxCell id="{cid()}" value="" style="ellipse;fillColor={col};strokeColor={col};" '
                             f'vertex="1" parent="1"><mxGeometry x="{a["x"] - 3}" y="{a["y"] - 3}" width="6" height="6" as="geometry"/></mxCell>')
        body = ''.join(cells)
        return (f'<diagram id="{page_id}" name="{esc(self.name)}"><mxGraphModel dx="{self.w}" dy="{self.h}" grid="1" '
                f'gridSize="10" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" '
                f'pageWidth="{self.w}" pageHeight="{self.h}" math="0" shadow="0"><root>{body}</root></mxGraphModel></diagram>')


# =====================================================================
# Helpers for block pages
# =====================================================================
def title(d, s, sub=None):
    d.text(20, 32, s, fs=17, bold=True)
    if sub:
        d.text(20, 54, sub, fs=12, color='#444444')


def legend(d, y, extra='', simple=False):
    x = 20
    items = [('block', 'IF block'), ('ext', 'Outside IF')] if simple else [('block', 'IF block'), ('logic', 'Combinational logic'), ('reg', 'Register / flip-flops'),
             ('mem', 'SRAM'), ('mux', 'Multiplexer'), ('ext', 'Outside IF')]
    for kind, lab in items:
        if kind == 'mux':
            d.mux(x, y - 13, 16, 18)
        else:
            d.box(x, y - 13, 22, 16, [''], kind=kind)
        d.text(x + 28, y, lab, fs=11)
        x += 28 + len(lab) * 6.2 + 22
    d.wire([(x, y - 5), (x + 34, y - 5)], 'data')
    d.text(x + 40, y, 'Data', fs=11)
    x += 80
    d.wire([(x, y - 5), (x + 34, y - 5)], 'ctrl')
    d.text(x + 40, y, 'Control', fs=11)
    if extra:
        d.text(20, y + 22, extra, fs=11, color='#444444')


def in_port(d, bx, y, name, kind='data'):
    d.text(bx - 66, y + 4, name, fs=11.5, anchor='end')


def out_port(d, bx2, y, name):
    d.text(bx2 + 66, y + 4, name, fs=11.5)


def in_group(d, bx, ports, target, bus_x, kind_of=None):
    """ports: list of (y, name, kind); target: (x, y) on a box edge."""
    tx, ty = target
    ys = [p[0] for p in ports]
    if len(ports) == 1 and ys[0] == ty:
        y, name, k = ports[0]
        d.wire([(bx - 60, y), (tx, y)], k)
        in_port(d, bx, y, name)
        return
    k_all = 'ctrl' if all(p[2] == 'ctrl' for p in ports) else 'data'
    for y, name, k in ports:
        d.wire([(bx - 60, y), (bus_x, y)], k, arrow=False)
        in_port(d, bx, y, name)
        d.dot(bus_x, y, k)
    lo, hi = min(ys + [ty]), max(ys + [ty])
    d.wire([(bus_x, lo), (bus_x, hi)], k_all, arrow=False)
    d.wire([(bus_x, ty), (tx, ty)], k_all)


def out_group(d, bx2, ports, source, bus_x):
    sx, sy = source
    ys = [p[0] for p in ports]
    if len(ports) == 1 and ys[0] == sy:
        y, name, k = ports[0]
        d.wire([(sx, y), (bx2 + 60, y)], k)
        out_port(d, bx2, y, name)
        return
    k_all = 'ctrl' if all(p[2] == 'ctrl' for p in ports) else 'data'
    d.wire([(sx, sy), (bus_x, sy)], k_all, arrow=False)
    lo, hi = min(ys + [sy]), max(ys + [sy])
    d.wire([(bus_x, lo), (bus_x, hi)], k_all, arrow=False)
    for y, name, k in ports:
        d.dot(bus_x, y, k)
        d.wire([(bus_x, y), (bx2 + 60, y)], k)
        out_port(d, bx2, y, name)


def rows_page(name, ttl, sub, header, rows, arrows, bw=700, legend_extra=''):
    """Block drawn as stacked rows of sub-boxes. Inputs enter the first box of a row
    from the left, outputs leave the last box of a row to the right."""
    bx, by = 440, 90
    inner_x0, inner_x1 = bx + 46, bx + bw - 46
    # layout rows
    y = by + 44
    geo = []
    for r in rows:
        n_in, n_out = len(r.get('ins', [])), len(r.get('outs', []))
        h = max(r.get('h', 60), 22 * max(n_in, n_out) + 16)
        geo.append((y, h))
        y += h + 46
    bh = y - by - 46 + 24
    W = bx + bw + 430
    H = by + bh + 80
    d = Dia(name, W, H)
    title(d, ttl, sub)
    d.box(bx, by, bw, bh, [header], kind='outer', align='left', fs=13)
    boxes = []
    for r, (ry, rh) in zip(rows, geo):
        specs = r['boxes']
        total = sum(s[2] for s in specs)
        gap = 34
        avail = (inner_x1 - inner_x0) - gap * (len(specs) - 1)
        x = inner_x0
        rb = []
        for lines, kind, frac in specs:
            w = avail * frac / total
            if kind == 'mux':
                d.box(x, ry, w, rh, lines, kind='mux')
            else:
                d.box(x, ry, w, rh, lines, kind=kind, fs=11.5)
            rb.append((x, ry, w, rh))
            x += w + gap
        for (ax, ay, aw, ah), (cx, cy, cw, ch), lab in zip(rb, rb[1:], r.get('links', [None] * len(rb))):
            if lab is False:
                continue
            d.wire([(ax + aw, ay + ah / 2), (cx, cy + ch / 2)])
            if lab:
                d.label(ax + aw + 4, ay + ah / 2 - 6, lab, fs=10.5)
        boxes.append(rb)
        ins = r.get('ins', [])
        if ins:
            fx, fy, fw, fh = rb[0]
            cy = fy + fh / 2
            ys = [cy - 11 * (len(ins) - 1) + 22 * i for i in range(len(ins))]
            in_group(d, bx, [(yy, nm, k) for yy, (nm, k) in zip(ys, ins)], (fx, cy), bx + 18)
        outs = r.get('outs', [])
        if outs:
            lx, ly, lw, lh = rb[-1]
            cy = ly + lh / 2
            ys = [cy - 11 * (len(outs) - 1) + 22 * i for i in range(len(outs))]
            out_group(d, bx + bw, [(yy, nm, k) for yy, (nm, k) in zip(ys, outs)], (lx + lw, cy), bx + bw - 18)
    for (ri, bi), (rj, bj), frac, lab, kind in arrows:
        ax, ay, aw, ah = boxes[ri][bi]
        cx, cy, cw, ch = boxes[rj][bj]
        x = max(ax, cx) + (min(ax + aw, cx + cw) - max(ax, cx)) * frac
        if rj > ri:
            d.wire([(x, ay + ah), (x, cy)], kind)
            d.label(x + 6, ay + ah + 26, lab, fs=10.5, kind=kind)
        else:
            d.wire([(x, ay), (x, cy + ch)], kind)
            d.label(x + 6, cy + ch + 26, lab, fs=10.5, kind=kind)
    legend(d, H - 34, legend_extra or 'clk_i and rst_ni reach every register; they are not drawn.')
    return d


# =====================================================================
# Page 1: top level
# =====================================================================
def top_level():
    d = Dia('1 Top level', 1960, 1060)
    title(d, 'Figure 1. RV-RT IF stage: top-level block diagram',
          'Top lane: pick the next address, check it, send it to memory.   Bottom lane: turn the returned words into instructions for ID.')

    def tag(x, y, w, text, ax, down=True):
        d.box(x, y, w, 22, [text], kind='tag', fs=10.5, valign='middle', bold_first=False)
        if down:
            d.wire([(ax, y + 22), (ax, y + 22 + 30 if False else None)], 'ctrl') if False else None

    # lanes
    d.box(215, 142, 1525, 383, [''], kind='lane')
    d.box(215, 560, 1525, 295, [''], kind='lane')
    d.text(1728, 512, 'REQUEST SIDE  \u00b7  pick the next address, check it, send it to memory', fs=12, anchor='end', bold=True, color='#666666')
    d.text(1728, 845, 'RESPONSE SIDE  \u00b7  turn returned words into instructions for ID', fs=12, anchor='end', bold=True, color='#666666')

    # outside blocks
    d.box(470, 72, 210, 56, ['CSR file (outside IF)', 'priv_mode, pmpcfg, pmpaddr'], kind='ext', fs=11.5)
    d.box(1790, 245, 150, 70, ['ITCM 128 KB', '+ boot ROM', 'ECC + port arbiter'], kind='ext', fs=11.5)
    d.box(1790, 355, 150, 90, ['QSPI flash', 'controller'], kind='ext', fs=11.5)
    d.box(1790, 640, 150, 110, ['ID stage'], kind='ext', fs=12)

    # request-side blocks
    d.box(230, 245, 180, 160, ['B1', 'Next-address logic', '', 'chooses fa_addr,', 'holds fetch_addr'], kind='block')
    d.box(480, 245, 160, 70, ['B3', 'PMP checker'], kind='block')
    d.box(480, 345, 160, 70, ['B2', 'Address decoder'], kind='block')
    d.box(730, 245, 170, 200, ['B4', 'Request controller', '', 'sends requests,', 'keeps answers', 'in order'], kind='block')
    d.box(1060, 245, 160, 70, ['B5', 'ITCM port'], kind='block')
    d.box(1060, 355, 160, 90, ['B6', 'I-cache 4 KB'], kind='block')

    # response-side blocks
    d.box(730, 640, 170, 110, ['B7', 'Prefetch FIFO', '3 words'], kind='block')
    d.box(1000, 640, 170, 110, ['B8', 'Aligner + PC'], kind='block')
    d.box(1290, 640, 150, 110, ['B9', 'RVC expander'], kind='block')
    d.box(1560, 640, 150, 110, ['B10', 'IF/ID register'], kind='block')

    # controller tags (red)
    def ctag(x, w, text, ax, y=170, top=245):
        d.box(x, y, w, 22, [text], kind='tag', fs=10.5, valign='middle', bold_first=False)
        d.wire([(ax, y + 22), (ax, top)], 'ctrl')
    ctag(232, 176, 'redirect, redirect_vec, boot_addr', 290)
    ctag(735, 120, 'redirect, fetch_enable', 790)
    d.box(870, 170, 140, 22, ['if_idle_o \u2192 controller'], kind='tag', fs=10.5, valign='middle', bold_first=False)
    d.wire([(880, 245), (880, 192)], 'ctrl')
    d.box(1070, 470, 140, 22, ['icache_inv'], kind='tag', fs=10.5, valign='middle', bold_first=False)
    d.wire([(1140, 470), (1140, 445)], 'ctrl')
    ctag(735, 60, 'redirect', 760, y=590, top=640)
    ctag(1005, 160, 'redirect, stall, boot_addr', 1090, y=590, top=640)
    ctag(1570, 110, 'redirect, stall', 1620, y=590, top=640)

    # CSR -> B3
    d.wire([(600, 128), (600, 245)])

    # fa_addr bus
    d.wire([(380, 245), (380, 215), (1140, 215), (1140, 245)])
    d.label(470, 209, 'fa_addr[31:0]  (word address requested this cycle)')
    d.dot(455, 215); d.wire([(455, 215), (455, 380), (480, 380)]); d.dot(455, 280); d.wire([(455, 280), (480, 280)])
    d.dot(760, 215); d.wire([(760, 215), (760, 245)])
    d.dot(1030, 215); d.wire([(1030, 215), (1030, 400), (1060, 400)])

    # B2/B3 -> B4
    d.wire([(640, 280), (730, 280)]); d.label(646, 274, 'pmp_allow', fs=10.5)
    d.wire([(640, 380), (730, 380)]); d.label(646, 358, 'dec_rom,', fs=10.5); d.label(646, 372, 'dec_itcm,', fs=10.5); d.label(646, 396, 'dec_flash', fs=10.5)

    # B4 <-> B5 / B6
    d.wire([(900, 260), (1060, 260)]); d.label(906, 254, 'req, kill', fs=10.5)
    d.wire([(1060, 298), (900, 298)]); d.label(906, 292, 'gnt, rvalid, rdata, err', fs=10.5)
    d.wire([(900, 370), (1060, 370)]); d.label(906, 364, 'req, kill', fs=10.5)
    d.wire([(1060, 430), (900, 430)]); d.label(906, 424, 'gnt, rvalid, rdata, err, busy', fs=10.5)

    # B5 -> ITCM, B6 -> QSPI
    d.wire([(1220, 260), (1790, 260)]); d.label(1240, 254, 'itcm_req_o, itcm_addr_o[14:0], itcm_rom_sel_o, itcm_kill_o', fs=10.5)
    d.wire([(1790, 298), (1220, 298)]); d.label(1240, 292, 'itcm_gnt_i, itcm_rvalid_i, itcm_rdata_i[31:0], itcm_err_i', fs=10.5)
    d.wire([(1220, 375), (1790, 375)]); d.label(1240, 369, 'qspi_req_o, qspi_addr_o[31:0]', fs=10.5)
    d.wire([(1790, 425), (1220, 425)]); d.label(1240, 419, 'qspi_gnt_i, qspi_rvalid_i, qspi_rdata_i[31:0], qspi_err_i', fs=10.5)

    # B1 <-> B4
    d.wire([(390, 405), (390, 475), (745, 475), (745, 445)]); d.label(400, 469, 'vec_wait, int_redirect', fs=10.5)
    d.wire([(775, 445), (775, 505), (260, 505), (260, 405)]); d.label(270, 499, 'req_accept, vec_resp_valid, resp_data', fs=10.5)

    # B4 <-> B7
    d.wire([(820, 445), (820, 640)]); d.label(814, 578, 'push (one entry)', fs=10.5, anchor='end')
    d.wire([(880, 640), (880, 445)]); d.label(886, 600, 'fifo_count', fs=10.5)

    # response chain
    d.wire([(900, 675), (1000, 675)]); d.label(906, 669, 'e0, e1', fs=10.5)
    d.wire([(1000, 720), (900, 720)]); d.label(906, 714, 'fifo_pop', fs=10.5)
    d.wire([(1170, 690), (1290, 690)]); d.label(1176, 684, 'instr, is_c', fs=10.5)
    d.wire([(1440, 690), (1560, 690)]); d.label(1446, 684, 'ex_instr,', fs=10.5); d.label(1446, 708, 'ex_illegal_c', fs=10.5)
    d.wire([(1710, 695), (1790, 695)]); d.label(1714, 689, 'id_*_o', fs=10.5)

    # B8 -> B10 bypass, int_redirect from B1
    d.wire([(1130, 750), (1130, 830), (1680, 830), (1680, 750)])
    d.label(1180, 822, 'pc, valid, instr, is_c, flt, cause, fault_addr, vec', fs=10.5)
    d.wire([(240, 405), (240, 795), (1600, 795), (1600, 750)])
    d.dot(1030, 795); d.wire([(1030, 795), (1030, 750)])
    d.label(250, 789, 'int_redirect, int_redirect_pc[31:0]  (interrupt handler jump from B1)', fs=10.5)

    # key
    d.box(20, 875, 1100, 112, ['How to read this figure'], kind='group', align='left', fs=12)
    d.box(36, 905, 62, 20, ['redirect'], kind='tag', fs=10, valign='middle', bold_first=False)
    d.text(106, 920, 'Red tag = signal from the pipeline controller (outside IF).  redirect = redirect_valid_i + redirect_pc_i[31:0]   redirect_vec = redirect_vec_i', fs=11.5)
    d.text(36, 944, 'stall = if_stall_i     fetch_enable = fetch_enable_i     icache_inv = icache_inv_i     boot_addr = boot_addr_i[31:0] (reset value of the address registers)', fs=11.5)
    d.text(36, 966, 'Inside IF, wire labels are short names (full list: Appendix B of the spec). clk_i and rst_ni reach every register and are not drawn.', fs=11.5)
    legend(d, 1030, simple=True)
    return d


# =====================================================================
# Page 2: B1
# =====================================================================
def b1():
    bx, by, bw, bh = 440, 90, 640, 470
    d = Dia('B1 Next address', bx + bw + 430, by + bh + 90)
    title(d, 'Figure 2. B1 next-address logic',
          'A redirect reaches fa_addr in the same cycle; otherwise fetch_addr is requested and advances by 4 when accepted.')
    d.box(bx, by, bw, bh, ['B1 Next-address logic'], kind='outer', align='left', fs=13)
    X = lambda v: bx + v
    Y = lambda v: by + v
    d.box(X(60), Y(115), 150, 72, ['Vector-table regs', 'vec_wait, vec_go', 'vec_target[31:0]'], kind='reg', fs=11.5)
    d.mux(X(250), Y(60), 60, 160, 'next\naddr\nmux')
    d.box(X(360), Y(250), 60, 40, ['+4'], kind='logic', valign='middle')
    d.mux(X(470), Y(250), 40, 80, '')
    d.box(X(170), Y(310), 150, 50, ['fetch_addr[31:2]'], kind='reg', valign='middle')
    # inputs
    d.wire([(bx - 60, Y(40)), (X(290), Y(40)), (X(290), Y(78))], 'ctrl'); in_port(d, bx, Y(40), 'redirect_valid_i  (controller)')
    d.wire([(bx - 60, Y(90)), (X(250), Y(90))]); in_port(d, bx, Y(90), 'redirect_pc_i [31:0]  (controller)')
    d.label(X(140), Y(84), '{redirect_pc_i[31:2], 2\'b00}', fs=10.5)
    d.wire([(bx - 60, Y(130)), (X(60), Y(130))], 'ctrl'); in_port(d, bx, Y(130), 'redirect_vec_i  (controller)')
    d.wire([(bx - 60, Y(152)), (X(60), Y(152))], 'ctrl'); in_port(d, bx, Y(152), 'vec_resp_valid  (B4)')
    d.wire([(bx - 60, Y(174)), (X(60), Y(174))]); in_port(d, bx, Y(174), 'resp_data [31:0]  (B4)')
    d.wire([(bx - 60, Y(235)), (X(490), Y(235)), (X(490), Y(256))], 'ctrl'); in_port(d, bx, Y(235), 'req_accept  (B4)')
    d.wire([(bx - 60, Y(345)), (X(170), Y(345))]); in_port(d, bx, Y(345), 'boot_addr_i [31:0]  (reset value)')
    # internal
    d.wire([(X(150), Y(115)), (X(150), Y(50)), (X(268), Y(50)), (X(268), Y(70))], 'ctrl'); d.label(X(156), Y(100), 'vec_go', kind='ctrl', fs=10.5)
    d.wire([(X(210), Y(140)), (X(250), Y(140))])
    d.wire([(X(230), Y(310)), (X(230), Y(195)), (X(250), Y(195))]); d.label(X(236), Y(300), 'fetch_addr', fs=10.5)
    d.wire([(X(310), Y(140)), (X(340), Y(140))], arrow=False)
    d.dot(X(340), Y(140))
    d.wire([(X(340), Y(140)), (X(340), Y(270)), (X(360), Y(270))])
    d.dot(X(340), Y(270))
    d.wire([(X(340), Y(270)), (X(340), Y(315)), (X(470), Y(315))])
    d.wire([(X(420), Y(270)), (X(470), Y(270))])
    d.label(X(452), Y(264), '1', fs=10.5); d.label(X(452), Y(309), '0', fs=10.5)
    d.wire([(X(510), Y(290)), (X(560), Y(290)), (X(560), Y(335)), (X(320), Y(335))])
    d.label(X(330), Y(352), 'next fetch_addr', fs=10.5)
    d.text(X(320), Y(48), 'priority: redirect_valid_i > vec_go > fetch_addr', fs=10.5, color='#444444')
    # outputs
    d.wire([(X(340), Y(140)), (bx + bw + 60, Y(140))]); out_port(d, bx + bw, Y(140), 'fa_addr [31:0]  (B2, B3, B4, B5, B6)')
    for i, (dx, nm, k) in enumerate([(80, 'int_redirect  (B4, B8)', 'ctrl'),
                                      (100, 'int_redirect_pc [31:0]  (B8)', 'data'),
                                      (120, 'vec_wait  (B4)', 'ctrl')]):
        yy = Y(400 + 22 * i)
        d.wire([(X(dx), Y(187)), (X(dx), yy), (bx + bw + 60, yy)], k)
        out_port(d, bx + bw, yy, nm)
    legend(d, by + bh + 50, 'clk_i and rst_ni reach every register; they are not drawn.')
    return d


# =====================================================================
# Page 3: B2
# =====================================================================
def b2():
    bx, by, bw, bh = 440, 90, 520, 282
    d = Dia('B2 Decoder', bx + bw + 430, by + bh + 90)
    title(d, 'Figure 3. B2 address decoder', 'Three comparators on the upper address bits; no state.')
    d.box(bx, by, bw, bh, ['B2 Address decoder'], kind='outer', align='left', fs=13)
    X = lambda v: bx + v
    Y = lambda v: by + v
    d.wire([(bx - 60, Y(150)), (X(120), Y(150))], arrow=False); in_port(d, bx, Y(150), 'fa_addr [31:0]  (B1)')
    d.dot(X(120), Y(150))
    d.wire([(X(120), Y(68)), (X(120), Y(232))], arrow=False)
    for dy, cmp_, rng, out in [(40, 'fa_addr[31:15] == 17\'h00002', 'Boot ROM 0x0001_0000 to 0x0001_7FFF', 'dec_rom  (B4, B5)'),
                               (122, 'fa_addr[31:17] == 15\'h0800', 'ITCM 0x1000_0000 to 0x1001_FFFF', 'dec_itcm  (B4)'),
                               (204, 'fa_addr[31:24] == 8\'h60', 'Flash 0x6000_0000 to 0x60FF_FFFF', 'dec_flash  (B4)')]:
        d.box(X(200), Y(dy), 250, 56, [cmp_, rng], kind='logic', fs=11.5)
        d.wire([(X(120), Y(dy + 28)), (X(200), Y(dy + 28))])
        d.wire([(X(450), Y(dy + 28)), (bx + bw + 60, Y(dy + 28))], 'ctrl'); out_port(d, bx + bw, Y(dy + 28), out)
    legend(d, by + bh + 50, 'All outputs 0: no instruction memory at fa_addr, B4 creates a fault entry with cause 01.')
    return d


# =====================================================================
# Page 4: B3
# =====================================================================
def b3():
    bx, by, bw, bh = 440, 90, 780, 470
    d = Dia('B3 PMP', bx + bw + 430, by + bh + 90)
    title(d, 'Figure 4. B3 PMP checker', 'Eight region matchers in parallel, a priority encoder and the M/U decision table; no state.')
    d.box(bx, by, bw, bh, ['B3 PMP checker'], kind='outer', align='left', fs=13)
    X = lambda v: bx + v
    Y = lambda v: by + v
    d.box(X(30), Y(40), 150, 50, ['a = {2\'b00,', 'fa_addr[31:2]}'], kind='logic', fs=11.5, valign='middle', bold_first=False)
    mats = [(55, 'Region 0 matcher'), (130, 'Region 1 matcher'), (250, 'Region 6 matcher'), (325, 'Region 7 matcher')]
    for dy, nm in mats:
        d.box(X(240), Y(dy), 220, 56, [nm, 'OFF / TOR / NA4 / NAPOT'], kind='logic', fs=11.5)
    d.text(X(350), Y(222), '. . .  regions 2 to 5  . . .', fs=12, anchor='middle', color='#444444')
    d.box(X(500), Y(55), 100, 326, ['Priority', 'encoder', '', 'lowest i', 'with hit[i]'], kind='logic', fs=11.5, valign='middle')
    d.box(X(630), Y(150), 130, 136, ['Decision', 'U: X[j], else deny', 'M: L[j] ? X[j] : 1', 'M, no match: 1', '(table 6.4)'], kind='logic', fs=11)
    # inputs
    d.wire([(bx - 60, Y(65)), (X(30), Y(65))]); in_port(d, bx, Y(65), 'fa_addr [31:0]  (B1)')
    d.wire([(X(180), Y(65)), (X(205), Y(65))], arrow=False)
    d.wire([(X(205), Y(65)), (X(205), Y(353))], arrow=False, width=2.2)
    d.label(X(150), Y(400), 'bus: a, pmpaddr[i], pmpaddr[i-1], A[i], X[i], L[i]', fs=10.5)
    d.wire([(bx - 60, Y(120)), (X(205), Y(120))], arrow=False); in_port(d, bx, Y(120), 'pmpaddr_i [255:0]  (CSR file)'); d.dot(X(205), Y(120))
    d.wire([(bx - 60, Y(145)), (X(205), Y(145))], arrow=False); in_port(d, bx, Y(145), 'pmpcfg_i [63:0]  (CSR file)'); d.dot(X(205), Y(145))
    for dy, _ in mats:
        d.wire([(X(205), Y(dy + 28)), (X(240), Y(dy + 28))])
        d.dot(X(205), Y(dy + 28))
        d.wire([(X(460), Y(dy + 28)), (X(500), Y(dy + 28))])
    d.label(X(462), Y(76), 'hit,X,L', fs=10)
    d.wire([(X(600), Y(218)), (X(630), Y(218))])
    d.label(X(630), Y(140), 'j, X[j], L[j], any', fs=10.5)
    d.wire([(bx - 60, Y(440)), (X(695), Y(440)), (X(695), Y(286))], 'ctrl'); in_port(d, bx, Y(440), 'priv_mode_i [1:0]  (CSR file)')
    d.wire([(X(760), Y(218)), (bx + bw + 60, Y(218))], 'ctrl'); out_port(d, bx + bw, Y(218), 'pmp_allow  (B4)')
    legend(d, by + bh + 50, 'TOR uses pmpaddr[i-1] as its lower bound (0 for region 0). NAPOT mask m = pmpaddr XOR (pmpaddr + 1).')
    return d


# =====================================================================
# Page 5: B4 (rows)
# =====================================================================
def b4():
    rows = [
        dict(boxes=[(['Redirect handling', 'redir = redirect_valid_i | int_redirect', 'kills both memories, drops the arriving answer',
                      'out_eff, cnt_eff, fs_eff, vis_eff'], 'logic', 1)],
             ins=[('redirect_valid_i  (controller)', 'ctrl'), ('int_redirect  (B1)', 'ctrl')],
             outs=[('itcm_kill_o  (ITCM)', 'ctrl'), ('ic_kill  (B6)', 'ctrl')], h=86),
        dict(boxes=[(['Issue logic', 'room = cnt_eff + out_eff < 3', 'want = fetch_enable_i & ~fs_eff & room & ~(vec_wait & vis_eff)',
                      'legal = (dec_rom | dec_itcm | dec_flash) & pmp_allow', 'same_mem = (out_eff == 0) | (tgt_flash == dec_flash)',
                      'issue = want & legal & same_mem'], 'logic', 1)],
             ins=[('fetch_enable_i  (controller)', 'ctrl'), ('vec_wait  (B1)', 'ctrl'), ('dec_rom, dec_itcm  (B2)', 'ctrl'),
                  ('dec_flash  (B2)', 'ctrl'), ('pmp_allow  (B3)', 'ctrl'), ('fifo_count [1:0]  (B7)', 'data'),
                  ('itcm_gnt_i  (ITCM)', 'ctrl'), ('ic_gnt  (B6)', 'ctrl')],
             outs=[('itcm_req_o  (ITCM)', 'ctrl'), ('ic_req  (B6)', 'ctrl'), ('req_accept  (B1)', 'ctrl')]),
        dict(boxes=[(['Fault-entry generator', 'fault_new = want & ~legal & (out_eff == 0)', 'cause = 00 PMP, 01 no memory'], 'logic', 1.1),
                    (['State registers', 'outstanding[1:0], tgt_flash', 'fault_stop, vec_issued'], 'reg', 0.9)], h=70),
        dict(boxes=[(['Answer router', 'resp_v = ~redir & (itcm_rvalid_i | ic_rvalid)', 'word -> push_*;  vector word -> vec_resp_valid',
                      'error -> fault entry (10 ITCM ECC, 11 flash)'], 'logic', 1)],
             ins=[('itcm_rvalid_i  (ITCM)', 'ctrl'), ('itcm_rdata_i [31:0]  (ITCM)', 'data'), ('itcm_err_i  (ITCM)', 'ctrl'),
                  ('ic_rvalid  (B6)', 'ctrl'), ('ic_rdata [31:0]  (B6)', 'data'), ('ic_err  (B6)', 'ctrl')],
             outs=[('push_valid  (B7)', 'ctrl'), ('push_data [31:0]  (B7)', 'data'), ('push_flt  (B7)', 'ctrl'),
                   ('push_cause [1:0]  (B7)', 'data'), ('push_vec  (B7)', 'ctrl'), ('vec_resp_valid  (B1)', 'ctrl'),
                   ('resp_data [31:0]  (B1, B7)', 'data')]),
        dict(boxes=[(['Idle logic', 'if_idle_o = (outstanding == 0) & ~ic_busy   (outstanding from the state registers)'], 'logic', 1)],
             ins=[('ic_busy  (B6)', 'ctrl')], outs=[('if_idle_o  (controller)', 'ctrl')], h=50),
    ]
    arrows = [((0, 0), (1, 0), 0.5, 'out_eff, cnt_eff, fs_eff, vis_eff', 'data'),
              ((1, 0), (2, 0), 0.5, 'want, legal', 'ctrl'),
              ((1, 0), (2, 1), 0.3, 'req_accept, dec_flash', 'ctrl'),
              ((2, 1), (1, 0), 0.75, 'outstanding, tgt_flash, fault_stop, vec_issued', 'data'),
              ((2, 0), (3, 0), 0.3, 'fault entry', 'data'),
              ((3, 0), (2, 1), 0.6, 'resp_v, err', 'ctrl')]
    return rows_page('B4 Request ctrl', 'Figure 5. B4 request controller',
                     'Decides whether a request goes out, keeps answers in order, and feeds one ordered stream into the FIFO.',
                     'B4 Request controller', rows, arrows, bw=720)


# =====================================================================
# Page 6: B5 + ITCM wrapper
# =====================================================================
def b5():
    d = Dia('B5 ITCM', 1500, 600)
    title(d, 'Figure 6. B5 ITCM port and the ITCM wrapper it requires',
          'B5 is wiring only. The ITCM wrapper (outside IF) provides arbitration, ECC, the boot ROM and the answer timing of section 8.2.')
    bx, by = 440, 100
    d.box(bx, by, 170, 300, ['B5 ITCM port', '(wiring)'] + [''] * 12 + ['itcm_addr_o =', 'fa_addr[16:2]', 'itcm_rom_sel_o =', 'dec_rom'], kind='outer', fs=12)
    d.box(760, 80, 680, 440, ['ITCM wrapper (outside IF)'], kind='group', align='left', fs=13)
    d.box(790, 120, 160, 100, ['Port arbiter', 'load/store unit has', 'priority; IF gets', 'gnt = 0 then'], kind='logic', fs=11.5)
    d.box(1000, 120, 170, 100, ['SRAM or boot ROM', '32,768 x 39 bits', '32 data + 7 ECC', 'ROM: 32 KB,', 'itcm_rom_sel_o = 1'], kind='mem', fs=11.5)
    d.box(1230, 120, 170, 70, ['ECC check', 'syndrome'], kind='logic', fs=11.5)
    d.box(1230, 240, 170, 80, ['ECC correct', 'same cycle; 2-bit', 'error -> err = 1'], kind='logic', fs=11.5)
    d.box(1000, 300, 170, 110, ['Answer control', 'rvalid timing', 'kill: drop owed', 'answers'], kind='logic', fs=11.5)
    d.box(790, 320, 160, 70, ['Load/store unit', 'port'], kind='ext', fs=11.5)
    d.text(790, 500, 'Reports corrected and uncorrectable ECC events to the fault-collection unit.', fs=11, color='#444444')
    # IF -> wrapper
    d.wire([(bx - 60, 140), (790, 140)]); in_port(d, bx, 140, 'fa_addr[16:2]  (B1)')
    d.label(620, 134, 'itcm_addr_o [14:0]', fs=10.5)
    d.wire([(bx - 60, 165), (790, 165)], 'ctrl'); in_port(d, bx, 165, 'itcm_req_o  (B4)')
    d.label(620, 159, 'itcm_req_o', fs=10.5, kind='ctrl')
    d.wire([(bx - 60, 190), (720, 190), (720, 460), (1085, 460), (1085, 410)], 'ctrl'); in_port(d, bx, 190, 'itcm_kill_o  (B4)')
    d.label(620, 184, 'itcm_kill_o', fs=10.5, kind='ctrl')
    # wrapper -> IF
    d.wire([(790, 210), (bx - 60, 210)], 'ctrl'); in_port(d, bx, 214, 'itcm_gnt_i  -> B4')
    d.label(620, 228, 'itcm_gnt_i', fs=10.5, kind='ctrl')
    d.wire([(1030, 300), (1030, 270), (bx - 60, 270)]); in_port(d, bx, 274, 'itcm_rvalid_i, itcm_rdata_i [31:0],')
    d.text(bx - 66, 292, 'itcm_err_i  -> B4', fs=11.5, anchor='end')
    d.label(620, 264, 'answer', fs=10.5)
    # internal
    d.wire([(950, 170), (1000, 170)]); d.label(953, 164, 'addr', fs=10)
    d.wire([(870, 320), (870, 220)]); d.label(876, 300, 'read / write', fs=10.5)
    d.wire([(1170, 155), (1230, 155)]); d.label(1174, 149, '39 b', fs=10)
    d.wire([(1315, 190), (1315, 240)]); d.label(1321, 220, 'error', fs=10.5)
    d.wire([(1230, 175), (1200, 175), (1200, 330), (1170, 330)]); d.label(1206, 320, 'no error', fs=10)
    d.wire([(1315, 320), (1315, 380), (1170, 380)]); d.label(1180, 374, 'corrected / err', fs=10)
    legend(d, 570)
    return d


# =====================================================================
# Page 7: B6 (rows) + Page 8: B6 FSM
# =====================================================================
def b6():
    rows = [
        dict(boxes=[(['Address split', 'tag = ic_addr[31:11]   index = ic_addr[10:5]   word = ic_addr[4:2]'], 'logic', 1)],
             ins=[('ic_addr [31:0]  (fa_addr, B1)', 'data')], h=50),
        dict(boxes=[(['Tag RAM way 0', '64 x 22 b', '(21 tag + parity)'], 'mem', 1), (['Tag RAM way 1', '64 x 22 b', '(21 tag + parity)'], 'mem', 1),
                    (['Data RAM way 0', '512 x 33 b', '(32 data + parity)'], 'mem', 1), (['Data RAM way 1', '512 x 33 b', '(32 data + parity)'], 'mem', 1)],
             h=70, links=[False, False, False]),
        dict(boxes=[(['Valid + LRU', 'valid 2 x 64 FF', 'lru 64 FF'], 'reg', 0.8), (['Tag compare x 2', '+ parity check', 'hit_0, hit_1'], 'logic', 1),
                    (['Way mux', 'data of hit way'], 'logic', 0.8), (['Answer mux', 'hit data or', 'refill_word'], 'logic', 0.8)],
             outs=[('ic_rdata [31:0]  (B4)', 'data')], h=70, links=['valid', 'hit way', None]),
        dict(boxes=[(['Controller FSM (Figure 7b)', 'IDLE, LOOKUP, REFILL_REQ,', 'REFILL, RESPOND'], 'logic', 1.1),
                    (['Refill registers', 'req_addr, killed, victim, refill_cnt', 'refill_word, refill_err, inv_pending'], 'reg', 1.3)],
             ins=[('ic_req  (B4)', 'ctrl'), ('ic_kill  (B4)', 'ctrl'), ('icache_inv_i  (controller)', 'ctrl')],
             outs=[('ic_gnt  (B4)', 'ctrl'), ('ic_rvalid  (B4)', 'ctrl'), ('ic_err  (B4)', 'ctrl'), ('ic_busy  (B4)', 'ctrl')], h=80,
             links=['control']),
        dict(boxes=[(['QSPI refill port', 'one 32-byte line per request, 8 words in address order'], 'logic', 1)],
             ins=[('qspi_gnt_i  (QSPI)', 'ctrl'), ('qspi_rvalid_i  (QSPI)', 'ctrl'), ('qspi_rdata_i [31:0]  (QSPI)', 'data'), ('qspi_err_i  (QSPI)', 'ctrl')],
             outs=[('qspi_req_o  (QSPI)', 'ctrl'), ('qspi_addr_o [31:0]  (QSPI)', 'data')]),
    ]
    arrows = [((0, 0), (1, 0), 0.5, 'index', 'data'),
              ((0, 0), (1, 2), 0.5, 'index, word', 'data'),
              ((1, 0), (2, 1), 0.25, 'tag 0', 'data'),
              ((1, 1), (2, 1), 0.6, 'tag 1', 'data'),
              ((1, 2), (2, 2), 0.5, 'data 0, 1', 'data'),
              ((2, 1), (3, 0), 0.5, 'hit / miss', 'ctrl'),
              ((3, 1), (2, 3), 0.5, 'refill_word', 'data'),
              ((3, 1), (4, 0), 0.3, 'line address', 'data'),
              ((4, 0), (3, 1), 0.75, 'words, errors', 'data')]
    return rows_page('B6 I-cache', 'Figure 7. B6 I-cache', '4 KB, 2-way, 32-byte lines, read-only, parity. Refill writes the data RAM, tag, valid and LRU of the victim way.',
                     'B6 I-cache', rows, arrows, bw=820)


def b6_fsm():
    d = Dia('B6 I-cache FSM', 1100, 620)
    title(d, 'Figure 7b. B6 I-cache controller state machine', 'ic_kill never changes the state: it only suppresses the answer (killed = 1).')
    S = {'IDLE': (170, 260), 'LOOKUP': (480, 260), 'REFILL_REQ': (820, 260), 'REFILL': (820, 470), 'RESPOND': (480, 470)}
    for nm, (cx, cy) in S.items():
        d.ellipse(cx, cy, 170, 66, [nm])
    d.wire([(255, 248), (395, 248)]); d.label(275, 240, 'ic_req accepted', fs=11)
    d.wire([(395, 276), (255, 276)]); d.label(270, 296, 'hit, no new ic_req', fs=11)
    d.wire([(565, 260), (735, 260)]); d.label(580, 252, 'miss or parity error', fs=11)
    d.wire([(820, 293), (820, 437)]); d.label(828, 370, 'qspi_gnt_i', fs=11)
    d.wire([(735, 470), (565, 470)]); d.label(585, 462, '8th word received', fs=11)
    d.wire([(395, 470), (170, 470), (170, 293)]); d.label(190, 462, 'answer given (none if killed)', fs=11)
    d.wire([(460, 227), (460, 180), (500, 180), (500, 227)]); d.label(440, 170, 'hit and new ic_req', fs=11)
    d.wire([(800, 227), (800, 180), (840, 180), (840, 227)]); d.label(770, 170, 'wait for qspi_gnt_i', fs=11)
    d.wire([(905, 460), (960, 460), (960, 490), (905, 490)]); d.label(966, 480, 'words 1 to 7', fs=11)
    d.wire([(150, 227), (150, 180), (190, 180), (190, 227)]); d.label(135, 170, 'no ic_req', fs=11)
    d.box(40, 530, 1020, 60, ['Invalidate (icache_inv_i)',
                              'IDLE or LOOKUP: clear all valid bits at the end of the cycle.   REFILL_REQ, REFILL or RESPOND: set inv_pending; clear all valid bits in RESPOND.'],
          kind='group', align='left', fs=11.5)
    return d


# =====================================================================
# Pages 9-12: B7, B8, B9, B10 (rows)
# =====================================================================
def b7():
    rows = [
        dict(boxes=[(['Pointers and count', 'rd_ptr[1:0], wr_ptr[1:0], count[1:0]', 'clear on redirect_valid_i'], 'reg', 1)],
             ins=[('fifo_pop  (B8)', 'ctrl'), ('redirect_valid_i  (controller)', 'ctrl')],
             outs=[('fifo_count [1:0]  (B4)', 'data')], h=60),
        dict(boxes=[(['Write control', 'write the incoming entry at wr_ptr unless it is', 'popped in the same cycle (fall-through)'], 'logic', 1)],
             ins=[('push_valid  (B4)', 'ctrl'), ('push_data [31:0]  (B4)', 'data'), ('push_flt  (B4)', 'ctrl'),
                  ('push_cause [1:0]  (B4)', 'data'), ('push_vec  (B4)', 'ctrl')]),
        dict(boxes=[(['Slot 0', '36 b: data, flt,', 'cause, vec'], 'reg', 1), (['Slot 1', '36 b: data, flt,', 'cause, vec'], 'reg', 1),
                    (['Slot 2', '36 b: data, flt,', 'cause, vec'], 'reg', 1)], h=64, links=[False, False]),
        dict(boxes=[(['View mux e0', 'oldest stored entry,', 'or the incoming one if empty'], 'logic', 1),
                    (['View mux e1', 'second stored entry, or the', 'incoming one if count = 1'], 'logic', 1)],
             outs=[('e0_valid, e0_data [31:0], e0_flt,', 'data'), ('e0_cause [1:0], e0_vec  (B8)', 'data'),
                   ('e1_valid, e1_data [31:0], e1_flt,', 'data'), ('e1_cause [1:0], e1_vec  (B8)', 'data')], h=70, links=[False]),
    ]
    arrows = [((0, 0), (1, 0), 0.5, 'wr_ptr, count', 'data'),
              ((1, 0), (2, 0), 0.5, 'write', 'ctrl'),
              ((1, 0), (2, 1), 0.5, 'write', 'ctrl'),
              ((1, 0), (2, 2), 0.5, 'write', 'ctrl'),
              ((2, 0), (3, 0), 0.5, 'entries', 'data'),
              ((2, 1), (3, 1), 0.5, 'entries', 'data'),
              ((2, 2), (3, 1), 0.5, 'entries', 'data')]
    return rows_page('B7 FIFO', 'Figure 8. B7 prefetch FIFO',
                     'Three 36-bit slots. Each view mux sees all three slots and the incoming push (fall-through); rd_ptr and count select.',
                     'B7 Prefetch FIFO', rows, arrows, bw=700)


def b8():
    rows = [
        dict(boxes=[(['Halfword select', 'h0 = pc[1] ? e0_data[31:16]', '        : e0_data[15:0]'], 'logic', 1),
                    (['Length check', 'is32 = (h0[1:0] == 2\'b11)'], 'logic', 1)],
             ins=[('e0_valid  (B7)', 'ctrl'), ('e0_data [31:0]  (B7)', 'data'), ('e0_flt  (B7)', 'ctrl'),
                  ('e0_cause [1:0]  (B7)', 'data'), ('e0_vec  (B7)', 'ctrl')], links=['h0']),
        dict(boxes=[(['Case select', 'A to H (table 11.4)', 'al_valid, pop, step'], 'logic', 0.9),
                    (['Instruction assembly', 'C: e0   D: e0[15:0]', 'E: e0[31:16]', 'H: {e1[15:0], e0[31:16]}'], 'logic', 1.1),
                    (['Fault info', 'al_flt, al_cause, al_vec', 'al_fault_addr = pc or pc+2'], 'logic', 1)],
             ins=[('e1_valid  (B7)', 'ctrl'), ('e1_data [31:0]  (B7)', 'data'), ('e1_flt  (B7)', 'ctrl'),
                  ('e1_cause [1:0]  (B7)', 'data'), ('e1_vec  (B7)', 'ctrl')],
             outs=[('al_valid  (B10)', 'ctrl'), ('al_instr [31:0]  (B9, B10)', 'data'), ('al_is_c  (B9, B10)', 'ctrl'),
                   ('al_flt  (B10)', 'ctrl'), ('al_cause [1:0]  (B10)', 'data'), ('al_fault_addr [31:0]  (B10)', 'data'),
                   ('al_vec  (B10)', 'ctrl')], links=['case', 'case']),
        dict(boxes=[(['Advance logic', 'advance = al_valid & ~if_stall_i & ~redirect_valid_i & ~int_redirect',
                      'fifo_pop = advance & pop;   al_stop set after a poisoned instruction'], 'logic', 1)],
             ins=[('if_stall_i  (controller)', 'ctrl')], outs=[('fifo_pop  (B7)', 'ctrl')], h=64),
        dict(boxes=[(['PC next mux', 'redirect_pc_i > int_redirect_pc', '> pc + step > pc (hold)'], 'logic', 1),
                    (['PC register', 'pc[31:1] (bit 0 = 0)', 'al_stop', 'reset: boot_addr_i'], 'reg', 1)],
             ins=[('redirect_valid_i  (controller)', 'ctrl'), ('redirect_pc_i [31:0]  (controller)', 'data'),
                  ('int_redirect  (B1)', 'ctrl'), ('int_redirect_pc [31:0]  (B1)', 'data'), ('boot_addr_i [31:0]', 'data')],
             outs=[('pc [31:0]  (B10)', 'data')], links=['next pc']),
    ]
    arrows = [((0, 1), (1, 0), 0.5, 'is32', 'ctrl'),
              ((0, 0), (1, 1), 0.5, 'h0, e0', 'data'),
              ((1, 0), (2, 0), 0.5, 'al_valid, pop, step', 'ctrl'),
              ((2, 0), (3, 0), 0.5, 'advance, step', 'ctrl'),
              ((3, 1), (2, 0), 0.6, 'pc (to halfword select, fault info, PC adder)', 'data')]
    return rows_page('B8 Aligner', 'Figure 9. B8 aligner and PC register',
                     'Cuts one 16/32-bit instruction out of the two oldest FIFO entries at the PC and advances the PC by 2 or 4.',
                     'B8 Aligner and PC register', rows, arrows, bw=820)


def b9():
    rows = [
        dict(boxes=[(['Input select', 'al_is_c = 0: pass al_instr through unchanged', 'al_is_c = 1: expand inst = al_instr[15:0]'], 'logic', 1)],
             ins=[('al_instr [31:0]  (B8)', 'data'), ('al_is_c  (B8)', 'ctrl')], h=60),
        dict(boxes=[(['Field extract', 'rd/rs1 [11:7], rs2 [6:2]', 'rd\'/rs1\' [9:7], rs2\' [4:2]'], 'logic', 1),
                    (['Row decoder', 'quadrant inst[1:0], funct3 [15:13]', 'plus extra bits (table 12.3)'], 'logic', 1)], links=[False]),
        dict(boxes=[(['Register mapper', 'short fields -> x8 to x15', 'fixed x0, x1, x2'], 'logic', 1),
                    (['Immediate builders', 'one per format', 'sign/zero-extended'], 'logic', 1),
                    (['Illegal detector', 'reserved, imm = 0 cases,', 'FP (Zfinx), RV64 forms'], 'logic', 1)], links=[False, False]),
        dict(boxes=[(['32-bit encoder', 'RV32I fields: opcode, funct3/7,', 'rd, rs1, rs2, imm'], 'logic', 1.3),
                    (['Output mux', 'expanded or pass-through;', 'illegal: 0 and ex_illegal_c = 1'], 'logic', 1)],
             outs=[('ex_instr [31:0]  (B10)', 'data'), ('ex_illegal_c  (B10)', 'ctrl')], h=64, links=['expanded']),
    ]
    arrows = [((0, 0), (1, 0), 0.5, 'inst[15:0]', 'data'),
              ((0, 0), (1, 1), 0.5, 'inst[15:0]', 'data'),
              ((1, 0), (2, 0), 0.5, 'fields', 'data'),
              ((1, 0), (2, 1), 0.4, 'fields', 'data'),
              ((1, 1), (2, 1), 0.5, 'row', 'ctrl'),
              ((1, 1), (2, 2), 0.5, 'row', 'ctrl'),
              ((2, 0), (3, 0), 0.5, 'registers', 'data'),
              ((2, 1), (3, 0), 0.4, 'immediate', 'data'),
              ((2, 2), (3, 1), 0.5, 'illegal', 'ctrl')]
    return rows_page('B9 RVC expander', 'Figure 10. B9 RVC expander',
                     'Purely combinational. The pass-through path (al_is_c = 0) goes straight from input select to the output mux.',
                     'B9 RVC expander', rows, arrows, bw=760)


def b10():
    rows = [
        dict(boxes=[(['Load control', 'reset or redirect_valid_i or int_redirect: valid <= 0',
                      'else if_stall_i: hold;   else load all fields'], 'logic', 1)],
             ins=[('if_stall_i  (controller)', 'ctrl'), ('redirect_valid_i  (controller)', 'ctrl'), ('int_redirect  (B1)', 'ctrl')], h=60),
        dict(boxes=[(['IF/ID register, 135 flip-flops', 'valid 1    pc 32    instr 32    instr_raw 32', 'is_compressed 1    illegal_c 1    fetch_fault 1',
                      'fault_cause 2    fault_addr 32    vec 1'], 'reg', 1)],
             ins=[('al_valid  (B8)', 'ctrl'), ('pc [31:0]  (B8)', 'data'), ('ex_instr [31:0]  (B9)', 'data'), ('al_instr [31:0]  (B8)', 'data'),
                  ('al_is_c  (B8)', 'ctrl'), ('ex_illegal_c & al_is_c & ~al_flt', 'ctrl'), ('al_flt  (B8)', 'ctrl'),
                  ('al_cause [1:0]  (B8)', 'data'), ('al_fault_addr [31:0]  (B8)', 'data'), ('al_vec  (B8)', 'ctrl')],
             outs=[('id_valid_o', 'ctrl'), ('id_pc_o [31:0]', 'data'), ('id_instr_o [31:0]', 'data'), ('id_instr_raw_o [31:0]', 'data'),
                   ('id_is_compressed_o', 'ctrl'), ('id_illegal_c_o', 'ctrl'), ('id_fetch_fault_o', 'ctrl'),
                   ('id_fault_cause_o [1:0]', 'data'), ('id_fault_addr_o [31:0]', 'data'), ('id_vec_o  (all to ID)', 'ctrl')]),
    ]
    arrows = [((0, 0), (1, 0), 0.5, 'load enable, clear valid', 'ctrl')]
    return rows_page('B10 IF-ID reg', 'Figure 11. B10 IF/ID register',
                     'Loads when ID can accept, holds during a stall, becomes a bubble on a redirect or reset.',
                     'B10 IF/ID register', rows, arrows, bw=640)


# =====================================================================
def main():
    pages = [('fig01_top', top_level()), ('fig02_b1', b1()), ('fig03_b2', b2()), ('fig04_b3', b3()),
             ('fig05_b4', b4()), ('fig06_b5', b5()), ('fig07_b6', b6()), ('fig07b_b6_fsm', b6_fsm()),
             ('fig08_b7', b7()), ('fig09_b8', b8()), ('fig10_b9', b9()), ('fig11_b10', b10())]
    (OUT / 'svg').mkdir(exist_ok=True)
    diagrams = []
    for i, (fn, d) in enumerate(pages):
        diagrams.append(d.drawio(f'p{i + 1}'))
        svg = d.svg()
        (OUT / 'svg' / f'{fn}.svg').write_text(svg, encoding='utf-8')
        d.png(OUT / f'{fn}.png')
        print('ok', fn, d.w, d.h)
    xml = ('<mxfile host="app.diagrams.net" type="device">' + ''.join(diagrams) + '</mxfile>')
    (OUT / 'AutoRV_IF_stage.drawio').write_text(xml, encoding='utf-8')
    print('drawio written')


if __name__ == '__main__':
    main()
