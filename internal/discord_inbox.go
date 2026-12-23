package internal

// The inbox is the way back from the Otakase Discord bot to a linked app:
// a show queued from a bot card, a reply to a support post, a setting the
// member changed in Discord. The app asks for it in the background for as
// long as it runs (one request held open by the bot until something
// arrives), handles each item by its kind and acks it. Shows and notices are
// kept on disk for the Community menu's From Discord list.

var (

// between checks while not linked
)

// Kept items: the From Discord list.

// The From Discord menu.
