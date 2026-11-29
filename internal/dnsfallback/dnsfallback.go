// Package dnsfallback gets around networks whose DNS hides a site.
//
// Internet providers, routers with a family filter and ad-blocking DNS
// often answer for a streaming site with nothing, with 0.0.0.0, or with the
// address of their own block page. The site itself is still reachable.
// Lookups here go to this device's own DNS first, as always; only when that
// answer looks blocked does a public resolver, asked over HTTPS so the
// network cannot rewrite it, give the site's real address.
package dnsfallback

import (
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"golang.org/x/net/dns/dnsmessage"
)

// PublicResolvers are DNS-over-HTTPS services asked by address, so finding
// them needs no DNS of its own. They are tried in turn.
var PublicResolvers = []string{
	"https://1.1.1.1/dns-query",
	"https://8.8.8.8/dns-query",
	"https://9.9.9.9/dns-query",
	"https://1.0.0.1/dns-query",
}

// How long answers are kept.
const (
	answerTTL  = 10 * time.Minute
	blockedTTL = 30 * time.Minute
	failedTTL  = time.Minute
)

// Resolver decides where a host really is.
type Resolver struct {
	// Local is this device's own lookup.
	Local func(ctx context.Context, host string) ([]net.IP, error)
	// Public asks a public resolver.
	Public func(ctx context.Context, host string) ([]net.IP, error)

	disabled atomic.Bool

	mu      sync.Mutex
	public  map[string]answer
	blocked map[string]time.Time
}

type answer struct {
	ips     []net.IP
	expires time.Time
}

// New returns a resolver that asks the system first and PublicResolvers
// when the system's answer looks blocked.
func New() *Resolver {
	r := &Resolver{
		Local: func(ctx context.Context, host string) ([]net.IP, error) {
			addrs, err := net.DefaultResolver.LookupIPAddr(ctx, host)
			ips := make([]net.IP, 0, len(addrs))
			for _, a := range addrs {
				ips = append(ips, a.IP)
			}
			return ips, err
		},
	}
	r.Public = r.askPublic
	return r
}

var current atomic.Pointer[Resolver]

func init() { current.Store(New()) }

// Default is the resolver the app's connections use.
func Default() *Resolver { return current.Load() }

// SetDefault replaces Default and returns the one it replaced. Tests use it.
func SetDefault(r *Resolver) *Resolver { return current.Swap(r) }

// SetEnabled turns the public fallback on or off. Off, lookups are the
// system's alone.
func (r *Resolver) SetEnabled(on bool) { r.disabled.Store(!on) }

// Enabled reports whether the fallback is on.
func (r *Resolver) Enabled() bool { return !r.disabled.Load() }

// Install makes connections through rt look hosts up with r. rt must be an
// *http.Transport; anything else is left alone.
func (r *Resolver) Install(rt http.RoundTripper) {
	t, ok := rt.(*http.Transport)
	if !ok {
		return
	}
	next := t.DialContext
	if next == nil {
		next = (&net.Dialer{Timeout: 30 * time.Second, KeepAlive: 30 * time.Second}).DialContext
	}
	t.DialContext = r.Dialer(next)
}

// Install makes connections through rt look hosts up with whatever Default
// is at the time, so tests can swap it.
func Install(rt http.RoundTripper) {
	t, ok := rt.(*http.Transport)
	if !ok {
		return
	}
	next := t.DialContext
	if next == nil {
		next = (&net.Dialer{Timeout: 30 * time.Second, KeepAlive: 30 * time.Second}).DialContext
	}
	t.DialContext = func(ctx context.Context, network, address string) (net.Conn, error) {
		return Default().Dialer(next)(ctx, network, address)
	}
}

// Dialer wraps next: a host this network blocks is dialed at its public
// address instead.
func (r *Resolver) Dialer(next func(ctx context.Context, network, address string) (net.Conn, error)) func(ctx context.Context, network, address string) (net.Conn, error) {
	return func(ctx context.Context, network, address string) (net.Conn, error) {
		host, port, err := net.SplitHostPort(address)
		if err != nil || !r.Enabled() || skipHost(host) {
			return next(ctx, network, address)
		}
		if !r.isBlocked(host) {
			local, lookupErr := r.Local(ctx, host)
			if ctx.Err() != nil {
				return nil, ctx.Err()
			}
			if usable(local) {
				return next(ctx, network, address)
			}
			if lookupErr != nil && !notFound(lookupErr) {
				// The network's DNS is down, not hiding the host: the
				// public resolvers are no more reachable.
				if _, err := r.publicIPs(ctx, host); err != nil {
					return nil, lookupErr
				}
			}
		}
		ips, err := r.publicIPs(ctx, host)
		if err != nil || len(ips) == 0 {
			return next(ctx, network, address)
		}
		r.markBlocked(host)
		var last error
		for _, ip := range ordered(ips) {
			conn, err := next(ctx, network, net.JoinHostPort(ip.String(), port))
			if err == nil {
				return conn, nil
			}
			last = err
			if ctx.Err() != nil {
				break
			}
		}
		return nil, last
	}
}

// Blocked reports whether this network hides host: its DNS has no usable
// address where a public resolver has one, or a connection already found
// the network's address to be someone else's.
func (r *Resolver) Blocked(ctx context.Context, host string) bool {
	if !r.Enabled() || skipHost(host) {
		return false
	}
	if r.isBlocked(host) {
		return true
	}
	local, err := r.Local(ctx, host)
	if usable(local) || (err != nil && !notFound(err)) {
		return false
	}
	ips, err := r.publicIPs(ctx, host)
	if err != nil || len(ips) == 0 {
		return false
	}
	r.markBlocked(host)
	return true
}

// Redirected reports whether this network's DNS sends host somewhere public
// DNS does not, or nowhere where public DNS has an address. Unlike Blocked
// it compares a usable local answer too, which is how a block page shows.
func (r *Resolver) Redirected(ctx context.Context, host string) bool {
	if skipHost(host) {
		return false
	}
	public, err := r.publicIPs(ctx, host)
	if err != nil || len(public) == 0 {
		return false
	}
	local, err := r.Local(ctx, host)
	if err != nil || !usable(local) {
		return err == nil || notFound(err)
	}
	for _, ip := range local {
		if slices.ContainsFunc(public, ip.Equal) {
			return false
		}
	}
	return true
}

// Transport retries a request once at the host's public address when the
// network's answer led to a certificate for another site, as a provider's
// block page gives.
type Transport struct {
	Base     http.RoundTripper
	Resolver *Resolver
}

func (t *Transport) RoundTrip(req *http.Request) (*http.Response, error) {
	base := t.Base
	if base == nil {
		base = http.DefaultTransport
	}
	resp, err := base.RoundTrip(req)
	r := t.Resolver
	if r == nil {
		r = Default()
	}
	if err == nil || !IsCertificateError(err) || !r.Enabled() || req.Body != nil && req.Body != http.NoBody && req.GetBody == nil {
		return resp, err
	}
	host := req.URL.Hostname()
	if skipHost(host) || r.isBlocked(host) || !r.Redirected(req.Context(), host) {
		return resp, err
	}
	r.markBlocked(host)
	if ci, ok := base.(interface{ CloseIdleConnections() }); ok {
		ci.CloseIdleConnections()
	}
	retry := req.Clone(req.Context())
	if req.GetBody != nil {
		if retry.Body, err = req.GetBody(); err != nil {
			return nil, err
		}
	}
	return base.RoundTrip(retry)
}

// IsCertificateError reports whether err is a TLS certificate problem.
func IsCertificateError(err error) bool {
	var hostname x509.HostnameError
	var unknown x509.UnknownAuthorityError
	var invalid x509.CertificateInvalidError
	var verify *tls.CertificateVerificationError
	return errors.As(err, &hostname) || errors.As(err, &unknown) ||
		errors.As(err, &invalid) || errors.As(err, &verify)
}

// BlockedHosts counts the hosts this network was found to hide in the last
// half hour.
func (r *Resolver) BlockedHosts() int {
	r.mu.Lock()
	defer r.mu.Unlock()
	n := 0
	for _, until := range r.blocked {
		if time.Now().Before(until) {
			n++
		}
	}
	return n
}

func (r *Resolver) isBlocked(host string) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	until, ok := r.blocked[host]
	return ok && time.Now().Before(until)
}

func (r *Resolver) markBlocked(host string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.blocked == nil {
		r.blocked = make(map[string]time.Time)
	}
	r.blocked[host] = time.Now().Add(blockedTTL)
}

// publicIPs is the public answer for host, cached.
func (r *Resolver) publicIPs(ctx context.Context, host string) ([]net.IP, error) {
	r.mu.Lock()
	if a, ok := r.public[host]; ok && time.Now().Before(a.expires) {
		r.mu.Unlock()
		if len(a.ips) == 0 {
			return nil, errNoAnswer
		}
		return a.ips, nil
	}
	r.mu.Unlock()
	ips, err := r.Public(ctx, host)
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	ttl := answerTTL
	if err != nil || len(ips) == 0 {
		ips, ttl = nil, failedTTL
	}
	r.mu.Lock()
	if r.public == nil {
		r.public = make(map[string]answer)
	}
	r.public[host] = answer{ips: ips, expires: time.Now().Add(ttl)}
	r.mu.Unlock()
	if err == nil && len(ips) == 0 {
		err = errNoAnswer
	}
	return ips, err
}

var errNoAnswer = errors.New("dnsfallback: no public answer")

// dohClient asks the public resolvers. Its own transport dials addresses
// only, so it never comes back here.
var dohClient = &http.Client{
	Timeout: 6 * time.Second,
	Transport: &http.Transport{
		Proxy:               http.ProxyFromEnvironment,
		DialContext:         (&net.Dialer{Timeout: 4 * time.Second}).DialContext,
		TLSHandshakeTimeout: 4 * time.Second,
		ForceAttemptHTTP2:   true,
		MaxIdleConns:        4,
		IdleConnTimeout:     time.Minute,
	},
}

// SetRoots makes the public resolvers' certificates check against pool, for
// systems whose own store Go cannot read.
func SetRoots(pool *x509.CertPool) {
	if t, ok := dohClient.Transport.(*http.Transport); ok {
		t.TLSClientConfig = &tls.Config{RootCAs: pool}
	}
}

func (r *Resolver) askPublic(ctx context.Context, host string) ([]net.IP, error) {
	var last error
	for _, server := range PublicResolvers {
		ips, err := lookupDoH(ctx, server, host)
		if err == nil {
			return ips, nil
		}
		last = err
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
	}
	return nil, last
}

// lookupDoH asks server for host's IPv4 and IPv6 addresses (RFC 8484).
func lookupDoH(ctx context.Context, server, host string) ([]net.IP, error) {
	type result struct {
		ips []net.IP
		err error
	}
	kinds := []dnsmessage.Type{dnsmessage.TypeA, dnsmessage.TypeAAAA}
	results := make(chan result, len(kinds))
	for _, kind := range kinds {
		go func() {
			ips, err := queryDoH(ctx, server, host, kind)
			results <- result{ips, err}
		}()
	}
	var ips []net.IP
	var errs []error
	for range kinds {
		r := <-results
		ips = append(ips, r.ips...)
		if r.err != nil {
			errs = append(errs, r.err)
		}
	}
	if len(errs) == len(kinds) {
		return nil, errs[0]
	}
	return ips, nil
}

func queryDoH(ctx context.Context, server, host string, kind dnsmessage.Type) ([]net.IP, error) {
	name, err := dnsmessage.NewName(strings.TrimSuffix(host, ".") + ".")
	if err != nil {
		return nil, err
	}
	b := dnsmessage.NewBuilder(nil, dnsmessage.Header{RecursionDesired: true})
	b.EnableCompression()
	if err := b.StartQuestions(); err != nil {
		return nil, err
	}
	if err := b.Question(dnsmessage.Question{Name: name, Type: kind, Class: dnsmessage.ClassINET}); err != nil {
		return nil, err
	}
	msg, err := b.Finish()
	if err != nil {
		return nil, err
	}
	u := server + "?dns=" + base64.RawURLEncoding.EncodeToString(msg)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/dns-message")
	resp, err := dohClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("dnsfallback: %s answered %s", hostOf(server), resp.Status)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, 64<<10))
	if err != nil {
		return nil, err
	}
	return parseAnswer(body)
}

func parseAnswer(body []byte) ([]net.IP, error) {
	var p dnsmessage.Parser
	header, err := p.Start(body)
	if err != nil {
		return nil, err
	}
	if header.RCode == dnsmessage.RCodeNameError {
		return nil, nil
	}
	if header.RCode != dnsmessage.RCodeSuccess {
		return nil, fmt.Errorf("dnsfallback: answer code %v", header.RCode)
	}
	if err := p.SkipAllQuestions(); err != nil {
		return nil, err
	}
	var ips []net.IP
	for {
		h, err := p.AnswerHeader()
		if errors.Is(err, dnsmessage.ErrSectionDone) {
			break
		}
		if err != nil {
			return nil, err
		}
		switch h.Type {
		case dnsmessage.TypeA:
			a, err := p.AResource()
			if err != nil {
				return nil, err
			}
			ips = append(ips, net.IP(bytes.Clone(a.A[:])))
		case dnsmessage.TypeAAAA:
			a, err := p.AAAAResource()
			if err != nil {
				return nil, err
			}
			ips = append(ips, net.IP(bytes.Clone(a.AAAA[:])))
		default:
			if err := p.SkipAnswer(); err != nil {
				return nil, err
			}
		}
	}
	return slices.DeleteFunc(ips, func(ip net.IP) bool { return !routable(ip) }), nil
}

// usable reports whether a lookup gave at least one address a site could
// be at. Blocking DNS answers 0.0.0.0, ::, or a loopback address.
func usable(ips []net.IP) bool { return slices.ContainsFunc(ips, routable) }

func routable(ip net.IP) bool {
	return ip != nil && !ip.IsUnspecified() && !ip.IsLoopback()
}

func notFound(err error) bool {
	var dns *net.DNSError
	return errors.As(err, &dns) && (dns.IsNotFound || strings.Contains(dns.Err, "no such host"))
}

// skipHost leaves addresses, this device, names that only the local network
// knows and names reserved for tests and examples to the system.
func skipHost(host string) bool {
	host = strings.ToLower(strings.TrimSuffix(host, "."))
	if host == "" || net.ParseIP(host) != nil || host == "localhost" || !strings.Contains(host, ".") {
		return true
	}
	for _, suffix := range []string{".local", ".lan", ".home", ".internal", ".localhost", ".home.arpa", ".invalid", ".test", ".example", ".example.com", ".example.net", ".example.org"} {
		if strings.HasSuffix(host, suffix) {
			return true
		}
	}
	return false
}

// ordered puts IPv4 first: many home networks have no working IPv6 route.
func ordered(ips []net.IP) []net.IP {
	out := slices.Clone(ips)
	slices.SortStableFunc(out, func(a, b net.IP) int {
		a4, b4 := a.To4() != nil, b.To4() != nil
		switch {
		case a4 && !b4:
			return -1
		case b4 && !a4:
			return 1
		}
		return 0
	})
	return out
}

func hostOf(server string) string {
	u, err := url.Parse(server)
	if err != nil {
		return "resolver"
	}
	return u.Host
}
