// Package homenet looks through the home network that this device is on.
package homenet

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"strconv"
	"sync"
	"time"
)

// ErrNone is returned where this device is on no home network.
var ErrNone = errors.New("not on a home network")

// OwnAddress is this device's address as the machine at address sees it.
// Nothing is sent; the system only picks the way there.
func OwnAddress(address string) (netip.Addr, error) {
	conn, err := net.Dial("udp4", net.JoinHostPort(address, "9"))
	if err != nil {
		return netip.Addr{}, err
	}
	defer conn.Close()
	at, err := netip.ParseAddrPort(conn.LocalAddr().String())
	return at.Addr().Unmap(), err
}

// Neighbours lists every address near own.
func Neighbours(own netip.Addr) ([]string, error) {
	if !own.Is4() || !own.IsPrivate() {
		return nil, ErrNone
	}
	home, _ := own.Prefix(24)
	var addresses []string
	for at := home.Addr().Next(); home.Contains(at.Next()); at = at.Next() {
		if at != own {
			addresses = append(addresses, at.String())
		}
	}
	return addresses, nil
}

// Open reports whether something answers at the port within wait.
func Open(ctx context.Context, address string, port int, wait time.Duration) bool {
	conn, err := (&net.Dialer{Timeout: wait}).DialContext(ctx, "tcp", net.JoinHostPort(address, strconv.Itoa(port)))
	if err != nil {
		return false
	}
	conn.Close()
	return true
}

// Each runs read for all addresses, many at a time, and returns what it
// found, in no order.
func Each[T any](addresses []string, read func(address string) (T, bool)) []T {
	var (
		mu    sync.Mutex
		found = []T{}
		wait  sync.WaitGroup
		slots = make(chan struct{}, 64)
	)
	for _, address := range addresses {
		wait.Go(func() {
			slots <- struct{}{}
			defer func() { <-slots }()
			if one, ok := read(address); ok {
				mu.Lock()
				defer mu.Unlock()
				found = append(found, one)
			}
		})
	}
	wait.Wait()
	return found
}
