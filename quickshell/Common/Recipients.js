.pragma library

// Recipient parsing and validation for quick-forward and recipient inputs.

function splitTokens(rawText) {
    const src = String(rawText || "");
    const out = [];
    let cur = "";
    let inQuote = false;
    let inAngle = false;
    for (let i = 0; i < src.length; i++) {
        const ch = src[i];
        if (ch === '"' && !inAngle) {
            inQuote = !inQuote;
            cur += ch;
            continue;
        }
        if (ch === "<" && !inQuote) {
            inAngle = true;
            cur += ch;
            continue;
        }
        if (ch === ">" && !inQuote) {
            inAngle = false;
            cur += ch;
            continue;
        }
        if ((ch === "," || ch === ";") && !inQuote && !inAngle) {
            out.push(cur);
            cur = "";
            continue;
        }
        cur += ch;
    }
    out.push(cur);
    return out;
}

function extractEmail(raw) {
    const s = String(raw || "").trim();
    if (s === "" || /[\r\n]/.test(s))
        return "";
    const angle = /^[^<>]*<\s*([^<>\s]+)\s*>$/.exec(s);
    if (angle)
        return angle[1].trim();
    return s;
}

function isValidEmail(email) {
    const s = String(email || "").trim();
    if (s === "" || /[\s\r\n<>",;]/.test(s))
        return false;
    const at = s.indexOf("@");
    if (at <= 0 || at !== s.lastIndexOf("@"))
        return false;
    const local = s.slice(0, at);
    const domain = s.slice(at + 1);
    if (local.length === 0 || domain.length < 3)
        return false;
    if (domain.startsWith(".") || domain.endsWith(".") || domain.indexOf("..") !== -1)
        return false;
    const dot = domain.lastIndexOf(".");
    if (dot <= 0 || dot >= domain.length - 1)
        return false;
    return true;
}

// Parses a comma/semicolon-separated recipient string into valid normalized
// emails and invalid raw entries so callers can block sending before hitting
// the mail provider API.
function parseRecipientList(rawText) {
    const tokens = splitTokens(rawText);
    const valid = [];
    const invalid = [];
    for (let i = 0; i < tokens.length; i++) {
        const raw = tokens[i].trim();
        if (raw === "")
            continue;
        const email = extractEmail(raw);
        if (isValidEmail(email)) {
            if (valid.indexOf(email) === -1)
                valid.push(email);
        } else {
            invalid.push(raw);
        }
    }
    return {
        "valid": valid,
        "invalid": invalid
    };
}

// Replaces the last in-progress recipient fragment with the chosen contact
// email without leaving a trailing comma that invites typing a message note
// into the recipient field.
function appendSuggestion(rawText, email) {
    const clean = String(email || "").trim();
    const parts = splitTokens(rawText);
    parts[parts.length - 1] = clean;
    const out = [];
    for (let i = 0; i < parts.length; i++) {
        const item = parts[i].trim();
        if (item !== "" && out.indexOf(item) === -1)
            out.push(item);
    }
    return out.join(", ");
}
