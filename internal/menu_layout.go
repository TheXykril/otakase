package internal

import (
	"strings"

	"github.com/charmbracelet/lipgloss"
)

// FooterAction is one entry in the bar along the bottom: the things you do to
// the list rather than a list you look at.
type FooterAction struct {
	Key   string
	Label string
	Hint  string
}

var (
	footerTextStyle lipgloss.Style
	paneTitleStyle  lipgloss.Style

	crumbAppStyle  lipgloss.Style
	crumbSepStyle  lipgloss.Style
	crumbViewStyle lipgloss.Style
	ruleStyle      lipgloss.Style
)

// appMark is the app icon's 任, set in front of the name as a text logo: it
// draws in every terminal, where a picture would need image support.
const appMark = "任"

// renderBreadcrumb draws "任 Otakase › Watching".
func renderBreadcrumb(section string) string {
	crumb := crumbAppStyle.Render(appMark + " " + DisplayName)
	if section != "" {
		crumb += crumbSepStyle.Render(" › ") + crumbViewStyle.Render(section)
	}
	return crumb
}

// renderRule draws the line under the header, the width of the content.
func renderRule(width int) string {
	if width <= 0 {
		return ""
	}
	return ruleStyle.Render(strings.Repeat("─", width))
}

// menuActions are the entries that do something rather than show a list. The
// hint is the key that triggers them from the footer.
// Actions are bound to ctrl combinations rather than plain letters because a
// plain letter types into the filter -- binding "u" to update would mean no
// title containing a u could ever be searched for.
//
// ctrl+c, ctrl+n and ctrl+p are left alone: they already quit and move.
var menuActions = map[string]FooterAction{
	"UNTRACKED":      {Key: "UNTRACKED", Label: "untracked", Hint: "ctrl+u"},
	"CONTINUE_LAST":  {Key: "CONTINUE_LAST", Label: "continue", Hint: "ctrl+l"},
	"SURPRISE":       {Key: "SURPRISE", Label: "surprise", Hint: "ctrl+g"},
	"UPDATE":         {Key: "UPDATE", Label: "update", Hint: "ctrl+e"},
	"REMAP_PROVIDER": {Key: "REMAP_PROVIDER", Label: "remap", Hint: "ctrl+r"},
	"TRACKER":        {Key: "TRACKER", Label: "tracker", Hint: "ctrl+t"},
	// The label here is a placeholder: CAST reports whether it is on, so its
	// text is replaced with the live state by applyDynamicActionLabels before
	// either menu renders it.
	"CAST": {Key: "CAST", Label: "cast", Hint: "ctrl+k"},
	// ctrl+s is free here, and it reaches the menu as a key rather than
	// freezing the terminal: raw mode switches off XON/XOFF flow control.
	"STATS": {Key: "STATS", Label: "stats", Hint: "ctrl+s"},
	// Offered only with ExperimentalMovies on. ctrl+x is bound to nothing in
	// rofi's defaults, so the toolbar can take it without freeing it first.
	"MOVIES": {Key: "MOVIES", Label: "movies (exp.)", Hint: "ctrl+x"},
	// News, the Discord link and reports. Offered whenever DiscordBotURL is
	// set; ctrl+y is bound to nothing in rofi's defaults.
	"COMMUNITY": {Key: "COMMUNITY", Label: "community", Hint: "ctrl+y"},
}

// isMenuActionKey reports whether a selection key names an action rather than
// an entry in a list. It is the single answer to "did the user ask for a thing
// to happen", used by the menu to trigger one and by the caller to dispatch it.
func isMenuActionKey(key string) bool {
	_, ok := menuActions[strings.ToUpper(strings.TrimSpace(key))]
	return ok
}
