package main

import (
	"os"

	"github.com/duxlabs-dev/dux-go/qtruntime"
)

// Set at build time via -ldflags (see core/Makefile).
var (
	Version   = "dev"
	Commit    = "none"
	BuildTime = "unknown"
)

func main() {
	qtruntime.MaybeRunAndExit(nil)
	if err := rootCmd.Execute(); err != nil {
		os.Exit(1)
	}
}
