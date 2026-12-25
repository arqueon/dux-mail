package main

import (
	"bytes"
	"context"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestLoadImageAsClipboardPayloadTranscodesJPEGToPNG(t *testing.T) {
	dir := t.TempDir()
	img := image.NewRGBA(image.Rect(0, 0, 8, 8))
	img.Set(2, 2, color.RGBA{R: 200, G: 40, B: 60, A: 255})

	jpgPath := filepath.Join(dir, "photo.jpg")
	var jpgBuf bytes.Buffer
	if err := jpeg.Encode(&jpgBuf, img, &jpeg.Options{Quality: 90}); err != nil {
		t.Fatalf("encode jpeg: %v", err)
	}
	if err := os.WriteFile(jpgPath, jpgBuf.Bytes(), 0o600); err != nil {
		t.Fatalf("write jpeg: %v", err)
	}

	data, mimeType, err := loadImageAsClipboardPayload(context.Background(), jpgPath)
	if err != nil {
		t.Fatalf("loadImageAsClipboardPayload(jpg): %v", err)
	}
	if mimeType != "image/png" {
		t.Fatalf("expected image/png, got %q", mimeType)
	}
	if !bytes.HasPrefix(data, pngMagic) {
		t.Fatalf("expected PNG magic bytes")
	}

	// Already-PNG files pass through unchanged.
	pngPath := filepath.Join(dir, "shot.png")
	var pngBuf bytes.Buffer
	if err := png.Encode(&pngBuf, img); err != nil {
		t.Fatalf("encode png: %v", err)
	}
	if err := os.WriteFile(pngPath, pngBuf.Bytes(), 0o600); err != nil {
		t.Fatalf("write png: %v", err)
	}
	data2, mimeType2, err := loadImageAsClipboardPayload(context.Background(), pngPath)
	if err != nil {
		t.Fatalf("loadImageAsClipboardPayload(png): %v", err)
	}
	if mimeType2 != "image/png" || !bytes.Equal(data2, pngBuf.Bytes()) {
		t.Fatalf("expected passthrough PNG")
	}
}

func TestExtractPDFText(t *testing.T) {
	if _, err := exec.LookPath("pdftotext"); err != nil {
		t.Skip("pdftotext not installed")
	}
	// Minimal valid 2-page PDF with Helvetica text on page 1 and page 2.
	pdf := "%PDF-1.4\n" +
		"1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n" +
		"2 0 obj << /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >> endobj\n" +
		"3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 300 144] /Contents 5 0 R /Resources << /Font << /F1 7 0 R >> >> >> endobj\n" +
		"4 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 300 144] /Contents 6 0 R /Resources << /Font << /F1 7 0 R >> >> >> endobj\n" +
		"5 0 obj << /Length 48 >> stream\nBT /F1 18 Tf 20 80 Td (Alpha Page One) Tj ET\nendstream endobj\n" +
		"6 0 obj << /Length 47 >> stream\nBT /F1 18 Tf 20 80 Td (Beta Page Two) Tj ET\nendstream endobj\n" +
		"7 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n" +
		"trailer << /Root 1 0 R >>\n%%EOF\n"

	pdfPath := filepath.Join(t.TempDir(), "sample.pdf")
	if err := os.WriteFile(pdfPath, []byte(pdf), 0o600); err != nil {
		t.Fatalf("write pdf: %v", err)
	}

	p1, trunc, err := extractPDFText(context.Background(), pdfPath, 1)
	if err != nil {
		t.Fatalf("extractPDFText(page 1): %v", err)
	}
	if trunc || !strings.Contains(p1, "Alpha Page One") || strings.Contains(p1, "Beta Page Two") {
		t.Fatalf("unexpected page 1 text: %q (trunc=%v)", p1, trunc)
	}

	all, trunc, err := extractPDFText(context.Background(), pdfPath, 0)
	if err != nil {
		t.Fatalf("extractPDFText(all): %v", err)
	}
	if trunc || !strings.Contains(all, "Alpha Page One") || !strings.Contains(all, "Beta Page Two") {
		t.Fatalf("unexpected all-pages text: %q (trunc=%v)", all, trunc)
	}
}
