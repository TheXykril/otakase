package mobilecore

import (
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"testing"
)

// The app hands this filter to its player as is, where a typo would only show
// as missing sound, so ffmpeg checks it here.
func TestVolumeLevellerIsAValidFilterGraph(t *testing.T) {
	src, err := os.ReadFile(filepath.Join("..", "app", "lib", "data", "store.dart"))
	if err != nil {
		t.Skipf("app source not found: %v", err)
	}
	m := regexp.MustCompile(`const volumeLeveller =\s*'lavfi=\[([^']+)\]'`).FindSubmatch(src)
	if m == nil {
		t.Fatal("volumeLeveller not found in store.dart")
	}
	ffmpeg, err := exec.LookPath("ffmpeg")
	if err != nil {
		t.Skip("ffmpeg not installed")
	}
	for _, layout := range []string{"mono", "stereo", "5.1", "7.1"} {
		out, err := exec.Command(ffmpeg, "-hide_banner", "-loglevel", "error",
			"-f", "lavfi", "-i", "anoisesrc=d=1:a=0.1,aformat=channel_layouts="+layout,
			"-af", string(m[1]), "-f", "null", "-").CombinedOutput()
		if err != nil {
			t.Fatalf("%s: %v\n%s", layout, err, out)
		}
	}
}
