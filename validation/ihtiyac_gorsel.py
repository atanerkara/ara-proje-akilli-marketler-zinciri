"""Doğrulama: konum.erisim_parca (yol ağı üzerinden erişim) ve konum.ihtiyac_bolge / ihtiyac_oneri
sonuçlarını haritada gösterir.

Analiz yapmaz; SQL'in ürettiği sonuçları gözle kontrol etmek için: erişimsiz görünen yerler
gerçekten marketlerden uzak mı, ihtiyaç bölgeleri ve öneriler yerleşim yerlerinde mi.

Sol: nüfuslu parçaların erişimi. Sağ: ihtiyaç bölgeleri ve önerilen yeni marketler.

Kullanım (scripts/08_konum.sh sonrasında):
    python3 validation/ihtiyac_gorsel.py docs/img/ihtiyac.png
"""
import json
import math
import os
import sys

import matplotlib
import psycopg

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import Patch  # noqa: E402

BAGLANTI = "host=localhost port={} dbname={} user={} password={}".format(
    os.environ.get("POSTGRES_PORT", "5432"),
    os.environ.get("POSTGRES_DB", "akilli_market"),
    os.environ.get("POSTGRES_USER", "akilli"),
    os.environ.get("POSTGRES_PASSWORD", "akilli"),
)
ERISIM_RENK = {"ikisi": "#1a9850", "sadece_super": "#fee08b", "sadece_mini": "#91bfdb", "hicbiri": "#d73027"}
IHTIYAC_RENK = {"super": "#d73027", "mini": "#fc8d59"}


def halkalar(geojson):
    if geojson["type"] == "Polygon":
        return geojson["coordinates"]
    if geojson["type"] == "MultiPolygon":
        return [h for p in geojson["coordinates"] for h in p]
    raise ValueError(geojson["type"])


def ciz(ax, g, **kw):
    for halka in halkalar(json.loads(g)):
        xs, ys = zip(*halka)
        ax.fill(xs, ys, **kw)


def main(cikti):
    with psycopg.connect(BAGLANTI) as b:
        parcalar = b.execute("""SELECT ST_AsGeoJSON(geom),
                                   CASE WHEN mini_erisim AND super_erisim THEN 'ikisi'
                                        WHEN super_erisim THEN 'sadece_super'
                                        WHEN mini_erisim THEN 'sadece_mini' ELSE 'hicbiri' END
                                FROM konum.erisim_parca WHERE nufus > 0""").fetchall()
        bolgeler = b.execute("""SELECT ST_AsGeoJSON(geom), tur FROM konum.ihtiyac_bolge
                                WHERE gereken_market > 0""").fetchall()
        oneriler = b.execute("SELECT ST_X(geom), ST_Y(geom), tur FROM konum.ihtiyac_oneri").fetchall()
        marketler = b.execute("SELECT ST_X(geom), ST_Y(geom), tur FROM konum.market_yaya").fetchall()
        sinir = b.execute("SELECT ST_AsGeoJSON(sinir) FROM bolge").fetchone()[0]
        enlem = b.execute("SELECT ST_Y(ST_Centroid(sinir)) FROM bolge").fetchone()[0]

    fig, (sol, sag) = plt.subplots(1, 2, figsize=(18, 8.5))
    oran = 1 / math.cos(math.radians(enlem))
    xs = [p[0] for h in halkalar(json.loads(sinir)) for p in h]
    ys = [p[1] for h in halkalar(json.loads(sinir)) for p in h]

    for ax in (sol, sag):
        ciz(ax, sinir, color="#f7f7f7", ec="black", lw=1)
    for g, durum in parcalar:
        ciz(sol, g, color=ERISIM_RENK[durum], lw=0)
    for g, tur in bolgeler:
        ciz(sag, g, color=IHTIYAC_RENK[tur], alpha=0.6, ec="black", lw=0.4)
    for ax in (sol, sag):
        for x, y, tur in marketler:
            ax.plot(x, y, "o", color="black" if tur == "super" else "white", mec="black", ms=3)
    for x, y, tur in oneriler:
        sag.plot(x, y, "*", ms=11 if tur == "super" else 8, mec="black", mew=0.6,
                 color="#7b3294" if tur == "super" else "#c2a5cf")

    for ax in (sol, sag):
        ax.set_xlim(min(xs) - 0.01, max(xs) + 0.01)
        ax.set_ylim(min(ys) - 0.01, max(ys) + 0.01)
        ax.set_aspect(oran)
    sol.set_title("Erişim (yoğun mahalle: yürüme 500 m / 1 km, seyrek: araç 5 / 10 dk)")
    sol.legend(handles=[Patch(color=ERISIM_RENK["ikisi"], label="markete ve süper markete erişim var"),
                        Patch(color=ERISIM_RENK["sadece_super"], label="sadece süper (500 m'de market yok)"),
                        Patch(color=ERISIM_RENK["sadece_mini"], label="sadece market (süper uzak)"),
                        Patch(color=ERISIM_RENK["hicbiri"], label="hiçbiri"),
                        plt.Line2D([], [], marker="o", ls="", color="black", label="süper"),
                        plt.Line2D([], [], marker="o", ls="", mfc="white", mec="black", label="mini")],
               loc="lower right", fontsize=8)
    sag.set_title("Market ihtiyacı olan bölgeler ve önerilen yeni marketler")
    sag.legend(handles=[Patch(color=IHTIYAC_RENK["super"], alpha=0.6, label="süper market ihtiyacı"),
                        Patch(color=IHTIYAC_RENK["mini"], alpha=0.6, label="mini market ihtiyacı"),
                        plt.Line2D([], [], marker="*", ls="", ms=11, mec="black", color="#7b3294",
                                   label="önerilen süper"),
                        plt.Line2D([], [], marker="*", ls="", ms=8, mec="black", color="#c2a5cf",
                                   label="önerilen mini")],
               loc="lower right", fontsize=8)
    plt.tight_layout()
    plt.savefig(cikti, dpi=80)
    print("yazıldı:", cikti)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "ihtiyac.png")
