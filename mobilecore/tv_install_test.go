package mobilecore

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/thexykril/otakase/internal/adb"
	"github.com/thexykril/otakase/internal/androidtv"
)

func TestTVInstallOperations(t *testing.T) {
	tv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		io.WriteString(w, `{"device":{"type":"Samsung SmartTV","name":"[TV] Living room","model":"19_MUSEM_UHD","developerMode":"0"}}`)
	}))
	defer tv.Close()
	at, err := url.Parse(tv.URL)
	if err != nil {
		t.Fatal(err)
	}
	was := samsungPlaces
	defer func() { samsungPlaces = was }()
	samsungPlaces.API, _ = strconv.Atoi(at.Port())
	samsungPlaces.SignIn = 0

	core := NewCore()
	defer core.Close()
	ask := func(operation string, in tvInstallRequest) (data map[string]any, code string) {
		t.Helper()
		request, err := json.Marshal(map[string]any{"version": 1, "operation": operation, "tv_install": in})
		if err != nil {
			t.Fatal(err)
		}
		var out struct {
			Data  map[string]any
			Error struct{ Code string }
		}
		if err := json.Unmarshal([]byte(core.Result(core.Start(string(request)))), &out); err != nil {
			t.Fatal(err)
		}
		return out.Data, out.Error.Code
	}

	if _, code := ask("tv_install_status", tvInstallRequest{}); code != "invalid_request" {
		t.Errorf("a status without a TV: %q", code)
	}
	if _, code := ask("tv_install_find", tvInstallRequest{Own: "203.0.113.7"}); code != "no_network" {
		t.Errorf("looking outside a home network: %q", code)
	}
	if _, code := ask("tv_install_start", tvInstallRequest{Address: "127.0.0.1"}); code != "tv_error" {
		t.Errorf("a start without a folder: %q", code)
	}
	data, code := ask("tv_install_start", tvInstallRequest{Address: "127.0.0.1", Folder: t.TempDir()})
	if code != "" || data["step"] != "look" {
		t.Fatalf("start gave %v %q", data, code)
	}
	// The TV is from 2019, which the setup says by itself.
	for end := time.Now().Add(10 * time.Second); data["step"] != "failed" && time.Now().Before(end); time.Sleep(5 * time.Millisecond) {
		data, _ = ask("tv_install_status", tvInstallRequest{})
	}
	if data["kind"] != "samsung" || data["step"] != "failed" || data["error"] != "too_old" {
		t.Errorf("status %v", data)
	}
	if _, code := ask("tv_install_do", tvInstallRequest{Action: "dance"}); code != "tv_error" {
		t.Errorf("an unknown action: %q", code)
	}
	if data, code := ask("tv_install_sign_in", tvInstallRequest{}); !strings.HasPrefix(fmt.Sprint(data["address"]), "https://account.samsung.com/") {
		t.Errorf("the sign-in page is %v %q", data, code)
	}
	if data, _ := ask("tv_install_stop", tvInstallRequest{}); data["stopped"] != true {
		t.Errorf("stop gave %v", data)
	}

	// Without the Samsung TV, the same address is a box that speaks adb.
	tv.Close()
	box, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer box.Close()
	go func() {
		for {
			conn, err := box.Accept()
			if err != nil {
				return
			}
			d := adb.NewConn(conn, 4096)
			d.Receive()
			d.Send(adb.Frame{Command: adb.CmdAuth, Arg0: adb.Token, Data: make([]byte, 20)})
			d.Receive()
			conn.Close()
		}
	}()
	wasAndroid := androidPlaces
	defer func() { androidPlaces = wasAndroid }()
	androidPlaces = androidtv.Places{
		Remote: 1, About: 1, Developer: box.Addr().(*net.TCPAddr).Port,
		Announced: func(context.Context, string) map[string]int { return nil },
	}
	if _, code := ask("tv_install_start", tvInstallRequest{Address: "127.0.0.1", Folder: t.TempDir()}); code != "tv_error" {
		t.Errorf("a start without the app's file: %q", code)
	}
	app := filepath.Join(t.TempDir(), "base.apk")
	if err := os.WriteFile(app, []byte("app"), 0o600); err != nil {
		t.Fatal(err)
	}
	data, code = ask("tv_install_start", tvInstallRequest{Address: "127.0.0.1", Folder: t.TempDir(), App: app})
	if code != "" || data["kind"] != "android" || data["step"] != "look" {
		t.Errorf("start gave %v %q", data, code)
	}
	if _, code := ask("tv_install_sign_in", tvInstallRequest{}); code != "invalid_request" {
		t.Errorf("a sign-in for an Android TV: %q", code)
	}
}
