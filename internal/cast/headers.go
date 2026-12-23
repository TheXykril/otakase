package cast

import (
	"sort"
	"strings"
)

// inputHeaderArgs is the -headers option for the next -i: every header the
// provider named, in a stable order.
func inputHeaderArgs(headers map[string]string) []string {
	var lines []string
	for name, value := range headers {
		name, value = strings.TrimSpace(name), strings.TrimSpace(value)
		if name != "" && value != "" {
			lines = append(lines, name+": "+value+"\r\n")
		}
	}
	if len(lines) == 0 {
		return nil
	}
	sort.Strings(lines)
	return []string{"-headers", strings.Join(lines, "")}
}
