.pragma library

// Decides how dropped URLs and Ctrl+V become attachments.

function localPath(raw) {
    const s = String(raw || "").trim();
    if (s.startsWith("/"))
        return s;
    const m = /^file:\/\/(localhost)?(\/[^?#]*)$/i.exec(s);
    if (!m)
        return "";
    try {
        return decodeURIComponent(m[2]);
    } catch (e) {
        return "";
    }
}

// Splits dropped URLs into local paths and how many were skipped (web links).
function droppedFiles(urls) {
    const paths = [];
    let skipped = 0;
    for (const url of (urls || [])) {
        const p = localPath(url);
        if (p === "") {
            skipped++;
            continue;
        }
        if (paths.indexOf(p) < 0)
            paths.push(p);
    }
    return {
        "paths": paths,
        "skipped": skipped
    };
}

// Ctrl+V asks the daemon for files or an image only when the clipboard has no
// ordinary text: it is empty (a screenshot) or every line is a file path/URI
// (files copied in a file manager). Anything else pastes as text.
function pasteWantsAttach(text) {
    const lines = String(text || "").split(/\r?\n/).map(l => l.trim()).filter(l => l !== "" && l !== "copy" && l !== "cut");
    if (lines.length === 0)
        return true;
    return lines.every(l => localPath(l) !== "");
}
