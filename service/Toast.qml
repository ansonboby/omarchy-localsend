import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import ".."
import "TextSafety.js" as TextSafety

// Incoming-offer banner with working Accept/Decline buttons, styled to
// mirror the shell's own NotificationCard (border, icon slot, fonts).
// Stages on the same surface: offer -> accepted -> saved (click opens the
// file's location in the file manager), or declined (brief flash, hides).
QtObject {
  id: stack

  property var strings: Commons.Translations {
    directory: Qt.resolvedUrl("../i18n")
  }

  property var incoming: null
  property var transfers: null
  property bool appMode: false
  property bool receiverEnabled: true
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
  property string receiveFileName: ""
  property int receiveFileCount: 0
  property real declinedAt: 0
  property real savedAt: 0

  readonly property string receiveLabel: isTextOffer
    ? strings.t("toast.copyingClipboard")
    : (receiveFileCount === 1
      ? strings.t("toast.receivingFile").arg(receiveFileName)
      : strings.tn("toast.receivingFiles", receiveFileCount)
        .arg(Commons.I18n.formatNumber(receiveFileCount)))

  // Single-shot timer only runs during transient confirmation stages
  // ("declined" = 1.5s, "saved" = 8s), so auto-hide stays accurate even when
  // snapshot polling backs off to 5s or the receiver is paused.
  property int hideDurationMs: 0
  property var hideTimer: Timer {
    repeat: false
    onTriggered: {
      if (stack.stage === "declined" || stack.stage === "saved") stack.reset()
    }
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
  signal openPathRequested(string path)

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
          hideTimer.stop()
          stage = "offer"
          acceptedId = ""
          savedPath = ""
          isTextOffer = incoming.messagePreview !== null && incoming.messagePreview !== undefined
          receiveFileName = ""
          receiveFileCount = 0
        }
      } else if (stage === "offer") {
        // Offer vanished without a decision (expiry): hide.
        reset()
      }
    }
  }

  onTransfersChanged: {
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
  onReceiverEnabledChanged: if (!receiverEnabled && (stage === "offer" || stage === "accepted")) reset()

  function failAccept(id) {
    if (stage !== "accepted") return
    var target = String(id || "")
    if (target === "" || acceptedId === target) reset()
  }

  function reset() {
    hideTimer.stop()
    hideDurationMs = 0
    stage = ""
    acceptedId = ""
    savedPath = ""
    isTextOffer = false
    receiveFileName = ""
    receiveFileCount = 0
    declinedAt = 0
    savedAt = 0
  }

  function scheduleHide(ms) {
    hideDurationMs = ms
    hideTimer.interval = ms
    hideTimer.restart()
  }

  function beginAccept(offer, explicitId) {
    if (!offer || !offer.id) return
    var offerId = String(explicitId || offer.id || "")
    if (offerId === "") return
    var isText = offer.messagePreview !== null && offer.messagePreview !== undefined
    var files = offer.files instanceof Array ? offer.files : []
    var first = files.length > 0 ? String(files[0].name || "") : ""
    hideTimer.stop()
    acceptedId = offerId
    savedPath = ""
    declinedAt = 0
    savedAt = 0
    isTextOffer = isText
    receiveFileName = first
    receiveFileCount = files.length
    stage = "accepted"
    dismissedId = offerId
  }

  // Show an auto-accepted offer as an accepted/saved notification instead of
  // leaving the offer card up (or hidden) until the daemon drops it. Called
  // by the receiver and by onIncomingChanged when an auto-accepted id arrives.
  function forceAccept(id) {
    beginAccept(incoming, id)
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
          scheduleHide(8000)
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
    if (savedPath === "") return strings.t("toast.defaultFolder")
    var normalized = savedPath.replace(/\/+$/, "")
    var slash = normalized.lastIndexOf("/")
    if (slash <= 0) return strings.t("toast.defaultFolder")
    var parent = normalized.slice(0, slash)
    var parentSlash = parent.lastIndexOf("/")
    var name = parentSlash >= 0 ? parent.slice(parentSlash + 1) : parent
    return name !== "" ? name : strings.t("toast.defaultFolder")
  }

  property var surfaces: Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: toast

      required property var modelData

      readonly property var request: stack.incoming && stack.incoming.id
        && stack.showBanner && !stack.appMode && stack.receiverEnabled && !stack.silenced
        && String(stack.incoming.id) !== stack.dismissedId
        ? stack.incoming : null
      readonly property color bodyColor: Qt.darker(Commons.Color.notifications.text, 1.15)

      screen: modelData
      visible: !stack.showBanner || stack.silenced
        ? false
        : (stack.stage === "offer" ? request !== null : stack.stage !== "")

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
        readonly property bool shown: toast.visible
        readonly property color stageAccent: stack.stage === "declined"
          ? Commons.Color.urgent
          : (stack.stage === "saved" || stack.stage === "offer"
            ? Commons.Color.accent
            : Commons.Color.notifications.text)

        readonly property color countdownColor: stack.stage === "declined"
          ? Commons.Color.urgent
          : Commons.Color.notifications.countdown

        shadowSection: "notifications"
        texture: Border.texture("notifications")
        LayoutMirroring.enabled: Commons.I18n.rightToLeft
        LayoutMirroring.childrenInherit: true
        anchors.top: parent.top
        anchors.right: Commons.I18n.rightToLeft ? undefined : parent.right
        anchors.left: Commons.I18n.rightToLeft ? parent.left : undefined
        anchors.topMargin: Style.space(8)
        // Clear the vertical bar on the active edge.
        anchors.rightMargin: Commons.I18n.rightToLeft ? 0 : Style.bar.sizeVertical + Style.space(6)
        anchors.leftMargin: Commons.I18n.rightToLeft ? Style.bar.sizeVertical + Style.space(6) : 0
        width: Style.space(380)
        implicitHeight: mainColumn.implicitHeight + borderTop + borderBottom
        radius: Style.cornerRadius
        color: Commons.Color.notifications.background
        borderSpec: Border.surfaceSpec(
          "notifications",
          "border",
          stack.stage === "declined" ? Commons.Color.urgent : Commons.Color.notifications.border,
          Math.max(1, Style.space(2))
        )
        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.97

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
        }
        Behavior on scale {
          NumberAnimation {
            duration: Style.duration(180)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }

        // Saved stage: the whole card opens the file's location, then the
        // card goes away — its job is done.
        MouseArea {
          anchors.fill: parent
          enabled: stack.stage === "saved"
          cursorShape: stack.stage === "saved" ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: {
            if (!stack.isTextOffer && stack.savedPath !== "") stack.openPathRequested(stack.savedPath)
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

            BorderSurface {
              Layout.preferredWidth: Style.space(42)
              Layout.preferredHeight: Style.space(42)
              Layout.alignment: Qt.AlignVCenter
              radius: Style.cornerRadius
              color: Util.alpha(card.stageAccent, 0.14)
              borderSpec: Border.flat(Util.alpha(card.stageAccent, 0.35), 1)

              LocalSendIcon {
                anchors.centerIn: parent
                iconSize: Style.space(24)
                color: card.stageAccent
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
                  if (stack.stage === "accepted") return stack.strings.t("toast.accepted")
                  if (stack.stage === "declined") return stack.strings.t("toast.declined")
                  if (stack.stage === "saved") {
                    return stack.isTextOffer || stack.savedPath === ""
                      ? stack.strings.t("toast.copiedClipboard")
                      : stack.strings.t("toast.savedTo").arg(stack.savedFolderLabel())
                  }
                  return toast.request
                    ? String(toast.request.sender && toast.request.sender.alias ? toast.request.sender.alias : "LocalSend")
                    : ""
                }
                font.family: Style.font.family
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
                  if (stack.stage === "accepted") return stack.receiveLabel
                  if (stack.stage === "declined") return stack.strings.t("toast.declinedBody")
                  if (stack.stage === "saved") {
                    return stack.isTextOffer || stack.savedPath === ""
                      ? stack.strings.t("toast.readyToPaste")
                      : stack.strings.t("toast.clickToReveal")
                  }
                  if (!toast.request) return ""
                  var files = toast.request.files instanceof Array ? toast.request.files.length : 0
                  if (toast.request.messagePreview !== null && toast.request.messagePreview !== undefined)
                    return stack.strings.t("toast.wantsClipboard")
                  var formattedSize = stack.formatBytes
                    ? stack.formatBytes(toast.request.totalBytes)
                    : String(toast.request.totalBytes) + " B"
                  return TextSafety.formatTemplate(
                    stack.strings.tn("toast.wantsFiles", files),
                    [Commons.I18n.formatNumber(files), formattedSize]
                  )
                }
                font.family: Style.font.family
                color: toast.bodyColor
                font.pixelSize: Style.font.body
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
            Layout.leftMargin: Style.space(66)
            Layout.rightMargin: Style.space(12)
            Layout.bottomMargin: trustOfferBtn.visible ? Style.space(6) : Style.space(10)
            spacing: Style.space(8)

            component ToastButton: Button {
              id: button

              property string label: ""
              property color tint
              property bool filled: false

              Layout.fillWidth: true
              implicitHeight: Style.space(32)
              text: button.label
              foreground: button.tint
              accent: Commons.Color.accent
              selected: button.filled
              bordered: true
              fontFamily: Style.font.family
              fontSize: Style.font.caption
              verticalPadding: Style.space(5)
              horizontalPadding: Style.space(10)
              opacity: enabled ? 1.0 : 0.45
            }

            ToastButton {
              label: stack.strings.t("incoming.accept")
              tint: Commons.Color.notifications.text
              filled: true
              enabled: !stack.busy
              onClicked: {
                if (!toast.request) return
                var id = String(toast.request.id)
                stack.beginAccept(toast.request, id)
                stack.accepted(id)
              }
            }

            ToastButton {
              label: stack.strings.t("incoming.decline")
              tint: Commons.Color.urgent
              enabled: !stack.busy
              onClicked: {
                if (!toast.request) return
                var id = String(toast.request.id)
                stack.stage = "declined"
                stack.dismissedId = id
                stack.declinedAt = Date.now()
                stack.scheduleHide(1500)
                stack.declined(id)
              }
            }
          }

          Button {
            id: trustOfferBtn
            visible: stack.stage === "offer"
              && !!(toast.request && toast.request.sender && toast.request.sender.fingerprint)
            Layout.fillWidth: true
            Layout.leftMargin: Style.space(66)
            Layout.rightMargin: Style.space(12)
            Layout.bottomMargin: Style.space(10)
            implicitHeight: Style.space(28)
            text: stack.strings.t("incoming.alwaysAccept")
            iconText: "󰒃"
            foreground: Commons.Color.notifications.text
            accent: Commons.Color.accent
            bordered: true
            fontFamily: Style.font.family
            fontSize: Style.font.caption
            iconSize: Style.font.bodySmall
            verticalPadding: Style.space(4)
            horizontalPadding: Style.space(8)
            enabled: !stack.busy
            opacity: enabled ? 1.0 : 0.45
            onClicked: {
              if (!toast.request || !toast.request.sender) return
              var id = String(toast.request.id)
              var fp = String(toast.request.sender.fingerprint || "")
              var senderAlias = String(toast.request.sender.alias || "")
              stack.beginAccept(toast.request, id)
              stack.alwaysAccepted(id, fp, senderAlias)
            }
          }

          // Subtle auto-hide countdown strip for transient confirmation stages.
          Item {
            visible: (stack.stage === "saved" || stack.stage === "declined") && stack.hideDurationMs > 0 && !Style.reduceMotion
            Layout.fillWidth: true
            Layout.preferredHeight: Style.space(3)

            Rectangle {
              id: countdownBar
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: parent.width
              color: Util.alpha(card.countdownColor, 0.85)

              NumberAnimation {
                id: countdownAnim
                target: countdownBar
                property: "width"
                from: countdownBar.parent ? countdownBar.parent.width : Style.space(380)
                to: 0
                duration: Style.duration(stack.hideDurationMs > 0 ? stack.hideDurationMs : 1500)
              }

              Connections {
                target: stack
                function onStageChanged() {
                  if ((stack.stage === "saved" || stack.stage === "declined") && !Style.reduceMotion && toast.visible) {
                    countdownAnim.stop()
                    countdownBar.width = countdownBar.parent ? countdownBar.parent.width : Style.space(380)
                    countdownAnim.start()
                  } else {
                    countdownAnim.stop()
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
