package androidtv

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/thexykril/otakase/internal/adb"
)

// pretendTV answers like an Android TV: the remote service, the name, and the
// developer connection in both of its kinds.
type pretendTV struct {
	t           *testing.T
	certificate tls.Certificate
	about       *httptest.Server
	remote      net.Listener
	// plain is where USB debugging opens a port, once it does.
	plain string
	doors sync.WaitGroup

	mu sync.Mutex
	// open holds the listeners that a switch on the TV opened, by name.
	open map[string]net.Listener
	// silent is set for a home whose Wi-Fi swallows announcements.
	silent bool
	code   string
	// knows is set once the TV lets this device in.
	knows bool
	// asked holds a channel for the answer to each question on the TV.
	asked []chan bool
	sdk   string
	// answers are what the TV says to the app, one after another.
	answers  []string
	app      []byte
	commands []string
}

func newPretendTV(t *testing.T) *pretendTV {
	tv := &pretendTV{t: t, open: map[string]net.Listener{}, sdk: "31", code: "123456"}
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	made := &x509.Certificate{
		SerialNumber: big.NewInt(1), NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour),
		Subject: pkix.Name{CommonName: "atvremote/BRAVIA_VU2/BRAVIA_VU2/BRAVIA 4K VH2/AA:BB:CC:DD:EE:FF"},
	}
	der, err := x509.CreateCertificate(rand.Reader, made, made, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	tv.certificate = tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}
	tv.about = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/setup/eureka_info" {
			http.NotFound(w, r)
			return
		}
		io.WriteString(w, `{"device_info":{"manufacturer":"Sony","model_name":"BRAVIA 4K VH2"},"name":"Living room TV"}`)
	}))
	tv.remote = tv.listen("127.0.0.1:0", func(conn net.Conn) { tls.Server(conn, tv.config()).Handshake() })
	spare := tv.listen("127.0.0.1:0", func(net.Conn) {})
	tv.plain = spare.Addr().String()
	spare.Close()
	t.Cleanup(func() {
		tv.about.Close()
		tv.remote.Close()
		for _, name := range []string{"plain", "connect", "pair"} {
			tv.shut(name)
		}
		tv.with(func() {
			for _, question := range tv.asked {
				close(question)
			}
		})
		tv.doors.Wait()
	})
	return tv
}

func (tv *pretendTV) config() *tls.Config {
	return &tls.Config{
		MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{tv.certificate}, ClientAuth: tls.RequestClientCert,
	}
}

func (tv *pretendTV) listen(at string, serve func(net.Conn)) net.Listener {
	ln, err := net.Listen("tcp", at)
	if err != nil {
		tv.t.Fatal(err)
	}
	tv.doors.Go(func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			tv.doors.Go(func() {
				defer conn.Close()
				serve(conn)
			})
		}
	})
	return ln
}

// with changes the TV, or reads it, without racing its servers.
func (tv *pretendTV) with(do func()) {
	tv.mu.Lock()
	defer tv.mu.Unlock()
	do()
}

// usb switches USB debugging on, on a TV that opens a port for that.
func (tv *pretendTV) usb() {
	ln := tv.listen(tv.plain, tv.servePlain)
	tv.with(func() { tv.open["plain"] = ln })
}

// wireless switches Wireless debugging on.
func (tv *pretendTV) wireless() {
	ln := tv.listen("127.0.0.1:0", tv.serveSecure)
	tv.with(func() { tv.open["connect"] = ln })
}

// window opens the one with the six digits.
func (tv *pretendTV) window() {
	ln := tv.listen("127.0.0.1:0", tv.servePair)
	tv.with(func() { tv.open["pair"] = ln })
}

func (tv *pretendTV) shut(name string) {
	tv.with(func() {
		if tv.open[name] != nil {
			tv.open[name].Close()
			delete(tv.open, name)
		}
	})
}

func portOf(address string) int {
	if at, err := url.Parse(address); err == nil && at.Host != "" {
		address = at.Host
	}
	_, port, _ := net.SplitHostPort(address)
	n, _ := strconv.Atoi(port)
	return n
}

func (tv *pretendTV) places() Places {
	return Places{
		Remote: portOf(tv.remote.Addr().String()), About: portOf(tv.about.URL), Developer: portOf(tv.plain),
		Announced: func(ctx context.Context, service string) map[string]int {
			sleep(ctx, 5*time.Millisecond)
			tv.mu.Lock()
			defer tv.mu.Unlock()
			at := tv.open[map[string]string{serviceConnect: "connect", servicePair: "pair"}[service]]
			if at == nil || tv.silent {
				return nil
			}
			return map[string]int{"127.0.0.1": portOf(at.Addr().String())}
		},
		Scan: func(context.Context, string) []int {
			tv.mu.Lock()
			defer tv.mu.Unlock()
			ports := []int{portOf(tv.remote.Addr().String())}
			for _, name := range []string{"connect", "pair"} {
				if at := tv.open[name]; at != nil {
					ports = append(ports, portOf(at.Addr().String()))
				}
			}
			return ports
		},
	}
}

func (tv *pretendTV) servePair(conn net.Conn) {
	secured := tls.Server(conn, tv.config())
	if secured.Handshake() != nil {
		return
	}
	var code string
	tv.with(func() { code = tv.code })
	right := adb.AnswerPair(secured, code) == nil
	tv.shut("pair")
	tv.with(func() { tv.knows = tv.knows || right })
}

func (tv *pretendTV) serveSecure(conn net.Conn) {
	d := adb.NewConn(conn, 256<<10)
	if f, err := d.Receive(); err != nil || f.Command != adb.CmdConnect {
		return
	}
	d.Send(adb.Frame{Command: adb.CmdStartTLS, Arg0: 0x01000000})
	if f, err := d.Receive(); err != nil || f.Command != adb.CmdStartTLS {
		return
	}
	secured := tls.Server(conn, tv.config())
	if secured.Handshake() != nil {
		return
	}
	var knows bool
	tv.with(func() { knows = tv.knows })
	if knows {
		tv.serve(secured)
	}
}

func (tv *pretendTV) servePlain(conn net.Conn) {
	d := adb.NewConn(conn, 256<<10)
	if f, err := d.Receive(); err != nil || f.Command != adb.CmdConnect {
		return
	}
	token := adb.Frame{Command: adb.CmdAuth, Arg0: adb.Token, Data: bytes.Repeat([]byte{7}, 20)}
	d.Send(token)
	if f, err := d.Receive(); err != nil || f.Arg0 != adb.Signature {
		return
	}
	var knows bool
	tv.with(func() { knows = tv.knows })
	if !knows {
		d.Send(token)
		if f, err := d.Receive(); err != nil || f.Arg0 != adb.PublicKey {
			return
		}
		question := make(chan bool, 1)
		tv.with(func() { tv.asked = append(tv.asked, question) })
		// A no is silent, and so is an empty room.
		if !<-question {
			return
		}
		tv.with(func() { tv.knows = true })
	}
	tv.serve(conn)
}

// serve runs what this device asks for once it is in.
func (tv *pretendTV) serve(conn net.Conn) {
	d := adb.NewConn(conn, 256<<10)
	d.Send(adb.Frame{Command: adb.CmdConnect, Arg0: 0x01000000, Arg1: 256 << 10, Data: []byte("device::ro.product.model=BRAVIA 4K VH2;")})
	for {
		f, err := d.Receive()
		if err != nil {
			return
		}
		if f.Command != adb.CmdOpen {
			continue
		}
		s, err := d.Answer(f)
		if err != nil {
			return
		}
		service := strings.TrimSuffix(string(f.Data), "\x00")
		tv.with(func() { tv.commands = append(tv.commands, service) })
		var size int
		switch {
		case service == "shell:getprop ro.build.version.sdk":
			var sdk string
			tv.with(func() { sdk = tv.sdk })
			io.WriteString(s, sdk+"\n")
		case service == "shell:pm uninstall com.xyverion.otakase":
			io.WriteString(s, "Success\n")
		case strings.HasPrefix(service, "exec:"):
			if _, err := fmt.Sscanf(service, "exec:cmd package install -r -S %d", &size); err != nil {
				tv.t.Errorf("the TV cannot read %q", service)
			}
			tv.takeApp(s, size)
		}
		s.Close()
	}
}

func (tv *pretendTV) takeApp(s *adb.Stream, size int) {
	answer := "Success\n"
	tv.with(func() {
		if len(tv.answers) > 0 {
			answer, tv.answers = tv.answers[0], tv.answers[1:]
		}
	})
	if early, ok := strings.CutPrefix(answer, "early "); ok {
		io.WriteString(s, early)
		return
	}
	app := make([]byte, size)
	if _, err := io.ReadFull(s, app); err != nil {
		tv.t.Errorf("the app broke off: %v", err)
		return
	}
	tv.with(func() { tv.app = app })
	io.WriteString(s, answer)
}
