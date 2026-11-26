"""Doğrulama: en kısa yol algoritmaları deneyinin (sql/80_algoritma_deneyi.sql) bağımsız kontrolü.

pgRouting kullanılmaz: deneyin kenarları (deney.kenar_xy) ve çiftleri (deney.cift) veri tabanından
okunur, her çift için en kısa yol Python'un standart heapq modülüyle yazılmış Dijkstra ile
hesaplanır. Sonra her pgRouting algoritmasının maliyeti (deney.yol_sonuc) bununla karşılaştırılır:
hangi algoritma kaç çiftte gerçekten en kısa yolu buldu.

Kenar kuralları SQL'dekiyle aynı: maliyeti < 0 olan yön geçilemez; araç yönlü (cost: source →
target, reverse_cost: target → source), yaya yönsüz (iki yön aynı maliyet).

Kullanım (scripts/12_algoritma_deneyi.sh sonrasında):
    python3 validation/algoritma_dogrula.py
"""
import heapq
import os
import sys
from collections import defaultdict

import psycopg

BAGLANTI = "host=localhost port={} dbname={} user={} password={}".format(
    os.environ.get("POSTGRES_PORT", "5432"),
    os.environ.get("POSTGRES_DB", "akilli_market"),
    os.environ.get("POSTGRES_USER", "akilli"),
    os.environ.get("POSTGRES_PASSWORD", "akilli"),
)
TOLERANS = 1e-6


def en_kisa(komsu, kaynak, hedef):
    uzak = {}
    kuyruk = [(0.0, kaynak)]
    while kuyruk:
        m, d = heapq.heappop(kuyruk)
        if d in uzak:
            continue
        uzak[d] = m
        if d == hedef:
            return m
        for h, c in komsu[d]:
            if h not in uzak:
                heapq.heappush(kuyruk, (m + c, h))
    return None


def main():
    with psycopg.connect(BAGLANTI) as vt:
        kenarlar = vt.execute("SELECT source, target, arac_cost, arac_rcost, yaya_cost FROM deney.kenar_xy").fetchall()
        ciftler = vt.execute("SELECT kip, cift_id, kaynak, hedef FROM deney.cift ORDER BY kip, cift_id").fetchall()
        sonuclar = vt.execute("SELECT kip, algoritma, cift_id, maliyet FROM deney.yol_sonuc").fetchall()

    komsu = {"arac": defaultdict(list), "yaya": defaultdict(list)}
    for s, t, ac, ar, yc in kenarlar:
        if ac >= 0:
            komsu["arac"][s].append((t, ac))
        if ar >= 0:
            komsu["arac"][t].append((s, ar))
        if yc >= 0:
            komsu["yaya"][s].append((t, yc))
            komsu["yaya"][t].append((s, yc))

    dogru = {(kip, cid): en_kisa(komsu[kip], k, h) for kip, cid, k, h in ciftler}
    print(f"{len(kenarlar)} kenar, {len(ciftler)} çift; bağımsız Dijkstra hesaplandı")

    ozet = defaultdict(lambda: [0, 0, 0.0])   # (kip, algoritma) -> [çift, en kısa değil, en çok fark %]
    for kip, alg, cid, maliyet in sonuclar:
        o = ozet[(kip, alg)]
        o[0] += 1
        d = dogru[(kip, cid)]
        if maliyet is None or d is None or abs(maliyet - d) > TOLERANS * max(1.0, d):
            o[1] += 1
            if maliyet is not None and d:
                o[2] = max(o[2], (maliyet - d) / d * 100)

    print(f"{'kip':5} {'algoritma':24} {'çift':>5} {'en kısa değil':>14} {'en çok fark %':>14}")
    hatali_dijkstra = False
    for (kip, alg), (n, hata, fark) in sorted(ozet.items()):
        print(f"{kip:5} {alg:24} {n:5} {hata:14} {fark:14.2f}")
        if alg == "dijkstra" and hata:
            hatali_dijkstra = True
    # Dijkstra (projede kullanılan) bağımsız sonuçla birebir aynı olmalı
    sys.exit(1 if hatali_dijkstra else 0)


if __name__ == "__main__":
    main()
