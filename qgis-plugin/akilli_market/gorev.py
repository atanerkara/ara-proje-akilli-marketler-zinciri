from qgis.core import QgsTask

from .vt import VeriTabani, hata_metni

class SqlGorevi(QgsTask):

    def __init__(self, aciklama, baglanti_adi, komutlar, bitince):
        super().__init__(aciklama, QgsTask.Flag.CanCancel)
        self.baglanti_adi = baglanti_adi
        self.komutlar = komutlar
        self.bitince = bitince
        self.hata = ""

    # asıl iş burada, arka plan thread'inde
    def run(self):
        vt = VeriTabani(self.baglanti_adi)
        for i, komut in enumerate(self.komutlar):
            if self.isCanceled():
                self.hata = "iptal edildi"
                return False
            self.setProgress(100 * i / len(self.komutlar))
            try:
                vt.sorgu(komut)
            except Exception as e:
                self.hata = f"{komut}: {hata_metni(e)}"
                return False
        return True

    def finished(self, sonuc):
        self.bitince(sonuc, "" if sonuc else self.hata)
