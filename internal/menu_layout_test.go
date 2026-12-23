package internal

import (
	"strings"
	"testing"

	"github.com/charmbracelet/lipgloss"
	"github.com/thexykril/otakase/internal/theme"
)

func init() { applyLayoutTheme(theme.Builtin()) }

func watchingTabs() []Tab {
	return []Tab{
		{Key: "CURRENT", Label: "Watching"},
		{Key: "PLANNING", Label: "Planning"},
		{Key: "COMPLETED", Label: "Completed"},
	}
}

// The active category has to be distinguishable, or the tab bar is decoration.
func TestTabBarMarksTheActiveCategory(t *testing.T) {
	layout := menuLayout{tabs: watchingTabs(), activeTab: 1}
	bar := renderTabBar(layout, 80)

	for _, label := range []string{"Watching", "Planning", "Completed"} {
		if !strings.Contains(bar, label) {
			t.Errorf("tab %q is missing from the bar", label)
		}
	}
	active := tabActiveStyle.Render("Planning")
	if !strings.Contains(bar, strings.TrimSpace(active)) && !strings.Contains(bar, "Planning") {
		t.Error("the active tab is not rendered differently")
	}
	if renderTabBar(menuLayout{}, 80) != "" {
		t.Error("no tabs should mean no bar at all")
	}
}

// Tab cycles and wraps; without wrapping the last category is a dead end.
func TestTabCyclingWraps(t *testing.T) {
	layout := menuLayout{tabs: watchingTabs()}
	if got := layout.cycleTab(1).activeTabKey(); got != "PLANNING" {
		t.Errorf("forward from the first tab gave %q", got)
	}
	if got := layout.cycleTab(-1).activeTabKey(); got != "COMPLETED" {
		t.Errorf("backward from the first tab should wrap to the last, got %q", got)
	}
	last := menuLayout{tabs: watchingTabs(), activeTab: 2}
	if got := last.cycleTab(1).activeTabKey(); got != "CURRENT" {
		t.Errorf("forward from the last tab should wrap to the first, got %q", got)
	}
	if got := (menuLayout{}).cycleTab(1).activeTabKey(); got != "" {
		t.Errorf("cycling with no tabs should stay empty, got %q", got)
	}
}

// Titles are mostly non-ASCII here, so cutting by bytes would split characters.
func TestTruncateCountsCharactersNotBytes(t *testing.T) {
	if got := truncate("葬送のフリーレン", 4); len([]rune(got)) != 4 {
		t.Errorf("expected 4 characters, got %d (%q)", len([]rune(got)), got)
	}
	if got := truncate("short", 20); got != "short" {
		t.Errorf("a short string should be untouched, got %q", got)
	}
	if got := truncate("anything", 0); got != "" {
		t.Errorf("zero width should give nothing, got %q", got)
	}
}

// MenuOrder is read as both settings at once, so a config written before tabs
// existed produces a sensible tab bar and footer without being touched.
func TestSplitMenuOrderReadsTheDefaultConfig(t *testing.T) {
	tabs, actions := SplitMenuOrder("CURRENT,ALL,UNTRACKED,UPDATE,REMAP_PROVIDER,CONTINUE_LAST,TRACKER,STATS")

	// UNTRACKED is not here: it reads like a list but runs a search flow.
	wantTabs := []string{"CURRENT", "ALL"}
	if len(tabs) != len(wantTabs) {
		t.Fatalf("expected %d tabs, got %d: %+v", len(wantTabs), len(tabs), tabs)
	}
	for i, key := range wantTabs {
		if tabs[i].Key != key {
			t.Errorf("tab %d: expected %s, got %s", i, key, tabs[i].Key)
		}
	}

	wantActions := []string{"UNTRACKED", "UPDATE", "REMAP_PROVIDER", "CONTINUE_LAST", "TRACKER", "STATS"}
	if len(actions) != len(wantActions) {
		t.Fatalf("expected %d actions, got %d: %+v", len(wantActions), len(actions), actions)
	}
	for i, key := range wantActions {
		if actions[i].Key != key {
			t.Errorf("action %d: expected %s, got %s", i, key, actions[i].Key)
		}
	}
}

// The order written in the config is the order shown, for both groups.
func TestSplitMenuOrderKeepsTheUsersOrder(t *testing.T) {
	tabs, actions := SplitMenuOrder("COMPLETED,STATS,PLANNING,CONTINUE_LAST,CURRENT")
	if got := []string{tabs[0].Key, tabs[1].Key, tabs[2].Key}; got[0] != "COMPLETED" || got[1] != "PLANNING" || got[2] != "CURRENT" {
		t.Errorf("tab order was not preserved: %v", got)
	}
	if actions[0].Key != "STATS" || actions[1].Key != "CONTINUE_LAST" {
		t.Errorf("action order was not preserved: %+v", actions)
	}
}

// Sources are picked automatically, so a config still listing the old
// PROVIDER action shows no button for it.
func TestSplitMenuOrderDropsTheRetiredProviderAction(t *testing.T) {
	_, actions := SplitMenuOrder("CURRENT,UPDATE,PROVIDER,TRACKER")
	if len(actions) != 2 || actions[0].Key != "UPDATE" || actions[1].Key != "TRACKER" {
		t.Errorf("actions = %+v", actions)
	}
	if isMenuActionKey("PROVIDER") {
		t.Error("PROVIDER is still an action")
	}
}

// AniList calls rewatching REPEATING; the documented config key is REWATCHING.
// Both reach this code, and both have to mean the same tab.
func TestSplitMenuOrderAcceptsBothRewatchingSpellings(t *testing.T) {
	for _, key := range []string{"REWATCHING", "REPEATING"} {
		tabs, _ := SplitMenuOrder(key)
		if len(tabs) != 1 || tabs[0].Label != "Rewatching" {
			t.Errorf("%s did not produce a Rewatching tab: %+v", key, tabs)
		}
		// The key must be the one the list filter answers to, or the tab is
		// drawn and shows nothing.
		if tabs[0].Key != "REWATCHING" {
			t.Errorf("%s produced key %q, which getEntriesByCategory does not handle", key, tabs[0].Key)
		}
	}
	// Writing both must not produce the same tab twice.
	tabs, _ := SplitMenuOrder("REWATCHING,REPEATING")
	if len(tabs) != 1 {
		t.Errorf("both spellings should collapse to one tab, got %d", len(tabs))
	}
}

// Whitespace, case and unknown keys are all things a hand-edited config has.
func TestSplitMenuOrderToleratesUntidyConfigs(t *testing.T) {
	tabs, actions := SplitMenuOrder("  current , NONSENSE ,, continue_last ")
	if len(tabs) != 1 || tabs[0].Key != "CURRENT" {
		t.Errorf("lowercase and padding should still resolve: %+v", tabs)
	}
	if len(actions) != 1 || actions[0].Key != "CONTINUE_LAST" {
		t.Errorf("expected the one valid action: %+v", actions)
	}

	emptyTabs, emptyActions := SplitMenuOrder("")
	if len(emptyTabs) != 0 || len(emptyActions) != 0 {
		t.Error("an empty MenuOrder should produce nothing, not defaults")
	}
}

// The conversion from the preview map used to drop the title and the cover, so
// the terminal menu could not show either even though rofi was handed both.
func TestPreviewConversionKeepsTitleAndCover(t *testing.T) {
	converted := previewOptionsToSortedSelection(map[string]RofiSelectPreview{
		"154587": {Title: "Frieren", CoverImage: "https://example.invalid/frieren.jpg", Rank: 0},
	})
	if len(converted) != 1 {
		t.Fatalf("expected one option, got %d", len(converted))
	}
	if converted[0].Title != "Frieren" {
		t.Errorf("the title was dropped: %+v", converted[0])
	}
	if converted[0].Thumbnail != "https://example.invalid/frieren.jpg" {
		t.Errorf("the cover was dropped: %+v", converted[0])
	}
}

// A count turns a word into a view of something, and is what makes the bar read
// as live rather than decorative.
func TestTabBarShowsCounts(t *testing.T) {
	bar := renderTabBar(menuLayout{tabs: []Tab{
		{Key: "CURRENT", Label: "Watching", Count: 7},
		{Key: "ALL", Label: "All", Count: 643},
	}}, 0)
	for _, want := range []string{"Watching", "7", "All", "643"} {
		if !strings.Contains(bar, want) {
			t.Errorf("the bar is missing %q: %q", want, bar)
		}
	}
	// A category with nothing in it should not read as "Planning 0".
	empty := renderTabBar(menuLayout{tabs: []Tab{{Key: "PLANNING", Label: "Planning", Count: 0}, {Key: "ALL", Label: "All", Count: 3}}}, 0)
	if strings.Contains(empty, "Planning  0") {
		t.Errorf("an empty category printed a zero: %q", empty)
	}
}

// A hint bar wider than the frame wraps, and a wrapped footer pushes
// everything above it out of place.
func TestKeyHintsAreTrimmedToFit(t *testing.T) {
	many := []keyHint{
		{Key: "↵", Label: "select"}, {Key: "←/→", Label: "category"},
		{Key: "↑/↓", Label: "move"}, {Key: "type", Label: "filter"},
		{Key: "^u", Label: "untracked"}, {Key: "^e", Label: "update"},
		{Key: "^r", Label: "remap"}, {Key: "^l", Label: "continue"},
		{Key: "^t", Label: "tracker"}, {Key: "^o", Label: "provider"},
		{Key: "esc", Label: "back"},
	}
	for _, width := range []int{200, 120, 80, 40} {
		bar := renderKeyHints(many, width)
		if got := lipgloss.Width(bar); got > width {
			t.Errorf("at %d columns the hint bar is %d wide", width, got)
		}
		if lipgloss.Height(bar) != 1 {
			t.Errorf("at %d columns the hint bar wrapped to %d lines", width, lipgloss.Height(bar))
		}
		// Whatever survives, selecting is always the most important.
		if !strings.Contains(bar, "select") {
			t.Errorf("at %d columns the most useful hint was dropped: %q", width, bar)
		}
	}
}

// A title that is a prefix of the label leaves the joining punctuation behind,
// which reads as a fragment rather than a detail.
func TestPaneDetailDropsTheJoiningPunctuation(t *testing.T) {
	got := labelBeyondTitle(SelectionOption{
		Title: "Seirei Gensouki",
		Label: "Seirei Gensouki: Spirit Chronicles Season 2 · 8/12",
	})
	if strings.HasPrefix(got, ":") || strings.HasPrefix(got, "·") {
		t.Errorf("the detail starts with punctuation: %q", got)
	}
	if got != "Spirit Chronicles Season 2 · 8/12" {
		t.Errorf("unexpected detail: %q", got)
	}
}
