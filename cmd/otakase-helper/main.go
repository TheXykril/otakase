// Command otakase-helper checks the anime sources for the Discord bot. The bot
// runs `otakase-helper -provider-status` and reads the report it prints.
package main

import (
	"flag"
	"fmt"
	"net/http"
	"os"
	"time"

	"github.com/thexykril/otakase/internal/providerhost"
)

func main() {
	status := flag.Bool("provider-status", false, "Search every source once and print how each one answered")
	flag.Parse()
	if !*status {
		flag.Usage()
		os.Exit(2)
	}

	client := &http.Client{Timeout: 40 * time.Second}
	providerhost.HTTPClient = func() *http.Client { return client }
	providerhost.Log = func(string) {} // the report carries each source's error

	results := checkSources(client)
	fmt.Print(report(results))
	if working(results) == 0 {
		os.Exit(1)
	}
}
