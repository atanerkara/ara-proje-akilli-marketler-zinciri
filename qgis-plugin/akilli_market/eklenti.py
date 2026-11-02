import os

from qgis.PyQt.QtCore import Qt
from qgis.PyQt.QtGui import QAction, QIcon

from .panel import AkilliMarketPanel

class AkilliMarketEklenti:
    def __init__(self, iface):
        self.iface = iface
        self.eylem = None
        self.panel = None

    def initGui(self):
        simge = QIcon(os.path.join(os.path.dirname(__file__), "simge.svg"))
        self.eylem = QAction(simge, "Akıllı Market", self.iface.mainWindow())
        self.eylem.setCheckable(True)
        self.eylem.toggled.connect(self._goster)
        self.iface.addToolBarIcon(self.eylem)
        self.iface.addPluginToMenu("&Akıllı Market", self.eylem)

    def _goster(self, acik):
        if self.panel is None:
            self.panel = AkilliMarketPanel(self.iface)
            self.iface.addDockWidget(Qt.DockWidgetArea.RightDockWidgetArea, self.panel)
            self.panel.visibilityChanged.connect(self.eylem.setChecked)
        self.panel.setVisible(acik)

    def unload(self):
        if self.panel is not None:
            self.panel.kapat()
            self.iface.removeDockWidget(self.panel)
            self.panel.deleteLater()
            self.panel = None
        self.iface.removePluginMenu("&Akıllı Market", self.eylem)
        self.iface.removeToolBarIcon(self.eylem)
