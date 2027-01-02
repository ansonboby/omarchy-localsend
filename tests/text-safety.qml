import QtQuick
import "../service/TextSafety.js" as TextSafety

// Self-check for markup neutralization and single-pass template formatting.
// Run: QT_QPA_PLATFORM=offscreen qml6 tests/text-safety.qml
Item {
  function check(name, actual, expected) {
    if (String(actual) !== String(expected)) {
      console.error("text-safety: FAIL " + name + ": got '" + actual + "', want '" + expected + "'")
      Qt.exit(1)
    }
  }

  Component.onCompleted: {
    check(
      "img tracker neutralized",
      TextSafety.neutralizeMarkup("<img src=\"https://example.invalid/tracker\">Phone"),
      "img src=\"https://example.invalid/tracker\"Phone"
    )
    check(
      "bold tags neutralized",
      TextSafety.neutralizeMarkup("<b>Alice</b> &amp; Bob"),
      "bAlice/b amp; Bob"
    )
    check(
      "control chars collapsed",
      TextSafety.neutralizeMarkup("My\n\t\rDevice\u0007Name"),
      "My Device Name"
    )
    check(
      "empty uses fallback",
      TextSafety.neutralizeMarkup("   <>  ", "Unknown device"),
      "Unknown device"
    )
    check(
      "length bounded",
      TextSafety.neutralizeMarkup("a".repeat(200), "", 120).length,
      120
    )
    check(
      "single-pass template keeps percent in args",
      TextSafety.formatTemplate("FROM %1  /  %2", ["Phone %2 %1", "1.2 MB"]),
      "FROM Phone %2 %1  /  1.2 MB"
    )
    check(
      "reordered placeholders supported",
      TextSafety.formatTemplate("%2 before %1", ["first", "second"]),
      "second before first"
    )
    check(
      "missing placeholder preserved",
      TextSafety.formatTemplate("Value %1 and %3", ["one"]),
      "Value one and %3"
    )
    console.log("text-safety: ok")
    Qt.exit(0)
  }
}
