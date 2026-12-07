package dnsfallback

import (
	"context"
	"crypto/tls"
	"encoding/base64"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"golang.org/x/net/dns/dnsmessage"
)

func fake(local []net.IP, localErr error, public []net.IP) *Resolver {
	r := New()
	r.Local = func(context.Context, string) ([]net.IP, error) { return local, localErr }
	r.Public = func(context.Context, string) ([]net.IP, error) { return public, nil }
	return r
}

var certErr error = &tls.CertificateVerificationError{Err: errors.New("certificate is valid for blockpage.example")}

var notFoundErr = &net.DNSError{Err: "no such host", Name: "blocked-site.net", IsNotFound: true}

// A host this network's DNS hides is dialed at the address public DNS
// gives, for every way of hiding it.
func TestDialerUsesPublicAddressWhenHidden(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, "ok "+r.Host)
	}))
	defer server.Close()
	_, port, _ := net.SplitHostPort(server.Listener.Addr().String())
	for name, local := range map[string]struct {
		ips []net.IP
		err error
	}{
		"not found":    {nil, notFoundErr},
		"no addresses": {nil, nil},
		"zeros":        {[]net.IP{net.IPv4zero, net.IPv6unspecified}, nil},
		"loopback":     {[]net.IP{net.ParseIP("127.0.0.1")}, nil},
	} {
		t.Run(name, func(t *testing.T) {
			// The real server listens on loopback; public DNS "has" it there.
			r := fake(local.ips, local.err, []net.IP{net.ParseIP("127.0.0.1")})
			transport := &http.Transport{}
			r.Install(transport)
			resp, err := (&http.Client{Transport: transport}).Get("http://blocked-site.net:" + port + "/")
			if err != nil {
				t.Fatal(err)
			}
			body, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			if string(body) != "ok blocked-site.net:"+port {
				t.Fatalf("body %q", body)
			}
			if !r.Blocked(context.Background(), "blocked-site.net") {
				t.Fatal("not remembered as blocked")
			}
		})
	}
}

// A normal answer, an address, a local name or a turned-off fallback leaves
// the dial as it was.
func TestDialerLeavesNormalHostsAlone(t *testing.T) {
	for name, c := range map[string]struct {
		r       *Resolver
		address string
	}{
		"normal answer": {fake([]net.IP{net.ParseIP("104.21.1.1")}, nil, []net.IP{net.ParseIP("172.67.1.1")}), "blocked-site.net:443"},
		"address":       {fake(nil, notFoundErr, []net.IP{net.ParseIP("172.67.1.1")}), "192.168.0.112:8009"},
		"local name":    {fake(nil, notFoundErr, []net.IP{net.ParseIP("172.67.1.1")}), "tv.local:8009"},
		"no public":     {fake(nil, notFoundErr, nil), "blocked-site.net:443"},
		"turned off": {func() *Resolver {
			r := fake(nil, notFoundErr, []net.IP{net.ParseIP("172.67.1.1")})
			r.SetEnabled(false)
			return r
		}(), "blocked-site.net:443"},
	} {
		t.Run(name, func(t *testing.T) {
			var dialed []string
			dial := c.r.Dialer(func(_ context.Context, _, address string) (net.Conn, error) {
				dialed = append(dialed, address)
				return nil, errors.New("stop")
			})
			dial(context.Background(), "tcp", c.address)
			if len(dialed) != 1 || dialed[0] != c.address {
				t.Fatalf("dialed %v, want %s", dialed, c.address)
			}
		})
	}
}

// A down network DNS that public DNS can't reach either keeps the system's
// own error, so the app says the network is down rather than blocked.
func TestDialerKeepsSystemErrorWhenOffline(t *testing.T) {
	r := New()
	offline := &net.DNSError{Err: "server misbehaving", Name: "blocked-site.net", IsTemporary: true}
	r.Local = func(context.Context, string) ([]net.IP, error) { return nil, offline }
	r.Public = func(context.Context, string) ([]net.IP, error) { return nil, errors.New("unreachable") }
	dial := r.Dialer(func(context.Context, string, string) (net.Conn, error) {
		t.Fatal("dialed")
		return nil, nil
	})
	if _, err := dial(context.Background(), "tcp", "blocked-site.net:443"); !errors.Is(err, offline) {
		t.Fatalf("err %v", err)
	}
}

type steps struct {
	calls     []string
	responses []error
}

func (s *steps) RoundTrip(req *http.Request) (*http.Response, error) {
	s.calls = append(s.calls, req.URL.String())
	err := s.responses[0]
	s.responses = s.responses[1:]
	if err != nil {
		return nil, &url.Error{Op: "Get", URL: req.URL.String(), Err: err}
	}
	return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader("")), Request: req}, nil
}

// A block page's certificate makes the request go again at the public
// address; a certificate problem the public answer shares does not.
func TestTransportRetriesBlockPage(t *testing.T) {
	blockPage := fake([]net.IP{net.ParseIP("94.140.14.35")}, nil, []net.IP{net.ParseIP("186.2.163.20")})
	base := &steps{responses: []error{certErr, nil}}
	resp, err := (&Transport{Base: base, Resolver: blockPage}).RoundTrip(httptest.NewRequest("GET", "https://blocked-site.net/", nil))
	if err != nil || resp.StatusCode != 200 || len(base.calls) != 2 {
		t.Fatalf("resp %v err %v calls %v", resp, err, base.calls)
	}
	if !blockPage.Blocked(context.Background(), "blocked-site.net") {
		t.Fatal("not remembered as blocked")
	}

	same := fake([]net.IP{net.ParseIP("186.2.163.20")}, nil, []net.IP{net.ParseIP("186.2.163.20")})
	base = &steps{responses: []error{certErr}}
	if _, err := (&Transport{Base: base, Resolver: same}).RoundTrip(httptest.NewRequest("GET", "https://blocked-site.net/", nil)); err == nil || len(base.calls) != 1 {
		t.Fatalf("err %v calls %v", err, base.calls)
	}
}

func TestRedirected(t *testing.T) {
	public := []net.IP{net.ParseIP("104.21.85.110")}
	for name, c := range map[string]struct {
		r    *Resolver
		host string
		want bool
	}{
		"block page":   {fake([]net.IP{net.ParseIP("10.0.0.1")}, nil, public), "blocked-site.net", true},
		"same":         {fake(public, nil, public), "blocked-site.net", false},
		"hidden":       {fake(nil, notFoundErr, public), "blocked-site.net", true},
		"no public":    {fake([]net.IP{net.ParseIP("10.0.0.1")}, nil, nil), "blocked-site.net", false},
		"address":      {fake([]net.IP{net.ParseIP("10.0.0.1")}, nil, public), "176.97.124.32", false},
		"network down": {fake(nil, &net.DNSError{Err: "timeout", IsTimeout: true}, public), "blocked-site.net", false},
	} {
		if got := c.r.Redirected(context.Background(), c.host); got != c.want {
			t.Errorf("%s: %v, want %v", name, got, c.want)
		}
	}
}

// The DNS-over-HTTPS answer is read for its addresses; a blocking public
// answer of 0.0.0.0 counts as none.
func TestLookupDoH(t *testing.T) {
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Accept") != "application/dns-message" {
			t.Errorf("accept %q", r.Header.Get("Accept"))
		}
		raw, err := decodeQuery(r.URL.Query().Get("dns"))
		if err != nil {
			t.Error(err)
			return
		}
		var q dnsmessage.Message
		if err := q.Unpack(raw); err != nil {
			t.Error(err)
			return
		}
		b := dnsmessage.NewBuilder(nil, dnsmessage.Header{ID: q.ID, Response: true})
		b.StartQuestions()
		b.Question(q.Questions[0])
		b.StartAnswers()
		h := dnsmessage.ResourceHeader{Name: q.Questions[0].Name, Class: dnsmessage.ClassINET, TTL: 60}
		if q.Questions[0].Type == dnsmessage.TypeA {
			b.AResource(h, dnsmessage.AResource{A: [4]byte{104, 21, 85, 110}})
			b.AResource(h, dnsmessage.AResource{A: [4]byte{0, 0, 0, 0}})
		} else {
			b.AAAAResource(h, dnsmessage.AAAAResource{AAAA: [16]byte{0x26, 0x06, 0x47, 0x00, 15: 1}})
		}
		out, _ := b.Finish()
		w.Header().Set("Content-Type", "application/dns-message")
		w.Write(out)
	}))
	defer server.Close()
	old := dohClient
	dohClient = server.Client()
	defer func() { dohClient = old }()

	ips, err := lookupDoH(context.Background(), server.URL+"/dns-query", "blocked-site.net")
	if err != nil {
		t.Fatal(err)
	}
	got := []string{}
	for _, ip := range ordered(ips) {
		got = append(got, ip.String())
	}
	if strings.Join(got, ",") != "104.21.85.110,2606:4700::1" {
		t.Fatalf("ips %v", got)
	}
}

func decodeQuery(s string) ([]byte, error) {
	return base64.RawURLEncoding.DecodeString(s)
}
