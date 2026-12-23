package cast

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

// Several providers serve one HLS stream carrying every dub the host has --
// Hindi, Tamil, English, Japanese and more -- with Japanese marked default.
// ffmpeg, left to itself, casts the default, so a viewer who asked for the dub
// heard Japanese under burned English subtitles. The stream says which track
// is which, so the cast reads that and asks for the one it wants.

// AudioTrack is one audio stream of the source, as ffprobe numbers it.
type AudioTrack struct {
	Index    int
	Language string // normalised: "en", "ja", or the code as given
	Default  bool
}

// VideoTrack is one video stream of the source; an HLS master carries one per
// variant.
type VideoTrack struct {
	Index         int
	Width, Height int
}

// SubtitleTrack is one subtitle stream inside the source, as a release from
// a torrent carries them: in the file, rather than at a URL of their own.
type SubtitleTrack struct {
	Index    int
	Codec    string // ffprobe's codec_name: "ass", "subrip", "hdmv_pgs_subtitle"...
	Language string // normalised, as for AudioTrack
	Title    string
	Default  bool
	Forced   bool
}

// StreamInfo is what one ffprobe of the source reports.
type StreamInfo struct {
	Duration  float64
	Audio     []AudioTrack
	Video     []VideoTrack
	Subtitles []SubtitleTrack
	// Fonts are the indexes of font attachments. Fansub releases carry the
	// fonts their ASS styles name; without them libass falls back to whatever
	// the system has, and signs and typesetting come out in the wrong face.
	Fonts []int
}

// NormaliseLanguage folds the codes hosts use for the two languages that
// matter here onto one spelling each.
func NormaliseLanguage(code string) string {
	code = strings.ToLower(strings.TrimSpace(code))
	switch code {
	case "en", "eng", "english":
		return "en"
	case "ja", "jp", "jpn", "japanese":
		return "ja"
	}
	return code
}

// ProbeStreamArgs assembles the ffprobe command that reads a stream's length
// and tracks in one pass.
func ProbeStreamArgs(streamURL, referrer string, headers map[string]string) []string {
	args := []string{"-hide_banner", "-v", "error"}

	// The same two allowances the remux needs: providers disguise HLS segments
	// as images, and ffprobe rejects unrecognised extensions exactly as ffmpeg
	// does. Without these a probe fails on the streams most in need of it.
	args = append(args, InputArgs(streamURL)...)

	// Per-input option, so it has to precede -i, the same as in BuildRemuxArgs.
	args = append(args, inputHeaderArgs(referrer, headers)...)

	args = append(args,
		"-show_entries", "format=duration:stream=index,codec_type,codec_name,width,height:stream_disposition=default,forced:stream_tags=language,title,mimetype,filename",
		"-of", "json",
	)
	return append(args, "-i", streamURL)
}

// ParseProbedStream reads ffprobe's JSON. A length ffprobe could not work out
// is left zero rather than reported as an error, for the reason
// ParseProbedDuration gives.
func ParseProbedStream(output []byte) (StreamInfo, error) {
	var raw struct {
		Streams []struct {
			Index       int    `json:"index"`
			CodecType   string `json:"codec_type"`
			CodecName   string `json:"codec_name"`
			Width       int    `json:"width"`
			Height      int    `json:"height"`
			Disposition struct {
				Default int `json:"default"`
				Forced  int `json:"forced"`
			} `json:"disposition"`
			Tags struct {
				Language string `json:"language"`
				Title    string `json:"title"`
				MimeType string `json:"mimetype"`
				Filename string `json:"filename"`
			} `json:"tags"`
		} `json:"streams"`
		Format struct {
			Duration string `json:"duration"`
		} `json:"format"`
	}
	if err := json.Unmarshal(output, &raw); err != nil {
		return StreamInfo{}, fmt.Errorf("cast: could not read the stream probe: %w", err)
	}

	var info StreamInfo
	info.Duration, _ = ParseProbedDuration(raw.Format.Duration)
	for _, s := range raw.Streams {
		switch s.CodecType {
		case "audio":
			info.Audio = append(info.Audio, AudioTrack{
				Index:    s.Index,
				Language: NormaliseLanguage(s.Tags.Language),
				Default:  s.Disposition.Default == 1,
			})
		case "video":
			info.Video = append(info.Video, VideoTrack{Index: s.Index, Width: s.Width, Height: s.Height})
		case "subtitle":
			info.Subtitles = append(info.Subtitles, SubtitleTrack{
				Index:    s.Index,
				Codec:    s.CodecName,
				Language: NormaliseLanguage(s.Tags.Language),
				Title:    s.Tags.Title,
				Default:  s.Disposition.Default == 1,
				Forced:   s.Disposition.Forced == 1,
			})
		case "attachment":
			if isFontAttachment(s.CodecName, s.Tags.MimeType, s.Tags.Filename) {
				info.Fonts = append(info.Fonts, s.Index)
			}
		}
	}
	return info, nil
}

// ProbeStream asks ffprobe for a stream's length and tracks. Only playlists
// and the first segment of each track are fetched, not the episode.
//
// It is bounded by ProbeTimeout. A torrent with nobody to download from never
// sends a byte, and ffprobe waits for one forever: the cast sat on "Preparing
// the stream" with nothing to say why.
func ProbeStream(ffprobePath, streamURL, referrer string, headers map[string]string) (StreamInfo, error) {
	ctx, cancel := context.WithTimeout(context.Background(), ProbeTimeout)
	defer cancel()
	out, err := quiet(exec.CommandContext(ctx, ffprobePath, ProbeStreamArgs(streamURL, referrer, headers)...)).Output()
	if ctx.Err() != nil {
		return StreamInfo{}, fmt.Errorf("cast: the stream sent nothing to read in %s: %w", ProbeTimeout, ErrProbeTimeout)
	}
	if err != nil {
		return StreamInfo{}, fmt.Errorf("cast: could not probe the stream: %w", err)
	}
	return ParseProbedStream(out)
}

// ProbeTimeout bounds ProbeStream. A torrent needs peers before its first
// byte, and a slow swarm can take a minute to find them.
var ProbeTimeout = 90 * time.Second

// ErrProbeTimeout is a probe that got nothing from the stream in time.
var ErrProbeTimeout = errors.New("cast: timed out reading the stream")

// isFontAttachment reports whether an attachment is a font. Muxers disagree on
// how to say so -- some set a codec, some only a MIME type, some only a file
// name -- so any of the three is enough.
func isFontAttachment(codec, mimeType, filename string) bool {
	switch strings.ToLower(codec) {
	case "ttf", "otf":
		return true
	}
	mimeType = strings.ToLower(mimeType)
	if strings.Contains(mimeType, "font") {
		return true
	}
	switch strings.ToLower(filepath.Ext(filename)) {
	case ".ttf", ".otf", ".ttc":
		return true
	}
	return false
}
