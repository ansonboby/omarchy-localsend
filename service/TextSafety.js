.pragma library

// Pure helpers for safely formatting dynamic/remote text before handing it
// to QML templates or Omarchy-owned UI components (whose internal Text format
// may default to Text.AutoText).

// Neutralize control characters and HTML/rich-text metacharacters so untrusted
// remote aliases or paths cannot inject markup into AutoText sinks such as
// PanelToolTip or PanelHero. Safe for both AutoText and PlainText sinks.
function neutralizeMarkup(text, fallback, maxLen) {
  var raw = (text === null || text === undefined) ? "" : String(text)
  var cleaned = raw
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .replace(/[<>&]/g, "")
    .replace(/\s+/g, " ")
    .trim()
  if (cleaned === "" && fallback !== undefined && fallback !== null)
    cleaned = String(fallback)
  var limit = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 120
  return cleaned.length > limit ? cleaned.substring(0, limit) : cleaned
}

// Single-pass positional placeholder substitution (%1, %2, ...). Unlike
// chained Qt String.prototype.arg().arg(), values containing "%1"/"%2" are
// inserted verbatim and never re-scanned by subsequent substitutions.
function formatTemplate(template, args) {
  var out = String(template || "")
  if (!Array.isArray(args) || args.length === 0) return out
  return out.replace(/%([1-9][0-9]*)/g, function(match, num) {
    var index = parseInt(num, 10) - 1
    if (index >= 0 && index < args.length && args[index] !== undefined && args[index] !== null)
      return String(args[index])
    return match
  })
}
