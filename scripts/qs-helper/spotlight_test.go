package main

import (
	"os/exec"
	"testing"
)

// The quoted value must reach bash -c as the exact original string.
func TestShellQuoteRoundTripsThroughBash(t *testing.T) {
	cases := []string{
		"plain",
		"it's here",
		`back\slash`,
		"'leading and trailing'",
		"$(touch /tmp/x) `id` $HOME",
		"",
	}
	for _, s := range cases {
		out, err := exec.Command("bash", "-c", "printf %s "+shellQuote(s)).Output()
		if err != nil {
			t.Errorf("%q: bash failed: %v", s, err)
			continue
		}
		if string(out) != s {
			t.Errorf("%q: bash got %q", s, out)
		}
	}
}
