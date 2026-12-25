import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root

  moduleName: "anson.localsend"

  readonly property var localsend: bar && bar.shell ? bar.shell.serviceFor("anson.localsend") : null
  readonly property bool receiverEnabled: !localsend || localsend.receiverEnabled !== false
  readonly property bool appMode: !!(localsend && localsend.appMode)
  readonly property bool isPaused: !receiverEnabled && !appMode
  readonly property int onlineCount: {
    var count = 0
    if (!localsend || !(localsend.devices instanceof Array)) return 0
    for (var i = 0; i < localsend.devices.length; i++) {
      if (localsend.devices[i] && localsend.devices[i].online === true) count++
    }
    return count
  }
  readonly property int activeTransferCount: {
    var count = 0
    if (!localsend || !(localsend.transfers instanceof Array)) return 0
    for (var i = 0; i < localsend.transfers.length; i++) {
      var st = String(localsend.transfers[i] && localsend.transfers[i].state || "")
      if (st === "preparing" || st === "transferring" || st === "cancelling") count++
    }
    return count
  }
  readonly property color barIconColor: bar
    ? (localsend && localsend.incoming
        ? bar.urgent
        : (isPaused
            ? Qt.darker(bar.foreground, 2.2)
            : (localsend && localsend.ready ? bar.foreground : Qt.darker(bar.foreground, 1.65))))
    : Commons.Color.foreground
  readonly property string barTooltipText: {
    if (!localsend) return "LocalSend"
    if (appMode) return "LocalSend — App running (port handed off)"
    if (!receiverEnabled) return "LocalSend — Paused (right-click to resume)"
    if (localsend.incoming) return "LocalSend — Incoming transfer (click to review)"
    if (activeTransferCount > 0)
      return "LocalSend — " + activeTransferCount + (activeTransferCount === 1 ? " transfer" : " transfers") + " active (right-click to pause)"
    if (localsend.ready) {
      var suffix = onlineCount === 0
        ? "no devices nearby"
        : onlineCount + (onlineCount === 1 ? " device nearby" : " devices nearby")
      return "LocalSend — Ready, " + suffix + " (right-click to pause)"
    }
    return "LocalSend — Starting… (right-click to pause)"
  }

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }
  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }
  function injectPanel() {
    if (!panelLoader.item) return
    panelLoader.item.bar = root.bar
    panelLoader.item.anchorItem = button
    panelLoader.item.hostWidget = root
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: root.barTooltipText
    iconComponent: Component {
      Item {
        LocalSendIcon {
          anchors.centerIn: parent
          iconSize: Style.bar.iconCanvas
          color: root.barIconColor
          opacity: root.isPaused ? 0.52 : 1.0

          SequentialAnimation on opacity {
            running: root.localsend && root.localsend.incoming !== null && !root.isPaused
            loops: Animation.Infinite
            NumberAnimation { to: 0.48; duration: 650; easing.type: Easing.InOutQuad }
            NumberAnimation { to: 1.0; duration: 650; easing.type: Easing.InOutQuad }
          }
        }
      }
    }
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) {
        if (root.localsend) root.localsend.setSetting("receiver", !root.receiverEnabled)
      } else if (buttonCode === Qt.MiddleButton) {
        if (root.localsend) root.localsend.refresh()
      } else {
        root.toggle()
      }
    }
  }
}
