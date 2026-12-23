package internal

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"github.com/gen2brain/beeep"

	"github.com/thexykril/otakase/internal/appicon"
)

// LogFileName is the debug log inside the storage directory.
//
// It carries the program's name rather than being a bare debug.log, because it
// leaves that directory constantly: it is the first thing a bug report asks
// for, and a file called debug.log in someone's downloads folder says nothing
// about what produced it.
const LogFileName = "otakase-debug.log"

// ClearLogFile empties the log at path, creating it and its folder when
// they are missing. Every launch starts a fresh log.
func ClearLogFile(path string) error {
	// Drop any cached append handle first: it still points at the pre-truncation
	// file description, and writing through it would restore the old length.
	if err := CloseLogFile(); err != nil {
		return fmt.Errorf("failed to close log file: %w", err)
	}

	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return fmt.Errorf("creating the log folder: %w", err)
	}
	if err := os.WriteFile(path, nil, 0o666); err != nil {
		return fmt.Errorf("emptying the log: %w", err)
	}
	return nil
}

// Log appends data to the debug log as JSON, stamped with the time and the
// file and line it was logged from.
func Log(data any) error {
	encoded, marshalErr := json.Marshal(data)
	if marshalErr != nil {
		return marshalErr
	}
	// Skip 1 is the caller of Log, which is the line worth knowing.
	_, file, line, found := runtime.Caller(1)
	if !found {
		return errors.New("unable to get caller information")
	}
	stamp := time.Now().Format("2006/01/02 15:04:05")
	return writeLogLine(fmt.Sprintf("[LOG] %s %s:%d: %s\n", stamp, file, line, encoded))
}

func Out(data interface{}) {
	userConfig := GetGlobalConfig()
	if userConfig == nil {
		userConfig = &Config{}
	}
	busyNoteOutput()
	message := fmt.Sprintf("%v", data)
	// While the cast panel owns the screen, the terminal shows the panel and
	// nothing else. A message printed into it would either land inside the
	// frame or scroll it away, so it goes where a launch with no terminal
	// already sends its messages: a desktop notification.
	if castPanelOwnsScreen() {
		notifyDesktop(message)
		Log(message)
		return
	}

	if !userConfig.RofiSelection {
		// Raw mode, which the cast controls turn on, disables the translation
		// that makes \n also return the cursor. A bare newline there leaves the
		// next line starting wherever the last one ended, and the output walks
		// diagonally across the screen.
		if castRawModeActive() {
			fmt.Print(message + "\r\n")
		} else {
			fmt.Println(message)
		}
		return
	}

	// Launched from rofi there is no terminal to print to.
	switch runtime.GOOS {
	case "windows":
		notifyDesktop(message)
	case "linux":
		icon := ""
		if image, text, ok := splitImageNotice(message); ok && userConfig.ImagePreview {
			icon, message = image, text
		} else if strings.HasPrefix(message, "-i") && userConfig.ImagePreview {
			// Meant to carry a cover but malformed; dropped rather than
			// shown with the -i in it.
			return
		}
		if err := sendLinuxNotification(notifyTagMain, icon, message); err != nil {
			Log(fmt.Sprintf("Failed to send notification: %v", err))
		}
	}
}

// splitImageNotice takes an imageNotice apart. The path is the second word,
// so it cannot contain a space.
func splitImageNotice(message string) (imagePath, text string, ok bool) {
	if !strings.HasPrefix(message, "-i") {
		return "", "", false
	}
	parts := strings.SplitN(message, " ", 3)
	if len(parts) != 3 {
		return "", "", false
	}
	return parts[1], strings.Trim(parts[2], "\""), true
}

// notifyDesktop sends a desktop notification, which is how otakase reaches a
// viewer who is not looking at a terminal -- either because there is none, or
// because the cast panel owns the one there is.
func notifyDesktop(message string) {
	if runtime.GOOS == "linux" {
		if err := sendLinuxNotification(notifyTagMain, "", message); err != nil {
			Log(fmt.Sprintf("Failed to send notification: %v", err))
		}
		return
	}
	if err := beeep.Notify(DisplayName, message, appicon.Path()); err != nil {
		Log(fmt.Sprintf("Failed to send notification: %v", err))
	}
}
