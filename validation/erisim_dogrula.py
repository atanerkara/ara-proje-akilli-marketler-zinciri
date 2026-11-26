"""Doğrulama: konum.dugum_erisim (pgRouting, sanal kaynak düğümlü çok kaynaklı Dijkstra) sonuçlarını
bağımsız bir Dijkstra uygulamasıyla karşılaştırır.

pgRouting kullanılmaz: kenarlar ve marketler veri tabanından okunur, Dijkstra burada Python'un
standart heapq modülüyle yeniden yazılır. İki yöntem bütün düğümlerde aynı sonucu vermeli.

Kontrol edilenler (4 sütun):
  yaya_market_m, yaya_super_m : yönsüz, metre, kaynak maliyeti = marketin düğüme uzaklığı
  arac_market_s, arac_super_s : yönlü, saniye, düğümden markete (ters grafta marketten düğüme)

Kullanım (scripts/08_konum.sh sonrasında):
    python3 validation/erisim_dogrula.py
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


def dijkstra(komsu, kaynaklar):
    """Çok kaynaklı Dijkstra. kaynaklar: {düğüm: başlangıç maliyeti}."""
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
    with psycopg.connect(BAGLANTI) as b:
        kenarlar = b.execute("""SELECT source, target, uzunluk_m, yaya_sure_s,
                                       arac_sure_s, arac_sure_ters_s FROM ag.kenar""").fetchall()
        marketler = b.execute("""SELECT mm.tur, m.dugum_yaya, m.dugum_yaya_m, m.dugum_arac
                                 FROM konum.market_yaya mm JOIN public.market m ON m.id = mm.market_id""").fetchall()
        sql = {r[0]: r[1:] for r in b.execute(
            "SELECT dugum, yaya_market_m, yaya_super_m, arac_market_s, arac_super_s FROM konum.dugum_erisim")}

    yaya = defaultdict(list)
    arac_ters = defaultdict(list)       # ters graf: kenar yönleri çevrilmiş
    for s, t, uzunluk, yaya_s, arac_s, arac_ters_s in kenarlar:
        if yaya_s >= 0:
            yaya[s].append((t, uzunluk))
            yaya[t].append((s, uzunluk))
        if arac_s >= 0:                  # s → t gerçek yön; ters grafta t → s
            arac_ters[t].append((s, arac_s))
        if arac_ters_s >= 0:             # t → s gerçek yön; ters grafta s → t
            arac_ters[s].append((t, arac_ters_s))

    def kaynak(sadece_super, kip):
        k = {}
        for tur, d_yaya, d_yaya_m, d_arac in marketler:
            if sadece_super and tur != "super":
                continue
            d, m = (d_yaya, d_yaya_m) if kip == "yaya" else (d_arac, 0.0)
            k[d] = min(k.get(d, float("inf")), m)
        return k

    sonuclar = [
        dijkstra(yaya, kaynak(False, "yaya")),
        dijkstra(yaya, kaynak(True, "yaya")),
        dijkstra(arac_ters, kaynak(False, "arac")),
        dijkstra(arac_ters, kaynak(True, "arac")),
    ]
    adlar = ["yaya_market_m", "yaya_super_m", "arac_market_s", "arac_super_s"]
    hata = 0
    for i, ad in enumerate(adlar):
        uyusan = farkli = 0
        en_buyuk = 0.0
        for dugum, degerler in sql.items():
            a, p = degerler[i], sonuclar[i].get(dugum)
            if a is None and p is None:
                uyusan += 1
            elif a is None or p is None:
                farkli += 1
            else:
                fark = abs(a - p)
                en_buyuk = max(en_buyuk, fark)
                if fark <= TOLERANS * max(1.0, p):
                    uyusan += 1
                else:
                    farkli += 1
        hata += farkli
        print(f"{ad:15s} düğüm {len(sql)}  uyuşan {uyusan}  farklı {farkli}  en büyük fark {en_buyuk:.2e}")
    print("SONUÇ:", "hepsi aynı" if hata == 0 else f"{hata} fark var")
    sys.exit(1 if hata else 0)


if __name__ == "__main__":
    main()
