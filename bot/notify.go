package main

import (
	"errors"
	"fmt"
	"log"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/bwmarrin/discordgo"
)

// /notify sends a notification to the apps: phones and computers pop it up,
// and every app keeps it in its inbox. The account server holds the
// notifications and only takes them from the owner; the apps ask it for new
// ones about once an hour (worker/account/src/notices.js).
//
// Nothing goes out from the command itself: a form takes the words, then a
// preview only its writer sees offers a test, sending and editing.

const (
	notifyDraftLife = 12 * time.Hour
	notifyTitleMax  = 80
	notifyTextMax   = 500
)

// notifyTargets are the choices of who gets it.
var notifyTargets = []struct {
	value, label string
	platforms    []string
}{
	{"all", "Everyone", nil},
	{"android", "Android phones", []string{"android"}},
	{"tv", "Android TV (inbox only, no pop-up)", []string{"tv"}},
	{"desktop", "All computers", []string{"windows", "macos", "linux"}},
	{"windows", "Windows", []string{"windows"}},
	{"macos", "macOS", []string{"macos"}},
	{"linux", "Linux", []string{"linux"}},
}

// notifyDraft is a notification being written.
type notifyDraft struct {
	user, target, from, to string
	days                   int64
	title, text, button    string
	action                 map[string]any
	tests                  int
	made                   time.Time
}

var notifyDrafts = struct {
	sync.Mutex
	m map[string]*notifyDraft
}{m: map[string]*notifyDraft{}}

func init() {
	admin := int64(discordgo.PermissionAdministrator)
	choices := make([]*discordgo.ApplicationCommandOptionChoice, 0, len(notifyTargets))
	for _, t := range notifyTargets {
		choices = append(choices, &discordgo.ApplicationCommandOptionChoice{Name: t.label, Value: t.value})
	}
	registerCommand(&discordgo.ApplicationCommand{Name: "notify", Description: "Send a notification to the Otakase apps (owner only)",
		DefaultMemberPermissions: &admin, Options: []*discordgo.ApplicationCommandOption{
			{Type: discordgo.ApplicationCommandOptionString, Name: "to", Description: "Who gets it (default: everyone)", Choices: choices},
			{Type: discordgo.ApplicationCommandOptionString, Name: "from_version", Description: "Only app versions from this one, e.g. 26.7.0"},
			{Type: discordgo.ApplicationCommandOptionString, Name: "to_version", Description: "Only app versions up to this one, e.g. 26.7.9"},
			{Type: discordgo.ApplicationCommandOptionInteger, Name: "days", Description: "Days it stays in the app's inbox (default 14)", MinValue: ptr(1.0), MaxValue: 30},
		}}, (*bot).notifyCommand)
	registerCommand(&discordgo.ApplicationCommand{Name: "notify-sent", Description: "Sent app notifications, and deleting one (owner only)",
		DefaultMemberPermissions: &admin}, (*bot).notifySentCommand)
	registerModal("notify:", (*bot).notifyForm)
	registerComponent("notify-do:", (*bot).notifyButton)
	registerComponent("notify-del:", (*bot).notifyDelete)
}

func notifyTarget(value string) (label string, platforms []string) {
	for _, t := range notifyTargets {
		if t.value == value {
			return t.label, t.platforms
		}
	}
	return notifyTargets[0].label, nil
}

// notifyDraftOf is a copy of the draft when it is this member's and still
// kept.
func notifyDraftOf(id, user string) (notifyDraft, bool) {
	notifyDrafts.Lock()
	defer notifyDrafts.Unlock()
	d := notifyDrafts.m[id]
	if d == nil || d.user != user {
		return notifyDraft{}, false
	}
	return *d, true
}

// keepNotifyDraft saves a new draft and drops old ones.
func keepNotifyDraft(id string, d notifyDraft) {
	notifyDrafts.Lock()
	defer notifyDrafts.Unlock()
	for k, old := range notifyDrafts.m {
		if time.Since(old.made) > notifyDraftLife {
			delete(notifyDrafts.m, k)
		}
	}
	notifyDrafts.m[id] = &d
}

func notifyAllowed(i *discordgo.InteractionCreate) bool {
	return i.Member != nil && i.Member.Permissions&discordgo.PermissionAdministrator != 0
}

func (b *bot) notifyCommand(i *discordgo.InteractionCreate) {
	if !notifyAllowed(i) {
		b.respond(i, true, errorEmbed("Only the owner can send notifications."))
		return
	}
	if b.cfg.AccountSecret == "" {
		b.respond(i, true, errorEmbed("The account server isn't set up (account_secret)."))
		return
	}
	d := notifyDraft{user: i.Member.User.ID, target: "all", days: 14, made: time.Now()}
	opts := optionMap(i)
	if o := opts["to"]; o != nil {
		d.target = o.StringValue()
	}
	if o := opts["from_version"]; o != nil {
		d.from = strings.TrimPrefix(strings.TrimSpace(o.StringValue()), "v")
	}
	if o := opts["to_version"]; o != nil {
		d.to = strings.TrimPrefix(strings.TrimSpace(o.StringValue()), "v")
	}
	if o := opts["days"]; o != nil {
		d.days = o.IntValue()
	}
	// The interaction's id is unique, so it names the draft.
	keepNotifyDraft(i.ID, d)
	b.notifyModal(i, i.ID, d)
}

func (b *bot) notifyModal(i *discordgo.InteractionCreate, id string, d notifyDraft) {
	input := func(name, label, value, placeholder string, style discordgo.TextInputStyle, required bool, most int) discordgo.MessageComponent {
		return discordgo.ActionsRow{Components: []discordgo.MessageComponent{discordgo.TextInput{
			CustomID: name, Label: label, Value: value, Placeholder: placeholder, Style: style, Required: required, MaxLength: most}}}
	}
	if err := b.s.InteractionRespond(i.Interaction, &discordgo.InteractionResponse{
		Type: discordgo.InteractionResponseModal,
		Data: &discordgo.InteractionResponseData{CustomID: "notify:" + id, Title: "App notification", Components: []discordgo.MessageComponent{
			input("title", "Title", d.title, "", discordgo.TextInputShort, true, notifyTitleMax),
			input("text", "Text (optional)", d.text, "", discordgo.TextInputParagraph, false, notifyTextMax),
			input("button", "Button (optional)", d.button, "https:// link, AniList show number, or: update", discordgo.TextInputShort, false, 300),
		}},
	}); err != nil {
		log.Printf("notify form: %v", err)
	}
}

// notifyAction reads the Button field: a link, a show or the update page.
func notifyAction(text string) (map[string]any, error) {
	text = strings.TrimSpace(text)
	if text == "" {
		return nil, nil
	}
	if strings.EqualFold(text, "update") {
		return map[string]any{"kind": "update"}, nil
	}
	if n, err := strconv.Atoi(text); err == nil && n > 0 {
		return map[string]any{"kind": "show", "anilist_id": n}, nil
	}
	u, err := url.Parse(text)
	if err != nil || u.Scheme != "https" || u.Host == "" {
		return nil, errors.New("the button is an https:// link, an AniList show number, or the word update")
	}
	return map[string]any{"kind": "link", "url": text}, nil
}

func notifyPreview(id string, d notifyDraft, note string) (*discordgo.MessageEmbed, []discordgo.MessageComponent) {
	label, _ := notifyTarget(d.target)
	versions := "all"
	switch {
	case d.from != "" && d.to != "":
		versions = d.from + " to " + d.to
	case d.from != "":
		versions = d.from + " and newer"
	case d.to != "":
		versions = d.to + " and older"
	}
	button := d.button
	if button == "" {
		button = "none"
	}
	e := &discordgo.MessageEmbed{Color: shu, Title: d.title, Description: d.text,
		Fields: []*discordgo.MessageEmbedField{
			{Name: "To", Value: label, Inline: true},
			{Name: "App versions", Value: versions, Inline: true},
			{Name: "Stays", Value: fmt.Sprintf("%d days", d.days), Inline: true},
			{Name: "Button", Value: clip(button, 300)},
		},
		Footer: &discordgo.MessageEmbedFooter{Text: strings.TrimSpace("Not sent yet. Pop-ups can't be taken back once shown. " + note)},
	}
	return e, []discordgo.MessageComponent{discordgo.ActionsRow{Components: []discordgo.MessageComponent{
		discordgo.Button{Label: "Test, only me", Style: discordgo.SecondaryButton, CustomID: "notify-do:test:" + id},
		discordgo.Button{Label: "Send", Style: discordgo.DangerButton, CustomID: "notify-do:send:" + id},
		discordgo.Button{Label: "Edit", Style: discordgo.SecondaryButton, CustomID: "notify-do:edit:" + id},
		discordgo.Button{Label: "Cancel", Style: discordgo.SecondaryButton, CustomID: "notify-do:cancel:" + id},
	}}}
}

const notifyGone = "This draft is gone. Use `/notify` again."

func (b *bot) notifyForm(i *discordgo.InteractionCreate, id string) {
	d, ok := notifyDraftOf(id, interactionUser(i).ID)
	if !ok {
		b.respond(i, true, errorEmbed(notifyGone))
		return
	}
	v := modalValues(i)
	d.title, d.text, d.button = oneLine(v["title"]), v["text"], v["button"]
	action, err := notifyAction(d.button)
	d.action = action
	keepNotifyDraft(id, d)
	note := ""
	if err != nil {
		note = "Not usable yet: " + err.Error() + "."
	}
	e, comps := notifyPreview(id, d, note)
	if err != nil {
		// Only Edit and Cancel make sense until the button is right.
		row := comps[0].(discordgo.ActionsRow)
		row.Components = row.Components[2:]
		comps = []discordgo.MessageComponent{row}
	}
	if i.Message != nil {
		// Edited from the preview: change it in place.
		b.updateMessage(i, e, comps)
		return
	}
	b.respond(i, true, e, comps...)
}

// sendNotice hands a draft to the account server.
func (b *bot) sendNotice(id string, d notifyDraft, test bool) error {
	_, platforms := notifyTarget(d.target)
	key := "discord-" + id
	if test {
		// A test goes to every device of the owner, whatever the filters say.
		key = fmt.Sprintf("%s-test-%d", key, d.tests)
		platforms, d.from, d.to = nil, "", ""
	}
	return b.accountCall("POST", "/bot/notices", map[string]any{
		"discord": d.user, "key": key, "title": d.title, "text": d.text, "action": d.action,
		"platforms": platforms, "from": d.from, "to": d.to, "days": d.days, "test": test,
	}, nil)
}

func notifyProblem(err error) string {
	var ae *accountError
	if errors.As(err, &ae) && ae.Reason != "" {
		return ae.Reason
	}
	return "The account server didn't take it. Try again in a minute."
}

// notifyWork acknowledges a press at once, because the account server can
// take longer than Discord's three seconds, then changes the message to
// what fn returns.
func (b *bot) notifyWork(i *discordgo.InteractionCreate, fn func() (*discordgo.MessageEmbed, []discordgo.MessageComponent)) {
	if err := b.s.InteractionRespond(i.Interaction, &discordgo.InteractionResponse{Type: discordgo.InteractionResponseDeferredMessageUpdate}); err != nil {
		log.Printf("notify: %v", err)
		return
	}
	e, comps := fn()
	if comps == nil {
		comps = []discordgo.MessageComponent{}
	}
	if _, err := b.s.InteractionResponseEdit(i.Interaction, &discordgo.WebhookEdit{
		Embeds: &[]*discordgo.MessageEmbed{e}, Components: &comps}); err != nil {
		log.Printf("notify: %v", err)
	}
}

func (b *bot) notifyButton(i *discordgo.InteractionCreate, arg string) {
	what, id, _ := strings.Cut(arg, ":")
	d, ok := notifyDraftOf(id, interactionUser(i).ID)
	if !ok || !notifyAllowed(i) {
		b.updateMessage(i, errorEmbed(notifyGone), nil)
		return
	}
	forget := func() {
		notifyDrafts.Lock()
		delete(notifyDrafts.m, id)
		notifyDrafts.Unlock()
	}
	switch what {
	case "edit":
		b.notifyModal(i, id, d)
	case "cancel":
		forget()
		b.updateMessage(i, errorEmbed("Not sent."), nil)
	case "test":
		d.tests++
		keepNotifyDraft(id, d)
		b.notifyWork(i, func() (*discordgo.MessageEmbed, []discordgo.MessageComponent) {
			note := "Test sent. Open the app's Notifications page to get it now."
			if err := b.sendNotice(id, d, true); err != nil {
				log.Printf("notify test: %v", err)
				note = "Test not sent: " + notifyProblem(err)
			}
			return notifyPreview(id, d, note)
		})
	case "send":
		// The same draft always has the same key, so pressing twice or
		// trying again after a lost answer still makes one notification.
		b.notifyWork(i, func() (*discordgo.MessageEmbed, []discordgo.MessageComponent) {
			if err := b.sendNotice(id, d, false); err != nil {
				log.Printf("notify: %v", err)
				return notifyPreview(id, d, "Not sent: "+notifyProblem(err))
			}
			forget()
			label, _ := notifyTarget(d.target)
			return &discordgo.MessageEmbed{Color: shu, Title: d.title, Description: d.text,
				Footer: &discordgo.MessageEmbedFooter{Text: "Sent to " + label + ". Apps get it within about an hour. /notify-sent deletes it."}}, nil
		})
	}
}

// ---- What was sent ---------------------------------------------------------

type sentNotice struct {
	ID        string `json:"id"`
	Title     string `json:"title"`
	Platforms string `json:"platforms"`
	Test      bool   `json:"test"`
	At        int64  `json:"at"`
	Expires   int64  `json:"expires"`
}

func (b *bot) sentNotices(user string) (*discordgo.MessageEmbed, []discordgo.MessageComponent) {
	var r struct {
		Notices []sentNotice `json:"notices"`
	}
	if err := b.accountCall("GET", "/bot/notices?discord="+url.QueryEscape(user), nil, &r); err != nil {
		log.Printf("notify sent: %v", err)
		return errorEmbed("%s", notifyProblem(err)), nil
	}
	if len(r.Notices) == 0 {
		return errorEmbed("No notifications in the apps right now."), nil
	}
	var sb strings.Builder
	options := make([]discordgo.SelectMenuOption, 0, len(r.Notices))
	for _, n := range r.Notices {
		to := "everyone"
		if n.Platforms != "" {
			to = strings.ReplaceAll(n.Platforms, ",", ", ")
		}
		if n.Test {
			to = "test, only you"
		}
		fmt.Fprintf(&sb, "**%s**\n-# %s · sent <t:%d:R> · leaves <t:%d:R>\n", n.Title, to, n.At/1000, n.Expires/1000)
		options = append(options, discordgo.SelectMenuOption{Label: clip(n.Title, 100), Description: clip(to, 100), Value: n.ID})
	}
	return &discordgo.MessageEmbed{Color: shu, Title: "In the apps now", Description: clip(sb.String(), 4000),
			Footer: &discordgo.MessageEmbedFooter{Text: "Deleting takes it out of the inbox. Pop-ups already shown stay."}},
		[]discordgo.MessageComponent{discordgo.ActionsRow{Components: []discordgo.MessageComponent{
			discordgo.SelectMenu{CustomID: "notify-del:", Placeholder: "Delete one", Options: options}}}}
}

func (b *bot) notifySentCommand(i *discordgo.InteractionCreate) {
	if !notifyAllowed(i) {
		b.respond(i, true, errorEmbed("Only the owner can see this."))
		return
	}
	b.deferThen(i, true, func() (*discordgo.MessageEmbed, []discordgo.MessageComponent) {
		return b.sentNotices(i.Member.User.ID)
	})
}

func (b *bot) notifyDelete(i *discordgo.InteractionCreate, _ string) {
	values := i.MessageComponentData().Values
	if !notifyAllowed(i) || len(values) == 0 {
		return
	}
	user := i.Member.User.ID
	b.notifyWork(i, func() (*discordgo.MessageEmbed, []discordgo.MessageComponent) {
		if err := b.accountCall("DELETE", "/bot/notices?discord="+url.QueryEscape(user)+"&id="+url.QueryEscape(values[0]), nil, nil); err != nil {
			log.Printf("notify delete: %v", err)
			return errorEmbed("%s", notifyProblem(err)), nil
		}
		return b.sentNotices(user)
	})
}
