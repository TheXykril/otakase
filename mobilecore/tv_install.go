package mobilecore

import (
	"cmp"
	"context"
	"errors"
	"net/netip"
	"path/filepath"
	"slices"
	"sync"

	"github.com/thexykril/otakase/internal/androidtv"
	"github.com/thexykril/otakase/internal/cast"
	"github.com/thexykril/otakase/internal/homenet"
	"github.com/thexykril/otakase/internal/samsungtv"
)

// tvInstallRequest is the "tv_install" object of a tv_install_* operation,
// which put Otakase on a TV in the same home.
type tvInstallRequest struct {
	// Own is this device's address on the home network, where the app knows
	// it: Android can use mobile data at the same time.
	Own string `json:"own"`
	// Interface is the network it is on there; see cast_devices.
	Interface *castInterface `json:"interface"`
	// Address is the TV tv_install_start sets up.
	Address string `json:"address"`
	// Folder is where the keys for the TV stay, inside the app's own
	// storage. App is this app's own file, which an Android TV takes.
	Folder string `json:"folder"`
	App    string `json:"app"`
	// Action and Value tell tv_install_do what the person did. See the Do
	// constants in internal/samsungtv and internal/androidtv.
	Action string `json:"action"`
	Value  string `json:"value"`
}

// The kinds of TV, as "kind" in every answer.
const (
	samsungKind = "samsung"
	androidKind = "android"
)

type samsungStatus struct {
	Kind string `json:"kind"`
	samsungtv.Status
}

type androidStatus struct {
	Kind string `json:"kind"`
	androidtv.Status
}

type samsungFound struct {
	Kind string `json:"kind"`
	samsungtv.TV
}

type androidFound struct {
	Kind string `json:"kind"`
	androidtv.TV
}

// tvSetup is a setup of either kind.
type tvSetup struct {
	do     func(action, value string) error
	status func() any
	close  func()
	// signIn is nil for a TV that needs none.
	signIn func() (string, error)
}

// tvInstaller owns the one TV being set up.
type tvInstaller struct {
	mu      sync.Mutex
	running *tvSetup
}

// Where the TVs answer; tests put pretend ones there.
var (
	samsungPlaces = samsungtv.Samsung
	androidPlaces = androidtv.Android
)

func (i *tvInstaller) operation(ctx context.Context, req request) string {
	in := tvInstallRequest{}
	if req.TVInstall != nil {
		in = *req.TVInstall
	}
	if in.Interface != nil {
		cast.SetDiscoveryInterface(in.Interface.Name, in.Interface.Index)
	}
	var data any
	var err error
	switch req.Operation {
	case "tv_install_find":
		data, err = findTVs(ctx, in)
	case "tv_install_start":
		data, err = i.start(ctx, in)
	case "tv_install_status", "tv_install_do", "tv_install_sign_in":
		i.mu.Lock()
		running := i.running
		i.mu.Unlock()
		if running == nil || (req.Operation == "tv_install_sign_in" && running.signIn == nil) {
			return failure("invalid_request", "No such TV is being set up.", false)
		}
		switch req.Operation {
		case "tv_install_sign_in":
			var address string
			address, err = running.signIn()
			data = map[string]string{"address": address}
		case "tv_install_do":
			err = running.do(in.Action, in.Value)
			fallthrough
		default:
			data = running.status()
		}
	case "tv_install_stop":
		i.stop()
		data = map[string]bool{"stopped": true}
	default:
		return failure("invalid_request", "Unknown operation.", false)
	}
	switch {
	case err == nil:
		return encode(response{Version: 1, Data: data})
	case ctx.Err() != nil:
		return contextFailure(ctx.Err())
	case errors.Is(err, homenet.ErrNone):
		return failure("no_network", "This device is not on Wi-Fi.", true)
	}
	logLine("tv", "%s: %v", req.Operation, err)
	return failure("tv_error", "The TV did not answer.", true)
}

func findTVs(ctx context.Context, in tvInstallRequest) (any, error) {
	own, err := netip.ParseAddr(in.Own)
	if err != nil {
		// Any address outside does; only the way there matters.
		if own, err = homenet.OwnAddress("192.0.2.1"); err != nil {
			return nil, homenet.ErrNone
		}
	}
	near, err := homenet.Neighbours(own)
	if err != nil {
		return nil, err
	}
	var both sync.WaitGroup
	var samsungs []samsungtv.TV
	var androids []androidtv.TV
	both.Go(func() { samsungs = samsungPlaces.Find(ctx, near) })
	both.Go(func() { androids = androidPlaces.Find(ctx, near) })
	both.Wait()
	type named struct {
		name string
		tv   any
	}
	var all []named
	for _, tv := range samsungs {
		all = append(all, named{tv.Name + tv.Address, samsungFound{samsungKind, tv}})
	}
	for _, tv := range androids {
		all = append(all, named{tv.Name + tv.Address, androidFound{androidKind, tv}})
	}
	slices.SortFunc(all, func(a, b named) int { return cmp.Compare(a.name, b.name) })
	tvs := make([]any, len(all))
	for i, one := range all {
		tvs[i] = one.tv
	}
	return map[string]any{"tvs": tvs}, ctx.Err()
}

func (i *tvInstaller) start(ctx context.Context, in tvInstallRequest) (any, error) {
	if in.Folder == "" {
		return nil, errors.New("no folder for the keys")
	}
	i.stop()
	next, err := openTVSetup(ctx, in)
	if err != nil {
		return nil, err
	}
	i.mu.Lock()
	late := i.running
	i.running = next
	i.mu.Unlock()
	if late != nil {
		late.close()
	}
	return next.status(), nil
}

// openTVSetup starts the setup that fits the TV.
func openTVSetup(ctx context.Context, in tvInstallRequest) (*tvSetup, error) {
	log := func(line string) { logLine("tv", "%s", line) }
	if tv, err := samsungPlaces.Read(ctx, in.Address); err == nil {
		s, err := samsungPlaces.Start(tv, filepath.Join(in.Folder, "samsung-tv"), log)
		if err != nil {
			return nil, err
		}
		return &tvSetup{s.Do, func() any { return samsungStatus{samsungKind, s.Status()} }, s.Close, s.SignIn}, nil
	}
	tv, err := androidPlaces.Read(ctx, in.Address)
	if err != nil {
		return nil, err
	}
	s, err := androidPlaces.Start(tv, filepath.Join(in.Folder, "android-tv"), in.App, log)
	if err != nil {
		return nil, err
	}
	return &tvSetup{s.Do, func() any { return androidStatus{androidKind, s.Status()} }, s.Close, nil}, nil
}

func (i *tvInstaller) stop() {
	i.mu.Lock()
	running := i.running
	i.running = nil
	i.mu.Unlock()
	if running != nil {
		running.close()
	}
}
