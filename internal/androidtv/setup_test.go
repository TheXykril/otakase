package androidtv

import (
	"bytes"
	"context"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

// setting is a setup under way on a pretend TV.
type setting struct {
	*Setup
	t      *testing.T
	app    []byte
	folder string
}

func quickly(t *testing.T) {
	poll, usb := pollEvery, usbTime
	pollEvery, usbTime = 20*time.Millisecond, 100*time.Millisecond
	t.Cleanup(func() { pollEvery, usbTime = poll, usb })
}

func begin(t *testing.T, tv *pretendTV, folder string) *setting {
	t.Helper()
	app := bytes.Repeat([]byte("otakase "), 100_000)
	file := filepath.Join(t.TempDir(), "base.apk")
	if err := os.WriteFile(file, app, 0o600); err != nil {
		t.Fatal(err)
	}
	p := tv.places()
	found, err := p.Read(context.Background(), "127.0.0.1")
	if err != nil {
		t.Fatal(err)
	}
	s, err := p.Start(found, folder, file, func(line string) { t.Log(line) })
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Close)
	return &setting{s, t, app, folder}
}

func (s *setting) reaches(step string) Status {
	s.t.Helper()
	for end := time.Now().Add(10 * time.Second); time.Now().Before(end); time.Sleep(5 * time.Millisecond) {
		if at := s.Status(); at.Step == step {
			return at
		}
	}
	s.t.Fatalf("the setup never came to %q, it stands at %+v", step, s.Status())
	return Status{}
}

func (s *setting) do(what, value string) {
	s.t.Helper()
	if err := s.Do(what, value); err != nil {
		s.t.Fatal(err)
	}
}

func (s *setting) arrived(tv *pretendTV) {
	s.t.Helper()
	if at := s.reaches(StepDone); at.Progress != 1 {
		s.t.Errorf("done at %v", at.Progress)
	}
	tv.with(func() {
		if !bytes.Equal(tv.app, s.app) {
			s.t.Errorf("the TV got %d bytes, not the app's %d", len(tv.app), len(s.app))
		}
	})
}

func TestRead(t *testing.T) {
	tv := newPretendTV(t)
	p := tv.places()
	want := TV{Address: "127.0.0.1", Name: "Living room TV", Model: "BRAVIA 4K VH2", Maker: "Sony"}
	if got, err := p.Read(context.Background(), "127.0.0.1"); err != nil || got != want {
		t.Errorf("read %+v, %v", got, err)
	}
	tv.about.Close()
	want.Name, want.Maker = want.Model, ""
	if got, err := p.Read(context.Background(), "127.0.0.1"); err != nil || got != want {
		t.Errorf("without a name: %+v, %v", got, err)
	}
	tv.remote.Close()
	if got, err := p.Read(context.Background(), "127.0.0.1"); err == nil {
		t.Errorf("read %+v from nothing", got)
	}
}

func TestSixDigits(t *testing.T) {
	quickly(t)
	tv := newPretendTV(t)
	s := begin(t, tv, t.TempDir())
	s.reaches(StepSettings)
	s.do(DoOpened, "")
	s.reaches(StepBuild)
	s.do(DoOpened, "")
	s.reaches(StepWireless)
	tv.wireless()
	s.reaches(StepPair)
	tv.window()
	s.reaches(StepCode)
	s.do(DoCode, "654 321")
	if at := s.reaches(StepPair); at.Error != "code" {
		t.Errorf("wrong digits show %q", at.Error)
	}
	tv.window()
	s.reaches(StepCode)
	if err := s.Do(DoCode, "12345"); err == nil {
		t.Error("five digits are enough")
	}
	s.do(DoCode, "123 456")
	s.arrived(tv)
	s.do(DoLaunch, "")
	for end := time.Now().Add(5 * time.Second); ; time.Sleep(5 * time.Millisecond) {
		var opened bool
		tv.with(func() {
			opened = slices.ContainsFunc(tv.commands, func(c string) bool { return strings.Contains(c, "am start") })
		})
		if opened {
			break
		}
		if time.Now().After(end) {
			t.Fatal("the app never opened")
		}
	}

	// The TV remembers this device, so an update needs nobody.
	again := begin(t, tv, s.folder)
	again.arrived(tv)
}

func TestSilentNetwork(t *testing.T) {
	quickly(t)
	tv := newPretendTV(t)
	tv.silent = true
	s := begin(t, tv, t.TempDir())
	for _, step := range []string{StepSettings, StepBuild, StepWireless, StepPair} {
		s.reaches(step)
		if step == StepWireless {
			tv.wireless()
		}
		if step == StepPair {
			tv.window()
		}
		s.do(DoOpened, "")
	}
	s.reaches(StepCode)
	s.do(DoCode, "123456")
	s.arrived(tv)
}

func TestAllow(t *testing.T) {
	quickly(t)
	tv := newPretendTV(t)
	s := begin(t, tv, t.TempDir())
	s.reaches(StepSettings)
	s.do(DoMissing, "")
	s.do(DoOpened, "")
	if at := s.reaches(StepBuild); !at.Older {
		t.Error("the older menus were asked for")
	}
	s.do(DoOpened, "")
	s.reaches(StepUSB)
	tv.usb()
	s.reaches(StepAllow)
	question := func(number int) chan bool {
		for end := time.Now().Add(5 * time.Second); time.Now().Before(end); time.Sleep(5 * time.Millisecond) {
			var at chan bool
			tv.with(func() {
				if len(tv.asked) >= number {
					at = tv.asked[number-1]
				}
			})
			if at != nil {
				return at
			}
		}
		t.Fatalf("the TV asked fewer than %d times", number)
		return nil
	}
	question(1) <- false
	question(2)
	// Nobody saw that one, and the person wants it again.
	s.do(DoAgain, "")
	question(3) <- true
	s.arrived(tv)
}

// Newer TVs have the switch for USB debugging, but it opens nothing.
func TestUSBOpensNothing(t *testing.T) {
	quickly(t)
	tv := newPretendTV(t)
	s := begin(t, tv, t.TempDir())
	for _, step := range []string{StepSettings, StepBuild} {
		s.reaches(step)
		s.do(DoOpened, "")
	}
	s.reaches(StepWireless)
	s.do(DoMissing, "")
	s.reaches(StepUSB)
	s.do(DoOpened, "")
	s.reaches(StepWireless)
}

func TestLost(t *testing.T) {
	quickly(t)
	tv := newPretendTV(t)
	s := begin(t, tv, t.TempDir())
	s.reaches(StepSettings)
	tv.remote.Close()
	s.reaches(StepLost)
}

func TestRefusals(t *testing.T) {
	quickly(t)
	for _, c := range []struct{ said, reason string }{
		{"Failure [INSTALL_FAILED_INSUFFICIENT_STORAGE]\n", RefusedSpace},
		{"early Error: failed to write; not enough space\nFailure [INSTALL_FAILED_INSUFFICIENT_STORAGE: Failed]\n", RefusedSpace},
		{"Failure [INSTALL_FAILED_VERIFICATION_FAILURE]\n", RefusedCheck},
		{"Failure [INSTALL_FAILED_NO_MATCHING_ABIS: Failed to extract native libraries, res=-113]\n", RefusedSystem},
		{"Failure [INSTALL_PARSE_FAILED_NOT_APK]\n", RefusedOther},
	} {
		t.Run(c.reason, func(t *testing.T) {
			tv := newPretendTV(t)
			tv.knows, tv.answers = true, []string{c.said}
			tv.usb()
			s := begin(t, tv, t.TempDir())
			if at := s.reaches(StepFailed); at.Error != c.reason {
				t.Errorf("%q shows %+v", c.said, at)
			}
			s.do(DoAgain, "")
			s.arrived(tv)
		})
	}
	t.Run("newer", func(t *testing.T) {
		tv := newPretendTV(t)
		tv.knows, tv.answers = true, []string{"Failure [INSTALL_FAILED_VERSION_DOWNGRADE]\n"}
		tv.usb()
		if at := begin(t, tv, t.TempDir()).reaches(StepDone); !at.Newer {
			t.Errorf("a newer Otakase shows %+v", at)
		}
	})
	t.Run("old system", func(t *testing.T) {
		tv := newPretendTV(t)
		tv.knows, tv.sdk = true, "23"
		tv.usb()
		if at := begin(t, tv, t.TempDir()).reaches(StepFailed); at.Error != RefusedSystem {
			t.Errorf("Android 6 shows %+v", at)
		}
	})
}

func TestOtherCopy(t *testing.T) {
	quickly(t)
	tv := newPretendTV(t)
	tv.knows, tv.answers = true, []string{
		"Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: Package com.xyverion.otakase signatures do not match]\n",
	}
	tv.usb()
	s := begin(t, tv, t.TempDir())
	s.reaches(StepReplace)
	tv.with(func() {
		if slices.Contains(tv.commands, "shell:pm uninstall com.xyverion.otakase") {
			t.Error("the other copy went without a question")
		}
	})
	s.do(DoReplace, "")
	s.arrived(tv)
}
