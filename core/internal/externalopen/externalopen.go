// Package externalopen discovers browser profiles and Linux desktop mail
// clients (Nimbra, Thunderbird, Evolution), constructs Nimbra deep links,
// manages a private .eml cache, and launches the requested external target.
package externalopen

import (
	"bufio"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"mime"
	"mime/quotedprintable"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/arqueon/dux-mail/core/models"
)

const (
	emlCacheMaxBytes = 64 << 20
	emlCacheMaxAge   = 24 * time.Hour
)

// BrowserProfile describes one discovered Chromium-family or Firefox profile.
type BrowserProfile struct {
	ID          string `json:"id"`
	Browser     string `json:"browser"`
	BrowserName string `json:"browserName"`
	Family      string `json:"family"` // "chromium" or "firefox"
	ProfileDir  string `json:"profileDir"`
	ProfileName string `json:"profileName"`
	Email       string `json:"email,omitempty"`
}

// AppTarget describes one available destination for opening an email outside
// Dux Mail.
type AppTarget struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Kind      string `json:"kind"`   // "browser" or "app"
	Method    string `json:"method"` // "web", "nimbra-uri", or "eml"
	Command   string `json:"command,omitempty"`
	Available bool   `json:"available"`
}

type chromiumSpec struct {
	binaries  []string
	name      string
	configRel string
}

var chromiumSpecs = []chromiumSpec{
	{binaries: []string{"google-chrome-canary"}, name: "Google Chrome Canary", configRel: "google-chrome-canary"},
	{binaries: []string{"google-chrome-beta"}, name: "Google Chrome Beta", configRel: "google-chrome-beta"},
	{binaries: []string{"google-chrome-dev"}, name: "Google Chrome Dev", configRel: "google-chrome-unstable"},
	{binaries: []string{"google-chrome-stable", "google-chrome"}, name: "Google Chrome", configRel: "google-chrome"},
	{binaries: []string{"chromium"}, name: "Chromium", configRel: "chromium"},
	{binaries: []string{"brave", "brave-browser"}, name: "Brave", configRel: filepath.Join("BraveSoftware", "Brave-Browser")},
	{binaries: []string{"vivaldi", "vivaldi-stable"}, name: "Vivaldi", configRel: "vivaldi"},
	{binaries: []string{"microsoft-edge", "microsoft-edge-stable"}, name: "Microsoft Edge", configRel: "microsoft-edge"},
}

// DiscoverApps returns the browser target plus every supported Linux mail
// client that is currently installed on PATH.
func DiscoverApps() []AppTarget {
	return discoverAppsWith(exec.LookPath)
}

func discoverAppsWith(lookPath func(string) (string, error)) []AppTarget {
	apps := []AppTarget{
		{
			ID:        "browser",
			Name:      "Browser",
			Kind:      "browser",
			Method:    "web",
			Available: true,
		},
	}
	for _, cand := range []struct {
		id     string
		name   string
		bin    string
		method string
	}{
		{id: "nimbra", name: "Nimbra", bin: "nimbra", method: "nimbra-uri"},
		{id: "thunderbird", name: "Thunderbird", bin: "thunderbird", method: "eml"},
		{id: "evolution", name: "Evolution", bin: "evolution", method: "eml"},
	} {
		if p, err := lookPath(cand.bin); err == nil && p != "" {
			apps = append(apps, AppTarget{
				ID:        cand.id,
				Name:      cand.name,
				Kind:      "app",
				Method:    cand.method,
				Command:   p,
				Available: true,
			})
		}
	}
	return apps
}

// DiscoverBrowserProfiles scans installed Chromium-family browsers (reading
// Local State) and Firefox profiles (reading profiles.ini).
func DiscoverBrowserProfiles() []BrowserProfile {
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return nil
	}
	cfgHome := os.Getenv("XDG_CONFIG_HOME")
	if cfgHome == "" {
		cfgHome = filepath.Join(home, ".config")
	}
	return discoverBrowserProfilesIn(home, cfgHome, exec.LookPath)
}

func discoverBrowserProfilesIn(home, cfgHome string, lookPath func(string) (string, error)) []BrowserProfile {
	var out []BrowserProfile
	seenConfig := map[string]bool{}
	seenBinReal := map[string]bool{}

	for _, spec := range chromiumSpecs {
		var binPath, binName string
		for _, b := range spec.binaries {
			if p, err := lookPath(b); err == nil && p != "" {
				realP, rerr := filepath.EvalSymlinks(p)
				if rerr != nil {
					realP = p
				}
				if seenBinReal[realP] {
					continue
				}
				binPath = p
				binName = b
				seenBinReal[realP] = true
				break
			}
		}
		if binPath == "" {
			continue
		}
		statePath := filepath.Join(cfgHome, spec.configRel, "Local State")
		if seenConfig[statePath] {
			continue
		}
		seenConfig[statePath] = true
		profiles := readChromiumLocalState(statePath, binName, spec.name)
		out = append(out, profiles...)
	}

	if ff, err := lookPath("firefox"); err == nil && ff != "" {
		ffProfiles := readFirefoxProfiles(filepath.Join(home, ".mozilla", "firefox", "profiles.ini"), "firefox", "Firefox")
		out = append(out, ffProfiles...)
	}
	return out
}

func readChromiumLocalState(statePath, binName, browserName string) []BrowserProfile {
	raw, err := os.ReadFile(statePath)
	if err != nil {
		return nil
	}
	var doc struct {
		Profile struct {
			InfoCache map[string]struct {
				Name     string `json:"name"`
				UserName string `json:"user_name"`
				GaiaName string `json:"gaia_name"`
			} `json:"info_cache"`
		} `json:"profile"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		return nil
	}
	dirs := make([]string, 0, len(doc.Profile.InfoCache))
	for dir := range doc.Profile.InfoCache {
		dirs = append(dirs, dir)
	}
	sort.Slice(dirs, func(i, j int) bool {
		if dirs[i] == "Default" {
			return true
		}
		if dirs[j] == "Default" {
			return false
		}
		return dirs[i] < dirs[j]
	})
	var out []BrowserProfile
	for _, dir := range dirs {
		info := doc.Profile.InfoCache[dir]
		name := strings.TrimSpace(info.Name)
		if name == "" {
			name = dir
		}
		out = append(out, BrowserProfile{
			ID:          binName + "::" + dir,
			Browser:     binName,
			BrowserName: browserName,
			Family:      "chromium",
			ProfileDir:  dir,
			ProfileName: name,
			Email:       strings.TrimSpace(info.UserName),
		})
	}
	return out
}

func readFirefoxProfiles(iniPath, binName, browserName string) []BrowserProfile {
	f, err := os.Open(iniPath)
	if err != nil {
		return nil
	}
	defer f.Close()

	var out []BrowserProfile
	var inProfile bool
	var name string
	flush := func() {
		if inProfile && strings.TrimSpace(name) != "" {
			n := strings.TrimSpace(name)
			out = append(out, BrowserProfile{
				ID:          binName + "::" + n,
				Browser:     binName,
				BrowserName: browserName,
				Family:      "firefox",
				ProfileDir:  n,
				ProfileName: n,
			})
		}
		name = ""
	}
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") || strings.HasPrefix(line, ";") {
			continue
		}
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			flush()
			sec := line[1 : len(line)-1]
			inProfile = strings.HasPrefix(sec, "Profile")
			continue
		}
		if inProfile {
			if k, v, ok := strings.Cut(line, "="); ok && strings.EqualFold(strings.TrimSpace(k), "Name") {
				name = v
			}
		}
	}
	flush()
	return out
}

// MatchProfileByEmail returns the first browser profile whose signed-in email
// matches email (case-insensitive).
func MatchProfileByEmail(profiles []BrowserProfile, email string) *BrowserProfile {
	want := strings.ToLower(strings.TrimSpace(email))
	if want == "" {
		return nil
	}
	for i := range profiles {
		if strings.ToLower(strings.TrimSpace(profiles[i].Email)) == want {
			p := profiles[i]
			return &p
		}
	}
	return nil
}

// FindProfileByID returns the profile with the given ID ("<browser>::<dir>").
func FindProfileByID(profiles []BrowserProfile, id string) *BrowserProfile {
	if id == "" || id == "auto" || id == "system" {
		return nil
	}
	for i := range profiles {
		if profiles[i].ID == id {
			p := profiles[i]
			return &p
		}
	}
	return nil
}

// NimbraMessageURL constructs Nimbra's native deep-link URI for an RFC 822
// Message-ID: nimbra://message/%3C<id>%3E, percent-encoding every byte outside
// A-Za-z0-9-._~@ to match Nimbra's own encoder.
func NimbraMessageURL(rfc822MessageID string) (string, bool) {
	id := strings.TrimSpace(rfc822MessageID)
	if strings.HasPrefix(id, "<") && strings.HasSuffix(id, ">") && len(id) >= 2 {
		id = strings.TrimSpace(id[1 : len(id)-1])
	}
	if id == "" || strings.ContainsAny(id, "<>\r\n\x00") {
		return "", false
	}
	wrapped := "<" + id + ">"
	var b strings.Builder
	b.Grow(len("nimbra://message/") + len(wrapped)*2)
	b.WriteString("nimbra://message/")
	const hexDigits = "0123456789ABCDEF"
	for i := 0; i < len(wrapped); i++ {
		c := wrapped[i]
		if isNimbraUnescaped(c) {
			b.WriteByte(c)
		} else {
			b.WriteByte('%')
			b.WriteByte(hexDigits[c>>4])
			b.WriteByte(hexDigits[c&0x0f])
		}
	}
	return b.String(), true
}

func isNimbraUnescaped(c byte) bool {
	return (c >= 'A' && c <= 'Z') ||
		(c >= 'a' && c <= 'z') ||
		(c >= '0' && c <= '9') ||
		c == '-' || c == '.' || c == '_' || c == '~' || c == '@'
}

// BuildBrowserCommand constructs the command to open targetURL in profile (or
// via xdg-open when profile is nil).
func BuildBrowserCommand(targetURL string, profile *BrowserProfile) *exec.Cmd {
	if profile != nil && profile.Browser != "" && profile.ProfileDir != "" {
		if profile.Family == "firefox" {
			return exec.Command(profile.Browser, "-P", profile.ProfileDir, targetURL)
		}
		return exec.Command(profile.Browser, "--profile-directory="+profile.ProfileDir, targetURL)
	}
	return exec.Command("xdg-open", targetURL)
}

// BuildAppCommand constructs the command to open an email in a desktop mail
// app. For Nimbra, prefers nimbra://message/... unless forceEML is true or no
// RFC 822 Message-ID is available.
func BuildAppCommand(appID, rfc822MessageID, emlPath string, forceEML bool) (*exec.Cmd, error) {
	switch appID {
	case "nimbra":
		if !forceEML {
			if uri, ok := NimbraMessageURL(rfc822MessageID); ok {
				return exec.Command("nimbra", uri), nil
			}
		}
		if emlPath == "" {
			return nil, fmt.Errorf("no Message-ID or .eml available for Nimbra")
		}
		return exec.Command("nimbra", emlPath), nil
	case "thunderbird":
		if emlPath == "" {
			return nil, fmt.Errorf("missing .eml path for Thunderbird")
		}
		return exec.Command("thunderbird", emlPath), nil
	case "evolution":
		if emlPath == "" {
			return nil, fmt.Errorf("missing .eml path for Evolution")
		}
		return exec.Command("evolution", emlPath), nil
	default:
		return nil, fmt.Errorf("unsupported external mail app %q", appID)
	}
}

// BuildFallbackEML constructs a valid UTF-8 RFC 5322 .eml message from the
// locally cached thread/message metadata when offline or when a provider lacks
// raw message download.
func BuildFallbackEML(subject string, msg models.MessageView) []byte {
	var buf bytes.Buffer
	if msg.From != "" {
		fmt.Fprintf(&buf, "From: %s\r\n", msg.From)
	}
	if len(msg.To) > 0 {
		fmt.Fprintf(&buf, "To: %s\r\n", strings.Join(msg.To, ", "))
	}
	if len(msg.Cc) > 0 {
		fmt.Fprintf(&buf, "Cc: %s\r\n", strings.Join(msg.Cc, ", "))
	}
	if !msg.Date.IsZero() {
		fmt.Fprintf(&buf, "Date: %s\r\n", msg.Date.UTC().Format(time.RFC1123Z))
	}
	if subject != "" {
		fmt.Fprintf(&buf, "Subject: %s\r\n", mime.QEncoding.Encode("utf-8", subject))
	}
	if id := strings.TrimSpace(msg.RFC822MessageID); id != "" {
		if !strings.HasPrefix(id, "<") {
			id = "<" + id + ">"
		}
		fmt.Fprintf(&buf, "Message-ID: %s\r\n", id)
	}
	buf.WriteString("MIME-Version: 1.0\r\n")
	buf.WriteString("Content-Type: text/plain; charset=UTF-8\r\n")
	buf.WriteString("Content-Transfer-Encoding: quoted-printable\r\n\r\n")
	qp := quotedprintable.NewWriter(&buf)
	body := strings.ReplaceAll(strings.ReplaceAll(msg.BodyText, "\r\n", "\n"), "\n", "\r\n")
	_, _ = qp.Write([]byte(body))
	_ = qp.Close()
	return buf.Bytes()
}

var emlPruneMu sync.Mutex

// WriteCachedEML stores raw .eml bytes privately (0600) inside cacheDir and
// prunes stale entries beyond emlCacheMaxAge / emlCacheMaxBytes.
func WriteCachedEML(cacheDir, key, subject string, raw []byte) (string, error) {
	if err := os.MkdirAll(cacheDir, 0o700); err != nil {
		return "", err
	}
	sum := sha256.Sum256([]byte(key))
	slug := sanitizeSlug(subject)
	name := fmt.Sprintf("%s-%s.eml", slug, hex.EncodeToString(sum[:8]))
	outPath := filepath.Join(cacheDir, name)

	tmp, err := os.CreateTemp(cacheDir, ".tmp-*.eml")
	if err != nil {
		return "", err
	}
	if err := tmp.Chmod(0o600); err != nil {
		_ = tmp.Close()
		_ = os.Remove(tmp.Name())
		return "", err
	}
	if _, err := tmp.Write(raw); err != nil {
		_ = tmp.Close()
		_ = os.Remove(tmp.Name())
		return "", err
	}
	if err := tmp.Close(); err != nil {
		_ = os.Remove(tmp.Name())
		return "", err
	}
	if err := os.Rename(tmp.Name(), outPath); err != nil {
		_ = os.Remove(tmp.Name())
		return "", err
	}
	pruneEMLCache(cacheDir, outPath)
	return outPath, nil
}

func sanitizeSlug(s string) string {
	var b strings.Builder
	for _, r := range strings.TrimSpace(s) {
		if b.Len() >= 36 {
			break
		}
		if (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') || r == '-' || r == '_' {
			b.WriteRune(r)
		} else if r == ' ' {
			b.WriteByte('_')
		}
	}
	if b.Len() == 0 {
		return "message"
	}
	return b.String()
}

func pruneEMLCache(dir, keep string) {
	emlPruneMu.Lock()
	defer emlPruneMu.Unlock()
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	type item struct {
		path    string
		size    int64
		modTime time.Time
	}
	now := time.Now()
	var kept []item
	var total int64
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".eml") {
			continue
		}
		p := filepath.Join(dir, e.Name())
		info, err := e.Info()
		if err != nil {
			continue
		}
		if p != keep && now.Sub(info.ModTime()) > emlCacheMaxAge {
			_ = os.Remove(p)
			continue
		}
		kept = append(kept, item{path: p, size: info.Size(), modTime: info.ModTime()})
		total += info.Size()
	}
	if total <= emlCacheMaxBytes {
		return
	}
	sort.Slice(kept, func(i, j int) bool {
		return kept[i].modTime.Before(kept[j].modTime)
	})
	for _, it := range kept {
		if total <= emlCacheMaxBytes {
			break
		}
		if it.path == keep {
			continue
		}
		if os.Remove(it.path) == nil {
			total -= it.size
		}
	}
}
