package adb

import (
	"crypto/rand"
	"crypto/sha512"
	"encoding/binary"
	"encoding/hex"
	"math/big"
	"slices"

	"filippo.io/edwards25519"
)

// side is one of the two roles of a pairing.
type side int

const (
	clientSide side = iota
	serverSide
)

// Both names count with the zero that ends them in C.
var sideNames = [...]string{"adb pair client\x00", "adb pair server\x00"}

// maskPoints hide the message of each side: M for the client, N for the
// server.
var maskPoints = [...]*edwards25519.Point{
	point("5ada7e4bf6ddd9adb6626d32131c6b5c51a1e347a3478f53cfcf441b88eed12e"),
	point("10e3df0ae37d8e7a99b5fe74b44672103dbddcbd06af680d71329a11693bc778"),
}

func point(text string) *edwards25519.Point {
	b, err := hex.DecodeString(text)
	if err != nil {
		panic(err)
	}
	p, err := new(edwards25519.Point).SetBytes(b)
	if err != nil {
		panic(err)
	}
	return p
}

// exchange is SPAKE2 over edwards25519 in the form that BoringSSL gave it,
// which is the one Android uses: two sides that know the same password get
// the same secret, and nobody can try passwords on what they send.
//
// https://boringssl.googlesource.com/boringssl/+/main/crypto/curve25519/spake25519.cc
type exchange struct {
	side     side
	private  *edwards25519.Scalar
	password [sha512.Size]byte
	// eighth is the password's number divided by eight, see newExchange.
	eighth  *edwards25519.Scalar
	message []byte
}

// order is that of the group both sides count in.
var order, _ = new(big.Int).SetString("7237005577332262213973186563042994240857116359379907606001950938285454250989", 10)

func newExchange(side side, password []byte) (*exchange, error) {
	e := &exchange{side: side, password: sha512.Sum512(password)}
	random := make([]byte, 64)
	rand.Read(random)
	var err error
	if e.private, err = new(edwards25519.Scalar).SetUniformBytes(random); err != nil {
		return nil, err
	}
	number, err := new(edwards25519.Scalar).SetUniformBytes(e.password[:])
	if err != nil {
		return nil, err
	}
	// BoringSSL adds the order to the password's number until eight divides
	// it. Scalars here cannot grow past the order, so keep an eighth and
	// multiply the point by eight.
	little := number.Bytes()
	slices.Reverse(little)
	n := new(big.Int).SetBytes(little)
	for n.Bit(0)|n.Bit(1)|n.Bit(2) != 0 {
		n.Add(n, order)
	}
	eighth := n.Rsh(n, 3).FillBytes(make([]byte, 32))
	slices.Reverse(eighth)
	if e.eighth, err = new(edwards25519.Scalar).SetCanonicalBytes(eighth); err != nil {
		return nil, err
	}
	public := new(edwards25519.Point).ScalarBaseMult(e.private)
	public.MultByCofactor(public)
	e.message = public.Add(public, e.mask(side)).Bytes()
	return e, nil
}

// mask is what hides the message of side.
func (e *exchange) mask(side side) *edwards25519.Point {
	p := new(edwards25519.Point).ScalarMult(e.eighth, maskPoints[side])
	return p.MultByCofactor(p)
}

// finish turns the other side's message into the secret.
func (e *exchange) finish(theirs []byte) ([]byte, error) {
	other := 1 - e.side
	shared, err := new(edwards25519.Point).SetBytes(theirs)
	if err != nil {
		return nil, err
	}
	shared.Subtract(shared, e.mask(other))
	shared.ScalarMult(e.private, shared)
	shared.MultByCofactor(shared)

	messages := [2][]byte{}
	messages[e.side], messages[other] = e.message, theirs
	sum := sha512.New()
	for _, part := range [][]byte{
		[]byte(sideNames[clientSide]), []byte(sideNames[serverSide]),
		messages[clientSide], messages[serverSide],
		shared.Bytes(), e.password[:],
	} {
		sum.Write(binary.LittleEndian.AppendUint64(nil, uint64(len(part))))
		sum.Write(part)
	}
	return sum.Sum(nil), nil
}
