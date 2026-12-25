package main

import (
	"context"
	"fmt"
	"log/slog"
	"os/exec"
	"strings"
	"time"

	"github.com/arqueon/dux-mail/core/ent/account"
	"github.com/arqueon/dux-mail/core/ent/thread"
	"github.com/arqueon/dux-mail/core/internal/externalopen"
	"github.com/arqueon/dux-mail/core/internal/paths"
	"github.com/arqueon/dux-mail/core/internal/provider"
	"github.com/arqueon/dux-mail/core/models"
)

// Package-level seams overridden in tests so unit tests never spawn real
// browsers or desktop mail apps.
var (
	startExternalCmd        = func(cmd *exec.Cmd) error { return cmd.Start() }
	discoverExternalApps    = externalopen.DiscoverApps
	discoverBrowserProfiles = externalopen.DiscoverBrowserProfiles
	lookPathExternal        = exec.LookPath
)

// externalTargets returns installed external apps, discovered browser
// profiles, and per-account resolved defaults/matches for the UI picker and
// Settings modal.
func (d *daemon) externalTargets(ctx context.Context) (map[string]any, error) {
	apps := discoverExternalApps()
	profiles := discoverBrowserProfiles()
	s := d.settings.Get()

	var accounts []models.AccountView
	if d.repo != nil {
		if list, err := d.repo.Accounts(ctx); err == nil {
			accounts = list
		}
	}

	acctTargets := make([]map[string]any, 0, len(accounts))
	for _, a := range accounts {
		matched := externalopen.MatchProfileByEmail(profiles, a.Email)
		entry := map[string]any{
			"accountId":       a.ID,
			"email":           a.Email,
			"type":            a.Type,
			"defaultApp":      s.ExternalAppFor(a.ID),
			"appOverride":     s.ExternalAppByAccount[a.ID],
			"profileOverride": s.BrowserProfileFor(a.ID),
			"matchedProfile":  matched,
		}
		acctTargets = append(acctTargets, entry)
	}

	return map[string]any{
		"apps":       apps,
		"profiles":   profiles,
		"defaultApp": s.ExternalApp,
		"accounts":   acctTargets,
	}, nil
}

func (d *daemon) resolveBrowserProfile(accountID, email, profileOverride string) *externalopen.BrowserProfile {
	override := strings.TrimSpace(profileOverride)
	if override == "" && d.settings != nil {
		override = d.settings.Get().BrowserProfileFor(accountID)
	}
	if override == "system" {
		return nil
	}
	profiles := discoverBrowserProfiles()
	if override != "" && override != "auto" {
		if p := externalopen.FindProfileByID(profiles, override); p != nil {
			return p
		}
	}
	return externalopen.MatchProfileByEmail(profiles, email)
}

func (d *daemon) accountInfo(ctx context.Context, accountID string) (email, acctType string) {
	if accountID == "" || d.repo == nil {
		return "", ""
	}
	accounts, err := d.repo.Accounts(ctx)
	if err != nil {
		return "", ""
	}
	for _, a := range accounts {
		if a.ID == accountID {
			return a.Email, a.Type
		}
	}
	return "", ""
}

func (d *daemon) openWebURLForAccount(ctx context.Context, accountID, email, targetURL, profileOverride string) error {
	if strings.TrimSpace(targetURL) == "" {
		return fmt.Errorf("empty url")
	}
	if email == "" && accountID != "" {
		email, _ = d.accountInfo(ctx, accountID)
	}
	prof := d.resolveBrowserProfile(accountID, email, profileOverride)
	cmd := externalopen.BuildBrowserCommand(targetURL, prof)
	if err := startExternalCmd(cmd); err != nil {
		return fmt.Errorf("failed to launch browser: %w", err)
	}
	return nil
}

func selectThreadMessage(detail *models.ThreadDetail, messageID string) models.MessageView {
	if detail == nil || len(detail.Messages) == 0 {
		return models.MessageView{}
	}
	want := strings.TrimSpace(messageID)
	if want != "" {
		for _, m := range detail.Messages {
			if m.ProviderMessageID == want || m.RFC822MessageID == want {
				return m
			}
		}
	}
	return detail.Messages[len(detail.Messages)-1]
}

func (d *daemon) ensureMessageEML(ctx context.Context, detail *models.ThreadDetail, msg models.MessageView) (string, string, error) {
	key := detail.AccountID + ":" + msg.ProviderMessageID
	if msg.ProviderMessageID == "" {
		key = fmt.Sprintf("%s:%d:%s", detail.AccountID, detail.ID, msg.RFC822MessageID)
	}

	if d.registry != nil && msg.ProviderMessageID != "" {
		if acctUUID, err := parseUUID(detail.AccountID); err == nil {
			if prov, ok := d.registry.Provider(acctUUID); ok {
				if rawFetcher, ok := prov.(provider.RawMessageFetcher); ok {
					fctx, cancel := context.WithTimeout(ctx, 15*time.Second)
					raw, ferr := rawFetcher.FetchRawMessage(fctx, msg.ProviderMessageID)
					cancel()
					if ferr == nil && len(raw) > 0 {
						p, werr := externalopen.WriteCachedEML(paths.EMLCacheDir(), key, detail.Subject, raw)
						if werr != nil {
							return "", "", werr
						}
						return p, "provider", nil
					}
					slog.Warn("raw eml download failed; using local fallback eml", "account", detail.AccountID, "message", msg.ProviderMessageID, "err", ferr)
				}
			}
		}
	}

	fallback := externalopen.BuildFallbackEML(detail.Subject, msg)
	p, err := externalopen.WriteCachedEML(paths.EMLCacheDir(), key+":fallback", detail.Subject, fallback)
	if err != nil {
		return "", "", err
	}
	return p, "fallback", nil
}

func (d *daemon) openThreadExternally(ctx context.Context, threadID int, messageID, targetOverride, profileOverride string, forceEML bool) (map[string]any, error) {
	detail, err := d.repo.GetThread(ctx, threadID)
	if err != nil {
		return nil, err
	}
	msg := selectThreadMessage(detail, messageID)
	email, acctType := d.accountInfo(ctx, detail.AccountID)

	target := strings.TrimSpace(targetOverride)
	if target == "" {
		if d.settings != nil {
			target = d.settings.Get().ExternalAppFor(detail.AccountID)
		} else {
			target = "browser"
		}
	}

	if target == "browser" {
		acctUUID, err := parseUUID(detail.AccountID)
		if err != nil {
			return nil, fmt.Errorf("bad account id")
		}
		if d.registry == nil {
			return nil, fmt.Errorf("provider registry unavailable")
		}
		prov, ok := d.registry.Provider(acctUUID)
		if !ok {
			return nil, fmt.Errorf("account provider unavailable")
		}
		webMsgID := msg.RFC822MessageID
		if acctType == "microsoft" && msg.ProviderMessageID != "" {
			webMsgID = msg.ProviderMessageID
		}
		u, ok := prov.WebLink(detail.ProviderThreadID, webMsgID)
		if !ok || u == "" {
			return nil, fmt.Errorf("this account does not support opening in a web browser")
		}
		prof := d.resolveBrowserProfile(detail.AccountID, email, profileOverride)
		cmd := externalopen.BuildBrowserCommand(u, prof)
		if err := startExternalCmd(cmd); err != nil {
			return nil, fmt.Errorf("failed to launch browser: %w", err)
		}
		res := map[string]any{
			"target": "browser",
			"method": "web",
			"url":    u,
		}
		if prof != nil {
			res["profile"] = prof.ID
			res["browser"] = prof.BrowserName
		}
		return res, nil
	}

	// Verify desktop mail app is installed before downloading .eml or spawning.
	if _, err := lookPathExternal(target); err != nil {
		return nil, fmt.Errorf("%s is not installed", target)
	}

	if target == "nimbra" && !forceEML && strings.TrimSpace(msg.RFC822MessageID) != "" {
		cmd, err := externalopen.BuildAppCommand("nimbra", msg.RFC822MessageID, "", false)
		if err != nil {
			return nil, err
		}
		if err := startExternalCmd(cmd); err != nil {
			return nil, fmt.Errorf("failed to launch nimbra: %w", err)
		}
		return map[string]any{
			"target": "nimbra",
			"method": "nimbra-uri",
		}, nil
	}

	emlPath, source, err := d.ensureMessageEML(ctx, detail, msg)
	if err != nil {
		return nil, fmt.Errorf("failed to prepare .eml: %w", err)
	}
	cmd, err := externalopen.BuildAppCommand(target, msg.RFC822MessageID, emlPath, forceEML || target != "nimbra")
	if err != nil {
		return nil, err
	}
	if err := startExternalCmd(cmd); err != nil {
		return nil, fmt.Errorf("failed to launch %s: %w", target, err)
	}
	return map[string]any{
		"target":    target,
		"method":    "eml",
		"emlSource": source,
		"path":      emlPath,
	}, nil
}

// openThreadByProviderID resolves a provider thread ID to its local thread
// and opens it using the configured external opener (or falls back to the
// account's web link in its matched browser profile).
func (d *daemon) openThreadByProviderID(ctx context.Context, accountID, providerThreadID string) {
	id, err := parseUUID(accountID)
	if err != nil {
		return
	}
	if d.db != nil {
		if t, err := d.db.Thread.Query().
			Where(thread.HasAccountWith(account.IDEQ(id)), thread.ProviderThreadIDEQ(providerThreadID)).
			Only(ctx); err == nil {
			if _, err := d.openThreadExternally(ctx, t.ID, "", "", "", false); err == nil {
				return
			}
		}
	}
	if d.registry == nil {
		return
	}
	prov, ok := d.registry.Provider(id)
	if !ok {
		return
	}
	if u, ok := prov.WebLink(providerThreadID, ""); ok {
		_ = d.openWebURLForAccount(ctx, accountID, "", u, "")
	}
}

// resolveComposeThreading fills ProviderThreadID, InReplyTo (RFC 822 Message-ID),
// and References on draft when sending an expanded reply from ComposeModal.
func (d *daemon) resolveComposeThreading(ctx context.Context, draft *provider.ComposeDraft, threadID int, providerThreadID, inReplyTo string) {
	if threadID > 0 && d.repo != nil {
		if detail, err := d.repo.GetThread(ctx, threadID); err == nil {
			if providerThreadID == "" {
				providerThreadID = detail.ProviderThreadID
			}
			var refs []string
			seen := map[string]bool{}
			var matchedRFCID string
			for _, m := range detail.Messages {
				rfcID := normalizeAngleMessageID(m.RFC822MessageID)
				if rfcID != "" && !seen[rfcID] {
					seen[rfcID] = true
					refs = append(refs, rfcID)
				}
				if inReplyTo != "" && (m.ProviderMessageID == inReplyTo || m.RFC822MessageID == inReplyTo || rfcID == normalizeAngleMessageID(inReplyTo)) {
					matchedRFCID = rfcID
				}
			}
			if matchedRFCID == "" && len(refs) > 0 {
				matchedRFCID = refs[len(refs)-1]
			}
			if matchedRFCID != "" {
				draft.InReplyTo = matchedRFCID
			}
			if len(refs) > 0 {
				draft.References = strings.Join(refs, " ")
			}
		}
	}
	if draft.InReplyTo == "" && strings.Contains(inReplyTo, "@") {
		draft.InReplyTo = normalizeAngleMessageID(inReplyTo)
	}
	if providerThreadID != "" {
		draft.ProviderThreadID = providerThreadID
	}
}

func normalizeAngleMessageID(id string) string {
	s := strings.TrimSpace(id)
	if s == "" {
		return ""
	}
	if !strings.HasPrefix(s, "<") {
		s = "<" + s
	}
	if !strings.HasSuffix(s, ">") {
		s += ">"
	}
	return s
}
