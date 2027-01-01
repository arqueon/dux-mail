package previewdoc

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestReadTextPageAndAll(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "sample.txt")
	var b strings.Builder
	for i := 1; i <= 12; i++ {
		b.WriteString("line ")
		b.WriteString(strings.Repeat("x", 10))
		b.WriteString("\n")
	}
	if err := os.WriteFile(p, []byte(b.String()), 0o600); err != nil {
		t.Fatal(err)
	}

	page, err := ReadTextPage(p, 2, 5, 4096)
	if err != nil {
		t.Fatal(err)
	}
	if page.Binary || page.Lines != 5 || page.TotalLines != 12 || !page.HasMore || page.LineOffset != 2 {
		t.Fatalf("unexpected page: %+v", page)
	}

	all, err := ReadTextAll(p, 4096)
	if err != nil {
		t.Fatal(err)
	}
	if all.Truncated || all.Text != b.String() || all.Lines != 12 {
		t.Fatalf("unexpected all: lines=%d trunc=%v", all.Lines, all.Truncated)
	}

	capped, err := ReadTextAll(p, 30)
	if err != nil {
		t.Fatal(err)
	}
	if !capped.Truncated || len(capped.Text) > 30 {
		t.Fatalf("expected truncated <= 30 bytes, got len=%d trunc=%v", len(capped.Text), capped.Truncated)
	}
}

func TestReadTextPageBinaryRejected(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "bin.dat")
	if err := os.WriteFile(p, []byte{0x00, 0x01, 0x02, 'a'}, 0o600); err != nil {
		t.Fatal(err)
	}
	res, err := ReadTextPage(p, 0, 50, 4096)
	if err != nil {
		t.Fatal(err)
	}
	if !res.Binary {
		t.Fatalf("expected binary=true, got %+v", res)
	}
}

func TestReadTextPageCutLine(t *testing.T) {
	p := filepath.Join(t.TempDir(), "long.txt")
	for _, tc := range []struct {
		tail string
		more bool
	}{{"", false}, {"\nlast\n", true}} {
		if err := os.WriteFile(p, []byte(strings.Repeat("x", 4096)+tc.tail), 0o600); err != nil {
			t.Fatal(err)
		}
		page, err := ReadTextPage(p, 0, 10, 1024)
		if err != nil {
			t.Fatal(err)
		}
		if len(page.Text) != 1024 || !page.LineCut || !page.Truncated || page.HasMore != tc.more {
			t.Fatalf("tail %q: lineCut=%v truncated=%v hasMore=%v", tc.tail, page.LineCut, page.Truncated, page.HasMore)
		}
	}
}
