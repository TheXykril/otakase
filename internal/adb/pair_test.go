package adb

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/tls"
	"errors"
	"net"
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"
)

func newKey(t *testing.T) *rsa.PrivateKey {
	t.Helper()
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	return key
}

// pretendPairing shows code, like a TV with the window open, and tells how
// the first pairing went.
func pretendPairing(t *testing.T, code string) (address string, done chan error) {
	t.Helper()
	config, err := tlsConfig(newKey(t))
	if err != nil {
		t.Fatal(err)
	}
	certificate, _ := config.GetClientCertificate(nil)
	config.Certificates = []tls.Certificate{*certificate}
	config.ClientAuth = tls.RequireAnyClientCert
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ln.Close() })
	done = make(chan error, 1)
	go func() {
		conn, err := ln.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		conn.SetDeadline(time.Now().Add(10 * time.Second))
		secured := tls.Server(conn, config)
		if err := secured.Handshake(); err != nil {
			done <- err
			return
		}
		done <- AnswerPair(secured, code)
	}()
	return ln.Addr().String(), done
}

func TestPair(t *testing.T) {
	key := newKey(t)
	address, done := pretendPairing(t, "123456")
	if err := Pair(context.Background(), address, "123456", key); err != nil {
		t.Errorf("the right code: %v", err)
	}
	if err := <-done; err != nil {
		t.Errorf("the TV's side: %v", err)
	}
	address, done = pretendPairing(t, "123456")
	if err := Pair(context.Background(), address, "123457", key); !errors.Is(err, ErrCode) {
		t.Errorf("a wrong code: %v", err)
	}
	if err := <-done; !errors.Is(err, ErrCode) {
		t.Errorf("the TV's side: %v", err)
	}
}

// Android's own tool has to understand this side, so that the same secret
// comes out as in BoringSSL. ADB names the tool.
func TestPairWithAndroidsTool(t *testing.T) {
	tool := os.Getenv("ADB")
	if tool == "" {
		t.Skip("ADB is not set")
	}
	address, done := pretendPairing(t, "246810")
	out, err := exec.Command(tool, "pair", address, "246810").CombinedOutput()
	if err != nil || !strings.Contains(string(out), "Successfully paired") {
		t.Fatalf("adb pair said %q, %v", out, err)
	}
	if err := <-done; err != nil {
		t.Errorf("this side: %v", err)
	}
}

func TestExchange(t *testing.T) {
	for range 50 {
		// All sixteen remainders of the password's number come up.
		password := make([]byte, 70)
		rand.Read(password)
		client, err := newExchange(clientSide, password)
		if err != nil {
			t.Fatal(err)
		}
		server, err := newExchange(serverSide, password)
		if err != nil {
			t.Fatal(err)
		}
		a, err := client.finish(server.message)
		if err != nil {
			t.Fatal(err)
		}
		b, err := server.finish(client.message)
		if err != nil {
			t.Fatal(err)
		}
		if !bytes.Equal(a, b) {
			t.Fatal("both sides have another secret")
		}
	}
	client, _ := newExchange(clientSide, []byte("x"))
	if _, err := client.finish(bytes.Repeat([]byte{2}, 32)); err == nil {
		t.Error("a message off the curve went through")
	}
}
