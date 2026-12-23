package mobilecore

import (
	"fmt"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"
)

// The core's own log: what sources, relays, casting and downloads ran into,
// with the real reason the short messages for viewers leave out. It sits
// beside the crash reports so it outlives a crash, and only leaves the
// device in a problem report the viewer sends.

const (
	coreLogName         = "core.log"
	coreLogPreviousName = "core-previous.log"
	// maxCoreLog is where the log moves to the previous file, so at most
	// twice this is kept.
	maxCoreLog = 64 << 10
	// maxCoreLogLine keeps one odd error (a whole page, say) from filling it.
	maxCoreLogLine = 600
)

var loggedAddress = regexp.MustCompile(`(?i)\b(?:https?|wss?)://[^\s"'<>\\]+`)

// hideAddresses keeps the host and the shape of the addresses in text and
// drops what can sign or identify a request: logins, queries and long or
// random path parts.
func hideAddresses(text string) string {
	return loggedAddress.ReplaceAllStringFunc(text, func(raw string) string {
		tail := ""
		for raw != "" && strings.ContainsRune(".,;:)]", rune(raw[len(raw)-1])) {
			tail = raw[len(raw)-1:] + tail
			raw = raw[:len(raw)-1]
		}
		u, err := url.Parse(raw)
		if err != nil || u.Host == "" {
			return "[address]" + tail
		}
		parts := strings.Split(u.Path, "/")
		for i, part := range parts {
			parts[i] = hidePathPart(part)
		}
		shown := u.Scheme + "://" + u.Host + strings.Join(parts, "/")
		if u.RawQuery != "" {
			shown += "?*"
		}
		return shown + tail
	})
}

// hidePathPart keeps short plain words ("api", "master.m3u8") and small
// numbers, and turns anything else into a star with its file type.
func hidePathPart(part string) string {
	ext := path.Ext(part)
	if len(ext) > 6 {
		ext = ""
	}
	name := strings.TrimSuffix(part, ext)
	digits, letters := 0, 0
	for _, r := range name {
		switch {
		case r >= '0' && r <= '9':
			digits++
		case r >= 'a' && r <= 'z', r >= 'A' && r <= 'Z', r == '-', r == '_':
			letters++
		default:
			return "*" + ext
		}
	}
	if len(name) > 24 || digits > 6 || digits > 1 && letters > 2 {
		return "*" + ext
	}
	return part
}

// logLine adds one line to the core log. area names the work ("source",
// "relay", "cast").
func logLine(area, format string, args ...any) {
	text := hideAddresses(strings.Join(strings.Fields(fmt.Sprintf(format, args...)), " "))
	if len(text) > maxCoreLogLine {
		text = strings.ToValidUTF8(text[:maxCoreLogLine], "") + "…"
	}
	line := time.Now().UTC().Format("2006-01-02 15:04:05.000") + " " + area + ": " + text + "\n"
	crashLog.Lock()
	defer crashLog.Unlock()
	if crashLog.dir == "" {
		return
	}
	name := filepath.Join(crashLog.dir, coreLogName)
	if info, err := os.Stat(name); err == nil && info.Size() > maxCoreLog {
		_ = os.Rename(name, filepath.Join(crashLog.dir, coreLogPreviousName))
	}
	f, err := os.OpenFile(name, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600)
	if err != nil {
		return
	}
	defer f.Close()
	_, _ = f.WriteString(line)
}

// readCoreLog returns the kept log, oldest line first.
func readCoreLog() string {
	crashLog.Lock()
	defer crashLog.Unlock()
	if crashLog.dir == "" {
		return ""
	}
	old, _ := os.ReadFile(filepath.Join(crashLog.dir, coreLogPreviousName))
	current, _ := os.ReadFile(filepath.Join(crashLog.dir, coreLogName))
	text := string(old) + string(current)
	if !utf8.ValidString(text) {
		text = strings.ToValidUTF8(text, "")
	}
	return text
}
