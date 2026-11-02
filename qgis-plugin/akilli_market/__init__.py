# QGIS eklenti giriş noktası
def classFactory(iface):
    from .eklenti import AkilliMarketEklenti
    return AkilliMarketEklenti(iface)
