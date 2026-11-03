from qgis.core import (
    Qgis,
    QgsCoordinateReferenceSystem,
    QgsCoordinateTransform,
    QgsFeature,
    QgsGeometry,
    QgsProject,
    QgsRasterLayer,
    QgsSettings,
    QgsApplication,
    QgsVectorLayer,
)
from qgis.gui import QgsMapToolEmitPoint
from qgis.PyQt.QtCore import Qt
from qgis.PyQt.QtWidgets import (
    QAbstractItemView,
    QComboBox,
    QDockWidget,
    QFormLayout,
    QHBoxLayout,
    QHeaderView,
    QLabel,
    QPushButton,
    QSpinBox,
    QTableWidget,
    QTableWidgetItem,
    QTabWidget,
    QVBoxLayout,
    QWidget,
)

from . import stil
from .gorev import SqlGorevi
from .vt import VeriTabani, baglanti_kaydet, hata_metni, kayitli_baglantilar, metin

AYAR = "akilli_market/"
GRUP = "Akıllı Market"
VARSAYILAN_BAGLANTI = "akilli_market"
ALTLIK = "OpenStreetMap"

KONUM_YORDAMI = ("konum.hesapla", "scripts/08_konum.sh")
TEDARIK_YORDAMI = ("tedarik.hesapla", "scripts/09_tedarik.sh")

KONUM_KATMANLARI = [
    ("public", "market", "geom", "id", "Marketler", "tur <> 'haric'", stil.market, True),
    ("konum", "ihtiyac_oneri", "geom", "oneri_id", "Önerilen yeni marketler", "", stil.ihtiyac_oneri, True),
    ("konum", "kapatma_aday", "geom", "market_id", "Kapatma adayları", "", stil.kapatma, True),
    ("konum", "genisletme_aday", "geom", "market_id", "Genişletme adayları", "", stil.genisletme, True),
    ("konum", "ihtiyac_bolge", "geom", "bolge_id", "Market ihtiyacı olan bölgeler", "gereken_market > 0",
     stil.ihtiyac_bolge, False),
    ("konum", "hizmet_alani", "geom", "market_id", "Hizmet alanları (Voronoi, market başına nüfus)", "",
     stil.hizmet_alani, True),
    ("konum", "erisim_parca", "geom", "parca_id", "Erişim (ızgara)", "nufus > 0", stil.erisim, False),
]

YONTEM_ADI = {
    "rastgele_ortalama": "Rastgele sıra (ortalama)",
    "rastgele_en_iyi": "Rastgele sıra (en iyisi)",
    "en_yakin_komsu": "En yakın komşu",
    "pgr_tsp": "pgr_TSP",
    "pgr_tsp_iyilestirme": "pgr_TSP + 2-opt (önerilen)",
}

def _tablo(basliklar):
    t = QTableWidget(0, len(basliklar))
    t.setHorizontalHeaderLabels(basliklar)
    t.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
    t.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
    t.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.ResizeToContents)
    t.horizontalHeader().setStretchLastSection(True)
    t.verticalHeader().setVisible(False)
    return t

def _doldur(tablo, satirlar):
    tablo.setRowCount(0)
    for satir in satirlar:
        i = tablo.rowCount()
        tablo.insertRow(i)
        for j, deger in enumerate(satir):
            tablo.setItem(i, j, QTableWidgetItem("" if deger is None else str(deger)))

class ParametreTablosu(QTableWidget):

    def __init__(self, onekler):
        super().__init__(0, 3)
        self.onekler = onekler
        self.setHorizontalHeaderLabels(["Parametre", "Değer", "Açıklama"])
        self.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.ResizeToContents)
        self.horizontalHeader().setStretchLastSection(True)
        self.verticalHeader().setVisible(False)
        self.ilk = {}

    def yukle(self, vt):
        kosul = " OR ".join(f"anahtar LIKE {metin(o + '%')}" for o in self.onekler)
        satirlar = vt.sorgu(f"SELECT anahtar, deger, aciklama FROM public.parametre WHERE {kosul} ORDER BY anahtar")
        self.setRowCount(0)
        self.ilk = {}
        for anahtar, deger, aciklama in satirlar:
            i = self.rowCount()
            self.insertRow(i)
            for j, d in enumerate((anahtar, deger, aciklama)):
                oge = QTableWidgetItem("" if d is None else str(d))
                if j != 1:
                    oge.setFlags(oge.flags() & ~Qt.ItemFlag.ItemIsEditable)
                oge.setToolTip(aciklama or "")
                self.setItem(i, j, oge)
            self.ilk[anahtar] = deger

    def kaydet(self, vt):
        degisen = {}
        for i in range(self.rowCount()):
            anahtar, deger = self.item(i, 0).text(), self.item(i, 1).text().strip()
            if deger != self.ilk.get(anahtar):
                degisen[anahtar] = deger
        if degisen:
            vt.sorgu("; ".join(f"UPDATE public.parametre SET deger = {metin(d)} WHERE anahtar = {metin(a)}"
                               for a, d in degisen.items()))
            self.ilk.update(degisen)
        return list(degisen)

class AkilliMarketPanel(QDockWidget):
    def __init__(self, iface):
        super().__init__("Akıllı Market")
        self.iface = iface
        self.ayar = QgsSettings()
        self.gorev = None
        self.nokta_araci = QgsMapToolEmitPoint(iface.mapCanvas())
        self.nokta_araci.canvasClicked.connect(self._musteri_noktasi)
        self.son_nokta = None

        sekmeler = QTabWidget()
        sekmeler.addTab(self._baglanti_sekmesi(), "Bağlantı")
        sekmeler.addTab(self._konum_sekmesi(), "Konum")
        sekmeler.addTab(self._tedarik_sekmesi(), "Tedarik")
        sekmeler.addTab(self._musteri_sekmesi(), "Müşteri")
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

    def _grup(self, ad):
        kok = QgsProject.instance().layerTreeRoot()
        ana = kok.findGroup(GRUP) or kok.insertGroup(0, GRUP)
        return ana.findGroup(ad) or ana.addGroup(ad)

    def _grubu_bosalt(self, ad):
        grup = self._grup(ad)
        for dugum in grup.findLayers():
            QgsProject.instance().removeMapLayer(dugum.layerId())
        grup.removeAllChildren()
        return grup

    def _katmanlari_ekle(self, grup_adi, katmanlar):
        self._altlik_ekle()
        grup = self._grubu_bosalt(grup_adi)
        eklenen = []
        for katman, gorunur in katmanlar:
            if not katman.isValid():
                self._mesaj(f"Katman açılamadı: {katman.name()} (modül çalıştırıldı mı?)", Qgis.MessageLevel.Warning)
                continue
            QgsProject.instance().addMapLayer(katman, False)
            grup.addLayer(katman).setItemVisibilityChecked(gorunur)
            eklenen.append(katman)
        return eklenen

    def _yaklas(self, katman):
        if katman is None or katman.extent().isEmpty():
            return
        tuval = self.iface.mapCanvas()
        donusum = QgsCoordinateTransform(katman.crs(), tuval.mapSettings().destinationCrs(), QgsProject.instance())
        tuval.setExtent(donusum.transformBoundingBox(katman.extent()))
        tuval.refresh()

    def _calistir(self, aciklama, yordam, grup_adi, bitince):
        if self.gorev is not None:
            self._mesaj("Önceki hesap sürüyor", Qgis.MessageLevel.Warning)
            return
        ad_, betik = yordam
        try:
            vt = self.vt()
            if vt.tek(f"SELECT to_regprocedure({metin(ad_ + '()')}) IS NULL"):
                self._hata(f"Veri tabanında {ad_}() yok: önce {betik} çalıştırılmalı")
                return
        except Exception as e:
            self._hata(e)
            return
        self._grubu_bosalt(grup_adi)

        def bitti(basarili, hata):
            self.gorev = None
            if basarili:
                self._mesaj(f"{aciklama}: tamam", Qgis.MessageLevel.Success)
                bitince()
            else:
                self._hata(f"{aciklama}: {hata}")

        self.gorev = SqlGorevi(aciklama, vt.ad, [f"CALL {ad_}()"], bitti)
        QgsApplication.taskManager().addTask(self.gorev)
        self._mesaj(f"{aciklama} başladı (görev çubuğunda ilerleme)")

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
            self.konum_parametre.yukle(vt)
            self.tedarik_parametre.yukle(vt)
            self._konum_ozeti()
            self._depolari_doldur()
        except Exception as e:
            self.baglanti_bilgi.setText(f"Bağlantı kurulamadı ya da veri yüklenmemiş: {hata_metni(e)}")

    def _varsayilan_baglanti(self):
        try:
            baglanti_kaydet(VARSAYILAN_BAGLANTI, "localhost", 5432, "akilli_market", "akilli", "akilli")
            self._baglantilari_doldur()
            self.baglanti_secimi.setCurrentText(VARSAYILAN_BAGLANTI)
        except Exception as e:
            self._hata(e)

    def _altlik_ekle(self):
        if QgsProject.instance().mapLayersByName(ALTLIK):
            return
        url = "type=xyz&url=https://tile.openstreetmap.org/{z}/{x}/{y}.png&zmax=19&zmin=0"
        katman = QgsRasterLayer(url, ALTLIK, "wms")
        if katman.isValid():
            QgsProject.instance().addMapLayer(katman, False)
            QgsProject.instance().layerTreeRoot().addLayer(katman)
        else:
            self._hata("Altlık harita açılamadı")

    def _konum_sekmesi(self):
        w = QWidget()
        d = QVBoxLayout(w)
        d.addWidget(QLabel("Eşik değerlerini değiştirip Hesapla'ya basın."))
        self.konum_parametre = ParametreTablosu(["konum_"])
        d.addWidget(self.konum_parametre, 1)
        dugmeler = QHBoxLayout()
        for yazi, islev in (("Hesapla", self._konum_calistir),
                            ("Sonuçları haritaya ekle", self._konum_katmanlari)):
            b = QPushButton(yazi)
            b.clicked.connect(islev)
            dugmeler.addWidget(b)
        d.addLayout(dugmeler)
        tablo = QPushButton("Market başına nüfus tablosu")
        tablo.clicked.connect(self._nufus_tablosu)
        d.addWidget(tablo)
        self.konum_ozet = QLabel()
        self.konum_ozet.setWordWrap(True)
        d.addWidget(self.konum_ozet)
        return w

    def _konum_kaydet(self):
        try:
            degisen = self.konum_parametre.kaydet(self.vt())
            if degisen:
                self._mesaj(f"Kaydedildi: {', '.join(degisen)}")
            return True
        except Exception as e:
            self._hata(e)
            return False

    def _konum_calistir(self):
        if not self._konum_kaydet():
            return
        self._calistir("Konum modülü", KONUM_YORDAMI, "Konum",
                       lambda: (self._konum_katmanlari(), self._konum_ozeti()))

    def _konum_katmanlari(self):
        try:
            vt = self.vt()
            katmanlar = []
            for sema, tablo, geom, anahtar, ad, filtre, stil_islevi, gorunur in KONUM_KATMANLARI:
                k = vt.tablo_katmani(sema, tablo, geom, anahtar, ad, filtre)
                if k.isValid():
                    stil_islevi(k)
                katmanlar.append((k, gorunur))
            eklenen = self._katmanlari_ekle("Konum", katmanlar)
            self._yaklas(next((k for k in eklenen if k.name().startswith("Hizmet")), None))
            self._konum_ozeti()
        except Exception as e:
            self._hata(e)

    def _nufus_tablosu(self):
        katman = next((k for k in QgsProject.instance().mapLayersByName(KONUM_KATMANLARI[5][4])), None)
        if katman is None:
            self._konum_katmanlari()
            katman = next(iter(QgsProject.instance().mapLayersByName(KONUM_KATMANLARI[5][4])), None)
        if katman is not None:
            self.iface.showAttributeTable(katman)

    def _konum_ozeti(self):
        try:
            s = self.vt().sorgu("""
                SELECT (SELECT count(*) FROM konum.hizmet_alani WHERE bolge_ici),
                       (SELECT round(percentile_cont(0.5) WITHIN GROUP (ORDER BY nufus))::int FROM konum.hizmet_alani WHERE bolge_ici),
                       (SELECT count(*) FROM konum.hizmet_alani WHERE bolge_ici AND yuk = 'asiri'),
                       (SELECT count(*) FROM konum.hizmet_alani WHERE bolge_ici AND yuk = 'dusuk'),
                       (SELECT count(*) FROM konum.kapatma_aday WHERE kapat_oneri),
                       (SELECT count(*) FROM konum.genisletme_aday),
                       (SELECT count(*) FROM konum.genisletme_aday WHERE NOT super_erisimde),
                       (SELECT round((100 * sum(nufus) FILTER (WHERE mini_erisim) / sum(nufus))::numeric, 1) FROM konum.erisim_parca),
                       (SELECT round((100 * sum(nufus) FILTER (WHERE super_erisim) / sum(nufus))::numeric, 1) FROM konum.erisim_parca),
                       (SELECT count(*) FILTER (WHERE gereken_market > 0) FROM konum.ihtiyac_bolge),
                       (SELECT coalesce(sum(gereken_market), 0) FROM konum.ihtiyac_bolge WHERE tur = 'super'),
                       (SELECT coalesce(sum(gereken_market), 0) FROM konum.ihtiyac_bolge WHERE tur = 'mini')""")[0]
            self.konum_ozet.setText(
                f"<b>Bölge içi {s[0]} market</b>, market başına nüfus medyanı {s[1]}<br>"
                f"Aşırı yüklü {s[2]}, düşük yüklü {s[3]}<br>"
                f"Kapatma önerisi {s[4]}; genişletme adayı {s[5]} (yürüme mesafesinde süper olmayan {s[6]})<br>"
                f"Erişim: nüfusun %{s[7]}'i markete, %{s[8]}'i süper markete eşik içinde<br>"
                f"İhtiyaç bölgesi {s[9]}: {s[10]} süper, {s[11]} mini market önerisi")
        except Exception:
            self.konum_ozet.setText("Konum sonuçları yok: modülü çalıştırın.")

    def _tedarik_sekmesi(self):
        w = QWidget()
        d = QVBoxLayout(w)
        d.addWidget(QLabel("TSP parametreleri. Marka değişirse ideal depo da yeniden hesaplanır."))
        self.tedarik_parametre = ParametreTablosu(["tsp_"])
        d.addWidget(self.tedarik_parametre, 1)
        satir = QHBoxLayout()
        satir.addWidget(QLabel("Depo:"))
        self.depo_secimi = QComboBox()
        self.depo_secimi.currentIndexChanged.connect(self._depo_degisti)
        satir.addWidget(self.depo_secimi, 1)
        d.addLayout(satir)
        dugmeler = QHBoxLayout()
        for yazi, islev in (("Hesapla", self._tedarik_calistir), ("Turu haritaya ekle", self._tur_yukle)):
            b = QPushButton(yazi)
            b.clicked.connect(islev)
            dugmeler.addWidget(b)
        d.addLayout(dugmeler)
        self.tsp_tablosu = _tablo(["Yöntem", "Süre (dk)", "Mesafe (km)", "Rastgeleye göre iyileşme (%)"])
        d.addWidget(self.tsp_tablosu, 1)
        return w

    def _depolari_doldur(self):
        try:
            vt = self.vt()
            satirlar = vt.sorgu("SELECT tur, ad FROM tedarik.depo ORDER BY id")
            secili = vt.tek("SELECT public.parametre_metin('depo_secim')")
        except Exception:
            return
        self.depo_secimi.blockSignals(True)
        self.depo_secimi.clear()
        for tur, ad in satirlar:
            self.depo_secimi.addItem(ad, tur)
        i = self.depo_secimi.findData(secili)
        self.depo_secimi.setCurrentIndex(max(i, 0))
        self.depo_secimi.blockSignals(False)
        self._tsp_tablosu()

    def _depo_degisti(self):
        tur = self.depo_secimi.currentData()
        if not tur:
            return
        try:
            self.vt().sorgu(f"UPDATE public.parametre SET deger = {metin(tur)} WHERE anahtar = 'depo_secim'")
        except Exception as e:
            self._hata(e)
        self._tsp_tablosu()
        if QgsProject.instance().mapLayersByName("TSP turu"):
            self._tur_yukle()

    def _tsp_tablosu(self):
        tur = self.depo_secimi.currentData()
        try:
            satirlar = self.vt().sorgu(f"""
                SELECT yontem, round((sure_s / 60)::numeric, 1), round((mesafe_m / 1000)::numeric, 2),
                       round(iyilesme_yuzde::numeric, 1)
                FROM tedarik.tsp_sonuc WHERE depo_tur = {metin(tur)} ORDER BY maliyet DESC""")
        except Exception:
            satirlar = []
        _doldur(self.tsp_tablosu, [(YONTEM_ADI.get(r[0], r[0]), *r[1:]) for r in satirlar])

    def _tedarik_calistir(self):
        try:
            degisen = self.tedarik_parametre.kaydet(self.vt())
            if degisen:
                self._mesaj(f"Kaydedildi: {', '.join(degisen)}")
        except Exception as e:
            self._hata(e)
            return
        self._calistir("Tedarik modülü (TSP)", TEDARIK_YORDAMI, "Tedarik",
                       lambda: (self._depolari_doldur(), self._tur_yukle()))

    def _tur_yukle(self):
        tur = self.depo_secimi.currentData()
        if not tur:
            self._mesaj("Depo yok: tedarik modülünü çalıştırın", Qgis.MessageLevel.Warning)
            return
        try:
            vt = self.vt()
            filtre = f"depo_tur = {metin(tur)}"
            durak = vt.tablo_katmani("tedarik", "tsp_durak", "geom", "sira", "TSP durakları", filtre)
            rota = vt.tablo_katmani("tedarik", "tsp_rota", "geom", "sira", "TSP turu", filtre)
            if durak.isValid():
                stil.tsp_durak(durak)
            if rota.isValid():
                stil.tsp_rota(rota)
            eklenen = self._katmanlari_ekle("Tedarik", [(durak, True), (rota, True)])
            self._yaklas(next((k for k in eklenen if k.name() == "TSP turu"), None))
        except Exception as e:
            self._hata(e)

    def _musteri_sekmesi(self):
        w = QWidget()
        d = QVBoxLayout(w)
        form = QFormLayout()
        self.kip_secimi = QComboBox()
        for yazi, deger in (("Yaya ve araç", None), ("Yaya", "yaya"), ("Araç", "arac")):
            self.kip_secimi.addItem(yazi, deger)
        self.tur_secimi = QComboBox()
        for yazi, deger in (("Mini (süper de karşılar)", "mini"), ("Süper", "super")):
            self.tur_secimi.addItem(yazi, deger)
        self.adet_secimi = QSpinBox()
        self.adet_secimi.setRange(1, 10)
        form.addRow("Ulaşım:", self.kip_secimi)
        form.addRow("Market türü:", self.tur_secimi)
        form.addRow("Kaç market:", self.adet_secimi)
        d.addLayout(form)
        self.nokta_dugmesi = QPushButton("Haritadan nokta seç")
        self.nokta_dugmesi.setCheckable(True)
        self.nokta_dugmesi.toggled.connect(self._nokta_araci_ac)
        d.addWidget(self.nokta_dugmesi)
        self.musteri_tablosu = _tablo(["Ulaşım", "Sıra", "Market", "Tür", "Mesafe (m)", "Süre (dk)"])
        self.musteri_tablosu.itemSelectionChanged.connect(self._adimlari_goster)
        d.addWidget(self.musteri_tablosu, 1)
        d.addWidget(QLabel("Rota adımları (seçili satır):"))
        self.adim_tablosu = _tablo(["Adım", "Yol", "Mesafe (m)", "Süre (sn)"])
        d.addWidget(self.adim_tablosu, 1)
        self.musteri_sonuc = []
        return w

    def _nokta_araci_ac(self, acik):
        tuval = self.iface.mapCanvas()
        if acik:
            tuval.setMapTool(self.nokta_araci)
        elif tuval.mapTool() is self.nokta_araci:
            tuval.unsetMapTool(self.nokta_araci)

    def _musteri_noktasi(self, nokta, _dugme):
        tuval = self.iface.mapCanvas()
        donusum = QgsCoordinateTransform(tuval.mapSettings().destinationCrs(),
                                         QgsCoordinateReferenceSystem("EPSG:4326"), QgsProject.instance())
        p = donusum.transform(nokta)
        self.son_nokta = (p.x(), p.y())
        kipler = [self.kip_secimi.currentData()] if self.kip_secimi.currentData() else ["yaya", "arac"]
        tur = self.tur_secimi.currentData()
        try:
            vt = self.vt()
            self.musteri_sonuc = []
            for kip in kipler:
                for r in vt.sorgu(f"""
                        SELECT sira, market_id, coalesce(ad, '(isimsiz)'), market_tur, mesafe_m, sure_s,
                               ST_AsText(market_geom), ST_AsText(rota_geom)
                        FROM musteri.en_yakin_market({p.x()!r}, {p.y()!r}, {metin(kip)}, {metin(tur)},
                                                     {self.adet_secimi.value()})"""):
                    self.musteri_sonuc.append((kip, *r))
        except Exception as e:
            self._hata(e)
            return
        _doldur(self.musteri_tablosu, [("yaya" if r[0] == "yaya" else "araç", r[1], r[3], r[4],
                                        round(r[5]), round(r[6] / 60, 1)) for r in self.musteri_sonuc])
        self._musteri_katmanlari(p)

    def _musteri_katmanlari(self, p):
        nokta = QgsVectorLayer("Point?crs=EPSG:4326", "Müşteri", "memory")
        rota = QgsVectorLayer("LineString?crs=EPSG:4326&field=kip:string&field=sira:integer&field=market:string"
                              "&field=mesafe_m:double&field=sure_dk:double", "Rotalar", "memory")
        market = QgsVectorLayer("Point?crs=EPSG:4326&field=kip:string&field=sira:integer&field=market:string"
                                "&field=tur:string", "Bulunan marketler", "memory")
        f = QgsFeature()
        f.setGeometry(QgsGeometry.fromPointXY(p))
        nokta.dataProvider().addFeatures([f])
        for kip, sira, _mid, ad, tur, m, sn, market_wkt, rota_wkt in self.musteri_sonuc:
            fr = QgsFeature(rota.fields())
            fr.setAttributes([kip, sira, ad, m, sn / 60])
            fr.setGeometry(QgsGeometry.fromWkt(rota_wkt))
            rota.dataProvider().addFeatures([fr])
            fm = QgsFeature(market.fields())
            fm.setAttributes([kip, sira, ad, tur])
            fm.setGeometry(QgsGeometry.fromWkt(market_wkt))
            market.dataProvider().addFeatures([fm])
        for k in (nokta, rota, market):
            k.updateExtents()
        stil.musteri_nokta(nokta)
        stil.musteri_rota(rota)
        stil.market(market)
        stil.etiket(market, "\"market\"")
        self._katmanlari_ekle("Müşteri", [(nokta, True), (market, True), (rota, True)])

    def _adimlari_goster(self):
        satirlar = self.musteri_tablosu.selectionModel().selectedRows()
        if not satirlar or self.son_nokta is None:
            return
        kip, _sira, market_id = self.musteri_sonuc[satirlar[0].row()][:3]
        lon, lat = self.son_nokta
        try:
            adimlar = self.vt().sorgu(f"""
                SELECT adim, yol_adi, round(mesafe_m)::int, round(sure_s)::int
                FROM musteri.rota_adim({lon!r}, {lat!r}, {market_id}, {metin(kip)})""")
        except Exception as e:
            self._hata(e)
            return
        _doldur(self.adim_tablosu, adimlar)

    def kapat(self):
        self._nokta_araci_ac(False)
