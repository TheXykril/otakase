package androidtv

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/thexykril/otakase/internal/adb"
)

const (
	appID = "com.xyverion.otakase"
	// oldestSystem is Android 7.0, the first that runs the app.
	oldestSystem = 24
	// piece is the largest one that every Android from 7.0 on takes.
	piece = 256 << 10
)

// Refusal is a TV's no to the app.
type Refusal struct {
	// Code is one of the constants below.
	Code string
	// Said is what the TV printed.
	Said string
}

func (r *Refusal) Error() string { return "the TV refused the app (" + r.Code + "): " + r.Said }

// Why a TV refuses the app.
const (
	// RefusedSpace means that the TV is full.
	RefusedSpace = "space"
	// RefusedOtherCopy means that the TV has a copy signed by somebody else.
	// Only removing that copy helps.
	RefusedOtherCopy = "other_copy"
	// RefusedNewer means that the TV has a newer Otakase already.
	RefusedNewer = "newer"
	// RefusedSystem means that the app does not run on this TV.
	RefusedSystem = "too_old"
	// RefusedCheck means that Google's app check, or somebody at the TV, said
	// no.
	RefusedCheck = "check"
	// RefusedOther is everything else.
	RefusedOther = "other"
)

// judge reads the outcome off what the TV printed, such as
// "Failure [INSTALL_FAILED_INSUFFICIENT_STORAGE]".
func judge(said string) error {
	said = strings.TrimSpace(said)
	if strings.HasPrefix(said, "Success") || strings.HasSuffix(said, "\nSuccess") {
		return nil
	}
	code := RefusedOther
	for _, known := range []struct{ word, code string }{
		{"INSUFFICIENT_STORAGE", RefusedSpace},
		{"UPDATE_INCOMPATIBLE", RefusedOtherCopy},
		{"VERSION_DOWNGRADE", RefusedNewer},
		{"NO_MATCHING_ABIS", RefusedSystem},
		{"OLDER_SDK", RefusedSystem},
		{"VERIFICATION_FAILURE", RefusedCheck},
		{"INSTALL_FAILED_ABORTED", RefusedCheck},
		{"USER_RESTRICTED", RefusedCheck},
	} {
		if strings.Contains(said, known.word) {
			code = known.code
			break
		}
	}
	if len(said) > 500 {
		said = said[:500]
	}
	return &Refusal{code, said}
}

// install streams the app at path into the TV. progress gets 0 to 1.
func install(ctx context.Context, c *adb.Conn, path string, progress func(float64)) error {
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return err
	}
	defer context.AfterFunc(ctx, c.Close)()
	s, err := c.Open(fmt.Sprintf("exec:cmd package install -r -S %d", info.Size()))
	if err != nil {
		return err
	}
	defer s.Close()
	// Unpacking takes a while on a slow TV, and Google's check may ask
	// somebody there first.
	s.Quiet(5 * time.Minute)
	const sending = 0.85
	buffer := make([]byte, piece)
	var sent int64
	for {
		n, err := file.Read(buffer)
		if n > 0 {
			if _, err := s.Write(buffer[:n]); err != nil {
				// The TV says why before it hangs up.
				if said := s.Left(); said != "" {
					return judge(said)
				}
				return err
			}
			sent += int64(n)
			progress(sending * float64(sent) / float64(info.Size()))
		}
		if err == io.EOF {
			break
		}
		if err != nil {
			return err
		}
	}
	said, err := io.ReadAll(s)
	if err != nil {
		return err
	}
	return judge(string(said))
}

// remove takes the app off the TV, with everything it saved there.
func remove(ctx context.Context, c *adb.Conn) error {
	said, err := c.Shell(ctx, "pm uninstall "+appID, time.Minute, nil)
	if err != nil {
		return err
	}
	return judge(said)
}

// launch opens the app on the TV, and wakes the TV for it.
func launch(ctx context.Context, c *adb.Conn) error {
	said, err := c.Shell(ctx, "input keyevent KEYCODE_WAKEUP; am start -n "+appID+"/.MainActivity", 30*time.Second, nil)
	if err != nil {
		return err
	}
	if strings.Contains(said, "Error") {
		return errors.New("the TV did not open the app: " + strings.TrimSpace(said))
	}
	return nil
}

// system is the TV's Android as a number: 24 is 7.0.
func system(ctx context.Context, c *adb.Conn) (int, error) {
	said, err := c.Shell(ctx, "getprop ro.build.version.sdk", 20*time.Second, nil)
	if err != nil {
		return 0, err
	}
	return strconv.Atoi(strings.TrimSpace(said))
}
