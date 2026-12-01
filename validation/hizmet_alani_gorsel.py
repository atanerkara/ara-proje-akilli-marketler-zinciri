"""Doğrulama: konum.hizmet_alani (Voronoi) hücrelerini yük durumuna göre renkli çizer.

Analiz yapmaz; SQL'in ürettiği hücreleri gözle kontrol etmek için:
hücreler karaya kırpılmış mı, karşı kıyı marketleri dışarıda mı, yük renkleri makul mü.

Kullanım (scripts/08_konum.sh sonrasında):
    python3 validation/hizmet_alani_gorsel.py docs/img/hizmet_alani.png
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
RENK = {"asiri": "#d7301f", "normal": "#d9d9d9", "dusuk": "#3182bd"}


def halkalar(geojson):
    if geojson["type"] == "Polygon":
        return geojson["coordinates"]
    if geojson["type"] == "MultiPolygon":
        return [h for p in geojson["coordinates"] for h in p]
    raise ValueError(geojson["type"])


def main(cikti):
    with psycopg.connect(BAGLANTI) as b:
        hucreler = b.execute(
            "SELECT ST_AsGeoJSON(geom), yuk FROM konum.hizmet_alani WHERE bolge_ici").fetchall()
        tampon_hucreler = b.execute(
            "SELECT ST_AsGeoJSON(geom) FROM konum.hizmet_alani WHERE NOT bolge_ici").fetchall()
        sinir = json.loads(b.execute("SELECT ST_AsGeoJSON(sinir) FROM bolge").fetchone()[0])
        enlem = b.execute("SELECT ST_Y(ST_Centroid(sinir)) FROM bolge").fetchone()[0]
        marketler = b.execute("""SELECT ST_X(geom), ST_Y(geom), tur, ayni_yaka
                                 FROM konum.voronoi_market""").fetchall()

    fig, ax = plt.subplots(figsize=(11, 9))
    # Bölge dışındaki (tampon) marketlerin hücreleri: sınıra yakın yerlerin en yakın marketi dışarıda olabilir
    for (g,) in tampon_hucreler:
        for halka in halkalar(json.loads(g)):
            xs, ys = zip(*halka)
            ax.fill(xs, ys, color="#f2f2f2", lw=0.4, ec="#bdbdbd")
    for g, yuk in hucreler:
        for halka in halkalar(json.loads(g)):
            xs, ys = zip(*halka)
            ax.fill(xs, ys, color=RENK[yuk], alpha=0.85, lw=0.4, ec="white")
    for halka in halkalar(sinir):
        xs, ys = zip(*halka)
        ax.plot(xs, ys, color="black", lw=1)
    for x, y, tur, ayni_yaka in marketler:
        if not ayni_yaka:
            ax.plot(x, y, "x", color="black", ms=5)
        else:
            ax.plot(x, y, "o", color="black" if tur == "super" else "white", mec="black", ms=3.5)
    ax.set_aspect(1 / math.cos(math.radians(enlem)))
    ax.set_title("Voronoi hizmet alanları ve yük (bölge içi marketler)")
    ax.legend(handles=[Patch(color=RENK["asiri"], label="aşırı yük"),
                       Patch(color=RENK["normal"], label="normal"),
                       Patch(color=RENK["dusuk"], label="düşük yük"),
                       Patch(color="#f2f2f2", ec="#bdbdbd", label="bölge dışı marketin hücresi")]
              + [plt.Line2D([], [], marker="o", ls="", color="black", label="süper"),
                 plt.Line2D([], [], marker="o", ls="", mfc="white", mec="black", label="mini"),
                 plt.Line2D([], [], marker="x", ls="", color="black", label="karşı kıyı (dışarıda)")],
              loc="lower right")
    plt.tight_layout()
    plt.savefig(cikti, dpi=80)
    print("yazıldı:", cikti)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "hizmet_alani.png")
