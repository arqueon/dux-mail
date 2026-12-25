package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/arqueon/dux-mail/core/ent/account"
	"github.com/arqueon/dux-mail/core/internal/externalopen"
	"github.com/arqueon/dux-mail/core/internal/provider"
	"github.com/arqueon/dux-mail/core/internal/settings"
	"github.com/arqueon/dux-mail/core/repo"
)

type fakeExternalProvider struct {
	id     string
	email  string
	raw    []byte
	rawErr error
}

func (f *fakeExternalProvider) ID() string { return f.id }
func (f *fakeExternalProvider) Capabilities() provider.Capability {
	return provider.CapDeepLink
}
func (f *fakeExternalProvider) Sync(context.Context, string) (provider.Changes, string, error) {
	return provider.Changes{}, "", nil
}
func (f *fakeExternalProvider) ModifyFlags(context.Context, []string, []provider.Flag, []provider.Flag) error {
	return nil
}
func (f *fakeExternalProvider) Archive(context.Context, []string) error   { return nil }
func (f *fakeExternalProvider) Unarchive(context.Context, []string) error { return nil }
func (f *fakeExternalProvider) Trash(context.Context, []string) error     { return nil }
func (f *fakeExternalProvider) Spam(context.Context, []string) error      { return nil }
func (f *fakeExternalProvider) Unspam(context.Context, []string) error    { return nil }
func (f *fakeExternalProvider) SendReply(context.Context, string, provider.ReplyDraft) error {
	return nil
}
func (f *fakeExternalProvider) Compose(context.Context, provider.ComposeDraft) error { return nil }
func (f *fakeExternalProvider) WebLink(threadID, _ string) (string, bool) {
	return "https://mail.google.com/mail/u/0/?authuser=" + f.email + "#all/" + threadID, true
}
func (f *fakeExternalProvider) FetchRawMessage(context.Context, string) ([]byte, error) {
	return f.raw, f.rawErr
}

func TestOpenThreadExternallyAndResolveComposeThreading(t *testing.T) {
	ctx := context.Background()
	db, err := repo.OpenMemory(ctx)
	if err != nil {
		t.Fatalf("OpenMemory: %v", err)
	}
	defer db.Close()

	acctID := uuid.New()
	_, err = db.Account.Create().
		SetID(acctID).
		SetType(account.TypeGmail).
		SetEmail("ruben@udg.mx").
		SetDisplayName("Ruben").
		Save(ctx)
	if err != nil {
		t.Fatalf("create account: %v", err)
	}
	th, err := db.Thread.Create().
		SetAccountID(acctID).
		SetProviderThreadID("th-123").
		SetSubject("Quarterly report").
		SetLastMessageAt(time.Now().UTC()).
		Save(ctx)
	if err != nil {
		t.Fatalf("create thread: %v", err)
	}
	_, err = db.Message.Create().
		SetThreadID(th.ID).
		SetProviderMessageID("msg-1").
		SetRfc822MessageID("<first@example.org>").
		SetFrom("alice@example.org").
		SetTo([]string{"ruben@udg.mx"}).
		SetDate(time.Now().UTC().Add(-time.Hour)).
		SetBodyText("First message").
		Save(ctx)
	if err != nil {
		t.Fatalf("create msg1: %v", err)
	}
	_, err = db.Message.Create().
		SetThreadID(th.ID).
		SetProviderMessageID("msg-2").
		SetRfc822MessageID("<second+1@example.org>").
		SetFrom("bob@example.org").
		SetTo([]string{"ruben@udg.mx"}).
		SetDate(time.Now().UTC()).
		SetBodyText("Second message").
		Save(ctx)
	if err != nil {
		t.Fatalf("create msg2: %v", err)
	}

	tmpCache := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", tmpCache)

	st := settings.NewStore(filepath.Join(t.TempDir(), "settings.json"))
	reg := &registry{providers: map[uuid.UUID]provider.Provider{
		acctID: &fakeExternalProvider{
			id:    acctID.String(),
			email: "ruben@udg.mx",
			raw:   []byte("From: bob@example.org\r\nSubject: Quarterly report\r\n\r\nRaw body\r\n"),
		},
	}}
	d := &daemon{
		db:       db,
		repo:     repo.New(db),
		registry: reg,
		settings: st,
	}

	origStart := startExternalCmd
	origDiscoverApps := discoverExternalApps
	origDiscoverProfiles := discoverBrowserProfiles
	origLookPath := lookPathExternal
	t.Cleanup(func() {
		startExternalCmd = origStart
		discoverExternalApps = origDiscoverApps
		discoverBrowserProfiles = origDiscoverProfiles
		lookPathExternal = origLookPath
	})

	var launched [][]string
	startExternalCmd = func(cmd *exec.Cmd) error {
		launched = append(launched, append([]string(nil), cmd.Args...))
		return nil
	}
	discoverBrowserProfiles = func() []externalopen.BrowserProfile {
		return []externalopen.BrowserProfile{
			{ID: "google-chrome-beta::Profile 3", Browser: "google-chrome-beta", BrowserName: "Google Chrome Beta", Family: "chromium", ProfileDir: "Profile 3", ProfileName: "UDG", Email: "ruben@udg.mx"},
		}
	}
	discoverExternalApps = func() []externalopen.AppTarget {
		return []externalopen.AppTarget{
			{ID: "browser", Name: "Browser", Kind: "browser", Method: "web", Available: true},
			{ID: "nimbra", Name: "Nimbra", Kind: "app", Method: "nimbra-uri", Command: "/usr/bin/nimbra", Available: true},
			{ID: "thunderbird", Name: "Thunderbird", Kind: "app", Method: "eml", Command: "/usr/bin/thunderbird", Available: true},
		}
	}
	lookPathExternal = func(name string) (string, error) {
		return "/usr/bin/" + name, nil
	}

	// 1. Browser auto-matches Chrome Beta Profile 3 by account email.
	res, err := d.openThreadExternally(ctx, th.ID, "", "browser", "", false)
	if err != nil {
		t.Fatalf("open browser: %v", err)
	}
	if res["profile"] != "google-chrome-beta::Profile 3" {
		t.Fatalf("unexpected profile result: %+v", res)
	}
	if len(launched) != 1 || launched[0][0] != "google-chrome-beta" || launched[0][1] != "--profile-directory=Profile 3" {
		t.Fatalf("unexpected browser cmd: %+v", launched)
	}

	// 2. Nimbra prefers native nimbra://message/... deep link.
	res, err = d.openThreadExternally(ctx, th.ID, "", "nimbra", "", false)
	if err != nil {
		t.Fatalf("open nimbra: %v", err)
	}
	if res["method"] != "nimbra-uri" {
		t.Fatalf("expected nimbra-uri, got %+v", res)
	}
	wantURI := "nimbra://message/%3Csecond%2B1@example.org%3E"
	if launched[1][0] != "nimbra" || launched[1][1] != wantURI {
		t.Fatalf("unexpected nimbra cmd: %+v", launched[1])
	}

	// 3. Thunderbird downloads real provider .eml and caches it with 0600 perms.
	res, err = d.openThreadExternally(ctx, th.ID, "", "thunderbird", "", false)
	if err != nil {
		t.Fatalf("open thunderbird: %v", err)
	}
	if res["emlSource"] != "provider" {
		t.Fatalf("expected provider eml, got %+v", res)
	}
	emlPath, _ := res["path"].(string)
	info, err := os.Stat(emlPath)
	if err != nil {
		t.Fatalf("stat eml: %v", err)
	}
	if info.Mode().Perm() != 0o600 {
		t.Fatalf("expected 0600 perms, got %o", info.Mode().Perm())
	}
	raw, _ := os.ReadFile(emlPath)
	if !strings.Contains(string(raw), "Raw body") {
		t.Fatalf("unexpected eml content: %q", string(raw))
	}

	// 4. resolveComposeThreading wires ProviderThreadID, InReplyTo, References.
	draft := provider.ComposeDraft{}
	d.resolveComposeThreading(ctx, &draft, th.ID, "", "msg-2")
	if draft.ProviderThreadID != "th-123" || draft.InReplyTo != "<second+1@example.org>" {
		t.Fatalf("unexpected threading: %+v", draft)
	}
	if draft.References != "<first@example.org> <second+1@example.org>" {
		t.Fatalf("unexpected references: %q", draft.References)
	}

	// 5. externalTargets reports matched profile for the account.
	targets, err := d.externalTargets(ctx)
	if err != nil {
		t.Fatalf("externalTargets: %v", err)
	}
	accts, _ := targets["accounts"].([]map[string]any)
	if len(accts) != 1 || accts[0]["matchedProfile"] == nil {
		t.Fatalf("expected matched profile in externalTargets: %+v", targets)
	}
}
