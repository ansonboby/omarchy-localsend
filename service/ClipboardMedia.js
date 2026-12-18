.pragma library

// Which clipboard type the Clipboard tile grabs, and the file extension it
// saves under. Pure helpers so the self-check can exercise them without a
// running shell.

var imageTypes = ["image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp"]

// Ordered preference: PNG re-encodes nothing lossy; any other image keeps its
// bytes as-is, so screenshots and photo copies arrive unmodified. Video comes
// after images because a clipboard rarely offers both, and a video has no text
// representation worth sending.
function bestMediaType(types) {
  for (var p = 0; p < imageTypes.length; p++)
    if (types.indexOf(imageTypes[p]) !== -1) return imageTypes[p]
  for (var i = 0; i < types.length; i++)
    if (String(types[i]).indexOf("image/") === 0) return String(types[i])
  for (var v = 0; v < types.length; v++)
    if (String(types[v]).indexOf("video/") === 0) return String(types[v])
  return ""
}

// text/uri-list from a file manager: one URI per line, comments start with #.
// Only local file:// URIs become paths; anything else is dropped.
function localFilesFromUriList(text) {
  var lines = String(text || "").replace(/\r/g, "").split("\n")
  var files = []
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (line === "" || line.charAt(0) === "#") continue
    if (line.indexOf("file://") !== 0) continue
    var path = line.slice("file://".length)
    if (path.charAt(0) !== "/") continue
    try {
      path = decodeURIComponent(path)
    } catch (e) {
      continue
    }
    files.push(path)
  }
  return files
}

function isVideo(type) {
  return String(type).indexOf("video/") === 0
}

function extensionFor(type) {
  var sub = String(type).slice(String(type).indexOf("/") + 1).toLowerCase().split(";")[0]
  var map = {
    png: "png", jpeg: "jpg", webp: "webp", gif: "gif", bmp: "bmp",
    mp4: "mp4", webm: "webm", quicktime: "mov", "x-matroska": "mkv", ogg: "ogv"
  }
  if (map[sub]) return map[sub]
  // The subtype comes from whoever owns the clipboard: keep it to a plain
  // filename suffix, never a path fragment.
  var safe = sub.replace(/[^a-z0-9-]+/g, "").slice(0, 12)
  return safe === "" ? "bin" : safe
}
