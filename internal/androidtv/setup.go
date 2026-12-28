package androidtv

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"

	"github.com/thexykril/otakase/internal/adb"
	"github.com/thexykril/otakase/internal/homenet"
)

// The steps of a Setup, in the order they mostly come.
const (
	// StepLook reads the TV; nothing for the person to do.
	StepLook = "look"
	// StepLost means that the TV does not answer.
	StepLost = "lost"
	// StepSettings asks to open the TV's settings, StepBuild to press OK
	// seven times on the build number in there.
	StepSettings = "settings"
	StepBuild    = "build"
	// StepWireless asks to switch Wireless debugging on, StepUSB for USB
	// debugging. Older TVs have only the second, and on many newer ones that
	// opens nothing.
	StepWireless = "wireless"
	StepUSB      = "usb"
	// StepPair asks to open the window with the six digits, StepCode to type
	// them on the phone. StepCheck hands them to the TV.
	StepPair  = "pair"
	StepCode  = "code"
	StepCheck = "check"
	// StepAllow waits for Allow on the TV.
	StepAllow = "allow"
	// StepInstall sends the app.
	StepInstall = "install"
	// StepReplace asks whether to remove the copy somebody else put there.
	StepReplace = "replace"
	StepDone    = "done"
	StepFailed  = "failed"
)

// What the person can tell a Setup.
const (
	// DoOpened says that the TV now shows what the step asked for.
	DoOpened = "opened"
	// DoMissing says that the TV has no such thing.
	DoMissing = "missing"
	// DoCode brings the six digits.
	DoCode = "code"
	// DoAgain tries again after a failure.
	DoAgain = "again"
	// DoReplace removes the other copy.
	DoReplace = "replace"
	// DoLaunch opens the app on the TV once it is there.
	DoLaunch = "launch"
)

// Status is where a Setup stands.
type Status struct {
	Step string `json:"step"`
	TV   TV     `json:"tv"`
	// Older is set for the menus of TVs from before Google TV.
	Older bool `json:"older"`
	// Newer is set when the TV had a newer Otakase already.
	Newer    bool    `json:"newer"`
	Progress float64 `json:"progress"`
	// Error is why StepFailed came, or "code" after wrong digits. Detail has
	// the words for a report.
	Error  string `json:"error"`
	Detail string `json:"detail"`
}

// Setup takes one TV from "found" to "Otakase is on it". It runs by itself
// and tells through Status what it waits for.
type Setup struct {
	places  Places
	file    string
	key     *rsa.PrivateKey
	log     func(string)
	cancel  context.CancelFunc
	ended   sync.WaitGroup
	actions chan action

	mu     sync.Mutex
	status Status
	// connectAt and pairAt are the ports the TV announces now, 0 for none.
	// heard is closed after the first round of listening.
	connectAt, pairAt int
	heard             chan struct{}

	// Everything below belongs to the goroutine that runs the setup.

	// hint is the step for the person while the TV lets nobody in.
	hint string
	// spent is the port of a window whose digits were wrong. The TV closed
	// it, but may announce it for a moment more.
	spent int
	// hangups counts how often the plain port hung up without a question.
	hangups int
	// usbSince is when the person said that USB debugging is on.
	usbSince time.Time
	// port is where the TV takes connections over TLS, when it does not
	// announce that.
	port int
	// conn is the way in, once there is one. The TV may ask about every new
	// connection, so this one is used for everything.
	conn *adb.Conn
}

type action struct{ what, value string }

// The waits, shorter in tests.
var (
	pollEvery = 2 * time.Second
	// allowTime is how long the TV's question may stay open.
	allowTime = 75 * time.Second
	// usbTime is how long a TV may take to open its port after USB debugging
	// is on.
	usbTime = 8 * time.Second
)

// Start begins to put the app at file on tv. folder is where this device's
// key stays.
func (p Places) Start(tv TV, folder, file string, log func(string)) (*Setup, error) {
	if _, err := os.Stat(file); err != nil {
		return nil, err
	}
	key, err := openKey(folder)
	if err != nil {
		return nil, err
	}
	ctx, cancel := context.WithCancel(context.Background())
	s := &Setup{
		places: p, file: file, key: key, log: log, cancel: cancel,
		actions: make(chan action, 4), heard: make(chan struct{}),
		status: Status{Step: StepLook, TV: tv},
	}
	s.ended.Go(func() { s.run(ctx) })
	s.ended.Go(func() { s.listen(ctx) })
	return s, nil
}

// openKey is this device's key. The TV remembers it, so the next time it
// asks nothing.
func openKey(folder string) (*rsa.PrivateKey, error) {
	path := filepath.Join(folder, "device.key")
	if saved, err := os.ReadFile(path); err == nil {
		if key, err := x509.ParsePKCS1PrivateKey(saved); err == nil {
			return key, nil
		}
	}
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		return nil, err
	}
	if err := os.MkdirAll(folder, 0o700); err != nil {
		return nil, err
	}
	return key, os.WriteFile(path, x509.MarshalPKCS1PrivateKey(key), 0o600)
}

// Close stops the setup and waits for it to let go of the TV.
func (s *Setup) Close() {
	s.cancel()
	s.ended.Wait()
}

// Status is where the setup stands now.
func (s *Setup) Status() Status {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.status
}

var sixDigits = regexp.MustCompile(`^\d{6}$`)

// Do passes on what the person did.
func (s *Setup) Do(what, value string) error {
	switch what {
	case DoCode:
		if value = strings.ReplaceAll(value, " ", ""); !sixDigits.MatchString(value) {
			return errors.New("the TV shows six digits")
		}
	case DoOpened, DoMissing, DoAgain, DoReplace, DoLaunch:
	default:
		return errors.New("unknown action")
	}
	select {
	case s.actions <- action{what, value}:
	default:
		// Nobody can mean more than a few presses at once.
	}
	return nil
}

func (s *Setup) set(change func(*Status)) {
	s.mu.Lock()
	defer s.mu.Unlock()
	was := s.status.Step
	change(&s.status)
	if s.status.Step != was {
		s.log("step " + s.status.Step)
	}
}

func (s *Setup) show(step string) { s.set(func(at *Status) { at.Step = step }) }

// listen keeps up with what the TV announces.
func (s *Setup) listen(ctx context.Context) {
	address := s.Status().TV.Address
	for first := true; ctx.Err() == nil; first = false {
		var connect, pair map[string]int
		var both sync.WaitGroup
		both.Go(func() { connect = s.places.Announced(ctx, serviceConnect) })
		both.Go(func() { pair = s.places.Announced(ctx, servicePair) })
		both.Wait()
		s.mu.Lock()
		s.connectAt, s.pairAt = connect[address], pair[address]
		s.mu.Unlock()
		if first {
			close(s.heard)
		}
		if !sleep(ctx, pollEvery/4) {
			return
		}
	}
}

func (s *Setup) announcedPorts() (connect, pair int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.pairAt == s.spent {
		return s.connectAt, 0
	}
	return s.connectAt, s.pairAt
}

func (s *Setup) run(ctx context.Context) {
	defer s.hangUp()
	for try := 1; ; try++ {
		err := s.guarded(ctx)
		if ctx.Err() != nil {
			return
		}
		if err == nil {
			s.show(StepDone)
			for s.waitFor(ctx, DoLaunch) {
				if err := launch(ctx, s.conn); err != nil {
					s.log("launch: " + err.Error())
				}
			}
			return
		}
		s.log("failed: " + err.Error())
		if try == 1 && reason(err) == "connection" && sleep(ctx, pollEvery) {
			// Most broken lines work again right away.
			s.set(func(at *Status) { at.Progress = 0 })
			continue
		}
		s.set(func(at *Status) {
			at.Step, at.Error, at.Detail, at.Progress = StepFailed, reason(err), err.Error(), 0
		})
		if !s.waitFor(ctx, DoAgain) {
			return
		}
		s.set(func(at *Status) { at.Step, at.Error, at.Detail = StepLook, "", "" })
	}
}

// reason names err for the app.
func reason(err error) string {
	var refusal *Refusal
	if errors.As(err, &refusal) {
		return refusal.Code
	}
	return "connection"
}

// waitFor waits until the person does what; false when ctx ended.
func (s *Setup) waitFor(ctx context.Context, what string) bool {
	for {
		select {
		case <-ctx.Done():
			return false
		case did := <-s.actions:
			if did.what == what {
				return true
			}
		}
	}
}

// Panicked hears of a panic during a setup. The app records it and shows the
// setup as failed; left nil, the panic goes on.
var Panicked func(where string, value any)

func (s *Setup) guarded(ctx context.Context) (err error) {
	defer func() {
		if Panicked == nil {
			return
		}
		if r := recover(); r != nil {
			Panicked("android tv", r)
			err = &Refusal{RefusedOther, "the setup broke down"}
		}
	}()
	return s.work(ctx)
}

func (s *Setup) work(ctx context.Context) error {
	s.hangUp()
	if err := s.reach(ctx); err != nil {
		return err
	}
	number, err := system(ctx, s.conn)
	if err != nil {
		return err
	}
	if number < oldestSystem {
		return &Refusal{RefusedSystem, s.conn.Banner}
	}
	for {
		s.show(StepInstall)
		err := install(ctx, s.conn, s.file, func(p float64) {
			s.set(func(at *Status) { at.Progress = max(at.Progress, p) })
		})
		var refusal *Refusal
		if !errors.As(err, &refusal) {
			if err == nil {
				s.set(func(at *Status) { at.Progress = 1 })
			}
			return err
		}
		s.log(err.Error())
		switch refusal.Code {
		case RefusedNewer:
			s.set(func(at *Status) { at.Newer = true })
			return nil
		case RefusedOtherCopy:
			s.set(func(at *Status) { at.Step, at.Progress = StepReplace, 0 })
			if !s.waitFor(ctx, DoReplace) {
				return ctx.Err()
			}
			s.show(StepInstall)
			if err := remove(ctx, s.conn); err != nil {
				return err
			}
		default:
			return err
		}
	}
}

func (s *Setup) hangUp() {
	if s.conn != nil {
		s.conn.Close()
		s.conn = nil
	}
}

func (s *Setup) dial(ctx context.Context, port int, asked func()) (*adb.Conn, error) {
	return adb.Dial(ctx, s.places.at(s.Status().TV.Address, port), adb.Options{MaxData: piece, Key: s.key, Asked: asked})
}

// reach gets the TV to let this device in, with whatever help of the person
// that takes.
func (s *Setup) reach(ctx context.Context) error {
	s.hint, s.hangups, s.spent, s.port, s.usbSince = StepSettings, 0, 0, 0, time.Time{}
	for {
		step := s.look(ctx)
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if s.conn != nil {
			return nil
		}
		s.show(step)
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(pollEvery):
		case did := <-s.actions:
			s.act(ctx, did)
		}
	}
}

// look tries every open way into the TV, and else says which step is next.
func (s *Setup) look(ctx context.Context) string {
	address := s.Status().TV.Address
	plain := homenet.Open(ctx, address, s.places.Developer, 1500*time.Millisecond)
	if plain && s.hangups < 3 {
		if asks := s.tryPlain(ctx); asks || s.conn != nil {
			return StepAllow
		}
	}
	select {
	case <-ctx.Done():
	case <-s.heard:
	}
	connect, pair := s.announcedPorts()
	if connect == 0 {
		connect = s.port
	}
	if connect != 0 {
		c, err := s.dial(ctx, connect, nil)
		if err == nil {
			s.conn = c
			return StepInstall
		}
		s.log("over TLS: " + err.Error())
	}
	switch {
	case pair != 0:
		return StepCode
	case connect != 0 && s.hint != StepCode:
		// Wireless debugging is on.
		s.hint = StepPair
	case connect == 0 && !plain && !homenet.Open(ctx, address, s.places.Remote, 3*time.Second):
		return StepLost
	case s.hint == StepUSB && !s.usbSince.IsZero() && time.Since(s.usbSince) > usbTime:
		// Newer TVs open nothing for USB debugging alone.
		s.hint, s.usbSince = StepWireless, time.Time{}
	}
	return s.hint
}

// tryPlain asks at the port that USB debugging opens. asks is set when a
// question for the person came, and no Allow.
func (s *Setup) tryPlain(ctx context.Context) (asks bool) {
	within, cancel := context.WithTimeout(ctx, allowTime)
	var waiting sync.WaitGroup
	defer waiting.Wait()
	defer cancel()
	c, err := s.dial(within, s.places.Developer, func() {
		asks = true
		s.show(StepAllow)
		waiting.Go(func() {
			// A new connection makes the TV ask again.
			if s.waitFor(within, DoAgain) {
				cancel()
			}
		})
	})
	if err == nil {
		s.conn = c
		return false
	}
	s.log("plain: " + err.Error())
	if !asks {
		s.hangups++
	}
	return asks
}

// act follows what the person said on the way in.
func (s *Setup) act(ctx context.Context, did action) {
	step := s.Status().Step
	switch did.what {
	case DoOpened:
		switch step {
		case StepSettings:
			s.hint = StepBuild
		case StepBuild:
			s.hint = StepWireless
			if s.Status().Older {
				s.hint = StepUSB
			}
		case StepUSB:
			s.usbSince = time.Now()
		case StepWireless:
			s.hint = StepPair
		case StepPair:
			s.hint = StepCode
		}
	case DoMissing:
		switch step {
		case StepSettings, StepBuild:
			s.set(func(at *Status) { at.Older = !at.Older })
		case StepWireless, StepPair:
			s.hint = StepUSB
		case StepUSB:
			s.hint = StepWireless
		case StepCode:
			// The TV may announce the closed window for a while.
			s.hint = StepPair
			_, s.spent = s.announcedPorts()
		}
		s.usbSince = time.Time{}
	case DoCode:
		s.pair(ctx, did.value)
	}
}

// pair hands the six digits to the TV.
func (s *Setup) pair(ctx context.Context, code string) {
	address := s.Status().TV.Address
	s.show(StepCheck)
	_, port := s.announcedPorts()
	ports := []int{port}
	if port == 0 {
		s.log("the TV announces no window, looking for its port")
		ports = s.places.Scan(ctx, address)
	}
	err := errors.New("the TV shows no six digits")
	for _, port := range ports {
		// Other things on the TV may take the connection and say nothing.
		within, cancel := context.WithTimeout(ctx, 10*time.Second)
		tried := adb.Pair(within, s.places.at(address, port), code, s.key)
		cancel()
		if tried == nil || errors.Is(tried, adb.ErrCode) {
			err, s.spent = tried, port
			break
		}
		s.log("pairing: " + tried.Error())
	}
	// Either way the TV closed the window.
	s.hint = StepPair
	s.set(func(at *Status) {
		if at.Error = ""; err != nil {
			at.Error = "code"
		}
	})
	if err != nil {
		s.log("pairing: " + err.Error())
		return
	}
	if connect, _ := s.announcedPorts(); connect != 0 {
		return
	}
	for _, port := range ports {
		if c, err := s.dial(ctx, port, nil); err == nil {
			s.conn, s.port = c, port
			return
		}
	}
}

func sleep(ctx context.Context, d time.Duration) bool {
	select {
	case <-ctx.Done():
		return false
	case <-time.After(d):
		return true
	}
}
