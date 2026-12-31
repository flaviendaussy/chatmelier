"""Un rayon de vins de 2 m sur 2 m, à accrocher au mur de la scène virtuelle de l'émulateur : rayon.png et verite.json."""
import json, random, glob, os, sys
from PIL import Image, ImageDraw, ImageFont
random.seed(4)
os.chdir(sys.argv[1] if len(sys.argv) > 1 else '.')
K = 20  # points par centimètre
VINS = [ # producteur, cuvée, appellation, année, prix, couleur, facings
 ("CHATEAU LA ROUVIERE","Cuvée du Moulin","BANDOL",2020,"£24.00","r",3),("DOMAINE TEMPIER","La Tourtine","BANDOL",2021,"£46.00","r",2),
 ("CATENA ZAPATA","Malbec High Mountain","MENDOZA",2022,"£14.50","r",3),("TRIVENTO","Reserve Malbec","MENDOZA",2023,"£9.00","r",4),
 ("MARQUES DE RISCAL","Reserva","RIOJA",2019,"£17.50","r",3),("CAMPO VIEJO","Gran Reserva","RIOJA",2017,"£13.00","r",4),
 ("CASILLERO DEL DIABLO","Cabernet Sauvignon","CHILE",2022,"£8.50","r",3),("LOUIS JADOT","Les Combes","BEAUJOLAIS",2022,"£12.00","r",3),
 ("E. GUIGAL","Saint Pierre","COTES DU RHONE",2021,"£13.50","r",3),("CHATEAU DE PIBARNON","Restanques","BANDOL",2021,"£21.00","r",2),
 ("ANTINORI","Peppoli","CHIANTI CLASSICO",2021,"£16.00","r",3),("RUFFINO","Riserva Ducale","CHIANTI CLASSICO",2020,"£19.00","r",2),
 ("CLOUDY BAY","Sauvignon Blanc","MARLBOROUGH",2023,"£27.00","b",3),("VILLA MARIA","Private Bin","MARLBOROUGH",2023,"£10.50","b",4),
 ("OYSTER BAY","Sauvignon Blanc","MARLBOROUGH",2023,"£11.00","b",4),("WILLIAM FEVRE","Champs Royaux","CHABLIS",2022,"£22.00","b",3),
 ("LA CHABLISIENNE","La Pierrelée","CHABLIS",2021,"£18.50","b",3),("DOMAINE VACHERON","Les Romains","SANCERRE",2022,"£38.00","b",2),
 ("HENRI BOURGEOIS","Les Baronnes","SANCERRE",2022,"£23.00","b",3),("PASCAL JOLIVET","Attitude","VAL DE LOIRE",2022,"£14.00","b",3),
 ("TRIMBACH","Riesling Réserve","ALSACE",2020,"£20.00","b",2),("FAMILLE HUGEL","Gentil","ALSACE",2022,"£13.00","b",3),
 ("TORRES","Viña Esmeralda","CATALUNYA",2023,"£9.50","b",4),("MARTIN CODAX","Albariño","RIAS BAIXAS",2022,"£15.00","b",3),
 ("MIRAVAL","Studio Rosé","MEDITERRANEE",2023,"£14.00","s",4),("WHISPERING ANGEL","Château d'Esclans","COTES DE PROVENCE",2023,"£21.00","s",4),
 ("CHATEAU MINUTY","M de Minuty","COTES DE PROVENCE",2023,"£17.00","s",4),("GERARD BERTRAND","Gris Blanc","PAYS D'OC",2023,"£10.00","s",4),
 ("PENFOLDS","Koonunga Hill","SOUTH AUSTRALIA",2021,"£12.00","r",3),("WOLF BLASS","Yellow Label Shiraz","SOUTH AUSTRALIA",2022,"£9.00","r",4),
 ("KANONKOP","Kadette Pinotage","STELLENBOSCH",2021,"£13.00","r",3),("PORTA 6","Tinto","LISBOA",2021,"£9.00","r",4),
 ("CHATEAU MUSAR","Hochar Père et Fils","BEKAA VALLEY",2019,"£20.00","r",2),("BOLLA","Le Poiane","VALPOLICELLA",2021,"£15.00","r",3),
]
CODE = [(255, 0, 0), (0, 200, 0), (0, 0, 255), (255, 230, 0)]
P = {k: glob.glob(f'/usr/share/fonts/truetype/{v}') for k, v in {
 'serif':'liberation*/LiberationSerif-Bold.ttf','sans':'liberation*/LiberationSans-Bold.ttf','dj':'dejavu/DejaVuSerif-Bold.ttf','ital':'liberation*/LiberationSerif-Italic.ttf','fin':'liberation*/LiberationSans-Regular.ttf'}.items()}
P = {k: v[0] for k, v in P.items() if v}
def police(k, cm): return ImageFont.truetype(P.get(k) or P['sans'], max(6, int(cm * K)))
def centre(d, x, y, t, k, cm, coul, large):
    f = police(k, cm); w = d.textlength(t, font=f)
    while w > large * K and cm > 0.3: cm *= 0.94; f = police(k, cm); w = d.textlength(t, font=f)
    d.text((x * K - w / 2, y * K), t, font=f, fill=coul); return cm
im = Image.new('RGB', (200 * K, 200 * K), (52, 44, 38)); d = ImageDraw.Draw(im)
for i in range(3000):
    x, y = random.randrange(200 * K), random.randrange(200 * K); c = random.randrange(40, 66); d.rectangle([x, y, x + 30, y + 3], fill=(c, c - 6, c - 12))
verite = []; vi = 0
for e in range(5):
    base = 36 + e * 39.5; x = 6.0
    d.rectangle([0, (base) * K, 200 * K, (base + 4.6) * K], fill=(196, 192, 186)); d.rectangle([0, base * K, 200 * K, (base + .5) * K], fill=(120, 116, 110))
    while x < 194:
        v = VINS[vi % len(VINS)]; vi += 1; debut = x
        style = random.choice(['serif', 'sans', 'dj']); fond = random.choice([(246, 241, 228), (250, 250, 247), (232, 222, 198), (28, 28, 34), (118, 24, 34), (226, 232, 236)])
        encre = (245, 238, 220) if sum(fond) < 300 else random.choice([(24, 22, 20), (92, 16, 24), (24, 38, 84)])
        verre = {'r': (26, 34, 24), 'b': (120, 134, 74), 's': (232, 172, 156)}[v[5]]
        for f in range(v[6]):
            if x > 196: break
            d.rounded_rectangle([(x - 3.7) * K, (base - 21) * K, (x + 3.7) * K, base * K], 2.2 * K, fill=verre)
            d.rounded_rectangle([(x - 1.4) * K, (base - 31) * K, (x + 1.4) * K, (base - 18) * K], 12, fill=verre); d.rectangle([(x - 1.5) * K, (base - 31) * K, (x + 1.5) * K, (base - 25) * K], fill=encre if sum(encre) < 600 else (160, 140, 60))
            d.rectangle([(x - 3.1) * K, (base - 14.5) * K, (x + 3.1) * K, (base - 3.2) * K], fill=fond)
            centre(d, x, base - 13.9, v[0], style, 1.0, encre, 5.7); d.ellipse([(x - 1.3) * K, (base - 12.2) * K, (x + 1.3) * K, (base - 9.4) * K], outline=encre, width=4); d.line([(x - .9) * K, (base - 10.8) * K, (x + .9) * K, (base - 10.8) * K], fill=encre, width=3)
            centre(d, x, base - 8.9, v[1], 'ital', 1.0, encre, 5.7); centre(d, x, base - 7.2, v[2], style, .75, encre, 5.7); centre(d, x, base - 5.7, str(v[3]), style, .85, encre, 5.7)
            for n, c in enumerate([(255, 0, 255)] + [CODE[(VINS.index(v) >> (2 * b)) & 3] for b in (2, 1, 0)] + [(0, 255, 255)]):
                d.rectangle([(x - 2.4 + n * .96) * K, (base - 4.35) * K, (x - 2.4 + (n + 1) * .96) * K, (base - 3.45) * K], fill=c)
            d.polygon([((x + 2.4) * K, (base - 20) * K), ((x + 3.1) * K, (base - 20) * K), ((x + 3.1) * K, (base - 15) * K), ((x + 2.4) * K, (base - 15) * K)], fill=tuple(min(255, c + 34) for c in verre))
            verite.append({'x': x / 200, 'y': (base - 9) / 200, 'vin': VINS.index(v), 'etagere': e}); x += 8.2
        d.rectangle([(debut - 3.4) * K, (base + .8) * K, (debut + 5.6) * K, (base + 4.3) * K], fill=(255, 255, 250)); d.text(((debut - 3) * K, (base + 1.0) * K), f'{v[0].title()} {v[1]}'[:38], font=police('fin', .5), fill=(20, 20, 20)); d.text(((debut - 3) * K, (base + 1.7) * K), v[4], font=police('sans', 2.2), fill=(10, 10, 10))
        x += 1.2
im.save('rayon.png'); json.dump({'vins': VINS, 'verite': verite}, open('verite.json', 'w'), ensure_ascii=False)
print(len(verite), 'bouteilles', im.size)
