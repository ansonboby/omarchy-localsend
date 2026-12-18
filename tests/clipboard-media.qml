import QtQuick
import "../service/ClipboardMedia.js" as ClipboardMedia

// Self-check for the Clipboard tile's pure media-type helpers.
// Run: QT_QPA_PLATFORM=offscreen qml6 tests/clipboard-media.qml
Item {
  function check(name, actual, expected) {
    if (String(actual) !== String(expected)) {
      console.error("clipboard-media: FAIL " + name + ": got '" + actual + "', want '" + expected + "'")
      Qt.exit(1)
    }
  }

  Component.onCompleted: {
    check("png preferred", ClipboardMedia.bestMediaType(["image/jpeg", "image/png"]), "image/png")
    check("any image", ClipboardMedia.bestMediaType(["text/plain", "image/avif"]), "image/avif")
    check("video after text", ClipboardMedia.bestMediaType(["text/plain", "video/mp4"]), "video/mp4")
    check("text only", ClipboardMedia.bestMediaType(["text/plain"]), "")
    check("mp4 extension", ClipboardMedia.extensionFor("video/mp4"), "mp4")
    check("quicktime extension", ClipboardMedia.extensionFor("video/quicktime"), "mov")
    check("unknown extension", ClipboardMedia.extensionFor("video/x-foo"), "x-foo")
    check("mime parameters stripped", ClipboardMedia.extensionFor("video/mp4; codecs=h264"), "mp4")
    check("path traversal stripped", ClipboardMedia.extensionFor("video/../../.bashrc"), "bashrc")
    check("slash only", ClipboardMedia.extensionFor("video/"), "bin")
    check("is video", ClipboardMedia.isVideo("video/webm"), true)
    check("is not video", ClipboardMedia.isVideo("image/png"), false)
    check("uri list single", JSON.stringify(ClipboardMedia.localFilesFromUriList("file:///home/u/one.txt")), JSON.stringify(["/home/u/one.txt"]))
    check("uri list multiple", JSON.stringify(ClipboardMedia.localFilesFromUriList("file:///a.txt\r\n\r\nfile:///b.txt\r\n")), JSON.stringify(["/a.txt", "/b.txt"]))
    check("uri list percent-encoded", JSON.stringify(ClipboardMedia.localFilesFromUriList("file:///home/u/My%20File.txt")), JSON.stringify(["/home/u/My File.txt"]))
    check("uri list remote ignored", JSON.stringify(ClipboardMedia.localFilesFromUriList("https://example.com/x\nfile:///keep.txt")), JSON.stringify(["/keep.txt"]))
    check("uri list comment ignored", JSON.stringify(ClipboardMedia.localFilesFromUriList("# comment\nfile:///a.txt")), JSON.stringify(["/a.txt"]))
    check("uri list empty", JSON.stringify(ClipboardMedia.localFilesFromUriList("")), JSON.stringify([]))
    console.log("clipboard-media: ok")
    Qt.exit(0)
  }
}
