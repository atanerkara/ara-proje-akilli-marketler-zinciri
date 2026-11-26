"""Doğrulama: musteri.en_yakin_market (pgr_withPoints) sonuçlarını bağımsız bir Dijkstra ile karşılaştırır.

pgRouting kullanılmaz. Müşteri noktasının bağlandığı kenar ve konumu (musteri.baglan: girdi, analiz
değil) veri tabanından alınır; nokta, kenarı ikiye bölen sanal bir başlangıç olarak Python'da
(heapq) en kısa yol aranır:
  yaya: noktadan kenarın iki ucuna oran × uzunluk ve (1 − oran) × uzunluk (yönsüz, metre)
  araç: noktadan target'a (1 − oran) × süre (ileri yön açıksa), source'a oran × ters süre (yönlü)
Her nokta, kip ve tür için en yakın marketin toplam maliyeti (ağ + bağlantılar) SQL ile aynı olmalı.
'mini' isteğinde süper marketler de aday (süper market mini ihtiyacını karşılar).

Kullanım (scripts/10_musteri.sh sonrasında):
    python3 validation/musteri_dogrula.py
"""
import heapq
import os
import random
import sys
from collections import defaultdict

import psycopg

BAGLANTI = "host=localhost port={} dbname={} user={} password={}".format(
    os.environ.get("POSTGRES_PORT", "5432"),
    os.environ.get("POSTGRES_DB", "akilli_market"),
    os.environ.get("POSTGRES_USER", "akilli"),
    os.environ.get("POSTGRES_PASSWORD", "akilli"),
)
NOKTA_SAYISI = 30
TOHUM = 7
TOLERANS = 0.5       # m (yaya) / sn (araç): kısmi kenar uzunluğu SQL'de geodezik, burada oran × uzunluk


def dijkstra(komsu, kaynaklar):
    uzak = {}
    kuyruk = [(m, d) for d, m in kaynaklar.items()]
    heapq.heapify(kuyruk)
    while kuyruk:
        m, d = heapq.heappop(kuyruk)
        if d in uzak:
            continue
        uzak[d] = m
        for h, c in komsu[d]:
            if h not in uzak:
                heapq.heappush(kuyruk, (m + c, h))
    return uzak


def main():
    rnd = random.Random(TOHUM)
    with psycopg.connect(BAGLANTI) as b:
        v = b.execute("SELECT public.parametre_sayi('yaya_hiz_kmh') / 3.6").fetchone()[0]
        kenarlar = {r[0]: r[1:] for r in b.execute(
            "SELECT id, source, target, uzunluk_m, yaya_sure_s, arac_sure_s, arac_sure_ters_s FROM ag.kenar")}
        marketler = b.execute("""SELECT market_id, tur, dugum_yaya, dugum_yaya_m, dugum_arac, dugum_arac_m
                                 FROM musteri.market""").fetchall()
        adaylar = [r[0] for r in b.execute(
            "SELECT ST_AsText(ST_Transform(ST_Centroid(geom_m), 4326)) FROM konum.erisim_parca WHERE nufus > 0")]
        noktalar = rnd.sample(adaylar, NOKTA_SAYISI)

        yaya, arac = defaultdict(list), defaultdict(list)
        for s, t, uzunluk, yaya_s, arac_s, arac_ters_s in kenarlar.values():
            if yaya_s >= 0:
                yaya[s].append((t, uzunluk))
                yaya[t].append((s, uzunluk))
            if arac_s >= 0:
                arac[s].append((t, arac_s))
            if arac_ters_s >= 0:
                arac[t].append((s, arac_ters_s))

        hata = karsilastirma = 0
        en_buyuk = 0.0
        for wkt in noktalar:
            lon, lat = b.execute("SELECT ST_X(g), ST_Y(g) FROM ST_GeomFromText(%s) g", (wkt,)).fetchone()
            for kip in ("yaya", "arac"):
                kenar_id, oran, baglanti_m = b.execute(
                    "SELECT kenar_id, oran, baglanti_m FROM musteri.baglan(ST_SetSRID(ST_MakePoint(%s, %s), 4326), %s)",
                    (lon, lat, kip)).fetchone()
                s, t, uzunluk, _ys, arac_s, arac_ters_s = kenarlar[kenar_id]
                if kip == "yaya":
                    kaynak = {s: oran * uzunluk, t: (1 - oran) * uzunluk}
                    if s == t:
                        kaynak = {s: min(oran, 1 - oran) * uzunluk}
                    uzak = dijkstra(yaya, kaynak)
                else:
                    kaynak = {}
                    if arac_s >= 0:
                        kaynak[t] = (1 - oran) * arac_s
                    if arac_ters_s >= 0:
                        kaynak[s] = min(kaynak.get(s, float("inf")), oran * arac_ters_s)
                    uzak = dijkstra(arac, kaynak)
                for tur in ("mini", "super"):
                    # bağımsız: ağ maliyeti + market bağlantısı (+ müşteri bağlantısı)
                    en_iyi = float("inf")
                    for _mid, mtur, dy, dym, da, dam in marketler:
                        if tur == "super" and mtur != "super":   # süper, mini isteğini de karşılar
                            continue
                        if kip == "yaya" and dy is not None and dy in uzak:
                            en_iyi = min(en_iyi, uzak[dy] + dym + baglanti_m)
                        elif kip == "arac" and da in uzak:
                            en_iyi = min(en_iyi, uzak[da] + (dam + baglanti_m) / v)
                    sql = b.execute(
                        "SELECT mesafe_m, sure_s FROM musteri.en_yakin_market(%s, %s, %s, %s, 1)",
                        (lon, lat, kip, tur)).fetchone()
                    deger = sql[0] if kip == "yaya" else sql[1]
                    fark = abs(deger - en_iyi)
                    en_buyuk = max(en_buyuk, fark)
                    karsilastirma += 1
                    if fark > TOLERANS:
                        hata += 1
                        print(f"FARK: {lon:.5f},{lat:.5f} {kip} {tur}: SQL {deger:.2f}  bağımsız {en_iyi:.2f}")
    print(f"{NOKTA_SAYISI} nokta × 2 kip × 2 tür = {karsilastirma} karşılaştırma; "
          f"farklı {hata}; en büyük fark {en_buyuk:.3f} (m ya da sn)")
    print("SONUÇ:", "hepsi aynı" if hata == 0 else f"{hata} fark var")
    sys.exit(1 if hata else 0)


if __name__ == "__main__":
    main()
