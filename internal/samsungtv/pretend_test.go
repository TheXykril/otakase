package samsungtv

import (
	"archive/zip"
	"bytes"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/binary"
	"encoding/pem"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/thexykril/otakase/internal/adb"
)

const pretendDUID = "2PRETENDTVDUID"

// pretendTV answers like a Samsung TV: the web API, the remote channel and,
// once Developer Mode is on and the TV restarted, the developer port.
type pretendTV struct {
	t         *testing.T
	api       *httptest.Server
	remote    *httptest.Server
	developer net.Listener
	// port is where the developer port answers after boot.
	port string

	mu sync.Mutex
	// off makes the API hang up, like a TV that restarts.
	off, standby bool
	mode         bool
	host         string
	// opens is set for a TV whose Apps page a remote can open.
	opens, apps bool
	// allow is what the person answers to the question on the TV.
	allow  string
	tokens []string
	keys   []string
	model  string
	// window counts how often the code was typed in Apps, form is what it
	// opened, note the TV's words about a restart, which come after it.
	window int
	form   *pretendForm
	note   bool
	// asks is set for a TV that takes a number only from its keyboard, stuck
	// for one that takes none from a remote.
	asks, stuck bool
	// asksWho makes the developer port ask for a key first.
	asksWho  bool
	pushed   map[string][]byte
	answers  []string
	commands []string
}

func newPretendTV(t *testing.T) *pretendTV {
	tv := &pretendTV{t: t, allow: "connect", pushed: map[string][]byte{}, host: "0.0.0.0", model: "25_PONTUSM_MINILED"}
	tv.api = httptest.NewServer(http.HandlerFunc(tv.serveAPI))
	tv.remote = httptest.NewTLSServer(http.HandlerFunc(tv.serveRemote))
	tv.remote.Config.ErrorLog = nil
	tv.listen("127.0.0.1:0")
	tv.port = tv.developer.Addr().String()
	tv.developer.Close()
	t.Cleanup(func() {
		tv.developer.Close()
		tv.remote.CloseClientConnections()
		tv.remote.Close()
		tv.api.Close()
	})
	return tv
}

func (tv *pretendTV) listen(at string) {
	var err error
	if tv.developer, err = net.Listen("tcp", at); err != nil {
		tv.t.Fatal(err)
	}
}

// boot opens the developer port, as a restart does in Developer Mode.
func (tv *pretendTV) boot() {
	tv.listen(tv.port)
	go func(at net.Listener) {
		for {
			conn, err := at.Accept()
			if err != nil {
				return
			}
			go tv.serveDeveloper(conn)
		}
	}(tv.developer)
}

func portOf(t *testing.T, address string) int {
	t.Helper()
	if at, err := url.Parse(address); err == nil && at.Host != "" {
		address = at.Host
	}
	_, port, err := net.SplitHostPort(address)
	if err != nil {
		t.Fatal(err)
	}
	n, _ := strconv.Atoi(port)
	return n
}

func (tv *pretendTV) places(certificates string) Places {
	return Places{
		API: portOf(tv.t, tv.api.URL), SecureRemote: portOf(tv.t, tv.remote.URL),
		Developer: portOf(tv.t, tv.port), Certificates: certificates,
	}
}

// with changes the TV, or reads it, without racing its servers.
func (tv *pretendTV) with(do func()) {
	tv.mu.Lock()
	defer tv.mu.Unlock()
	do()
}

func (tv *pretendTV) serveAPI(w http.ResponseWriter, r *http.Request) {
	tv.mu.Lock()
	defer tv.mu.Unlock()
	if tv.off {
		conn, _, _ := w.(http.Hijacker).Hijack()
		conn.Close()
		return
	}
	if app, ok := strings.CutPrefix(r.URL.Path, "/api/v2/applications/"); ok {
		if app != "org.volt.apps" {
			http.NotFound(w, r)
			return
		}
		fmt.Fprintf(w, `{"id":%q,"running":true,"visible":%t}`, app, tv.apps)
		return
	}
	mode, power := "0", "on"
	if tv.mode {
		mode = "1"
	}
	if tv.standby {
		power = "standby"
	}
	fmt.Fprintf(w, `{"device":{"OS":"Tizen","PowerState":%q,"TokenAuthSupport":"true","developerIP":%q,"developerMode":%q,
		"duid":"uuid:pretend","id":"uuid:pretend","model":%q,"modelName":"QE55QN80FAUXXH",
		"name":"[TV] Mum&#39;s TV","type":"Samsung SmartTV"},"isSupport":"{\"remote_available\":\"true\"}"}`, power, tv.host, mode, tv.model)
}

func (tv *pretendTV) serveRemote(w http.ResponseWriter, r *http.Request) {
	conn, err := (&websocket.Upgrader{}).Upgrade(w, r, nil)
	if err != nil {
		return
	}
	defer conn.Close()
	name, _ := base64.StdEncoding.DecodeString(r.URL.Query().Get("name"))
	if string(name) != "Otakase" {
		tv.t.Errorf("the TV shows the name %q", name)
	}
	var allow string
	tv.with(func() {
		allow = tv.allow
		tv.tokens = append(tv.tokens, r.URL.Query().Get("token"))
	})
	conn.WriteMessage(websocket.TextMessage, []byte(`{"event":"ms.channel.clientConnect","data":[1]}`))
	switch allow {
	case "connect":
		conn.WriteJSON(map[string]any{"event": "ms.channel.connect", "data": map[string]any{"token": 12345678}})
	case "deny":
		conn.WriteJSON(map[string]any{"event": "ms.channel.unauthorized"})
		return
	case "ignore":
		conn.WriteJSON(map[string]any{"event": "ms.channel.timeOut"})
		return
	}
	for {
		var message struct {
			Method string
			Params struct {
				Cmd, DataOfCmd, TypeOfRemote string
				Event                        string
				Data                         struct{ AppID string }
			}
		}
		if conn.ReadJSON(&message) != nil {
			return
		}
		tv.with(func() {
			if message.Params.Event == "ed.apps.launch" && message.Params.Data.AppID == "org.volt.apps" && tv.opens {
				tv.apps = true
			}
			switch message.Params.TypeOfRemote {
			case "SendInputString":
				text, _ := base64.StdEncoding.DecodeString(message.Params.Cmd)
				if tv.form == nil || !tv.form.keyboard {
					tv.t.Errorf("sent %q without a keyboard on the TV", text)
					return
				}
				tv.form.boxes[tv.form.column] = string(text)
			case "SendInputEnd":
				tv.form.keyboard = false
				conn.WriteJSON(map[string]any{"event": "ms.remote.imeEnd"})
			case "SendRemoteKey":
				tv.press(strings.TrimPrefix(message.Params.DataOfCmd, "KEY_"))
				if tv.form != nil && tv.form.keyboard {
					conn.WriteJSON(map[string]any{"event": "ms.remote.imeStart", "data": "MTI="})
				}
			}
		})
	}
}

// pretendForm is Developer Mode's window: On and Off, four boxes, OK and
// Cancel, laid out as in Samsung's guide.
type pretendForm struct {
	row, column int
	on          bool
	boxes       [4]string
	keyboard    bool
}

// press does what a key of the remote does. The caller holds the lock.
func (tv *pretendTV) press(key string) {
	tv.keys = append(tv.keys, key)
	at := tv.form
	switch {
	case at == nil && tv.note:
		tv.note = key != "ENTER"
	case at == nil:
		if key == "ENTER" {
			tv.t.Error("pressed OK behind the window")
		}
		if tv.apps && strings.HasSuffix(strings.Join(tv.keys, ""), "12345") {
			tv.window++
			tv.form = &pretendForm{row: 2, column: 1, on: tv.mode, boxes: [4]string{"0", "0", "0", "0"}}
		}
	case key == "UP" && at.row > 0:
		at.row, at.column = at.row-1, min(at.column, 1)
	case key == "DOWN" && at.row < 2:
		at.row, at.column = at.row+1, 1
	case key == "LEFT" && at.column > 0:
		at.column--
	case key == "RIGHT" && at.column < [3]int{1, 3, 1}[at.row]:
		at.column++
	case key == "ENTER" && at.row == 0:
		at.on = at.column == 0
	case key == "ENTER" && at.row == 1:
		at.keyboard = tv.asks
	case key == "ENTER" && at.column == 0:
		tv.note = at.on && !tv.mode
		tv.mode, tv.host, tv.form = at.on, strings.Join(at.boxes[:], "."), nil
	case key == "ENTER":
		tv.form = nil
	case len(key) == 1 && at.row == 1 && !tv.asks && !tv.stuck:
		box := &at.boxes[at.column]
		if *box == "0" {
			*box = ""
		}
		*box += key
		// A full box passes the focus on.
		if len(*box) == 3 && at.column < 3 {
			at.column++
		}
	}
}

func (tv *pretendTV) serveDeveloper(conn net.Conn) {
	defer conn.Close()
	var asks bool
	tv.with(func() { asks = tv.asksWho })
	d := adb.NewConn(conn, 2048)
	if f, err := d.Receive(); err != nil || f.Command != adb.CmdConnect {
		return
	}
	if asks {
		token := bytes.Repeat([]byte{7}, 20)
		d.Send(adb.Frame{Command: adb.CmdAuth, Arg0: adb.Token, Data: token})
		if f, _ := d.Receive(); f.Command != adb.CmdAuth || f.Arg0 != adb.Signature || len(f.Data) != 256 {
			tv.t.Errorf("the token came back as %#x %d", f.Command, f.Arg0)
		}
		d.Send(adb.Frame{Command: adb.CmdAuth, Arg0: adb.PublicKey})
		if f, _ := d.Receive(); f.Arg0 != adb.PublicKey || !bytes.HasSuffix(f.Data, []byte(" otakase@otakase\x00")) {
			tv.t.Errorf("no public key came")
		}
	}
	d.Send(adb.Frame{Command: adb.CmdConnect, Arg0: 0x01000000, Arg1: 2048, Data: []byte("device::QE55QN80F::0")})
	for {
		f, err := d.Receive()
		if err != nil {
			return
		}
		if f.Command != adb.CmdOpen {
			continue
		}
		service := strings.TrimSuffix(string(f.Data), "\x00")
		if service == "host:nothing" {
			d.Send(adb.Frame{Command: adb.CmdClose, Arg1: f.Arg0})
			continue
		}
		s, err := d.Answer(f)
		if err != nil {
			return
		}
		switch {
		case service == "sync:":
			tv.takeFile(s)
		case service == "capability:":
			said := "secure_protocol:enabled\nplatform_version:9.0\nsdk_toolpath:/home/owner/share/tmp/sdk_tools\n"
			s.Write(append(binary.LittleEndian.AppendUint16(nil, uint16(len(said))), said...))
		default:
			for _, piece := range tv.run(strings.TrimPrefix(service, "shell:")) {
				if _, err := s.Write([]byte(piece)); err != nil {
					return
				}
			}
		}
		s.Close()
	}
}

func (tv *pretendTV) run(command string) []string {
	tv.mu.Lock()
	defer tv.mu.Unlock()
	tv.commands = append(tv.commands, command)
	switch {
	case command == "0 getduid":
		return []string{"Failed open device: Operation not permitted\n", pretendDUID + "\n"}
	case strings.HasPrefix(command, "0 vd_appinstall "):
		answer := "app_id[com.xyverion.otakase] installing[9]\napp_id[com.xyverion.otakase] inst|alling[60]\n" +
			"app_id[com.xyverion.otakase] installing[100]\napp_id[com.xyverion.otakase] install completed\n"
		if len(tv.answers) > 0 {
			answer, tv.answers = tv.answers[0], tv.answers[1:]
		}
		return strings.Split(answer, "|")
	case strings.HasPrefix(command, "0 was_execute "):
		return []string{"com.xyverion.otakase launched\n"}
	}
	return []string{"spend time for wascmd is [10]ms\n"}
}

func (tv *pretendTV) takeFile(s *adb.Stream) {
	var path string
	var file bytes.Buffer
	for {
		var head [8]byte
		if _, err := io.ReadFull(s, head[:]); err != nil {
			return
		}
		data := make([]byte, binary.LittleEndian.Uint32(head[4:]))
		if _, err := io.ReadFull(s, data); err != nil {
			return
		}
		switch string(head[:4]) {
		case "SEND":
			path = string(data)
			if !strings.HasPrefix(path, "/home/owner/share/tmp/sdk_tools/") {
				why := "You cannot push files to this path"
				s.Write(append(binary.LittleEndian.AppendUint32([]byte("FAIL"), uint32(len(why))), why...))
				return
			}
		case "DATA":
			file.Write(data)
		case "DONE":
			tv.with(func() { tv.pushed[path] = file.Bytes() })
			s.Write([]byte("OKAY\x00\x00\x00\x00"))
			return
		}
	}
}

// pretendSamsung is the certificate service, with authorities of its own.
type pretendSamsung struct {
	*httptest.Server
	t      *testing.T
	author *pretendAuthority
	public *pretendAuthority

	mu    sync.Mutex
	asked []string
	// refuse is the token that Samsung no longer knows.
	refuse string
	// from is when the certificates start.
	from time.Time
}

type pretendAuthority struct {
	certificate *x509.Certificate
	key         *rsa.PrivateKey
}

func newAuthority(t *testing.T, name string) *pretendAuthority {
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	template := &x509.Certificate{
		SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: name},
		NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(1000 * time.Hour),
		IsCA: true, BasicConstraintsValid: true, KeyUsage: x509.KeyUsageCertSign,
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	certificate, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	return &pretendAuthority{certificate, key}
}

func newPretendSamsung(t *testing.T) *pretendSamsung {
	s := &pretendSamsung{
		t: t, author: newAuthority(t, "Pretend Author CA"), public: newAuthority(t, "Pretend Public CA"),
		from: time.Now().Add(-time.Minute),
	}
	s.Server = httptest.NewServer(http.HandlerFunc(s.serve))
	t.Cleanup(s.Close)
	real := authoritiesPEM
	t.Cleanup(func() { authoritiesPEM = real })
	authoritiesPEM = nil
	for _, a := range []*pretendAuthority{s.author, s.public} {
		authoritiesPEM = append(authoritiesPEM, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: a.certificate.Raw})...)
	}
	return s
}

func (s *pretendSamsung) serve(w http.ResponseWriter, r *http.Request) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.asked = append(s.asked, r.URL.Path)
	if r.FormValue("access_token") == s.refuse || r.FormValue("user_id") != "user1" {
		w.WriteHeader(http.StatusUnauthorized)
		io.WriteString(w, `{"error":{"code":"301","description":"Either userid or accesstoken is incorrect.","status":401}}`)
		return
	}
	if r.FormValue("platform") != "VD" {
		s.t.Errorf("platform %q", r.FormValue("platform"))
	}
	file, _, err := r.FormFile("csr")
	if err != nil {
		s.t.Error(err)
		return
	}
	text, _ := io.ReadAll(file)
	block, _ := pem.Decode(text)
	if block == nil {
		s.t.Errorf("no request in %q", text)
		return
	}
	request, err := x509.ParseCertificateRequest(block.Bytes)
	if err != nil || request.CheckSignature() != nil {
		s.t.Errorf("broken request: %v", err)
		return
	}
	by := s.author
	if r.URL.Path == "/distributors" {
		by = s.public
		if r.FormValue("privilege_level") != "public" || r.FormValue("developer_type") != "Individual" {
			s.t.Errorf("asked for a %q certificate", r.FormValue("privilege_level"))
		}
		if !strings.Contains(string(request.RawSubject), "mum@example.com") {
			s.t.Error("the request does not name the account's address")
		}
	}
	template := &x509.Certificate{
		SerialNumber: big.NewInt(int64(len(s.asked)) + 1), RawSubject: request.RawSubject,
		NotBefore: s.from, NotAfter: time.Now().Add(500 * time.Hour), ExtraExtensions: request.Extensions,
	}
	der, err := x509.CreateCertificate(rand.Reader, template, by.certificate, request.PublicKey, by.key)
	if err != nil {
		s.t.Error(err)
		return
	}
	pem.Encode(w, &pem.Block{Type: "CERTIFICATE", Bytes: der})
}

const pretendAccount = `{"access_token":"good","userId":"user1","inputEmailID":"mum@example.com","token_type":"bearer"}`

// pretendApp is a small .tpk that somebody else signed before.
func pretendApp(t *testing.T) (path string, files map[string]string) {
	files = map[string]string{
		"tizen-manifest.xml": `<?xml version="1.0" encoding="utf-8"?>
<manifest package="com.xyverion.otakase" version="27.1.0" api-version="6.0" xmlns="http://tizen.org/ns/packages"></manifest>`,
		"lib/libotakasecore.so":        strings.Repeat("core", 60_000),
		"res/a name & more/100%.txt":   "odd name",
		"shared/res/ic_launcher.png":   "picture",
		"res/flutter_assets/empty.txt": "",
	}
	path = filepath.Join(t.TempDir(), "otakase-samsung-tv.tpk")
	out, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	defer out.Close()
	w := zip.NewWriter(out)
	for _, old := range []string{"author-signature.xml", "signature1.xml"} {
		f, _ := w.Create(old)
		io.WriteString(f, "<Signature>old</Signature>")
	}
	for name, text := range files {
		f, _ := w.Create(name)
		io.WriteString(f, text)
	}
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	return path, files
}
