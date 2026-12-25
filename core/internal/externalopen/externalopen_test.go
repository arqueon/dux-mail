package externalopen

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/arqueon/dux-mail/core/models"
)

func TestNimbraMessageURL(t *testing.T) {
	cases := []struct {
		in   string
		want string
		ok   bool
	}{
		{
			in:   "abc+1/2@mail.gmail.com",
			want: "nimbra://message/%3Cabc%2B1%2F2@mail.gmail.com%3E",
			ok:   true,
		},
		{
			in:   "  <simple-id_1.0~test@udg.mx>  ",
			want: "nimbra://message/%3Csimple-id_1.0~test@udg.mx%3E",
			ok:   true,
		},
		{
			in: "",
			ok: false,
		},
		{
			in: "bad<nested>@x.org",
			ok: false,
		},
	}
	for _, tc := range cases {
		got, ok := NimbraMessageURL(tc.in)
		if ok != tc.ok || got != tc.want {
			t.Errorf("NimbraMessageURL(%q) = (%q, %v), want (%q, %v)", tc.in, got, ok, tc.want, tc.ok)
		}
	}
}

func TestDiscoverBrowserProfilesAndMatch(t *testing.T) {
	home := t.TempDir()
	cfg := filepath.Join(home, ".config")
	chromeDir := filepath.Join(cfg, "google-chrome-beta")
	if err := os.MkdirAll(chromeDir, 0o755); err != nil {
		t.Fatal(err)
	}
	localState := `{
		"profile": {
			"info_cache": {
				"Default": {"name": "Ruben", "user_name": "arqueonautis@gmail.com"},
				"Profile 3": {"name": "udg.mx", "user_name": "ruben.garcia.sanchez@udg.mx"}
			}
		}
	}`
	if err := os.WriteFile(filepath.Join(chromeDir, "Local State"), []byte(localState), 0o600); err != nil {
		t.Fatal(err)
	}
	ffDir := filepath.Join(home, ".mozilla", "firefox")
	if err := os.MkdirAll(ffDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(ffDir, "profiles.ini"), []byte("[Profile0]\nName=default-release\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	look := func(name string) (string, error) {
		switch name {
		case "google-chrome-beta":
			return "/usr/bin/google-chrome-beta", nil
		case "firefox":
			return "/usr/bin/firefox", nil
		default:
			return "", os.ErrNotExist
		}
	}
	profiles := discoverBrowserProfilesIn(home, cfg, look)
	if len(profiles) != 3 {
		t.Fatalf("expected 3 profiles, got %+v", profiles)
	}
	if profiles[0].ProfileDir != "Default" {
		t.Errorf("expected Default first, got %+v", profiles[0])
	}
	matched := MatchProfileByEmail(profiles, "RUBEN.GARCIA.SANCHEZ@UDG.MX")
	if matched == nil || matched.ProfileDir != "Profile 3" || matched.Browser != "google-chrome-beta" {
		t.Fatalf("unexpected match: %+v", matched)
	}
	cmd := BuildBrowserCommand("https://mail.google.com/mail/u/0/#all/abc", matched)
	if len(cmd.Args) != 3 || cmd.Args[0] != "google-chrome-beta" || cmd.Args[1] != "--profile-directory=Profile 3" {
		t.Fatalf("unexpected browser cmd: %v", cmd.Args)
	}
}

func TestDiscoverAppsOnlyInstalled(t *testing.T) {
	apps := discoverAppsWith(func(name string) (string, error) {
		if name == "nimbra" || name == "thunderbird" {
			return "/usr/bin/" + name, nil
		}
		return "", os.ErrNotExist
	})
	if len(apps) != 3 {
		t.Fatalf("expected browser+nimbra+thunderbird, got %+v", apps)
	}
	for _, a := range apps {
		if a.ID == "evolution" {
			t.Fatalf("evolution should not appear when not installed")
		}
	}
}

func TestFallbackEMLAndCachePermissions(t *testing.T) {
	raw := BuildFallbackEML("Revisión urgente", models.MessageView{
		From:            "Ana <ana@example.org>",
		To:              []string{"ruben@udg.mx"},
		Date:            time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC),
		RFC822MessageID: "msg-77@example.org",
		BodyText:        "Hola mundo",
	})
	s := string(raw)
	if !strings.Contains(s, "Message-ID: <msg-77@example.org>") || !strings.Contains(s, "Hola mundo") {
		t.Fatalf("unexpected fallback EML:\n%s", s)
	}

	dir := t.TempDir()
	path, err := WriteCachedEML(dir, "acc:msg-77", "Revisión urgente", raw)
	if err != nil {
		t.Fatal(err)
	}
	st, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if st.Mode().Perm() != 0o600 {
		t.Errorf("eml mode = %o, want 0600", st.Mode().Perm())
	}
}
