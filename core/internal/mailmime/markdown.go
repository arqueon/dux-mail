package mailmime

import (
	"fmt"
	"html"
	"net/url"
	"regexp"
	"strings"

	"github.com/arqueon/dux-mail/core/internal/mailtext"
	"github.com/yuin/goldmark"
	"github.com/yuin/goldmark/ast"
	"github.com/yuin/goldmark/extension"
	east "github.com/yuin/goldmark/extension/ast"
	"github.com/yuin/goldmark/text"
)

var (
	reHeadingDetect = regexp.MustCompile(`(?m)^\s*#{1,6}\s+\S`)
	reHRDetect      = regexp.MustCompile(`(?m)^\s*(?:-{3,}|\*{3,}|_{3,})\s*$`)
	reFenceLine     = regexp.MustCompile("(?m)^\\s*```")
	reQuoteLine     = regexp.MustCompile(`(?m)^\s*>\s*\S`)
	reListDetect    = regexp.MustCompile(`(?m)^\s*(?:[-+*]|\d+[.)])\s+\S`)
	reTableSepLine  = regexp.MustCompile(`^\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)+\|?\s*$`)
	reMdLink        = regexp.MustCompile(`\[([^\]]+)\]\((https?://[^\s()]+|mailto:[^\s()]+)\)`)
	reCodeSpan      = regexp.MustCompile("`([^`\n]+)`")
	reBoldStar      = regexp.MustCompile(`\*\*([^*\n]+)\*\*`)
	reBoldUnder     = regexp.MustCompile(`(^|[\s(])__([^_\n]+)__`)
	reStrike        = regexp.MustCompile(`~~([^~\n]+)~~`)
	reItalicStar    = regexp.MustCompile(`(^|[\s(«"'])\*([^\s*][^*\n]*?)\*`)
	reItalicUnder   = regexp.MustCompile(`(^|[\s(«"'])_([^\s_][^_\n]*?)_`)

	// Outgoing HTML sanitization patterns (strip active scripts/frames/handlers).
	reDangerousBlock = regexp.MustCompile(`(?is)<\s*(script|iframe|object|embed|applet|form)\b[^>]*>.*?<\s*/\s*(script|iframe|object|embed|applet|form)\s*>`)
	reDangerousTag   = regexp.MustCompile(`(?is)<\s*/?\s*(script|iframe|object|embed|applet|form|meta|base)\b[^>]*>`)
	reEventAttr      = regexp.MustCompile(`(?i)\s+on[a-z0-9_]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)`)
	reUnsafeHref     = regexp.MustCompile(`(?i)\b(href|src)\s*=\s*(?:"\s*(?:javascript|vbscript|data\s*:\s*text/html)[^"]*"|'\s*(?:javascript|vbscript|data\s*:\s*text/html)[^']*'|(?:\s*(?:javascript|vbscript|data\s*:\s*text/html)[^\s>]*))`)

	mdParser = goldmark.New(
		goldmark.WithExtensions(
			extension.GFM,
		),
	)
)

// HasMarkdownFormatting reports whether body uses Markdown constructs that
// benefit from a multipart/alternative HTML rendering.
func HasMarkdownFormatting(body string) bool {
	if strings.TrimSpace(body) == "" {
		return false
	}
	s := strings.ReplaceAll(body, "\r\n", "\n")
	if reMdLink.MatchString(s) ||
		reBoldStar.MatchString(s) ||
		reBoldUnder.MatchString(s) ||
		reStrike.MatchString(s) ||
		reCodeSpan.MatchString(s) ||
		reFenceLine.MatchString(s) ||
		reHeadingDetect.MatchString(s) ||
		reQuoteLine.MatchString(s) ||
		reListDetect.MatchString(s) ||
		reHRDetect.MatchString(s) ||
		reItalicStar.MatchString(s) ||
		reItalicUnder.MatchString(s) {
		return true
	}
	lines := strings.Split(s, "\n")
	for i := 0; i+1 < len(lines); i++ {
		if strings.Contains(lines[i], "|") && reTableSepLine.MatchString(lines[i+1]) {
			return true
		}
	}
	return false
}

// RenderMarkdownFragment converts Markdown (CommonMark + GFM via goldmark)
// into email-safe inline-styled HTML without the outer <html>/<body> wrapper.
func RenderMarkdownFragment(body string) string {
	normalized := strings.ReplaceAll(body, "\r\n", "\n")
	src := []byte(normalized)
	doc := mdParser.Parser().Parse(text.NewReader(src))
	var out strings.Builder
	renderMDChildren(&out, doc, src, 0)
	return strings.TrimSpace(out.String())
}

// RenderMarkdownHTML renders Markdown text into a complete, email-client-safe
// UTF-8 HTML document with inline styles suitable for Gmail, Outlook, Apple Mail,
// and standard desktop/mobile MUAs.
func RenderMarkdownHTML(body string) string {
	return wrapHTMLDocument(RenderMarkdownFragment(body))
}

// ConvertFormat converts draft content between composer formats ("markdown",
// "html", "plain") using the exact same backend engine that sends messages.
func ConvertFormat(from, to, content string) string {
	f := strings.ToLower(strings.TrimSpace(from))
	t := strings.ToLower(strings.TrimSpace(to))
	if f == t || strings.TrimSpace(content) == "" {
		return content
	}
	switch {
	case f == "markdown" && t == "html":
		return RenderMarkdownFragment(content)
	case f == "markdown" && t == "plain":
		return stripMarkdownToPlain(content)
	case f == "html" && t == "markdown":
		return mailtext.HTMLToText(SanitizeOutgoingHTML(content))
	case f == "html" && t == "plain":
		return stripMarkdownToPlain(mailtext.HTMLToText(SanitizeOutgoingHTML(content)))
	case f == "plain" && t == "html":
		return escapePlainForHTML(content)
	default:
		return content
	}
}

func stripMarkdownToPlain(body string) string {
	s := stripMarkdownLinksForPlain(body)
	s = reBoldStar.ReplaceAllString(s, "$1")
	s = reBoldUnder.ReplaceAllString(s, "$1$2")
	s = reStrike.ReplaceAllString(s, "$1")
	s = reCodeSpan.ReplaceAllString(s, "$1")
	s = reItalicStar.ReplaceAllString(s, "$1$2")
	s = reItalicUnder.ReplaceAllString(s, "$1$2")
	return s
}

func escapePlainForHTML(s string) string {
	paras := strings.Split(strings.ReplaceAll(s, "\r\n", "\n"), "\n\n")
	var b strings.Builder
	for _, p := range paras {
		if strings.TrimSpace(p) == "" {
			continue
		}
		lines := strings.Split(p, "\n")
		for i, l := range lines {
			lines[i] = html.EscapeString(l)
		}
		b.WriteString("<p>")
		b.WriteString(strings.Join(lines, "<br>\n"))
		b.WriteString("</p>\n")
	}
	return strings.TrimSpace(b.String())
}

func wrapHTMLDocument(inner string) string {
	trimmed := strings.TrimSpace(inner)
	lower := strings.ToLower(trimmed)
	if strings.HasPrefix(lower, "<!doctype") || strings.HasPrefix(lower, "<html") {
		return trimmed
	}
	return "<!DOCTYPE html><html><head><meta charset=\"UTF-8\"></head>" +
		"<body style=\"font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:14px;line-height:1.5;color:#1f2328;\">" +
		trimmed + "</body></html>"
}

// SanitizeOutgoingHTML strips active scripts, frames, forms, inline event
// attributes, and unsafe URI schemes from caller-supplied HTML before wrapping
// it in a UTF-8 HTML document.
func SanitizeOutgoingHTML(raw string) string {
	clean := reDangerousBlock.ReplaceAllString(raw, "")
	clean = reDangerousTag.ReplaceAllString(clean, "")
	clean = reEventAttr.ReplaceAllString(clean, "")
	clean = reUnsafeHref.ReplaceAllString(clean, `$1="#"`)
	return wrapHTMLDocument(clean)
}

func safeEmailHref(raw string) string {
	u := strings.TrimSpace(raw)
	if u == "" {
		return ""
	}
	parsed, err := url.Parse(u)
	if err != nil {
		return ""
	}
	switch strings.ToLower(parsed.Scheme) {
	case "http", "https", "mailto":
		return u
	default:
		return ""
	}
}

func renderMDChildren(out *strings.Builder, parent ast.Node, src []byte, depth int) {
	for c := parent.FirstChild(); c != nil; c = c.NextSibling() {
		renderMDNode(out, c, src, depth)
	}
}

func renderMDNode(out *strings.Builder, n ast.Node, src []byte, depth int) {
	switch node := n.(type) {
	case *ast.Heading:
		level := node.Level
		if level < 1 {
			level = 1
		}
		if level > 6 {
			level = 6
		}
		sizes := map[int]string{1: "22px", 2: "19px", 3: "16px", 4: "15px", 5: "14px", 6: "13px"}
		fmt.Fprintf(out, `<h%d style="font-size:%s;font-weight:600;margin:14px 0 8px 0;line-height:1.3;">`, level, sizes[level])
		renderMDInlineChildren(out, node, src)
		fmt.Fprintf(out, "</h%d>\r\n", level)

	case *ast.Paragraph:
		out.WriteString(`<p style="margin:0 0 12px 0;">`)
		renderMDInlineChildren(out, node, src)
		out.WriteString("</p>\r\n")

	case *ast.TextBlock:
		renderMDInlineChildren(out, node, src)

	case *ast.ThematicBreak:
		out.WriteString(`<hr style="border:none;border-top:1px solid #d0d7de;margin:16px 0;">` + "\r\n")

	case *ast.Blockquote:
		out.WriteString(`<blockquote style="margin:0 0 12px 0;padding:4px 12px;border-left:3px solid #d0d7de;color:#57606a;">`)
		if depth < 5 {
			renderMDChildren(out, node, src, depth+1)
		} else {
			out.WriteString(html.EscapeString(string(node.Lines().Value(src))))
		}
		out.WriteString("</blockquote>\r\n")

	case *ast.FencedCodeBlock:
		out.WriteString(`<pre style="font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:13px;background:#f6f8fa;padding:12px;border-radius:6px;overflow-x:auto;margin:0 0 12px 0;"><code>`)
		var code strings.Builder
		lines := node.Lines()
		for i := 0; i < lines.Len(); i++ {
			seg := lines.At(i)
			code.Write(seg.Value(src))
		}
		out.WriteString(html.EscapeString(strings.TrimSuffix(code.String(), "\n")))
		out.WriteString("</code></pre>\r\n")

	case *ast.CodeBlock:
		out.WriteString(`<pre style="font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:13px;background:#f6f8fa;padding:12px;border-radius:6px;overflow-x:auto;margin:0 0 12px 0;"><code>`)
		var code strings.Builder
		lines := node.Lines()
		for i := 0; i < lines.Len(); i++ {
			seg := lines.At(i)
			code.Write(seg.Value(src))
		}
		out.WriteString(html.EscapeString(strings.TrimSuffix(code.String(), "\n")))
		out.WriteString("</code></pre>\r\n")

	case *ast.List:
		if node.IsOrdered() {
			if node.Start > 1 {
				fmt.Fprintf(out, `<ol start="%d" style="margin:0 0 12px 0;padding-left:22px;">`, node.Start)
			} else {
				out.WriteString(`<ol style="margin:0 0 12px 0;padding-left:22px;">`)
			}
		} else {
			out.WriteString(`<ul style="margin:0 0 12px 0;padding-left:22px;">`)
		}
		for item := node.FirstChild(); item != nil; item = item.NextSibling() {
			out.WriteString(`<li style="margin:3px 0;">`)
			for c := item.FirstChild(); c != nil; c = c.NextSibling() {
				switch sub := c.(type) {
				case *ast.TextBlock:
					renderMDInlineChildren(out, sub, src)
				case *ast.Paragraph:
					// Avoid extra paragraph margins for tight list items.
					if node.IsTight {
						renderMDInlineChildren(out, sub, src)
					} else {
						renderMDNode(out, sub, src, depth)
					}
				default:
					renderMDNode(out, c, src, depth)
				}
			}
			out.WriteString(`</li>`)
		}
		if node.IsOrdered() {
			out.WriteString("</ol>\r\n")
		} else {
			out.WriteString("</ul>\r\n")
		}

	case *east.Table:
		out.WriteString(`<table style="border-collapse:collapse;margin:0 0 12px 0;width:100%;">`)
		var bodyStarted bool
		for row := node.FirstChild(); row != nil; row = row.NextSibling() {
			switch r := row.(type) {
			case *east.TableHeader:
				out.WriteString(`<thead><tr>`)
				colIdx := 0
				for cell := r.FirstChild(); cell != nil; cell = cell.NextSibling() {
					align := tableAlignCSS(node.Alignments, colIdx)
					fmt.Fprintf(out, `<th style="border:1px solid #d0d7de;padding:6px 10px;background:#f6f8fa;font-weight:600;text-align:%s;">`, align)
					renderMDInlineChildren(out, cell, src)
					out.WriteString(`</th>`)
					colIdx++
				}
				out.WriteString(`</tr></thead>`)
			case *east.TableRow:
				if !bodyStarted {
					out.WriteString(`<tbody>`)
					bodyStarted = true
				}
				out.WriteString(`<tr>`)
				colIdx := 0
				for cell := r.FirstChild(); cell != nil; cell = cell.NextSibling() {
					align := tableAlignCSS(node.Alignments, colIdx)
					fmt.Fprintf(out, `<td style="border:1px solid #d0d7de;padding:6px 10px;text-align:%s;">`, align)
					renderMDInlineChildren(out, cell, src)
					out.WriteString(`</td>`)
					colIdx++
				}
				out.WriteString(`</tr>`)
			}
		}
		if bodyStarted {
			out.WriteString(`</tbody>`)
		}
		out.WriteString("</table>\r\n")

	case *ast.HTMLBlock:
		// Escape raw HTML blocks inside Markdown mode to keep outgoing email safe.
		lines := node.Lines()
		var raw strings.Builder
		for i := 0; i < lines.Len(); i++ {
			seg := lines.At(i)
			raw.Write(seg.Value(src))
		}
		if trimmed := strings.TrimSpace(raw.String()); trimmed != "" {
			out.WriteString(`<p style="margin:0 0 12px 0;">`)
			out.WriteString(html.EscapeString(trimmed))
			out.WriteString("</p>\r\n")
		}

	default:
		renderMDChildren(out, n, src, depth)
	}
}

func tableAlignCSS(alignments []east.Alignment, idx int) string {
	if idx >= 0 && idx < len(alignments) {
		switch alignments[idx] {
		case east.AlignRight:
			return "right"
		case east.AlignCenter:
			return "center"
		}
	}
	return "left"
}

func renderMDInlineChildren(out *strings.Builder, parent ast.Node, src []byte) {
	for c := parent.FirstChild(); c != nil; c = c.NextSibling() {
		renderMDInline(out, c, src)
	}
}

func renderMDInline(out *strings.Builder, n ast.Node, src []byte) {
	switch node := n.(type) {
	case *ast.Text:
		out.WriteString(html.EscapeString(string(node.Segment.Value(src))))
		if node.HardLineBreak() || node.SoftLineBreak() {
			out.WriteString("<br>\r\n")
		}
	case *ast.String:
		out.WriteString(html.EscapeString(string(node.Value)))
	case *ast.CodeSpan:
		out.WriteString(`<code style="font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:13px;background:#f6f8fa;padding:1px 5px;border-radius:4px;">`)
		var code strings.Builder
		for c := node.FirstChild(); c != nil; c = c.NextSibling() {
			if t, ok := c.(*ast.Text); ok {
				code.Write(t.Segment.Value(src))
			} else if s, ok := c.(*ast.String); ok {
				code.Write(s.Value)
			}
		}
		out.WriteString(html.EscapeString(code.String()))
		out.WriteString(`</code>`)
	case *ast.Emphasis:
		if node.Level == 2 {
			out.WriteString(`<strong>`)
			renderMDInlineChildren(out, node, src)
			out.WriteString(`</strong>`)
		} else {
			out.WriteString(`<em>`)
			renderMDInlineChildren(out, node, src)
			out.WriteString(`</em>`)
		}
	case *east.Strikethrough:
		out.WriteString(`<del>`)
		renderMDInlineChildren(out, node, src)
		out.WriteString(`</del>`)
	case *east.TaskCheckBox:
		if node.IsChecked {
			out.WriteString(`&#9745; `)
		} else {
			out.WriteString(`&#9744; `)
		}
	case *ast.Link:
		href := safeEmailHref(string(node.Destination))
		if href != "" {
			fmt.Fprintf(out, `<a href="%s">`, html.EscapeString(href))
			renderMDInlineChildren(out, node, src)
			out.WriteString(`</a>`)
		} else {
			renderMDInlineChildren(out, node, src)
		}
	case *ast.AutoLink:
		raw := string(node.URL(src))
		label := string(node.Label(src))
		if node.AutoLinkType == ast.AutoLinkEmail && !strings.HasPrefix(strings.ToLower(raw), "mailto:") {
			raw = "mailto:" + raw
		}
		if href := safeEmailHref(raw); href != "" {
			fmt.Fprintf(out, `<a href="%s">%s</a>`, html.EscapeString(href), html.EscapeString(label))
		} else {
			out.WriteString(html.EscapeString(label))
		}
	case *ast.Image:
		// Outgoing Markdown images stay text-safe (alt text only) unless authored in HTML mode.
		renderMDInlineChildren(out, node, src)
	case *ast.RawHTML:
		var raw strings.Builder
		segs := node.Segments
		for i := 0; i < segs.Len(); i++ {
			seg := segs.At(i)
			raw.Write(seg.Value(src))
		}
		out.WriteString(html.EscapeString(raw.String()))
	default:
		renderMDInlineChildren(out, n, src)
	}
}
