package internal

// Reporting a problem: `otakase -report` or "Report a problem" in the
// Community menu. A linked app posts it to the support forum through the bot,
// as the linked member; otherwise the report is copied to the clipboard and
// the forum opened, to paste it there.

func clipRunes(s string, max int) string {
	runes := []rune(s)
	if len(runes) <= max {
		return s
	}
	return string(runes[:max])
}
