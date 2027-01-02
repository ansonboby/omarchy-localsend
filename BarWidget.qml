import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root

  moduleName: "anson.localsend"

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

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
  readonly property bool hasIncoming: !!(localsend && localsend.incoming !== null)
  readonly property bool hasActiveTransfer: activeTransferCount > 0
  readonly property color barIconColor: bar
    ? (hasIncoming
        ? bar.urgent
        : (isPaused
            ? Qt.darker(bar.foreground, 2.2)
            : (hasActiveTransfer
                ? Commons.Color.accent
                : (localsend && localsend.ready ? bar.foreground : Qt.darker(bar.foreground, 1.65)))))
    : Commons.Color.foreground
  readonly property string barTooltipText: {
    if (!localsend) return strings.t("bar.tooltip.default")
    if (appMode) return strings.t("bar.tooltip.appRunning")
    if (!receiverEnabled) return strings.t("bar.tooltip.paused")
    if (localsend.incoming) return strings.t("bar.tooltip.incoming")
    if (activeTransferCount > 0)
      return strings.tn("bar.tooltip.activeTransfers", activeTransferCount)
        .arg(Commons.I18n.formatNumber(activeTransferCount))
    if (localsend.ready) {
      return onlineCount === 0
        ? strings.t("bar.tooltip.readyNone")
        : strings.tn("bar.tooltip.readyDevices", onlineCount)
          .arg(Commons.I18n.formatNumber(onlineCount))
    }
    return strings.t("bar.tooltip.starting")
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
          id: barGlyph
          property real pulseOpacity: 1.0
          anchors.centerIn: parent
          iconSize: Style.bar.iconCanvas
          color: root.barIconColor
          opacity: (root.isPaused ? 0.52 : 1.0) * pulseOpacity

          Behavior on color { ColorAnimation { duration: Style.duration(150) } }
          Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

          SequentialAnimation on pulseOpacity {
            running: root.hasIncoming && !root.isPaused && !Style.reduceMotion
            loops: Animation.Infinite
            onRunningChanged: if (!running) barGlyph.pulseOpacity = 1.0
            NumberAnimation { to: 0.45; duration: Style.duration(650); easing.type: Easing.InOutQuad }
            NumberAnimation { to: 1.0; duration: Style.duration(650); easing.type: Easing.InOutQuad }
          }
        }

        // Compact corner status dot for active transfer or pending incoming offer.
        Rectangle {
          visible: (root.hasIncoming || root.hasActiveTransfer) && !root.isPaused
          width: Math.max(4, Style.space(5))
          height: width
          radius: width / 2
          anchors.right: barGlyph.right
          anchors.bottom: barGlyph.bottom
          anchors.rightMargin: -Style.space(1)
          anchors.bottomMargin: -Style.space(1)
          color: root.hasIncoming ? (root.bar ? root.bar.urgent : Commons.Color.urgent) : Commons.Color.accent

          Behavior on color { ColorAnimation { duration: Style.duration(150) } }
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
