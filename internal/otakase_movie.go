package internal

import (
	"fmt"
	"math"
	"strconv"
	"strings"

	"github.com/thexykril/otakase/internal/theme"
)

// "Otakase: The Movie" is a short film about the viewer: their numbers
// counted up, a conversation about them in the manner of a long game's
// ending, a wall of their favourite shows, the crew, and the red seal anime
// end cards close on. It is found by searching for "otakase" when adding a
// show, and plays on its own when the viewer passes an episode milestone
// (milestones.go).
//
// There is no video file. mpv draws the background and lays the covers over
// it with lavfi, the rest of the picture is an ASS subtitle written for the
// occasion (otakase_movie_script.go, saying what otakase_movie_story.go
// writes), and the music is synthesised (otakase_movie_music.go), so nothing
// ships with the binary and the text always fits whatever window it lands in.

const (

	// The subtitle is laid out on a 1080p canvas; mpv scales it to the window.
	movieWidth  = 1920
	movieHeight = 1080
	// movieBars is the height of each letterbox bar.
	movieBars = 120

	// movieWallSeconds is how long the favourites wall holds.
	movieWallSeconds = 8
	// movieEndCardSeconds is the closing card after the roll has gone.
	movieEndCardSeconds = 8

	// The wall's covers, in canvas pixels.
	movieCoverWidth  = 250
	movieCoverHeight = 354
	movieCoverGap    = 44
	movieCoverTop    = 300
)

// otakaseLogoGlyphs are the letters of the logo, six rows each.
var otakaseLogoGlyphs = map[rune][6]string{
	'O': {" ██████╗ ", "██╔═══██╗", "██║   ██║", "██║   ██║", "╚██████╔╝", " ╚═════╝ "},
	'T': {"████████╗", "╚══██╔══╝", "   ██║   ", "   ██║   ", "   ██║   ", "   ╚═╝   "},
	'A': {" █████╗ ", "██╔══██╗", "███████║", "██╔══██║", "██║  ██║", "╚═╝  ╚═╝"},
	'K': {"██╗  ██╗", "██║ ██╔╝", "█████╔╝ ", "██╔═██╗ ", "██║  ██╗", "╚═╝  ╚═╝"},
	'S': {"███████╗", "██╔════╝", "███████╗", "╚════██║", "███████║", "╚══════╝"},
	'E': {"███████╗", "██╔════╝", "█████╗  ", "██╔══╝  ", "███████╗", "╚══════╝"},
}

// otakaseLogo is the word OTAKASE in block letters, one string per row.
func otakaseLogo() []string {
	rows := make([]string, 6)
	for _, letter := range "OTAKASE" {
		glyph := otakaseLogoGlyphs[letter]
		for i := range rows {
			rows[i] += glyph[i]
		}
	}
	return rows
}

// assColor writes "#rrggbb" the way ASS wants it: &HBBGGRR&.
func assColor(hex string) string {
	hex = strings.TrimPrefix(hex, "#")
	if len(hex) != 6 {
		return "&HFFFFFF&"
	}
	return "&H" + strings.ToUpper(hex[4:6]+hex[2:4]+hex[0:2]) + "&"
}

// assText escapes text for an ASS event: braces open override blocks, a
// backslash starts a tag, and runs of spaces must stay hard to keep the logo's
// columns where they belong.
func assText(text string) string {
	text = strings.NewReplacer(`\`, `\\`, "{", "(", "}", ")").Replace(text)
	return strings.ReplaceAll(text, " ", `\h`)
}

// assTime writes seconds as ASS's h:mm:ss.cc.
func assTime(seconds float64) string {
	centis := int(math.Round(seconds * 100))
	return fmt.Sprintf("%d:%02d:%02d.%02d", centis/360000, centis/6000%60, centis/100%60, centis%100)
}

// ellipsize shortens text to at most n runes, ending in an ellipsis.
func ellipsize(text string, n int) string {
	runes := []rune(text)
	if len(runes) <= n {
		return text
	}
	return strings.TrimSpace(string(runes[:n-1])) + "…"
}

// movieCoverX is the left edge of cover i of n on the wall.
func movieCoverX(i, n int) int {
	width := n*movieCoverWidth + (n-1)*movieCoverGap
	return (movieWidth-width)/2 + i*(movieCoverWidth+movieCoverGap)
}

// moviePicture is one image the film shows, placed and timed by the script:
// the box it fills on the canvas and when it fades in and out.
type moviePicture struct {
	X, Y, Width, Height int
	In, Out             float64
}

// movieFilterGraph is the lavfi graph the picture is built on: background in
// on the first video label, one image per later label, the finished frame
// out on output. The background gets a faint grain and a vignette; each
// image is cut to its box and fades in and out on its own beat.
func movieFilterGraph(background string, images []string, output string, pictures []moviePicture) string {
	var graph strings.Builder
	fmt.Fprintf(&graph, "%snoise=alls=7:allf=t,vignette=PI/4[base0]", background)
	images = images[:min(len(images), len(pictures))]
	for i, image := range images {
		picture := pictures[i]
		fmt.Fprintf(&graph, ";%sscale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d,format=yuva420p,loop=loop=-1:size=1,setpts=N/30/TB,trim=duration=%.2f,fade=t=in:st=%.2f:d=0.4:alpha=1,fade=t=out:st=%.2f:d=0.6:alpha=1[image%d]",
			image, picture.Width, picture.Height, picture.Width, picture.Height, picture.Out+0.5, picture.In, picture.Out-0.6, i)
		next := fmt.Sprintf("[base%d]", i+1)
		if i == len(images)-1 {
			next = output
		}
		fmt.Fprintf(&graph, ";[base%d][image%d]overlay=x=%d:y=%d:eof_action=pass:enable='between(t,%.2f,%.2f)'%s",
			i, i, picture.X, picture.Y, picture.In, picture.Out, next)
	}
	if len(images) == 0 {
		fmt.Fprintf(&graph, ";[base0]null%s", output)
	}
	return graph.String()
}

// movieBackground is the lavfi source mpv plays under everything: the
// palette's background colour, for seconds.
func movieBackground(palette theme.Palette, seconds float64) string {
	return fmt.Sprintf("av://lavfi:color=c=0x%s:s=%dx%d:r=30:d=%.1f",
		strings.TrimPrefix(palette.Background, "#"), movieWidth, movieHeight, seconds+0.5)
}

// mixColor is "#rrggbb" a part of the way from a to b.
func mixColor(a, b string, part float64) string {
	ar, ag, ab := hexRGB(a)
	br, bg, bb := hexRGB(b)
	mix := func(x, y int) int { return int(math.Round(float64(x) + (float64(y)-float64(x))*part)) }
	return fmt.Sprintf("#%02x%02x%02x", mix(ar, br), mix(ag, bg), mix(ab, bb))
}

// hexRGB splits "#rrggbb" into its channels, white when it is not one.
func hexRGB(hex string) (int, int, int) {
	hex = strings.TrimPrefix(hex, "#")
	value, err := strconv.ParseUint(hex, 16, 32)
	if err != nil || len(hex) != 6 {
		return 255, 255, 255
	}
	return int(value >> 16 & 0xff), int(value >> 8 & 0xff), int(value & 0xff)
}
