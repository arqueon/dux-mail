package repo

import (
	"context"
	"path/filepath"
	"testing"
	"time"
)

// A transaction that reads, lets another connection commit, then writes
// must not fail with SQLITE_BUSY_SNAPSHOT (517): the queue's optimistic
// apply does exactly this while sync writes.
func TestTxReadThenWriteSurvivesConcurrentWriter(t *testing.T) {
	ctx := context.Background()
	c, err := OpenFile(ctx, filepath.Join(t.TempDir(), "lock.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	acct := c.Account.Create().SetType("gmail").SetEmail("lock@example.org").SaveX(ctx)
	th := c.Thread.Create().SetAccount(acct).SetProviderThreadID("t").SetSubject("s").SetLastMessageAt(time.Now()).SaveX(ctx)

	tx, err := c.Tx(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Thread.Get(ctx, th.ID); err != nil { // read first
		t.Fatal(err)
	}
	other := make(chan error, 1)
	go func() { // another connection writes meanwhile (the sync)
		other <- c.Thread.UpdateOneID(th.ID).SetSubject("from sync").Exec(ctx)
	}()
	time.Sleep(100 * time.Millisecond)
	if err := tx.Thread.UpdateOneID(th.ID).SetUnread(false).Exec(ctx); err != nil {
		_ = tx.Rollback()
		t.Fatalf("write after concurrent commit: %v", err)
	}
	if err := tx.Commit(); err != nil {
		t.Fatal(err)
	}
	if err := <-other; err != nil {
		t.Fatalf("concurrent writer: %v", err)
	}
}
