package main

import (
	"net/url"
	"strings"
)

// Web search in spotlight: every non-calc query also offers "Search the web";
// a leading "?" forces web-only results. The engine is a URL template with %s
// for the query, set in preferences.json as {"websearch": {"url": "..."}}.

const (
	webSearchPrefix     = "?"
	defaultWebSearchURL = "https://www.google.com/search?q=%s"
)

// webSearchQuery reports whether the query asks for web-only results and returns the search terms.
func webSearchQuery(query string) (terms string, forced bool) {
	trimmed := strings.TrimSpace(query)
	if strings.HasPrefix(trimmed, webSearchPrefix) {
		return strings.TrimSpace(strings.TrimPrefix(trimmed, webSearchPrefix)), true
	}
	return trimmed, false
}

func webSearchURL(terms string) string {
	tmpl := ""
	if ws := loadPrefs().Websearch; ws != nil {
		tmpl = ws.URL
	}
	if !strings.Contains(tmpl, "%s") {
		tmpl = defaultWebSearchURL
	}
	return strings.Replace(tmpl, "%s", url.QueryEscape(terms), 1)
}

// appendWebSearch: "Search the web" for the terms (none for empty terms or a calculation).
func appendWebSearch(terms string, results *[]spotlightItem) {
	if terms == "" || calcRe.MatchString(terms) {
		return
	}
	*results = append(*results, spotlightItem{
		Type:     "web",
		Name:     terms,
		Detail:   "Search the web",
		ExecArgs: []string{"xdg-open", webSearchURL(terms)},
		Icon:     "󰖟",
		IconPath: "",
	})
}
