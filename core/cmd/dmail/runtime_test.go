package main

import (
	"context"
	"testing"
)

func TestSelectUIRuntimeCommand(t *testing.T) {
	ctx := context.Background()

	t.Run("auto prefers dux-qt-runtime when library present", func(t *testing.T) {
		cmd, rt := selectUIRuntimeCommand(ctx, "/tmp/shell", "", func() bool { return true }, func(string) bool { return true })
		if rt != "dux-qt-runtime" {
			t.Fatalf("runtime = %q, want dux-qt-runtime", rt)
		}
		if len(cmd.Args) < 4 || cmd.Args[1] != "qs" || cmd.Args[2] != "-p" || cmd.Args[3] != "/tmp/shell" {
			t.Fatalf("unexpected args: %v", cmd.Args)
		}
	})

	t.Run("auto falls back to qs when library missing", func(t *testing.T) {
		cmd, rt := selectUIRuntimeCommand(ctx, "/tmp/shell", "auto", func() bool { return false }, func(name string) bool { return name == "qs" })
		if rt != "quickshell" {
			t.Fatalf("runtime = %q, want quickshell", rt)
		}
		if len(cmd.Args) != 3 || cmd.Args[0] != "qs" || cmd.Args[1] != "-p" || cmd.Args[2] != "/tmp/shell" {
			t.Fatalf("unexpected args: %v", cmd.Args)
		}
	})

	t.Run("explicit qs override", func(t *testing.T) {
		_, rt := selectUIRuntimeCommand(ctx, "/tmp/shell", "qs", func() bool { return true }, func(string) bool { return true })
		if rt != "quickshell" {
			t.Fatalf("runtime = %q, want quickshell", rt)
		}
	})

	t.Run("explicit qtruntime override", func(t *testing.T) {
		_, rt := selectUIRuntimeCommand(ctx, "/tmp/shell", "qtruntime", func() bool { return false }, func(string) bool { return true })
		if rt != "dux-qt-runtime" {
			t.Fatalf("runtime = %q, want dux-qt-runtime", rt)
		}
	})
}
