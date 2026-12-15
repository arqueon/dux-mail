package main

import (
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/arqueon/dux-mail/core/internal/i18n"
)

func fileURI(p string) string {
	return (&url.URL{Scheme: "file", Path: p}).String()
}

func TestChooseAttachFormatPrefersFilesThenImagesAndDeclinesText(t *testing.T) {
	cases := []struct {
		offered []string
		want    string
	}{
		{[]string{"text/plain", "image/png", mimeURIList, mimeGnomeCopied}, mimeGnomeCopied},
		{[]string{"text/plain", mimeURIList, "image/png"}, mimeURIList},
		{[]string{"image/jpeg", "image/png"}, "image/png"},
		{[]string{"image/webp"}, "image/webp"},
		{[]string{"text/plain;charset=utf-8", "UTF8_STRING"}, ""},
		{nil, ""},
	}
	for _, c := range cases {
		if got := chooseAttachFormat(c.offered); got != c.want {
			t.Errorf("chooseAttachFormat(%v) = %q, want %q", c.offered, got, c.want)
		}
	}
}

func TestClipboardFilesKeepsExistingLocalFilesOnly(t *testing.T) {
	dir := t.TempDir()
	a := filepath.Join(dir, "a b.pdf")
	b := filepath.Join(dir, "b.txt")
	for _, p := range []string{a, b} {
		if err := os.WriteFile(p, []byte("x"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	gnome := "copy\n" + fileURI(a) + "\n" + fileURI(dir) + "\n" + fileURI(filepath.Join(dir, "missing")) + "\n"
	if got := clipboardFiles([]byte(gnome)); !slices.Equal(got, []string{a}) {
		t.Fatalf("gnome payload: got %v", got)
	}
	list := "# comment\r\n" + fileURI(b) + "\r\nhttps://example.org/c.png\r\nfile://otherhost" + b + "\r\nrelative.txt\r\n" + fileURI(b) + "\r\n"
	if got := clipboardFiles([]byte(list)); !slices.Equal(got, []string{b}) {
		t.Fatalf("uri list: got %v", got)
	}
}

func TestAttachFromClipboardSavesImagePrivatelyWithoutClobbering(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "pasted")
	now := time.Date(2026, 12, 15, 15, 42, 10, 0, time.UTC)

	first, err := attachFromClipboard([]byte("png-bytes"), "image/png", dir, now)
	if err != nil {
		t.Fatal(err)
	}
	second, err := attachFromClipboard([]byte("other"), "image/png", dir, now)
	if err != nil {
		t.Fatal(err)
	}
	if first.Status != "ok" || first.Kind != "image" || len(first.Paths) != 1 {
		t.Fatalf("unexpected result %+v", first)
	}
	if got := filepath.Base(first.Paths[0]); got != i18n.T("Screenshot")+" 2026-12-15 15.42.10.png" {
		t.Fatalf("name = %q", got)
	}
	if got := filepath.Base(second.Paths[0]); got != i18n.T("Screenshot")+" 2026-12-15 15.42.10 (2).png" {
		t.Fatalf("second name = %q", got)
	}
	st, err := os.Stat(first.Paths[0])
	if err != nil {
		t.Fatal(err)
	}
	if st.Mode().Perm() != 0o600 {
		t.Fatalf("mode = %v, want 0600", st.Mode().Perm())
	}
	data, _ := os.ReadFile(first.Paths[0])
	if string(data) != "png-bytes" {
		t.Fatalf("content = %q", data)
	}
}

func TestAttachFromClipboardReportsNothingToAttach(t *testing.T) {
	dir := t.TempDir()
	for _, c := range []struct {
		data []byte
		mime string
	}{
		{[]byte("copy\nfile:///does/not/exist\n"), mimeGnomeCopied},
		{nil, "image/png"},
		{[]byte("hello"), "text/plain"},
	} {
		res, err := attachFromClipboard(c.data, c.mime, dir, time.Now())
		if err != nil || res.Status != "none" || len(res.Paths) != 0 {
			t.Errorf("%s: got %+v, %v", c.mime, res, err)
		}
	}
}

func TestPrunePastedDropsOnlyExpiredFiles(t *testing.T) {
	dir := t.TempDir()
	now := time.Now()
	old := filepath.Join(dir, "old.png")
	fresh := filepath.Join(dir, "fresh.png")
	for _, p := range []string{old, fresh} {
		if err := os.WriteFile(p, []byte("x"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Chtimes(old, now.Add(-40*24*time.Hour), now.Add(-40*24*time.Hour)); err != nil {
		t.Fatal(err)
	}
	prunePasted(dir, now.Add(-pastedMaxAge))
	if fileExists(old) || !fileExists(fresh) {
		t.Fatalf("old exists=%v fresh exists=%v", fileExists(old), fileExists(fresh))
	}
}

func TestAttachmentSaveTargetHonoursConfirmedPathOrPicksAFreeName(t *testing.T) {
	dir := t.TempDir()
	taken := filepath.Join(dir, "report.pdf")
	if err := os.WriteFile(taken, []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	got, err := attachmentSaveTarget(map[string]any{"destPath": taken}, "report.pdf")
	if err != nil || got != taken {
		t.Fatalf("destPath: got %q, %v", got, err)
	}
	if _, err := attachmentSaveTarget(map[string]any{"destPath": "relative.pdf"}, "report.pdf"); err == nil {
		t.Fatal("a relative destPath must be rejected")
	}
	got, err = attachmentSaveTarget(map[string]any{"destDir": dir}, "report.pdf")
	if err != nil || got == taken || filepath.Dir(got) != dir {
		t.Fatalf("destDir: got %q, %v", got, err)
	}
}
