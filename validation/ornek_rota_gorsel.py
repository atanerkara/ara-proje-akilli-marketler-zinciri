"""Doğrulama: ag.ornek_rota tablosundaki araç ve yaya rotasını harita görseli olarak çizer.

Analiz yapmaz; sadece SQL'in ürettiği sonucu gözle kontrol etmek için çizer
(rota gerçekten yolları takip ediyor mu, bölge sınırı ve marketler doğru yerde mi).

Kullanım (veri tabanı çalışıyorken, scripts/04_ag_kur.sh sonrasında):
    python3 validation/ornek_rota_gorsel.py docs/img/ornek_rota.png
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


def geometriler(baglanti, sql):
    return [json.loads(satir[0]) for satir in baglanti.execute(sql)]


def ciz(ax, geojson, **stil):
    tur, koordinat = geojson["type"], geojson["coordinates"]
    if tur == "LineString":
        cizgiler = [koordinat]
    elif tur == "MultiPolygon":
        cizgiler = [halka for poligon in koordinat for halka in poligon]
    else:
        raise ValueError(tur)
    for cizgi in cizgiler:
        xs, ys = zip(*cizgi)
        ax.plot(xs, ys, **stil)


def main(cikti):
    with psycopg.connect(BAGLANTI) as b:
        sinir = geometriler(b, "SELECT ST_AsGeoJSON(sinir) FROM bolge")
        yollar = geometriler(b, """SELECT ST_AsGeoJSON(geom) FROM ag.kenar
            WHERE highway IN ('motorway','trunk','primary','secondary','tertiary','residential')""")
        marketler = geometriler(b, """SELECT ST_AsGeoJSON(m.geom) FROM osm.market m, bolge b
            WHERE ST_Within(m.geom, b.sinir)""")
        enlem = b.execute("SELECT ST_Y(ST_Centroid(sinir)) FROM bolge").fetchone()[0]
        rotalar = {tur: geometriler(b, f"SELECT ST_AsGeoJSON(geom) FROM ag.ornek_rota WHERE tur = '{tur}'")
                   for tur in ("arac", "yaya")}

    fig, eksenler = plt.subplots(1, 2, figsize=(16, 8))
    for ax, (tur, renk) in zip(eksenler, [("arac", "crimson"), ("yaya", "royalblue")]):
        for g in yollar:
            ciz(ax, g, color="#bbbbbb", lw=0.3)
        for g in sinir:
            ciz(ax, g, color="black", lw=1)
        for g in rotalar[tur]:
            ciz(ax, g, color=renk, lw=2.2)
        for g in marketler:
            ax.plot(*g["coordinates"], "o", color="darkgreen", ms=3)
        ax.set_title(f"Örnek {tur} rotası (yeşil: marketler)")
        # Derece cinsinden çizimde doğu-batı yönü bu enlemde cos(enlem) kadar kısalır
        ax.set_aspect(1 / math.cos(math.radians(enlem)))
    plt.tight_layout()
    plt.savefig(cikti, dpi=80)
    print("yazıldı:", cikti)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "ornek_rota.png")
