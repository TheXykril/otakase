package samsungtv

import (
	"context"
	"crypto/tls"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/url"
	"sync"
	"sync/atomic"
	"time"

	"github.com/gorilla/websocket"
)

var (
	// ErrRefused means that somebody pressed Deny on the TV, or has turned
	// this device away before.
	ErrRefused = errors.New("the TV refused this device")
	// ErrNotAllowed means that nobody answered the TV's question.
	ErrNotAllowed = errors.New("nobody pressed Allow on the TV")
)

// remoteName is what the TV shows when it asks whether to allow this device.
const remoteName = "Otakase"

// keyGap is the pause between two keys. A TV drops some of those that come
// faster.
var keyGap = 350 * time.Millisecond

// remote presses the TV's keys.
type remote struct {
	conn *websocket.Conn
	// token lets this device in without the question next time.
	token string
	// gone is closed when the TV hung up.
	gone chan struct{}
	// keyboard is set while the TV shows its own keyboard, which takes text.
	keyboard atomic.Bool
	mu       sync.Mutex
}

// openRemote connects to the TV's remote channel. The first time the TV asks
// whether to allow this device, and openRemote waits for the answer.
func (p Places) openRemote(ctx context.Context, tv TV, token string) (*remote, error) {
	at := url.URL{Scheme: "ws", Host: p.at(tv.Address, p.Remote), Path: "/api/v2/channels/samsung.remote.control"}
	dialer := websocket.Dialer{HandshakeTimeout: 10 * time.Second}
	if tv.secure {
		at.Scheme, at.Host = "wss", p.at(tv.Address, p.SecureRemote)
		// A TV signs its own certificate, so there is nothing to check it
		// against. All that goes over this line are key presses.
		dialer.TLSClientConfig = &tls.Config{InsecureSkipVerify: true, CipherSuites: everyCipher()}
	}
	query := url.Values{"name": {base64.StdEncoding.EncodeToString([]byte(remoteName))}}
	if token != "" {
		query.Set("token", token)
	}
	at.RawQuery = query.Encode()
	conn, resp, err := dialer.DialContext(ctx, at.String(), http.Header{})
	if resp != nil {
		resp.Body.Close()
	}
	if err != nil {
		return nil, err
	}
	conn.SetReadLimit(1 << 20)
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	r := &remote{conn: conn, token: token, gone: make(chan struct{})}
	if err := r.waitForAllow(); err != nil {
		conn.Close()
		if ctx.Err() != nil {
			err = ctx.Err()
		}
		stop()
		return nil, err
	}
	if !stop() {
		return nil, ctx.Err()
	}
	// Reading on answers the TV's pings and notices when it hangs up.
	go func() {
		defer close(r.gone)
		for {
			_, message, err := conn.ReadMessage()
			if err != nil {
				return
			}
			var event struct {
				Event string `json:"event"`
			}
			// What does not parse has no event.
			_ = json.Unmarshal(message, &event)
			switch event.Event {
			case "ms.remote.imeStart":
				r.keyboard.Store(true)
			case "ms.remote.imeEnd":
				r.keyboard.Store(false)
			}
		}
	}()
	return r, nil
}

func (r *remote) waitForAllow() error {
	for {
		_, message, err := r.conn.ReadMessage()
		if err != nil {
			return err
		}
		var event struct {
			Event string `json:"event"`
			Data  struct {
				Token flexible `json:"token"`
			} `json:"data"`
		}
		// The data of other events can be a list or text.
		if json.Unmarshal(message, &event) != nil && event.Event == "" {
			continue
		}
		switch event.Event {
		case "ms.channel.connect":
			if event.Data.Token != "" {
				r.token = string(event.Data.Token)
			}
			return nil
		case "ms.channel.unauthorized":
			return ErrRefused
		case "ms.channel.timeOut":
			return ErrNotAllowed
		}
	}
}

// everyCipher is every cipher Go knows. Some TVs only have old ones, which
// Go leaves out unless asked.
func everyCipher() []uint16 {
	var ids []uint16
	for _, suite := range append(tls.CipherSuites(), tls.InsecureCipherSuites()...) {
		ids = append(ids, suite.ID)
	}
	return ids
}

func (r *remote) close() { r.conn.Close() }

// alive reports whether the TV still listens.
func (r *remote) alive() bool {
	select {
	case <-r.gone:
		return false
	default:
		return true
	}
}

func (r *remote) send(method string, params map[string]any) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
	return r.conn.WriteJSON(map[string]any{"method": method, "params": params})
}

// press sends keys such as KEY_1 one after another.
func (r *remote) press(ctx context.Context, keys ...string) error {
	for i, key := range keys {
		if i > 0 && !sleep(ctx, keyGap) {
			return ctx.Err()
		}
		err := r.send("ms.remote.control", map[string]any{
			"Cmd": "Click", "DataOfCmd": key, "Option": "false", "TypeOfRemote": "SendRemoteKey",
		})
		if err != nil {
			return err
		}
	}
	return nil
}

// write puts text into the field that the TV's keyboard is open for, and
// closes the keyboard.
func (r *remote) write(text string) error {
	err := r.send("ms.remote.control", map[string]any{
		"Cmd": base64.StdEncoding.EncodeToString([]byte(text)), "DataOfCmd": "base64", "TypeOfRemote": "SendInputString",
	})
	if err != nil {
		return err
	}
	return r.send("ms.remote.control", map[string]any{"TypeOfRemote": "SendInputEnd"})
}

// launch asks the TV to open one of its own apps. It does not say whether it
// did.
func (r *remote) launch(app string) error {
	return r.send("ms.channel.emit", map[string]any{
		"event": "ed.apps.launch", "to": "host",
		"data": map[string]any{"appId": app, "action_type": "NATIVE_LAUNCH"},
	})
}

// onScreen reports whether the TV says that app is what it shows. A TV that
// does not answer the question counts as no.
func (p Places) onScreen(ctx context.Context, address, app string) bool {
	ctx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet,
		"http://"+p.at(address, p.API)+"/api/v2/applications/"+url.PathEscape(app), nil)
	if err != nil {
		return false
	}
	client := &http.Client{Transport: &http.Transport{DisableKeepAlives: true}}
	resp, err := client.Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	var state struct {
		Visible flexible `json:"visible"`
	}
	return resp.StatusCode == http.StatusOK && json.NewDecoder(resp.Body).Decode(&state) == nil && state.Visible.on()
}

// sleep waits for d, or returns false as soon as ctx ends.
func sleep(ctx context.Context, d time.Duration) bool {
	select {
	case <-ctx.Done():
		return false
	case <-time.After(d):
		return true
	}
}
