package adb

import (
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/hkdf"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"time"
)

// ErrCode means that the six digits were wrong.
var ErrCode = errors.New("the six digits were wrong")

// Pairing packets have a 6 byte header: version, kind and length.
const (
	pairVersion = 1
	pairMessage = 0
	pairPeer    = 1
	// peerSize is the fixed size of what both sides say about themselves.
	peerSize = 8192
	// peerKey and peerName say what a peer's data is: the public key of this
	// side, or the name of the TV.
	peerKey  = 0
	peerName = 1
)

// Pair makes the TV remember key, with the six digits it shows. address is
// the one that the TV answers at while it shows them.
func Pair(ctx context.Context, address, code string, key *rsa.PrivateKey) error {
	conn, err := (&net.Dialer{Timeout: 10 * time.Second}).DialContext(ctx, "tcp", address)
	if err != nil {
		return err
	}
	defer conn.Close()
	defer context.AfterFunc(ctx, func() { conn.Close() })()
	conn.SetDeadline(time.Now().Add(30 * time.Second))
	config, err := tlsConfig(key)
	if err != nil {
		return err
	}
	secured := tls.Client(conn, config)
	if err := secured.Handshake(); err != nil {
		return err
	}
	return pair(secured, clientSide, code, append([]byte{peerKey}, publicKey(&key.PublicKey)...))
}

// pair runs one side of the pairing: both prove that they know the code, then
// swap what they say about themselves.
func pair(conn *tls.Conn, side side, code string, mine []byte) error {
	at := conn.ConnectionState()
	exported, err := at.ExportKeyingMaterial("adb-label\x00", nil, 64)
	if err != nil {
		return err
	}
	exchange, err := newExchange(side, append([]byte(code), exported...))
	if err != nil {
		return err
	}
	if err := sendPacket(conn, pairMessage, exchange.message); err != nil {
		return err
	}
	theirs, err := readPacket(conn, pairMessage)
	if err != nil {
		return err
	}
	secret, err := exchange.finish(theirs)
	if err != nil {
		return err
	}
	pieceKey, err := hkdf.Key(sha256.New, secret, nil, "adb pairing_auth aes-128-gcm key", 16)
	if err != nil {
		return err
	}
	block, err := aes.NewCipher(pieceKey)
	if err != nil {
		return err
	}
	box, err := cipher.NewGCM(block)
	if err != nil {
		return err
	}
	// Each side sends one packet, so both number theirs 0.
	first := make([]byte, box.NonceSize())
	about := make([]byte, peerSize)
	copy(about, mine)
	if err := sendPacket(conn, pairPeer, box.Seal(nil, first, about, nil)); err != nil {
		return fmt.Errorf("%w: %v", ErrCode, err)
	}
	// A side with other digits cannot read that, and hangs up.
	sealed, err := readPacket(conn, pairPeer)
	if err != nil {
		return fmt.Errorf("%w: %v", ErrCode, err)
	}
	if _, err := box.Open(nil, first, sealed, nil); err != nil {
		return ErrCode
	}
	return nil
}

func sendPacket(w io.Writer, kind byte, data []byte) error {
	head := binary.BigEndian.AppendUint32([]byte{pairVersion, kind}, uint32(len(data)))
	_, err := w.Write(append(head, data...))
	return err
}

func readPacket(r io.Reader, kind byte) ([]byte, error) {
	var head [6]byte
	if _, err := io.ReadFull(r, head[:]); err != nil {
		return nil, err
	}
	size := binary.BigEndian.Uint32(head[2:])
	if head[0] != pairVersion || head[1] != kind || size == 0 || size > 2*peerSize {
		return nil, errors.New("the TV sent a broken pairing packet")
	}
	data := make([]byte, size)
	_, err := io.ReadFull(r, data)
	return data, err
}

// AnswerPair is the TV's side of a pairing over conn, once TLS stands.
// Pretend TVs use it.
func AnswerPair(conn *tls.Conn, code string) error {
	return pair(conn, serverSide, code, append([]byte{peerName}, "adb-PRETEND-a1b2c3\x00"...))
}
