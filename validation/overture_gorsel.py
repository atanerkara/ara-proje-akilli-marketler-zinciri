"""Doğrulama: OSM marketleri ile Overture marketlerinin eşleştirmesini haritada gösterir.

Analiz yapmaz; sql/22_overture.sql'in sonucunu (overture.market.eslesme) gözle kontrol etmek için:
eşleşen çiftler gerçekten aynı yer mi (aralarındaki çizgi kısa mı), "yeni" sayılanlar OSM
marketlerinden uzakta mı, zincir marketler (A101, Şok) nerede yoğunlaşıyor.

Sol: bütün bölge. Sağ: en çok yeni marketin olduğu 2 km'lik kare (yakından).

Kullanım (scripts/11_overture.sh sonrasında):
    python3 validation/overture_gorsel.py docs/img/overture.png
"""
import json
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


def halkalar(geojson):
    if geojson["type"] == "Polygon":
        return geojson["coordinates"]
    return [h for p in geojson["coordinates"] for h in p]


def ciz(ax, sinir, osm, eslesen, yeni, kopya):
    for halka in halkalar(sinir):
        xs, ys = zip(*halka)
        ax.plot(xs, ys, color="black", lw=1)
    for x, y, tur in osm:
        ax.plot(x, y, "o", color="#2c7bb6", mec="black", mew=0.3, ms=4 if tur == "super" else 3)
    for ox, oy, mx, my in eslesen:
        ax.plot([ox, mx], [oy, my], color="#555555", lw=0.8)
        ax.plot(ox, oy, "s", color="#fdae61", mec="black", mew=0.3, ms=3)
    for x, y, ad in yeni:
        ax.plot(x, y, "^", color="#d7191c", mec="black", mew=0.3, ms=4)
    for x, y in kopya:
        ax.plot(x, y, "x", color="#7b3294", ms=4)


def main(cikti):
    with psycopg.connect(BAGLANTI) as vt:
        sinir = json.loads(vt.execute("SELECT ST_AsGeoJSON(sinir) FROM public.bolge").fetchone()[0])
        osm = vt.execute("""SELECT ST_X(geom), ST_Y(geom), tur FROM public.market
                            WHERE kaynak = 'osm' AND tur <> 'haric' AND bolge_ici""").fetchall()
        eslesen = vt.execute("""SELECT ST_X(o.geom), ST_Y(o.geom), ST_X(m.geom), ST_Y(m.geom)
                                FROM overture.market o JOIN public.market m ON m.id = o.osm_market_id
                                WHERE o.bolge_ici""").fetchall()
        yeni = vt.execute("""SELECT ST_X(geom), ST_Y(geom), ad FROM overture.market
                             WHERE eslesme IS NULL AND bolge_ici""").fetchall()
        kopya = vt.execute("""SELECT ST_X(geom), ST_Y(geom) FROM overture.market
                              WHERE eslesme = 'overture_kopya' AND bolge_ici""").fetchall()
        # yakın görünüm: en çok yeni market olan 2 km'lik kare (metrik ızgara)
        x0, y0, x1, y1 = vt.execute("""
            WITH k AS (SELECT ST_SquareGrid(2000, ST_Transform(sinir, p.srid)) AS h
                       FROM public.bolge, (SELECT public.parametre_sayi('bolge_srid')::int AS srid) p)
            SELECT ST_XMin(e), ST_YMin(e), ST_XMax(e), ST_YMax(e) FROM (
                SELECT ST_Transform((k.h).geom, 4326) AS e, count(*) AS n
                FROM k JOIN overture.market o
                  ON ST_Intersects((k.h).geom, ST_Transform(o.geom, ST_SRID((k.h).geom)))
                WHERE o.eslesme IS NULL
                GROUP BY (k.h).geom ORDER BY n DESC LIMIT 1) x""").fetchone()

    fig, (sol, sag) = plt.subplots(1, 2, figsize=(16, 8), gridspec_kw={"width_ratios": [1.6, 1]})
    for ax in (sol, sag):
        ciz(ax, sinir, osm, eslesen, yeni, kopya)
        ax.set_aspect(1 / 0.755)   # ~41° enlemde 1° boylam ≈ 0,755° enlem
    sag.set_xlim(x0, x1)
    sag.set_ylim(y0, y1)
    for x, y, ad in yeni:
        if x0 <= x <= x1 and y0 <= y <= y1:
            sag.annotate(ad, (x, y), fontsize=6, xytext=(3, 3), textcoords="offset points")
    sol.set_title(f"OSM {len(osm)} market · Overture: {len(eslesen)} eşleşen, {len(yeni)} yeni, "
                  f"{len(kopya)} kopya (bölge içi)")
    sag.set_title("En çok yeni market olan 2 km'lik kare")
    sol.plot([], [], "o", color="#2c7bb6", mec="black", label="OSM marketi")
    sol.plot([], [], "s", color="#fdae61", mec="black", label="Overture, OSM ile eşleşen (çizgi: eşi)")
    sol.plot([], [], "^", color="#d7191c", mec="black", label="Overture, OSM'de yok (yeni)")
    sol.plot([], [], "x", color="#7b3294", label="Overture kopyası")
    sol.legend(loc="lower left", fontsize=8)
    fig.tight_layout()
    fig.savefig(cikti, dpi=130)
    print("yazıldı:", cikti)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "overture.png")
