package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"github.com/duxlabs-dev/dux-go/qtruntime"
)

var qtRuntimeSonames = []string{
	qtruntime.Soname,      // libdux-qt-runtime.so.0
	"libdux-qt-base.so.0", // pre-rename runtime
}

var defaultLibDirs = []string{
	"/usr/lib",
	"/usr/lib64",
	"/usr/local/lib",
	"/usr/local/lib64",
	"/lib",
	"/lib64",
	"/usr/lib/x86_64-linux-gnu",
	"/usr/lib/aarch64-linux-gnu",
}

// uiRuntimeCommand picks the QML runtime command to launch shellDir:
//   - DMAIL_RUNTIME=qtruntime forces the embedded purego loader (`dmail qs -p ...`)
//   - DMAIL_RUNTIME=qs forces the external `qs` binary
//   - DMAIL_RUNTIME=auto (default) prefers libdux-qt-runtime.so.0 when present,
//     falling back to external `qs` on systems without Dux Desktop.
func uiRuntimeCommand(ctx context.Context, shellDir string) (*exec.Cmd, string) {
	return selectUIRuntimeCommand(
		ctx,
		shellDir,
		os.Getenv("DMAIL_RUNTIME"),
		hasQtRuntimeLibrary,
		func(name string) bool {
			_, err := exec.LookPath(name)
			return err == nil
		},
	)
}

func selectUIRuntimeCommand(
	ctx context.Context,
	shellDir string,
	mode string,
	hasRuntimeLib func() bool,
	hasBinary func(string) bool,
) (*exec.Cmd, string) {
	switch strings.ToLower(strings.TrimSpace(mode)) {
	case "qs", "quickshell":
		return exec.CommandContext(ctx, "qs", "-p", shellDir), "quickshell"
	case "qtruntime", "dux-qt-runtime", "runtime":
		return qtruntime.Command(ctx, "-p", shellDir), "dux-qt-runtime"
	default:
		if hasRuntimeLib() {
			return qtruntime.Command(ctx, "-p", shellDir), "dux-qt-runtime"
		}
		if hasBinary("qs") {
			return exec.CommandContext(ctx, "qs", "-p", shellDir), "quickshell"
		}
		return qtruntime.Command(ctx, "-p", shellDir), "dux-qt-runtime"
	}
}

// hasQtRuntimeLibrary checks whether libdux-qt-runtime.so.0 (or legacy
// libdux-qt-base.so.0) is available without dlopen'ing Qt into the daemon.
func hasQtRuntimeLibrary() bool {
	var dirs []string
	if exe, err := os.Executable(); err == nil {
		exeDir := filepath.Dir(exe)
		dirs = append(dirs,
			exeDir,
			filepath.Join(exeDir, "..", "lib", filepath.Base(exe)),
		)
	}
	if ldPath := os.Getenv("LD_LIBRARY_PATH"); ldPath != "" {
		for _, p := range filepath.SplitList(ldPath) {
			if p != "" {
				dirs = append(dirs, p)
			}
		}
	}
	dirs = append(dirs, defaultLibDirs...)

	for _, dir := range dirs {
		for _, soname := range qtRuntimeSonames {
			if info, err := os.Stat(filepath.Join(dir, soname)); err == nil && !info.IsDir() {
				return true
			}
		}
	}

	// Fallback to ldconfig cache for non-standard library layouts (e.g. NixOS).
	for _, bin := range []string{"/sbin/ldconfig", "ldconfig"} {
		out, err := exec.Command(bin, "-p").Output()
		if err != nil {
			continue
		}
		s := string(out)
		for _, soname := range qtRuntimeSonames {
			if strings.Contains(s, soname) {
				return true
			}
		}
		break
	}
	return false
}
