package homenet

import (
	"errors"
	"net/netip"
	"slices"
	"testing"
)

func TestNeighbours(t *testing.T) {
	near, err := Neighbours(netip.MustParseAddr("192.168.1.24"))
	if err != nil {
		t.Fatal(err)
	}
	if len(near) != 253 || near[0] != "192.168.1.1" || near[252] != "192.168.1.254" {
		t.Errorf("got %d addresses, from %s to %s", len(near), near[0], near[len(near)-1])
	}
	if slices.Contains(near, "192.168.1.24") {
		t.Error("the device itself is among its neighbours")
	}
	for _, outside := range []string{"100.64.3.7", "8.8.8.8", "127.0.0.1", "fd00::1"} {
		if _, err := Neighbours(netip.MustParseAddr(outside)); !errors.Is(err, ErrNone) {
			t.Errorf("%s counts as a home network: %v", outside, err)
		}
	}
}

func TestEach(t *testing.T) {
	near, _ := Neighbours(netip.MustParseAddr("10.0.0.5"))
	found := Each(near, func(address string) (string, bool) {
		return address, address == "10.0.0.9" || address == "10.0.0.200"
	})
	slices.Sort(found)
	if !slices.Equal(found, []string{"10.0.0.200", "10.0.0.9"}) {
		t.Errorf("found %v", found)
	}
}
