from qgis.core import (
    QgsCategorizedSymbolRenderer,
    QgsFillSymbol,
    QgsLineSymbol,
    QgsMarkerSymbol,
    QgsPalLayerSettings,
    QgsRendererCategory,
    QgsSingleSymbolRenderer,
    QgsTextFormat,
    QgsVectorLayerSimpleLabeling,
)

def _kategorili(katman, alan, kategoriler):
    katman.setRenderer(QgsCategorizedSymbolRenderer(
        alan, [QgsRendererCategory(d, s, e) for d, e, s in kategoriler]))

def _alan(renk, kenar="#ffffff", saydamlik=0.75):
    s = QgsFillSymbol.createSimple({"color": renk, "outline_color": kenar, "outline_width": "0.2"})
    s.setOpacity(saydamlik)
    return s

def _nokta(sekil, renk, boyut=3.0, kenar="#000000"):
    return QgsMarkerSymbol.createSimple({"name": sekil, "color": renk, "size": str(boyut),
                                         "outline_color": kenar, "outline_width": "0.3"})

def _cizgi(renk, kalinlik=0.8):
    return QgsLineSymbol.createSimple({"line_color": renk, "line_width": str(kalinlik)})

def etiket(katman, ifade, boyut=8):
    ayar = QgsPalLayerSettings()
    ayar.fieldName = ifade
    ayar.isExpression = True
    bicim = QgsTextFormat()
    bicim.setSize(boyut)
    tampon = bicim.buffer()
    tampon.setEnabled(True)
    tampon.setSize(0.8)
    ayar.setFormat(bicim)
    katman.setLabeling(QgsVectorLayerSimpleLabeling(ayar))
    katman.setLabelsEnabled(True)

def hizmet_alani(k):
    _kategorili(k, "yuk", [("asiri", "aşırı yük", _alan("#d7301f")),
                           ("normal", "normal", _alan("#d9d9d9")),
                           ("dusuk", "düşük yük", _alan("#3182bd"))])

def erisim(k):
    _kategorili(k, "CASE WHEN mini_erisim AND super_erisim THEN 'ikisi' WHEN super_erisim THEN 'super' "
                   "WHEN mini_erisim THEN 'market' ELSE 'yok' END",
                [("ikisi", "markete ve süper markete erişim var", _alan("#1a9850", "#1a9850")),
                 ("super", "sadece süper (yakında market yok)", _alan("#fee08b", "#fee08b")),
                 ("market", "sadece market (süper uzak)", _alan("#91bfdb", "#91bfdb")),
                 ("yok", "erişim yok", _alan("#d73027", "#d73027"))])

def ihtiyac_bolge(k):
    _kategorili(k, "tur", [("super", "süper market ihtiyacı", _alan("#d73027", "#000000", 0.55)),
                           ("mini", "mini market ihtiyacı", _alan("#fc8d59", "#000000", 0.55))])

def ihtiyac_oneri(k):
    _kategorili(k, "tur", [("super", "önerilen süper", _nokta("star", "#7b3294", 5)),
                           ("mini", "önerilen mini", _nokta("star", "#c2a5cf", 4))])

def market(k):
    _kategorili(k, "tur", [("super", "süper", _nokta("circle", "#000000", 2.4)),
                           ("mini", "mini", _nokta("circle", "#ffffff", 2.4))])

def kapatma(k):
    _kategorili(k, "kapat_oneri", [(True, "kapatma önerisi", _nokta("cross_fill", "#d7301f", 4.5)),
                                   (False, "kurala uyan, korunan", _nokta("square", "#fee08b", 3.5))])

def genisletme(k):
    _kategorili(k, "super_erisimde", [(False, "yürüme mesafesinde süper yok", _nokta("triangle", "#1a9850", 5)),
                                      (True, "yürüme mesafesinde süper var", _nokta("triangle", "#fdae61", 5))])

def tsp_rota(k):
    k.setRenderer(QgsSingleSymbolRenderer(_cizgi("#2c7bb6", 1.0)))

def tsp_durak(k):
    _kategorili(k, "tur", [("depo", "depo", _nokta("square", "#d7191c", 5)),
                           ("sube", "şube", _nokta("circle", "#ffffff", 3))])
    etiket(k, "CASE WHEN \"tur\" = 'sube' THEN \"sira\" - 1 END")

def musteri_rota(k):
    _kategorili(k, "kip", [("yaya", "yaya", _cizgi("#1b9e77", 1.2)),
                           ("arac", "araç", _cizgi("#d95f02", 1.2))])

def musteri_nokta(k):
    k.setRenderer(QgsSingleSymbolRenderer(_nokta("star", "#ffd700", 6)))
