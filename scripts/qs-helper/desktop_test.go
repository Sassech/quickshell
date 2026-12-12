package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestParseDesktopReadsIDAndWMClass(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "org.example.Tool.desktop")
	content := "[Desktop Entry]\nName=Tool\nExec=tool %U\nIcon=tool\nStartupWMClass=ToolWin\n[Desktop Action new]\nStartupWMClass=Wrong\n"
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
	info := parseDesktop(path)
	if info == nil || info.ID != "org.example.Tool" || info.WMClass != "ToolWin" {
		t.Fatalf("parseDesktop = %+v", info)
	}
}
