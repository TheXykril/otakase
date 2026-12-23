package internal

import (
	"github.com/charmbracelet/lipgloss"
)

// Panel styles, set by ApplyTheme so the panel follows the same palette as the
// menus rather than inventing its own colours.
var (
	castPanelBorderStyle = lipgloss.NewStyle()
	castPanelTitleStyle  = lipgloss.NewStyle().Bold(true)
	castPanelDimStyle    = lipgloss.NewStyle()
	castPanelBarStyle    = lipgloss.NewStyle()
	castPanelSkipStyle   = lipgloss.NewStyle()
	castPanelPlayStyle   = lipgloss.NewStyle()
	castPanelPauseStyle  = lipgloss.NewStyle()
)
