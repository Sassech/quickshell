package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// isolatedConfig points configDir() at an empty temp dir, optionally with a preferences.json.
func isolatedConfig(t *testing.T, prefsJSON string) {
	t.Helper()
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	if prefsJSON != "" {
		cfg := filepath.Join(dir, "quickshell", "config")
		if err := os.MkdirAll(cfg, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(cfg, "preferences.json"), []byte(prefsJSON), 0o644); err != nil {
			t.Fatal(err)
		}
	}
}

func findType(items []spotlightItem, typ string) *spotlightItem {
	for i := range items {
		if items[i].Type == typ {
			return &items[i]
		}
	}
	return nil
}

func TestWebSearchOffersTheQueryURLEncoded(t *testing.T) {
	isolatedConfig(t, "")
	items := spotlightSearch("rust & go?", newSpotlightState())
	web := findType(items, "web")
	if web == nil {
		t.Fatalf("no web item in %+v", items)
	}
	want := []string{"xdg-open", "https://www.google.com/search?q=rust+%26+go%3F"}
	if len(web.ExecArgs) != 2 || web.ExecArgs[0] != want[0] || web.ExecArgs[1] != want[1] {
		t.Errorf("execArgs = %q, want %q", web.ExecArgs, want)
	}
	if web.Name != "rust & go?" || web.Detail != "Search the web" {
		t.Errorf("name/detail = %q / %q", web.Name, web.Detail)
	}
	if findType(items, "cmd") == nil {
		t.Errorf("the terminal fallback must still be offered")
	}
}

func TestWebSearchPrefixShowsOnlyTheWebItem(t *testing.T) {
	isolatedConfig(t, "")
	items := spotlightSearch("?firefox", newSpotlightState())
	if len(items) != 1 || items[0].Type != "web" {
		t.Fatalf("items = %+v, want only the web item", items)
	}
	if items[0].ExecArgs[1] != "https://www.google.com/search?q=firefox" {
		t.Errorf("url = %q", items[0].ExecArgs[1])
	}
}

func TestWebSearchBarePrefixOffersNothing(t *testing.T) {
	isolatedConfig(t, "")
	if items := spotlightSearch("?  ", newSpotlightState()); len(items) != 0 {
		t.Errorf("items = %+v, want none", items)
	}
}

func TestWebSearchUsesTheConfiguredEngine(t *testing.T) {
	isolatedConfig(t, `{"websearch":{"url":"https://duckduckgo.com/?q=%s"}}`)
	web := findType(spotlightSearch("hola mundo", newSpotlightState()), "web")
	if web == nil || web.ExecArgs[1] != "https://duckduckgo.com/?q=hola+mundo" {
		t.Fatalf("web = %+v", web)
	}
}

func TestWebSearchSkipsCalculations(t *testing.T) {
	isolatedConfig(t, "")
	items := spotlightSearch("2+2", newSpotlightState())
	if findType(items, "web") != nil {
		t.Errorf("a calculation must not offer a web search: %+v", items)
	}
	if findType(items, "calc") == nil {
		t.Errorf("calc result missing: %+v", items)
	}
}

func TestEmptyQueryOffersNoWebSearch(t *testing.T) {
	isolatedConfig(t, "")
	if web := findType(spotlightSearch("", newSpotlightState()), "web"); web != nil {
		t.Errorf("empty query offered %+v", web)
	}
}

// Saving other preferences (e.g. weather) must not add a websearch key nobody set.
func TestSavePrefsDoesNotAddAnEmptyWebsearchKey(t *testing.T) {
	isolatedConfig(t, `{"wallpaper":{"folder":"~/Imágenes"}}`)
	if err := savePrefs(loadPrefs()); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(prefsPath())
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(data), "websearch") {
		t.Errorf("preferences.json gained a websearch key:\n%s", data)
	}
}

// A configured engine survives a load/save cycle of the other preferences.
func TestSavePrefsKeepsTheConfiguredEngine(t *testing.T) {
	isolatedConfig(t, `{"websearch":{"url":"https://duckduckgo.com/?q=%s"}}`)
	if err := savePrefs(loadPrefs()); err != nil {
		t.Fatal(err)
	}
	if got := webSearchURL("x"); got != "https://duckduckgo.com/?q=x" {
		t.Errorf("url after save = %q", got)
	}
}
