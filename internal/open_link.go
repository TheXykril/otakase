package internal

// otakase:// links. The site's Play in Otakase page, which the Discord bot's
// buttons lead to, opens otakase://play/anilist/<id>?ep=<n>; the desktop hands
// it to otakase as its first argument (or with -open), and the app starts
// straight at that show instead of the menu.

// The largest numbers a link may carry. AniList ids are well under this, and
// no show has an episode past it; anything bigger is not a real link.
const ()
