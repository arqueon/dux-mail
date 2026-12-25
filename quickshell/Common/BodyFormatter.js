.pragma library

// Render only markup we generate from the provider's distilled text. Never
// load message HTML, remote images, CSS or executable URLs into the reader.
function escapeHtml(value) {
    return String(value).replace(/&/g, "&amp;").replace(/</g, "&lt;")
        .replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}

// Zero-width break opportunities for unbroken runs. Qt's word wrap never
// splits a single long token (raw URLs, tracking IDs, base64 blobs, ASCII
// tables) and the reading pane has no horizontal scroll, so such tokens used
// to overflow past the right edge. U+200B is a mandatory break point (UAX #14
// LB8) that Qt honors, so sprinkle it into long runs. Applied only to
// display text: href targets and other attributes stay byte-exact.
var SOFT_BREAK = "\u200b";

function stripSoftBreaks(value) {
    if (value === undefined || value === null)
        return "";
    return String(value).replace(/\u200b/g, "").replace(/\u2029/g, "\n");
}

function softenRuns(value) {
    return String(value).replace(/[^\s\u0001\u200b]{48,}/g, function (token) {
        // Stash markers (\x01N\x01) and existing soft breaks split runs, so
        // re-processing (e.g. nested quotes) never doubles them or corrupts
        // a marker.
        return token.replace(/(.{24})/g, "$1" + SOFT_BREAK);
    });
}

function safeUrl(value) {
    return /^(https?:\/\/[^\s/?#]+|mailto:[^\s@]+@[^\s@]+)[^\s]*$/i.test(value)
        && !/[\x00-\x20\x7f<>"'\\]/.test(value);
}

function unwrapUrl(value) {
    const s = String(value || "").trim();
    const m = s.match(/^https?:\/\/(?:www\.)?google\.[a-z.]+\/url\?([^\s#]+)$/i);
    if (m) {
        const parts = m[1].split("&");
        for (let i = 0; i < parts.length; i++) {
            const kv = parts[i].split("=");
            if ((kv[0] === "q" || kv[0] === "url") && kv.length > 1) {
                try {
                    const decoded = decodeURIComponent(kv.slice(1).join("=").replace(/\+/g, "%20"));
                    if (safeUrl(decoded))
                        return decoded;
                } catch (e) {}
            }
        }
    }
    return s;
}

function readBracketed(str, openIdx, maxLen) {
    if (str[openIdx] !== "[")
        return null;
    const limit = Math.min(str.length, openIdx + (maxLen || 2000));
    let depth = 0;
    for (let i = openIdx; i < limit; i++) {
        const ch = str[i];
        if (ch === "\\") {
            i++;
            continue;
        }
        if (ch === "[") {
            depth++;
        } else if (ch === "]") {
            depth--;
            if (depth === 0)
                return { content: str.slice(openIdx + 1, i), endIdx: i };
        }
    }
    return null;
}

function readParenDest(str, openIdx, isImage) {
    if (str[openIdx] !== "(")
        return null;
    const limit = str.length;
    let i = openIdx + 1;
    while (i < limit && /[ \t\n]/.test(str[i]))
        i++;
    if (i >= limit)
        return null;
    if (str[i] === ")")
        return { url: "", endIdx: i };

    let rawUrl = "";
    if (str[i] === "<") {
        const closeAngle = str.indexOf(">", i + 1);
        if (closeAngle === -1 || closeAngle >= limit)
            return null;
        rawUrl = str.slice(i + 1, closeAngle).trim().replace(/\s+/g, "%20");
        i = closeAngle + 1;
        while (i < limit && str[i] !== ")") {
            if (str[i] === "\\")
                i++;
            i++;
        }
        if (i >= limit || str[i] !== ")")
            return null;
        return { url: rawUrl, endIdx: i };
    }

    // Scan up to matching ')' tracking nested parentheses and quotes.
    let depth = 1;
    let inQuote = "";
    const contentStart = i;
    while (i < limit && depth > 0) {
        const ch = str[i];
        if (ch === "\\") {
            i += 2;
            continue;
        }
        if (inQuote !== "") {
            if (ch === inQuote)
                inQuote = "";
            i++;
            continue;
        }
        if (ch === '"' || ch === "'") {
            // Treat as a title quote only when preceded by whitespace.
            if (i > contentStart && /\s/.test(str[i - 1])) {
                inQuote = ch;
                i++;
                continue;
            }
        }
        if (ch === "(") {
            depth++;
        } else if (ch === ")") {
            depth--;
            if (depth === 0)
                break;
        }
        i++;
    }
    if (depth !== 0 || i >= limit)
        return null;

    const endIdx = i;
    let inner = str.slice(contentStart, endIdx).trim();
    // Strip optional trailing Markdown title: url "title" or url 'title'.
    inner = inner.replace(/\s+(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')\s*$/, "").trim();
    if (isImage)
        return { url: inner, endIdx: endIdx };

    // Collapse line wraps inside URLs and percent-encode any residual spaces.
    inner = inner.replace(/\s*\n\s*/g, "").replace(/ /g, "%20");
    return { url: inner, endIdx: endIdx };
}

function stripNestedImages(label) {
    let out = "";
    let i = 0;
    while (i < label.length) {
        if (label[i] === "!" && label[i + 1] === "[") {
            const br = readBracketed(label, i + 1, 1500);
            if (br) {
                let after = br.endIdx + 1;
                if (label[after] === " " && label[after + 1] === "(")
                    after++;
                if (label[after] === "(") {
                    const dest = readParenDest(label, after, true);
                    if (dest) {
                        const alt = br.content.replace(/\\([\[\]])/g, "$1").trim();
                        if (alt !== "" && !/^(?:spacer|pixel|1x1|blank|image\d*\.[a-z0-9]+)$/i.test(alt))
                            out += alt;
                        i = dest.endIdx + 1;
                        continue;
                    }
                }
            }
        }
        out += label[i++];
    }
    return out;
}

function collapseMultilineMarkdownLinks(text) {
    // Preserve fenced code blocks untouched while flattening multi-line
    // ![alt](url) and [label](url) tokens so block splitting never breaks them.
    const parts = text.split(/(^\s*```[\s\S]*?^\s*```)/m);
    for (let p = 0; p < parts.length; p += 2) {
        const seg = parts[p];
        let out = "";
        let i = 0;
        while (i < seg.length) {
            const isImg = seg[i] === "!" && seg[i + 1] === "[";
            const brIdx = isImg ? i + 1 : (seg[i] === "[" ? i : -1);
            if (brIdx !== -1) {
                const br = readBracketed(seg, brIdx, 1500);
                if (br && !br.content.includes("```")) {
                    let after = br.endIdx + 1;
                    while (after < seg.length && (seg[after] === " " || seg[after] === "\t"))
                        after++;
                    if (seg[after] === "(" && (after === br.endIdx + 1 || isImg || /^\(\s*<?(?:https?:|mailto:)/i.test(seg.slice(after, after + 24)))) {
                        const dest = readParenDest(seg, after, isImg);
                        if (dest && (br.content.includes("\n") || seg.slice(after, dest.endIdx + 1).includes("\n") || after > br.endIdx + 1)) {
                            let cleanContent = br.content
                                .replace(/^\s*#{1,6}\s+/gm, "**")
                                .replace(/\s*\n+\s*/g, " ")
                                .trim();
                            // Close any '**' opened by heading-inside-link normalization.
                            if ((cleanContent.match(/\*\*/g) || []).length % 2 === 1)
                                cleanContent += "**";
                            const cleanDest = seg.slice(after + 1, dest.endIdx).replace(/\s*\n+\s*/g, " ").trim();
                            out += (isImg ? "![" : "[") + cleanContent + "](" + cleanDest + ")";
                            i = dest.endIdx + 1;
                            continue;
                        }
                    }
                }
            }
            out += seg[i++];
        }
        parts[p] = out;
    }
    return parts.join("");
}

function normalizePlainEmail(text) {
    let s = String(text || "").replace(/\r\n?/g, "\n");
    // Join soft-wrapped Gmail plain-text "<https://...>" link lines to their label line (including inside > quotes).
    s = s.replace(/([^\n\s>])\n(?:[ \t]*>[ \t]*)?[ \t]*(<https?:\/\/[^\s<>]+>)/gi, "$1 $2");
    // Collapse "https://example.org <https://example.org>" duplicate URL pairs.
    s = s.replace(/(https?:\/\/[^\s<>*]+)[ \t]+<(https?:\/\/[^\s<>]+)>/gi,
        (m, u1, u2) => "[" + u1.replace(/[.,;!?:)\]}]+$/, "") + "](" + unwrapUrl(u2) + ")");
    // Convert "domain.tld <https://...>" into a proper markdown link.
    s = s.replace(/([a-zA-Z0-9][\w.-]*\.[a-zA-Z]{2,}(?:\/[^\s<>*]*)?)[ \t]+<(https?:\/\/[^\s<>]+)>/g,
        (m, label, url) => "[" + label + "](" + unwrapUrl(url) + ")");
    // Unwrap standalone angle-bracket URLs "<https://...>" or "<mailto:...>".
    s = s.replace(/<(https?:\/\/[^\s<>]+|mailto:[^\s<>]+)>/gi,
        (m, url) => unwrapUrl(url));
    // Convert angle-bracket email addresses "<user@domain>" into mailto links.
    s = s.replace(/<([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})>/g,
        "[$1](mailto:$1)");
    return collapseMultilineMarkdownLinks(s);
}

function replaceMarkdownImagesAndLinks(s, anchor, put, linkLabel) {
    let out = "";
    let i = 0;
    while (i < s.length) {
        // Standalone Markdown image: ![alt](url "optional title")
        if (s[i] === "!" && s[i + 1] === "[") {
            const br = readBracketed(s, i + 1, 1500);
            if (br) {
                let after = br.endIdx + 1;
                if (s[after] === " " && s[after + 1] === "(")
                    after++;
                if (s[after] === "(") {
                    const dest = readParenDest(s, after, true);
                    if (dest) {
                        const alt = br.content.replace(/\\([\[\]])/g, "$1").trim();
                        if (alt !== "" && !/^(?:spacer|pixel|1x1|blank|image\d*\.[a-z0-9]+)$/i.test(alt))
                            out += put(escapeHtml(alt));
                        i = dest.endIdx + 1;
                        continue;
                    }
                }
                // Reference-style image ![alt][ref] -> keep alt text only.
                if (s[after] === "[") {
                    const ref = readBracketed(s, after, 200);
                    if (ref) {
                        const alt = br.content.replace(/\\([\[\]])/g, "$1").trim();
                        if (alt !== "")
                            out += put(escapeHtml(alt));
                        i = ref.endIdx + 1;
                        continue;
                    }
                }
            }
        }
        // Markdown link (including linked images [![alt](img)](url)): [label](url "title")
        if (s[i] === "[") {
            const br = readBracketed(s, i, 2000);
            if (br) {
                let after = br.endIdx + 1;
                if (s[after] === " " && /^\(\s*<?(?:https?:|mailto:)/i.test(s.slice(after, after + 24)))
                    after++;
                if (s[after] === "(") {
                    const dest = readParenDest(s, after, false);
                    if (dest) {
                        const cleanedLabel = stripNestedImages(br.content)
                            .replace(/\\([\[\]])/g, "$1")
                            .replace(/\s+/g, " ")
                            .trim();
                        const finalLabel = cleanedLabel !== "" ? cleanedLabel : (dest.url !== "" ? linkLabel : "");
                        if (finalLabel !== "")
                            out += put(anchor(dest.url, finalLabel));
                        i = dest.endIdx + 1;
                        continue;
                    }
                }
            }
        }
        out += s[i++];
    }
    return out;
}

function inline(text, color, linkLabel, markdownItalics, monoFont) {
    const stash = [];
    const put = html => "\x01" + (stash.push(html) - 1) + "\x01";
    const singleStarTag = markdownItalics ? "i" : "b";
    // Monospace family for inline code / attachment chips, when provided.
    const codeOpen = monoFont ? '<code style="font-family:\'' + monoFont + '\'">' : "<code>";
    const emphasis = value => escapeHtml(softenRuns(value))
        .replace(/\*\*\*([^*\n]+)\*\*\*/g, "<b><i>$1</i></b>")
        .replace(/\*\*([^*\n]+(?:\n[^*\n]+)?)\*\*/g, "<b>$1</b>")
        .replace(/(^|[\s(«"'])__([^_\n]+)__(?=$|[\s.,!?:;)»"'])/g, "$1<b>$2</b>")
        .replace(/~~([^~\n]+)~~/g, "<s>$1</s>")
        .replace(/(^|[\s(«"'])\*([^*\n]+?)\s*\*(?=$|[\s.,!?:;)»"'])/g, "$1<" + singleStarTag + ">$2</" + singleStarTag + ">")
        .replace(/(^|[\s(«"'])\*([^\s*][^*]*?)\s*\*(?=$|[\s.,!?:;)»"'])/g, "$1<" + singleStarTag + ">$2</" + singleStarTag + ">")
        .replace(/(^|[\s(«"'])\*([^\s*][^*]*?)\s+\*(?=\S)/g, "$1<" + singleStarTag + ">$2</" + singleStarTag + "> ")
        .replace(/(^|[\s(«"'])_([^\s_][^_\n]*?)_(?=$|[\s.,!?:;)»"'])/g, "$1<i>$2</i>");
    const anchor = (rawUrl, label) => {
        const url = unwrapUrl(rawUrl);
        return safeUrl(url)
            ? '<a href="' + escapeHtml(url) + '" style="color:' + color + '; text-decoration:underline;"><font color="' + color + '">' + emphasis(label) + '</font></a>'
            : emphasis(label);
    };
    let s = text.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, "");
    s = s.replace(/``([\s\S]*?)``/g, (m, code) => {
        const cleaned = code.replace(/^ | $/g, "");
        return cleaned !== "" ? put(codeOpen + escapeHtml(softenRuns(cleaned)) + '</code>') : m;
    });
    s = s.replace(/`([^`\n]+)`/g, (m, code) => put(codeOpen + escapeHtml(softenRuns(code)) + '</code>'));
    s = s.replace(/!\[([^\]]*)\]\(\s*data:[^)\s]*\)?/gi, (m, alt) => alt.trim() ? put(escapeHtml(alt.trim())) : "");
    s = s.replace(/\[image:\s*([^\]]+)\]/gi, (m, alt) => put(codeOpen + '[' + escapeHtml(alt.trim()) + ']' + '</code>'));
    s = replaceMarkdownImagesAndLinks(s, anchor, put, linkLabel);
    s = s.replace(/(?:https?:\/\/|mailto:)[^\s<>"'\x01]+/gi, rawUrl => {
        const cleanRaw = rawUrl.replace(/[.,;!?:)\]}*]+$/, "");
        const tail = rawUrl.substring(cleanRaw.length);
        const clean = unwrapUrl(cleanRaw);
        const label = clean.length > 72 ? clean.substring(0, 68) + "…" : clean;
        return put(anchor(clean, label)) + tail;
    });
    // Bare domain names (e.g. plataformas.udgplus.udg.mx) outside stashed links/code.
    s = s.replace(/(^|[\s(«"'\x01>])((?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+(?:udg\.mx|gob\.mx|edu\.mx|org\.mx|com\.mx|mx|org|com|net|edu|gov|io|dev|app|ai)(?:\/[^\s<>"'\x01)*\]».,;!?]*)?)/g,
        (m, pre, domain) => pre + put(anchor("https://" + domain, domain)));
    s = emphasis(s).replace(/\\([\\*_{}\[\]()#+.!~-])/g, "$1").replace(/\n/g, "<br>");
    for (let i = stash.length - 1; i >= 0; i--)
        s = s.split("\x01" + i + "\x01").join(stash[i]);
    return s;
}

// formatBlocks renders distilled email text or Markdown into an array of HTML
// chunks, keeping each chunk well below Qt Quick's QQuickTextEdit
// largeTextSizeThreshold (10,000 chars) and isolating tables/code blocks so
// QTextDocument viewport culling never skips sections on large drafts/emails.
function formatBlocks(text, options) {
    options = options || {};
    const safeHex = (value, fallback) => /^#[0-9a-f]{3,8}$/i.test(String(value)) ? String(value) : fallback;
    const color = safeHex(options.linkColor, "#517cbb");
    const quoteColor = safeHex(options.quoteColor, color);
    // Optional presentation tokens (validated the same way as the colors).
    const headingColor = safeHex(options.headingColor, "");
    const codeBg = safeHex(options.codeBg, "");
    const tableHeaderColor = safeHex(options.tableHeaderColor, "");
    const monoFont = (typeof options.monoFont === "string" && options.monoFont !== "" && /^['A-Za-z0-9 ,\-]{1,64}$/.test(options.monoFont)) ? options.monoFont : "";
    const monoSizeRaw = Number(options.monoSize);
    const monoSize = (monoSizeRaw >= 8 && monoSizeRaw <= 32) ? Math.round(monoSizeRaw) : 0;
    const maxChunkPlain = Math.max(800, Number(options.maxChunkChars) || 2600);
    const maxChunkHtml = maxChunkPlain * 2;
    const render = value => inline(value, color, options.linkLabel || "Link", !!options.markdownItalics, monoFont);
    const lines = normalizePlainEmail(text).split("\n");
    const cells = line => line.trim().replace(/^\||\|$/g, "").split("|").map(value => value.trim());
    const tableSeparator = line => /^\s*\|?\s*:?-{1,}:?\s*(\|\s*:?-{1,}:?\s*)+\|?\s*$/.test(line);
    const listMatch = line => line.match(/^(\s*)(?:([-+*])|(\d+)[.)])\s+(.+)$/);
    const isBlockStart = (idx) => {
        const l = lines[idx];
        return /^\s*(?:>|```|#{1,6}\s|[-+*]\s|\d+[.)]\s|[-*_]{3,}\s*$)/.test(l)
            || (idx + 1 < lines.length && l.includes('|') && tableSeparator(lines[idx + 1]));
    };

    const chunks = [];
    let curHtml = "";
    let curPlain = 0;
    const flush = () => {
        if (curHtml !== "") {
            chunks.push(curHtml);
            curHtml = "";
            curPlain = 0;
        }
    };
    const pushProse = (blockHtml, plainLen, breakBefore) => {
        if (!blockHtml)
            return;
        if (curHtml !== "" && (breakBefore && curPlain >= 700
                || curPlain + plainLen > maxChunkPlain
                || curHtml.length + blockHtml.length > maxChunkHtml)) {
            flush();
        }
        curHtml += blockHtml;
        curPlain += plainLen;
        if (curPlain >= maxChunkPlain || curHtml.length >= maxChunkHtml)
            flush();
    };
    const pushIsolated = (blockHtml) => {
        if (!blockHtml)
            return;
        flush();
        chunks.push(blockHtml);
    };

    const preOpen = '<pre style="white-space:pre-wrap; margin-top:8px; margin-bottom:8px'
        + (codeBg ? '; background-color:' + codeBg : '')
        + (monoFont ? '; font-family:\'' + monoFont + '\'' : '')
        + (monoSize ? '; font-size:' + monoSize + 'px' : '')
        + '">';

    let i = 0;
    const parseList = () => {
        const first = listMatch(lines[i]);
        if (!first) return "";
        const ordered = !!first[3];
        const baseIndent = first[1].length;
        const tag = ordered ? 'ol' : 'ul';
        let out = '<' + tag + (ordered ? ' start="' + Number(first[3]) + '"' : '') + '>';
        while (i < lines.length) {
            const item = listMatch(lines[i]);
            if (!item || !!item[3] !== ordered || item[1].length < baseIndent) break;
            const itemParts = [item[4].trim()];
            i++;
            let nestedHtml = "";
            while (i < lines.length && lines[i].trim()) {
                if (/^\s*(?:>|```|#{1,6}\s|[-*_]{3,}\s*$)/.test(lines[i])
                    || (i + 1 < lines.length && lines[i].includes('|') && tableSeparator(lines[i + 1]))) {
                    break;
                }
                const nextList = listMatch(lines[i]);
                if (nextList) {
                    if (nextList[1].length > baseIndent) {
                        nestedHtml += parseList();
                        continue;
                    }
                    break;
                }
                itemParts.push(lines[i++].trim());
            }
            let rawItemText = itemParts.join(" ");
            let taskPrefix = "";
            if (!ordered) {
                const task = rawItemText.match(/^\[([ xX])\]\s+(.*)$/);
                if (task) {
                    taskPrefix = (task[1].toLowerCase() === "x" ? "☑ " : "☐ ");
                    rawItemText = task[2];
                }
            }
            out += '<li>' + taskPrefix + render(rawItemText) + nestedHtml + '</li>';
        }
        out += '</' + tag + '>';
        return out;
    };
    while (i < lines.length) {
        const line = lines[i];
        if (!line.trim()) { i++; continue; }
        if (/^\s*```/.test(line)) {
            const code = [];
            i++;
            while (i < lines.length && !/^\s*```/.test(lines[i])) code.push(lines[i++]);
            if (i < lines.length) i++;
            // pre-wrap keeps the line structure while letting content wrap:
            // without it, Qt treats <pre> as non-wrapping and long lines
            // overflow the pane (verified empirically against Qt 6.12).
            const fullCode = code.join("\n");
            if (fullCode.length <= 3200) {
                pushIsolated(preOpen + escapeHtml(softenRuns(fullCode)) + '</pre>');
            } else {
                let seg = [];
                let segLen = 0;
                for (let ci = 0; ci < code.length; ci++) {
                    if (seg.length > 0 && segLen + code[ci].length + 1 > 3000) {
                        pushIsolated(preOpen + escapeHtml(softenRuns(seg.join("\n"))) + '</pre>');
                        seg = [];
                        segLen = 0;
                    }
                    seg.push(code[ci]);
                    segLen += code[ci].length + 1;
                }
                if (seg.length > 0)
                    pushIsolated(preOpen + escapeHtml(softenRuns(seg.join("\n"))) + '</pre>');
            }
            continue;
        }
        if (/^\s*>/.test(line)) {
            const quoted = [];
            while (i < lines.length && /^\s*>/.test(lines[i])) quoted.push(lines[i++].replace(/^\s*> ?/, ""));
            const qText = quoted.join("\n");
            // Bound nesting, even for hostile or malformed message text.
            const depth = options.depth || 0;
            // Each nesting level indents a bit further so reply chains
            // read as a staircase.
            const bqHtml = '<blockquote style="margin-left:' + (16 + depth * 8) + 'px; margin-top:8px; margin-bottom:8px"><font color="' + quoteColor + '">' + (depth < 5
                ? format(qText, {linkColor: color, quoteColor: quoteColor, linkLabel: options.linkLabel, markdownItalics: options.markdownItalics, depth: depth + 1})
                : quoted.map(render).join('<br>')) + '</font></blockquote>';
            pushProse(bqHtml, qText.length, false);
            continue;
        }
        const heading = line.match(/^\s*(#{1,6})\s+(.*)$/);
        if (heading) {
            const level = heading[1].length;
            const inner = render(heading[2]);
            const sizePct = level === 1 ? "132%" : (level === 2 ? "118%" : (level === 3 ? "108%" : "100%"));
            const hHtml = '<p style="margin-top:12px; margin-bottom:6px; font-size:' + sizePct + '"><b>'
                + (headingColor ? '<font color="' + headingColor + '">' : "")
                + inner
                + (headingColor ? '</font>' : "")
                + '</b></p>';
            pushProse(hHtml, heading[2].length, level <= 2);
            i++; continue;
        }
        if (/^\s*(?:-{3,}|\*{3,}|_{3,})\s*$/.test(line)) {
            pushProse('<hr>', 4, false);
            i++; continue;
        }
        if (i + 1 < lines.length && line.includes('|') && tableSeparator(lines[i + 1])) {
            const header = cells(line);
            // Borderless tables with a tinted header row read cleaner than
            // the HTML4 default 1px grid.
            const thOpen = tableHeaderColor ? '<th bgcolor="' + tableHeaderColor + '">' : '<th>';
            const headerRow = '<tr>' + header.map(c => thOpen + render(c) + '</th>').join('') + '</tr>';
            const tableOpen = '<table border="0" cellspacing="0" cellpadding="6" width="100%">';
            i += 2;
            const bodyRows = [];
            while (i < lines.length && lines[i].trim() && lines[i].includes('|')) {
                const rawRow = lines[i++];
                const row = cells(rawRow);
                bodyRows.push({
                    html: '<tr>' + header.map((c, n) => '<td>' + render(row[n] || '') + '</td>').join('') + '</tr>',
                    plain: rawRow.length
                });
            }
            if (bodyRows.length === 0) {
                pushIsolated(tableOpen + headerRow + '</table>');
                continue;
            }
            let curRows = "";
            let curRowPlain = line.length;
            let rowCount = 0;
            for (let ri = 0; ri < bodyRows.length; ri++) {
                if (rowCount > 0 && (curRowPlain + bodyRows[ri].plain > maxChunkPlain || rowCount >= 30)) {
                    pushIsolated(tableOpen + headerRow + curRows + '</table>');
                    curRows = "";
                    curRowPlain = line.length;
                    rowCount = 0;
                }
                curRows += bodyRows[ri].html;
                curRowPlain += bodyRows[ri].plain;
                rowCount++;
            }
            if (curRows !== "")
                pushIsolated(tableOpen + headerRow + curRows + '</table>');
            continue;
        }
        if (listMatch(line)) {
            const startLine = i;
            const listHtml = parseList();
            const approxLen = lines.slice(startLine, i).join("\n").length;
            if (approxLen > maxChunkPlain / 2)
                pushIsolated(listHtml);
            else
                pushProse(listHtml, approxLen, false);
            continue;
        }
        const paragraph = [line];
        i++;
        while (i < lines.length && lines[i].trim() && !isBlockStart(i)) {
            paragraph.push(lines[i++]);
        }
        const joined = paragraph.join("\n");
        const pHtml = '<p style="margin-top:0px; margin-bottom:10px; line-height:132%">' + render(joined) + '</p>';
        pushProse(pHtml, joined.length, false);
    }
    flush();
    return chunks;
}

function format(text, options) {
    return formatBlocks(text, options).join("");
}

function extractLinks(text) {
    const html = format(text || "");
    const seen = {};
    const out = [];
    const re = /<a href="([^"]+)"[^>]*>(?:<font[^>]*>)?([\s\S]*?)(?:<\/font>)?<\/a>/gi;
    let m;
    while ((m = re.exec(html)) !== null) {
        const rawUrl = m[1]
            .replace(/&amp;/g, "&")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/&quot;/g, '"')
            .replace(/&#39;/g, "'");
        const url = unwrapUrl(rawUrl);
        if (!safeUrl(url) || seen[url]) continue;
        seen[url] = true;
        const label = m[2].replace(/<[^>]+>/g, "").replace(/&amp;/g, "&").trim() || url;
        out.push({ url: url, label: label });
    }
    return out;
}

// sanitizeDraftHtml prepares author-written HTML drafts for Qt RichText preview
// without loading remote images, scripts, or unsafe link schemes.
function sanitizeDraftHtml(rawHtml) {
    let s = String(rawHtml || "");
    s = s.replace(/<\s*(script|style|iframe|object|embed|form)\b[^>]*>[\s\S]*?<\s*\/\s*\1\s*>/gi, "");
    s = s.replace(/<\s*\/?\s*(script|style|iframe|object|embed|form|meta|link|base|img)\b[^>]*>/gi, "");
    s = s.replace(/\s+on[a-z0-9_]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "");
    s = s.replace(/\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/gi, (m, q1, q2, q3) => {
        const u = (q1 || q2 || q3 || "").trim();
        return safeUrl(u) ? 'href="' + escapeHtml(u) + '"' : 'href="#"';
    });
    // Ensure <pre> blocks wrap long lines in Qt RichText rather than overflowing.
    s = s.replace(/<pre\b([^>]*)>/gi, (m, attrs) => {
        if (/white-space\s*:/i.test(attrs))
            return m;
        if (/\bstyle\s*=\s*"/i.test(attrs))
            return '<pre' + attrs.replace(/\bstyle\s*=\s*"/i, 'style="white-space:pre-wrap; ') + '>';
        return '<pre' + attrs + ' style="white-space:pre-wrap;">';
    });
    return s;
}

// splitHtmlBlocks sanitizes an HTML draft and splits large documents at safe
// top-level block boundaries so each TextEdit stays well below Qt's
// largeTextSizeThreshold (10,000 chars).
function splitHtmlBlocks(rawHtml, maxChunkChars) {
    let s = sanitizeDraftHtml(rawHtml).trim();
    if (s === "")
        return [];
    const limit = Math.max(1200, Number(maxChunkChars) || 3600);
    if (s.length <= limit)
        return [s];

    s = s.replace(/<!doctype[^>]*>/gi, "")
        .replace(/<\s*head\b[^>]*>[\s\S]*?<\s*\/\s*head\s*>/gi, "")
        .replace(/<\s*\/?\s*(?:html|body)\b[^>]*>/gi, "")
        .trim();

    // Unwrap a single outer container <div>...</div> if it spans the entire body.
    const outerDiv = s.match(/^<div\b[^>]*>([\s\S]*)<\/div>$/i);
    if (outerDiv) {
        let d = 0;
        let wrapsAll = true;
        const inner = outerDiv[1];
        const reDiv = /<(\/?)div\b[^>]*>/gi;
        let dm;
        while ((dm = reDiv.exec(inner)) !== null) {
            if (dm[1]) d--; else d++;
            if (d < 0) { wrapsAll = false; break; }
        }
        if (wrapsAll && d === 0)
            s = inner.trim();
    }

    const containers = { table: 1, ul: 1, ol: 1, blockquote: 1, pre: 1, div: 1, section: 1, article: 1 };
    const splitAfter = { p: 1, div: 1, table: 1, pre: 1, ul: 1, ol: 1, blockquote: 1, h1: 1, h2: 1, h3: 1, h4: 1, h5: 1, h6: 1, section: 1, article: 1 };
    const chunks = [];
    let chunkStart = 0;
    let depth = 0;
    const tagRe = /<(\/?)([a-z0-9]+)\b[^>]*?(\/?)>/gi;
    let m;
    while ((m = tagRe.exec(s)) !== null) {
        const closing = m[1] === "/";
        const name = m[2].toLowerCase();
        const selfClose = m[3] === "/";
        if (!selfClose && containers[name]) {
            if (closing)
                depth = Math.max(0, depth - 1);
            else
                depth++;
        }
        const atBoundary = depth === 0 && ((closing && splitAfter[name]) || name === "hr");
        if (atBoundary) {
            const end = m.index + m[0].length;
            const curLen = end - chunkStart;
            if (curLen >= limit || (closing && (name === "table" || name === "pre") && curLen >= 400)) {
                const seg = s.slice(chunkStart, end).trim();
                if (seg !== "")
                    chunks.push(seg);
                chunkStart = end;
            }
        }
    }
    const tail = s.slice(chunkStart).trim();
    if (tail !== "")
        chunks.push(tail);
    return chunks.length > 0 ? chunks : [s];
}

function formatPlainBlocks(text, maxChunkChars) {
    const raw = String(text || "").replace(/\r\n?/g, "\n");
    if (raw === "")
        return [];
    const limit = Math.max(800, Number(maxChunkChars) || 3000);
    const lines = raw.split("\n");
    const chunks = [];
    let cur = [];
    let curLen = 0;
    const flush = () => {
        if (cur.length === 0)
            return;
        chunks.push('<pre style="white-space:pre-wrap; font-family:inherit; margin:0">' + escapeHtml(cur.join("\n")) + '</pre>');
        cur = [];
        curLen = 0;
    };
    for (let i = 0; i < lines.length; i++) {
        if (cur.length > 0 && curLen + lines[i].length + 1 > limit)
            flush();
        cur.push(lines[i]);
        curLen += lines[i].length + 1;
    }
    flush();
    return chunks;
}
