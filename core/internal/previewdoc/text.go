package previewdoc

import (
	"bufio"
	"bytes"
	"io"
	"strings"
	"unicode/utf8"
)

const (
	defaultTextMaxBytes  = 256 << 10
	defaultTextLineLimit = 500
	maxTextLineLimit     = 2000
	maxTextBytesCap      = 1 << 20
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
}

// ReadTextPage reads a line-paginated UTF-8 window from a regular file.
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

	probe := make([]byte, 8192)
	pn, perr := f.Read(probe)
	if perr != nil && perr != io.EOF {
		return TextPageResult{}, perr
	}
	if bytes.IndexByte(probe[:pn], 0) >= 0 {
		return TextPageResult{
			Binary: true,
			Size:   info.Size(),
		}, nil
	}
	if _, err := f.Seek(0, io.SeekStart); err != nil {
		return TextPageResult{}, err
	}

	reader := bufio.NewReaderSize(f, 32*1024)
	var out strings.Builder
	totalLines := 0
	emitted := 0
	truncated := false
	hasMore := false

	for {
		line, rerr := reader.ReadBytes('\n')
		if len(line) > 0 {
			if totalLines >= lineOffset {
				if emitted < lineLimit && out.Len()+len(line) <= maxBytes {
					if bytes.IndexByte(line, 0) >= 0 {
						return TextPageResult{
							Binary: true,
							Size:   info.Size(),
						}, nil
					}
					if !utf8.Valid(line) {
						out.WriteString(strings.ToValidUTF8(string(line), "\uFFFD"))
					} else {
						out.Write(line)
					}
					emitted++
				} else {
					hasMore = true
					truncated = true
				}
			}
			totalLines++
		}
		if rerr == io.EOF {
			break
		}
		if rerr != nil {
			return TextPageResult{}, rerr
		}
	}

	return TextPageResult{
		Text:       out.String(),
		Binary:     false,
		Truncated:  truncated || lineOffset > 0,
		Size:       info.Size(),
		LineOffset: lineOffset,
		Lines:      emitted,
		TotalLines: totalLines,
		HasMore:    hasMore,
	}, nil
}
