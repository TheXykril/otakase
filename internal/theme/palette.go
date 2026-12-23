// Package theme holds the colours the film is drawn with, in the app's own
// palette.
package theme

// Source says where a palette came from.
type Source string

const (
	// SourceBuiltin is otakase's own palette, used off Omarchy or when disabled.
	SourceBuiltin Source = "builtin"
)

// Palette is the resolved set of colours the UI draws with. Every field is a
// "#rrggbb" string so it can be handed to ffmpeg and ASS alike.
type Palette struct {
	Name   string
	Source Source
	// Dark reports whether the palette is a dark theme.
	Dark bool

	Background        string
	DarkBackground    string
	LighterBackground string
	Foreground        string
	DarkForeground    string
	BrightForeground  string

	Accent    string
	Selection string
	Muted     string

	Red     string
	Green   string
	Yellow  string
	Blue    string
	Magenta string
	Cyan    string
}

// Builtin is otakase's own palette, Shu: warm near-black, cream text and a
// vermilion accent. It is the fallback whenever no desktop theme is found.
func Builtin() Palette {
	return Palette{
		Name:   "otakase",
		Source: SourceBuiltin,
		Dark:   true,

		Background:        "#0e0d0c",
		DarkBackground:    "#080707",
		LighterBackground: "#2a2724",
		Foreground:        "#ece4d6",
		DarkForeground:    "#8a8276",
		BrightForeground:  "#fff8ec",

		Accent:    "#d2492f",
		Selection: "#a83a22",
		Muted:     "#8a8276",

		Red:     "#e0604a",
		Green:   "#9bb67a",
		Yellow:  "#e3b45a",
		Blue:    "#7fa2c4",
		Magenta: "#c47e9c",
		Cyan:    "#72b5a9",
	}
}
