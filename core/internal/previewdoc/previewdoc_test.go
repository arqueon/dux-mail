package previewdoc

import (
	"archive/zip"
	"bytes"
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeZip(t *testing.T, name string, entries map[string][]byte) string {
	t.Helper()
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	for k, v := range entries {
		w, err := zw.Create(k)
		if err != nil {
			t.Fatalf("zip create %s: %v", k, err)
		}
		if _, err = w.Write(v); err != nil {
			t.Fatalf("zip write %s: %v", k, err)
		}
	}
	if err := zw.Close(); err != nil {
		t.Fatalf("zip close: %v", err)
	}
	out := filepath.Join(t.TempDir(), name)
	if err := os.WriteFile(out, buf.Bytes(), 0o644); err != nil {
		t.Fatalf("write zip: %v", err)
	}
	return out
}

func TestMarkdownPrivacyAndBlocks(t *testing.T) {
	dir := t.TempDir()
	localImg := filepath.Join(dir, "pic.png")
	if err := os.WriteFile(localImg, []byte("png"), 0o644); err != nil {
		t.Fatal(err)
	}

	md := "# Heading\n\n**Bold** and [link](https://example.org) and [bad](javascript:alert(1)).\n\n" +
		"![Local](pic.png)\n![Remote](https://evil.invalid/a.png)\n<img src=\"https://evil.invalid/b.png\" alt=\"raw\">\n\n" +
		"| A | B |\n| --- | --- |\n| 1 | 2 |\n\n- [x] Done\n- [ ] Todo\n"
	p := filepath.Join(dir, "doc.md")
	if err := os.WriteFile(p, []byte(md), 0o644); err != nil {
		t.Fatal(err)
	}

	res, err := Inspect(context.Background(), p, "text/markdown", Options{})
	if err != nil {
		t.Fatalf("Inspect markdown: %v", err)
	}
	if res.Kind != "document" || !res.SourceToggle {
		t.Fatalf("unexpected kind/sourceToggle: %+v", res)
	}
	if len(res.Outline) != 1 || res.Outline[0].Title != "Heading" {
		t.Fatalf("unexpected outline: %+v", res.Outline)
	}

	var sawLocal, sawTable, sawTask bool
	for _, b := range res.Blocks {
		if b.Type == "image" && b.Src == localImg {
			sawLocal = true
		}
		if b.Type == "table" {
			sawTable = true
		}
		if b.Type == "list" && len(b.Items) == 2 && b.Items[0].Checked != nil && *b.Items[0].Checked {
			sawTask = true
		}
		for _, r := range b.Runs {
			if strings.Contains(r.Href, "javascript:") {
				t.Fatalf("javascript href leaked: %q", r.Href)
			}
		}
	}
	if !sawLocal || !sawTable || !sawTask {
		t.Fatalf("missing blocks: local=%v table=%v task=%v", sawLocal, sawTable, sawTask)
	}
	if len(res.Warnings) == 0 || res.Warnings[0].Code != "remote_image_blocked" {
		t.Fatalf("expected remote_image_blocked warning, got %+v", res.Warnings)
	}
}

func TestHTMLStripsScripts(t *testing.T) {
	p := filepath.Join(t.TempDir(), "index.html")
	raw := `<html><head><title>Safe</title></head><body><script>evil()</script><h1>Title</h1><p>Hello</p></body></html>`
	if err := os.WriteFile(p, []byte(raw), 0o644); err != nil {
		t.Fatal(err)
	}

	res, err := Inspect(context.Background(), p, "text/html", Options{})
	if err != nil {
		t.Fatalf("Inspect html: %v", err)
	}
	if res.Title != "Safe" || len(res.Outline) != 1 {
		t.Fatalf("unexpected html result: %+v", res)
	}
	for _, b := range res.Blocks {
		if strings.Contains(b.Text, "evil") {
			t.Fatalf("script content leaked: %q", b.Text)
		}
	}
}

func TestCSVAndXLSXMultiSheet(t *testing.T) {
	csvPath := filepath.Join(t.TempDir(), "data.csv")
	if err := os.WriteFile(csvPath, []byte("name;score\nAna;9.5\nLuis;8\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	csvRes, err := Inspect(context.Background(), csvPath, "text/csv", Options{})
	if err != nil {
		t.Fatalf("Inspect csv: %v", err)
	}
	if csvRes.Kind != "table" || !csvRes.Table.Columns[1].Numeric {
		t.Fatalf("unexpected csv result: %+v", csvRes)
	}

	xlsxPath := writeZip(t, "book.xlsx", map[string][]byte{
		"xl/workbook.xml":            []byte(`<?xml version="1.0"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="S1" sheetId="1" r:id="rId1"/><sheet name="S2" sheetId="2" r:id="rId2"/></sheets></workbook>`),
		"xl/_rels/workbook.xml.rels": []byte(`<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Target="worksheets/sheet2.xml"/></Relationships>`),
		"xl/worksheets/sheet1.xml":   []byte(`<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>One</t></is></c></row></sheetData></worksheet>`),
		"xl/worksheets/sheet2.xml":   []byte(`<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>Item</t></is></c><c r="B1" t="inlineStr"><is><t>Qty</t></is></c></row><row r="2"><c r="A2" t="inlineStr"><is><t>Tea</t></is></c><c r="B2"><v>7</v></c></row></sheetData></worksheet>`),
	})
	xlsxRes, err := Inspect(context.Background(), xlsxPath, "", Options{Sheet: 1})
	if err != nil {
		t.Fatalf("Inspect xlsx: %v", err)
	}
	if len(xlsxRes.Table.Sheets) != 2 || xlsxRes.Table.ActiveSheet != 1 || xlsxRes.Table.Rows[0][0] != "Tea" || !xlsxRes.Table.Columns[1].Numeric {
		t.Fatalf("unexpected xlsx result: %+v", xlsxRes.Table)
	}
}

func TestPPTXSlidesAndDOCXSecurity(t *testing.T) {
	pptx := writeZip(t, "deck.pptx", map[string][]byte{
		"ppt/presentation.xml":             []byte(`<?xml version="1.0"?><p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:sldIdLst><p:sldId id="256" r:id="rId1"/></p:sldIdLst></p:presentation>`),
		"ppt/_rels/presentation.xml.rels":  []byte(`<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Target="slides/slide1.xml"/></Relationships>`),
		"ppt/slides/_rels/slide1.xml.rels": []byte(`<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rIdN" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide" Target="../notesSlides/notesSlide1.xml"/></Relationships>`),
		"ppt/slides/slide1.xml":            []byte(`<?xml version="1.0"?><p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><p:cSld><p:spTree><p:sp><p:nvSpPr><p:nvPr><p:ph type="ctrTitle"/></p:nvPr></p:nvSpPr><p:txBody><a:p><a:r><a:t>Hello Slides</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>`),
		"ppt/notesSlides/notesSlide1.xml":  []byte(`<?xml version="1.0"?><p:notes xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><p:cSld><p:spTree><p:sp><p:nvSpPr><p:nvPr><p:ph type="body"/></p:nvPr></p:nvSpPr><p:txBody><a:p><a:r><a:t>Speaker note</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:notes>`),
	})
	res, err := Inspect(context.Background(), pptx, "", Options{})
	if err != nil {
		t.Fatalf("Inspect pptx: %v", err)
	}
	if res.Kind != "slides" || res.Slides.Count != 1 || res.Slides.Items[0].Title != "Hello Slides" || !strings.Contains(res.Slides.Items[0].Notes, "Speaker note") {
		t.Fatalf("unexpected pptx result: %+v", res.Slides)
	}

	xxe := writeZip(t, "bad.docx", map[string][]byte{
		"word/document.xml": []byte(`<?xml version="1.0"?><!DOCTYPE foo [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><w:document>&xxe;</w:document>`),
	})
	_, err = Inspect(context.Background(), xxe, "", Options{})
	if err == nil || !strings.Contains(err.Error(), "DTD") {
		t.Fatalf("expected DTD error, got %v", err)
	}
}

func TestReadTextPage(t *testing.T) {
	p := filepath.Join(t.TempDir(), "sample.txt")
	if err := os.WriteFile(p, []byte("l1\nl2\nl3\nl4\nl5\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	page, err := ReadTextPage(p, 1, 2, 4096)
	if err != nil {
		t.Fatalf("ReadTextPage: %v", err)
	}
	if page.Binary || page.Text != "l2\nl3\n" || page.Lines != 2 || page.TotalLines != 5 || !page.HasMore {
		t.Fatalf("unexpected text page: %+v", page)
	}

	bin := filepath.Join(t.TempDir(), "blob.bin")
	if err := os.WriteFile(bin, []byte{0x89, 0x50, 0x00, 0x47}, 0o644); err != nil {
		t.Fatal(err)
	}
	bpage, err := ReadTextPage(bin, 0, 50, 4096)
	if err != nil {
		t.Fatalf("ReadTextPage binary: %v", err)
	}
	if !bpage.Binary {
		t.Fatalf("expected binary=true, got %+v", bpage)
	}
}
