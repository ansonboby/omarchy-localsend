import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "ClipboardMedia.js" as ClipboardMedia
import "TextSafety.js" as TextSafety

Item {
  id: root

  property var shell: null
  property var manifest: null

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("../i18n")
  }

  readonly property string sourceDir: manifest && manifest.__sourceDir ? String(manifest.__sourceDir) : ""
  readonly property string controllerPath: sourceDir === "" ? "" : sourceDir + "/bin/localsend-controller"

  property bool ready: false
  property string phase: "starting"
  property string _lastErrorKey: ""
  property var _lastErrorArgs: []
  property string _lastErrorRaw: ""
  readonly property string lastError: {
    if (_lastErrorKey !== "")
      return applyArgs(strings.t(_lastErrorKey, _lastErrorRaw), _lastErrorArgs)
    return _lastErrorRaw
  }
  property string _actionStatusKey: ""
  property var _actionStatusArgs: []
  readonly property string actionStatus: _actionStatusKey === ""
    ? ""
    : applyArgs(strings.t(_actionStatusKey), _actionStatusArgs)

  property var daemon: ({})
  property var devices: []
  property var incoming: null
  property var transfers: []
  property string payloadKind: ""
  property string payloadSource: ""
  property var selectedPaths: []
  property string _payloadName: ""
  property int _payloadCount: 0
  property real _payloadBytes: 0
  readonly property string payloadLabel: {
    if (payloadSource === "clipboard-text") return strings.t("payload.clipboardText")
    if (payloadSource === "clipboard-image")
      return strings.t("payload.clipboardImage").arg(formatBytes(_payloadBytes))
    if (payloadSource === "clipboard-video")
      return strings.t("payload.clipboardVideo").arg(formatBytes(_payloadBytes))
    if (payloadSource === "folder") return strings.t("payload.folder").arg(_payloadName)
    if (payloadSource === "files" || payloadSource === "clipboard-files") {
      return _payloadCount === 1
        ? _payloadName
        : strings.tn("payload.filesSelected", _payloadCount)
          .arg(Commons.I18n.formatNumber(_payloadCount))
    }
    return ""
  }

  // Finished transfers mirrored from snapshots and persisted to disk, so
  // history survives daemon and shell restarts.
  property var history: []
  // Last device a transfer was successfully sent to, for the "Send again" tile.
  property var lastDevice: null
  readonly property string lastDeviceAlias: lastDevice ? String(lastDevice.alias || "") : ""
  // Opt-in auto-accept for known devices; persisted outside shell.json because
  // that config is read-only for plugins.
  property var trustedFingerprints: []
  property var trustedAliases: ({})
  readonly property string trustedStatePath: home + "/.local/state/omarchy/localsend-trusted.json"
  property string _autoAcceptedOfferId: ""
  // Panel toggles, persisted in localsend-settings.json. Defaults preserve the
  // previous always-on behavior for existing installs.
  property bool receiverEnabled: true
  property bool bannerEnabled: true
  property bool autoAcceptEnabled: true
  property bool saveHistory: true
  property string localAlias: ""
  property string localDestination: ""
  readonly property string settingsStatePath: home + "/.local/state/omarchy/localsend-settings.json"
  property bool panelOpen: false
  // Transfer ids already used to update lastDevice; needed when history saving
  // is off, where the persisted history cannot dedupe re-seen transfers.
  property var _seenFinishedTransfers: ({})
  property var _cleanedTemps: ({})
  property var _cleanupQueue: []
  // Path of an unsent staged clipboard temp file; removed if the user clears
  // or replaces the selection before sending.
  property string _stagedClipboardTemp: ""

  // --- launch settings ------------------------------------------------------
  // Settings live inline in ~/.config/omarchy/shell.json under this plugin's
  // entry (plugins[] or bar.layout item). Read directly because service-kind
  // plugins get no runtime settings injection; key names mirror the manifest
  // schema: alias, destination.
  readonly property string home: Quickshell.env("HOME")
  readonly property string shellConfigPath: home + "/.config/omarchy/shell.json"
  readonly property string statePath: home + "/.local/state/omarchy/localsend-history.json"
  property var pluginSettings: ({})
  readonly property string settingsAlias: String(pluginSettings.alias || "").trim()
  // No override -> pass no --alias, so the daemon's own chain runs: the
  // LocalSend app's stored name (flutter.ls_alias), then the hostname.
  readonly property string resolvedAlias: localAlias.trim() !== "" ? localAlias.trim() : settingsAlias
  readonly property string settingsDestinationRaw: String(pluginSettings.destination || "").trim()
  readonly property string _effectiveDestinationRaw: localDestination.trim() !== "" ? localDestination.trim() : settingsDestinationRaw
  readonly property string resolvedDestination: _effectiveDestinationRaw.startsWith("~")
    ? home + _effectiveDestinationRaw.slice(1)
    : _effectiveDestinationRaw
  property string _launchSignature: ""

  function launchSignature() {
    return String(resolvedAlias) + "|" + String(resolvedDestination)
  }

  readonly property bool choosing: chooserProcess.running
  // Snapshot polls are read-only background refreshes; counting them as busy
  // flashed the decision buttons dark ~34ms every 450ms and ate clicks mid-flip.
  readonly property bool busy: choosing
    || (rpcProcess.running && _currentRpc && _currentRpc.kind !== "snapshot")
  readonly property int onlineDeviceCount: {
    var count = 0
    for (var i = 0; i < devices.length; i++) if (devices[i] && devices[i].online === true) count++
    return count
  }
  readonly property bool hasActiveTransfer: {
    for (var i = 0; i < transfers.length; i++) {
      var state = String(transfers[i] && transfers[i].state || "")
      if (state === "preparing" || state === "transferring" || state === "cancelling") return true
    }
    return false
  }

  property bool _intentionalStop: false
  // The official LocalSend app is the primary interface: while it runs this
  // daemon steps aside so the app owns port 53317, and resumes when it closes.
  property bool appMode: false
  property bool _restartRequested: false
  property int _restartAttempt: 0
  property var _rpcQueue: []
  property var _currentRpc: null
  property string _rpcOutput: ""
  property string _rpcError: ""
  property bool _rpcTimedOut: false
  property bool _snapshotQueued: false
  property int _snapshotFailures: 0
  property string _chooserMode: ""
  property string _chooserOutput: ""
  property string _destChooserOutput: ""
  property string _destChooserError: ""
  property string _clipboardTypeOutput: ""
  property bool _clipboardUriListProbe: false
  property int _clipboardSeq: 0
  property int _clipboardProbeSeq: 0
  property string _clipboardTempPath: ""
  property string _clipboardMediaType: ""
  property string _chooserError: ""

  // Incoming-offer banner: draws its own Accept/Decline buttons (the omarchy
  // toast daemon supports no actions), replacing the system notification.
  Toast {
    id: offerToast
    incoming: root.incoming
    transfers: root.transfers
    appMode: root.appMode
    receiverEnabled: root.receiverEnabled
    showBanner: root.bannerEnabled
    busy: root.busy
    formatBytes: root.formatBytes
    onAccepted: function(id) { root.acceptRequest(id) }
    onAlwaysAccepted: function(id, fingerprint, alias) {
      root.setTrusted(fingerprint, true, alias)
      root.acceptRequest(id)
    }
    onDeclined: function(id) { root.declineRequest(id) }
    onOpenPathRequested: function(path) { root.openPath(path) }
  }

  function applyArgs(template, args) {
    return TextSafety.formatTemplate(template, args)
  }

  function setActionStatus(key, args) {
    _actionStatusKey = String(key || "")
    _actionStatusArgs = Array.isArray(args) ? args : []
    if (_actionStatusKey !== "") actionStatusTimer.restart()
  }

  function clearActionStatus() {
    _actionStatusKey = ""
    _actionStatusArgs = []
  }

  function setErrorKey(key, args, fallbackRaw) {
    _lastErrorKey = String(key || "")
    _lastErrorArgs = Array.isArray(args) ? args : []
    _lastErrorRaw = fallbackRaw ? concise(fallbackRaw) : ""
  }

  function setErrorRaw(message) {
    _lastErrorKey = ""
    _lastErrorArgs = []
    _lastErrorRaw = concise(message)
  }

  function setErrorFromApi(errorObj, fallbackKey, fallbackRaw) {
    var code = errorObj && errorObj.code ? String(errorObj.code) : ""
    var msg = errorObj && errorObj.message ? concise(errorObj.message) : concise(fallbackRaw || "")
    if (code !== "") {
      var codeKey = "error.code." + code
      if (strings.t(codeKey, "") !== "") {
        setErrorKey(codeKey, [], msg)
        return
      }
    }
    if (msg !== "") setErrorRaw(msg)
    else if (fallbackKey) setErrorKey(fallbackKey, [], "")
    else clearError()
  }

  function clearError() {
    _lastErrorKey = ""
    _lastErrorArgs = []
    _lastErrorRaw = ""
  }

  function concise(text) {
    var value = String(text || "").replace(/\s+/g, " ").trim()
    return value.length > 180 ? value.substring(0, 177) + "..." : value
  }

  function safeRemote(text) {
    return TextSafety.neutralizeMarkup(text, strings.t("devices.unknown"), 120)
  }

  function formatBytes(value) {
    var bytes = Number(value || 0)
    if (!isFinite(bytes) || bytes < 0) bytes = 0
    var units = ["B", "KB", "MB", "GB", "TB"]
    var index = 0
    while (bytes >= 1024 && index < units.length - 1) {
      bytes /= 1024
      index++
    }
    var precision = index === 0 ? 0 : (bytes >= 10 ? 1 : 2)
    return Commons.I18n.formatNumber(bytes, precision) + " " + units[index]
  }

  function baseName(path) {
    var parts = String(path || "").split("/")
    return parts.length > 0 ? parts[parts.length - 1] : String(path || "")
  }

  function startDaemon() {
    if (!receiverEnabled) {
      phase = "paused"
      return
    }
    if (controllerPath === "" || daemonProcess.running) return
    if (appMode) {
      phase = "app-running"
      return
    }
    _intentionalStop = false
    ready = false
    phase = "starting"
    var args = ["setpriv", "--pdeathsig", "TERM", controllerPath, "daemon"]
    if (resolvedAlias !== "") args.push("--alias", resolvedAlias)
    if (resolvedDestination !== "") args.push("--destination", resolvedDestination)
    _launchSignature = launchSignature()
    daemonProcess.command = args
    daemonProcess.running = true
  }

  function scheduleRestart(immediate) {
    if (!receiverEnabled || _intentionalStop || appMode || controllerPath === "") return
    var delay = immediate === true ? 200 : Math.min(30000, 1000 * Math.pow(2, Math.min(_restartAttempt, 5)))
    _restartAttempt++
    restartTimer.interval = delay
    restartTimer.restart()
  }

  function restartDaemon() {
    if (!receiverEnabled) {
      phase = "paused"
      return
    }
    if (appMode) {
      phase = "app-running"
      return
    }
    _restartRequested = true
    _intentionalStop = false
    ready = false
    phase = "restarting"
    _rpcQueue = []
    _snapshotQueued = false
    if (rpcProcess.running) rpcProcess.running = false
    if (daemonProcess.running) daemonProcess.running = false
    else scheduleRestart(true)
  }

  function handleDaemonLine(line) {
    var parsed = null
    try {
      parsed = JSON.parse(String(line || ""))
    } catch (error) {
      setErrorRaw(line)
      return
    }
    if (parsed && parsed.event === "ready" && parsed.ok === true) {
      if (!receiverEnabled) {
        // Paused while the daemon was still starting (its socket may not have
        // existed for the first shutdown attempt): shut it down now that it
        // is actually up, instead of reporting "running" behind a Paused UI.
        ready = false
        phase = "paused"
        requestDaemonShutdown()
        return
      }
      ready = true
      phase = "running"
      clearError()
      _restartAttempt = 0
      startupTimeout.stop()
      queueSnapshot()
      return
    }
    if (parsed && parsed.event === "incoming") {
      if (receiverEnabled) queueSnapshot()
      return
    }
    if (parsed && parsed.ok === false && parsed.error) {
      setErrorFromApi(parsed.error, "error.rpcFailed", "LocalSend controller failed")
    }
  }

  function queueRpc(kind, args, successStatusKey, clearOnSuccess, requestId) {
    if (!ready) {
      if (kind !== "snapshot") {
        setErrorKey("error.notReady", [], "")
        if (kind === "accept") offerToast.failAccept(requestId)
      }
      return
    }
    if (kind === "snapshot") {
      if (_snapshotQueued || (_currentRpc && _currentRpc.kind === "snapshot")) return
      _snapshotQueued = true
    }
    var queue = _rpcQueue.slice()
    queue.push({
      kind: kind,
      args: args,
      successStatusKey: successStatusKey || "",
      clearPayload: clearOnSuccess === true,
      requestId: requestId ? String(requestId) : ""
    })
    _rpcQueue = queue
    runNextRpc()
  }

  function queueSnapshot() {
    queueRpc("snapshot", ["snapshot"], "", false)
  }

  function runNextRpc() {
    if (rpcProcess.running || _currentRpc || _rpcQueue.length === 0 || controllerPath === "") return
    var queue = _rpcQueue.slice()
    _currentRpc = queue.shift()
    _rpcQueue = queue
    _rpcOutput = ""
    _rpcError = ""
    _rpcTimedOut = false
    rpcProcess.command = [controllerPath].concat(_currentRpc.args)
    rpcProcess.running = true
    rpcTimeout.restart()
  }

  function finishRpc(exitCode) {
    rpcTimeout.stop()
    var current = _currentRpc
    _currentRpc = null
    if (!current) {
      runNextRpc()
      return
    }
    if (current.kind === "snapshot") _snapshotQueued = false

    var raw = String(_rpcOutput || rpcStdout.text || "").trim()
    var response = null
    try {
      response = raw === "" ? null : JSON.parse(raw)
    } catch (error) {
      response = null
    }

    if (_rpcTimedOut || !response || response.ok !== true) {
      if (current.kind === "snapshot") {
        _snapshotFailures++
        if (_snapshotFailures >= 3 && daemonProcess.running) restartDaemon()
      } else {
        if (current.kind === "accept") offerToast.failAccept(current.requestId)
        if (_rpcTimedOut) setErrorKey("error.rpcTimeout", [], "")
        else if (response && response.error) setErrorFromApi(response.error, "error.rpcFailed", "")
        else setErrorFromApi(null, "error.rpcFailed", _rpcError || raw)
        clearActionStatus()
      }
    } else if (current.kind === "snapshot") {
      _snapshotFailures = 0
      applySnapshot(response.result)
    } else {
      if (current.clearPayload) clearPayload(true)
      clearError()
      if (current.successStatusKey !== "") setActionStatus(current.successStatusKey, [])
      else clearActionStatus()
      queueSnapshot()
    }
    runNextRpc()
  }

  function applySnapshot(snapshot) {
    if (!snapshot || !snapshot.daemon || !(snapshot.devices instanceof Array) || !(snapshot.transfers instanceof Array)) {
      setErrorKey("error.invalidSnapshot", [], "")
      return
    }
    daemon = snapshot.daemon
    devices = snapshot.devices
    var nextIncoming = snapshot.incoming || null
    if (nextIncoming && nextIncoming.id && nextIncoming.sender) {
      var nextOfferId = String(nextIncoming.id)
      if (nextOfferId !== _autoAcceptedOfferId && autoAcceptEnabled && isTrusted(nextIncoming.sender.fingerprint)) {
        // Set autoAcceptedId before updating incoming so Toast goes straight
        // to the accepted stage without a 1-frame offer flicker.
        offerToast.autoAcceptedId = nextOfferId
      }
    }
    incoming = nextIncoming
    transfers = snapshot.transfers
    ready = String(snapshot.daemon.status || "") === "running"
    phase = ready ? "running" : String(snapshot.daemon.status || "unavailable")
    if (snapshot.error && snapshot.error.message) setErrorFromApi(snapshot.error, "", snapshot.error.message)
    syncTrustedAliasesFromSnapshot(snapshot)
    maybeAutoAccept()
    rememberFinished(snapshot.transfers)
  }

  function maybeAutoAccept() {
    var offer = incoming
    if (!offer || !offer.id || !offer.sender) return
    var id = String(offer.id)
    // One accept per offer id: snapshots poll every 450ms and would otherwise
    // re-send accept (or flicker) until the daemon drops the pending offer.
    if (id === _autoAcceptedOfferId) return
    if (!autoAcceptEnabled || !isTrusted(offer.sender.fingerprint)) return
    _autoAcceptedOfferId = id
    // Drive the accepted → saved notification exactly like the manual Accept
    // path, so an auto-accepted transfer still shows up as saved.
    offerToast.autoAcceptedId = id
    offerToast.forceAccept(id)
    acceptRequest(id)
  }

  function rememberFinished(list) {
    if (!Array.isArray(list)) return
    if (!saveHistory) {
      var seenOff = _seenFinishedTransfers
      for (var i = 0; i < list.length; i++) {
        var transfer = list[i]
        if (!transfer) continue
        var state = String(transfer.state || "")
        if (state !== "completed" && state !== "declined" && state !== "cancelled" && state !== "failed") continue
        var files = transfer.files instanceof Array ? transfer.files : []
        if (String(transfer.direction || "") === "outgoing" && files.length === 1)
          cleanupOutgoingClipboardTemp(String(files[0].name || ""))
        // History is off, but Send again must still track the latest device;
        // the seen set stops poll snapshots from re-applying old transfers.
        if (state === "completed" && String(transfer.direction || "") === "outgoing" && transfer.peer && transfer.id) {
          var seenId = String(transfer.id)
          if (!seenOff[seenId]) {
            var peerFingerprintOff = String(transfer.peer.fingerprint || "")
            if (peerFingerprintOff !== "") {
              seenOff[seenId] = true
              lastDevice = { fingerprint: peerFingerprintOff, alias: safeRemote(transfer.peer.alias) }
            }
          }
        }
      }
      _seenFinishedTransfers = seenOff
      return
    }
    var current = Array.isArray(history) ? history.slice() : []
    var historyDirty = false
    for (var i = 0; i < list.length; i++) {
      var transfer = list[i]
      if (!transfer || !transfer.id) continue
      var state = String(transfer.state || "")
      if (state !== "completed" && state !== "declined" && state !== "cancelled" && state !== "failed") continue
      var files = transfer.files instanceof Array ? transfer.files : []
      if (String(transfer.direction || "") === "outgoing" && files.length === 1)
        cleanupOutgoingClipboardTemp(String(files[0].name || ""))
      var entry = {
        id: String(transfer.id),
        direction: String(transfer.direction || "") === "incoming" ? "in" : "out",
        state: state,
        name: files.length === 1
          ? String(files[0].name || "item")
          : String(transfer.fileCount || files.length || 1) + " items",
        fileCount: Number(transfer.fileCount || files.length || 1),
        peer: transfer.peer && transfer.peer.alias ? String(transfer.peer.alias) : "",
        path: (String(transfer.direction || "") === "incoming" && state === "completed" && files.length > 0)
          ? String(files[0].destinationPath || "")
          : "",
        bytes: Number(transfer.totalBytes || 0),
        at: Number(transfer.finishedAt && Date.parse(transfer.finishedAt)
          ? Date.parse(transfer.finishedAt)
          : (transfer.updatedAt && Date.parse(transfer.updatedAt) ? Date.parse(transfer.updatedAt) : Date.now())),
        ok: state === "completed"
      }
      var replaced = false
      for (var j = 0; j < current.length; j++) {
        if (current[j].id !== entry.id) continue
        if (current[j].state === entry.state) { replaced = true; break }
        current.splice(j, 1)
        break
      }
      if (replaced) continue
      // Only a newly observed success updates the send-again target; re-seeing
      // old history entries must not clobber it with a stale device.
      if (state === "completed" && entry.direction === "out" && transfer.peer) {
        var seenNow = _seenFinishedTransfers
        if (!seenNow[entry.id]) {
          seenNow[entry.id] = true
          _seenFinishedTransfers = seenNow
          var peerFingerprint = String(transfer.peer.fingerprint || "")
          if (peerFingerprint !== "")
            lastDevice = { fingerprint: peerFingerprint, alias: safeRemote(transfer.peer.alias) }
        }
      }
      current.unshift(entry)
      historyDirty = true
    }
    if (historyDirty) {
      if (current.length > 24) current = current.slice(0, 24)
      history = current
      persistHistory()
    }
  }

  function persistHistory() {
    if (!saveHistory) return
    try {
      historyFile.setText(JSON.stringify(history, null, 2))
    } catch (error) {}
  }

  function loadHistory(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "[]")) } catch (error) { data = null }
    var out = []
    if (Array.isArray(data)) {
      for (var i = 0; i < data.length && i < 24; i++) {
        var entry = data[i]
        if (!entry || !entry.id || !entry.name) continue
        out.push(entry)
      }
    }
    history = saveHistory ? out : []
  }

  function clearHistory() {
    history = []
    persistHistory()
  }

  function openPath(path) {
    var target = String(path || "")
    if (target === "") return
    // nautilus --select highlights the file; fall back to opening its folder.
    Quickshell.execDetached([
      "bash", "-c",
      "command -v nautilus >/dev/null 2>&1 && nautilus --select \"$1\" || xdg-open \"$(dirname \"$1\")\"",
      "open-saved-file", target
    ])
  }

  function isFingerprint(value) {
    return /^[0-9a-f]{64}$/i.test(String(value || ""))
  }

  function isTrusted(fingerprint) {
    var value = String(fingerprint || "").toLowerCase()
    if (value === "") return false
    var list = Array.isArray(trustedFingerprints) ? trustedFingerprints : []
    for (var i = 0; i < list.length; i++)
      if (String(list[i] || "").toLowerCase() === value) return true
    return false
  }

  function trustedLabel(fingerprint) {
    var value = String(fingerprint || "")
    var shortFp = value.slice(0, 8) + "…"
    var key = value.toLowerCase()
    var alias = trustedAliases && trustedAliases[key] ? String(trustedAliases[key]).trim() : ""
    return alias !== "" ? (alias + " (" + shortFp + ")") : shortFp
  }

  function _copyAliases(source) {
    var copy = ({})
    if (!source || typeof source !== "object") return copy
    for (var key in source) {
      if (Object.prototype.hasOwnProperty.call(source, key)) copy[key] = source[key]
    }
    return copy
  }

  function setTrusted(fingerprint, trusted, alias) {
    var value = String(fingerprint || "")
    if (!isFingerprint(value)) return
    var key = value.toLowerCase()
    var list = []
    var current = Array.isArray(trustedFingerprints) ? trustedFingerprints : []
    for (var i = 0; i < current.length; i++) {
      var item = String(current[i] || "")
      if (!isFingerprint(item) || item.toLowerCase() === key) continue
      list.push(item)
    }
    var aliases = _copyAliases(trustedAliases)
    if (trusted === true) {
      list.push(value)
      var rawAlias = alias !== undefined && alias !== null ? String(alias).trim() : ""
      if (rawAlias !== "") aliases[key] = safeRemote(rawAlias)
    } else {
      delete aliases[key]
    }
    trustedFingerprints = list
    trustedAliases = aliases
    persistTrusted()
  }

  function syncTrustedAliasesFromSnapshot(snapshot) {
    if (!snapshot) return
    var changed = false
    var aliases = _copyAliases(trustedAliases)
    var seen = []
    if (snapshot.devices instanceof Array) {
      for (var i = 0; i < snapshot.devices.length; i++) {
        var dev = snapshot.devices[i]
        if (dev && dev.fingerprint && dev.alias) seen.push({ fp: dev.fingerprint, alias: dev.alias })
      }
    }
    if (snapshot.incoming && snapshot.incoming.sender && snapshot.incoming.sender.fingerprint && snapshot.incoming.sender.alias) {
      seen.push({ fp: snapshot.incoming.sender.fingerprint, alias: snapshot.incoming.sender.alias })
    }
    for (var j = 0; j < seen.length; j++) {
      var fp = String(seen[j].fp || "").toLowerCase()
      if (!isFingerprint(fp) || !isTrusted(fp)) continue
      var cleaned = safeRemote(seen[j].alias)
      if (cleaned !== "" && aliases[fp] !== cleaned) {
        aliases[fp] = cleaned
        changed = true
      }
    }
    if (changed) {
      trustedAliases = aliases
      persistTrusted()
    }
  }

  function persistTrusted() {
    try {
      trustedFile.setText(JSON.stringify({
        version: 1,
        trusted: trustedFingerprints,
        aliases: trustedAliases
      }, null, 2))
    } catch (error) {}
  }

  function loadTrusted(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "{}")) } catch (error) { data = null }
    var out = []
    var aliases = ({})
    if (data && Number(data.version) === 1 && data.aliases && typeof data.aliases === "object") {
      for (var mapKey in data.aliases) {
        if (!Object.prototype.hasOwnProperty.call(data.aliases, mapKey)) continue
        var fpKey = String(mapKey || "").toLowerCase()
        if (!isFingerprint(fpKey)) continue
        var mapAlias = String(data.aliases[mapKey] || "").trim()
        if (mapAlias !== "") aliases[fpKey] = safeRemote(mapAlias)
      }
    }
    var list = data && Number(data.version) === 1 && Array.isArray(data.trusted) ? data.trusted : []
    for (var i = 0; i < list.length; i++) {
      var entry = list[i]
      var value = ""
      var entryAlias = ""
      if (typeof entry === "string") {
        value = entry
      } else if (entry && typeof entry === "object") {
        value = String(entry.fingerprint || "")
        entryAlias = String(entry.alias || "").trim()
      }
      if (!isFingerprint(value)) continue
      var key = value.toLowerCase()
      var duplicate = false
      for (var j = 0; j < out.length; j++)
        if (out[j].toLowerCase() === key) duplicate = true
      if (!duplicate) out.push(value)
      if (entryAlias !== "") aliases[key] = safeRemote(entryAlias)
    }
    trustedFingerprints = out
    trustedAliases = aliases
  }

  function clearTrustedDevices() {
    trustedFingerprints = []
    trustedAliases = ({})
    persistTrusted()
  }

  function loadLocalSettings(raw) {
    var data = null
    try { data = JSON.parse(String(raw || "{}")) } catch (error) { data = null }
    if (!data || Number(data.version) !== 1) return
    var prevSig = launchSignature()
    receiverEnabled = data.receiver !== false
    bannerEnabled = data.banner !== false
    autoAcceptEnabled = data.autoAccept !== false
    saveHistory = data.saveHistory !== false
    localAlias = typeof data.alias === "string" ? data.alias.trim() : ""
    localDestination = typeof data.destination === "string" ? data.destination.trim() : ""
    if (!saveHistory) {
      history = []
      try { historyFile.setText("[]") } catch (error) {}
    }
    if (!receiverEnabled) pauseReceiver()
    else if (daemonProcess.running && _launchSignature !== "" && launchSignature() !== prevSig)
      restartDaemon()
  }

  function persistLocalSettings() {
    try {
      settingsFile.setText(JSON.stringify({
        version: 1,
        receiver: receiverEnabled,
        banner: bannerEnabled,
        autoAccept: autoAcceptEnabled,
        saveHistory: saveHistory,
        alias: localAlias,
        destination: localDestination
      }, null, 2))
    } catch (error) {}
  }

  function setLocalAlias(value) {
    var next = String(value || "").replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, 128)
    if (next === localAlias) return
    var prevSig = launchSignature()
    localAlias = next
    persistLocalSettings()
    if (daemonProcess.running && _launchSignature !== "" && launchSignature() !== prevSig)
      restartDaemon()
  }

  function setLocalDestination(value) {
    var next = String(value || "").trim()
    if (next === localDestination) return
    var prevSig = launchSignature()
    localDestination = next
    persistLocalSettings()
    if (daemonProcess.running && _launchSignature !== "" && launchSignature() !== prevSig)
      restartDaemon()
  }

  function requestDaemonShutdown() {
    if (!daemonProcess.running || shutdownProcess.running) return
    shutdownProcess.command = [controllerPath, "shutdown"]
    shutdownProcess.running = true
  }

  function pauseReceiver() {
    _rpcQueue = []
    _snapshotQueued = false
    _currentRpc = null
    if (rpcProcess.running) rpcProcess.running = false
    _restartRequested = false
    _intentionalStop = true
    requestDaemonShutdown()
    ready = false
    phase = "paused"
  }

  function resumeReceiver() {
    _intentionalStop = false
    if (appMode) {
      phase = "app-running"
      return
    }
    if (daemonProcess.running) {
      // The old daemon is still exiting from the pause: restart immediately
      // when it lands instead of taking the failure backoff path.
      _restartRequested = true
      phase = "starting"
      return
    }
    // No daemon to wait for: a still-running shutdown RPC is stale and must
    // not be allowed to connect to the daemon we are about to start.
    if (shutdownProcess.running) shutdownProcess.running = false
    startDaemon()
  }

  function setSetting(key, enabled) {
    enabled = enabled === true
    if (key === "receiver") {
      receiverEnabled = enabled
      if (enabled) resumeReceiver()
      else pauseReceiver()
    } else if (key === "banner") {
      bannerEnabled = enabled
    } else if (key === "autoAccept") {
      autoAcceptEnabled = enabled
    } else if (key === "saveHistory") {
      if (!enabled) {
        history = []
        try { historyFile.setText("[]") } catch (error) {}
      }
      saveHistory = enabled
    } else {
      return
    }
    persistLocalSettings()
  }

  function loadShellConfig(raw) {
    var config = null
    try { config = JSON.parse(String(raw || "{}")) } catch (error) { config = null }
    var moduleId = (manifest && manifest.id) ? String(manifest.id) : ""
    var entries = []
    if (config && Array.isArray(config.plugins)) entries = entries.concat(config.plugins)
    var layout = config && config.bar && config.bar.layout ? config.bar.layout : null
    if (layout) {
      var sections = ["left", "center", "right"]
      for (var s = 0; s < sections.length; s++) {
        var list = Array.isArray(layout[sections[s]]) ? layout[sections[s]] : []
        entries = entries.concat(list)
      }
    }
    var entry = null
    for (var i = 0; i < entries.length; i++) {
      if (entries[i] && String(entries[i].id || "") === moduleId) { entry = entries[i]; break }
    }
    var previousAlias = String(pluginSettings.alias || "")
    var previousDestination = String(pluginSettings.destination || "")
    var next = ({})
    if (entry) {
      for (var key in entry) if (key !== "id") next[key] = entry[key]
    }
    pluginSettings = next

    // Relaunch the daemon only when the derived flags actually changed; the
    // next natural start picks new settings for free.
    var aliasChanged = String(pluginSettings.alias || "") !== previousAlias
    var destinationChanged = String(pluginSettings.destination || "") !== previousDestination
    if ((aliasChanged || destinationChanged) && daemonProcess.running &&
        _launchSignature !== "" && launchSignature() !== _launchSignature)
      restartDaemon()
  }

  function handleAppProbe(detected) {
    if (detected === appMode) return
    appMode = detected
    if (detected) {
      // The user opened the LocalSend app: free port 53317 for it.
      _rpcQueue = []
      _snapshotQueued = false
      _currentRpc = null
      if (rpcProcess.running) rpcProcess.running = false
      if (daemonProcess.running) {
        _intentionalStop = true
        requestDaemonShutdown()
      }
      ready = false
      phase = "app-running"
    } else {
      if (!receiverEnabled) {
        phase = "paused"
        return
      }
      _intentionalStop = false
      if (!daemonProcess.running) startDaemon()
    }
  }

  function refresh() {
    queueRpc("refresh", ["refresh"], "status.searching", false)
  }

  function chooseFiles() {
    startChooser("files")
  }

  function chooseFolder() {
    startChooser("folder")
  }

  function chooseDestination() {
    if (destChooserProcess.running) return
    _destChooserOutput = ""
    _destChooserError = ""
    destChooserProcess.command = ["omarchy-file-select", "--title", strings.t("chooser.destinationTitle"), "--directory"]
    destChooserProcess.running = true
  }

  function finishDestChooser(exitCode) {
    if (exitCode === 1) return
    if (exitCode !== 0) {
      setErrorFromApi(null, "error.folderChooserFailed", _destChooserError)
      return
    }
    var lines = String(_destChooserOutput || destChooserStdout.text || "").replace(/\r/g, "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var chosen = String(lines[i] || "").trim()
      if (chosen !== "") {
        setLocalDestination(chosen)
        setActionStatus("status.destinationUpdated", [])
        Quickshell.execDetached(["omarchy-shell", "-q", "shell", "summon", "anson.localsend"])
        break
      }
    }
  }

  function startChooser(mode) {
    if (chooserProcess.running) return
    _chooserMode = mode
    _chooserOutput = ""
    _chooserError = ""
    chooserProcess.command = mode === "folder"
      ? ["omarchy-file-select", "--title", strings.t("chooser.folderTitle"), "--directory"]
      : ["omarchy-file-select", "--title", strings.t("chooser.filesTitle"), "--multiple"]
    chooserProcess.running = true
  }

  function chooseClipboard() {
    // Clipboard tile: an image or video on the Wayland clipboard goes through
    // the files pipeline as a normal transfer (the receiver accepts like any
    // file); text without media keeps the daemon's clipboard-message path.
    _clipboardSeq++
    _clipboardProbeSeq = _clipboardSeq
    if (clipboardTypeProbe.running) clipboardTypeProbe.running = false
    _clipboardTypeOutput = ""
    _clipboardUriListProbe = false
    // Bounded and time-boxed: a stalled or oversized paste must not block
    // or grow the probe unboundedly.
    clipboardTypeProbe.command = ["bash", "-c", "set -o pipefail; timeout 10 wl-paste --list-types 2>/dev/null | head -c 65536"]
    clipboardTypeProbe.running = true
  }

  function clipboardFallback() {
    discardStagedClipboardTemp()
    payloadKind = "clipboard"
    payloadSource = "clipboard-text"
    selectedPaths = []
    _payloadName = ""
    _payloadCount = 0
    _payloadBytes = 0
    setActionStatus("status.chooseDevice", [])
  }

  function enqueueClipboardCleanup(fileName) {
    fileName = String(fileName || "")
    if (!/^clip-[0-9]+-[a-z0-9]+\.[a-z0-9-]+$/i.test(fileName)) return
    if (_cleanedTemps[fileName]) return
    var cleaned = _cleanedTemps
    cleaned[fileName] = true
    _cleanedTemps = cleaned
    var queue = _cleanupQueue.slice()
    queue.push(fileName)
    _cleanupQueue = queue
    runNextCleanup()
  }

  function runNextCleanup() {
    if (clipboardCleanupProcess.running || _cleanupQueue.length === 0) return
    var queue = _cleanupQueue.slice()
    var fileName = queue.shift()
    _cleanupQueue = queue
    clipboardCleanupProcess.command = ["rm", "-f", "--", clipboardTempDir + "/" + fileName]
    clipboardCleanupProcess.running = true
  }

  function discardStagedClipboardTemp() {
    if (_stagedClipboardTemp === "") return
    var staleName = baseName(_stagedClipboardTemp)
    _stagedClipboardTemp = ""
    enqueueClipboardCleanup(staleName)
  }

  // Our stamped outgoing temp payloads are removed as soon as the daemon
  // reports a terminal state for that transfer.
  function cleanupOutgoingClipboardTemp(fileName) {
    enqueueClipboardCleanup(fileName)
  }

  function finishChooser(exitCode) {
    if (exitCode === 1) return
    if (exitCode !== 0) {
      setErrorFromApi(null, "error.fileChooserFailed", _chooserError)
      return
    }
    var lines = String(_chooserOutput || chooserStdout.text || "").replace(/\r/g, "").split("\n")
    var paths = []
    for (var i = 0; i < lines.length; i++) if (lines[i].length > 0) paths.push(lines[i])
    if (paths.length === 0) return
    discardStagedClipboardTemp()
    payloadKind = "files"
    payloadSource = _chooserMode === "folder" ? "folder" : "files"
    selectedPaths = paths
    _payloadName = baseName(paths[0])
    _payloadCount = paths.length
    _payloadBytes = 0
    setActionStatus("status.chooseDevice", [])
    Quickshell.execDetached(["omarchy-shell", "-q", "shell", "summon", "anson.localsend"])
  }

  function clearPayload(keepStagedTemp) {
    if (keepStagedTemp !== true) discardStagedClipboardTemp()
    payloadKind = ""
    payloadSource = ""
    selectedPaths = []
    _payloadName = ""
    _payloadCount = 0
    _payloadBytes = 0
  }

  // Image bytes > the 8 MiB cap are refused instead of silently degrading a
  // transfer; a real screenshot or clipboard photo is far below this. Video is
  // streamed from disk rather than held in memory, so its cap is only a
  // disk-fill guard, far above any real clip. Staging files live in a
  // per-user private subdirectory (never the shared /tmp), are created
  // exclusively, and get 600 permissions before any write happens.
  readonly property int clipboardImageMaxBytes: 8 * 1024 * 1024
  readonly property real clipboardVideoMaxBytes: 2147483648
  readonly property string clipboardTempDir: home + "/.cache/omarchy-localsend/clipboard"

  function applyClipboardMedia(exitCode) {
    if (_clipboardProbeSeq !== _clipboardSeq) return
    if (exitCode !== 0) {
      clipboardFallback()
      return
    }
    if (_clipboardUriListProbe) {
      _clipboardUriListProbe = false
      var files = ClipboardMedia.localFilesFromUriList(String(_clipboardTypeOutput || ""))
      if (files.length > 0) {
        discardStagedClipboardTemp()
        payloadKind = "files"
        payloadSource = "clipboard-files"
        selectedPaths = files
        _payloadName = baseName(files[0])
        _payloadCount = files.length
        _payloadBytes = 0
        setActionStatus("status.chooseDevice", [])
        return
      }
      clipboardFallback()
      return
    }
    var types = String(_clipboardTypeOutput || "").split("\n")
    for (var i = 0; i < types.length; i++) {
      if (types[i].trim() === "text/uri-list") {
        // File-manager copies: read the URI list itself, then decide whether
        // it is local files or just a text link.
        _clipboardUriListProbe = true
        _clipboardTypeOutput = ""
        // Bounded and time-boxed: a stalled or oversized paste must not block
        // or grow the probe unboundedly.
        clipboardTypeProbe.command = ["bash", "-c", "set -o pipefail; timeout 10 wl-paste --type text/uri-list 2>/dev/null | head -c 65536"]
        clipboardTypeProbe.running = true
        return
      }
    }
    var type = ClipboardMedia.bestMediaType(types)
    if (type === "") {
      clipboardFallback()
      return
    }
    var path = clipboardTempDir + "/clip-" + Date.now() + "-" + Math.floor(Math.random() * 1e9).toString(36) + "." + ClipboardMedia.extensionFor(type)
    _clipboardTempPath = path
    _clipboardMediaType = type
    // Bound the write itself (limit + 1 byte) so an oversized payload can
    // never fill the disk before the size check in finishClipboardGrab. The
    // temp directory must be a private (0700) non-symlink owned by this user,
    // and umask 077 + noclobber create the file mode 0600 before any write.
    var limit = ClipboardMedia.isVideo(type) ? clipboardVideoMaxBytes : clipboardImageMaxBytes
    clipboardMediaGrabProcess.command = [
      "bash", "-c",
      "set -o pipefail;\nset -e;\nset -C\numask 077\ndir=\"$1\"; type=\"$2\"; path=\"$3\"; limit=\"$4\"\nif [ -L \"$dir\" ]; then echo \"clipboard temp directory is a symlink\" >&2; exit 1; fi\nif [ ! -d \"$dir\" ]; then mkdir -m 700 -p \"$dir\"; fi\nif [ -L \"$dir\" ] || [ \"$(stat -c '%u' \"$dir\")\" != \"$(id -u)\" ]; then echo \"clipboard temp directory is not owned by this user\" >&2; exit 1; fi\nchmod 700 \"$dir\"\ntimeout 30 wl-paste --type \"$type\" | head -c \"$limit\" > \"$path\"\nstat -c %s \"$path\"",
      "grab-clipboard-media", clipboardTempDir, type, path, String(Math.floor(limit) + 1)
    ]
    clipboardMediaGrabProcess.running = true
  }

  function finishClipboardGrab(exitCode) {
    if (_clipboardProbeSeq !== _clipboardSeq) {
      enqueueClipboardCleanup(baseName(_clipboardTempPath))
      return
    }
    var size = parseInt(String(clipboardGrabStdout.text || ""), 10)
    if (exitCode !== 0 || !isFinite(size)) {
      enqueueClipboardCleanup(baseName(_clipboardTempPath))
      clipboardFallback()
      return
    }
    var video = ClipboardMedia.isVideo(_clipboardMediaType)
    var limit = video ? clipboardVideoMaxBytes : clipboardImageMaxBytes
    if (size > limit) {
      enqueueClipboardCleanup(baseName(_clipboardTempPath))
      setErrorKey(
        video ? "error.clipboardVideoTooLarge" : "error.clipboardImageTooLarge",
        [formatBytes(size), formatBytes(limit)],
        ""
      )
      clearActionStatus()
      return
    }
    discardStagedClipboardTemp()
    _stagedClipboardTemp = _clipboardTempPath
    payloadKind = "files"
    payloadSource = video ? "clipboard-video" : "clipboard-image"
    selectedPaths = [_clipboardTempPath]
    _payloadName = baseName(_clipboardTempPath)
    _payloadCount = 1
    _payloadBytes = size
    setActionStatus("status.chooseDevice", [])
  }

  function sendToDevice(fingerprint) {
    var device = String(fingerprint || "")
    if (device === "" || payloadKind === "") return
    if (payloadKind === "clipboard") {
      queueRpc("send", ["send-clipboard", "--device", device], "status.sendingClipboard", true)
      return
    }
    // Hand ownership of any staged clipboard temp file to the daemon transfer
    // lifecycle (cleaned up once the transfer reaches a terminal state).
    if (_stagedClipboardTemp !== "" && selectedPaths.indexOf(_stagedClipboardTemp) !== -1)
      _stagedClipboardTemp = ""
    var args = ["send-files", "--device", device]
    for (var i = 0; i < selectedPaths.length; i++) args.push("--path", String(selectedPaths[i]))
    queueRpc("send", args, "status.transferRequested", true)
  }

  function sendToLastDevice() {
    if (!lastDevice || String(lastDevice.fingerprint || "") === "") return
    if (payloadKind === "") {
      chooseClipboard()
      return
    }
    sendToDevice(lastDevice.fingerprint)
  }

  function acceptRequest(id) {
    var requestId = String(id || "")
    queueRpc("accept", ["accept", "--request", requestId], "status.transferAccepted", false, requestId)
  }

  function declineRequest(id) {
    queueRpc("decline", ["decline", "--request", String(id || "")], "status.transferDeclined", false)
  }

  function cancelTransfer(id) {
    queueRpc("cancel", ["cancel", "--transfer", String(id || "")], "status.cancellingTransfer", false)
  }

  onControllerPathChanged: if (controllerPath !== "") launchTimer.restart()

  Component.onCompleted: {
    // Prune orphaned clipboard temp files left behind by a previous shell crash.
    Quickshell.execDetached([
      "bash", "-c",
      "dir=\"$1\"; [ -d \"$dir\" ] && [ ! -L \"$dir\" ] && [ \"$(stat -c '%u' \"$dir\")\" = \"$(id -u)\" ] && find \"$dir\" -maxdepth 1 -type f -name 'clip-*' -delete",
      "prune-stale-clipboard-temps", clipboardTempDir
    ])
  }

  Component.onDestruction: {
    _intentionalStop = true
    restartTimer.stop()
    appWatchTimer.stop()
    if (_stagedClipboardTemp !== "") {
      var staleName = baseName(_stagedClipboardTemp)
      _stagedClipboardTemp = ""
      if (/^clip-[0-9]+-[a-z0-9]+\.[a-z0-9-]+$/i.test(staleName))
        Quickshell.execDetached(["rm", "-f", "--", clipboardTempDir + "/" + staleName])
    }
    if (rpcProcess.running) rpcProcess.running = false
    if (chooserProcess.running) chooserProcess.running = false
    if (destChooserProcess.running) destChooserProcess.running = false
    if (daemonProcess.running) daemonProcess.running = false
  }

  Timer {
    id: launchTimer
    interval: 100
    repeat: false
    onTriggered: root.startDaemon()
  }

  Timer {
    id: restartTimer
    interval: 1000
    repeat: false
    onTriggered: root.startDaemon()
  }

  Timer {
    id: startupTimeout
    // The launcher may download the pinned binary first (up to 300s); only
    // then does the daemon process start and report ready.
    interval: 310000
    repeat: false
    onTriggered: {
      if (!root.ready && daemonProcess.running) {
        root.setErrorKey("error.startupTimeout", [], "")
        daemonProcess.running = false
      }
    }
  }

  Timer {
    id: pollTimer
    // Poll fast while live, moderately when the panel is open with nearby
    // devices, and back off when idle (incoming daemon event wakes instantly).
    interval: root.incoming || root.hasActiveTransfer
      ? 450
      : (root.panelOpen ? (root.onlineDeviceCount > 0 ? 1500 : 5000) : 15000)
    repeat: true
    running: root.ready
    triggeredOnStart: true
    onTriggered: root.queueSnapshot()
  }

  Timer {
    id: rpcTimeout
    interval: 38000
    repeat: false
    onTriggered: {
      if (rpcProcess.running) {
        root._rpcTimedOut = true
        rpcProcess.running = false
      }
    }
  }

  Timer {
    id: actionStatusTimer
    interval: 3000
    repeat: false
    onTriggered: root.clearActionStatus()
  }

  Timer {
    id: appWatchTimer
    interval: 2500
    repeat: true
    running: root.receiverEnabled || root.appMode
    triggeredOnStart: true
    onTriggered: appProbe.running = true
  }

  Process {
    id: appProbe
    command: ["pgrep", "-x", "localsend|localsend_app"]
    running: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(exitCode) { root.handleAppProbe(exitCode === 0) }
  }

  Process {
    id: shutdownProcess
    command: []
    running: false
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(exitCode) {
      // The shutdown RPC can fail before the daemon's socket exists (still
      // downloading/starting). If a stop is still wanted, kill the launcher
      // process directly rather than leaving the receiver listening.
      if (exitCode !== 0 && (!root.receiverEnabled || root.appMode) && daemonProcess.running)
        daemonProcess.running = false
    }
  }

  Process {
    id: daemonProcess
    command: []
    running: false
    stdout: SplitParser { onRead: line => root.handleDaemonLine(line) }
    stderr: SplitParser {
      onRead: function(line) {
        var value = root.concise(line)
        if (value !== "" && !root.ready) root.setErrorRaw(value)
      }
    }
    onStarted: {
      root.phase = "starting"
      startupTimeout.restart()
    }
    onExited: function(exitCode, exitStatus) {
      startupTimeout.stop()
      root.ready = false
      root.phase = root.receiverEnabled ? "stopped" : "paused"
      root.daemon = ({})
      root.devices = []
      root.incoming = null
      root.transfers = []
      root._rpcQueue = []
      root._snapshotQueued = false
      if (offerToast.stage === "accepted") offerToast.reset()
      if (root._intentionalStop) {
        if (root.appMode) root.phase = "app-running"
        return
      }
      var immediate = root._restartRequested
      root._restartRequested = false
      // Immediate restart (resume right after pause): do not let a stale
      // shutdown RPC land on the fresh daemon.
      if (immediate && shutdownProcess.running) shutdownProcess.running = false
      root.scheduleRestart(immediate)
    }
  }

  Process {
    id: rpcProcess
    command: []
    running: false
    stdout: StdioCollector {
      id: rpcStdout
      waitForEnd: true
      onStreamFinished: root._rpcOutput = text
    }
    stderr: StdioCollector {
      id: rpcStderr
      waitForEnd: true
      onStreamFinished: root._rpcError = text
    }
    onExited: function(exitCode) { root.finishRpc(exitCode) }
  }

  FileView {
    id: shellConfigFile
    path: root.shellConfigPath
    atomicWrites: false
    watchChanges: true
    printErrors: false
    onLoaded: root.loadShellConfig(text())
    onLoadFailed: root.pluginSettings = ({})
    onFileChanged: reload()
  }

  FileView {
    id: historyFile
    path: root.statePath
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadHistory(text())
    onLoadFailed: {
      root.history = []
      Quickshell.execDetached(["mkdir", "-p", root.home + "/.local/state/omarchy"])
    }
  }

  FileView {
    id: trustedFile
    path: root.trustedStatePath
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadTrusted(text())
    onLoadFailed: {
      root.trustedFingerprints = []
      root.trustedAliases = ({})
      // The state directory normally exists (history lives there); create it
      // so a first-ever toggle can write the file.
      Quickshell.execDetached(["mkdir", "-p", root.home + "/.local/state/omarchy"])
    }
  }

  FileView {
    id: settingsFile
    path: root.settingsStatePath
    atomicWrites: true
    watchChanges: false
    printErrors: false
    onLoaded: root.loadLocalSettings(text())
    onLoadFailed: {
      // Missing file means the all-on defaults above; create the state
      // directory so the first toggle can persist.
      Quickshell.execDetached(["mkdir", "-p", root.home + "/.local/state/omarchy"])
    }
  }

  Process {
    id: chooserProcess
    command: []
    running: false
    stdout: StdioCollector {
      id: chooserStdout
      waitForEnd: true
      onStreamFinished: root._chooserOutput = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root._chooserError = text
    }
    onExited: function(exitCode) { root.finishChooser(exitCode) }
  }

  Process {
    id: destChooserProcess
    command: []
    running: false
    stdout: StdioCollector {
      id: destChooserStdout
      waitForEnd: true
      onStreamFinished: root._destChooserOutput = text
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root._destChooserError = text
    }
    onExited: function(exitCode) { root.finishDestChooser(exitCode) }
  }

  // Wayland clipboard probe for the Clipboard tile; feeding exit dispatch
  // through applyClipboardMedia. The generation guards stop a *stale* probe
  // (the tile pressed again, or the user picked a file meanwhile) from
  // overwriting a newer payload.
  Process {
    id: clipboardTypeProbe
    command: []
    running: false
    stdout: StdioCollector {
      id: clipboardTypeStdout
      waitForEnd: true
      onStreamFinished: root._clipboardTypeOutput = text
    }
    onExited: function(exitCode) { root.applyClipboardMedia(exitCode) }
  }

  Process {
    id: clipboardMediaGrabProcess
    command: []
    running: false
    stdout: StdioCollector {
      id: clipboardGrabStdout
      waitForEnd: true
    }
    stderr: StdioCollector { waitForEnd: true }
    onExited: function(exitCode) { root.finishClipboardGrab(exitCode) }
  }

  // Queued remover for temp clip-* files (validated against strict filename
  // pattern so a foreign name cannot escape the temp directory).
  Process {
    id: clipboardCleanupProcess
    command: []
    running: false
    onExited: root.runNextCleanup()
  }
}
