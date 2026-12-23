package internal

// SelectionOption is one search result of a provider.
type SelectionOption struct {
	Title string
	Label string
	// Key is the show's id on the provider.
	Key       string
	Thumbnail string
	// ExtraData is whatever the provider's search hit carries besides.
	ExtraData any
}
