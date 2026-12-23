package internal

import (
	"strings"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
)

// renderPrompt draws a question in the same frame the menus use, so stepping
// from a list into a prompt does not look like leaving the program.
func renderPrompt(section, question, hint string) string {
	width := lipgloss.Width(question)
	if w := lipgloss.Width(hint); w > width {
		width = w
	}
	width += 4

	var b strings.Builder
	b.WriteString(renderBreadcrumb(section))
	b.WriteString("\n")
	b.WriteString(renderRule(width))
	b.WriteString("\n\n")
	b.WriteString(paneTitleStyle.Render(question))
	b.WriteString("\n")
	if hint != "" {
		b.WriteString(footerTextStyle.Render(hint))
		b.WriteString("\n")
	}
	b.WriteString("\n")
	b.WriteString(filterLabelStyle.Render("› "))
	return b.String()
}

// promptCancelable asks a question and treats escape, or an empty answer, as
// cancelling.
//
// The prompts this replaces reported an empty answer as an error, and every
// caller turned that error into quitting the program -- so pressing enter at a
// question you had opened by accident closed everything. Backing out of a
// question is the most ordinary thing to want, and it should cost nothing.
func promptCancelable(config *Config, section, question, hint string) (value string, cancelled bool, err error) {
	return promptCancelableWithDefault(config, section, question, hint, "")
}

// promptCancelableWithDefault is promptCancelable with the field already
// holding an answer.
//
// A question that is really "change this" starts from what it would change, so
// correcting one word costs one word rather than retyping the whole line.
func promptCancelableWithDefault(config *Config, section, question, hint, initial string) (value string, cancelled bool, err error) {
	// A menu on screen answers "is it still working" by itself.
	defer suspendBusy()()

	// Same reasoning as dynamicSelectInternal: this builds its own Bubble Tea
	// program, so it needs the same refusal rather than a second code path.
	// A cancelled prompt is the honest answer here -- there is no value to
	// invent, and every caller already treats cancelled as "back out".
	if castWindowNonInteractive() {
		Log("cast: skipped a text prompt with no viewer at the keyboard")
		return "", true, nil
	}

	if config != nil && config.RofiSelection {
		// rofi has its own frame; the hint goes in the prompt where it is the
		// only place it can be seen.
		input, rofiErr := GetUserInputFromRofi(question)
		if rofiErr != nil {
			return "", true, nil
		}
		input = strings.TrimSpace(input)
		return input, input == "", nil
	}

	model := newPromptModel(section, question, hint, initial)
	finished, err := tea.NewProgram(model).Run()
	if err != nil {
		return "", false, err
	}
	answered, ok := finished.(promptModel)
	if !ok {
		return "", true, nil
	}
	return answered.value(), answered.cancelled, nil
}
