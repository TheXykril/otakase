package internal

import "github.com/thexykril/otakase/internal/icons"

// The rows the menus are built from.

// SelectionOption is one row of a menu: what is shown and the key it answers
// with.
type SelectionOption struct {
	Title string
	Label string
	// Icon is drawn before the label when icons are on (see internal/icons).
	// It is not part of the label, so matching, filtering and sorting by
	// label are the same with icons on or off.
	Icon icons.Icon
	// Key is what the caller gets back. The menus answer "-1" for quit and
	// "-2" for back.
	Key       string
	Thumbnail string
	// ExtraData is whatever the source of the row wants back with it, such
	// as a provider's search hit.
	ExtraData      any
	HasNewEpisodes bool
	// Details, when set, is what the terminal's detail pane shows under the
	// title instead of what it would make of the label.
	Details []string
}
