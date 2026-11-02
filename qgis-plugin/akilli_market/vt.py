from qgis.core import QgsDataSourceUri, QgsProviderRegistry, QgsVectorLayer

def _postgres():
    return QgsProviderRegistry.instance().providerMetadata("postgres")

def metin(deger):
    if deger is None:
        return "NULL"
    return "'" + str(deger).replace("'", "''") + "'"

def hata_metni(e):
    metin_ = str(e)
    if "ERROR:" in metin_:
        metin_ = metin_.split("ERROR:", 1)[1]
        metin_ = metin_.split("CONTEXT:", 1)[0].split("LINE ", 1)[0]
        metin_ = metin_.strip().rstrip("]").strip()
    return metin_

def kayitli_baglantilar():
    return sorted(_postgres().connections().keys())

def baglanti_kaydet(ad, sunucu, port, veritabani, kullanici, parola):
    # QGIS kullanıcı adı ve parolayı kendiliğinden kaydetmiyor, o yüzden açıkça veriyoruz
    uri = QgsDataSourceUri()
    uri.setConnection(sunucu, str(port), veritabani, kullanici, parola)
    md = _postgres()
    md.saveConnection(md.createConnection(uri.uri(False), {"saveUsername": True, "savePassword": True}), ad)

class VeriTabani:

    def __init__(self, baglanti_adi):
        baglanti = _postgres().findConnection(baglanti_adi)
        if baglanti is None:
            raise ValueError(f"QGIS'te '{baglanti_adi}' adlı PostGIS bağlantısı yok")
        self.ad = baglanti_adi
        self.uri = baglanti.uri()

    def _baglanti(self):
        return _postgres().createConnection(self.uri, {})

    def sorgu(self, sql):
        return self._baglanti().executeSql(sql)

    def tek(self, sql):
        satirlar = self.sorgu(sql)
        return satirlar[0][0] if satirlar else None

    def tablo_katmani(self, sema, tablo, geom, anahtar, ad, filtre=""):
        uri = QgsDataSourceUri(self.uri)
        uri.setDataSource(sema, tablo, geom, filtre, anahtar)
        return QgsVectorLayer(uri.uri(False), ad, "postgres")
