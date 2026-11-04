import sys
EKLENTI, CIKTI = sys.argv[1], sys.argv[2]
sys.path.insert(0, EKLENTI)
from qgis.core import QgsApplication, QgsProject, QgsPointXY, QgsCoordinateReferenceSystem, QgsSettings
import traceback; sys.excepthook = lambda t, v, tb: traceback.print_exception(t, v, tb)
app = QgsApplication([], True); app.initQgis()
print("ayar dosyası:", QgsSettings().fileName())
from qgis.gui import QgsMapCanvas, QgsMessageBar
from qgis.PyQt.QtWidgets import QMainWindow

class SahteIface:
    def __init__(self):
        self.pencere = QMainWindow(); self.tuval = QgsMapCanvas(); self.cubuk = QgsMessageBar(); self.mesajlar = []
    def mapCanvas(self): return self.tuval
    def messageBar(self): return self.cubuk
    def mainWindow(self): return self.pencere
    def addDockWidget(self, alan, w): self.pencere.addDockWidget(alan, w)
    def removeDockWidget(self, w): self.pencere.removeDockWidget(w)
    def showAttributeTable(self, k): self.mesajlar.append("öznitelik tablosu: " + k.name())
    def addToolBarIcon(self, a): pass
    def removeToolBarIcon(self, a): pass
    def addPluginToMenu(self, m, a): pass
    def removePluginMenu(self, m, a): pass

iface = SahteIface()
import akilli_market
eklenti = akilli_market.classFactory(iface); eklenti.initGui()
eklenti.eylem.setChecked(True)
panel = eklenti.panel
panel._mesaj = lambda m, seviye=None: iface.mesajlar.append(m)
print("bağlantılar (önce):", panel.baglanti_secimi.count(), "oluştur düğmesi görünür:", not panel.olustur_dugmesi.isHidden())
panel._varsayilan_baglanti()
print("bağlantı:", panel.baglanti_secimi.currentText(), "|", panel.baglanti_bilgi.text())
assert panel.baglanti_bilgi.text().startswith("Bağlandı")
print("oluştur düğmesi görünür (sonra):", not panel.olustur_dugmesi.isHidden())
print("konum parametre satırı:", panel.konum_parametre.rowCount(), "tedarik:", panel.tedarik_parametre.rowCount())
assert panel.konum_parametre.rowCount() > 0 and panel.tedarik_parametre.rowCount() > 0
print("konum özeti:", panel.konum_ozet.text()[:200])

panel._konum_katmanlari()
for k in QgsProject.instance().mapLayers().values(): print("  katman:", k.name(), k.isValid(), getattr(k, "featureCount", lambda: "raster")())
print("altlık katmanı:", len(QgsProject.instance().mapLayersByName("OpenStreetMap")))
assert len(QgsProject.instance().mapLayersByName("OpenStreetMap")) == 1
print("depolar:", [panel.depo_secimi.itemText(i) for i in range(panel.depo_secimi.count())])
print("tsp tablosu satırı:", panel.tsp_tablosu.rowCount(), [panel.tsp_tablosu.item(r,0).text()+"="+panel.tsp_tablosu.item(r,1).text() for r in range(panel.tsp_tablosu.rowCount())])
assert panel.tsp_tablosu.rowCount() > 0
panel._tur_yukle()
print("tur katmanları:", [(k.name(), k.featureCount()) for k in QgsProject.instance().mapLayers().values() if k.name().startswith("TSP")])

from akilli_market.vt import VeriTabani
vt = VeriTabani("akilli_market")
lon, lat = vt.sorgu("SELECT ST_X(g), ST_Y(g) FROM (SELECT ST_Transform(ST_Centroid(geom_m),4326) g FROM konum.erisim_parca ORDER BY nufus DESC LIMIT 1) x")[0]
iface.tuval.setDestinationCrs(QgsCoordinateReferenceSystem("EPSG:4326"))
panel.adet_secimi.setValue(2)
panel._musteri_noktasi(QgsPointXY(lon, lat), None)
print("müşteri satırı:", panel.musteri_tablosu.rowCount(), [[panel.musteri_tablosu.item(r,c).text() for c in range(6)] for r in range(panel.musteri_tablosu.rowCount())])
assert panel.musteri_tablosu.rowCount() > 0
panel.musteri_tablosu.selectRow(2)
print("adım:", panel.adim_tablosu.rowCount(), [panel.adim_tablosu.item(r,1).text() for r in range(panel.adim_tablosu.rowCount())])
print("müşteri katmanları:", [(k.name(), k.featureCount()) for k in QgsProject.instance().mapLayers().values() if k.name() in ("Müşteri","Rotalar","Bulunan marketler")])
assert all(any(k.name() == ad for k in QgsProject.instance().mapLayers().values()) for ad in ("Müşteri", "Rotalar", "Bulunan marketler"))

panel._musteri_noktasi(QgsPointXY(0, 0), None)
print("mesajlar:", [m[:90] for m in iface.mesajlar])

print("yordam yok mu:", repr(vt.tek("SELECT to_regprocedure('konum.hesapla()') IS NULL")),
      repr(vt.tek("SELECT to_regprocedure('yok.hesapla()') IS NULL")))
panel._calistir("Olmayan", ("yok.hesapla", "betik.sh"), "Deneme", lambda: None)
print("olmayan yordam mesajı:", iface.mesajlar[-1])

from akilli_market.gorev import SqlGorevi
sonuc = {}
g = SqlGorevi("test", "akilli_market", [f"CALL {akilli_market.panel.TEDARIK_YORDAMI[0]}()"], lambda b, h: sonuc.update(b=b, h=h))
ok = g.run(); g.finished(ok); print("görev:", sonuc)
assert ok is True and sonuc.get("b") is True
g2 = SqlGorevi("test", "akilli_market", ["CALL yok.hesapla()"], lambda b, h: sonuc.update(b=b, h=h))
try:
    ok = g2.run()
except Exception as e:
    ok = False; g2.hata = str(e)
g2.finished(ok); print("görev (olmayan yordam):", sonuc)
assert ok is False

panel.setMinimumWidth(556)
panel.resize(556, 533)
sek = panel.widget()
for i in range(sek.count()):
    sek.setCurrentIndex(i); app.processEvents()
    panel.grab().save(f"{CIKTI}/panel_{i}.png")
eklenti.unload()
print("unload tamam")
app.exitQgis()
