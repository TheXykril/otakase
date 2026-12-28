// Package localserve opens the ports that this device's own player reads from.
package localserve

import (
	"net"
	"strconv"
)

// EveryAddress makes Listen answer on the device's network addresses as well
// as on 127.0.0.1. Samsung TVs with Tizen 9 or newer keep some apps from
// 127.0.0.1, and there the player asks at the TV's own address in the home
// network instead. Set before anything listens.
var EveryAddress bool

// Listen opens a free port for this device only, and returns the address on
// 127.0.0.1 to hand to the player.
func Listen() (net.Listener, string, error) {
	if !EveryAddress {
		l, err := net.Listen("tcp", "127.0.0.1:0")
		if err != nil {
			return nil, "", err
		}
		return l, l.Addr().String(), nil
	}
	l, err := net.Listen("tcp4", ":0")
	if err != nil {
		return nil, "", err
	}
	port := l.Addr().(*net.TCPAddr).Port
	return ownOnly{l}, net.JoinHostPort("127.0.0.1", strconv.Itoa(port)), nil
}

// ownOnly drops connections from other machines.
type ownOnly struct{ net.Listener }

func (l ownOnly) Accept() (net.Conn, error) {
	for {
		conn, err := l.Listener.Accept()
		if err != nil {
			return nil, err
		}
		if own(conn.LocalAddr(), conn.RemoteAddr()) {
			return conn, nil
		}
		conn.Close()
	}
}

// own reports whether a connection comes from this device. One to its own
// address usually comes from that same address, but a firewall that rewrites
// senders, as Docker sets up, can make it any other address of the device.
func own(local, remote net.Addr) bool {
	to, ok := local.(*net.TCPAddr)
	from, ok2 := remote.(*net.TCPAddr)
	if !ok || !ok2 {
		return false
	}
	if from.IP.IsLoopback() || from.IP.Equal(to.IP) {
		return true
	}
	addrs, err := net.InterfaceAddrs()
	if err != nil {
		return false
	}
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && n.IP.Equal(from.IP) {
			return true
		}
	}
	return false
}
