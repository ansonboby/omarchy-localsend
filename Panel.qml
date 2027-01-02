import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root

  moduleName: "anson.localsend"
  ipcTarget: "anson.localsend"
  manageIpc: false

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

  function deviceGlyph(type) {
    var value = String(type || "")
    if (value === "mobile") return "󰄜"
    if (value === "desktop") return "󰍹"
    if (value === "web") return "󰖟"
    if (value === "server") return "󰒋"
    return "󰇄"
  }

  function stateLabel(state) {
    var value = String(state || "")
    if (value === "preparing") return "WAITING"
    if (value === "transferring") return "TRANSFERRING"
    if (value === "cancelling") return "CANCELLING"
    if (value === "completed") return "COMPLETE"
    if (value === "declined") return "DECLINED"
    if (value === "cancelled") return "CANCELLED"
    if (value === "failed") return "FAILED"
    return value.toUpperCase()
  }

  function transferTitle(transfer) {
    if (!transfer) return "Transfer"
    var files = transfer.files instanceof Array ? transfer.files : []
    var count = Number(transfer.fileCount || files.length || 0)
    if (count === 1 && files.length > 0) return String(files[0].name || "1 item")
    return count + (count === 1 ? " item" : " items")
  }

  function formatEta(seconds) {
    if (!isFinite(seconds) || seconds < 1) return ""
    var total = Math.ceil(seconds)
    return total >= 60
      ? Math.floor(total / 60) + "m " + (total % 60) + "s left"
      : total + "s left"
  }

  function transferMeta(transfer) {
    if (!transfer) return ""
    var direction = String(transfer.direction || "") === "incoming" ? "FROM " : "TO "
    var alias = transfer.peer ? String(transfer.peer.alias || "Unknown device") : "Unknown device"
    var meta = direction + alias + "  /  " + (localsend ? localsend.formatBytes(transfer.totalBytes) : "")
    if (localsend && transfer.id && localsend.transferRates) {
      var rate = localsend.transferRates[String(transfer.id)]
      if (rate) {
        var bits = [localsend.formatBytes(rate.speed) + "/s"]
        var eta = formatEta(rate.eta)
        if (eta !== "") bits.push(eta)
        meta += "  /  " + bits.join("  ·  ")
      }
    }
    return meta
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
    return entry ? String(entry.name || "item") : "Transfer"
  }

  function historyMeta(entry) {
    if (!entry) return ""
    var direction = String(entry.direction || "out") === "in" ? "FROM" : "TO"
    var peer = entry.peer && String(entry.peer) !== "" ? String(entry.peer) : "unknown device"
    return direction + " " + peer + "  /  " + relativeTime(Number(entry.at || 0))
  }

  function relativeTime(epochMs) {
    var ms = Date.now() - Number(epochMs || 0)
    if (!isFinite(ms) || ms <= 0) return "just now"
    var minutes = Math.floor(ms / 60000)
    if (minutes < 1) return "just now"
    if (minutes < 60) return minutes + "m ago"
    var hours = Math.floor(minutes / 60)
    if (hours < 24) return hours + "h ago"
    var days = Math.floor(hours / 24)
    if (days < 7) return days + "d ago"
    var date = new Date(Number(epochMs))
    return date.getFullYear() + "-" + ("0" + (date.getMonth() + 1)).slice(-2) + "-" + ("0" + date.getDate()).slice(-2)
  }

  function historyState(entry) {
    var value = entry ? String(entry.state || "") : ""
    if (value === "") return entry && entry.ok === false ? "FAILED" : "DONE"
    return stateLabel(value)
  }

  onOpenedChanged: {
    if (localsend) localsend.panelOpen = opened
    if (opened) {
      if (localsend) localsend.queueSnapshot()
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    } else {
      forgetPending = false
      clearPending = false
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
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: contentColumn
          width: panelFlick.width
          spacing: Style.space(12)

          PanelHero {
            width: parent.width
            title: root.localsend && root.localsend.daemon.alias
              ? String(root.localsend.daemon.alias)
              : "LocalSend"
            meta: root.localsend && root.localsend.ready
              ? "RECEIVER READY"
              : (root.localsend && root.localsend.appMode
                ? "APP RUNNING"
                : (root.localsend ? String(root.localsend.phase || "STARTING").toUpperCase() : "STARTING"))
            detail: root.localsend ? root.localsend.onlineDeviceCount + " NEARBY" : "0 NEARBY"
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.localsend && root.localsend.ready ? 1.0 : 0.48
            iconComponent: Component {
              LocalSendIcon {
                iconSize: Style.space(54)
                color: root.foreground
              }
            }
            trailingControl: Component {
              Row {
                spacing: Style.space(6)
                PanelActionButton {
                  iconText: root.localsend && root.localsend.daemon.refreshing ? "󰑓" : "󰑐"
                  tooltipText: "Refresh nearby devices"
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  enabled: root.localsend && root.localsend.ready && !root.localsend.busy
                  onClicked: root.localsend.refresh()
                }
                PanelActionButton {
                  iconText: "󰒓"
                  tooltipText: root.settingsOpen ? "Hide panel settings" : "Panel settings"
                  foreground: root.foreground
                  outlined: root.settingsOpen
                  fontFamily: root.fontFamily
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

          Text {
            visible: root.localsend && (root.localsend.actionStatus !== "" || root.localsend.lastError !== "")
            width: parent.width
            text: root.localsend
              ? (root.localsend.actionStatus !== "" ? root.localsend.actionStatus : root.localsend.lastError)
              : ""
            color: root.localsend && root.localsend.actionStatus !== "" ? root.dim : root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
          }

          Text {
            visible: root.localsend && root.localsend.appMode
            width: parent.width
            text: "The LocalSend app is running — it owns port 53317. This receiver hands off to it and resumes when the app closes."
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
          }

          PanelSeparator {
            visible: root.settingsOpen
            foreground: root.foreground
          }

          Column {
            visible: root.settingsOpen
            width: parent.width
            spacing: Style.space(7)

            PanelSectionHeader {
              text: "SETTINGS"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Column {
              width: parent.width
              spacing: Style.space(3)

              PanelSectionHeader {
                text: "RECEIVER"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SettingRow {
                width: parent.width
                settingKey: "receiver"
                label: "Receiver"
                detail: root.localsend && root.localsend.appMode
                  ? "LocalSend app is running — receiver handed off"
                  : (root.localsend && root.localsend.ready
                    ? "Listening for nearby devices"
                    : (root.localsend && root.localsend.receiverEnabled ? "Starting…" : "Paused"))
                checked: !!(root.localsend && root.localsend.receiverEnabled)
                onToggled: if (root.localsend) root.localsend.setSetting(settingKey, !checked)
              }

              PanelSectionHeader {
                text: "PRIVACY & TRUST"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SettingRow {
                width: parent.width
                settingKey: "banner"
                label: "Incoming offer banner"
                detail: "Top-right Accept / Decline card"
                checked: !!(root.localsend && root.localsend.bannerEnabled)
                onToggled: if (root.localsend) root.localsend.setSetting(settingKey, !checked)
              }

              SettingRow {
                width: parent.width
                settingKey: "autoAccept"
                label: "Auto-accept trusted devices"
                detail: (root.localsend && root.localsend.trustedFingerprints ? root.localsend.trustedFingerprints.length : 0) + " trusted device(s)"
                checked: !!(root.localsend && root.localsend.autoAcceptEnabled)
                onToggled: if (root.localsend) root.localsend.setSetting(settingKey, !checked)
              }

              Column {
                width: parent.width
                visible: root.localsend && root.localsend.trustedFingerprints && root.localsend.trustedFingerprints.length > 0
                spacing: Style.space(3)

                PanelSectionHeader {
                  text: "TRUSTED DEVICES"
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
                      anchors.leftMargin: Style.space(10)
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
                        tooltipText: "Remove this trusted device"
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
                  label: "Forget all trusted devices"
                  detail: "Remove every saved fingerprint"
                  actionLabel: "FORGET ALL"
                  enabled: !!(root.localsend && root.localsend.trustedFingerprints && root.localsend.trustedFingerprints.length > 0)
                  onClicked: root.forgetPending = true
                }

                ConfirmPrompt {
                  visible: root.forgetPending
                  width: parent.width
                  promptText: "Remove every saved trusted device?"
                  confirmLabel: "FORGET ALL"
                  onCancelled: root.forgetPending = false
                  onConfirmed: {
                    if (root.localsend) root.localsend.clearTrustedDevices()
                    root.forgetPending = false
                  }
                }
              }

              PanelSectionHeader {
                text: "DATA & HISTORY"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SettingRow {
                width: parent.width
                settingKey: "saveHistory"
                label: "Save transfer history"
                detail: "Keep recent transfers after a restart"
                checked: !!(root.localsend && root.localsend.saveHistory)
                onToggled: if (root.localsend) root.localsend.setSetting(settingKey, !checked)
              }

              SettingActionRow {
                visible: !root.clearPending
                width: parent.width
                label: "Clear transfer history"
                detail: "Remove all saved transfer records"
                actionLabel: "CLEAR"
                enabled: !!(root.localsend && root.localsend.history && root.localsend.history.length > 0)
                onClicked: root.clearPending = true
              }

              ConfirmPrompt {
                visible: root.clearPending
                width: parent.width
                promptText: "Clear all saved transfer records?"
                confirmLabel: "CLEAR"
                onCancelled: root.clearPending = false
                onConfirmed: {
                  if (root.localsend) root.localsend.clearHistory()
                  root.clearPending = false
                }
              }

              PanelSectionHeader {
                text: "DEVICE"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Item {
                width: parent.width
                implicitHeight: Math.max(Style.space(34), aliasRow.implicitHeight)

                RowLayout {
                  id: aliasRow
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(8)
                  spacing: Style.space(8)

                  Text {
                    Layout.preferredWidth: Style.space(82)
                    text: "Alias"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    textFormat: Text.PlainText
                  }

                  TextField {
                    id: aliasField
                    Layout.fillWidth: true
                    foreground: root.foreground
                    accent: Commons.Color.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    verticalPadding: Style.space(4)
                    placeholderText: root.localsend && root.localsend.settingsAlias !== ""
                      ? String(root.localsend.settingsAlias)
                      : "LocalSend app name"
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
                    tooltipText: "Reset alias to default"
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
                implicitHeight: Math.max(Style.space(34), destRow.implicitHeight)

                RowLayout {
                  id: destRow
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(8)
                  spacing: Style.space(8)

                  Text {
                    Layout.preferredWidth: Style.space(82)
                    text: "Destination"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    textFormat: Text.PlainText
                  }

                  Text {
                    Layout.fillWidth: true
                    text: root.localsend && root.localsend.resolvedDestination !== ""
                      ? String(root.localsend.resolvedDestination)
                      : "(default Downloads)"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    elide: Text.ElideMiddle
                    textFormat: Text.PlainText
                  }

                  BorderSurface {
                    implicitWidth: chooseDestLabel.implicitWidth + Style.space(14)
                    implicitHeight: Style.space(26)
                    color: chooseDestMouse.containsMouse ? Style.hoverFillFor(root.foreground, Commons.Color.accent) : "transparent"
                    borderSpec: Border.controlSpec(chooseDestMouse.containsMouse ? "hover-cursor" : "normal", root.foreground, Commons.Color.accent)
                    radius: Style.cornerRadius

                    Text {
                      id: chooseDestLabel
                      anchors.centerIn: parent
                      text: "CHOOSE"
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      font.letterSpacing: 0.6
                      textFormat: Text.PlainText
                    }

                    MouseArea {
                      id: chooseDestMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      enabled: root.localsend !== null
                      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                      onClicked: root.closeForDestinationChooser()
                    }
                  }

                  PanelActionButton {
                    visible: !!(root.localsend && root.localsend.localDestination !== "")
                    iconText: "󰅖"
                    tooltipText: "Reset destination to default"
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
              text: "INCOMING REQUEST"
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
                  spacing: Style.space(9)

                  Text {
                    text: "󰇚"
                    color: root.urgent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.heading
                  }

                  ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(1)

                    Text {
                      Layout.fillWidth: true
                      text: root.localsend && root.localsend.incoming
                        ? String(root.localsend.incoming.sender.alias || "Unknown device")
                        : "Unknown device"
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
                        return request.messagePreview !== null && request.messagePreview !== undefined
                          ? "Wants to share clipboard text"
                          : files + (files === 1 ? " file" : " files") + "  /  " + root.localsend.formatBytes(request.totalBytes)
                      }
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                    }
                  }
                }

                Text {
                  visible: root.localsend && root.localsend.incoming && root.localsend.incoming.messagePreview !== null && root.localsend.incoming.messagePreview !== undefined
                  width: parent.width
                  text: visible ? String(root.localsend.incoming.messagePreview || "") : ""
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  wrapMode: Text.Wrap
                  maximumLineCount: 4
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                }

                Row {
                  width: parent.width
                  spacing: Style.space(8)

                  DecisionButton {
                    width: (parent.width - parent.spacing) / 2
                    label: "Decline"
                    foreground: root.urgent
                    enabled: root.localsend && !root.localsend.busy
                    onClicked: if (root.localsend && root.localsend.incoming) root.localsend.declineRequest(root.localsend.incoming.id)
                  }

                  DecisionButton {
                    width: (parent.width - parent.spacing) / 2
                    label: "Accept"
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
                  implicitHeight: Style.space(24)
                  foreground: root.foreground

                  RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    spacing: Style.space(6)

                    Text {
                      text: trustToggle.trusted ? "󰄯" : "󰄰"
                      color: trustToggle.trusted ? root.foreground : root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                    }

                    Text {
                      Layout.fillWidth: true
                      text: "Always accept from this device"
                      color: trustToggle.trusted ? root.foreground : root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                    }
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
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
              text: "CHOOSE WHAT TO SHARE"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Row {
              width: parent.width
              spacing: Style.space(7)

              ActionTile {
                width: (parent.width - parent.spacing * (root.actionTileCount - 1)) / root.actionTileCount
                iconText: "󰈔"
                label: "Files"
                enabled: root.localsend && root.localsend.ready && !root.localsend.choosing
                selected: root.localsend && root.localsend.payloadKind === "files" && root.localsend.selectedPaths.length > 1
                onClicked: root.closeForChooser("files")
              }

              ActionTile {
                width: (parent.width - parent.spacing * (root.actionTileCount - 1)) / root.actionTileCount
                iconText: "󰉋"
                label: "Folder"
                enabled: root.localsend && root.localsend.ready && !root.localsend.choosing
                selected: root.localsend && root.localsend.payloadKind === "files" && root.localsend.selectedPaths.length === 1 && String(root.localsend.payloadLabel).indexOf("Folder:") === 0
                onClicked: root.closeForChooser("folder")
              }

              ActionTile {
                width: (parent.width - parent.spacing * (root.actionTileCount - 1)) / root.actionTileCount
                iconText: "󰅇"
                label: "Clipboard"
                enabled: root.localsend && root.localsend.ready
                selected: root.localsend && root.localsend.payloadKind === "clipboard"
                onClicked: if (root.localsend) root.localsend.chooseClipboard()
              }

              ActionTile {
                visible: root.actionTileCount === 4
                width: (parent.width - parent.spacing * (root.actionTileCount - 1)) / root.actionTileCount
                iconText: "󰒊"
                label: "Send again"
                enabled: root.localsend && root.localsend.ready && root.payloadReady
                onClicked: if (root.localsend) root.localsend.sendClipboardToLastDevice()
              }
            }

            BorderSurface {
              visible: root.payloadReady
              width: parent.width
              implicitHeight: payloadRow.implicitHeight + Style.space(14)
              color: Style.selectedFillFor(root.foreground, Commons.Color.accent)
              borderSpec: Border.controlSpec("normal", root.foreground, Commons.Color.accent)
              radius: Style.cornerRadius

              RowLayout {
                id: payloadRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(7)
                spacing: Style.space(8)

                Text {
                  text: "󰒊"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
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
                  tooltipText: "Clear selection"
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  onClicked: root.localsend.clearPayload()
                }
              }
            }

            Text {
              width: parent.width
              text: root.payloadReady
                ? "Select a nearby device to send now."
                : "Pick files, a folder, or the clipboard first."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              horizontalAlignment: Text.AlignHCenter
            }
          }

          PanelSeparator {
            foreground: root.foreground
          }

          Column {
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              text: "NEARBY DEVICES"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Text {
              visible: root.nearbyDevices.length === 0
              width: parent.width
              text: root.localsend && root.localsend.ready
                ? "No nearby devices found."
                : (root.localsend && !root.localsend.receiverEnabled
                  ? "Receiver is paused."
                  : "Starting the LocalSend receiver...")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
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
              text: "ACTIVITY"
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

          Column {
            visible: root.recentHistory.length > 0
            width: parent.width
            spacing: Style.space(8)

            Row {
              width: parent.width

              PanelSectionHeader {
                text: "RECENT TRANSFERS"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              PanelActionButton {
                iconText: "󰅖"
                tooltipText: "Clear history"
                foreground: root.dim
                fontFamily: root.fontFamily
                onClicked: if (root.localsend) root.localsend.clearHistory()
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



          Text {
            visible: !!(root.localsend && root.localsend.daemon.destination)
            width: parent.width
            text: visible ? "Incoming files save to " + String(root.localsend.daemon.destination) : ""
            color: Qt.darker(root.dim, 1.18)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
          }
        }
      }
    }
  }

  component ActionTile: CursorSurface {
    id: tile

    property string iconText: ""
    property string label: ""
    property bool selected: false
    signal clicked()

    foreground: root.foreground
    current: selected
    fill: Style.hoverFillFor(root.foreground, Commons.Color.accent)
    currentFill: Style.selectedFillFor(root.foreground, Commons.Color.accent)
    implicitHeight: Style.space(62)

    Column {
      anchors.centerIn: parent
      spacing: Style.space(4)

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.iconText
        color: tile.enabled ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.label
        color: tile.enabled ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: tile.selected
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      enabled: tile.enabled
      cursorShape: tile.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: tile.clicked()
    }
  }

  component DecisionButton: BorderSurface {
    id: decision

    property string label: ""
    property color foreground: root.foreground
    property bool filled: false
    signal clicked()

    implicitHeight: Style.space(36)
    color: filled
      ? (mouse.containsMouse ? Style.focusFillFor(foreground, Commons.Color.accent) : Style.selectedFillFor(foreground, Commons.Color.accent))
      : (mouse.containsMouse ? Style.hoverFillFor(foreground, Commons.Color.accent) : "transparent")
    borderSpec: Border.controlSpec(mouse.containsMouse ? "hover-cursor" : "normal", foreground, Commons.Color.accent)
    radius: Style.cornerRadius
    opacity: enabled ? 1.0 : 0.45

    Text {
      anchors.centerIn: parent
      text: decision.label
      color: decision.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
    }

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: decision.enabled
      cursorShape: decision.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: decision.clicked()
    }
  }

  component DeviceRow: CursorSurface {
    id: deviceRow

    property var device: null
    readonly property string fingerprint: device ? String(device.fingerprint || "") : ""
    readonly property bool trusted: !!(fingerprint !== "" && root.localsend && root.localsend.trustedFingerprints && root.localsend.isTrusted(fingerprint))
    readonly property string alias: device ? String(device.alias || "Unknown device") : "Unknown device"
    readonly property string subtitle: {
      if (!device) return ""
      var parts = []
      if (device.model) parts.push(String(device.model))
      if (device.type) parts.push(String(device.type).toUpperCase())
      if (parts.length === 0 && device.address) parts.push(String(device.address.host || ""))
      return parts.join("  /  ")
    }

    foreground: root.foreground
    fill: Style.hoverFillFor(root.foreground, Commons.Color.accent)
    implicitHeight: Style.space(54)

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      enabled: root.payloadReady && root.localsend && !root.localsend.busy
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: if (deviceRow.device) root.localsend.sendToDevice(deviceRow.device.fingerprint)
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(9)

      Text {
        text: root.deviceGlyph(deviceRow.device ? deviceRow.device.type : "")
        color: root.payloadReady ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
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
        iconText: deviceRow.trusted ? "󰄯" : "󰄰"
        tooltipText: deviceRow.trusted ? "Auto-accept enabled (click to revoke)" : "Always accept from this device"
        foreground: deviceRow.trusted ? root.foreground : root.dim
        outlined: deviceRow.trusted
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: if (root.localsend && deviceRow.fingerprint !== "") root.localsend.setTrusted(deviceRow.fingerprint, !deviceRow.trusted, deviceRow.alias)
      }

      BorderSurface {
        implicitWidth: sendLabel.implicitWidth + Style.space(16)
        implicitHeight: Style.space(28)
        color: root.payloadReady ? Style.selectedFillFor(root.foreground, Commons.Color.accent) : "transparent"
        borderSpec: root.payloadReady ? Border.controlSpec("normal", root.foreground, Commons.Color.accent) : Border.none()
        radius: Style.cornerRadius

        Text {
          id: sendLabel
          anchors.centerIn: parent
          text: root.payloadReady ? "SEND" : "SELECT"
          color: root.payloadReady ? root.foreground : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.8
        }
      }
    }
  }

  component HistoryRow: CursorSurface {
    id: historyRow

    property var historyEntry: null
    readonly property bool failed: historyEntry && (historyEntry.ok === false || String(historyEntry.state || "") === "failed")
    readonly property bool canOpen: !!(historyEntry
      && String(historyEntry.direction || "") === "in"
      && String(historyEntry.state || "") === "completed"
      && String(historyEntry.path || "") !== "")

    foreground: root.foreground
    fill: canOpen ? Style.hoverFillFor(root.foreground, Commons.Color.accent) : "transparent"
    hasCursor: canOpen && historyMouse.containsMouse
    implicitHeight: Style.space(46)

    MouseArea {
      id: historyMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: historyRow.canOpen
      cursorShape: historyRow.canOpen ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: if (root.localsend && historyRow.canOpen) root.localsend.openPath(historyRow.historyEntry.path)
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(9)

      Text {
        text: historyEntry && String(historyEntry.direction || "") === "in" ? "󰁅" : "󰁝"
        color: historyRow.failed ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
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
        text: root.historyState(historyRow.historyEntry)
        color: historyRow.failed ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 0.6
        textFormat: Text.PlainText
      }
    }
  }

  component SettingRow: CursorSurface {
    id: settingRow

    property string settingKey: ""
    property string label: ""
    property string detail: ""
    property bool checked: false
    signal toggled()

    foreground: root.foreground
    fill: Style.hoverFillFor(root.foreground, Commons.Color.accent)
    hasCursor: settingMouse.containsMouse
    implicitHeight: Style.space(48)
    opacity: enabled ? 1.0 : 0.55

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(9)

      Text {
        text: settingRow.checked ? "󰄯" : "󰄰"
        color: settingRow.checked ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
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

      BorderSurface {
        implicitWidth: Style.space(46)
        implicitHeight: Style.space(24)
        color: settingRow.checked ? Style.selectedFillFor(root.foreground, Commons.Color.accent) : "transparent"
        borderSpec: settingRow.checked ? Border.controlSpec("normal", root.foreground, Commons.Color.accent) : Border.none()
        radius: Style.cornerRadius

        Text {
          anchors.centerIn: parent
          text: settingRow.checked ? "ON" : "OFF"
          color: settingRow.checked ? root.foreground : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.6
        }
      }
    }

    MouseArea {
      id: settingMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: settingRow.enabled && !!root.localsend
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: settingRow.toggled()
    }
  }

  component ConfirmPrompt: BorderSurface {
    id: confirmPrompt

    property string promptText: ""
    property string confirmLabel: "CONFIRM"
    signal cancelled()
    signal confirmed()

    color: Style.selectedFillFor(root.urgent, root.urgent)
    borderSpec: Border.flat(root.urgent, 1)
    radius: Style.cornerRadius
    implicitHeight: confirmCol.implicitHeight + Style.space(16)

    Column {
      id: confirmCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(6)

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

        BorderSurface {
          Layout.fillWidth: true
          implicitHeight: Style.space(28)
          color: cancelMouse.containsMouse ? Style.hoverFillFor(root.foreground, Commons.Color.accent) : "transparent"
          borderSpec: Border.controlSpec(cancelMouse.containsMouse ? "hover-cursor" : "normal", root.foreground, Commons.Color.accent)
          radius: Style.cornerRadius

          Text {
            anchors.centerIn: parent
            text: "Cancel"
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            textFormat: Text.PlainText
          }

          MouseArea {
            id: cancelMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: confirmPrompt.cancelled()
          }
        }

        BorderSurface {
          Layout.fillWidth: true
          implicitHeight: Style.space(28)
          color: confirmMouse.containsMouse ? Style.selectedFillFor(root.urgent, root.urgent) : "transparent"
          borderSpec: Border.controlSpec(confirmMouse.containsMouse ? "hover-cursor" : "normal", root.urgent, Commons.Color.accent)
          radius: Style.cornerRadius

          Text {
            anchors.centerIn: parent
            text: confirmPrompt.confirmLabel
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 0.6
            textFormat: Text.PlainText
          }

          MouseArea {
            id: confirmMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: confirmPrompt.confirmed()
          }
        }
      }
    }
  }

  component SettingActionRow: CursorSurface {
    id: settingActionRow

    property string label: ""
    property string detail: ""
    property string actionLabel: ""
    signal clicked()

    foreground: root.foreground
    fill: Style.hoverFillFor(root.foreground, Commons.Color.accent)
    hasCursor: actionMouse.containsMouse
    implicitHeight: Style.space(48)
    opacity: enabled ? 1.0 : 0.55

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(9)

      Text {
        text: "󰅖"
        color: settingActionRow.enabled ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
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
        implicitWidth: actionText.implicitWidth + Style.space(16)
        implicitHeight: Style.space(24)
        color: "transparent"
        borderSpec: settingActionRow.enabled ? Border.controlSpec("normal", root.urgent, Commons.Color.accent) : Border.none()
        radius: Style.cornerRadius

        Text {
          id: actionText
          anchors.centerIn: parent
          text: settingActionRow.actionLabel
          color: settingActionRow.enabled ? root.urgent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.6
        }
      }
    }

    MouseArea {
      id: actionMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: settingActionRow.enabled && !!root.localsend
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: settingActionRow.clicked()
    }
  }

  component TransferRow: CursorSurface {
    id: transferRow

    property var transfer: null
    readonly property bool active: root.isTransferActive(transfer)
    readonly property real progress: root.transferProgress(transfer)
    readonly property bool failed: transfer && String(transfer.state || "") === "failed"

    foreground: root.foreground
    implicitHeight: transferBody.implicitHeight + Style.space(16)

    Column {
      id: transferBody
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(5)

      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        Text {
          text: transfer && String(transfer.direction || "") === "incoming" ? "󰁅" : "󰁝"
          color: transferRow.failed ? root.urgent : (transferRow.active ? root.foreground : root.dim)
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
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

        Text {
          text: root.stateLabel(transfer ? transfer.state : "")
          color: transferRow.failed ? root.urgent : (transferRow.active ? root.foreground : root.dim)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.6
          textFormat: Text.PlainText
        }

        PanelActionButton {
          visible: transferRow.active
          iconText: "󰜺"
          tooltipText: "Cancel transfer"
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
        height: Style.space(3)
        radius: height / 2
        color: Qt.darker(root.foreground, 2.2)

        Rectangle {
          width: parent.width * transferRow.progress
          height: parent.height
          radius: parent.radius
          color: transferRow.failed ? root.urgent : root.foreground
          Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }
        }
      }
    }
  }
}
