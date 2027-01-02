import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Incoming-offer banner with working Accept/Decline buttons, styled to
// mirror the shell's own NotificationCard (border, icon slot, fonts).
// Stages on the same surface: offer -> accepted -> saved (click opens the
// file's location in the file manager), or declined (brief flash, hides).
//
// Auto-hide is driven by deadline stamps checked on every snapshot tick —
// no Timer: the snapshot loop is the one clock here that provably runs.
QtObject {
  id: stack

  property var incoming: null
  property var transfers: null
  property bool appMode: false
  property bool showBanner: true
  property bool busy: false
  property var formatBytes: null
  property string dismissedId: ""
  property string _lastSeenId: ""
  // Offer id the receiver already auto-accepted; onIncomingChanged trusts it
  // instead of dropping back to the "offer" stage on the next binding flip.
  property string autoAcceptedId: ""

  // "", "offer", "accepted", "declined", "saved"; "" = hidden
  property string stage: ""
  property string acceptedId: ""
  property string savedPath: ""
  property bool isTextOffer: false
  property string receiveLabel: ""
  property real declinedAt: 0
  property real savedAt: 0
  // Brief outgoing-completion confirmation, shown only when no incoming
  // card is active. Independent of snapshot cadence via its own Timer.
  property bool outgoingDone: false
  property string outgoingLabel: ""

  property Timer outgoingHideTimer: Timer {
    interval: 5000
    onTriggered: {
      stack.outgoingDone = false
      stack.outgoingLabel = ""
    }
  }

  function showOutgoingDone(label) {
    if (stack.stage !== "") return
    stack.outgoingLabel = String(label || "")
    stack.outgoingDone = true
    outgoingHideTimer.restart()
  }

  // Omarchy's notification service writes its DND flag here on every toggle
  // (bar moon, SUPER+CTRL+comma). Watching the file keeps the card in step
  // with "silence notifications" without any cross-plugin service access —
  // the scoped shell a third-party service gets exposes no first-party API.
  property bool silenced: false

  property var silenceFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/notifications.json"
    atomicWrites: false
    watchChanges: true
    printErrors: false
    onLoaded: stack.loadSilence(text())
    onLoadFailed: stack.silenced = false
    onFileChanged: reload()
  }

  function loadSilence(text) {
    try {
      var parsed = JSON.parse(String(text || ""))
      silenced = !!(parsed && parsed.dnd === true)
    } catch (e) { silenced = false }
  }

  // No reset on silence: stage state stays, the card just hides (and a still-
  // pending offer reappears when notifications are unsilenced).

  signal accepted(string id)
  signal alwaysAccepted(string id, string fingerprint, string alias)
  signal declined(string id)

  // Snapshots replace the incoming object (same id) every poll; only a
  // genuinely new offer id may reset the card, or a click's hide would
  // pop back within half a second. An offer that was just auto-accepted is
  // shown straight away as "accepted" — the accepted/saved confirmation is
  // the whole point of the auto-accept path.
  onIncomingChanged: {
    var id = incoming && incoming.id ? String(incoming.id) : ""
    if (id !== _lastSeenId) {
      _lastSeenId = id
      if (id !== "") {
        dismissedId = ""
        if (id === autoAcceptedId) {
          forceAccept(id)
        } else {
          stage = "offer"
          acceptedId = ""
          savedPath = ""
          isTextOffer = incoming.messagePreview !== null && incoming.messagePreview !== undefined
          receiveLabel = ""
        }
      } else if (stage === "offer") {
        // Offer vanished without a decision (expiry): hide.
        stage = ""
      }
    }
  }

  onTransfersChanged: {
    // Deadline checks ride the snapshot pulse (~450 ms), then the transfer
    // scan for the accepted id (transfer id == request id).
    var now = Date.now()
    if (stage === "declined" && declinedAt > 0 && now - declinedAt >= 1500) {
      reset()
      return
    }
    if (stage === "saved" && savedAt > 0 && now - savedAt >= 8000) {
      reset()
      return
    }
    syncTransfer()
  }

  onAppModeChanged: if (appMode) reset()

  function reset() {
    stage = ""
    acceptedId = ""
    savedPath = ""
    isTextOffer = false
    receiveLabel = ""
    declinedAt = 0
    savedAt = 0
    outgoingDone = false
    outgoingLabel = ""
  }

  // Show an auto-accepted offer as an accepted/saved notification instead of
  // leaving the offer card up (or hidden) until the daemon drops it. Called
  // by the receiver and by onIncomingChanged when an auto-accepted id arrives.
  function forceAccept(id) {
    var offer = incoming
    if (!offer || !offer.id) return
    var offerId = String(id || offer.id || "")
    if (offerId === "") return
    var isText = offer.messagePreview !== null && offer.messagePreview !== undefined
    var files = offer.files instanceof Array ? offer.files : []
    var first = files.length > 0 ? String(files[0].name || "") : ""
    acceptedId = offerId
    isTextOffer = isText
    receiveLabel = isText
      ? "Copying clipboard text…"
      : (files.length === 1
        ? "Receiving " + first + "…"
        : "Receiving " + files.length + " files…")
    stage = "accepted"
    dismissedId = offerId
  }

  // The accepted request becomes a transfer with the SAME id (see
  // transfer_from_pending), so one scan drives the receiving/saved stages.
  function syncTransfer() {
    if (acceptedId === "") return
    var list = transfers instanceof Array ? transfers : []
    for (var i = 0; i < list.length; i++) {
      var t = list[i]
      if (!t || String(t.id) !== acceptedId) continue
      var state = String(t.state || "")
      if (state === "completed") {
        var files = t.files instanceof Array ? t.files : []
        var dest = files.length > 0 ? String(files[0].destinationPath || "") : ""
        if (dest !== "") savedPath = dest
        if (stage !== "saved") {
          stage = "saved"
          savedAt = Date.now()
        }
      } else if (state === "failed" || state === "cancelled") {
        reset()
      } else if (state !== "" && state !== "declined") {
        stage = "accepted"
      }
      return
    }
  }

  function savedFolderLabel() {
    if (savedPath === "") return "Downloads"
    var normalized = savedPath.replace(/\/+$/, "")
    var slash = normalized.lastIndexOf("/")
    if (slash <= 0) return "Downloads"
    var parent = normalized.slice(0, slash)
    var parentSlash = parent.lastIndexOf("/")
    var name = parentSlash >= 0 ? parent.slice(parentSlash + 1) : parent
    return name !== "" ? name : "Downloads"
  }

  function openSaved() {
    if (savedPath === "") return
    // nautilus --select highlights the file; fall back to opening its folder.
    Quickshell.execDetached([
      "bash", "-c",
      "command -v nautilus >/dev/null 2>&1 && nautilus --select \"$1\" || xdg-open \"$(dirname \"$1\")\"",
      "open-saved-file", savedPath
    ])
  }

  property var surfaces: Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: toast

      required property var modelData

      readonly property var request: stack.incoming && stack.incoming.id
        && stack.showBanner && !stack.appMode && !stack.silenced
        && String(stack.incoming.id) !== stack.dismissedId
        ? stack.incoming : null
      readonly property color bodyColor: Qt.darker(Commons.Color.notifications.text, 1.15)

      screen: modelData
      visible: !stack.showBanner || stack.silenced
        ? false
        : (stack.stage === "offer" ? request !== null : stack.stage !== "" || stack.outgoingDone)

      WlrLayershell.namespace: "omarchy-localsend-toast"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"

      anchors { top: true; bottom: true; left: true; right: true }

      // Invisible surface is click-through; only the card takes input.
      mask: Region { item: card }

      BorderSurface {
        id: card
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Style.space(8)
        // Clear the vertical bar on the right edge.
        anchors.rightMargin: Style.bar.sizeVertical + Style.space(6)
        width: Style.space(380)
        implicitHeight: mainColumn.implicitHeight + borderTop + borderBottom
        radius: Style.cornerRadius
        color: Commons.Color.notifications.background
        borderSpec: Border.surfaceSpec(
          "notifications", "border", Commons.Color.notifications.border, Math.max(1, Style.space(2)))
        clip: true

        // Saved stage: the whole card opens the file's location, then the
        // card goes away — its job is done. Outgoing confirmation dismisses.
        MouseArea {
          anchors.fill: parent
          enabled: stack.stage === "saved" || stack.outgoingDone
          cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: {
            if (stack.stage === "saved" && !stack.isTextOffer && stack.savedPath !== "") stack.openSaved()
            stack.reset()
          }
        }

        ColumnLayout {
          id: mainColumn
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.topMargin: card.borderTop
          anchors.leftMargin: card.borderLeft
          anchors.rightMargin: card.borderRight
          spacing: 0

          RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Style.space(12)
            Layout.rightMargin: Style.space(12)
            Layout.topMargin: Style.space(10)
            Layout.bottomMargin: stack.stage === "offer" ? Style.space(2) : Style.space(10)
            spacing: Style.space(12)

            Item {
              Layout.preferredWidth: Style.space(40)
              Layout.preferredHeight: Style.space(40)
              Layout.alignment: Qt.AlignVCenter

              Text {
                anchors.centerIn: parent
                text: "󰒊"
                color: Commons.Color.notifications.text
                font.family: Style.font.family
                font.pixelSize: Style.font.displayLarge
                textFormat: Text.PlainText
              }
            }

            ColumnLayout {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                text: {
                  if (stack.outgoingDone && stack.stage === "") return "✓ Sent"
                  if (stack.stage === "accepted") return "✓ Accepted"
                  if (stack.stage === "declined") return "✕ Declined"
                  if (stack.stage === "saved") {
                    return stack.isTextOffer || stack.savedPath === ""
                      ? "✓ Copied to clipboard"
                      : "✓ Saved to " + stack.savedFolderLabel()
                  }
                  return toast.request
                    ? String(toast.request.sender && toast.request.sender.alias ? toast.request.sender.alias : "LocalSend")
                    : ""
                }
                font.family: "Liberation Sans"
                color: Commons.Color.notifications.text
                font.pixelSize: Style.font.title
                font.bold: true
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                maximumLineCount: 2
              }

              Text {
                textFormat: Text.PlainText
                Layout.fillWidth: true
                Layout.topMargin: Style.space(2)
                text: {
                  if (stack.outgoingDone && stack.stage === "") return stack.outgoingLabel
                  if (stack.stage === "accepted") return stack.receiveLabel
                  if (stack.stage === "declined") return "Transfer will not be received"
                  if (stack.stage === "saved") {
                    return stack.isTextOffer || stack.savedPath === ""
                      ? "Ready to paste"
                      : "Click to show in file manager"
                  }
                  if (!toast.request) return ""
                  var files = toast.request.files instanceof Array ? toast.request.files.length : 0
                  return toast.request.messagePreview !== null && toast.request.messagePreview !== undefined
                    ? "Wants to share clipboard text"
                    : "Wants to send " + files + (files === 1 ? " file" : " files") + ", "
                      + (stack.formatBytes ? stack.formatBytes(toast.request.totalBytes) : String(toast.request.totalBytes) + " B")
                }
                font.family: "Liberation Sans"
                color: toast.bodyColor
                font.pixelSize: Style.font.title
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                maximumLineCount: 3
              }
            }
          }

          RowLayout {
            id: actionRow
            visible: stack.stage === "offer"
            Layout.fillWidth: true
            Layout.leftMargin: Style.space(64)
            Layout.rightMargin: Style.space(12)
            Layout.bottomMargin: trustOfferBtn.visible ? Style.space(6) : Style.space(10)
            spacing: Style.space(8)

            component ToastButton: BorderSurface {
              id: button

              property string label: ""
              property color tint
              property bool filled: false
              signal clicked()

              Layout.fillWidth: true
              implicitHeight: Style.space(32)
              color: filled
                ? Style.selectedFillFor(tint, Commons.Color.accent)
                : (mouse.containsMouse ? Style.hoverFillFor(tint, Commons.Color.accent) : "transparent")
              borderSpec: Border.controlSpec(mouse.containsMouse ? "hover-cursor" : "normal", tint, Commons.Color.accent)
              radius: Style.cornerRadius
              opacity: enabled ? 1.0 : 0.45

              Text {
                anchors.centerIn: parent
                text: button.label
                color: button.tint
                font.pixelSize: Style.font.caption
                font.bold: true
                textFormat: Text.PlainText
              }

              MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: button.enabled
                cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: button.clicked()
              }
            }

            ToastButton {
              label: "Accept"
              tint: Commons.Color.notifications.text
              filled: true
              enabled: !stack.busy
              onClicked: {
                if (!toast.request) return
                var id = String(toast.request.id)
                var isText = toast.request.messagePreview !== null && toast.request.messagePreview !== undefined
                var files = toast.request.files instanceof Array ? toast.request.files : []
                var first = files.length > 0 ? String(files[0].name || "") : ""
                stack.acceptedId = id
                stack.isTextOffer = isText
                stack.receiveLabel = isText
                  ? "Copying clipboard text…"
                  : (files.length === 1
                    ? "Receiving " + first + "…"
                    : "Receiving " + files.length + " files…")
                stack.stage = "accepted"
                stack.dismissedId = id
                stack.accepted(id)
              }
            }

            ToastButton {
              label: "Decline"
              tint: Commons.Color.urgent
              enabled: !stack.busy
              onClicked: {
                if (!toast.request) return
                var id = String(toast.request.id)
                stack.stage = "declined"
                stack.dismissedId = id
                stack.declinedAt = Date.now()
                stack.declined(id)
              }
            }
          }

          BorderSurface {
            id: trustOfferBtn
            visible: stack.stage === "offer"
              && !!(toast.request && toast.request.sender && toast.request.sender.fingerprint)
            Layout.fillWidth: true
            Layout.leftMargin: Style.space(64)
            Layout.rightMargin: Style.space(12)
            Layout.bottomMargin: Style.space(10)
            implicitHeight: Style.space(28)
            color: trustMouse.containsMouse ? Style.hoverFillFor(Commons.Color.notifications.text, Commons.Color.accent) : "transparent"
            borderSpec: Border.controlSpec(trustMouse.containsMouse ? "hover-cursor" : "normal", Commons.Color.notifications.text, Commons.Color.accent)
            radius: Style.cornerRadius
            opacity: !stack.busy ? 1.0 : 0.45

            Text {
              anchors.centerIn: parent
              text: "Always accept from this device"
              color: Commons.Color.notifications.text
              font.pixelSize: Style.font.caption
              font.bold: true
              textFormat: Text.PlainText
            }

            MouseArea {
              id: trustMouse
              anchors.fill: parent
              hoverEnabled: true
              enabled: !stack.busy
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: {
                if (!toast.request || !toast.request.sender) return
                var id = String(toast.request.id)
                var fp = String(toast.request.sender.fingerprint || "")
                var senderAlias = String(toast.request.sender.alias || "")
                var isText = toast.request.messagePreview !== null && toast.request.messagePreview !== undefined
                var files = toast.request.files instanceof Array ? toast.request.files : []
                var first = files.length > 0 ? String(files[0].name || "") : ""
                stack.acceptedId = id
                stack.isTextOffer = isText
                stack.receiveLabel = isText
                  ? "Copying clipboard text…"
                  : (files.length === 1
                    ? "Receiving " + first + "…"
                    : "Receiving " + files.length + " files…")
                stack.stage = "accepted"
                stack.dismissedId = id
                stack.alwaysAccepted(id, fp, senderAlias)
              }
            }
          }
        }
      }
    }
  }
}
