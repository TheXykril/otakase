package internal

import (
	"crypto/md5"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"sort"
	"strconv"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"

	"github.com/thexykril/otakase/internal/icons"
	"github.com/thexykril/otakase/internal/rofitheme"
	"github.com/thexykril/otakase/internal/theme"
)

// The answers every menu can give besides one of its own rows. Callers check
// for them by key, through SelectionMeansQuit and SelectionMeansBack.
var (
	quitSelection = SelectionOption{Key: "-1", Label: "Quit"}
	backSelection = SelectionOption{Key: "-2", Label: "Back"}
)

// cancelSelection is what backing out of a menu means: quitting on the main
// list, which has nothing behind it, and going back everywhere else.
func cancelSelection(home bool) SelectionOption {
	if home {
		return quitSelection
	}
	return backSelection
}

type (

	// optionsReloadedMsg hands the running menu a list rebuilt in the background.
	optionsReloadedMsg struct{ options []SelectionOption }
)

type (
	// SelectionRefreshConfig lets a menu take a newer list while it is open,
	// along with the extras only the main list uses.
	SelectionRefreshConfig struct {
		Updates      <-chan AnimeList                  // lists fetched in the background
		BuildOptions func(AnimeList) []SelectionOption // turns one into menu rows
		// Refreshed closes when the background list refresh has finished. Rofi
		// cannot change a menu it is showing, so it waits a moment for this before
		// opening rather than reopening once the fresh list lands.
		Refreshed <-chan struct{}

		// Categories, when set, draws a tab bar and lets Tab move between them
		// without leaving the list. LoadCategory supplies the entries for one, and
		// is expected to be cheap: the whole list is already in memory, so
		// switching a category is a filter rather than a fetch.
		Categories     []Tab
		ActiveCategory string
		LoadCategory   func(key string) []SelectionOption

		// Actions appear along the bottom and end the menu with that action as the
		// result when their key is pressed.
		Actions []FooterAction

		// Main marks the main list, the first thing otakase shows. Nothing is
		// behind it, so escape quits rather than going back, and in rofi it gets
		// the toolbar that stands in for the terminal's tabs and bottom bar.
		Main bool
		// Toolbar gives a menu that is not the main list rofi's toolbar too,
		// with Esc going back rather than quitting.
		Toolbar bool
		// Prompt names the list in rofi's prompt.
		Prompt string
	}

	// PreviewSelectionRefreshConfig is SelectionRefreshConfig for the poster grid.
	PreviewSelectionRefreshConfig struct {
		Updates      <-chan AnimeList
		BuildOptions func(AnimeList) map[string]RofiSelectPreview // keyed by row key
		Refreshed    <-chan struct{}

		// Main, Prompt, Categories and Actions are as in SelectionRefreshConfig:
		// the poster grid is the main list in rofi when posters are on.
		Main       bool
		Toolbar    bool
		Prompt     string
		Categories []Tab
		Actions    []FooterAction
	}
)

// Menu styles are derived from the active palette rather than fixed, so otakase
// matches the desktop theme on Omarchy. ApplyTheme rebuilds them; the values here
// are the builtin palette so the package is usable before it is called.
var (
	filterLabelStyle    lipgloss.Style
	filterTextStyle     lipgloss.Style
	selectedItemStyle   lipgloss.Style
	regularItemStyle    lipgloss.Style
	noMatchesStyle      lipgloss.Style
	newEpisodeItemStyle lipgloss.Style

	rofiNewEpisodeColor string
	rofiMetaColor       string
	rofiResumeColor     string
	rofiContinueColor   string
)

func init() {
	ApplyTheme(theme.Builtin())
}

// ApplyTheme rebuilds the menu styles from a palette.
func ApplyTheme(palette theme.Palette) {
	color := func(value string) lipgloss.Color { return lipgloss.Color(value) }

	// The cast control panel, so it follows the same palette as the menus.
	castPanelBorderStyle = lipgloss.NewStyle().Foreground(color(palette.Border()))
	castPanelTitleStyle = lipgloss.NewStyle().Foreground(color(palette.Accent)).Bold(true)
	castPanelDimStyle = lipgloss.NewStyle().Foreground(color(palette.Muted))
	castPanelBarStyle = lipgloss.NewStyle().Foreground(color(palette.Accent))
	castPanelSkipStyle = lipgloss.NewStyle().Foreground(color(palette.Magenta))
	castPanelPlayStyle = lipgloss.NewStyle().Foreground(color(palette.Green)).Bold(true)
	castPanelPauseStyle = lipgloss.NewStyle().Foreground(color(palette.Yellow)).Bold(true)

	filterLabelStyle = lipgloss.NewStyle().Foreground(color(palette.Magenta)).Bold(true)
	filterTextStyle = lipgloss.NewStyle().Foreground(color(palette.Green))
	regularItemStyle = lipgloss.NewStyle().Foreground(color(palette.Foreground)).Padding(0, 1)
	noMatchesStyle = lipgloss.NewStyle().Foreground(color(palette.Red)).Italic(true)
	newEpisodeItemStyle = lipgloss.NewStyle().Foreground(color(palette.Green))

	// The highlighted row is the plain row inverted, with a bar down its left edge.
	selectedItemStyle = lipgloss.NewStyle().Bold(true).Padding(0, 1).
		Foreground(color(palette.SelectionForeground())).
		Background(color(palette.SelectionBackground())).
		Border(lipgloss.NormalBorder(), false, false, false, true).
		BorderForeground(color(palette.Accent))

	rofiNewEpisodeColor = palette.Green
	rofiMetaColor = palette.MetaText()
	rofiResumeColor = palette.ResumeText()
	rofiContinueColor = palette.ContinueText()

	applyLayoutTheme(palette)
}

// rowLabel is one row's text, cut to fit width.
//
// The marker goes inside the row rather than before it. Rendered outside, it
// landed to the left of the selection's border, so a highlighted new episode
// read as "[NEW]| Title" with the bar stranded in the middle.
// Cut rather than wrap. A row that wraps is two lines for one entry, which
// breaks both the count of what fits on screen and the alignment of
// everything beside it.
func rowLabel(option SelectionOption, width int) string {
	if option.HasNewEpisodes {
		return newEpisodeItemStyle.Render("[NEW]") + " " + truncate(option.Label, width-11)
	}
	icon := optionIcon(option).String()
	return icon + truncate(option.Label, width-4-len([]rune(icon)))
}

// filterText is what the filter matches a row against. New-episode rows carry
// their marker, so typing "[new" narrows the list to them.
func filterText(option SelectionOption) string {
	if option.HasNewEpisodes {
		return "[NEW]" + option.Label
	}
	return option.Label
}

// SelectionMeansQuit reports whether a menu answer is Quit, by key or label.
func SelectionMeansQuit(option SelectionOption) bool {
	return option.Key == quitSelection.Key || strings.EqualFold(strings.TrimSpace(option.Label), "quit")
}

// SelectionMeansBack reports whether a menu answer is Back, by key or by any of
// the labels menus have used for it.
func SelectionMeansBack(option SelectionOption) bool {
	if option.Key == backSelection.Key || strings.EqualFold(option.Key, "back") {
		return true
	}
	switch strings.ToLower(strings.TrimSpace(option.Label)) {
	case "back", "back to menu", "back to list":
		return true
	}
	return false
}

// NormalizeSelectionKey maps any form of Quit or Back onto the one option
// callers compare against.
func NormalizeSelectionKey(option SelectionOption) SelectionOption {
	switch {
	case SelectionMeansQuit(option):
		return quitSelection
	case SelectionMeansBack(option):
		return backSelection
	}
	return option
}

// findSelectionIndex finds where the previously highlighted entry went after a
// list changed: by key, then by label, and failing both the old position,
// pulled back inside the list. It is -1 only for an empty list.
func findSelectionIndex(options []SelectionOption, previousKey, previousLabel string, fallbackIndex int) int {
	sameEntry := []func(SelectionOption) bool{
		func(o SelectionOption) bool { return previousKey != "" && o.Key == previousKey },
		func(o SelectionOption) bool { return previousLabel != "" && o.Label == previousLabel },
	}
	for _, same := range sameEntry {
		if i := slices.IndexFunc(options, same); i >= 0 {
			return i
		}
	}
	return min(max(fallbackIndex, 0), len(options)-1)
}

func previewOptionsToSortedSelection(previews map[string]RofiSelectPreview) []SelectionOption {
	type ranked struct {
		option SelectionOption
		rank   int
	}

	entries := make([]ranked, 0, len(previews))
	for key, preview := range previews {
		entries = append(entries, ranked{
			option: SelectionOption{
				Label:          preview.Title,
				Title:          preview.Title,
				Key:            key,
				Thumbnail:      preview.CoverImage,
				HasNewEpisodes: preview.HasNewEpisodes,
			},
			rank: preview.Rank,
		})
	}

	// Honour the order the list was built in -- most recently watched first --
	// rather than re-sorting alphabetically, which buried whatever you were part
	// way through and disagreed with the text menu.
	sort.SliceStable(entries, func(i, j int) bool {
		if entries[i].rank != entries[j].rank {
			return entries[i].rank < entries[j].rank
		}
		return entries[i].option.Label < entries[j].option.Label
	})

	sorted := make([]SelectionOption, len(entries))
	for i, entry := range entries {
		sorted[i] = entry.option
	}
	return sorted
}

// rofiRefreshWait is how long a rofi menu holds back for the background list
// refresh. The menus open from the cached list, and rofi cannot change a menu
// already on screen: reloading it meant killing rofi and starting it again,
// which flashed the menu away and back at launch and dropped whatever had been
// typed. Waiting this long catches the usual refresh; one that lands later is
// shown the next time a menu opens.
var rofiRefreshWait = 1500 * time.Millisecond

// awaitRofiListRefresh waits briefly for the background refresh and returns the
// newest list it published, if any arrived since the menu was last built.
func awaitRofiListRefresh(updates <-chan AnimeList, refreshed <-chan struct{}) (AnimeList, bool) {
	if refreshed != nil {
		select {
		case <-refreshed:
		case <-time.After(rofiRefreshWait):
			Log("Anime list refresh still running; opening the menu with the cached list")
		}
	}
	var latest AnimeList
	got := false
	for {
		select {
		case list, ok := <-updates:
			if !ok {
				return latest, got
			}
			latest, got = list, true
		default:
			return latest, got
		}
	}
}

// preDownloadImages fetches up to count covers ahead of the grid, so fewer of
// them are still downloading when rofi is about to draw.
func preDownloadImages(previews map[string]RofiSelectPreview, count int) {
	for _, preview := range previews {
		if count <= 0 {
			return
		}
		count--
		_, _ = downloadToCache(preview.CoverImage)
	}
}

// parsePreviewSelectionIndex resolves rofi's chosen row index against the table
// written alongside the menu.
//
// Anything that is not a usable index -- no output because the menu was
// dismissed, or a row outside the table -- means "go back" rather than an error:
// closing the picker is a normal thing to do, and it must not end the session.
func parsePreviewSelectionIndex(rawSelection string, rows []SelectionOption) (SelectionOption, error) {
	index, err := strconv.Atoi(strings.TrimSpace(rawSelection))
	if err != nil || index < 0 || index >= len(rows) {
		return backSelection, nil
	}
	return rows[index], nil
}

// coverCachePath is where a cover lives once fetched. It is separated from the
// fetching so a caller can ask whether a poster is already on disk without
// reaching for the network -- which the drawing path must never do.
func coverCachePath(imageURL string) (string, error) {
	if strings.TrimSpace(imageURL) == "" {
		return "", fmt.Errorf("image URL is empty")
	}
	cacheDir := os.ExpandEnv("${HOME}/.cache/" + AppName + "/images")
	return filepath.Join(cacheDir, fmt.Sprintf("%x.jpg", md5.Sum([]byte(imageURL)))), nil
}

// downloadToCache returns the local path of a cover, fetching it first if it
// is not on disk yet.
func downloadToCache(coverURL string) (string, error) {
	path, err := coverCachePath(coverURL)
	if err != nil {
		return "", err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return "", fmt.Errorf("create cover cache: %w", err)
	}
	// An empty file is what a failed download leaves behind; fetch it again.
	info, statErr := os.Stat(path)
	switch {
	case statErr != nil:
	case info.Size() > 0:
		return path, nil
	default:
		_ = os.Remove(path)
	}
	if err := fetchCover(coverURL, path); err != nil {
		return "", err
	}
	return path, nil
}

// fetchCover downloads a cover to path. On failure the partial file is
// removed, so it is never mistaken for a cached cover.
func fetchCover(coverURL, path string) error {
	response, err := sharedHTTPClient.Get(coverURL)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("download cover: HTTP %d", response.StatusCode)
	}

	file, err := os.Create(path)
	if err != nil {
		return err
	}
	_, err = io.Copy(file, response.Body)
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		_ = os.Remove(path)
	}
	return err
}

// ErrCastNonInteractive is what a menu returns rather than draw itself in a
// window whose viewer is not at the keyboard.
//
// It exists as a last resort. Every prompt reachable from a spawned cast takes a
// declared default before it gets here, but that list was built by reading call
// sites, and reading call sites is how a function with no callers came to be
// listed as a live consent prompt. A prompt added later on any path should
// decline and say so, not block a season on a window nobody is watching.
var ErrCastNonInteractive = errors.New("selection: interactive menu unavailable in a spawned cast window")

// castWindowNonInteractive reports whether this process is a cast window opened
// for a viewer elsewhere, where a menu would have no one to answer it.
func castWindowNonInteractive() bool {
	config := GetGlobalConfig()
	return config != nil && config.CastNonInteractive
}

// forwardRefreshes passes each list the background refresh publishes to the
// open menu, until stop closes or the updates end. A list that builds the same
// rows as the last one is dropped rather than redrawn.
func forwardRefreshes(program *tea.Program, refresh *SelectionRefreshConfig, last []SelectionOption, stop <-chan struct{}) {
	if refresh == nil || refresh.Updates == nil {
		return
	}
	for {
		select {
		case <-stop:
			return
		case list, ok := <-refresh.Updates:
			if !ok {
				return
			}
			rebuilt := refresh.BuildOptions(list)
			if reflect.DeepEqual(last, rebuilt) {
				continue
			}
			last = rebuilt
			program.Send(optionsReloadedMsg{options: rebuilt})
		}
	}
}

// rofiVersionThemeArgs puts the running version at the right end of the
// search bar, in the theme's dimmed colour. Naming the input bar's children
// replaces the theme's list, so the app icon the theme puts in front of the
// entry is named here again, when it was written beside the themes.
func rofiVersionThemeArgs() []string {
	version := strings.NewReplacer(`"`, "", `\`, "").Replace(DisplayVersion())
	children := "entry, textbox-version"
	icon := filepath.Join(GetStoragePath(), rofitheme.IconFile)
	if info, err := os.Stat(icon); err == nil && !info.IsDir() && !strings.ContainsAny(icon, `"\`) {
		children = "icon-app, " + children
	}
	return []string{"-theme-str", fmt.Sprintf(
		`inputbar { children: [ %s ]; } `+
			`textbox-version { expand: false; content: "%s"; background-color: transparent; text-color: @muted; vertical-align: 0.5; markup: false; }`,
		children, version)}
}

// optionIcon is the icon a row is drawn with: its own, or the one every menu's
// Back, Quit and Add new rows share.
func optionIcon(opt SelectionOption) icons.Icon {
	if opt.Icon != 0 {
		return opt.Icon
	}
	switch opt.Key {
	case "-2":
		return icons.Back
	case "-1":
		return icons.Quit
	case "add_new":
		return icons.Add
	}
	return 0
}

// withoutAddNewSentinel removes the "add new" entry from a list of options.
//
// applyFilter appends it from the addNewOption flag, so any list that still
// carries it produces two. Stripping it here rather than at the one original
// call site covers every later replacement as well: a background refresh and a
// category switch both rebuild the options from a source that includes it, and
// both showed the entry twice before this.
func withoutAddNewSentinel(options []SelectionOption) []SelectionOption {
	cleaned := make([]SelectionOption, 0, len(options))
	for _, option := range options {
		if option.Key == "add_new" {
			continue
		}
		cleaned = append(cleaned, option)
	}
	return cleaned
}
