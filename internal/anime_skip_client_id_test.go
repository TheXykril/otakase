package internal

import (
	"fmt"
	"testing"
)

// "must be passed" means this program sent nothing, which fetching cannot fix.
// Only a refusal of the id itself is worth acting on.
func TestOnlyARefusedIDAsksForANewOne(t *testing.T) {
	refused := []string{
		"anime-skip: Invalid X-Client-ID header, API client not found",
		"anime-skip: invalid x-client-id header",
	}
	for _, message := range refused {
		if !isRefusedClientIDError(fmt.Errorf("%s", message)) {
			t.Errorf("%q should count as a refused id", message)
		}
	}

	others := []string{
		"anime-skip: The X-Client-ID header must be passed",
		"anime-skip: status 502",
		"anime-skip: context deadline exceeded",
	}
	for _, message := range others {
		if isRefusedClientIDError(fmt.Errorf("%s", message)) {
			t.Errorf("%q should not send us looking for a new id", message)
		}
	}
	if isRefusedClientIDError(nil) {
		t.Error("no error at all is not a refusal")
	}
}
