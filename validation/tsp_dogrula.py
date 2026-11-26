"""Doğrulama: SQL'deki TSP yöntemlerini (tedarik.tsp_coz) kesin çözümle karşılaştırır.

22 şubenin tamamı için kesin çözüm burada pratik değil (Held-Karp: 2^22 × 22 durum), bu yüzden
rastgele seçilmiş küçük şube alt kümeleri kullanılır:
  1. Held-Karp (dinamik programlama) ile kesin en iyi tur, yönlü matris (tedarik.matris) üzerinde.
  2. Held-Karp'ın kendisi de küçük örnekte kaba kuvvetle (bütün sıralar) kontrol edilir.
  3. Aynı alt küme tedarik.tsp_coz(depo, alt_küme) ile SQL'de çözülür; yöntemlerin en iyiden
     ne kadar uzak olduğu (yüzde fark) raporlanır.

Analiz SQL'de; burada sadece matris okunur ve sonuç kontrol edilir.

Kullanım (scripts/09_tedarik.sh sonrasında):
    python3 validation/tsp_dogrula.py
"""
import itertools
import os
import random
import sys

import psycopg

BAGLANTI = "host=localhost port={} dbname={} user={} password={}".format(
    os.environ.get("POSTGRES_PORT", "5432"),
    os.environ.get("POSTGRES_DB", "akilli_market"),
    os.environ.get("POSTGRES_USER", "akilli"),
    os.environ.get("POSTGRES_PASSWORD", "akilli"),
)
ALT_KUME_BOYU = 12     # Held-Karp: 2^12 × 12 durum, saniyenin altında
DENEME = 10            # her depo için alt küme sayısı
KABA_KUVVET_BOYU = 7   # 7! = 5.040 sıra
TOHUM = 42


def tur_maliyeti(c, tur):
    return sum(c[tur[i], tur[(i + 1) % len(tur)]] for i in range(len(tur)))


def held_karp(c, depo, subeler):
    """Yönlü (asimetrik) TSP için kesin çözüm. Durum: (ziyaret edilen küme, son şube)."""
    n = len(subeler)
    en_iyi = {}                                    # (maske, son) -> (maliyet, önceki)
    for k, s in enumerate(subeler):
        en_iyi[(1 << k, k)] = (c[depo, s], None)
    for boy in range(2, n + 1):
        for kume in itertools.combinations(range(n), boy):
            maske = sum(1 << k for k in kume)
            for son in kume:
                onceki_maske = maske & ~(1 << son)
                en_iyi[(maske, son)] = min(
                    (en_iyi[(onceki_maske, o)][0] + c[subeler[o], subeler[son]], o)
                    for o in kume if o != son)
    tam = (1 << n) - 1
    maliyet, son = min((en_iyi[(tam, k)][0] + c[subeler[k], depo], k) for k in range(n))
    sira, maske = [], tam                          # turu geri izle
    while son is not None:
        sira.append(subeler[son])
        maske, son = maske & ~(1 << son), en_iyi[(maske, son)][1]
    return maliyet, [depo] + sira[::-1]


def kaba_kuvvet(c, depo, subeler):
    return min(tur_maliyeti(c, [depo, *p]) for p in itertools.permutations(subeler))


def main():
    rnd = random.Random(TOHUM)
    hata = 0
    with psycopg.connect(BAGLANTI) as b:
        c = {(k, h): m for k, h, m in b.execute("SELECT kaynak, hedef, maliyet FROM tedarik.matris")}
        depolar = b.execute("SELECT depo_tur, nokta_id FROM tedarik.tsp_nokta WHERE tur = 'depo'").fetchall()
        subeler = [r[0] for r in b.execute("SELECT nokta_id FROM tedarik.tsp_nokta WHERE tur = 'sube'")]

        # 1. Held-Karp = kaba kuvvet mi?
        for depo_tur, depo in depolar:
            alt = rnd.sample(subeler, KABA_KUVVET_BOYU)
            hk, hk_tur = held_karp(c, depo, alt)
            kk = kaba_kuvvet(c, depo, alt)
            uyar = abs(hk - kk) < 1e-6 and abs(tur_maliyeti(c, hk_tur) - hk) < 1e-6
            hata += not uyar
            print(f"Held-Karp kontrolü ({depo_tur}, {KABA_KUVVET_BOYU} şube): "
                  f"Held-Karp {hk:.1f}  kaba kuvvet {kk:.1f}  {'aynı' if uyar else 'FARKLI'}")

        # 2. SQL yöntemleri ile en iyi tur
        print(f"\n{DENEME} rastgele alt küme × {ALT_KUME_BOYU} şube; en iyiden fark (%)")
        for depo_tur, depo in depolar:
            fark = {}
            for _ in range(DENEME):
                alt = sorted(rnd.sample(subeler, ALT_KUME_BOYU))
                en_iyi, _tur = held_karp(c, depo, alt)
                for yontem, maliyet in b.execute(
                        "SELECT yontem, maliyet FROM tedarik.tsp_coz(%s, %s)", (depo_tur, alt)):
                    if maliyet < en_iyi - 1e-6:            # en iyiden iyi olamaz
                        hata += 1
                        print("HATA: en iyiden kısa tur", depo_tur, yontem, maliyet, en_iyi)
                    fark.setdefault(yontem, []).append(100 * (maliyet - en_iyi) / en_iyi)
            print(f"  {depo_tur}:")
            for yontem, f in sorted(fark.items(), key=lambda x: sum(x[1])):
                print(f"    {yontem:22s} ortalama {sum(f) / len(f):6.1f}   en kötü {max(f):6.1f}   "
                      f"en iyiyi bulduğu {sum(x < 1e-6 for x in f)}/{len(f)}")
    print("\nSONUÇ:", "tutarlı" if hata == 0 else f"{hata} hata")
    sys.exit(1 if hata else 0)


if __name__ == "__main__":
    main()
