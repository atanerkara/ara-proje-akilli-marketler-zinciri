"""Doğrulama: musteri.en_yakin_market sonucunu (yaya ve araç rotaları) haritada gösterir.

Analiz yapmaz; SQL'in ürettiği rotaları gözle kontrol etmek için: rota yol üzerinde mi, müşteri
noktasından başlayıp markette bitiyor mu, araç rotası tek yönlü yollara uyuyor mu.

Örnek nokta verilmezse en kalabalık ızgara parçasının merkezi kullanılır.

Kullanım (scripts/10_musteri.sh sonrasında):
    python3 validation/musteri_gorsel.py docs/img/musteri.png [lon lat]
"""
import json
import math
import os
import sys

import matplotlib
import psycopg

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

BAGLANTI = "host=localhost port={} dbname={} user={} password={}".format(
    os.environ.get("POSTGRES_PORT", "5432"),
    os.environ.get("POSTGRES_DB", "akilli_market"),
    os.environ.get("POSTGRES_USER", "akilli"),
    os.environ.get("POSTGRES_PASSWORD", "akilli"),
)
RENK = {("yaya", "mini"): "#1b9e77", ("yaya", "super"): "#7570b3",
        ("arac", "mini"): "#d95f02", ("arac", "super"): "#e7298a"}


def main(cikti, lon=None, lat=None):
    with psycopg.connect(BAGLANTI) as b:
        if lon is None:
            lon, lat = b.execute("""SELECT ST_X(g), ST_Y(g) FROM (
                                        SELECT ST_Transform(ST_Centroid(geom_m), 4326) AS g
                                        FROM konum.erisim_parca ORDER BY nufus DESC LIMIT 1) x""").fetchone()
        rotalar = []
        for kip in ("yaya", "arac"):
            for tur in ("mini", "super"):
                r = b.execute("""SELECT coalesce(ad, '(isimsiz)'), mesafe_m, sure_s, ST_AsGeoJSON(rota_geom),
                                        ST_X(market_geom), ST_Y(market_geom)
                                 FROM musteri.en_yakin_market(%s, %s, %s, %s, 1)""", (lon, lat, kip, tur)).fetchone()
                rotalar.append((kip, tur, *r))
        xs = [c[0] for r in rotalar for c in json.loads(r[5])["coordinates"]]
        ys = [c[1] for r in rotalar for c in json.loads(r[5])["coordinates"]]
        pay = 0.002
        kutu = (min(xs) - pay, min(ys) - pay, max(xs) + pay, max(ys) + pay)
        yollar = b.execute("""SELECT ST_AsGeoJSON(geom) FROM ag.kenar
                              WHERE geom && ST_MakeEnvelope(%s, %s, %s, %s, 4326)""", kutu).fetchall()
        marketler = b.execute("""SELECT ST_X(geom), ST_Y(geom), tur FROM musteri.market
                                 WHERE geom && ST_MakeEnvelope(%s, %s, %s, %s, 4326)""", kutu).fetchall()

    fig, ax = plt.subplots(figsize=(10, 10))
    for (g,) in yollar:
        x, y = zip(*json.loads(g)["coordinates"])
        ax.plot(x, y, color="#d0d0d0", lw=0.8)
    for x, y, tur in marketler:
        ax.plot(x, y, "o", ms=6, color="black" if tur == "super" else "white", mec="black", zorder=3)
    for i, (kip, tur, ad, m, sn, g, mx, my) in enumerate(rotalar):
        x, y = zip(*json.loads(g)["coordinates"])
        kayma = (i - 1.5) * 0.00003            # üst üste binen rotalar görünsün
        ax.plot([v + kayma for v in x], [v + kayma for v in y], color=RENK[kip, tur], lw=2.2,
                label=f"{kip}, en yakın {tur}: {ad}, {m:.0f} m, {sn / 60:.1f} dk")
    ax.plot(lon, lat, "*", ms=18, color="gold", mec="black", zorder=4, label="müşteri")
    ax.set_xlim(kutu[0], kutu[2])
    ax.set_ylim(kutu[1], kutu[3])
    ax.set_aspect(1 / math.cos(math.radians(lat)))
    ax.set_title("Müşteri: en yakın mini / süper market, yaya ve araç rotası")
    ax.legend(loc="lower left", fontsize=8)
    plt.tight_layout()
    plt.savefig(cikti, dpi=80)
    print("yazıldı:", cikti)


if __name__ == "__main__":
    if len(sys.argv) == 4:
        main(sys.argv[1], float(sys.argv[2]), float(sys.argv[3]))
    else:
        main(sys.argv[1] if len(sys.argv) > 1 else "musteri.png")
