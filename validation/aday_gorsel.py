"""Doğrulama: konum.kapatma_aday ve konum.genisletme_aday sonuçlarını haritada gösterir.

Analiz yapmaz; SQL'in ürettiği adayları gözle kontrol etmek için:
kapatılan marketlerin yanında gerçekten aynı türden açık market var mı, genişletme adayları
büyük/yoğun hücrelerde mi.

Sol panel: bütün ilçe, genişletme adayları. Sağdaki küçük paneller: kapatma adaylarının
kümeleri (birbirine ~1 km'den yakın adaylar bir küme), kapatılan marketten açık kalan
alternatife çizgi.

Kullanım (scripts/08_konum.sh sonrasında):
    python3 validation/aday_gorsel.py docs/img/aday.png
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


def halkalar(geojson):
    if geojson["type"] == "Polygon":
        return geojson["coordinates"]
    if geojson["type"] == "MultiPolygon":
        return [h for p in geojson["coordinates"] for h in p]
    raise ValueError(geojson["type"])


def zemin(ax, hucreler, sinir, marketler):
    for (g,) in hucreler:
        for halka in halkalar(json.loads(g)):
            xs, ys = zip(*halka)
            ax.fill(xs, ys, color="#f0f0f0", lw=0.4, ec="#9e9e9e")
    for halka in halkalar(sinir):
        xs, ys = zip(*halka)
        ax.plot(xs, ys, color="black", lw=1)
    for x, y, tur in marketler:
        ax.plot(x, y, "o", color="black" if tur == "super" else "white", mec="black", ms=3)


def kumele(noktalar, esik):
    """Basit tek bağlantılı kümeleme (sadece çizim için): esik (derece) içindekiler aynı küme."""
    kume = list(range(len(noktalar)))
    for i, (xi, yi) in enumerate(noktalar):
        for j, (xj, yj) in enumerate(noktalar[:i]):
            if math.hypot(xi - xj, yi - yj) < esik:
                eski, yeni = kume[i], kume[j]
                kume = [yeni if k == eski else k for k in kume]
    gruplar = {}
    for i, k in enumerate(kume):
        gruplar.setdefault(k, []).append(i)
    return list(gruplar.values())


def main(cikti):
    with psycopg.connect(BAGLANTI) as b:
        hucreler = b.execute("SELECT ST_AsGeoJSON(geom) FROM konum.hizmet_alani").fetchall()
        sinir = json.loads(b.execute("SELECT ST_AsGeoJSON(sinir) FROM bolge").fetchone()[0])
        enlem = b.execute("SELECT ST_Y(ST_Centroid(sinir)) FROM bolge").fetchone()[0]
        marketler = b.execute("SELECT ST_X(geom), ST_Y(geom), tur FROM konum.market_yaya").fetchall()
        genis = b.execute("SELECT ST_X(geom), ST_Y(geom), super_erisimde FROM konum.genisletme_aday").fetchall()
        kapat = b.execute("""SELECT ST_X(ka.geom), ST_Y(ka.geom), ka.kapat_oneri, ST_X(m.geom), ST_Y(m.geom),
                                    coalesce(ka.ad, '(isimsiz)')
                             FROM konum.kapatma_aday ka
                             LEFT JOIN public.market m ON m.id = ka.kalan_alternatif_id""").fetchall()

    kumeler = kumele([(k[0], k[1]) for k in kapat], 0.01)
    satir = math.ceil(len(kumeler) / 2)
    fig = plt.figure(figsize=(18, 9))
    izgara = fig.add_gridspec(satir, 4)
    sol = fig.add_subplot(izgara[:, :2])
    oran = 1 / math.cos(math.radians(enlem))

    zemin(sol, hucreler, sinir, marketler)
    for x, y, erisimde in genis:
        sol.plot(x, y, "^", ms=11, mec="black", color="#fdae61" if erisimde else "#1a9850")
    xs = [p[0] for h in halkalar(sinir) for p in h]
    ys = [p[1] for h in halkalar(sinir) for p in h]
    sol.set_xlim(min(xs) - 0.01, max(xs) + 0.01)
    sol.set_ylim(min(ys) - 0.01, max(ys) + 0.01)
    sol.set_aspect(oran)
    sol.set_title("Genişletme adayları (aşırı yüklü mini)")
    sol.legend(handles=[
        plt.Line2D([], [], marker="^", ls="", ms=10, mec="black", color="#1a9850",
                   label="yürüme eşiğinde süper yok"),
        plt.Line2D([], [], marker="^", ls="", ms=10, mec="black", color="#fdae61",
                   label="yürüme eşiğinde süper var"),
        plt.Line2D([], [], marker="o", ls="", color="black", label="süper"),
        plt.Line2D([], [], marker="o", ls="", mfc="white", mec="black", label="mini")],
        loc="lower right")

    for n, kume in enumerate(kumeler):
        sag = fig.add_subplot(izgara[n // 2, 2 + n % 2])
        zemin(sag, hucreler, sinir, marketler)
        for i in kume:
            x, y, oneri, ax_, ay_, ad = kapat[i]
            if oneri:
                sag.plot([x, ax_], [y, ay_], color="#d7301f", lw=1.5)
                sag.plot(x, y, "X", ms=11, mec="black", color="#d7301f")
            else:
                sag.plot(x, y, "s", ms=9, mec="black", color="#fee08b")
            sag.annotate(ad, (x, y), xytext=(4, 4), textcoords="offset points", fontsize=7)
        kx = [kapat[i][0] for i in kume] + [kapat[i][3] for i in kume if kapat[i][2]]
        ky = [kapat[i][1] for i in kume] + [kapat[i][4] for i in kume if kapat[i][2]]
        yari = max(max(kx) - min(kx), (max(ky) - min(ky)) * oran, 0.004) / 2 + 0.0015
        ox, oy = (max(kx) + min(kx)) / 2, (max(ky) + min(ky)) / 2
        sag.set_xlim(ox - yari, ox + yari)
        sag.set_ylim(oy - yari / oran, oy + yari / oran)
        sag.set_aspect(oran)
        sag.set_xticks([])
        sag.set_yticks([])
        sag.set_title(f"Kapatma kümesi {n + 1}", fontsize=9)
    fig.legend(handles=[
        plt.Line2D([], [], marker="X", ls="-", ms=10, mec="black", color="#d7301f",
                   label="kapatma önerisi → açık kalan alternatif"),
        plt.Line2D([], [], marker="s", ls="", ms=8, mec="black", color="#fee08b",
                   label="kurala uyan, korunan (başkasının son alternatifi)")],
        loc="lower right")

    plt.tight_layout()
    plt.savefig(cikti, dpi=80)
    print("yazıldı:", cikti)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "aday.png")
