package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"image"
	_ "image/gif"
	_ "image/jpeg"
	"image/png"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-go/portal"
	"github.com/duxlabs-dev/dux-go/wlclipboard"
	"github.com/godbus/dbus/v5"

	"github.com/arqueon/dux-mail/core/internal/i18n"
	"github.com/arqueon/dux-mail/core/internal/ipc"
	"github.com/arqueon/dux-mail/core/internal/paths"
)

const (
	pickTimeout       = 30 * time.Minute
	pastedMaxAge      = 30 * 24 * time.Hour
	maxCopyImageBytes = 50 << 20
	maxPDFTextBytes   = 2 << 20
	mimeGnomeCopied   = "x-special/gnome-copied-files"
	mimeURIList       = "text/uri-list"
)

var (
	clipboardCopyFunc = writeClipboardDefault
	pngMagic          = []byte{0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'}
)

var pasteImageTypes = []string{"image/png", "image/jpeg", "image/webp"}

var pasteImageExt = map[string]string{"image/png": ".png", "image/jpeg": ".jpg", "image/webp": ".webp"}

// pickResult is what files.pick, files.saveAs and clipboard.attach return:
// status is "ok", "cancelled", "unavailable" (no portal) or "none" (nothing to attach).
type pickResult struct {
	Status string   `json:"status"`
	Kind   string   `json:"kind,omitempty"`
	Paths  []string `json:"paths"`
}

func (d *daemon) registerAttachIPC(srv *ipc.Server) {
	srv.Register("files.pick", func(ctx context.Context, p map[string]any) (any, error) {
		title, _ := p["title"].(string)
		multiple, _ := p["multiple"].(bool)
		return portalPick(ctx, func(ctx context.Context, conn *dbus.Conn) ([]string, error) {
			return portal.OpenFile(ctx, conn, portal.OpenFileOptions{Title: title, Dir: openStartDir(p), Multiple: multiple})
		})
	})

	srv.Register("files.saveAs", func(ctx context.Context, p map[string]any) (any, error) {
		title, _ := p["title"].(string)
		name, _ := p["name"].(string)
		return portalPick(ctx, func(ctx context.Context, conn *dbus.Conn) ([]string, error) {
			path, err := portal.SaveFile(ctx, conn, portal.SaveFileOptions{Title: title, Dir: saveStartDir(p), Name: sanitizeAttachmentFilename(name)})
			if err != nil {
				return nil, err
			}
			return []string{path}, nil
		})
	})

	srv.Register("clipboard.attach", func(ctx context.Context, p map[string]any) (any, error) {
		data, mime, err := wlclipboard.PasteSelect(chooseAttachFormat)
		switch {
		case errors.Is(err, wlclipboard.ErrNoData):
			return pickResult{Status: "none", Paths: []string{}}, nil
		case err != nil:
			return nil, fmt.Errorf("read clipboard: %w", err)
		}
		return attachFromClipboard(data, mime, paths.PastedDir(), time.Now())
	})

	srv.Register("clipboard.copyText", func(ctx context.Context, p map[string]any) (any, error) {
		text, _ := p["text"].(string)
		if text == "" {
			return nil, fmt.Errorf("empty text")
		}
		if err := clipboardCopyFunc(ctx, []byte(text), "text/plain;charset=utf-8"); err != nil {
			return nil, err
		}
		return map[string]any{"bytes": len(text)}, nil
	})

	srv.Register("clipboard.copyImage", func(ctx context.Context, p map[string]any) (any, error) {
		targetPath, err := d.resolvePreviewPath(ctx, p)
		if err != nil {
			return nil, err
		}
		data, mimeType, err := loadImageAsClipboardPayload(ctx, targetPath)
		if err != nil {
			return nil, err
		}
		if err := clipboardCopyFunc(ctx, data, mimeType); err != nil {
			return nil, err
		}
		return map[string]any{"mime": mimeType, "bytes": len(data)}, nil
	})

	srv.Register("attachment.extractPdfText", func(ctx context.Context, p map[string]any) (any, error) {
		targetPath, err := d.resolvePreviewPath(ctx, p)
		if err != nil {
			return nil, err
		}
		page := 0
		if rawPage, ok := p["page"]; ok {
			if n, perr := intParam(p, "page"); perr == nil && n > 0 {
				page = n
			} else if rawPage != nil {
				switch v := rawPage.(type) {
				case float64:
					if v > 0 {
						page = int(v)
					}
				}
			}
		}
		txt, truncated, err := extractPDFText(ctx, targetPath, page)
		if err != nil {
			return nil, err
		}
		return map[string]any{"text": txt, "truncated": truncated}, nil
	})
}

// Without a dir the portal backend opens where the user last picked from.
func openStartDir(p map[string]any) string {
	dir, _ := p["dir"].(string)
	if strings.TrimSpace(dir) == "" {
		return ""
	}
	return expandUserDir(dir)
}

func saveStartDir(p map[string]any) string {
	dir, _ := p["dir"].(string)
	return expandUserDir(dir)
}

func portalPick(ctx context.Context, call func(context.Context, *dbus.Conn) ([]string, error)) (pickResult, error) {
	conn, err := dbus.SessionBus()
	if err != nil {
		return pickResult{Status: "unavailable", Paths: []string{}}, nil
	}
	ctx, cancel := context.WithTimeout(ctx, pickTimeout)
	defer cancel()
	picked, err := call(ctx, conn)
	switch {
	case errors.Is(err, portal.ErrNoPortal):
		return pickResult{Status: "unavailable", Paths: []string{}}, nil
	case errors.Is(err, portal.ErrCancelled), errors.Is(err, context.DeadlineExceeded):
		return pickResult{Status: "cancelled", Paths: []string{}}, nil
	case err != nil:
		return pickResult{}, err
	}
	return pickResult{Status: "ok", Paths: picked}, nil
}

// chooseAttachFormat prefers copied files over an image so a file copied in a
// file manager attaches the file itself, not its thumbnail. Text-only
// selections are declined: the UI pastes those as text.
func chooseAttachFormat(offered []string) string {
	for _, want := range append([]string{mimeGnomeCopied, mimeURIList}, pasteImageTypes...) {
		if slices.Contains(offered, want) {
			return want
		}
	}
	return ""
}

func attachFromClipboard(data []byte, mime, dir string, now time.Time) (pickResult, error) {
	switch mime {
	case mimeGnomeCopied, mimeURIList:
		files := clipboardFiles(data)
		if len(files) == 0 {
			return pickResult{Status: "none", Paths: []string{}}, nil
		}
		return pickResult{Status: "ok", Kind: "files", Paths: files}, nil
	}
	ext, ok := pasteImageExt[mime]
	if !ok || len(data) == 0 {
		return pickResult{Status: "none", Paths: []string{}}, nil
	}
	path, err := savePastedImage(data, ext, dir, now)
	if err != nil {
		return pickResult{}, err
	}
	return pickResult{Status: "ok", Kind: "image", Paths: []string{path}}, nil
}

// clipboardFiles reads a text/uri-list or the GNOME copied-files payload
// (an action line, then URIs) and keeps local regular files only.
func clipboardFiles(data []byte) []string {
	var out []string
	for _, line := range strings.FieldsFunc(string(data), func(r rune) bool { return r == '\n' || r == '\r' }) {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") || line == "copy" || line == "cut" {
			continue
		}
		u, err := url.Parse(line)
		if err != nil || u.Scheme != "file" || (u.Host != "" && u.Host != "localhost") || !filepath.IsAbs(u.Path) {
			continue
		}
		if st, err := os.Stat(u.Path); err != nil || !st.Mode().IsRegular() {
			continue
		}
		if !slices.Contains(out, u.Path) {
			out = append(out, u.Path)
		}
	}
	return out
}

func savePastedImage(data []byte, ext, dir string, now time.Time) (string, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", err
	}
	prunePasted(dir, now.Add(-pastedMaxAge))
	base := i18n.T("Screenshot") + " " + now.Format("2006-01-02 15.04.05")
	path := filepath.Join(dir, base+ext)
	for i := 2; fileExists(path); i++ {
		path = filepath.Join(dir, fmt.Sprintf("%s (%d)%s", base, i, ext))
	}
	tmp, err := os.CreateTemp(dir, ".paste-*")
	if err != nil {
		return "", err
	}
	_, werr := tmp.Write(data)
	cerr := tmp.Close()
	if err := errors.Join(werr, cerr); err != nil {
		_ = os.Remove(tmp.Name())
		return "", err
	}
	if err := os.Rename(tmp.Name(), path); err != nil {
		_ = os.Remove(tmp.Name())
		return "", err
	}
	return path, nil
}

func prunePasted(dir string, cutoff time.Time) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, e := range entries {
		info, err := e.Info()
		if err != nil || !info.Mode().IsRegular() || info.ModTime().After(cutoff) {
			continue
		}
		_ = os.Remove(filepath.Join(dir, e.Name()))
	}
}

func fileExists(path string) bool {
	_, err := os.Lstat(path)
	return err == nil
}

// loadImageAsClipboardPayload reads an image file and normalizes raster images
// to image/png (Chromium and several Wayland apps refuse image/jpeg-only
// clipboard offers, matching Dux Shell's screenshot clipboard behavior).
func loadImageAsClipboardPayload(ctx context.Context, targetPath string) ([]byte, string, error) {
	st, err := os.Stat(targetPath)
	if err != nil {
		return nil, "", err
	}
	if st.IsDir() {
		return nil, "", fmt.Errorf("image path is a directory")
	}
	if st.Size() <= 0 {
		return nil, "", fmt.Errorf("image file is empty")
	}
	if st.Size() > maxCopyImageBytes {
		return nil, "", fmt.Errorf("image is too large to copy (%d MB max)", maxCopyImageBytes>>20)
	}
	raw, err := os.ReadFile(targetPath)
	if err != nil {
		return nil, "", err
	}
	if bytes.HasPrefix(raw, pngMagic) {
		return raw, "image/png", nil
	}
	if img, _, err := image.Decode(bytes.NewReader(raw)); err == nil {
		var buf bytes.Buffer
		if err := png.Encode(&buf, img); err == nil && buf.Len() > 0 {
			return buf.Bytes(), "image/png", nil
		}
	}
	if magickPath, err := exec.LookPath("magick"); err == nil && magickPath != "" {
		mctx, cancel := context.WithTimeout(ctx, 10*time.Second)
		defer cancel()
		cmd := exec.CommandContext(mctx, magickPath, targetPath+"[0]", "png:-")
		if out, err := cmd.Output(); err == nil && bytes.HasPrefix(out, pngMagic) {
			return out, "image/png", nil
		}
	}
	mimeType := sniffImageMIME(targetPath, raw)
	if !strings.HasPrefix(mimeType, "image/") {
		return nil, "", fmt.Errorf("unsupported image format (%s)", mimeType)
	}
	return raw, mimeType, nil
}

func sniffImageMIME(path string, raw []byte) string {
	switch strings.ToLower(filepath.Ext(path)) {
	case ".svg":
		return "image/svg+xml"
	case ".webp":
		return "image/webp"
	case ".png":
		return "image/png"
	case ".jpg", ".jpeg":
		return "image/jpeg"
	case ".gif":
		return "image/gif"
	case ".bmp":
		return "image/bmp"
	}
	return http.DetectContentType(raw)
}

func writeClipboardDefault(ctx context.Context, data []byte, mimeType string) error {
	if len(data) == 0 {
		return fmt.Errorf("empty clipboard payload")
	}
	cctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()

	// Do not capture stdout/stderr via pipes: clipboard tools may fork a
	// background selection holder when no clipboard daemon is active, and
	// inherited stdout/stderr pipes would stall cmd.Wait().
	if dmsPath, err := exec.LookPath("dms"); err == nil && dmsPath != "" {
		cmd := exec.CommandContext(cctx, dmsPath, "cl", "copy", "-t", mimeType)
		cmd.Stdin = bytes.NewReader(data)
		if err := cmd.Run(); err == nil {
			return nil
		}
	}
	if wlCopy, err := exec.LookPath("wl-copy"); err == nil && wlCopy != "" {
		cmd := exec.CommandContext(cctx, wlCopy, "--type", mimeType)
		cmd.Stdin = bytes.NewReader(data)
		if err := cmd.Run(); err == nil {
			return nil
		}
	}
	if xclip, err := exec.LookPath("xclip"); err == nil && xclip != "" {
		cmd := exec.CommandContext(cctx, xclip, "-selection", "clipboard", "-t", mimeType)
		cmd.Stdin = bytes.NewReader(data)
		if err := cmd.Run(); err == nil {
			return nil
		}
	}
	return fmt.Errorf("no clipboard tool available (install dms or wl-copy)")
}

// extractPDFText extracts selectable text from a PDF via poppler's pdftotext.
// page == 0 extracts all pages; page >= 1 extracts that 1-based page only.
func extractPDFText(ctx context.Context, pdfPath string, page int) (string, bool, error) {
	tool, err := exec.LookPath("pdftotext")
	if err != nil || tool == "" {
		return "", false, fmt.Errorf("pdftotext is not installed")
	}
	ectx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	args := []string{"-enc", "UTF-8", "-nopgbrk"}
	if page > 0 {
		p := strconv.Itoa(page)
		args = append(args, "-f", p, "-l", p)
	}
	args = append(args, pdfPath, "-")
	cmd := exec.CommandContext(ectx, tool, args...)
	out, err := cmd.Output()
	if err != nil {
		return "", false, fmt.Errorf("extract pdf text: %w", err)
	}
	truncated := false
	if len(out) > maxPDFTextBytes {
		out = out[:maxPDFTextBytes]
		truncated = true
	}
	return strings.TrimSpace(string(out)), truncated, nil
}
