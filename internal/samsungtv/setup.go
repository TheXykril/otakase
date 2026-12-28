package samsungtv

import (
	"context"
	"crypto/rsa"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/thexykril/otakase/internal/homenet"
)

// The steps of a Setup, in the order they mostly come.
const (
	// StepLook reads the TV; nothing for the person to do.
	StepLook = "look"
	// StepOff means that the TV is on standby.
	StepOff = "off"
	// StepLost means that the TV stopped answering.
	StepLost = "lost"
	// StepAllow waits for Allow on the TV.
	StepAllow = "allow"
	// StepRefused means that Deny was pressed.
	StepRefused = "refused"
	// StepApps asks to open Apps on the TV, StepSettings to open App
	// Settings in there, where newer TVs keep Developer Mode.
	StepApps     = "apps"
	StepSettings = "settings"
	// StepCode asks to type 1 2 3 4 5 with the TV's remote.
	StepCode = "code"
	// StepWindow asks whether Developer Mode's window is open now.
	StepWindow = "window"
	// StepFill fills that window in; nothing for the person to do.
	StepFill = "fill"
	// StepDeveloper asks to switch Developer Mode on and type the address.
	StepDeveloper = "developer"
	// StepAddress is the same after a wrong address.
	StepAddress = "address"
	// StepRestart asks to restart the TV, StepStarting waits for it.
	StepRestart  = "restart"
	StepStarting = "starting"
	// StepAccount waits for the Samsung sign-in.
	StepAccount = "account"
	// StepInstall does the rest.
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
	// DoMissing says that the TV does not show Developer Mode's window.
	DoMissing = "missing"
	// DoByHand goes on without the phone as a remote.
	DoByHand = "by_hand"
	// DoAgain tries again after a refusal or a failure.
	DoAgain = "again"
	// DoReplace removes the other copy.
	DoReplace = "replace"
	// DoLaunch opens the app on the TV once it is there.
	DoLaunch = "launch"
	// DoFile brings the path of the app.
	DoFile = "file"
)

// Status is where a Setup stands.
type Status struct {
	Step string `json:"step"`
	TV   TV     `json:"tv"`
	// Own is the address to type on the TV, Typed a wrong one typed there.
	Own   string `json:"own"`
	Typed string `json:"typed"`
	// ByHand is set while the phone does not press the TV's keys, Fills while
	// it can fill in Developer Mode's window.
	ByHand bool `json:"by_hand"`
	Fills  bool `json:"fills"`
	// Account is set while a Samsung sign-in is needed, File while the app
	// file is.
	Account bool `json:"account"`
	File    bool `json:"file"`
	// Again is set when the TV was off and on but did not restart.
	Again    bool    `json:"again"`
	Progress float64 `json:"progress"`
	// Error is why StepFailed came, or what was wrong with the last sign-in.
	// Detail has the words for a report.
	Error  string `json:"error"`
	Detail string `json:"detail"`
}

// Setup takes one TV from "found" to "Otakase is on it". It runs by itself
// and tells through Status what it waits for.
type Setup struct {
	places  Places
	folder  string
	log     func(string)
	cancel  context.CancelFunc
	ended   chan struct{}
	actions chan string
	// woken gets a word when an account or a file came.
	woken chan struct{}

	mu      sync.Mutex
	status  Status
	account *account
	file    string
	signIn  *signIn

	// Everything below belongs to the goroutine that runs the setup.
	tv    TV
	store *store
	// off is since when the TV does not answer, back since when it does
	// again. armed is set once Developer Mode is on with the right address.
	off, back time.Time
	armed     bool
	searched  time.Time

	remote *remote
	asking chan asked
	byHand bool
	// hint is the step on the way to Developer Mode's window. typed is the
	// address the TV had when that window was last opened.
	hint  string
	typed string
	// way is what was opened last to get the window.
	way string
	// fills counts how often the phone filled the window in.
	fills int
	// asked is when the TV got the last question, unanswered how many of
	// them ended at once.
	askedAt    time.Time
	unanswered int
}

type asked struct {
	remote *remote
	err    error
}

// The waits, shorter in tests.
var (
	pollEvery = 2 * time.Second
	// blinkOff is how long a TV may be silent before it counts as off.
	blinkOff = 4 * time.Second
	// bootTime is how long a restarted TV may take to open its developer
	// port after it answers again.
	bootTime = 45 * time.Second
	// allowTime is how long the TV's question may stay open.
	allowTime = 75 * time.Second
	// windowTime is what the TV needs to close and open a window.
	windowTime = 1500 * time.Millisecond
	// sleepTime is how long a TV may say it sleeps while it restarts.
	sleepTime = 20 * time.Second
	// searchAfter is how long a restarted TV may be gone before it is
	// looked for at another address.
	searchAfter = 60 * time.Second
)

// Start begins to set up tv. folder is where the signing key stays.
func (p Places) Start(tv TV, folder string, log func(string)) (*Setup, error) {
	store, err := openStore(folder)
	if err != nil {
		return nil, err
	}
	ctx, cancel := context.WithCancel(context.Background())
	s := &Setup{
		places: p, folder: folder, log: log, cancel: cancel,
		ended: make(chan struct{}), actions: make(chan string, 4), woken: make(chan struct{}, 1),
		tv: tv, store: store, status: Status{Step: StepLook, TV: tv},
	}
	go func() {
		defer close(s.ended)
		s.run(ctx)
	}()
	return s, nil
}

// Close stops the setup and waits for it to let go of the TV.
func (s *Setup) Close() {
	s.cancel()
	<-s.ended
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.signIn != nil {
		s.signIn.server.Close()
		s.signIn = nil
	}
}

// Status is where the setup stands now.
func (s *Setup) Status() Status {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.status
}

// Do passes on what the person did.
func (s *Setup) Do(action, value string) error {
	switch action {
	case DoFile:
		if _, err := os.Stat(value); err != nil {
			return err
		}
		s.mu.Lock()
		s.file = value
		s.status.File = false
		s.mu.Unlock()
		s.wake()
	case DoOpened, DoMissing, DoByHand, DoAgain, DoReplace, DoLaunch:
		select {
		case s.actions <- action:
		default:
			// Nobody can mean more than a few presses at once.
		}
	default:
		return errors.New("unknown action")
	}
	return nil
}

// wake tells the setup that an account or a file came.
func (s *Setup) wake() {
	select {
	case s.woken <- struct{}{}:
	default:
	}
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

func (s *Setup) run(ctx context.Context) {
	defer s.dropRemote()
	for try := 1; ; try++ {
		err := s.guarded(ctx)
		if ctx.Err() != nil {
			return
		}
		if err == nil {
			s.show(StepDone)
			s.afterwards(ctx)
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
		if s.waitFor(ctx, DoAgain) == "" {
			return
		}
		s.set(func(at *Status) { at.Step, at.Error, at.Detail = StepLook, "", "" })
	}
}

// ErrTooOld means that the TV's system is older than the app needs.
var ErrTooOld = errors.New("the TV is too old for the app")

// reason names err for the app.
func reason(err error) string {
	var refusal *Refusal
	switch {
	case errors.As(err, &refusal):
		return refusal.Code
	case errors.Is(err, ErrSignIn):
		return "sign_in"
	case errors.Is(err, ErrNoEmail):
		return "no_email"
	case errors.Is(err, ErrBusy):
		return "busy"
	case errors.Is(err, ErrTooOld):
		return "too_old"
	}
	return "connection"
}

// waitFor waits until the person does one of wanted; "" when ctx ended.
func (s *Setup) waitFor(ctx context.Context, wanted ...string) string {
	for {
		select {
		case <-ctx.Done():
			return ""
		case action := <-s.actions:
			for _, w := range wanted {
				if action == w {
					return action
				}
			}
		}
	}
}

// afterwards opens the app on the TV as often as somebody asks.
func (s *Setup) afterwards(ctx context.Context) {
	for s.waitFor(ctx, DoLaunch) != "" {
		if err := s.onTV(ctx, func(d *developer) error { return d.launch(ctx, s.appID()) }); err != nil {
			s.log("launch: " + err.Error())
		}
	}
}

func (s *Setup) appID() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	id, _ := packageID(s.file)
	return id
}

// onTV does something over a developer connection of its own.
func (s *Setup) onTV(ctx context.Context, do func(*developer) error) error {
	key, err := s.key()
	if err != nil {
		return err
	}
	d, err := s.places.openDeveloper(ctx, s.tv.Address, key)
	if err != nil {
		return err
	}
	defer d.Close()
	return do(d)
}

// key is this device's signing key, saved as soon as it exists.
func (s *Setup) key() (*rsa.PrivateKey, error) {
	fresh := len(s.store.Identity.Key) == 0
	key, err := s.store.Identity.key()
	if err == nil && fresh {
		err = s.store.save()
	}
	return key, err
}

// remember changes what is kept about this TV.
func (s *Setup) remember(change func(*known)) {
	k := s.store.TVs[s.tv.id]
	change(&k)
	s.store.TVs[s.tv.id] = k
	if err := s.store.save(); err != nil {
		s.log("save: " + err.Error())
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
			Panicked("samsung tv", r)
			err = &Refusal{RefusedOther, "the setup broke down"}
		}
	}()
	return s.work(ctx)
}

func (s *Setup) work(ctx context.Context) error {
	if err := s.reachDeveloper(ctx); err != nil {
		return err
	}
	s.dropRemote()

	var duid string
	err := s.onTV(ctx, func(d *developer) (err error) {
		if duid, err = d.duid(ctx); err != nil {
			return err
		}
		says, err := d.capability(ctx)
		if err != nil {
			// Only a check; the TV says so itself at the end.
			s.log("capability: " + err.Error())
			return nil
		}
		s.log("the TV runs Tizen " + says["platform_version"])
		if major, _, _ := strings.Cut(says["platform_version"], "."); major != "" {
			if n, err := strconv.Atoi(major); err == nil && n < 6 {
				return ErrTooOld
			}
		}
		return nil
	})
	if err != nil {
		return err
	}
	s.remember(func(k *known) { k.DUID = duid })

	id := &s.store.Identity
	for !id.covers(duid) {
		who := s.waitForAccount(ctx)
		if who == nil {
			return ctx.Err()
		}
		s.show(StepInstall)
		s.log("asking Samsung for a certificate")
		err := s.places.certify(ctx, id, *who, duid)
		if errors.Is(err, ErrSignIn) {
			s.log(err.Error())
			s.mu.Lock()
			s.account, s.status.Error = nil, reason(err)
			s.mu.Unlock()
			continue
		}
		if err != nil {
			return err
		}
		if err := s.store.save(); err != nil {
			return err
		}
	}
	s.show(StepInstall)
	if wait := id.wait(); wait > 0 {
		s.log(fmt.Sprintf("the certificate starts in %s", wait.Round(time.Second)))
		if !sleep(ctx, min(wait, 15*time.Minute)) {
			return ctx.Err()
		}
	}

	file := s.waitForFile(ctx)
	if file == "" {
		return ctx.Err()
	}
	app, err := packageID(file)
	if err != nil {
		return err
	}
	signed := filepath.Join(s.folder, "samsung-tv-signed.tpk")
	defer os.Remove(signed)
	if err := sign(file, signed, id); err != nil {
		return err
	}
	return s.install(ctx, signed, app)
}

// install puts the signed app on the TV, after removing another copy if the
// person agrees.
func (s *Setup) install(ctx context.Context, signed, app string) error {
	for {
		err := s.onTV(ctx, func(d *developer) error {
			return d.install(ctx, signed, app, func(p float64) {
				s.set(func(at *Status) { at.Progress = max(at.Progress, p) })
			})
		})
		if err == nil {
			s.set(func(at *Status) { at.Progress = 1 })
			return nil
		}
		var refusal *Refusal
		if !errors.As(err, &refusal) || refusal.Code != RefusedOtherCopy {
			return err
		}
		s.log(err.Error())
		s.set(func(at *Status) { at.Step, at.Progress = StepReplace, 0 })
		if s.waitFor(ctx, DoReplace) == "" {
			return ctx.Err()
		}
		s.show(StepInstall)
		if err := s.onTV(ctx, func(d *developer) error { return d.remove(ctx, app) }); err != nil {
			return err
		}
	}
}

func (s *Setup) waitForAccount(ctx context.Context) *account {
	for {
		s.mu.Lock()
		who := s.account
		s.status.Account = who == nil
		s.mu.Unlock()
		if who != nil {
			return who
		}
		s.show(StepAccount)
		select {
		case <-ctx.Done():
			return nil
		case <-s.woken:
		}
	}
}

func (s *Setup) waitForFile(ctx context.Context) string {
	for {
		s.mu.Lock()
		file := s.file
		s.status.File = file == ""
		s.mu.Unlock()
		if file != "" {
			return file
		}
		select {
		case <-ctx.Done():
			return ""
		case <-s.woken:
		}
	}
}

// reachDeveloper gets the TV to take apps from this device, with whatever
// help of the person that takes.
func (s *Setup) reachDeveloper(ctx context.Context) error {
	s.off, s.back, s.armed = time.Time{}, time.Time{}, false
	s.hint, s.way, s.byHand, s.unanswered, s.fills = "", "", false, 0, 0
	s.set(func(at *Status) { at.ByHand, at.Again = false, false })
	for {
		ready, step := s.look(ctx)
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if ready {
			return nil
		}
		if step == StepFailed {
			return ErrTooOld
		}
		s.mu.Lock()
		// Known early for a TV that was here before; else very likely.
		s.status.Account = s.account == nil && !s.store.Identity.covers(s.store.TVs[s.tv.id].DUID)
		s.status.Fills = s.canFill()
		s.mu.Unlock()
		s.show(step)

		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(pollEvery):
		case answer := <-s.asking:
			s.asking = nil
			s.answered(ctx, answer)
		case action := <-s.actions:
			s.act(ctx, action)
		}
	}
}

// look reads the TV and says which step is next, or that it is ready.
func (s *Setup) look(ctx context.Context) (ready bool, step string) {
	tv, err := s.places.Read(ctx, s.tv.Address)
	if err != nil || tv.standby {
		return false, s.silent(ctx, err == nil)
	}
	if s.armed && !s.off.IsZero() {
		s.back = time.Now()
	}
	s.off = time.Time{}
	if tv.id != s.tv.id && s.tv.id != "" {
		// Another TV got the address.
		return false, StepLost
	}
	s.tv = tv
	if tv.TooOld {
		return false, StepFailed
	}
	own, err := homenet.OwnAddress(tv.Address)
	if err != nil {
		return false, StepLost
	}
	typed := tv.typed()
	right := typed == own.String()
	s.set(func(at *Status) {
		at.TV, at.Own, at.Typed = tv, own.String(), ""
		if !right {
			at.Typed = typed
		}
	})
	if !right {
		s.armed = false
		step := s.toWindow(ctx)
		if (step == StepWindow || step == StepDeveloper) && typed != s.typed {
			// Somebody pressed OK, but the address is wrong. That closed the
			// window; open it again.
			s.typed = typed
			if !s.byHand && sleep(ctx, windowTime) {
				s.typeCode(ctx)
			}
			step = StepDeveloper
			if s.canFill() {
				step = StepWindow
			}
			s.hint = step
		}
		if step == StepDeveloper && typed != "" {
			step = StepAddress
		}
		return false, step
	}
	if !s.armed {
		s.armed = true
		s.dropRemote()
	}
	if homenet.Open(ctx, tv.Address, s.places.Developer, 2*time.Second) {
		err := s.onTV(ctx, func(*developer) error { return nil })
		if err == nil {
			return true, ""
		}
		s.log("developer connection: " + err.Error())
	}
	starting := !s.back.IsZero() && time.Since(s.back) < bootTime
	s.set(func(at *Status) { at.Again = !s.back.IsZero() && !starting })
	if starting {
		return false, StepStarting
	}
	return false, StepRestart
}

// typed is the address in Developer Mode, or "" while that is off.
func (tv TV) typed() string {
	if !tv.developer {
		return ""
	}
	return tv.host
}

// silent is the step for a TV that does not answer, or says it is asleep.
func (s *Setup) silent(ctx context.Context, asleep bool) string {
	now := time.Now()
	if s.off.IsZero() {
		s.off = now
	}
	s.back = time.Time{}
	if now.Sub(s.off) < blinkOff {
		return s.Status().Step
	}
	if !s.armed {
		s.dropRemote()
		if asleep {
			return StepOff
		}
		return StepLost
	}
	if asleep && now.Sub(s.off) > sleepTime {
		return StepOff
	}
	if !asleep && now.Sub(s.off) > searchAfter && now.Sub(s.searched) > searchAfter/2 {
		s.searched = now
		s.follow(ctx)
	}
	return StepStarting
}

// follow looks for a restarted TV that came back under another address.
func (s *Setup) follow(ctx context.Context) {
	own, err := homenet.OwnAddress(s.tv.Address)
	if err != nil {
		return
	}
	near, err := homenet.Neighbours(own)
	if err != nil {
		return
	}
	for _, tv := range s.places.Find(ctx, near) {
		if tv.id != "" && tv.id == s.tv.id {
			s.log("the TV has another address now")
			s.tv.Address = tv.Address
		}
	}
}

// toWindow is the step on the way to Developer Mode's window.
func (s *Setup) toWindow(ctx context.Context) string {
	if s.remote != nil && !s.remote.alive() {
		s.dropRemote()
	}
	if s.byHand || s.remote != nil {
		return s.hint
	}
	if s.hint == StepRefused {
		return StepRefused
	}
	if s.asking == nil {
		answer := make(chan asked, 1)
		s.asking, s.askedAt = answer, time.Now()
		tv, token := s.tv, s.store.TVs[s.tv.id].Token
		go func() {
			ctx, cancel := context.WithTimeout(ctx, allowTime)
			defer cancel()
			r, err := s.places.openRemote(ctx, tv, token)
			answer <- asked{r, err}
		}()
	}
	if s.hint != "" && s.hint != StepAllow {
		// The channel broke on the way; it comes back without a question.
		return s.hint
	}
	return StepAllow
}

// answered goes on after the TV's "Allow this device?".
func (s *Setup) answered(ctx context.Context, answer asked) {
	switch {
	case errors.Is(answer.err, ErrRefused):
		s.remember(func(k *known) { k.Token = "" })
		s.hint = StepRefused
		return
	case errors.Is(answer.err, ErrNotAllowed), errors.Is(answer.err, context.DeadlineExceeded):
		// Ask again: the person is still on the way to the TV.
		s.log("nobody pressed Allow")
		return
	case answer.err != nil:
		s.log("remote: " + answer.err.Error())
		// Some TVs just hang up when nobody answers. One that hangs up at
		// once has no remote channel for us.
		if time.Since(s.askedAt) < 5*time.Second {
			s.unanswered++
		}
		if s.unanswered > 1 {
			s.goByHand()
		}
		return
	}
	s.remote = answer.remote
	s.unanswered = 0
	if token := answer.remote.token; token != s.store.TVs[s.tv.id].Token {
		s.remember(func(k *known) { k.Token = token })
	}
	if s.hint != "" && s.hint != StepAllow {
		return
	}
	s.hint = StepApps
	if !s.openApps(ctx) {
		return
	}
	if s.tv.Year >= settingsYear {
		s.hint = StepSettings
		return
	}
	s.way = StepApps
	if s.typeCode(ctx) {
		s.hint = StepWindow
	}
}

// settingsYear is the first year of TVs that take the code only in App
// Settings. Older ones take it anywhere in Apps, until an update moves it.
const settingsYear = 2026

// appsPages are the ids of the page with all apps, newest TVs first.
var appsPages = []string{"org.volt.apps", "com.samsung.tv.store"}

// openApps opens the TV's Apps page. Only some TVs let a remote do that, so
// it counts only when the TV says that the page is there: the code would
// change the channel anywhere else.
func (s *Setup) openApps(ctx context.Context) bool {
	for _, app := range appsPages {
		if err := s.remote.launch(app); err != nil {
			return false
		}
		for range 4 {
			if !sleep(ctx, windowTime) {
				return false
			}
			if s.places.onScreen(ctx, s.tv.Address, app) {
				return true
			}
		}
	}
	s.log("the TV did not open Apps by itself")
	return false
}

// typeCode presses 1 2 3 4 5, which opens Developer Mode's window in Apps.
func (s *Setup) typeCode(ctx context.Context) bool {
	if s.remote == nil {
		return false
	}
	if err := s.remote.press(ctx, "KEY_1", "KEY_2", "KEY_3", "KEY_4", "KEY_5"); err != nil {
		s.log("code: " + err.Error())
		return false
	}
	s.typed = s.tv.typed()
	return true
}

func (s *Setup) goByHand() {
	s.byHand = true
	s.dropRemote()
	if !slices.Contains([]string{StepSettings, StepCode, StepWindow, StepDeveloper}, s.hint) {
		s.hint = StepApps
	}
	s.set(func(at *Status) { at.ByHand = true })
}

// act follows what the person said on the way to Developer Mode's window.
func (s *Setup) act(ctx context.Context, action string) {
	switch action {
	case DoByHand:
		s.goByHand()
	case DoAgain:
		if s.hint == StepRefused {
			s.hint = ""
		}
	case DoOpened:
		switch {
		case s.hint == StepApps && s.tv.Year >= settingsYear:
			s.hint = StepSettings
		case s.hint == StepApps || s.hint == StepSettings:
			s.way = s.hint
			s.hint = StepCode
			if s.typeCode(ctx) {
				s.hint = StepWindow
			}
		case s.hint == StepCode:
			s.typed = s.tv.typed()
			s.hint = StepWindow
		case s.hint == StepWindow && s.canFill():
			s.fill(ctx)
		case s.hint == StepWindow:
			s.hint = StepDeveloper
		}
	case DoMissing:
		if s.hint != StepWindow && s.hint != StepDeveloper {
			return
		}
		// Another way each time.
		switch {
		case s.way == StepApps:
			s.hint = StepSettings
		case s.way == StepSettings && !s.byHand:
			s.way, s.hint = StepCode, StepCode
		default:
			s.hint = StepApps
		}
	}
}

func (s *Setup) dropRemote() {
	if s.remote != nil {
		s.remote.close()
		s.remote = nil
	}
	if s.asking != nil {
		// The answer still comes; close what it brings.
		go func(late chan asked) {
			if answer := <-late; answer.remote != nil {
				answer.remote.close()
			}
		}(s.asking)
		s.asking = nil
	}
}
