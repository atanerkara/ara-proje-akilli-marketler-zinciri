from qgis.core import Qgis, QgsSettings
from qgis.PyQt.QtWidgets import (
    QComboBox,
    QDockWidget,
    QFormLayout,
    QLabel,
    QPushButton,
    QTabWidget,
    QVBoxLayout,
    QWidget,
)

from .vt import VeriTabani, baglanti_kaydet, hata_metni, kayitli_baglantilar

AYAR = "akilli_market/"
VARSAYILAN_BAGLANTI = "akilli_market"


class AkilliMarketPanel(QDockWidget):
    def __init__(self, iface):
        super().__init__("Akıllı Market")
        self.iface = iface
        self.ayar = QgsSettings()

        sekmeler = QTabWidget()
        sekmeler.addTab(self._baglanti_sekmesi(), "Bağlantı")
        self.setWidget(sekmeler)
        self._baglantilari_doldur()

        self.visibilityChanged.connect(lambda gorunur: gorunur and self._baglanti_listesi_degisti())

    def _mesaj(self, metin_, seviye=Qgis.MessageLevel.Info):
        self.iface.messageBar().pushMessage("Akıllı Market", metin_, level=seviye, duration=6)

    def _hata(self, e):
        self._mesaj(hata_metni(e), Qgis.MessageLevel.Critical)

    def vt(self):
        ad = self.baglanti_secimi.currentText()
        if not ad:
            raise ValueError("Önce Bağlantı sekmesinden bir PostGIS bağlantısı seçin")
        return VeriTabani(ad)

    def _baglanti_sekmesi(self):
        w = QWidget()
        d = QVBoxLayout(w)
        form = QFormLayout()
        self.baglanti_secimi = QComboBox()
        self.baglanti_secimi.currentTextChanged.connect(self._baglanti_degisti)
        form.addRow("PostGIS bağlantısı:", self.baglanti_secimi)
        d.addLayout(form)

        self.olustur_dugmesi = QPushButton("Bağlantı oluştur")
        self.olustur_dugmesi.setToolTip("Yerel geliştirme veri tabanı (localhost:5432/akilli_market, compose.yaml)")
        self.olustur_dugmesi.clicked.connect(self._varsayilan_baglanti)
        d.addWidget(self.olustur_dugmesi)
        self.baglanti_bilgi = QLabel()
        self.baglanti_bilgi.setWordWrap(True)
        d.addWidget(self.baglanti_bilgi)
        d.addStretch(1)
        return w

    def _baglantilari_doldur(self):
        onceki = self.ayar.value(AYAR + "baglanti", "")
        baglantilar = kayitli_baglantilar()
        self.baglanti_secimi.blockSignals(True)
        self.baglanti_secimi.clear()
        self.baglanti_secimi.addItems(baglantilar)
        self.baglanti_secimi.blockSignals(False)
        self.olustur_dugmesi.setVisible(VARSAYILAN_BAGLANTI not in baglantilar)
        if onceki in baglantilar:
            self.baglanti_secimi.setCurrentText(onceki)
        self._baglanti_degisti(self.baglanti_secimi.currentText())

    def _baglanti_listesi_degisti(self):
        mevcut = [self.baglanti_secimi.itemText(i) for i in range(self.baglanti_secimi.count())]
        if mevcut != kayitli_baglantilar():
            self._baglantilari_doldur()

    def _baglanti_degisti(self, ad):
        if not ad:
            self.baglanti_bilgi.setText("QGIS'te kayıtlı PostGIS bağlantısı yok. Aşağıdaki düğmeyle oluşturun "
                                        "ya da Katman menüsünden Veri Kaynağı Yöneticisi'ni açıp PostgreSQL bağlantısı ekleyin.")
            return
        self.ayar.setValue(AYAR + "baglanti", ad)
        try:
            vt = self.vt()
            bolge = vt.tek("SELECT public.parametre_metin('bolge_adi')")
            surum = vt.tek("SELECT 'PostGIS ' || postgis_lib_version() || ', pgRouting ' || pgr_version()")
            self.baglanti_bilgi.setText(f"Bağlandı. Aktif bölge: <b>{bolge}</b><br>{surum}")
        except Exception as e:
            self.baglanti_bilgi.setText(f"Bağlantı kurulamadı ya da veri yüklenmemiş: {hata_metni(e)}")

    def _varsayilan_baglanti(self):
        try:
            baglanti_kaydet(VARSAYILAN_BAGLANTI, "localhost", 5432, "akilli_market", "akilli", "akilli")
            self._baglantilari_doldur()
            self.baglanti_secimi.setCurrentText(VARSAYILAN_BAGLANTI)
        except Exception as e:
            self._hata(e)

    def kapat(self):
        pass
