"""Doğrulama: tedarik.tsp_rota / tsp_durak (önerilen TSP turu) iki depo için haritada gösterir.

Analiz yapmaz; SQL'in ürettiği turu gözle kontrol etmek için: tur bütün şubelerden geçiyor mu,
yol ağı üzerinde mi, gereksiz geri dönüşler var mı.

Kullanım (scripts/09_tedarik.sh sonrasında):
    python3 validation/tsp_gorsel.py docs/img/tsp.png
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
BASLIK = {"ideal": "İdeal depo", "gercek": "Gerçek depo (Gebze)"}


def halkalar(geojson):
    if geojson["type"] == "Polygon":
        return geojson["coordinates"]
    if geojson["type"] == "MultiPolygon":
        return [h for p in geojson["coordinates"] for h in p]
    raise ValueError(geojson["type"])


def main(cikti):
    with psycopg.connect(BAGLANTI) as b:
        sinir = json.loads(b.execute("SELECT ST_AsGeoJSON(sinir) FROM bolge").fetchone()[0])
        enlem = b.execute("SELECT ST_Y(ST_Centroid(sinir)) FROM bolge").fetchone()[0]
        sonuc = {r[0]: r[1:] for r in b.execute(
            """SELECT depo_tur, round(sure_s / 60), round((mesafe_m / 1000)::numeric, 1),
                      round(iyilesme_yuzde::numeric, 1)
               FROM tedarik.tsp_sonuc WHERE yontem = 'pgr_tsp_iyilestirme'""")}
        rotalar, duraklar = {}, {}
        for depo_tur in sonuc:
            rotalar[depo_tur] = [json.loads(g)["coordinates"] for (g,) in b.execute(
                "SELECT ST_AsGeoJSON(geom) FROM tedarik.tsp_rota WHERE depo_tur = %s ORDER BY sira",
                (depo_tur,))]
            duraklar[depo_tur] = b.execute(
                """SELECT sira, ST_X(geom), ST_Y(geom), tur FROM tedarik.tsp_durak
                   WHERE depo_tur = %s ORDER BY sira""", (depo_tur,)).fetchall()

    turlar = [t for t in ("ideal", "gercek") if t in sonuc]
    fig, eksenler = plt.subplots(1, len(turlar), figsize=(9 * len(turlar), 9))
    eksenler = eksenler if len(turlar) > 1 else [eksenler]
    for ax, depo_tur in zip(eksenler, turlar):
        for halka in halkalar(sinir):
            xs, ys = zip(*halka)
            ax.fill(xs, ys, color="#f2f2f2", ec="black", lw=1)
        for cizgiler in rotalar[depo_tur]:
            for c in cizgiler:
                xs, ys = zip(*c)
                ax.plot(xs, ys, color="#2c7bb6", lw=1.6)
        for sira, x, y, tur in duraklar[depo_tur]:
            if tur == "depo":
                ax.plot(x, y, "s", ms=12, color="#d7191c", mec="black", zorder=3)
            else:
                ax.plot(x, y, "o", ms=6, color="white", mec="black", zorder=3)
                ax.annotate(str(sira - 1), (x, y), xytext=(3, 3), textcoords="offset points", fontsize=8)
        dk, km, iyi = sonuc[depo_tur]
        ax.set_title(f"{BASLIK[depo_tur]}: {dk:.0f} dk, {km} km, rastgele sıraya göre %{iyi} kısa")
        ax.set_aspect(1 / math.cos(math.radians(enlem)))
    eksenler[0].legend(handles=[
        plt.Line2D([], [], marker="s", ls="", ms=10, color="#d7191c", mec="black", label="depo"),
        plt.Line2D([], [], marker="o", ls="", mfc="white", mec="black", label="şube (ziyaret sırası)"),
        plt.Line2D([], [], color="#2c7bb6", lw=1.6, label="tur")], loc="lower right")
    plt.tight_layout()
    plt.savefig(cikti, dpi=80)
    print("yazıldı:", cikti)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "tsp.png")
