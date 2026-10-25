package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestResolveWindowAppMatchesDesktopEntries(t *testing.T) {
	apps := []appInfo{
		{ID: "com.microsoft.VSCode", Name: "Visual Studio Code", Icon: "vscode"},
		{ID: "appimagekit_1a2d-qBittorrent", Name: "qBittorrent", Icon: "qbt"},
		{ID: "firefox", Name: "Firefox", Icon: "firefox", WMClass: "Navigator"},
		{ID: "kitty", Name: "kitty", Icon: "kitty"},
	}
	cases := []struct{ class, wantName, wantIcon string }{
		{"com.microsoft.VSCode", "Visual Studio Code", "vscode"}, // desktop id
		{"Navigator", "Firefox", "firefox"},                      // StartupWMClass
		{"KITTY", "kitty", "kitty"},                              // case-insensitive id
		{"org.qbittorrent.qBittorrent", "qBittorrent", "qbt"},    // last segment vs name
		{"unknown.App", "", ""},
	}
	for _, c := range cases {
		app := resolveWindowApp(c.class, apps)
		gotName, gotIcon := "", ""
		if app != nil {
			gotName, gotIcon = app.Name, app.Icon
		}
		if gotName != c.wantName || gotIcon != c.wantIcon {
			t.Errorf("%q → (%q, %q), want (%q, %q)", c.class, gotName, gotIcon, c.wantName, c.wantIcon)
		}
	}
}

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

func TestWindowEntriesSortByRecentUseAndSkipUnmapped(t *testing.T) {
	clients := []hyprClientFull{
		{Address: "0xb", Class: "kitty", Title: "older", FocusHistoryID: 2, Mapped: true},
		{Address: "0xa", Class: "kitty", Title: "current", FocusHistoryID: 0, Mapped: true},
		{Address: "0xc", Class: "kitty", Title: "hidden", FocusHistoryID: 1, Mapped: false},
	}
	got := windowEntries(clients, []appInfo{{ID: "kitty", Name: "kitty", Icon: "/abs/kitty.svg"}})
	if len(got) != 2 || got[0].Address != "0xa" || got[1].Address != "0xb" {
		t.Fatalf("entries = %+v", got)
	}
	if got[0].AppName != "kitty" {
		t.Errorf("appName = %q", got[0].AppName)
	}
}
