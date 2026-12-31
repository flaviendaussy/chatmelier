"""À la place de Supabase et de l'IA : nomme une étiquette d'après son texte, si assez de mots y sont. Ne sort jamais du PC."""
import base64, io, json, re, time, unicodedata, sys
from PIL import Image
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
D = sys.argv[1]  # le dossier de rayon.py ; les planches reçues s'y rangent
VINS = json.load(open(f'{D}/verite.json'))['vins']
def n(s): return [m for m in re.sub(r'[^a-z0-9]+', ' ', unicodedata.normalize('NFD', s).encode('ascii', 'ignore').decode().lower()).split() if len(m) > 2]
JETONS = [(set(n(v[0])), set(n(v[1])), set(n(v[2]))) for v in VINS]
def vin(i, bb, y=None, p=None):
    v = VINS[i]; return {'n': v[1], 'name': v[1], 'producer': v[0].title(), 'vintage': y, 'wine_type': {'r': 'red', 'b': 'white', 's': 'rose'}[v[5]], 'appellation': v[2].title(), 'bottle_price': p, 'currency': 'GBP', 'box_2d': bb}
CODE = [(255, 0, 0), (0, 200, 0), (0, 0, 255), (255, 230, 0)]
def codes(brut):
    """Les vins d'une planche, d'après le code de couleurs imprimé sous chaque étiquette : [(vin, cadre 0-1000)]."""
    im = Image.open(io.BytesIO(brut)).convert('RGB'); w, h = im.size; px = im.load(); m = {}
    for y in range(0, h, 2):
        for x in range(0, w, 2):
            r, g, b = px[x, y]
            if r > 170 and b > 170 and g < 110: m[(x // 2, y // 2)] = 1
    out = []
    while m:
        file = [next(iter(m))]; m.pop(file[0]); tas = []
        while file:
            p = file.pop(); tas.append(p)
            for d in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
                q = (p[0] + d[0], p[1] + d[1])
                if q in m: m.pop(q); file.append(q)
        if len(tas) < 4: continue
        x0, x1 = 2 * min(p[0] for p in tas), 2 * max(p[0] for p in tas) + 2; y0, y1 = 2 * min(p[1] for p in tas), 2 * max(p[1] for p in tas) + 2
        l, cx, cy = x1 - x0, (x0 + x1) / 2, (y0 + y1) / 2; ch = []
        for n in range(1, 5):
            X, Y = int(cx + n * l), int(cy)
            if X >= w: break
            c = px[X, Y]; ecarts = [sum((a - b) ** 2 for a, b in zip(c, k)) for k in CODE + [(0, 255, 255)]]; ch.append(ecarts.index(min(ecarts)))
        if len(ch) < 4 or ch[3] != 4 or 4 in ch[:3]: continue
        i = ch[0] * 16 + ch[1] * 4 + ch[2]
        if i < len(VINS): out.append((i, [int(1000 * max(0, y0 - 10 * l) / h), int(1000 * max(0, x0 - l) / w), int(1000 * min(h, y1) / h), int(1000 * min(w, x0 + 6 * l) / w)]))
    return out
class S(BaseHTTPRequestHandler):
    nb = 0
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def rendre(self, o, code=200, ct='application/json'):
        b = o if isinstance(o, bytes) else json.dumps(o).encode()
        self.send_response(code); self.send_header('Content-Type', ct); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self): self.rendre([])
    def do_PATCH(self): self.rendre([])
    def do_POST(self):
        corps = self.rfile.read(int(self.headers.get('Content-Length', 0) or 0))
        if '/functions/v1/scan-menu' not in self.path: return self.rendre({} if '/rpc/' in self.path else [], 200)
        j = json.loads(corps); mode = j.get('mode')
        if mode == 'rayon_ar_ocr':
            out = []
            for c in j['colonnes']:
                m = set(n(c['t'])); best = max(range(len(VINS)), key=lambda i: 2 * len(JETONS[i][0] & m) / len(JETONS[i][0]) + len(JETONS[i][1] & m) / max(1, len(JETONS[i][1])))
                if len(JETONS[best][0] & m) >= max(1, len(JETONS[best][0]) // 2): out.append(vin(best, c['bb'], c.get('y'), c.get('p')))
            print(time.strftime('%H:%M:%S'), 'TEXTE', len(j['colonnes']), 'étiquettes,', len(out), 'nommées |', ' / '.join(c['t'][:44] for c in j['colonnes']), flush=True)
            time.sleep(1.1); return self.rendre({'wines': out, 'currency': 'GBP', 'modele': 'faux'})
        if mode == 'rayon_ar':
            brut = base64.b64decode((j.get('imagesBase64') or [''])[0].split(',')[-1]); S.nb += 1
            nom = f"{D}/recu_{S.nb:03d}.jpg"; open(nom, 'wb').write(brut); t0 = time.time(); vus = codes(brut); dt = time.time() - t0
            print(time.strftime('%H:%M:%S'), 'IMAGE', len(brut) // 1024, 'ko', nom.split('/')[-1], 'cases', j.get('cases') or j.get('nbCases'), 'lus :', ' / '.join(VINS[i][0] for i, _ in vus), f'({dt:.1f} s)', flush=True); time.sleep(max(0, 1.6 - dt))
            evts = [{'type': 'vin', 'wine': vin(i, bb, VINS[i][3])} for i, bb in vus] + [{'type': 'fin', 'currency': 'GBP', 'modele': 'faux', 'unreadable_boxes': []}]
            return self.rendre(''.join('data: ' + json.dumps(e) + '\n\n' for e in evts).encode(), ct='text/event-stream')
        print('autre', mode, flush=True); self.rendre({})
ThreadingHTTPServer(('127.0.0.1', 8799), S).serve_forever()
