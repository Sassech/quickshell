package main

import (
	"os"
	"path/filepath"
	"testing"
)

// fakeCliphist puts a cliphist stub first on PATH: `list` prints the given
// listing and `delete` appends its stdin to the returned log file.
func fakeCliphist(t *testing.T, listing string) string {
	t.Helper()
	dir := t.TempDir()
	log := filepath.Join(dir, "deleted")
	if err := os.WriteFile(filepath.Join(dir, "listing"), []byte(listing), 0o644); err != nil {
		t.Fatal(err)
	}
	script := "#!/bin/sh\ncase \"$1\" in\n" +
		"list) cat \"" + filepath.Join(dir, "listing") + "\" ;;\n" +
		"delete) cat >> \"" + log + "\" ;;\n" +
		"*) exit 1 ;;\nesac\n"
	if err := os.WriteFile(filepath.Join(dir, "cliphist"), []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	return log
}

func TestClipboardDeleteRemovesOnlyTheMatchingEntry(t *testing.T) {
	log := fakeCliphist(t, "12\tsecond\n1\tfirst entry\n")
	if code := runClipboardDelete("1"); code != 0 {
		t.Fatalf("exit = %d, want 0", code)
	}
	got, err := os.ReadFile(log)
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != "1\tfirst entry\n" {
		t.Errorf("cliphist delete got %q, want the full line of entry 1", got)
	}
}

func TestClipboardDeleteUnknownIDDeletesNothing(t *testing.T) {
	log := fakeCliphist(t, "12\tsecond\n")
	if code := runClipboardDelete("1"); code == 0 {
		t.Errorf("exit = 0 for an unknown id")
	}
	if _, err := os.Stat(log); err == nil {
		t.Errorf("cliphist delete was called for an unknown id")
	}
}

func TestClipboardDeleteEmptyIDFails(t *testing.T) {
	log := fakeCliphist(t, "1\tfirst\n")
	if code := runClipboardDelete(""); code == 0 {
		t.Errorf("exit = 0 for an empty id")
	}
	if _, err := os.Stat(log); err == nil {
		t.Errorf("cliphist delete was called for an empty id")
	}
}

func TestClipboardDeleteIsDispatched(t *testing.T) {
	log := fakeCliphist(t, "7\tseven\n")
	if code := dispatchCommand("clipboard-delete", []string{"7"}); code != 0 {
		t.Fatalf("exit = %d, want 0", code)
	}
	if got, _ := os.ReadFile(log); string(got) != "7\tseven\n" {
		t.Errorf("cliphist delete got %q", got)
	}
}
