// Package adb speaks to the developer port of a TV: Android's adb, and sdb,
// which is Tizen's version of it. Both send frames with a 24 byte header and
// open streams by the name of a service.
//
// The protocol is described at
// https://android.googlesource.com/platform/packages/modules/adb/+/main/protocol.txt
package adb

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha1" // the protocol asks for it
	"crypto/tls"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"time"
)

// The commands of a frame.
const (
	CmdConnect  = 0x4e584e43 // CNXN
	CmdAuth     = 0x48545541 // AUTH
	CmdStartTLS = 0x534c5453 // STLS
	CmdOpen     = 0x4e45504f // OPEN
	CmdOkay     = 0x59414b4f // OKAY
	CmdWrite    = 0x45545257 // WRTE
	CmdClose    = 0x45534c43 // CLSE
)

// What an Auth frame carries.
const (
	Token     = 1
	Signature = 2
	PublicKey = 3
)

const (
	version = 0x01000000
	// maxFrame keeps a broken answer from asking for all memory.
	maxFrame = 1 << 20
	// greetTime is how long a TV may take for each answer to the greeting,
	// unless it asks a person first.
	greetTime = 15 * time.Second
)

var (
	// ErrNotPaired means that the TV wants the six digits first.
	ErrNotPaired = errors.New("the TV does not know this device")
	// ErrRefused means that the TV asked, and got a no.
	ErrRefused = errors.New("the TV refused this device")

	errClosed = errors.New("the TV closed the connection to its service")
)

// Frame is one message.
type Frame struct {
	Command, Arg0, Arg1 uint32
	Data                []byte
}

// Conn is a connection to a TV's developer port. It runs one stream at a
// time.
type Conn struct {
	conn    net.Conn
	maxData int
	next    uint32
	// Banner is how the TV introduced itself.
	Banner string
}

// Options say how to greet a TV.
type Options struct {
	// Name is what this side calls itself.
	Name string
	// MaxData is the largest piece this side takes.
	MaxData int
	// Key is this device's own.
	Key *rsa.PrivateKey
	// Asked hears that the TV now asks a person about this device. The
	// connection then waits as long as its context lets it.
	Asked func()
}

// Dial connects to the developer port at address.
func Dial(ctx context.Context, address string, o Options) (*Conn, error) {
	conn, err := (&net.Dialer{Timeout: 10 * time.Second}).DialContext(ctx, "tcp", address)
	if err != nil {
		return nil, err
	}
	c := NewConn(conn, o.MaxData)
	defer context.AfterFunc(ctx, func() { conn.Close() })()
	if err := c.greet(o); err != nil {
		conn.Close()
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		return nil, err
	}
	return c, nil
}

// Speaks reports whether the machine at address answers a greeting. It says
// not who asks, so a TV shows nothing.
func Speaks(ctx context.Context, address string) bool {
	conn, err := (&net.Dialer{Timeout: 1500 * time.Millisecond}).DialContext(ctx, "tcp", address)
	if err != nil {
		return false
	}
	c := NewConn(conn, 4096)
	defer c.Close()
	conn.SetDeadline(time.Now().Add(3 * time.Second))
	if c.Send(Frame{CmdConnect, version, 4096, []byte("host::\x00")}) != nil {
		return false
	}
	f, err := c.Receive()
	return err == nil && (f.Command == CmdConnect || f.Command == CmdAuth || f.Command == CmdStartTLS)
}

// NewConn speaks over conn without a greeting. Pretend TVs start here.
func NewConn(conn net.Conn, maxData int) *Conn {
	return &Conn{conn: conn, maxData: maxData, next: 'a'}
}

// Close ends the connection.
func (c *Conn) Close() { c.conn.Close() }

// greet says hello, and who this is when the TV asks.
func (c *Conn) greet(o Options) error {
	within := func() { c.conn.SetDeadline(time.Now().Add(greetTime)) }
	within()
	defer func() { c.conn.SetDeadline(time.Time{}) }()
	if err := c.Send(Frame{CmdConnect, version, uint32(o.MaxData), []byte("host::" + o.Name)}); err != nil {
		return err
	}
	secure := false
	tokens := 0
	for {
		f, err := c.Receive()
		if err != nil {
			if secure {
				// The TV hangs up on a certificate it was never paired with.
				return fmt.Errorf("%w: %v", ErrNotPaired, err)
			}
			return err
		}
		switch {
		case f.Command == CmdConnect:
			if f.Arg1 > 0 {
				c.maxData = min(o.MaxData, int(f.Arg1))
			}
			c.Banner = string(f.Data)
			return nil
		case f.Command == CmdStartTLS && !secure:
			if err := c.Send(Frame{Command: CmdStartTLS, Arg0: version}); err != nil {
				return err
			}
			config, err := tlsConfig(o.Key)
			if err != nil {
				return err
			}
			secured := tls.Client(c.conn, config)
			if err := secured.Handshake(); err != nil {
				return fmt.Errorf("%w: %v", ErrNotPaired, err)
			}
			c.conn, secure = secured, true
			within()
		case f.Command == CmdAuth && f.Arg0 == Token:
			tokens++
			switch tokens {
			case 1:
				signature, err := signToken(o.Key, f.Data)
				if err != nil {
					return err
				}
				if err := c.Send(Frame{CmdAuth, Signature, 0, signature}); err != nil {
					return err
				}
			case 2:
				// The TV has never seen this key.
				if err := c.Send(Frame{CmdAuth, PublicKey, 0, publicKey(&o.Key.PublicKey)}); err != nil {
					return err
				}
				c.conn.SetDeadline(time.Time{})
				if o.Asked != nil {
					o.Asked()
				}
			default:
				return ErrRefused
			}
		case f.Command == CmdAuth && f.Arg0 == PublicKey:
			if err := c.Send(Frame{CmdAuth, PublicKey, 0, publicKey(&o.Key.PublicKey)}); err != nil {
				return err
			}
		default:
			return fmt.Errorf("the TV answered the greeting with %#x", f.Command)
		}
	}
}

func signToken(key *rsa.PrivateKey, token []byte) ([]byte, error) {
	if len(token) != sha1.Size {
		return nil, errors.New("the TV sent a broken token")
	}
	return rsa.SignPKCS1v15(rand.Reader, key, crypto.SHA1, token)
}

// Send writes one frame.
func (c *Conn) Send(f Frame) error {
	head := make([]byte, 24, 24+len(f.Data))
	var sum uint32
	for _, b := range f.Data {
		sum += uint32(b)
	}
	for i, v := range []uint32{f.Command, f.Arg0, f.Arg1, uint32(len(f.Data)), sum, ^f.Command} {
		binary.LittleEndian.PutUint32(head[4*i:], v)
	}
	_, err := c.conn.Write(append(head, f.Data...))
	return err
}

// Receive reads one frame.
func (c *Conn) Receive() (Frame, error) {
	var head [24]byte
	if _, err := io.ReadFull(c.conn, head[:]); err != nil {
		return Frame{}, err
	}
	word := func(i int) uint32 { return binary.LittleEndian.Uint32(head[4*i:]) }
	f := Frame{Command: word(0), Arg0: word(1), Arg1: word(2)}
	if word(5) != ^f.Command || word(3) > maxFrame {
		return Frame{}, errors.New("the TV sent a broken frame")
	}
	f.Data = make([]byte, word(3))
	_, err := io.ReadFull(c.conn, f.Data)
	return f, err
}
