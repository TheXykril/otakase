// Package androidtv puts the Otakase app on an Android TV in the same home:
// it finds the TV, gets its developer connection opened with the help of the
// person, and sends it the app.
package androidtv

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/grandcat/zeroconf"

	"github.com/thexykril/otakase/internal/adb"
	"github.com/thexykril/otakase/internal/cast"
	"github.com/thexykril/otakase/internal/homenet"
)

// Places is where a TV answers. Tests put a pretend TV there.
type Places struct {
	// Remote is the port of the service behind phone remotes, which every
	// Android TV has. Its certificate names the model.
	Remote int
	// About tells the TV's name, on TVs that take casts.
	About int
	// Developer is where the developer connection opens on most TVs.
	Developer int
	// Announced lists where a TV says that it offers a service, by mDNS.
	Announced func(ctx context.Context, service string) map[string]int
	// Scan lists the TV's open ports, for homes whose Wi-Fi swallows what the
	// TV announces.
	Scan func(ctx context.Context, address string) []int
}

// Android is where every real TV answers.
var Android = Places{Remote: 6466, About: 8008, Developer: 5555, Announced: announced, Scan: scan}

// The services of the developer connection over TLS. The first is there while
// Wireless debugging is on, the second while the TV shows six digits.
const (
	serviceConnect = "_adb-tls-connect._tcp"
	servicePair    = "_adb-tls-pairing._tcp"
)

// TV is what a TV says about itself.
type TV struct {
	Address string `json:"address"`
	Name    string `json:"name"`
	Model   string `json:"model"`
	Maker   string `json:"maker"`
}

// Read asks the machine at address whether it is an Android TV, and which.
func (p Places) Read(ctx context.Context, address string) (TV, error) {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	tv := TV{Address: address}
	model, err := p.model(ctx, address)
	if err != nil {
		// Boxes without Google's services still take apps.
		if !adb.Speaks(ctx, p.at(address, p.Developer)) {
			return TV{}, errors.New("not an Android TV")
		}
	}
	tv.Model = model
	about, err := p.about(ctx, address)
	if err == nil {
		tv.Name, tv.Maker = about.Name, about.Device.Maker
		if about.Device.Model != "" {
			tv.Model = about.Device.Model
		}
	}
	if tv.Name == "" {
		tv.Name = tv.Model
	}
	return tv, nil
}

// model reads the TV's model off the certificate of its remote service, whose
// name looks like "atvremote/darcy/darcy/SHIELD Android TV/AA:BB:CC:DD:EE:FF".
func (p Places) model(ctx context.Context, address string) (string, error) {
	dialer := tls.Dialer{
		NetDialer: &net.Dialer{Timeout: 3 * time.Second},
		// Only the name in it matters, and the TV made it up by itself.
		Config: &tls.Config{InsecureSkipVerify: true},
	}
	conn, err := dialer.DialContext(ctx, "tcp", p.at(address, p.Remote))
	if err != nil {
		return "", err
	}
	defer conn.Close()
	certificates := conn.(*tls.Conn).ConnectionState().PeerCertificates
	if len(certificates) == 0 {
		return "", errors.New("the TV showed no certificate")
	}
	subject := certificates[0].Subject
	for _, name := range []string{subject.CommonName, subject.String()} {
		if _, about, ok := strings.Cut(name, "atvremote/"); ok {
			if parts := strings.Split(about, "/"); len(parts) > 1 {
				return strings.TrimSpace(parts[len(parts)-2]), nil
			}
			return "", nil
		}
	}
	return "", errors.New("not an Android TV's remote service")
}

type about struct {
	Name   string `json:"name"`
	Device struct {
		Maker string `json:"manufacturer"`
		Model string `json:"model_name"`
	} `json:"device_info"`
}

func (p Places) about(ctx context.Context, address string) (about, error) {
	var a about
	req, err := http.NewRequestWithContext(ctx, http.MethodGet,
		"http://"+p.at(address, p.About)+"/setup/eureka_info?params=name,device_info", nil)
	if err != nil {
		return a, err
	}
	client := &http.Client{Timeout: 3 * time.Second, Transport: &http.Transport{DisableKeepAlives: true}}
	resp, err := client.Do(req)
	if err != nil {
		return a, err
	}
	defer resp.Body.Close()
	err = json.NewDecoder(io.LimitReader(resp.Body, 256<<10)).Decode(&a)
	return a, err
}

func (p Places) at(address string, port int) string {
	return net.JoinHostPort(address, strconv.Itoa(port))
}

// Find reads the Android TVs among addresses.
func (p Places) Find(ctx context.Context, addresses []string) []TV {
	return homenet.Each(addresses, func(address string) (TV, bool) {
		if !p.here(ctx, address) {
			return TV{}, false
		}
		tv, err := p.Read(ctx, address)
		return tv, err == nil
	})
}

// here reports whether the machine at address may be an Android TV, quickly.
func (p Places) here(ctx context.Context, address string) bool {
	answers := make(chan bool, 2)
	for _, port := range []int{p.Remote, p.Developer} {
		go func() { answers <- homenet.Open(ctx, address, port, 1200*time.Millisecond) }()
	}
	return <-answers || <-answers
}

// announced listens a few seconds for who offers service, and at which port.
func announced(ctx context.Context, service string) map[string]int {
	ctx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	found := map[string]int{}
	resolver, err := zeroconf.NewResolver(cast.MDNSOptions()...)
	if err != nil {
		return found
	}
	entries := make(chan *zeroconf.ServiceEntry)
	var wait sync.WaitGroup
	wait.Go(func() {
		for entry := range entries {
			for _, ip := range entry.AddrIPv4 {
				found[ip.String()] = entry.Port
			}
		}
	})
	if err := resolver.Browse(ctx, service, "local.", entries); err != nil {
		cast.Log("tv: " + err.Error())
	}
	// The resolver closes entries, after an error too.
	wait.Wait()
	return found
}

// scan tries every port that Android gives to its developer connection.
func scan(ctx context.Context, address string) []int {
	const first, last = 30000, 61000
	var (
		mu    sync.Mutex
		found []int
		wait  sync.WaitGroup
		next  = make(chan int)
	)
	for range 400 {
		wait.Go(func() {
			for port := range next {
				if homenet.Open(ctx, address, port, 700*time.Millisecond) {
					mu.Lock()
					found = append(found, port)
					mu.Unlock()
				}
			}
		})
	}
	for port := first; port < last && ctx.Err() == nil; port++ {
		next <- port
	}
	close(next)
	wait.Wait()
	slices.Sort(found)
	return found
}
