package adb

import (
	"bytes"
	"crypto/rand"
	"crypto/rsa"
	"encoding/base64"
	"encoding/binary"
	"math/big"
	"slices"
	"testing"
)

func TestPublicKey(t *testing.T) {
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	text, _, _ := bytes.Cut(publicKey(&key.PublicKey), []byte(" "))
	b, err := base64.StdEncoding.DecodeString(string(text))
	if err != nil || len(b) != 4+4+256+256+4 {
		t.Fatalf("%d bytes, %v", len(b), err)
	}
	number := func(b []byte) *big.Int {
		b = slices.Clone(b)
		slices.Reverse(b)
		return new(big.Int).SetBytes(b)
	}
	if words := binary.LittleEndian.Uint32(b); words != 64 {
		t.Errorf("%d words", words)
	}
	if number(b[8:264]).Cmp(key.N) != 0 {
		t.Error("another modulus")
	}
	// n0 is what makes n * n0 end in -1.
	if low := binary.LittleEndian.Uint32(b[4:]) * binary.LittleEndian.Uint32(b[8:]); low != 0xffffffff {
		t.Errorf("n0 gives %#x", low)
	}
	if want := new(big.Int).Exp(big.NewInt(2), big.NewInt(4096), key.N); number(b[264:520]).Cmp(want) != 0 {
		t.Error("wrong rr")
	}
}
