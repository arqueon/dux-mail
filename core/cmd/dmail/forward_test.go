package main

import (
	"context"
	"path/filepath"
	"testing"
	"time"

	"github.com/arqueon/dux-mail/core/config"
	"github.com/arqueon/dux-mail/core/ent/account"
	"github.com/arqueon/dux-mail/core/internal/provider"
	"github.com/arqueon/dux-mail/core/models"
	"github.com/arqueon/dux-mail/core/repo"
)

func TestForwardAttachmentsCachesEveryFile(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	ctx := context.Background()
	db, err := repo.OpenFile(ctx, filepath.Join(t.TempDir(), "test.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	r := repo.New(db)
	reg := newRegistry(&config.Config{}, db)
	acct := db.Account.Create().SetType(account.TypeGmail).SetEmail("u@example.org").SaveX(ctx)
	reg.providers[acct.ID] = &fakeAttProvider{data: map[string][]byte{
		"m-2|att-1|report.pdf": []byte("%PDF-1.7 payload"),
		"m-2|att-2|photo.jpg":  []byte("jpeg bytes"),
	}}
	d := &daemon{db: db, repo: r, registry: reg}

	th := db.Thread.Create().SetAccount(acct).SetProviderThreadID("th-1").SetSubject("Docs").SetLastMessageAt(time.Now()).SaveX(ctx)
	db.Message.Create().SetThread(th).SetProviderMessageID("m-1").SetFrom("a@b.org").SetDate(time.Now().Add(-time.Hour)).
		SetAttachments([]provider.AttachmentMeta{{Filename: "old.txt", AttachmentID: "att-0"}}).SaveX(ctx)
	db.Message.Create().SetThread(th).SetProviderMessageID("m-2").SetFrom("a@b.org").SetDate(time.Now()).
		SetAttachments([]provider.AttachmentMeta{
			{Filename: "report.pdf", MimeType: "application/pdf", AttachmentID: "att-1"},
			{Filename: "photo.jpg", MimeType: "image/jpeg", AttachmentID: "att-2"},
		}).SaveX(ctx)

	detail, err := r.GetThread(ctx, th.ID)
	if err != nil {
		t.Fatal(err)
	}
	last := detail.Messages[len(detail.Messages)-1]
	atts, err := d.forwardAttachments(ctx, acct.ID, last)
	if err != nil {
		t.Fatal(err)
	}
	if len(atts) != 2 {
		t.Fatalf("want the latest message's 2 attachments, got %+v", atts)
	}
	for i, want := range []struct {
		name string
		size int64
	}{{"report.pdf", 16}, {"photo.jpg", 10}} {
		a := atts[i]
		if a.Filename != want.name || a.Size != want.size || a.Path == "" || a.MessageID != "m-2" {
			t.Fatalf("attachment %d: got %+v, want %s (%d bytes) from m-2", i, a, want.name, want.size)
		}
	}

	// A file the provider cannot deliver fails the forward instead of
	// sending it without the attachment.
	reg.providers[acct.ID] = &fakeAttProvider{data: map[string][]byte{}}
	last.Attachments = append(last.Attachments, models.AttachmentView{Filename: "missing.zip", AttachmentID: "att-9"})
	if _, err := d.forwardAttachments(ctx, acct.ID, last); err == nil {
		t.Fatal("expected an error for an attachment without payload")
	}
}

func TestValidateRecipientAddresses(t *testing.T) {
	valid := [][]string{
		{"guadalupe.delgado@udg.mx"},
		{"Guadalupe Delgado <guadalupe.delgado@udg.mx>", "ok+tag@sub.example.org"},
	}
	for _, list := range valid {
		if err := validateRecipientAddresses(list); err != nil {
			t.Errorf("validateRecipientAddresses(%q) unexpected error: %v", list, err)
		}
	}

	invalid := [][]string{
		{"guadalupe.delgado@udgvirtual.udg.mx", "Lupita me registras en esta actividad?"},
		{"not-an-email"},
		{"user@localhost"},
		{"user@.example.org"},
		{"user@example..org"},
		{"user@example.org\r\nBcc: evil@example.org"},
		{""},
	}
	for _, list := range invalid {
		if err := validateRecipientAddresses(list); err == nil {
			t.Errorf("validateRecipientAddresses(%q) expected error, got nil", list)
		}
	}
}
