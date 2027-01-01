package previewdoc

import (
	"bufio"
	"bytes"
	"errors"
	"io"
	"unicode/utf8"
)

const (
	defaultTextMaxBytes  = 256 << 10
	defaultTextLineLimit = 500
	maxTextLineLimit     = 2000
	maxTextBytesCap      = 2 << 20
	previewMaxScanLines  = 100000
	previewMaxScanBytes  = 32 << 20
)

// TextPageResult holds a line-paginated plain-text preview response.
type TextPageResult struct {
	Text       string `json:"text"`
	Binary     bool   `json:"binary"`
	Truncated  bool   `json:"truncated"`
	Size       int64  `json:"size"`
	LineOffset int    `json:"lineOffset"`
	Lines      int    `json:"lines"`
	TotalLines int    `json:"totalLines"`
	HasMore    bool   `json:"hasMore"`
	ScanCapped bool   `json:"scanCapped,omitempty"`
	// LineCut means a line longer than the page was shown only in part.
	LineCut bool `json:"lineCut,omitempty"`
}

func trimPartialRune(data []byte) []byte {
	for cut := 0; cut < utf8.UTFMax && cut < len(data); cut++ {
		if utf8.Valid(data[len(data)-1-cut:]) {
			return data
		}
		if utf8.RuneStart(data[len(data)-1-cut]) {
			return data[:len(data)-1-cut]
		}
	}
	return data
}

func readPreviewLine(reader *bufio.Reader, keep bool, keepMax int) ([]byte, int, error) {
	var line []byte
	total := 0
	for {
		frag, err := reader.ReadSlice('\n')
		total += len(frag)
		if keep && len(line) < keepMax {
			room := keepMax - len(line)
			if len(frag) < room {
				room = len(frag)
			}
			line = append(line, frag[:room]...)
		}
		if errors.Is(err, bufio.ErrBufferFull) {
			if total >= previewMaxScanBytes {
				return line, total, nil
			}
			continue
		}
		return line, total, err
	}
}

// ReadTextPage reads a line-paginated UTF-8 window from a regular file using
// bounded ReadSlice scanning so huge single-line files cannot exhaust memory.
func ReadTextPage(path string, lineOffset, lineLimit, maxBytes int) (TextPageResult, error) {
	f, info, err := openRegular(path)
	if err != nil {
		return TextPageResult{}, err
	}
	defer f.Close()

	if lineOffset < 0 {
		lineOffset = 0
	}
	if lineLimit <= 0 {
		lineLimit = defaultTextLineLimit
	} else if lineLimit > maxTextLineLimit {
		lineLimit = maxTextLineLimit
	}
	if maxBytes <= 0 {
		maxBytes = defaultTextMaxBytes
	} else if maxBytes > maxTextBytesCap {
		maxBytes = maxTextBytesCap
	}

	sniff := make([]byte, 8*1024)
	sn, serr := io.ReadFull(f, sniff)
	if serr != nil && !errors.Is(serr, io.EOF) && !errors.Is(serr, io.ErrUnexpectedEOF) {
		return TextPageResult{}, serr
	}
	sniff = trimPartialRune(sniff[:sn])
	if bytes.IndexByte(sniff, 0) >= 0 || !utf8.Valid(sniff) {
		return TextPageResult{
			Binary: true,
			Size:   info.Size(),
		}, nil
	}
	if _, err := f.Seek(0, io.SeekStart); err != nil {
		return TextPageResult{}, err
	}

	reader := bufio.NewReaderSize(f, 32*1024)
	var (
		totalLines int
		lineCount  int
		scanned    int
		buf        bytes.Buffer
		pageCapped bool
		hasMore    bool
		scanCapped bool
		lineCut    bool
	)

	for {
		idx := totalLines
		inPage := idx >= lineOffset && lineCount < lineLimit && !pageCapped
		line, n, readErr := readPreviewLine(reader, inPage, maxBytes+1)
		if n == 0 && errors.Is(readErr, io.EOF) {
			break
		}
		if readErr != nil && !errors.Is(readErr, io.EOF) {
			return TextPageResult{}, readErr
		}
		scanned += n
		totalLines++

		switch {
		case inPage && buf.Len()+len(line) > maxBytes && lineCount > 0:
			pageCapped = true
			hasMore = true
		case inPage:
			if bytes.IndexByte(line, 0) >= 0 {
				return TextPageResult{
					Binary: true,
					Size:   info.Size(),
				}, nil
			}
			if len(line) > maxBytes {
				line = trimPartialRune(line[:maxBytes])
				pageCapped = true
				lineCut = true
			}
			if !utf8.Valid(line) {
				buf.Write(bytes.ToValidUTF8(line, []byte("\uFFFD")))
			} else {
				buf.Write(line)
			}
			lineCount++
		case idx >= lineOffset:
			hasMore = true
		}

		if errors.Is(readErr, io.EOF) {
			break
		}
		if totalLines >= previewMaxScanLines || scanned >= previewMaxScanBytes {
			if _, err := reader.Peek(1); err == nil {
				scanCapped = true
			}
			break
		}
	}

	return TextPageResult{
		Text:       buf.String(),
		Binary:     false,
		Truncated:  hasMore || pageCapped || lineOffset > 0,
		Size:       info.Size(),
		LineOffset: lineOffset,
		Lines:      lineCount,
		TotalLines: totalLines,
		HasMore:    hasMore,
		ScanCapped: scanCapped,
		LineCut:    lineCut,
	}, nil
}

// ReadTextAll reads up to maxBytes of a plain-text file (for "Copy all text"
// in text attachment previews). Truncated reports if the file exceeded the cap.
func ReadTextAll(path string, maxBytes int) (TextPageResult, error) {
	f, info, err := openRegular(path)
	if err != nil {
		return TextPageResult{}, err
	}
	defer f.Close()

	if maxBytes <= 0 || maxBytes > maxTextBytesCap {
		maxBytes = maxTextBytesCap
	}
	buf := make([]byte, maxBytes+1)
	n, rerr := io.ReadFull(f, buf)
	if rerr != nil && !errors.Is(rerr, io.EOF) && !errors.Is(rerr, io.ErrUnexpectedEOF) {
		return TextPageResult{}, rerr
	}
	data := buf[:n]
	truncated := n > maxBytes
	if truncated {
		data = trimPartialRune(data[:maxBytes])
	}
	if bytes.IndexByte(data, 0) >= 0 {
		return TextPageResult{Binary: true, Size: info.Size()}, nil
	}
	if !utf8.Valid(data) {
		data = bytes.ToValidUTF8(data, []byte("\uFFFD"))
	}
	lines := bytes.Count(data, []byte{'\n'})
	if len(data) > 0 && data[len(data)-1] != '\n' {
		lines++
	}
	return TextPageResult{
		Text:       string(data),
		Binary:     false,
		Truncated:  truncated,
		Size:       info.Size(),
		LineOffset: 0,
		Lines:      lines,
		TotalLines: lines,
		HasMore:    truncated,
	}, nil
}
