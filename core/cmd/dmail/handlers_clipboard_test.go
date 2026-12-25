package main

import (
	"bytes"
	"context"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"os"
	"path/filepath"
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
