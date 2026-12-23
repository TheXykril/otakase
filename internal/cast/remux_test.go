package cast

import (
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

// ffmpeg reads : ' and % in a file name as part of its own syntax. A temporary
// folder can hold all of them, and the stream still has to be written there.
func TestFFmpegWritesIntoAnOddlyNamedFolder(t *testing.T) {
	ffmpegBin, err := exec.LookPath("ffmpeg")
	if err != nil {
		t.Skip("ffmpeg is not installed")
	}
	master := buildDemuxedSyncFixture(t, ffmpegBin)
	out := filepath.Join(t.TempDir(), "O'Brien 100%d, [a]")
	remux, err := StartFFmpeg(ffmpegBin, BuildRemuxArgs(master, nil), out)
	if err != nil {
		t.Fatal(err)
	}
	defer remux.Stop()
	select {
	case <-remux.Done():
	case <-time.After(time.Minute):
		t.Fatal("ffmpeg did not finish")
	}
	if err := remux.Err(); err != nil {
		t.Fatal(err)
	}
	if segments, _ := ReadPlaylist(filepath.Join(out, PlaylistName)); len(segments) == 0 {
		t.Error("no stream was written")
	}
}
