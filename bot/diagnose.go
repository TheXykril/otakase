package main

import (
	"strings"

	"github.com/bwmarrin/discordgo"
)

// /diagnose tells members how to share what the app knows about their
// problem in their support post.

func diagnoseEmbed() *discordgo.MessageEmbed {
	return &discordgo.MessageEmbed{
		Title: "Share your diagnostics",
		Color: shu,
		Description: strings.Join([]string{
			"The easiest way is **More → Report a problem** in the app. It sends the team your words with your version, your device and the app's log.",
			"",
			"For a post here, add:",
			"- Your version, from **About & updates** (in More or Settings)",
			"- Your device: Android phone, Android TV, Windows, macOS or Linux",
			"- A screenshot of **Diagnostics** (in More or Settings), which shows which sources answer",
		}, "\n"),
		Footer: &discordgo.MessageEmbedFooter{Text: "Tokens and passwords are never included"},
	}
}

func (b *bot) diagnose(i *discordgo.InteractionCreate) {
	b.respond(i, onlyAsker(i), diagnoseEmbed())
}
