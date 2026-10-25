package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os/exec"
	"sort"
	"strings"
	"time"
)

// window-list: ventanas en orden de uso reciente con nombre e ícono de su app,
// para el selector alt-tab (DesktopEntries de Quickshell no resuelve en esta build).

type hyprClientFull struct {
	Address        string `json:"address"`
	Class          string `json:"class"`
	Title          string `json:"title"`
	FocusHistoryID int    `json:"focusHistoryID"`
	Mapped         bool   `json:"mapped"`
}

type windowEntry struct {
	Address  string `json:"address"`
	Class    string `json:"class"`
	Title    string `json:"title"`
	AppName  string `json:"appName"`
	IconPath string `json:"iconPath"`
}

// lastSegment: "org.qbittorrent.qBittorrent" → "qBittorrent".
func lastSegment(s string) string {
	if i := strings.LastIndex(s, "."); i >= 0 {
		return s[i+1:]
	}
	return s
}

// resolveWindowApp: StartupWMClass, luego id del .desktop, luego el último segmento
// de la class contra el sufijo del id o el nombre (AppImages: "appimagekit_…-qBittorrent").
func resolveWindowApp(class string, apps []appInfo) *appInfo {
	if class == "" {
		return nil
	}
	seg := lastSegment(class)
	for _, match := range []func(a appInfo) bool{
		func(a appInfo) bool { return a.WMClass != "" && strings.EqualFold(a.WMClass, class) },
		func(a appInfo) bool { return strings.EqualFold(a.ID, class) },
		func(a appInfo) bool {
			return strings.EqualFold(lastSegment(a.ID), seg) ||
				strings.HasSuffix(strings.ToLower(a.ID), "-"+strings.ToLower(seg)) ||
				strings.EqualFold(a.Name, seg)
		},
	} {
		for i := range apps {
			if match(apps[i]) {
				return &apps[i]
			}
		}
	}
	return nil
}

func windowIcon(class string, app *appInfo) string {
	if app != nil {
		if p := findIconPath(app.Icon); p != "" {
			return p
		}
	}
	for _, name := range []string{class, strings.ToLower(class), strings.ToLower(lastSegment(class))} {
		if p := findIconPath(name); p != "" {
			return p
		}
	}
	return ""
}

func windowEntries(clients []hyprClientFull, apps []appInfo) []windowEntry {
	mapped := []hyprClientFull{}
	for _, c := range clients {
		if c.Mapped && c.Address != "" {
			mapped = append(mapped, c)
		}
	}
	sort.SliceStable(mapped, func(i, j int) bool { return mapped[i].FocusHistoryID < mapped[j].FocusHistoryID })
	out := make([]windowEntry, 0, len(mapped))
	for _, c := range mapped {
		app := resolveWindowApp(c.Class, apps)
		name := c.Class
		if app != nil {
			name = app.Name
		}
		out = append(out, windowEntry{
			Address:  c.Address,
			Class:    c.Class,
			Title:    c.Title,
			AppName:  name,
			IconPath: windowIcon(c.Class, app),
		})
	}
	return out
}

func runWindowList() int {
	loadIconCache()
	defer saveIconCache()
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	raw, err := exec.CommandContext(ctx, "hyprctl", "clients", "-j").Output()
	if err != nil {
		fmt.Println("[]")
		return 1
	}
	var clients []hyprClientFull
	if err := json.Unmarshal(raw, &clients); err != nil {
		fmt.Println("[]")
		return 1
	}
	out, _ := json.Marshal(windowEntries(clients, cachedScanApps()))
	fmt.Println(string(out))
	return 0
}
