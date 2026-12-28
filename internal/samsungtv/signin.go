package samsungtv

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"io"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"sync"
	"time"
)

// The sign-in page that Samsung made for its developer tools. It hands the
// account to a program on the same device, at an address that is fixed for
// this client.
const (
	signInGate   = "https://account.samsung.com/accounts/be1dce529476c1a6d407c4c7578c31bd/signInGate"
	signInClient = "v285zxnl3h"
	signedInPath = "/signin/callback"
)

// signIn waits on this device for what the sign-in page hands over.
type signIn struct {
	server *http.Server
	port   int

	mu sync.Mutex
	// state is the secret of the page opened last. Only an answer that knows
	// it counts, and only once.
	state string
}

// openSignIn listens for the page's answer, which goes to accept.
func openSignIn(port int, accept func(code string) error) (*signIn, error) {
	in := &signIn{}
	mux := http.NewServeMux()
	mux.HandleFunc("POST "+signedInPath, func(w http.ResponseWriter, r *http.Request) {
		r.Body = http.MaxBytesReader(w, r.Body, 64<<10)
		if err := r.ParseForm(); err != nil || !in.knows(r.PostForm.Get("state")) {
			http.Error(w, "This sign-in page is too old. Open it again.", http.StatusForbidden)
			return
		}
		text := "Signed in. Go back to Otakase."
		if accept(r.PostForm.Get("code")) != nil {
			text = "That did not work. Go back to Otakase."
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		io.WriteString(w, `<!doctype html><meta name="viewport" content="width=device-width">`+
			`<body style="background:#080707;color:#f3ede6;font:20px sans-serif;padding:24px">`+text)
	})
	in.server = &http.Server{Handler: mux, ReadTimeout: 20 * time.Second}
	// A browser takes either address for "localhost".
	four, err := net.Listen("tcp4", net.JoinHostPort("127.0.0.1", strconv.Itoa(port)))
	if err != nil {
		return nil, err
	}
	in.port = four.Addr().(*net.TCPAddr).Port
	go in.server.Serve(four)
	if six, err := net.Listen("tcp6", net.JoinHostPort("::1", strconv.Itoa(in.port))); err == nil {
		go in.server.Serve(six)
	}
	return in, nil
}

func (in *signIn) knows(state string) bool {
	in.mu.Lock()
	defer in.mu.Unlock()
	known := in.state != "" && subtle.ConstantTimeCompare([]byte(state), []byte(in.state)) == 1
	if known {
		in.state = ""
	}
	return known
}

// page is the address of a new sign-in page.
func (in *signIn) page() string {
	secret := make([]byte, 16)
	rand.Read(secret)
	in.mu.Lock()
	defer in.mu.Unlock()
	in.state = hex.EncodeToString(secret)
	return signInGate + "?" + url.Values{
		"locale":       {""},
		"clientId":     {signInClient},
		"redirect_uri": {"http://localhost:" + strconv.Itoa(in.port) + signedInPath},
		"state":        {in.state},
		"tokenType":    {"TOKEN"},
	}.Encode()
}

// SignIn returns the address of Samsung's sign-in page. Once somebody signed
// in there, the setup goes on by itself.
func (s *Setup) SignIn() (string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.signIn == nil {
		in, err := openSignIn(s.places.SignIn, s.signedIn)
		if err != nil {
			return "", err
		}
		s.signIn = in
	}
	return s.signIn.page(), nil
}

// signedIn takes the account that the sign-in page handed over.
func (s *Setup) signedIn(code string) error {
	account, err := parseAccount(code)
	if err != nil {
		s.log("sign-in: " + err.Error())
		s.set(func(at *Status) { at.Error = reason(err) })
		return err
	}
	s.mu.Lock()
	s.account = &account
	s.status.Account, s.status.Error = false, ""
	s.mu.Unlock()
	s.wake()
	return nil
}
