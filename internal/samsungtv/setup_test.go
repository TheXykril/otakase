package samsungtv

import (
	"archive/zip"
	"bytes"
	"crypto"
	"crypto/rsa"
	"crypto/sha512"
	"crypto/x509"
	"encoding/base64"
	"encoding/pem"
	"encoding/xml"
	"errors"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

func quick(t *testing.T) {
	was := []time.Duration{pollEvery, blinkOff, bootTime, windowTime, sleepTime, keyGap}
	pollEvery, blinkOff, bootTime, windowTime, sleepTime, keyGap =
		10*time.Millisecond, 30*time.Millisecond, 400*time.Millisecond, 10*time.Millisecond, 200*time.Millisecond, time.Millisecond
	t.Cleanup(func() {
		pollEvery, blinkOff, bootTime, windowTime, sleepTime, keyGap = was[0], was[1], was[2], was[3], was[4], was[5]
	})
}

func begin(t *testing.T, p Places, folder string) *Setup {
	t.Helper()
	tv, err := p.Read(t.Context(), "127.0.0.1")
	if err != nil {
		t.Fatal(err)
	}
	s, err := p.Start(tv, folder, func(line string) { t.Log(line) })
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Close)
	return s
}

func until(t *testing.T, s *Setup, step string) Status {
	t.Helper()
	return untilTrue(t, s, step, func(at Status) bool { return at.Step == step })
}

func untilTrue(t *testing.T, s *Setup, what string, is func(Status) bool) Status {
	t.Helper()
	for end := time.Now().Add(20 * time.Second); time.Now().Before(end); time.Sleep(3 * time.Millisecond) {
		if at := s.Status(); is(at) {
			return at
		}
	}
	t.Fatalf("never got to %s, stands at %+v", what, s.Status())
	return Status{}
}

func do(t *testing.T, s *Setup, action, value string) {
	t.Helper()
	if err := s.Do(action, value); err != nil {
		t.Fatal(err)
	}
}

// signsIn does what Samsung's sign-in page does at the end.
func signsIn(t *testing.T, s *Setup, account string) {
	t.Helper()
	address, err := s.SignIn()
	if err != nil {
		t.Fatal(err)
	}
	page, err := url.Parse(address)
	if err != nil {
		t.Fatal(err)
	}
	asks := page.Query()
	send := func(state string) int {
		t.Helper()
		resp, err := http.PostForm(asks.Get("redirect_uri"), url.Values{"state": {state}, "code": {account}})
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		return resp.StatusCode
	}
	if got := send("guess"); got != http.StatusForbidden {
		t.Errorf("a page nobody opened got %d", got)
	}
	if got := send(asks.Get("state")); got != http.StatusOK {
		t.Errorf("the sign-in page got %d", got)
	}
	if got := send(asks.Get("state")); got != http.StatusForbidden {
		t.Errorf("the same answer again got %d", got)
	}
}

// ready turns the TV into one that takes apps already.
func (tv *pretendTV) ready() {
	tv.boot()
	tv.with(func() { tv.mode, tv.host = true, "127.0.0.1" })
}

func TestSetupFromNothing(t *testing.T) {
	quick(t)
	tv, samsung := newPretendTV(t), newPretendSamsung(t)
	tv.with(func() { tv.opens, tv.allow = true, "ignore" })
	folder := t.TempDir()
	s := begin(t, tv.places(samsung.URL), folder)

	at := until(t, s, StepAllow)
	if at.TV.Name != "Mum's TV" || at.TV.Year != 2025 || at.TV.TooOld || !at.Account {
		t.Errorf("status %+v", at)
	}
	// Nobody was near the TV at first; it asks again.
	time.Sleep(50 * time.Millisecond)
	tv.with(func() { tv.allow = "connect" })

	at = until(t, s, StepWindow)
	if at.Own != "127.0.0.1" || at.Typed != "" || !at.Fills {
		t.Errorf("status %+v", at)
	}
	untilTrue(t, s, "the window", func(Status) (open bool) { tv.with(func() { open = tv.window == 1 }); return })
	do(t, s, DoOpened, "")
	if at = until(t, s, StepRestart); at.Again || at.Typed != "" {
		t.Errorf("status %+v", at)
	}
	tv.with(func() { tv.off = true })
	if at = until(t, s, StepStarting); !at.Account {
		t.Error("does not ask for the sign-in while the TV starts")
	}
	// Off and on again without a restart.
	tv.with(func() { tv.off = false })
	if at = until(t, s, StepRestart); !at.Again {
		t.Error("does not say that the TV did not restart")
	}
	tv.with(func() { tv.off = true })
	until(t, s, StepStarting)
	tv.boot()
	tv.with(func() { tv.off = false })

	until(t, s, StepAccount)
	signsIn(t, s, `{"access_token":"good","userId":"user1"}`)
	if at = s.Status(); at.Step != StepAccount || at.Error != "no_email" {
		t.Errorf("an account without an address: %+v", at)
	}
	signsIn(t, s, pretendAccount)
	untilTrue(t, s, "the wait for the file", func(at Status) bool { return at.File })
	app, files := pretendApp(t)
	do(t, s, DoFile, app)
	if at = until(t, s, StepDone); at.Progress != 1 || at.File || at.Account {
		t.Errorf("status %+v", at)
	}
	do(t, s, DoLaunch, "")
	untilTrue(t, s, "the start of the app", func(Status) (started bool) {
		tv.with(func() { started = slices.Contains(tv.commands, "0 was_execute com.xyverion.otakase") })
		return
	})

	const path = "/home/owner/share/tmp/sdk_tools/com.xyverion.otakase.tpk"
	tv.with(func() {
		if !slices.Contains(tv.commands, "0 vd_appinstall com.xyverion.otakase "+path) {
			t.Errorf("commands %q", tv.commands)
		}
		checkPackage(t, tv.pushed[path], files, samsung)
	})
	if left, _ := filepath.Glob(filepath.Join(folder, "*.tpk")); len(left) > 0 {
		t.Errorf("left %q behind", left)
	}
	info, err := os.Stat(filepath.Join(folder, "samsung-tv.json"))
	if err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("the key is kept as %v, %v", info, err)
	}

	// The next app goes without any step on the TV or at Samsung.
	s.Close()
	asked := len(samsung.asked)
	s = begin(t, tv.places(samsung.URL), folder)
	do(t, s, DoFile, app)
	until(t, s, StepDone)
	if len(samsung.asked) != asked {
		t.Errorf("asked Samsung again: %q", samsung.asked)
	}
}

func TestSetupByHand(t *testing.T) {
	quick(t)
	tv, samsung := newPretendTV(t), newPretendSamsung(t)
	s := begin(t, tv.places(samsung.URL), t.TempDir())

	// This TV does not let a remote open Apps, so no key may go out before
	// the person did.
	until(t, s, StepApps)
	tv.with(func() {
		if len(tv.keys) > 0 {
			t.Errorf("pressed %q outside Apps", tv.keys)
		}
		tv.apps = true
	})
	do(t, s, DoOpened, "")
	if at := until(t, s, StepWindow); at.ByHand {
		t.Error("the phone can type here")
	}
	untilTrue(t, s, "the window", func(Status) (open bool) { tv.with(func() { open = tv.window == 1 }); return })
	// The window did not come: App Settings, then the TV's own remote.
	do(t, s, DoMissing, "")
	until(t, s, StepSettings)
	do(t, s, DoOpened, "")
	until(t, s, StepWindow)
	do(t, s, DoMissing, "")
	until(t, s, StepCode)
	do(t, s, DoOpened, "")
	until(t, s, StepWindow)
	do(t, s, DoMissing, "")
	until(t, s, StepApps)

	do(t, s, DoByHand, "")
	untilTrue(t, s, "by hand", func(at Status) bool { return at.ByHand && at.Step == StepApps })
	do(t, s, DoOpened, "")
	until(t, s, StepCode)
	do(t, s, DoOpened, "")
	if at := until(t, s, StepWindow); at.Fills {
		t.Error("offers to fill the window in without a remote")
	}
	do(t, s, DoOpened, "")
	until(t, s, StepDeveloper)
	tv.with(func() { tv.mode, tv.host = true, "127.0.0.42" })
	if at := until(t, s, StepAddress); !at.ByHand {
		t.Error("does not say that the code has to be typed again")
	}
	tv.with(func() { tv.host = "127.0.0.1" })
	until(t, s, StepRestart)
}

func TestSetupFillsTheWindowIn(t *testing.T) {
	quick(t)
	samsung := newPretendSamsung(t)
	begins := func(change func(*pretendTV)) (*pretendTV, *Setup) {
		tv := newPretendTV(t)
		tv.with(func() { tv.opens = true; change(tv) })
		s := begin(t, tv.places(samsung.URL), t.TempDir())
		until(t, s, StepWindow)
		return tv, s
	}
	opened := func(tv *pretendTV, s *Setup, times int) {
		t.Helper()
		untilTrue(t, s, "the window", func(at Status) (open bool) {
			tv.with(func() { open = tv.window == times && tv.form != nil })
			return open && at.Step == StepWindow
		})
	}

	// An old address in there already.
	tv, s := begins(func(tv *pretendTV) { tv.mode, tv.host = true, "127.0.0.42" })
	do(t, s, DoOpened, "")
	until(t, s, StepRestart)
	tv.with(func() {
		if !tv.mode || tv.host != "127.0.0.1" {
			t.Errorf("typed %q, on: %t", tv.host, tv.mode)
		}
	})

	// A TV that takes the number only from its keyboard: the second way.
	tv, s = begins(func(tv *pretendTV) { tv.asks = true })
	do(t, s, DoOpened, "")
	opened(tv, s, 2)
	if at := s.Status(); !at.Fills || at.Typed != "0.0.0.0" {
		t.Errorf("status %+v", at)
	}
	do(t, s, DoOpened, "")
	until(t, s, StepRestart)

	// One that takes it from neither: the person looks again and goes on.
	tv, s = begins(func(tv *pretendTV) { tv.stuck = true })
	do(t, s, DoOpened, "")
	opened(tv, s, 2)
	do(t, s, DoOpened, "")
	untilTrue(t, s, "the end of its ways", func(at Status) bool { return at.Step == StepWindow && !at.Fills })
	do(t, s, DoOpened, "")
	until(t, s, StepAddress)
}

// The phone opened Apps and typed the code, but no window came: Apps is open
// already, so App Settings comes next.
func TestSetupGoesOnToAppSettings(t *testing.T) {
	quick(t)
	tv, samsung := newPretendTV(t), newPretendSamsung(t)
	tv.with(func() { tv.opens = true })
	s := begin(t, tv.places(samsung.URL), t.TempDir())
	until(t, s, StepWindow)
	do(t, s, DoMissing, "")
	until(t, s, StepSettings)
}

// TVs of 2026 take the code in App Settings alone.
func TestSetupOfANewerTV(t *testing.T) {
	quick(t)
	samsung := newPretendSamsung(t)
	for _, opens := range []bool{true, false} {
		tv := newPretendTV(t)
		tv.with(func() { tv.opens, tv.model = opens, "26_PONTUSM_MINILED" })
		s := begin(t, tv.places(samsung.URL), t.TempDir())
		if !opens {
			until(t, s, StepApps)
			do(t, s, DoOpened, "")
		}
		until(t, s, StepSettings)
		tv.with(func() {
			if len(tv.keys) > 0 {
				t.Errorf("pressed %q before App Settings", tv.keys)
			}
			tv.apps = true
		})
		do(t, s, DoOpened, "")
		until(t, s, StepWindow)
	}
}

func TestSetupRefusedOnTV(t *testing.T) {
	quick(t)
	tv, samsung := newPretendTV(t), newPretendSamsung(t)
	tv.with(func() { tv.allow = "deny" })
	s := begin(t, tv.places(samsung.URL), t.TempDir())
	until(t, s, StepRefused)
	tv.with(func() { tv.allow = "connect" })
	do(t, s, DoAgain, "")
	until(t, s, StepApps)
	tv.with(func() { tv.standby = true })
	until(t, s, StepOff)
	tv.with(func() { tv.standby, tv.off = false, true })
	until(t, s, StepLost)
	tv.with(func() { tv.off = false })
	until(t, s, StepApps)
	// The TV gave a token at the first Allow, and got it back after.
	untilTrue(t, s, "the token", func(Status) (back bool) {
		tv.with(func() { back = tv.tokens[len(tv.tokens)-1] == "12345678" })
		return
	})
}

func TestSetupSignInAgainAndOtherCopy(t *testing.T) {
	quick(t)
	tv, samsung := newPretendTV(t), newPretendSamsung(t)
	tv.ready()
	tv.with(func() {
		tv.asksWho = true
		tv.answers = []string{"app_id[com.xyverion.otakase] installing[9]\n" +
			"app_id[com.xyverion.otakase] install failed[118, -12], reason: Check certificate error : " +
			":Mismatched, same id and different certificate:<-10>\nspend time for wascmd is [6200]ms\n"}
	})
	samsung.refuse = "old"
	app, _ := pretendApp(t)
	s := begin(t, tv.places(samsung.URL), t.TempDir())
	do(t, s, DoFile, app)
	until(t, s, StepAccount)
	signsIn(t, s, strings.Replace(pretendAccount, "good", "old", 1))
	untilTrue(t, s, "the second sign-in", func(at Status) bool {
		return at.Step == StepAccount && at.Account && at.Error == "sign_in"
	})
	signsIn(t, s, pretendAccount)

	until(t, s, StepReplace)
	do(t, s, DoReplace, "")
	until(t, s, StepDone)
	tv.with(func() {
		if !slices.Contains(tv.commands, "0 vd_appuninstall com.xyverion.otakase") {
			t.Errorf("commands %q", tv.commands)
		}
	})
}

func TestSetupStopsForAFullTV(t *testing.T) {
	quick(t)
	tv, samsung := newPretendTV(t), newPretendSamsung(t)
	tv.ready()
	tv.with(func() { tv.answers = []string{"app_id[x] installing[9]\ndownload failed[116]\n"} })
	app, _ := pretendApp(t)
	s := begin(t, tv.places(samsung.URL), t.TempDir())
	do(t, s, DoFile, app)
	signsIn(t, s, pretendAccount)
	if at := until(t, s, StepFailed); at.Error != RefusedSpace {
		t.Errorf("failed with %q: %s", at.Error, at.Detail)
	}
	do(t, s, DoAgain, "")
	until(t, s, StepDone)
}

// checkPackage does what a TV does with a signed package, by its own means.
func checkPackage(t *testing.T, data []byte, files map[string]string, samsung *pretendSamsung) {
	t.Helper()
	in, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		t.Fatal(err)
	}
	got := map[string][]byte{}
	for _, f := range in.File {
		r, err := f.Open()
		if err != nil {
			t.Fatal(err)
		}
		got[f.Name], _ = io.ReadAll(r)
	}
	if len(in.File) != len(files)+2 || in.File[0].Name != authorSignature || in.File[1].Name != distributorSignature {
		t.Errorf("%d files, first %s", len(in.File), in.File[0].Name)
	}
	for name, text := range files {
		if string(got[name]) != text {
			t.Errorf("%s changed", name)
		}
	}
	checkSignature(t, got[authorSignature], got, len(files), samsung.author.certificate)
	leaf := checkSignature(t, got[distributorSignature], got, len(files)+1, samsung.public.certificate)
	if tvs := certifiedTVs(leaf.Raw); !slices.Equal(tvs, []string{pretendDUID}) {
		t.Errorf("signed for %q", tvs)
	}
}

func checkSignature(t *testing.T, text []byte, files map[string][]byte, count int, by *x509.Certificate) *x509.Certificate {
	t.Helper()
	var signature struct {
		ID         string `xml:"Id,attr"`
		SignedInfo struct {
			Reference []struct {
				URI         string `xml:"URI,attr"`
				DigestValue string
			}
		}
		SignatureValue string
		KeyInfo        struct {
			X509Data struct{ X509Certificate []string }
		}
	}
	if err := xml.Unmarshal(text, &signature); err != nil {
		t.Fatal(err)
	}
	between := func(from, to string) []byte {
		_, rest, _ := bytes.Cut(text, []byte("<"+from))
		inside, _, _ := bytes.Cut(rest, []byte("</"+to+">"))
		// Taken out of the document, the element carries the namespace.
		return slices.Concat([]byte("<"+from+` xmlns="http://www.w3.org/2000/09/xmldsig#"`), inside, []byte("</"+to+">"))
	}
	var chain []*x509.Certificate
	for _, c := range signature.KeyInfo.X509Data.X509Certificate {
		der, err := base64.StdEncoding.DecodeString(strings.ReplaceAll(c, "\n", ""))
		if err != nil {
			t.Fatal(err)
		}
		parsed, err := x509.ParseCertificate(der)
		if err != nil {
			t.Fatal(err)
		}
		chain = append(chain, parsed)
	}
	if len(chain) != 2 || !chain[1].Equal(by) || chain[0].CheckSignatureFrom(by) != nil {
		t.Fatalf("chain of %d", len(chain))
	}
	value, _ := base64.StdEncoding.DecodeString(signature.SignatureValue)
	sum := sha512.Sum512(between("SignedInfo", "SignedInfo"))
	if err := rsa.VerifyPKCS1v15(chain[0].PublicKey.(*rsa.PublicKey), crypto.SHA512, sum[:], value); err != nil {
		t.Errorf("%s: %v", signature.ID, err)
	}
	references := signature.SignedInfo.Reference
	if len(references) != count+1 {
		t.Errorf("%s covers %d files, want %d", signature.ID, len(references)-1, count)
	}
	for _, reference := range references {
		name, err := url.PathUnescape(reference.URI)
		if err != nil {
			t.Fatal(err)
		}
		content, there := files[name]
		if name == "#prop" {
			content, there = between("Object", "Object"), true
		}
		sum := sha512.Sum512(content)
		if !there || base64.StdEncoding.EncodeToString(sum[:]) != reference.DigestValue {
			t.Errorf("%s: wrong sum for %s", signature.ID, name)
		}
	}
	if signature.ID == "DistributorSignature" && references[0].URI != authorSignature {
		t.Errorf("the author's signature is not first but %s", references[0].URI)
	}
	return chain[0]
}

func TestJudge(t *testing.T) {
	for said, want := range map[string]string{
		"app_id[a.b] installing[100]\napp_id[a.b] install completed\nspend time for wascmd is [1]ms": "",
		"app_id[a.b] installing[9]\ndownload failed[116]":                                            RefusedSpace,
		"install failed[118, -11], reason: Author certificate not match":                             RefusedOtherCopy,
		"install failed[118012]": RefusedOtherCopy,
		"install failed[118, -12], reason: Check certificate error : :Certificate is not valid yet:<-7>":       RefusedCertificate,
		"install failed[118, -12], reason: Check certificate error : :same id and different certificate:<-10>": RefusedOtherCopy,
		"install failed[118, -4], reason: Operation not allowed":                                               RefusedSystem,
		"install failed[118], reason: something":                                                               RefusedOther,
		"":                                                                                                     RefusedOther,
	} {
		var refusal *Refusal
		if err := judge(said); (want == "") != (err == nil) || errors.As(err, &refusal) && refusal.Code != want {
			t.Errorf("%q: %v, want %q", said, err, want)
		}
	}
}

func TestReadKnowsOldTVs(t *testing.T) {
	for model, want := range map[string]int{"19_MUSEM_UHD": 2019, "24_PONTUSM_QTV_8k": 2024, "QE55": 0, "": 0} {
		if got := modelYear(model); got != want {
			t.Errorf("%q is from %d, want %d", model, got, want)
		}
	}
}

func TestAuthoritiesAreSamsungs(t *testing.T) {
	want := []string{"Samsung VD Author CA", "VD DEVELOPER Public CA Class"}
	var names []string
	for _, c := range certificates(t, authoritiesPEM) {
		names = append(names, c.Subject.CommonName)
	}
	if !slices.Equal(names, want) {
		t.Errorf("authorities %q", names)
	}
}

func certificates(t *testing.T, text []byte) (all []*x509.Certificate) {
	t.Helper()
	for {
		var block *pem.Block
		if block, text = pem.Decode(text); block == nil {
			return all
		}
		c, err := x509.ParseCertificate(block.Bytes)
		if err != nil {
			t.Fatal(err)
		}
		all = append(all, c)
	}
}
