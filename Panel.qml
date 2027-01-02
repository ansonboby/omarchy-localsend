import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "service/TextSafety.js" as TextSafety

Panel {
  id: root

  moduleName: "anson.localsend"
  ipcTarget: "anson.localsend"
  manageIpc: false

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  property var anchorItem: null
  property var hostWidget: null

  readonly property var localsend: bar && bar.shell ? bar.shell.serviceFor("anson.localsend") : null
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  property bool settingsOpen: false
  property bool forgetPending: false
  property bool clearPending: false
  property bool historyClearPending: false
  property double clockNow: Date.now()
  property bool cursorActive: false
  property string cursorKey: ""
  property bool _keyboardNav: false
  readonly property bool payloadReady: localsend && localsend.payloadKind !== ""
  readonly property int actionTileCount: localsend && String(localsend.lastDeviceAlias || "") !== "" ? 4 : 3
  readonly property var nearbyDevices: {
    var list = []
    if (!localsend || !(localsend.devices instanceof Array)) return list
    for (var i = 0; i < localsend.devices.length; i++) {
      var device = localsend.devices[i]
      if (device && device.online === true) list.push(device)
    }
    return list
  }
  readonly property var visibleTransfers: {
    if (!localsend || !(localsend.transfers instanceof Array)) return []
    return localsend.transfers.slice(0, 6)
  }
  readonly property var recentHistory: {
    var liveIds = ({})
    if (localsend && localsend.transfers instanceof Array)
      for (var i = 0; i < localsend.transfers.length; i++) {
        var transferId = String(localsend.transfers[i] && localsend.transfers[i].id || "")
        if (transferId !== "") liveIds[transferId] = true
      }
    var out = []
    if (localsend && localsend.history instanceof Array)
      for (var j = 0; j < localsend.history.length && out.length < 8; j++) {
        var entry = localsend.history[j]
        if (entry && entry.id && !liveIds[String(entry.id)]) out.push(entry)
      }
    return out
  }

  // Ordered interactive rows for unified keyboard/mouse CursorSurface focus.
  readonly property var cursorItems: {
    var items = []
    if (!localsend) return items
    if (settingsOpen) {
      items.push("setting:receiver")
      items.push("setting:banner")
      items.push("setting:autoAccept")
      if (localsend.trustedFingerprints && localsend.trustedFingerprints.length > 0 && !forgetPending)
        items.push("setting:forgetAll")
      items.push("setting:saveHistory")
      if (localsend.history && localsend.history.length > 0 && !clearPending)
        items.push("setting:clearHistory")
    }
    if (localsend.incoming !== null) {
      items.push("incoming:trust")
    }
    if (payloadReady && !localsend.busy) {
      for (var d = 0; d < nearbyDevices.length; d++) {
        var fp = nearbyDevices[d] ? String(nearbyDevices[d].fingerprint || "") : ""
        if (fp !== "") items.push("device:" + fp)
      }
    }
    for (var h = 0; h < recentHistory.length; h++) {
      var entry = recentHistory[h]
      if (entry && String(entry.direction || "") === "in"
          && String(entry.state || "") === "completed"
          && String(entry.path || "") !== "") {
        items.push("history:" + String(entry.id || ""))
      }
    }
    return items
  }

  function isCursor(key) {
    return cursorActive && cursorKey !== "" && cursorKey === key
  }

  function setCursor(key, fromKeyboard) {
    _keyboardNav = fromKeyboard === true
    cursorKey = String(key || "")
    cursorActive = cursorKey !== ""
  }

  function clearCursor(key) {
    if (key !== undefined && cursorKey !== key) return
    cursorActive = false
    cursorKey = ""
    _keyboardNav = false
  }

  function moveCursor(dy) {
    var items = cursorItems
    if (items.length === 0) {
      clearCursor()
      return
    }
    var idx = cursorActive ? items.indexOf(cursorKey) : -1
    var next = idx < 0
      ? (dy > 0 ? 0 : items.length - 1)
      : Math.max(0, Math.min(items.length - 1, idx + dy))
    setCursor(items[next], true)
  }

  function activateCursor() {
    if (!cursorActive || !localsend) return
    var key = cursorKey
    if (key === "setting:receiver") { localsend.setSetting("receiver", !localsend.receiverEnabled); return }
    if (key === "setting:banner") { localsend.setSetting("banner", !localsend.bannerEnabled); return }
    if (key === "setting:autoAccept") { localsend.setSetting("autoAccept", !localsend.autoAcceptEnabled); return }
    if (key === "setting:forgetAll") { forgetPending = true; return }
    if (key === "setting:saveHistory") { localsend.setSetting("saveHistory", !localsend.saveHistory); return }
    if (key === "setting:clearHistory") { clearPending = true; return }
    if (key === "incoming:trust") {
      if (localsend.incoming && localsend.incoming.sender) {
        var fp = String(localsend.incoming.sender.fingerprint || "")
        localsend.setTrusted(fp, !localsend.isTrusted(fp), String(localsend.incoming.sender.alias || ""))
      }
      return
    }
    if (key.indexOf("device:") === 0) {
      if (payloadReady && !localsend.busy) localsend.sendToDevice(key.slice("device:".length))
      return
    }
    if (key.indexOf("history:") === 0) {
      var targetId = key.slice("history:".length)
      for (var i = 0; i < recentHistory.length; i++) {
        var entry = recentHistory[i]
        if (entry && String(entry.id || "") === targetId && String(entry.path || "") !== "") {
          localsend.openPath(entry.path)
          return
        }
      }
    }
  }

  function revealItem(item) {
    if (!panelFlick.interactive || !item) return
    var pos = item.mapToItem(contentColumn, 0, 0)
    var top = pos.y
    var bottom = top + item.height
    var maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height)
    if (top < panelFlick.contentY) {
      panelFlick.contentY = Math.max(0, top)
    } else if (bottom > panelFlick.contentY + panelFlick.height) {
      panelFlick.contentY = Math.min(maxY, bottom - panelFlick.height)
    }
  }

  onCursorItemsChanged: {
    if (cursorActive && cursorItems.indexOf(cursorKey) === -1) clearCursor()
  }

  function closeForChooser(kind) {
    close()
    if (!localsend) return
    if (kind === "folder") localsend.chooseFolder()
    else localsend.chooseFiles()
  }

  function closeForDestinationChooser() {
    close()
    if (!localsend) return
    localsend.chooseDestination()
  }

  function phaseLabel(phase) {
    var value = String(phase || "starting").toLowerCase()
    if (value === "running") return strings.t("panel.meta.ready")
    if (value === "app-running") return strings.t("panel.meta.appRunning")
    if (value === "starting") return strings.t("panel.meta.starting")
    if (value === "restarting") return strings.t("panel.meta.restarting")
    if (value === "paused") return strings.t("panel.meta.paused")
    if (value === "stopped") return strings.t("panel.meta.stopped")
    if (value === "unavailable") return strings.t("panel.meta.unavailable")
    return value.toUpperCase()
  }

  function deviceGlyph(type) {
    var value = String(type || "")
    if (value === "mobile") return "󰄜"
    if (value === "desktop") return "󰍹"
    if (value === "web") return "󰖟"
    if (value === "server") return "󰒋"
    return "󰇄"
  }

  function deviceTypeLabel(type) {
    var value = String(type || "").toLowerCase()
    if (value === "mobile") return strings.t("devices.type.mobile")
    if (value === "desktop") return strings.t("devices.type.desktop")
    if (value === "web") return strings.t("devices.type.web")
    if (value === "server") return strings.t("devices.type.server")
    if (value === "headless") return strings.t("devices.type.headless")
    return value.toUpperCase()
  }

  function stateLabel(state) {
    var value = String(state || "").toLowerCase()
    if (value === "preparing") return strings.t("state.preparing")
    if (value === "transferring") return strings.t("state.transferring")
    if (value === "cancelling") return strings.t("state.cancelling")
    if (value === "completed") return strings.t("state.completed")
    if (value === "declined") return strings.t("state.declined")
    if (value === "cancelled") return strings.t("state.cancelled")
    if (value === "failed") return strings.t("state.failed")
    return value.toUpperCase()
  }

  function transferTitle(transfer) {
    if (!transfer) return strings.t("activity.transferFallback")
    var files = transfer.files instanceof Array ? transfer.files : []
    var count = Number(transfer.fileCount || files.length || 0)
    if (count === 1 && files.length > 0)
      return String(files[0].name || strings.tn("activity.items", 1).arg(Commons.I18n.formatNumber(1)))
    return strings.tn("activity.items", count).arg(Commons.I18n.formatNumber(count))
  }

  function transferMeta(transfer) {
    if (!transfer) return ""
    var alias = transfer.peer ? String(transfer.peer.alias || strings.t("devices.unknown")) : strings.t("devices.unknown")
    var sizeText = localsend ? localsend.formatBytes(transfer.totalBytes) : ""
    var key = String(transfer.direction || "") === "incoming" ? "activity.metaFrom" : "activity.metaTo"
    return TextSafety.formatTemplate(strings.t(key), [alias, sizeText])
  }

  function transferProgress(transfer) {
    if (!transfer) return 0
    var total = Number(transfer.totalBytes || 0)
    if (total <= 0) return String(transfer.state || "") === "completed" ? 1 : 0
    return Math.max(0, Math.min(1, Number(transfer.completedBytes || 0) / total))
  }

  function isTransferActive(transfer) {
    var state = String(transfer && transfer.state || "")
    return state === "preparing" || state === "transferring" || state === "cancelling"
  }

  function historyTitle(entry) {
    if (!entry) return strings.t("activity.transferFallback")
    var count = Number(entry.fileCount || 0)
    var name = String(entry.name || "")
    if (count > 1 && (/^\d+ items$/.test(name) || name === ""))
      return strings.tn("activity.items", count).arg(Commons.I18n.formatNumber(count))
    var legacyMatch = name.match(/^(\d+) items$/)
    if (legacyMatch) {
      var n = parseInt(legacyMatch[1], 10)
      return strings.tn("activity.items", n).arg(Commons.I18n.formatNumber(n))
    }
    return name !== "" ? name : strings.t("history.itemFallback")
  }

  function historyMeta(entry) {
    if (!entry) return ""
    var peer = entry.peer && String(entry.peer) !== "" ? String(entry.peer) : strings.t("history.unknownDevice")
    var key = String(entry.direction || "out") === "in" ? "activity.metaFrom" : "activity.metaTo"
    return TextSafety.formatTemplate(strings.t(key), [peer, relativeTime(Number(entry.at || 0))])
  }

  function relativeTime(epochMs) {
    var ms = root.clockNow - Number(epochMs || 0)
    if (!isFinite(ms) || ms <= 0) return strings.t("time.justNow")
    var minutes = Math.floor(ms / 60000)
    if (minutes < 1) return strings.t("time.justNow")
    if (minutes < 60) return strings.t("time.minutesAgo").arg(Commons.I18n.formatNumber(minutes))
    var hours = Math.floor(minutes / 60)
    if (hours < 24) return strings.t("time.hoursAgo").arg(Commons.I18n.formatNumber(hours))
    var days = Math.floor(hours / 24)
    if (days < 7) return strings.t("time.daysAgo").arg(Commons.I18n.formatNumber(days))
    var date = new Date(Number(epochMs))
    return date.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
  }

  function historyState(entry) {
    var value = entry ? String(entry.state || "") : ""
    if (value === "") return entry && entry.ok === false ? strings.t("state.failed") : strings.t("state.done")
    return stateLabel(value)
  }

  onOpenedChanged: {
    if (localsend) localsend.panelOpen = opened
    if (opened) {
      clockNow = Date.now()
      panelFlick.contentY = 0
      if (localsend) localsend.queueSnapshot()
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    } else {
      forgetPending = false
      clearPending = false
      historyClearPending = false
      clearCursor()
    }
  }

  IpcHandler {
    target: root.ipcTarget
    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function refresh() { if (root.localsend) root.localsend.refresh(); return "ok" }
    function clearHistory() { if (root.localsend) root.localsend.clearHistory(); return "ok" }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(390))
    contentHeight: panel.fittedContentHeight(contentColumn.implicitHeight, Style.space(620))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: aliasField.activeFocus
      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveCursor(dy) }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        if (!root.localsend) return
        var key = String(text || "").toLowerCase()
        if (key === "r") root.localsend.refresh()
        else if (key === "f") root.closeForChooser("files")
        else if (key === "d") root.closeForChooser("folder")
        else if (key === "c") root.localsend.chooseClipboard()
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar {
          id: panelScroll
          policy: panelFlick.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        }

        WheelScroll {
          flickable: panelFlick
          stepHeight: Style.space(36)
        }

        Column {
          id: contentColumn
          readonly property real scrollReserve: panelFlick.interactive ? panelScroll.width + Style.space(4) : 0
          x: LayoutMirroring.enabled ? scrollReserve : 0
          width: panelFlick.width - scrollReserve
          spacing: Style.space(12)

          PanelHero {
            width: parent.width
            title: root.localsend && root.localsend.daemon.alias
              ? TextSafety.neutralizeMarkup(root.localsend.daemon.alias, "LocalSend", 128)
              : "LocalSend"
            meta: root.localsend && root.localsend.ready
              ? strings.t("panel.meta.ready")
              : (root.localsend && root.localsend.appMode
                ? strings.t("panel.meta.appRunning")
                : root.phaseLabel(root.localsend ? root.localsend.phase : "starting"))
            detail: ""
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.localsend && root.localsend.ready ? 1.0 : 0.48
            iconComponent: Component {
              LocalSendIcon {
                iconSize: Style.space(52)
                color: root.localsend && root.localsend.incoming
                  ? root.urgent
                  : (root.localsend && root.localsend.ready && (root.localsend.onlineDeviceCount > 0 || root.localsend.hasActiveTransfer)
                    ? Commons.Color.accent
                    : root.foreground)

                Behavior on color { ColorAnimation { duration: Style.duration(150) } }
              }
            }
            trailingControl: Component {
              RowLayout {
                spacing: Style.space(6)

                BorderSurface {
                  Layout.alignment: Qt.AlignVCenter
                  implicitWidth: nearbyLabel.implicitWidth + Style.space(12)
                  implicitHeight: Style.space(28)
                  color: root.localsend && root.localsend.onlineDeviceCount > 0
                    ? Util.alpha(Commons.Color.accent, 0.14)
                    : "transparent"
                  borderSpec: root.localsend && root.localsend.onlineDeviceCount > 0
                    ? Border.flat(Util.alpha(Commons.Color.accent, 0.45), 1)
                    : Border.controlSpec("normal", root.foreground, Commons.Color.accent)
                  radius: Style.cornerRadius

                  Text {
                    id: nearbyLabel
                    anchors.centerIn: parent
                    text: {
                      var count = root.localsend ? root.localsend.onlineDeviceCount : 0
                      return count === 0
                        ? strings.t("panel.nearbyZero")
                        : strings.tn("panel.nearbyCount", count).arg(Commons.I18n.formatNumber(count))
                    }
                    color: root.localsend && root.localsend.onlineDeviceCount > 0
                      ? Commons.Color.accent
                      : root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    font.letterSpacing: Commons.I18n.letterSpacing(0.6)
                    textFormat: Text.PlainText
                  }
                }

                HeroIconButton {
                  Layout.alignment: Qt.AlignVCenter
                  iconText: "󰑐"
                  spinning: !!(root.localsend && root.localsend.daemon.refreshing)
                  tooltipText: strings.t("panel.refreshTooltip")
                  enabled: root.localsend && root.localsend.ready && !root.localsend.busy
                  onClicked: root.localsend.refresh()
                }

                HeroIconButton {
                  Layout.alignment: Qt.AlignVCenter
                  iconText: "󰒓"
                  selected: root.settingsOpen
                  tooltipText: root.settingsOpen
                    ? strings.t("panel.settingsHideTooltip")
                    : strings.t("panel.settingsShowTooltip")
                  enabled: root.localsend !== null
                  onClicked: {
                    root.settingsOpen = !root.settingsOpen
                    if (!root.settingsOpen) {
                      root.forgetPending = false
                      root.clearPending = false
                    }
                  }
                }
              }
            }
          }

          BorderSurface {
            id: statusBanner
            readonly property bool isStatus: !!(root.localsend && root.localsend.actionStatus !== "")
            visible: !!(root.localsend && (root.localsend.actionStatus !== "" || root.localsend.lastError !== ""))
            width: parent.width
            implicitHeight: statusRow.implicitHeight + Style.space(14)
            radius: Style.cornerRadius
            color: isStatus
              ? Style.normalFillFor(root.foreground, Commons.Color.accent)
              : Util.alpha(root.urgent, 0.14)
            borderSpec: isStatus
              ? Border.controlSpec("normal", root.foreground, Commons.Color.accent)
              : Border.flat(Util.alpha(root.urgent, 0.55), 1)

            RowLayout {
              id: statusRow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(8)

              Text {
                text: statusBanner.isStatus ? "󰋼" : "󰀦"
                color: statusBanner.isStatus ? Commons.Color.accent : root.urgent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                textFormat: Text.PlainText
              }

              Text {
                Layout.fillWidth: true
                text: root.localsend
                  ? (root.localsend.actionStatus !== "" ? root.localsend.actionStatus : root.localsend.lastError)
                  : ""
                color: statusBanner.isStatus ? root.foreground : root.urgent
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
              }
            }
          }

          BorderSurface {
            visible: !!(root.localsend && root.localsend.appMode)
            width: parent.width
            implicitHeight: appNoticeRow.implicitHeight + Style.space(16)
            radius: Style.cornerRadius
            color: Style.normalFillFor(root.foreground, Commons.Color.accent)
            borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)

            RowLayout {
              id: appNoticeRow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(9)

              Text {
                text: "󰍹"
                color: Commons.Color.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.heading
                textFormat: Text.PlainText
              }

              Text {
                Layout.fillWidth: true
                text: strings.t("panel.appModeNotice")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
              }
            }
          }

          PanelSeparator {
            visible: root.settingsOpen
            foreground: root.foreground
          }

          BorderSurface {
            visible: root.settingsOpen
            width: parent.width
            implicitHeight: settingsContent.implicitHeight + Style.space(20)
            radius: Style.cornerRadius
            color: Style.normalFillFor(root.foreground, Commons.Color.accent)
            borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)

            Column {
              id: settingsContent
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              spacing: Style.space(6)

              PanelSectionHeader {
                leftPadding: Style.space(8)
                text: strings.t("settings.section.receiver")
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SettingRow {
                width: parent.width
                settingKey: "receiver"
                iconText: "󰐻"
                label: strings.t("settings.receiver.label")
                detail: root.localsend && root.localsend.appMode
                  ? strings.t("settings.receiver.detailApp")
                  : (root.localsend && root.localsend.ready
                    ? strings.t("settings.receiver.detailReady")
                    : (root.localsend && root.localsend.receiverEnabled
                      ? strings.t("settings.receiver.detailStarting")
                      : strings.t("settings.receiver.detailPaused")))
                checked: !!(root.localsend && root.localsend.receiverEnabled)
                onToggled: if (root.localsend) root.localsend.setSetting(settingKey, !checked)
              }

              PanelSeparator { foreground: root.foreground }

              PanelSectionHeader {
                leftPadding: Style.space(8)
                text: strings.t("settings.section.privacy")
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SettingRow {
                width: parent.width
                settingKey: "banner"
                iconText: "󰂚"
                label: strings.t("settings.banner.label")
                detail: strings.t("settings.banner.detail")
                checked: !!(root.localsend && root.localsend.bannerEnabled)
                onToggled: if (root.localsend) root.localsend.setSetting(settingKey, !checked)
              }

              SettingRow {
                width: parent.width
                settingKey: "autoAccept"
                iconText: "󰒃"
                label: strings.t("settings.autoAccept.label")
                detail: {
                  var count = root.localsend && root.localsend.trustedFingerprints
                    ? root.localsend.trustedFingerprints.length
                    : 0
                  return count === 0
                    ? strings.t("settings.autoAccept.detailZero")
                    : strings.tn("settings.autoAccept.detailCount", count)
                      .arg(Commons.I18n.formatNumber(count))
                }
                checked: !!(root.localsend && root.localsend.autoAcceptEnabled)
                onToggled: if (root.localsend) root.localsend.setSetting(settingKey, !checked)
              }

              Column {
                width: parent.width
                visible: root.localsend && root.localsend.trustedFingerprints && root.localsend.trustedFingerprints.length > 0
                spacing: Style.space(3)

                PanelSectionHeader {
                  leftPadding: Style.space(8)
                  text: strings.t("settings.section.trusted")
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                }

                Repeater {
                  model: root.localsend ? root.localsend.trustedFingerprints : []
                  Item {
                    required property var modelData
                    width: parent.width
                    implicitHeight: Math.max(Style.space(32), trustedRow.implicitHeight)

                    RowLayout {
                      id: trustedRow
                      anchors.fill: parent
                      anchors.leftMargin: Style.space(8)
                      anchors.rightMargin: Style.space(8)
                      spacing: Style.space(9)

                      Text {
                        Layout.fillWidth: true
                        text: root.localsend
                          ? root.localsend.trustedLabel(modelData)
                          : (String(modelData).slice(0, 8) + "…")
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                      }

                      PanelActionButton {
                        iconText: "✕"
                        tooltipText: strings.t("settings.trusted.removeTooltip")
                        foreground: root.dim
                        hoverColor: root.urgent
                        fontFamily: root.fontFamily
                        fontSize: Style.font.caption
                        onClicked: if (root.localsend) root.localsend.setTrusted(modelData, false)
                      }
                    }
                  }
                }

                SettingActionRow {
                  visible: !root.forgetPending
                  width: parent.width
                  actionKey: "setting:forgetAll"
                  label: strings.t("settings.forgetAll.label")
                  detail: strings.t("settings.forgetAll.detail")
                  actionLabel: strings.t("settings.forgetAll.action")
                  enabled: !!(root.localsend && root.localsend.trustedFingerprints && root.localsend.trustedFingerprints.length > 0)
                  onClicked: root.forgetPending = true
                }

                ConfirmPrompt {
                  visible: root.forgetPending
                  width: parent.width
                  promptText: strings.t("settings.forgetAll.confirm")
                  confirmLabel: strings.t("settings.forgetAll.action")
                  onCancelled: root.forgetPending = false
                  onConfirmed: {
                    if (root.localsend) root.localsend.clearTrustedDevices()
                    root.forgetPending = false
                  }
                }
              }

              PanelSeparator { foreground: root.foreground }

              PanelSectionHeader {
                leftPadding: Style.space(8)
                text: strings.t("settings.section.history")
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SettingRow {
                width: parent.width
                settingKey: "saveHistory"
                iconText: "󰋚"
                label: strings.t("settings.saveHistory.label")
                detail: strings.t("settings.saveHistory.detail")
                checked: !!(root.localsend && root.localsend.saveHistory)
                onToggled: if (root.localsend) root.localsend.setSetting(settingKey, !checked)
              }

              SettingActionRow {
                visible: !root.clearPending
                width: parent.width
                actionKey: "setting:clearHistory"
                label: strings.t("settings.clearHistory.label")
                detail: strings.t("settings.clearHistory.detail")
                actionLabel: strings.t("settings.clearHistory.action")
                enabled: !!(root.localsend && root.localsend.history && root.localsend.history.length > 0)
                onClicked: root.clearPending = true
              }

              ConfirmPrompt {
                visible: root.clearPending
                width: parent.width
                promptText: strings.t("settings.clearHistory.confirm")
                confirmLabel: strings.t("settings.clearHistory.action")
                onCancelled: root.clearPending = false
                onConfirmed: {
                  if (root.localsend) root.localsend.clearHistory()
                  root.clearPending = false
                }
              }

              PanelSeparator { foreground: root.foreground }

              PanelSectionHeader {
                leftPadding: Style.space(8)
                text: strings.t("settings.section.device")
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Item {
                width: parent.width
                implicitHeight: Math.max(Style.space(36), aliasRow.implicitHeight)

                RowLayout {
                  id: aliasRow
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  spacing: Style.space(8)

                  Text {
                    Layout.preferredWidth: Style.space(82)
                    text: strings.t("settings.alias.label")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    textFormat: Text.PlainText
                  }

                  TextField {
                    id: aliasField
                    Layout.fillWidth: true
                    maximumLength: 128
                    foreground: root.foreground
                    accent: Commons.Color.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    verticalPadding: Style.space(4)
                    placeholderText: root.localsend && root.localsend.settingsAlias !== ""
                      ? String(root.localsend.settingsAlias)
                      : strings.t("settings.alias.placeholder")
                    text: root.localsend ? String(root.localsend.localAlias || "") : ""
                    onAccepted: {
                      if (root.localsend) root.localsend.setLocalAlias(text)
                      keyCatcher.forceActiveFocus()
                    }
                    onEditingFinished: {
                      if (root.localsend) root.localsend.setLocalAlias(text)
                    }
                    Keys.onPressed: function(event) {
                      if (event.key === Qt.Key_Escape) {
                        text = root.localsend ? String(root.localsend.localAlias || "") : ""
                        keyCatcher.forceActiveFocus()
                        event.accepted = true
                      }
                    }
                  }

                  PanelActionButton {
                    visible: !!(root.localsend && root.localsend.localAlias !== "")
                    iconText: "󰅖"
                    tooltipText: strings.t("settings.alias.resetTooltip")
                    foreground: root.dim
                    hoverColor: root.urgent
                    fontFamily: root.fontFamily
                    fontSize: Style.font.caption
                    onClicked: {
                      if (root.localsend) root.localsend.setLocalAlias("")
                      aliasField.text = ""
                      keyCatcher.forceActiveFocus()
                    }
                  }
                }
              }

              Item {
                width: parent.width
                implicitHeight: Math.max(Style.space(36), destRow.implicitHeight)

                RowLayout {
                  id: destRow
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  spacing: Style.space(8)

                  Text {
                    Layout.preferredWidth: Style.space(82)
                    text: strings.t("settings.destination.label")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    textFormat: Text.PlainText
                  }

                  Text {
                    Layout.fillWidth: true
                    text: root.localsend && root.localsend.resolvedDestination !== ""
                      ? String(root.localsend.resolvedDestination)
                      : strings.t("settings.destination.default")
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    elide: Text.ElideMiddle
                    textFormat: Text.PlainText
                  }

                  Button {
                    text: strings.t("settings.destination.choose")
                    foreground: root.foreground
                    accent: Commons.Color.accent
                    bordered: true
                    fontFamily: root.fontFamily
                    fontSize: Style.font.caption
                    horizontalPadding: Style.space(8)
                    verticalPadding: Style.space(4)
                    enabled: root.localsend !== null
                    onClicked: root.closeForDestinationChooser()
                  }

                  PanelActionButton {
                    visible: !!(root.localsend && root.localsend.localDestination !== "")
                    iconText: "󰅖"
                    tooltipText: strings.t("settings.destination.resetTooltip")
                    foreground: root.dim
                    hoverColor: root.urgent
                    fontFamily: root.fontFamily
                    fontSize: Style.font.caption
                    onClicked: if (root.localsend) root.localsend.setLocalDestination("")
                  }
                }
              }
            }
          }

          Column {
            visible: root.localsend && root.localsend.incoming !== null
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: strings.t("incoming.title")
              foreground: root.urgent
              fontFamily: root.fontFamily
            }

            BorderSurface {
              width: parent.width
              implicitHeight: incomingContent.implicitHeight + Style.space(24)
              color: Style.selectedFillFor(root.urgent, root.urgent)
              borderSpec: Border.flat(root.urgent, 1)
              radius: Style.cornerRadius

              Column {
                id: incomingContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(12)
                spacing: Style.space(7)

                RowLayout {
                  width: parent.width
                  spacing: Style.space(10)

                  BorderSurface {
                    Layout.preferredWidth: Style.space(36)
                    Layout.preferredHeight: Style.space(36)
                    radius: Style.cornerRadius
                    color: Util.alpha(root.urgent, 0.16)
                    borderSpec: Border.flat(Util.alpha(root.urgent, 0.4), 1)

                    Text {
                      anchors.centerIn: parent
                      text: "󰇚"
                      color: root.urgent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.heading
                      textFormat: Text.PlainText
                    }
                  }

                  ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(1)

                    Text {
                      Layout.fillWidth: true
                      text: root.localsend && root.localsend.incoming
                        ? String(root.localsend.incoming.sender.alias || strings.t("devices.unknown"))
                        : strings.t("devices.unknown")
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.heading
                      font.bold: true
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                    }

                    Text {
                      Layout.fillWidth: true
                      text: {
                        if (!root.localsend || !root.localsend.incoming) return ""
                        var request = root.localsend.incoming
                        var files = request.files instanceof Array ? request.files.length : 0
                        if (request.messagePreview !== null && request.messagePreview !== undefined)
                          return strings.t("incoming.clipboardText")
                        return TextSafety.formatTemplate(
                          strings.tn("incoming.filesSummary", files),
                          [Commons.I18n.formatNumber(files), root.localsend.formatBytes(request.totalBytes)]
                        )
                      }
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                    }
                  }
                }

                BorderSurface {
                  visible: root.localsend && root.localsend.incoming && root.localsend.incoming.messagePreview !== null && root.localsend.incoming.messagePreview !== undefined
                  width: parent.width
                  implicitHeight: previewText.implicitHeight + Style.space(14)
                  radius: Style.cornerRadius
                  color: Util.alpha(Commons.Color.background, 0.45)
                  borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)

                  Text {
                    id: previewText
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(9)
                    anchors.rightMargin: Style.space(9)
                    text: parent.visible ? String(root.localsend.incoming.messagePreview || "") : ""
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                  }
                }

                Row {
                  width: parent.width
                  spacing: Style.space(8)

                  DecisionButton {
                    width: (parent.width - parent.spacing) / 2
                    iconText: "󰅖"
                    label: strings.t("incoming.decline")
                    foreground: root.urgent
                    enabled: root.localsend && !root.localsend.busy
                    onClicked: if (root.localsend && root.localsend.incoming) root.localsend.declineRequest(root.localsend.incoming.id)
                  }

                  DecisionButton {
                    width: (parent.width - parent.spacing) / 2
                    iconText: "󰄬"
                    label: strings.t("incoming.accept")
                    foreground: root.foreground
                    filled: true
                    enabled: root.localsend && !root.localsend.busy
                    onClicked: if (root.localsend && root.localsend.incoming) root.localsend.acceptRequest(root.localsend.incoming.id)
                  }
                }

                CursorSurface {
                  id: trustToggle

                  readonly property string fingerprint: root.localsend && root.localsend.incoming && root.localsend.incoming.sender
                    ? String(root.localsend.incoming.sender.fingerprint || "")
                    : ""
                  readonly property bool trusted: root.localsend ? root.localsend.isTrusted(fingerprint) : false

                  width: parent.width
                  implicitHeight: Style.space(28)
                  foreground: root.foreground
                  fill: Style.hoverFillFor(root.foreground, Commons.Color.accent)
                  hasCursor: root.isCursor("incoming:trust")
                  onHasCursorChanged: if (hasCursor && root._keyboardNav) root.revealItem(trustToggle)

                  RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(6)
                    anchors.rightMargin: Style.space(6)
                    spacing: Style.space(7)

                    Text {
                      text: trustToggle.trusted ? "󰒃" : "󰒄"
                      color: trustToggle.trusted ? Commons.Color.accent : root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      textFormat: Text.PlainText
                    }

                    Text {
                      Layout.fillWidth: true
                      text: strings.t("incoming.alwaysAccept")
                      color: trustToggle.trusted ? root.foreground : root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                    }
                  }

                  MouseArea {
                    id: trustMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.setCursor("incoming:trust", false)
                    onExited: if (!root._keyboardNav) root.clearCursor("incoming:trust")
                    onClicked: if (root.localsend) root.localsend.setTrusted(
                      trustToggle.fingerprint,
                      !trustToggle.trusted,
                      root.localsend.incoming && root.localsend.incoming.sender
                        ? String(root.localsend.incoming.sender.alias || "")
                        : ""
                    )
                  }
                }
              }
            }
          }

          PanelSeparator {
            foreground: root.foreground
          }

          Column {
            width: parent.width
            spacing: Style.space(9)

            PanelSectionHeader {
              text: strings.t("share.title")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Row {
              width: parent.width
              spacing: Style.space(8)

              ActionTile {
                width: (parent.width - parent.spacing * (root.actionTileCount - 1)) / root.actionTileCount
                iconText: "󰈔"
                shortcutHint: "F"
                label: strings.t("share.files")
                enabled: root.localsend && root.localsend.ready && !root.localsend.choosing
                selected: root.localsend && root.localsend.payloadSource === "files"
                onClicked: root.closeForChooser("files")
              }

              ActionTile {
                width: (parent.width - parent.spacing * (root.actionTileCount - 1)) / root.actionTileCount
                iconText: "󰉋"
                shortcutHint: "D"
                label: strings.t("share.folder")
                enabled: root.localsend && root.localsend.ready && !root.localsend.choosing
                selected: root.localsend && root.localsend.payloadSource === "folder"
                onClicked: root.closeForChooser("folder")
              }

              ActionTile {
                width: (parent.width - parent.spacing * (root.actionTileCount - 1)) / root.actionTileCount
                iconText: "󰅇"
                shortcutHint: "C"
                label: strings.t("share.clipboard")
                tooltipText: strings.t("share.clipboardTooltip")
                enabled: root.localsend && root.localsend.ready
                selected: root.localsend && String(root.localsend.payloadSource || "").indexOf("clipboard-") === 0
                onClicked: if (root.localsend) root.localsend.chooseClipboard()
              }

              ActionTile {
                visible: root.actionTileCount === 4
                width: (parent.width - parent.spacing * (root.actionTileCount - 1)) / root.actionTileCount
                iconText: "󰒊"
                label: strings.t("share.sendAgain")
                tooltipText: root.localsend && root.localsend.lastDeviceAlias !== ""
                  ? TextSafety.formatTemplate(
                    strings.t("share.sendAgainTooltip"),
                    [TextSafety.neutralizeMarkup(root.localsend.lastDeviceAlias, strings.t("devices.unknown"), 120)]
                  )
                  : ""
                enabled: root.localsend && root.localsend.ready && root.payloadReady
                onClicked: if (root.localsend) root.localsend.sendToLastDevice()
              }
            }

            BorderSurface {
              visible: root.payloadReady
              width: parent.width
              implicitHeight: payloadRow.implicitHeight + Style.space(14)
              color: Util.alpha(Commons.Color.accent, 0.14)
              borderSpec: Border.flat(Util.alpha(Commons.Color.accent, 0.45), 1)
              radius: Style.cornerRadius

              RowLayout {
                id: payloadRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(8)

                BorderSurface {
                  Layout.preferredWidth: Style.space(26)
                  Layout.preferredHeight: Style.space(26)
                  radius: Style.cornerRadius
                  color: Util.alpha(Commons.Color.accent, 0.2)
                  borderSpec: Border.none()

                  Text {
                    anchors.centerIn: parent
                    text: "󰒊"
                    color: Commons.Color.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    textFormat: Text.PlainText
                  }
                }

                Text {
                  Layout.fillWidth: true
                  text: root.localsend ? root.localsend.payloadLabel : ""
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideMiddle
                  textFormat: Text.PlainText
                }

                PanelActionButton {
                  iconText: "󰅖"
                  tooltipText: strings.t("share.clearTooltip")
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: root.localsend.clearPayload()
                }
              }
            }

            Text {
              width: parent.width
              text: root.payloadReady
                ? strings.t("share.hintReady")
                : strings.t("share.hintEmpty")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
            }
          }

          PanelSeparator {
            foreground: root.foreground
          }

          Column {
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: strings.t("devices.title")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            BorderSurface {
              visible: root.nearbyDevices.length === 0
              width: parent.width
              implicitHeight: emptyDevicesCol.implicitHeight + Style.space(22)
              radius: Style.cornerRadius
              color: Style.normalFillFor(root.foreground, Commons.Color.accent)
              borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)

              Column {
                id: emptyDevicesCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(12)
                spacing: Style.space(4)

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  text: root.localsend && root.localsend.ready
                    ? "󰤨"
                    : (root.localsend && !root.localsend.receiverEnabled ? "󰏤" : "󰑓")
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.heading
                  opacity: 0.8
                  textFormat: Text.PlainText
                }

                Text {
                  width: parent.width
                  text: root.localsend && root.localsend.ready
                    ? strings.t("devices.emptyReady")
                    : (root.localsend && !root.localsend.receiverEnabled
                      ? strings.t("devices.emptyPaused")
                      : strings.t("devices.emptyStarting"))
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  horizontalAlignment: Text.AlignHCenter
                  wrapMode: Text.WordWrap
                  textFormat: Text.PlainText
                }
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(5)

              Repeater {
                model: root.nearbyDevices

                DeviceRow {
                  required property var modelData
                  width: parent.width
                  device: modelData
                }
              }
            }
          }

          PanelSeparator {
            visible: root.visibleTransfers.length > 0
            foreground: root.foreground
          }

          Column {
            visible: root.visibleTransfers.length > 0
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: strings.t("activity.title")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Column {
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: root.visibleTransfers

                TransferRow {
                  required property var modelData
                  width: parent.width
                  transfer: modelData
                }
              }
            }
          }

          PanelSeparator {
            visible: root.recentHistory.length > 0
            foreground: root.foreground
          }

          Column {
            visible: root.recentHistory.length > 0
            width: parent.width
            spacing: Style.space(8)

            RowLayout {
              width: parent.width
              spacing: Style.space(6)

              PanelSectionHeader {
                Layout.fillWidth: true
                text: strings.t("history.title")
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              PanelActionButton {
                iconText: "󰅖"
                tooltipText: strings.t("history.clearTooltip")
                foreground: root.dim
                fontFamily: root.fontFamily
                onClicked: root.historyClearPending = !root.historyClearPending
              }
            }

            ConfirmPrompt {
              visible: root.historyClearPending
              width: parent.width
              promptText: strings.t("settings.clearHistory.confirm")
              confirmLabel: strings.t("settings.clearHistory.action")
              onCancelled: root.historyClearPending = false
              onConfirmed: {
                if (root.localsend) root.localsend.clearHistory()
                root.historyClearPending = false
              }
            }

            Column {
              width: parent.width
              spacing: Style.space(4)

              Repeater {
                model: root.recentHistory

                HistoryRow {
                  required property var modelData
                  width: parent.width
                  historyEntry: modelData
                }
              }
            }
          }

          RowLayout {
            visible: !!(root.localsend && root.localsend.daemon.destination)
            width: parent.width
            spacing: Style.space(5)

            Item { Layout.fillWidth: true }

            Text {
              text: "󰉋"
              color: Qt.darker(root.dim, 1.18)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              textFormat: Text.PlainText
            }

            Text {
              Layout.maximumWidth: Math.max(0, panelFlick.width - Style.space(32))
              text: visible ? strings.t("panel.saveFooter").arg(String(root.localsend.daemon.destination)) : ""
              color: Qt.darker(root.dim, 1.18)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideMiddle
              textFormat: Text.PlainText
            }

            Item { Layout.fillWidth: true }
          }
        }
      }
    }
  }

  component HeroIconButton: BorderSurface {
    id: heroBtn

    property string iconText: ""
    property string tooltipText: ""
    property bool selected: false
    property bool spinning: false
    signal clicked()

    readonly property bool hot: heroMouse.containsMouse && heroBtn.enabled

    implicitWidth: Style.space(28)
    implicitHeight: Style.space(28)
    radius: Style.cornerRadius
    color: heroBtn.selected
      ? Util.alpha(Commons.Color.accent, 0.16)
      : (heroMouse.pressed
        ? Style.pressedFillFor(root.foreground, Commons.Color.accent)
        : (hot ? Style.hoverFillFor(root.foreground, Commons.Color.accent) : "transparent"))
    borderSpec: heroBtn.selected
      ? Border.flat(Util.alpha(Commons.Color.accent, 0.55), 1)
      : (hot
        ? Border.controlSpec("hover-cursor", root.foreground, Commons.Color.accent)
        : Border.none())
    opacity: heroBtn.enabled ? 1.0 : 0.45
    scale: heroMouse.pressed ? 0.96 : 1.0

    Behavior on color { ColorAnimation { duration: Style.duration(60) } }
    Behavior on scale {
      NumberAnimation {
        duration: Style.duration(140)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    OpticalGlyph {
      id: heroGlyph
      anchors.centerIn: parent
      width: Style.space(18)
      height: Style.space(18)
      text: heroBtn.iconText
      fontFamily: root.fontFamily
      fontSize: Style.font.icon
      paintedSize: Style.space(14)
      color: heroBtn.selected
        ? Commons.Color.accent
        : (heroBtn.enabled ? root.foreground : root.dim)
      transformOrigin: Item.Center

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: Style.duration(900)
        loops: Animation.Infinite
        running: heroBtn.spinning && !Style.reduceMotion
        onRunningChanged: if (!running) heroGlyph.rotation = 0
      }
    }

    MouseArea {
      id: heroMouse
      anchors.fill: parent
      scale: 1 / heroBtn.scale
      hoverEnabled: true
      enabled: heroBtn.enabled
      cursorShape: heroBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: heroBtn.clicked()
    }

    PanelToolTip {
      visible: heroBtn.tooltipText !== "" && heroMouse.containsMouse
      text: heroBtn.tooltipText
      fontFamily: root.fontFamily
    }
  }

  component ActionTile: BorderSurface {
    id: tile

    property string iconText: ""
    property string label: ""
    property string shortcutHint: ""
    property string tooltipText: ""
    property bool selected: false
    signal clicked()

    readonly property bool hot: tileMouse.containsMouse && tile.enabled

    radius: Style.cornerRadius
    implicitHeight: Style.space(64)
    color: tile.selected
      ? Util.alpha(Commons.Color.accent, 0.16)
      : (tileMouse.pressed
        ? Style.pressedFillFor(root.foreground, Commons.Color.accent)
        : (hot
          ? Style.hoverFillFor(root.foreground, Commons.Color.accent)
          : Style.normalFillFor(root.foreground, Commons.Color.accent)))
    borderSpec: tile.selected
      ? Border.flat(Util.alpha(Commons.Color.accent, 0.6), 1)
      : Border.controlSpec(hot ? "hover-cursor" : "normal", root.foreground, Commons.Color.accent)
    opacity: tile.enabled ? 1.0 : 0.48
    scale: tileMouse.pressed ? 0.97 : 1.0

    Behavior on color { ColorAnimation { duration: Style.duration(60) } }
    Behavior on scale {
      NumberAnimation {
        duration: Style.duration(140)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    Text {
      visible: tile.shortcutHint !== "" && tile.enabled
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: Style.space(4)
      anchors.rightMargin: Style.space(6)
      text: tile.shortcutHint
      color: tile.selected ? Commons.Color.accent : root.dim
      opacity: tile.selected || tile.hot ? 0.85 : 0.45
      font.family: root.fontFamily
      font.pixelSize: Math.max(9, Style.font.caption - 2)
      font.bold: true
      textFormat: Text.PlainText
    }

    Column {
      anchors.centerIn: parent
      width: parent.width - Style.space(8)
      spacing: Style.space(4)

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.iconText
        color: tile.selected
          ? Commons.Color.accent
          : (tile.enabled ? root.foreground : root.dim)
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        textFormat: Text.PlainText

        Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      }

      Text {
        width: parent.width
        text: tile.label
        color: tile.enabled ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: tile.selected
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Math.max(9, Style.font.caption - 2)
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      scale: 1 / tile.scale
      hoverEnabled: true
      enabled: tile.enabled
      cursorShape: tile.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: tile.clicked()
    }

    PanelToolTip {
      visible: tile.tooltipText !== "" && tileMouse.containsMouse
      text: tile.tooltipText
      fontFamily: root.fontFamily
    }
  }

  component DecisionButton: Button {
    id: decision

    property string label: ""
    property bool filled: false

    implicitHeight: Style.space(36)
    text: decision.label
    accent: Commons.Color.accent
    selected: decision.filled
    bordered: true
    fontFamily: root.fontFamily
    fontSize: Style.font.body
    iconSize: Style.font.body
    verticalPadding: Style.space(6)
    horizontalPadding: Style.space(10)
    opacity: enabled ? 1.0 : 0.45
  }

  component DeviceRow: CursorSurface {
    id: deviceRow

    property var device: null
    readonly property string fingerprint: device ? String(device.fingerprint || "") : ""
    readonly property bool trusted: !!(fingerprint !== "" && root.localsend && root.localsend.trustedFingerprints && root.localsend.isTrusted(fingerprint))
    readonly property string alias: device ? String(device.alias || strings.t("devices.unknown")) : strings.t("devices.unknown")
    readonly property string subtitle: {
      if (!device) return ""
      var parts = []
      if (device.model) parts.push(String(device.model))
      if (device.type) parts.push(root.deviceTypeLabel(device.type))
      if (parts.length === 0 && device.address) parts.push(String(device.address.host || ""))
      return parts.join("  /  ")
    }

    readonly property string cursorId: "device:" + fingerprint
    foreground: root.foreground
    fill: Style.hoverFillFor(root.foreground, Commons.Color.accent)
    hasCursor: deviceMouse.enabled && root.isCursor(cursorId)
    onHasCursorChanged: if (hasCursor && root._keyboardNav) root.revealItem(deviceRow)
    implicitHeight: Style.space(56)

    MouseArea {
      id: deviceMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: root.payloadReady && root.localsend && !root.localsend.busy
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onEntered: if (enabled) root.setCursor(deviceRow.cursorId, false)
      onExited: if (!root._keyboardNav) root.clearCursor(deviceRow.cursorId)
      onClicked: if (deviceRow.device) root.localsend.sendToDevice(deviceRow.device.fingerprint)
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(10)

      BorderSurface {
        Layout.preferredWidth: Style.space(34)
        Layout.preferredHeight: Style.space(34)
        radius: Style.cornerRadius
        color: root.payloadReady
          ? Util.alpha(Commons.Color.accent, 0.16)
          : Style.normalFillFor(root.foreground, Commons.Color.accent)
        borderSpec: root.payloadReady
          ? Border.flat(Util.alpha(Commons.Color.accent, 0.4), 1)
          : Border.controlSpec("normal", root.foreground, Commons.Color.accent)

        Text {
          anchors.centerIn: parent
          text: root.deviceGlyph(deviceRow.device ? deviceRow.device.type : "")
          color: root.payloadReady ? Commons.Color.accent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.heading
          textFormat: Text.PlainText
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          text: deviceRow.alias
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: root.payloadReady
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }

        Text {
          Layout.fillWidth: true
          text: deviceRow.subtitle
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }
      }

      PanelActionButton {
        visible: deviceRow.fingerprint !== ""
        iconText: deviceRow.trusted ? "󰒃" : "󰒄"
        tooltipText: deviceRow.trusted
          ? strings.t("devices.trustRevokeTooltip")
          : strings.t("devices.trustEnableTooltip")
        foreground: deviceRow.trusted ? Commons.Color.accent : root.dim
        outlined: deviceRow.trusted
        fontFamily: root.fontFamily
        fontSize: Style.font.bodySmall
        onClicked: if (root.localsend && deviceRow.fingerprint !== "") root.localsend.setTrusted(deviceRow.fingerprint, !deviceRow.trusted, deviceRow.alias)
      }

      BorderSurface {
        implicitWidth: sendLabel.implicitWidth + Style.space(16)
        implicitHeight: Style.space(26)
        color: root.payloadReady
          ? (deviceRow.hasCursor ? Util.alpha(Commons.Color.accent, 0.28) : Util.alpha(Commons.Color.accent, 0.16))
          : "transparent"
        borderSpec: root.payloadReady
          ? Border.flat(Util.alpha(Commons.Color.accent, 0.55), 1)
          : Border.controlSpec("normal", root.dim, Commons.Color.accent)
        radius: Style.cornerRadius

        Behavior on color { ColorAnimation { duration: Style.duration(120) } }

        Text {
          id: sendLabel
          anchors.centerIn: parent
          text: root.payloadReady ? strings.t("devices.badgeSend") : strings.t("devices.badgeSelect")
          color: root.payloadReady ? Commons.Color.accent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: Commons.I18n.letterSpacing(0.8)
          textFormat: Text.PlainText
        }
      }
    }
  }

  component HistoryRow: CursorSurface {
    id: historyRow

    property var historyEntry: null
    readonly property string entryState: historyEntry ? String(historyEntry.state || "") : ""
    readonly property bool completed: entryState === "completed" || (entryState === "" && historyEntry && historyEntry.ok !== false)
    readonly property bool failed: historyEntry && (historyEntry.ok === false || entryState === "failed" || entryState === "declined")
    readonly property bool incomingDir: !!(historyEntry && String(historyEntry.direction || "") === "in")
    readonly property bool canOpen: !!(historyEntry
      && incomingDir
      && entryState === "completed"
      && String(historyEntry.path || "") !== "")
    readonly property color badgeColor: failed
      ? root.urgent
      : (completed ? Commons.Color.accent : root.dim)

    readonly property string cursorId: "history:" + (historyEntry ? String(historyEntry.id || "") : "")
    foreground: root.foreground
    fill: canOpen ? Style.hoverFillFor(root.foreground, Commons.Color.accent) : "transparent"
    hasCursor: canOpen && root.isCursor(cursorId)
    onHasCursorChanged: if (hasCursor && root._keyboardNav) root.revealItem(historyRow)
    implicitHeight: Style.space(50)

    MouseArea {
      id: historyMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: historyRow.canOpen
      cursorShape: historyRow.canOpen ? Qt.PointingHandCursor : Qt.ArrowCursor
      onEntered: if (enabled) root.setCursor(historyRow.cursorId, false)
      onExited: if (!root._keyboardNav) root.clearCursor(historyRow.cursorId)
      onClicked: if (root.localsend && historyRow.canOpen) root.localsend.openPath(historyRow.historyEntry.path)
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(9)

      BorderSurface {
        Layout.preferredWidth: Style.space(28)
        Layout.preferredHeight: Style.space(28)
        radius: Style.cornerRadius
        color: Util.alpha(historyRow.badgeColor, historyRow.failed ? 0.14 : 0.1)
        borderSpec: Border.none()

        Text {
          anchors.centerIn: parent
          text: historyRow.incomingDir ? "󰁅" : "󰁝"
          color: historyRow.badgeColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          textFormat: Text.PlainText
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          text: root.historyTitle(historyRow.historyEntry)
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideMiddle
          textFormat: Text.PlainText
        }

        Text {
          Layout.fillWidth: true
          text: root.historyMeta(historyRow.historyEntry)
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }
      }

      Text {
        visible: historyRow.canOpen && historyRow.hasCursor
        text: "󰏌"
        color: Commons.Color.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        textFormat: Text.PlainText
      }

      BorderSurface {
        implicitWidth: histStateLabel.implicitWidth + Style.space(12)
        implicitHeight: Style.space(22)
        radius: Style.cornerRadius
        color: Util.alpha(historyRow.badgeColor, historyRow.failed ? 0.14 : 0.1)
        borderSpec: Border.flat(Util.alpha(historyRow.badgeColor, historyRow.failed ? 0.45 : 0.25), 1)

        Text {
          id: histStateLabel
          anchors.centerIn: parent
          text: root.historyState(historyRow.historyEntry)
          color: historyRow.badgeColor
          font.family: root.fontFamily
          font.pixelSize: Math.max(9, Style.font.caption - 1)
          font.bold: true
          font.letterSpacing: Commons.I18n.letterSpacing(0.5)
          textFormat: Text.PlainText
        }
      }
    }
  }

  component SettingRow: CursorSurface {
    id: settingRow

    property string settingKey: ""
    property string iconText: "󰒓"
    property string label: ""
    property string detail: ""
    property bool checked: false
    signal toggled()

    readonly property string cursorId: "setting:" + settingKey
    foreground: root.foreground
    fill: Style.hoverFillFor(root.foreground, Commons.Color.accent)
    hasCursor: root.isCursor(cursorId)
    onHasCursorChanged: if (hasCursor && root._keyboardNav) root.revealItem(settingRow)
    implicitHeight: Style.space(48)
    opacity: enabled ? 1.0 : 0.55

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(9)

      Text {
        text: settingRow.iconText
        color: settingRow.checked ? Commons.Color.accent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        textFormat: Text.PlainText

        Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          text: settingRow.label
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }

        Text {
          visible: settingRow.detail !== ""
          Layout.fillWidth: true
          text: settingRow.detail
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }
      }

      ToggleSwitch {
        checked: settingRow.checked
        interactive: false
        cursorRing: false
        foreground: root.foreground
        accent: Commons.Color.accent
        trackHeight: Math.max(18, Style.space(20))
      }
    }

    MouseArea {
      id: settingMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: settingRow.enabled && !!root.localsend
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onEntered: if (enabled) root.setCursor(settingRow.cursorId, false)
      onExited: if (!root._keyboardNav) root.clearCursor(settingRow.cursorId)
      onClicked: settingRow.toggled()
    }
  }

  component ConfirmPrompt: BorderSurface {
    id: confirmPrompt

    property string promptText: ""
    property string confirmLabel: strings.t("common.confirm")
    signal cancelled()
    signal confirmed()

    color: Util.alpha(root.urgent, 0.14)
    borderSpec: Border.flat(Util.alpha(root.urgent, 0.55), 1)
    radius: Style.cornerRadius
    implicitHeight: confirmCol.implicitHeight + Style.space(16)

    Column {
      id: confirmCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      Text {
        width: parent.width
        text: confirmPrompt.promptText
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
      }

      RowLayout {
        width: parent.width
        spacing: Style.space(6)

        Button {
          Layout.fillWidth: true
          implicitHeight: Style.space(28)
          text: strings.t("common.cancel")
          foreground: root.foreground
          accent: Commons.Color.accent
          bordered: true
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          verticalPadding: Style.space(4)
          onClicked: confirmPrompt.cancelled()
        }

        Button {
          Layout.fillWidth: true
          implicitHeight: Style.space(28)
          text: confirmPrompt.confirmLabel
          foreground: root.urgent
          accent: root.urgent
          selected: true
          bordered: true
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          verticalPadding: Style.space(4)
          onClicked: confirmPrompt.confirmed()
        }
      }
    }
  }

  component SettingActionRow: CursorSurface {
    id: settingActionRow

    property string actionKey: ""
    property string label: ""
    property string detail: ""
    property string actionLabel: ""
    signal clicked()

    foreground: root.foreground
    fill: Style.hoverFillFor(root.foreground, Commons.Color.accent)
    hasCursor: actionKey !== "" && root.isCursor(actionKey)
    onHasCursorChanged: if (hasCursor && root._keyboardNav) root.revealItem(settingActionRow)
    implicitHeight: Style.space(48)
    opacity: enabled ? 1.0 : 0.55

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(9)

      Text {
        text: "󰆴"
        color: settingActionRow.enabled ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        textFormat: Text.PlainText
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          text: settingActionRow.label
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }

        Text {
          visible: settingActionRow.detail !== ""
          Layout.fillWidth: true
          text: settingActionRow.detail
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          textFormat: Text.PlainText
        }
      }

      BorderSurface {
        implicitWidth: actionText.implicitWidth + Style.space(14)
        implicitHeight: Style.space(24)
        color: settingActionRow.hasCursor && settingActionRow.enabled ? Util.alpha(root.urgent, 0.14) : "transparent"
        borderSpec: settingActionRow.enabled
          ? Border.flat(Util.alpha(root.urgent, 0.55), 1)
          : Border.none()
        radius: Style.cornerRadius

        Behavior on color { ColorAnimation { duration: Style.duration(120) } }

        Text {
          id: actionText
          anchors.centerIn: parent
          text: settingActionRow.actionLabel
          color: settingActionRow.enabled ? root.urgent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: Commons.I18n.letterSpacing(0.6)
          textFormat: Text.PlainText
        }
      }
    }

    MouseArea {
      id: actionMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: settingActionRow.enabled && !!root.localsend
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onEntered: if (enabled && settingActionRow.actionKey !== "") root.setCursor(settingActionRow.actionKey, false)
      onExited: if (!root._keyboardNav) root.clearCursor(settingActionRow.actionKey)
      onClicked: settingActionRow.clicked()
    }
  }

  component TransferRow: BorderSurface {
    id: transferRow

    property var transfer: null
    readonly property bool active: root.isTransferActive(transfer)
    readonly property real progress: root.transferProgress(transfer)
    readonly property int progressPercent: Math.round(progress * 100)
    readonly property bool failed: transfer && (String(transfer.state || "") === "failed" || String(transfer.state || "") === "declined")
    readonly property bool incomingDir: !!(transfer && String(transfer.direction || "") === "incoming")
    readonly property color tintColor: failed
      ? root.urgent
      : (active || String(transfer && transfer.state || "") === "completed" ? Commons.Color.accent : root.dim)

    radius: Style.cornerRadius
    color: Style.normalFillFor(root.foreground, Commons.Color.accent)
    borderSpec: active
      ? Border.flat(Util.alpha(Commons.Color.accent, 0.4), 1)
      : Border.controlSpec("normal", root.foreground, Commons.Color.accent)
    implicitHeight: transferBody.implicitHeight + Style.space(18)

    Column {
      id: transferBody
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(9)
      anchors.rightMargin: Style.space(9)
      spacing: Style.space(6)

      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        BorderSurface {
          Layout.preferredWidth: Style.space(28)
          Layout.preferredHeight: Style.space(28)
          radius: Style.cornerRadius
          color: Util.alpha(transferRow.tintColor, 0.14)
          borderSpec: Border.none()

          Text {
            anchors.centerIn: parent
            text: transferRow.incomingDir ? "󰁅" : "󰁝"
            color: transferRow.tintColor
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            textFormat: Text.PlainText
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.space(1)

          Text {
            Layout.fillWidth: true
            text: root.transferTitle(transferRow.transfer)
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
          }

          Text {
            Layout.fillWidth: true
            text: root.transferMeta(transferRow.transfer)
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            textFormat: Text.PlainText
          }
        }

        BorderSurface {
          implicitWidth: stateText.implicitWidth + Style.space(12)
          implicitHeight: Style.space(22)
          radius: Style.cornerRadius
          color: Util.alpha(transferRow.tintColor, 0.14)
          borderSpec: Border.flat(Util.alpha(transferRow.tintColor, 0.35), 1)

          Text {
            id: stateText
            anchors.centerIn: parent
            text: transferRow.active && String(transfer && transfer.state || "") === "transferring"
              ? Commons.I18n.formatNumber(transferRow.progressPercent) + "%"
              : root.stateLabel(transfer ? transfer.state : "")
            color: transferRow.tintColor
            font.family: root.fontFamily
            font.pixelSize: Math.max(9, Style.font.caption - 1)
            font.bold: true
            font.letterSpacing: Commons.I18n.letterSpacing(0.5)
            textFormat: Text.PlainText
          }
        }

        PanelActionButton {
          visible: transferRow.active
          iconText: "󰜺"
          tooltipText: strings.t("activity.cancelTooltip")
          foreground: root.foreground
          hoverColor: root.urgent
          fontFamily: root.fontFamily
          enabled: root.localsend && !root.localsend.busy && transfer && String(transfer.state || "") !== "cancelling"
          onClicked: if (transferRow.transfer) root.localsend.cancelTransfer(transferRow.transfer.id)
        }
      }

      Rectangle {
        visible: transferRow.active || transferRow.progress > 0
        width: parent.width
        height: Style.space(4)
        radius: height / 2
        color: Util.alpha(root.foreground, 0.14)

        Rectangle {
          width: parent.width * transferRow.progress
          height: parent.height
          radius: parent.radius
          color: transferRow.failed ? root.urgent : Commons.Color.accent
          Behavior on width { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        }
      }
    }
  }
}
