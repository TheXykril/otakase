// Package samsungtv puts the Otakase app on a Samsung TV in the same home:
// it finds the TV, works its remote, gets the certificate that Samsung asks
// for, signs the app for that one TV and installs it.
//
// How the TV and Samsung's certificate service want to be spoken to was
// learned from Apps2Samsung (GPL-3.0) and tizen-sdb (MIT),
// https://github.com/Apps2Samsung/Apps2Samsung and
// https://github.com/PatrickSt1991/tizen-sdb.
package samsungtv

import (
	"context"
	"encoding/json"
	"errors"
	"html"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/thexykril/otakase/internal/homenet"
)

// Places is where a TV and Samsung's certificate service answer. Tests put a
// pretend TV and a pretend service there.
type Places struct {
	// API tells what TV this is, over plain HTTP.
	API int
	// Remote and SecureRemote take the keys of a remote.
	Remote, SecureRemote int
	// Developer takes apps, once Developer Mode is on.
	Developer int
	// SignIn is the port on this device that Samsung's sign-in page answers
	// to.
	SignIn int
	// Certificates is the certificate service's address.
	Certificates string
}

// Samsung is where every real TV answers.
var Samsung = Places{
	API: 8001, Remote: 8001, SecureRemote: 8002, Developer: 26101, SignIn: 4794,
	Certificates: "https://svdca.samsungqbe.com/apis/v3",
}

// oldestYear is the first year of TVs that run the app (Tizen 6.0).
const oldestYear = 2021

// TV is what a TV says about itself.
type TV struct {
	Address string `json:"address"`
	Name    string `json:"name"`
	Model   string `json:"model"`
	// Year is the year of the model, or 0 when the TV does not say.
	Year int `json:"year"`
	// TooOld is set for a TV that cannot run the app.
	TooOld bool `json:"too_old"`

	// id stays the same when the TV's address changes.
	id string
	// secure is set for a TV that wants the remote over TLS.
	secure bool
	// developer and host are Developer Mode's switch and the address typed
	// in there.
	developer bool
	host      string
	// standby is set for a TV that is off but still answers.
	standby bool
}

// flexible reads a value that some TVs send as text and others as a number
// or a switch.
type flexible string

func (f *flexible) UnmarshalJSON(b []byte) error {
	var text string
	if json.Unmarshal(b, &text) == nil {
		*f = flexible(text)
	} else if s := string(b); s != "null" {
		*f = flexible(s)
	}
	return nil
}

func (f flexible) on() bool { return f == "1" || strings.EqualFold(string(f), "true") }

// Read asks the machine at address whether it is a Samsung TV, and which.
func (p Places) Read(ctx context.Context, address string) (TV, error) {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://"+p.at(address, p.API)+"/api/v2/", nil)
	if err != nil {
		return TV{}, err
	}
	// A connection of its own: the TV restarts between two of these.
	client := &http.Client{Transport: &http.Transport{DisableKeepAlives: true}}
	resp, err := client.Do(req)
	if err != nil {
		return TV{}, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 256<<10))
	if err != nil {
		return TV{}, err
	}
	var answer struct {
		Device *struct {
			ID            flexible `json:"id"`
			DUID          flexible `json:"duid"`
			Name          flexible `json:"name"`
			ModelName     flexible `json:"modelName"`
			Model         flexible `json:"model"`
			Type          flexible `json:"type"`
			OS            flexible `json:"OS"`
			TokenAuth     flexible `json:"TokenAuthSupport"`
			DeveloperMode flexible `json:"developerMode"`
			DeveloperIP   flexible `json:"developerIP"`
			Power         flexible `json:"PowerState"`
		} `json:"device"`
	}
	if json.Unmarshal(body, &answer) != nil || answer.Device == nil {
		return TV{}, errors.New("not a Samsung TV")
	}
	d := answer.Device
	if !strings.Contains(string(d.Type), "Samsung") && !strings.EqualFold(string(d.OS), "Tizen") {
		return TV{}, errors.New("not a Samsung TV")
	}
	tv := TV{
		Address:   address,
		Name:      cleanName(html.UnescapeString(string(d.Name))),
		Model:     string(d.ModelName),
		Year:      modelYear(string(d.Model)),
		id:        string(d.DUID),
		secure:    d.TokenAuth.on(),
		developer: d.DeveloperMode.on(),
		host:      strings.TrimSpace(string(d.DeveloperIP)),
		standby:   strings.EqualFold(string(d.Power), "standby"),
	}
	if tv.id == "" {
		tv.id = string(d.ID)
	}
	tv.TooOld = tv.Year != 0 && tv.Year < oldestYear
	return tv, nil
}

// cleanName drops the "[TV] " Samsung puts before the name.
func cleanName(name string) string {
	return strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(name), "[TV]"))
}

// modelYear reads the year off a model such as "24_PONTUSM_QTV_8K".
func modelYear(model string) int {
	year, _, found := strings.Cut(model, "_")
	n, err := strconv.Atoi(year)
	if !found || err != nil || n < 10 || n > 99 {
		return 0
	}
	return 2000 + n
}

func (p Places) at(address string, port int) string {
	return net.JoinHostPort(address, strconv.Itoa(port))
}

// Find reads the Samsung TVs among addresses.
func (p Places) Find(ctx context.Context, addresses []string) []TV {
	return homenet.Each(addresses, func(address string) (TV, bool) {
		if !homenet.Open(ctx, address, p.API, 1200*time.Millisecond) {
			return TV{}, false
		}
		tv, err := p.Read(ctx, address)
		return tv, err == nil
	})
}
