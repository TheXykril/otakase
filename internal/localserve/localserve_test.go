package localserve

import (
	"io"
	"net"
	"net/http"
	"strings"
	"testing"
)

func serve(t *testing.T) string {
	t.Helper()
	l, address, err := Listen()
	if err != nil {
		t.Fatal(err)
	}
	server := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, "video")
	})}
	go server.Serve(l)
	t.Cleanup(func() { server.Close() })
	if !strings.HasPrefix(address, "127.0.0.1:") {
		t.Fatalf("address %s", address)
	}
	return address
}

func get(address string) string {
	resp, err := http.Get("http://" + address)
	if err != nil {
		return ""
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(resp.Body)
	return string(body)
}

// networkAddress is an address of this machine other than 127.0.0.1.
func networkAddress(t *testing.T) string {
	t.Helper()
	addrs, err := net.InterfaceAddrs()
	if err != nil {
		t.Fatal(err)
	}
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && n.IP.To4() != nil && !n.IP.IsLoopback() {
			return n.IP.String()
		}
	}
	t.Skip("this machine has no network address")
	return ""
}

func TestListenAnswersOnLoopbackOnly(t *testing.T) {
	address := serve(t)
	if got := get(address); got != "video" {
		t.Fatalf("got %q", got)
	}
	_, port, _ := net.SplitHostPort(address)
	if got := get(net.JoinHostPort(networkAddress(t), port)); got != "" {
		t.Fatalf("the network address answered %q", got)
	}
}

func TestEveryAddressAnswersThisDevice(t *testing.T) {
	EveryAddress = true
	t.Cleanup(func() { EveryAddress = false })
	address := serve(t)
	if got := get(address); got != "video" {
		t.Fatalf("127.0.0.1 answered %q", got)
	}
	_, port, _ := net.SplitHostPort(address)
	if got := get(net.JoinHostPort(networkAddress(t), port)); got != "video" {
		t.Fatalf("the network address answered %q", got)
	}
}

func TestOwn(t *testing.T) {
	tcp := func(ip string) net.Addr { return &net.TCPAddr{IP: net.ParseIP(ip), Port: 9} }
	for _, c := range []struct {
		local, remote string
		want          bool
	}{
		{"127.0.0.1", "127.0.0.1", true},
		{"192.168.1.20", "192.168.1.20", true},
		{"192.168.1.20", "192.168.1.31", false},
	} {
		if got := own(tcp(c.local), tcp(c.remote)); got != c.want {
			t.Errorf("own(%s, %s) = %v", c.local, c.remote, got)
		}
	}
}

// Docker rewrites the sender of a connection to the device's own address to
// another address of the device.
func TestOwnTakesAnotherAddressOfTheDevice(t *testing.T) {
	home := net.ParseIP(networkAddress(t))
	if !own(&net.TCPAddr{IP: net.IPv4(198, 51, 100, 7)}, &net.TCPAddr{IP: home}) {
		t.Fatalf("%s is this device", home)
	}
}
